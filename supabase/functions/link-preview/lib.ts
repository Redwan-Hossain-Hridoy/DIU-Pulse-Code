// Pure helpers of link-preview (tested in tests/link_preview_test.ts).

export type Platform =
  | "YouTube" | "Facebook" | "Instagram" | "TikTok" | "Vimeo" | "Dailymotion" | "Google Drive" | "X" | "LinkedIn"
  | "Streamable" | "Video file" | "Website";
export type VideoKind = "video" | "reel" | "short" | "live" | "post" | "file" | "page";

export interface Detected {
  platform: Platform;
  kind: VideoKind;
  /** YouTube / Drive / Vimeo / TikTok / Dailymotion id when known. */
  id: string | null;
  /** Can the app play it inside DIU Pulse (CR-10.5)? */
  playable: boolean;
  /** CR-10.2.3: a post link, not the video alone. */
  postLink: boolean;
}

/** Private, local and special addresses that must never be fetched (SSRF). */
export function isPrivateAddress(ip: string): boolean {
  const v4 = ip.match(/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/);
  if (v4) {
    const [a, b] = [Number(v4[1]), Number(v4[2])];
    return a === 0 || a === 10 || a === 127 || (a === 169 && b === 254) || (a === 172 && b >= 16 && b <= 31) ||
      (a === 192 && b === 168) || (a === 100 && b >= 64 && b <= 127) || a >= 224 || (a === 192 && b === 0);
  }
  const v6 = ip.toLowerCase().replace(/^\[|\]$/g, "");
  if (v6.includes(":")) {
    return v6 === "::" || v6 === "::1" || v6.startsWith("fc") || v6.startsWith("fd") || v6.startsWith("fe8") ||
      v6.startsWith("fe9") || v6.startsWith("fea") || v6.startsWith("feb") || v6.startsWith("::ffff:");
  }
  return false;
}

export function isBlockedHost(host: string): boolean {
  const h = host.toLowerCase();
  return h === "localhost" || h.endsWith(".localhost") || h.endsWith(".local") || h.endsWith(".internal") ||
    isPrivateAddress(h);
}

const hostOf = (u: URL) => u.hostname.toLowerCase().replace(/^(www\.|m\.|mobile\.|web\.)/, "");

export function detect(raw: string): Detected {
  const u = new URL(raw);
  const host = hostOf(u);
  const path = u.pathname;
  const file = /\.(mp4|webm|m4v|mov|m3u8)$/i.test(path);
  if (host === "youtu.be") {
    return { platform: "YouTube", kind: "video", id: path.slice(1).split("/")[0] || null, playable: true, postLink: false };
  }
  if (host.endsWith("youtube.com") || host === "youtube-nocookie.com") {
    const m = path.match(/^\/(shorts|live|embed)\/([\w-]{6,})/);
    if (m) {
      return {
        platform: "YouTube",
        kind: m[1] === "shorts" ? "short" : m[1] === "live" ? "live" : "video",
        id: m[2],
        playable: true,
        postLink: false,
      };
    }
    return { platform: "YouTube", kind: "video", id: u.searchParams.get("v"), playable: !!u.searchParams.get("v"), postLink: false };
  }
  if (host === "fb.watch" || host.endsWith("facebook.com")) {
    const post = /\/(posts|permalink\.php|share\/p)\b/.test(path) || /\/photos?\//.test(path);
    const reel = /\/(reel|reels|share\/r)\b/.test(path);
    const live = /\/live\b/.test(path);
    return {
      platform: "Facebook",
      kind: post ? "post" : reel ? "reel" : live ? "live" : "video",
      id: null,
      playable: !post,
      postLink: post,
    };
  }
  if (host.endsWith("instagram.com")) {
    const m = path.match(/^\/(reel|reels|p|tv)\/([\w-]+)/);
    const post = m?.[1] === "p";
    return { platform: "Instagram", kind: post ? "post" : "reel", id: m?.[2] ?? null, playable: !!m, postLink: post };
  }
  if (host.endsWith("tiktok.com")) {
    const m = path.match(/\/video\/(\d+)/);
    return { platform: "TikTok", kind: "short", id: m?.[1] ?? null, playable: !!m, postLink: false };
  }
  if (host.endsWith("vimeo.com")) {
    const m = path.match(/\/(\d{5,})/);
    return { platform: "Vimeo", kind: "video", id: m?.[1] ?? null, playable: !!m, postLink: false };
  }
  if (host.endsWith("dailymotion.com") || host === "dai.ly") {
    const m = path.match(/\/video\/([a-z0-9]+)/i) ?? (host === "dai.ly" ? path.match(/^\/([a-z0-9]+)/i) : null);
    return { platform: "Dailymotion", kind: "video", id: m?.[1] ?? null, playable: !!m, postLink: false };
  }
  if (host === "drive.google.com") {
    const m = path.match(/\/file\/d\/([\w-]+)/) ?? null;
    const id = m?.[1] ?? u.searchParams.get("id");
    return { platform: "Google Drive", kind: "file", id, playable: !!id, postLink: false };
  }
  if (host === "x.com" || host === "twitter.com") {
    return { platform: "X", kind: "post", id: null, playable: false, postLink: false };
  }
  if (host.endsWith("linkedin.com")) {
    return { platform: "LinkedIn", kind: "post", id: null, playable: false, postLink: false };
  }
  if (host === "streamable.com") {
    const m = path.match(/^\/(?:e\/)?([a-z0-9]+)/i);
    return { platform: "Streamable", kind: "video", id: m?.[1] ?? null, playable: !!m, postLink: false };
  }
  if (file) return { platform: "Video file", kind: "file", id: null, playable: true, postLink: false };
  return { platform: "Website", kind: "page", id: null, playable: false, postLink: false };
}

/** Simple <meta property="og:…"> reader for the first part of a page. */
export function readMeta(html: string): Record<string, string> {
  const out: Record<string, string> = {};
  const re = /<meta\s+[^>]*?(?:property|name)\s*=\s*["']([^"']+)["'][^>]*?content\s*=\s*["']([^"']*)["'][^>]*>/gi;
  const re2 = /<meta\s+[^>]*?content\s*=\s*["']([^"']*)["'][^>]*?(?:property|name)\s*=\s*["']([^"']+)["'][^>]*>/gi;
  for (const m of html.matchAll(re)) out[m[1].toLowerCase()] ??= decode(m[2]);
  for (const m of html.matchAll(re2)) out[m[2].toLowerCase()] ??= decode(m[1]);
  const t = html.match(/<title[^>]*>([^<]{1,300})<\/title>/i);
  if (t) out["title"] ??= decode(t[1].trim());
  return out;
}

function decode(s: string): string {
  return s.replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#39;|&#x27;/g, "'").replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">");
}

/** ISO 8601 duration ("PT1H2M3S") or seconds → seconds. */
export function durationSeconds(v: string | number | undefined | null): number | null {
  if (v === undefined || v === null || v === "") return null;
  if (typeof v === "number") return Number.isFinite(v) && v >= 0 ? Math.round(v) : null;
  if (/^\d+$/.test(v)) return Number(v);
  const m = v.match(/^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$/);
  if (!m) return null;
  return Number(m[1] ?? 0) * 3600 + Number(m[2] ?? 0) * 60 + Number(m[3] ?? 0);
}

/** Pages that answer with a sign-in wall (CR-10.2.4). */
export function looksLoginOnly(finalUrl: string, html: string): boolean {
  return /\/login(\.php)?\b|\/accounts\/login|checkpoint/.test(finalUrl) ||
    /You must log in to continue|Log in or sign up to view|This content isn't available/i.test(html);
}
