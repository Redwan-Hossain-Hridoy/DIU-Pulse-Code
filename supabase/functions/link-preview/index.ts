// ════════════════════════════════════════════════════════════════════════
// Edge Function: link-preview  (CR-10.2, CR-10.3; B15.2)
//
// POST { url } from the app (signed-in Admins and Super Admins).
// Follows short and share links (fb.watch, facebook.com/share/…, youtu.be,
// vt.tiktok.com, cutt.ly, bit.ly …) to the final address, refusing private
// and local addresses at every step, then finds the platform, type, title,
// duration and the preview picture address. At most 5 redirects, about
// 5 seconds, 30 checks per hour per person.
//
// Answer: { final_url, platform, kind, title, duration_s, thumbnail_url,
//           playable, post_link, maybe_private }
// The app downloads the picture, compresses it and stores it as the cover
// when the event is saved (CR-10.3.2).
//
// Deploy:  supabase functions deploy link-preview --use-api
// ════════════════════════════════════════════════════════════════════════
import { adminClient, fail, json, requireCaller, serve } from "../_shared/common.ts";
import { detect, durationSeconds, isBlockedHost, isPrivateAddress, looksLoginOnly, readMeta } from "./lib.ts";

const UA = "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124 Mobile Safari/537.36 DIUPulseLinkCheck";
const DEADLINE_MS = 5000;

async function hostIsPublic(host: string): Promise<boolean> {
  if (isBlockedHost(host)) return false;
  if (/^\d{1,3}(\.\d{1,3}){3}$/.test(host)) return !isPrivateAddress(host);
  try {
    const [a, aaaa] = await Promise.all([
      Deno.resolveDns(host, "A").catch(() => [] as string[]),
      Deno.resolveDns(host, "AAAA").catch(() => [] as string[]),
    ]);
    const all = [...a, ...aaaa];
    return all.length > 0 && all.every((ip) => !isPrivateAddress(ip));
  } catch {
    return false;
  }
}

/** Follows redirects by hand so every hop is checked (no SSRF). */
async function follow(start: string, until: number): Promise<{ url: string; res: Response | null }> {
  let url = start;
  for (let hop = 0; hop <= 5; hop++) {
    const u = new URL(url);
    if (!/^https?:$/.test(u.protocol) || !(await hostIsPublic(u.hostname))) fail(400, "This link points to a private or local address.");
    const left = until - Date.now();
    if (left <= 0) return { url, res: null };
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), left);
    try {
      const res = await fetch(url, { redirect: "manual", signal: ctl.signal, headers: { "User-Agent": UA, Accept: "text/html,*/*" } });
      if (res.status >= 300 && res.status < 400 && res.headers.get("location")) {
        await res.body?.cancel();
        url = new URL(res.headers.get("location")!, url).toString();
        continue;
      }
      return { url, res };
    } catch {
      return { url, res: null };
    } finally {
      clearTimeout(timer);
    }
  }
  return { url, res: null };
}

async function readStart(res: Response, max = 512 * 1024): Promise<string> {
  const type = res.headers.get("content-type") ?? "";
  if (!type.includes("html")) {
    await res.body?.cancel();
    return "";
  }
  const reader = res.body?.getReader();
  if (!reader) return "";
  const parts: Uint8Array[] = [];
  let size = 0;
  while (size < max) {
    const { done, value } = await reader.read();
    if (done || !value) break;
    parts.push(value);
    size += value.length;
  }
  await reader.cancel().catch(() => {});
  const all = new Uint8Array(size);
  let o = 0;
  for (const p of parts) {
    all.set(p.subarray(0, Math.min(p.length, size - o)), o);
    o += p.length;
    if (o >= size) break;
  }
  return new TextDecoder().decode(all);
}

async function oembed(endpoint: string, until: number): Promise<Record<string, unknown> | null> {
  const left = until - Date.now();
  if (left <= 300) return null;
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), left);
  try {
    const r = await fetch(endpoint, { signal: ctl.signal, headers: { "User-Agent": UA } });
    if (!r.ok) return null;
    return await r.json() as Record<string, unknown>;
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

serve(async (req) => {
  const db = adminClient();
  const caller = await requireCaller(req, db);
  if (caller.role === "user") fail(403, "Only organizers can check links.");
  const { error: rl } = await db.rpc("check_rate_limit_for", {
    p_user: caller.id, p_action: "link_check", p_limit: 30, p_window: "1 hour",
  });
  if (rl) fail(429, rl.message.includes("Too many") ? rl.message : "Too many link checks. Please wait a little.");

  const body = await req.json().catch(() => ({})) as Record<string, unknown>;
  const raw = typeof body.url === "string" ? body.url.trim() : "";
  if (!/^https?:\/\/\S+$/i.test(raw) || raw.length > 2000) fail(400, "This doesn't look like a web link.");

  const until = Date.now() + DEADLINE_MS;
  const { url: finalUrl, res } = await follow(raw, until);
  const html = res ? await readStart(res).catch(() => "") : "";
  const meta = html ? readMeta(html) : {};
  const d = detect(finalUrl);

  let title: string | null = meta["og:title"] ?? meta["twitter:title"] ?? null;
  let thumb: string | null = meta["og:image"] ?? meta["twitter:image"] ?? null;
  let duration = durationSeconds(meta["og:video:duration"] ?? meta["video:duration"] ?? null);
  const enc = encodeURIComponent(finalUrl);

  if (d.platform === "YouTube" && d.id) {
    thumb = `https://i.ytimg.com/vi/${d.id}/hqdefault.jpg`;
    const o = await oembed(`https://www.youtube.com/oembed?format=json&url=${enc}`, until);
    if (typeof o?.title === "string") title = o.title;
  } else if (d.platform === "Vimeo") {
    const o = await oembed(`https://vimeo.com/api/oembed.json?url=${enc}`, until);
    if (o) {
      thumb = (o.thumbnail_url as string) ?? thumb;
      title = (o.title as string) ?? title;
      duration = durationSeconds(o.duration as number) ?? duration;
    }
  } else if (d.platform === "TikTok") {
    const o = await oembed(`https://www.tiktok.com/oembed?url=${enc}`, until);
    if (o) {
      thumb = (o.thumbnail_url as string) ?? thumb;
      title = (o.title as string) ?? title;
    }
  } else if (d.platform === "Dailymotion") {
    const o = await oembed(`https://www.dailymotion.com/services/oembed?format=json&url=${enc}`, until);
    if (o) {
      thumb = (o.thumbnail_url as string) ?? thumb;
      title = (o.title as string) ?? title;
    }
  } else if (d.platform === "Google Drive" && d.id) {
    thumb = `https://drive.google.com/thumbnail?id=${d.id}&sz=w960`;
  }

  // Facebook's generic pictures are not previews of the video.
  if (thumb && /static\.xx\.fbcdn\.net\/rsrc|facebook\.com\/images\//.test(thumb)) thumb = null;
  if (title && /^(Facebook|Instagram|Log in|Login)/i.test(title)) title = null;

  return json({
    final_url: finalUrl,
    platform: d.platform,
    kind: d.kind,
    title: title ? title.slice(0, 200) : null,
    duration_s: duration,
    thumbnail_url: thumb && /^https:\/\//.test(thumb) ? thumb : null,
    playable: d.playable,
    post_link: d.postLink,
    maybe_private: res === null ? false : looksLoginOnly(finalUrl, html) || res.status === 401 || res.status === 403,
    checked: res !== null,
  });
});
