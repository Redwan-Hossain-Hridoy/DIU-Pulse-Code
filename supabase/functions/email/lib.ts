// Pure helpers of the email function (tested in tests/email_rules_test.ts).

export type MailKind = "cancelled" | "postponed" | "time" | "venue";

export interface QueueRow {
  id: string;
  user_id: string;
  event_id: string | null;
  kind: MailKind;
  event_title: string;
  details: string;
  created_at: string;
}

/** HMAC-SHA256(key, userId) as hex: the "Turn off these emails" token. */
export async function linkToken(key: string, userId: string): Promise<string> {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(key), { name: "HMAC", hash: "SHA-256" },
    false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(`email-off:${userId}`));
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export function sameToken(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/**
 * CR-17.2.3: all changes to the same event for the same person become one
 * email, once the first of them is at least 15 minutes old.
 */
export function dueGroups(rows: QueueRow[], now: Date, waitMinutes = 15): QueueRow[][] {
  const groups = new Map<string, QueueRow[]>();
  for (const r of rows) {
    const key = `${r.user_id}|${r.event_id ?? r.event_title}`;
    const list = groups.get(key) ?? [];
    list.push(r);
    groups.set(key, list);
  }
  const due: QueueRow[][] = [];
  for (const list of groups.values()) {
    list.sort((a, b) => a.created_at.localeCompare(b.created_at));
    const first = new Date(list[0].created_at).getTime();
    if (now.getTime() - first >= waitMinutes * 60000) due.push(list);
  }
  return due;
}

const ORDER: MailKind[] = ["cancelled", "postponed", "time", "venue"];

export function subjectFor(group: QueueRow[]): string {
  const kinds = new Set(group.map((r) => r.kind));
  const title = group[group.length - 1].event_title;
  if (kinds.has("cancelled")) return `Cancelled: ${title}`;
  if (kinds.has("postponed")) return `Postponed: ${title}`;
  return `Changed: ${title}`;
}

const esc = (t: string) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

/** Plain text and simple HTML; the latest line of each kind wins. */
export function bodyFor(group: QueueRow[], name: string, offUrl: string): { text: string; html: string } {
  const latest = new Map<MailKind, string>();
  for (const r of group) latest.set(r.kind, r.details);
  const lines = ORDER.filter((k) => latest.has(k)).map((k) => latest.get(k)!);
  const title = group[group.length - 1].event_title;
  const text = [
    `Hi ${name},`,
    "",
    `There is news about "${title}", an event you marked Interested in DIU Pulse:`,
    "",
    ...lines.map((l) => `• ${l}`),
    "",
    "Open DIU Pulse for the details.",
    "",
    "—",
    "You get these emails because you turned on email alerts for major event changes.",
    `Turn off these emails: ${offUrl}`,
  ].join("\n");
  const html = `<div style="font-family:Arial,sans-serif;font-size:15px;color:#1C2622;line-height:1.5">
<p>Hi ${esc(name)},</p>
<p>There is news about <b>${esc(title)}</b>, an event you marked Interested in DIU Pulse:</p>
<ul>${lines.map((l) => `<li>${esc(l)}</li>`).join("")}</ul>
<p>Open DIU Pulse for the details.</p>
<hr style="border:none;border-top:1px solid #ccd">
<p style="font-size:12px;color:#55645D">You get these emails because you turned on email alerts for major event changes.<br>
<a href="${esc(offUrl)}">Turn off these emails</a></p></div>`;
  return { text, html };
}
