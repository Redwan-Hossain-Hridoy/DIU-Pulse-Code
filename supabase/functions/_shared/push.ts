// ════════════════════════════════════════════════════════════════════════
// Firebase Cloud Messaging sender (backend spec 9.3–9.8, 9.12)
//
// Uses the FCM HTTP v1 API with an OAuth token made from the Firebase
// service account (function secret FCM_SERVICE_ACCOUNT). If the secret is
// not set yet, pushes are skipped and only inbox items are written.
// ════════════════════════════════════════════════════════════════════════
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { chunks } from "./common.ts";
import { type InboxItem, setPushSender } from "./inbox.ts";

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

let cachedToken: { token: string; expires: number } | null = null;

function serviceAccount(): ServiceAccount | null {
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!raw) return null;
  try {
    return JSON.parse(raw) as ServiceAccount;
  } catch {
    console.error("FCM_SERVICE_ACCOUNT is not valid JSON");
    return null;
  }
}

function b64url(data: ArrayBuffer | Uint8Array | string): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function accessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.expires - 60 > now) return cachedToken.token;
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claims}`));
  const jwt = `${header}.${claims}.${b64url(signature)}`;
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: jwt }),
  });
  if (!res.ok) throw new Error(`Google OAuth failed: ${res.status} ${await res.text()}`);
  const body = await res.json() as { access_token: string; expires_in: number };
  cachedToken = { token: body.access_token, expires: now + body.expires_in };
  return body.access_token;
}

/** Sends one FCM message. Returns "ok", "unregistered" or "error". */
async function send(message: Record<string, unknown>): Promise<"ok" | "unregistered" | "error"> {
  const sa = serviceAccount();
  if (!sa) return "error";
  const token = await accessToken(sa);
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ message }),
  });
  if (res.ok) return "ok";
  const text = await res.text();
  // Spec 9.3: UNREGISTERED (404) or an invalid token → delete it.
  if (res.status === 404 || text.includes("UNREGISTERED") || text.includes("registration-token-not-registered") ||
      (res.status === 400 && text.includes("INVALID_ARGUMENT") && "token" in message)) {
    return "unregistered";
  }
  console.error(`FCM send failed ${res.status}: ${text}`);
  return "error";
}

export const pushEnabled = (): boolean => serviceAccount() !== null;

// ── Preferences (spec 9.3, 9.12) ────────────────────────────────────────

export type Kind =
  | "new_event" | "event_updated" | "event_cancelled" | "event_postponed"
  | "reminder_1d" | "reminder_1h" | "coadmin_change"
  | "new_report" | "account_change" | "admin_change"
  | "registration_open" | "registration_closing" | "report_on_event" | "report_outcome"
  | "organizer_message" | "feedback_request";

export interface Prefs {
  user_id: string;
  master: boolean;
  new_events: boolean;
  updates: boolean;
  cancellations: boolean;
  reminder_1d: boolean;
  reminder_1h: boolean;
  frequency: "all" | "important" | "minimal";
  quiet_enabled: boolean;
  quiet_start: string; // "23:00:00"
  quiet_end: string;
  notif_vibration: boolean;
  admin_coadmin_changes: boolean;
  super_new_reports: boolean;
  super_admin_changes: boolean;
  registration_deadlines: boolean;
  email_major_changes: boolean;
  admin_reports: boolean;
}

const minutes = (t: string) => {
  const [h, m] = t.split(":").map(Number);
  return h * 60 + (m || 0);
};

/** Is it quiet time now in Asia/Dhaka (UTC+6, no DST)? */
export function inQuietHours(p: Pick<Prefs, "quiet_enabled" | "quiet_start" | "quiet_end">, at = new Date()): boolean {
  if (!p.quiet_enabled) return false;
  const dhaka = (at.getUTCHours() * 60 + at.getUTCMinutes() + 360) % 1440;
  const s = minutes(p.quiet_start), e = minutes(p.quiet_end);
  return s <= e ? dhaka >= s && dhaka < e : dhaka >= s || dhaka < e;
}

/** Spec 9.12 frequency levels and the per-type switches. */
export function allowed(kind: Kind, p: Prefs, followedOrganizer = false): boolean {
  if (!p.master) return false;
  switch (kind) {
    case "new_event":
    case "registration_open":   // CR-01.2.6: same rules as a new event
      if (!p.new_events) return false;
      if (p.frequency === "minimal") return false;
      if (p.frequency === "important") return followedOrganizer;
      return true;
    case "event_updated":
      return p.updates && p.frequency === "all";
    case "event_cancelled":
    case "event_postponed":
      return p.cancellations;
    case "reminder_1d":
      return p.reminder_1d && p.frequency !== "minimal";
    case "reminder_1h":
      return p.reminder_1h;
    case "registration_closing":   // CR-01.2.7: a reminder, with its own switch
      return p.registration_deadlines && p.frequency !== "minimal";
    case "organizer_message":      // CR-04.4.3 / CR-17.3: "Event updates"; All and Important only
      return p.updates && p.frequency !== "minimal";
    case "feedback_request":       // CR-03.6.1: like the reminders of All and Important
      return p.frequency !== "minimal";
    case "report_on_event":
    case "report_outcome":         // CR-20.5: "Reports on our events"
      return p.admin_reports;
    case "coadmin_change":
      return p.admin_coadmin_changes && p.frequency !== "minimal";
    case "new_report":
      return p.super_new_reports && p.frequency !== "minimal";
    case "admin_change":
      return p.super_admin_changes && p.frequency === "all";
    case "account_change":
      return true;
  }
}

/** Messages that are delivered even in quiet hours. */
const urgent = (k: Kind) =>
  k === "event_cancelled" || k === "event_postponed" || k === "account_change" ||
  k === "organizer_message"; // CR-04.4.3: sent even during quiet hours

function channelFor(kind: Kind, vibrate: boolean): string {
  const base = kind === "new_event" || kind === "registration_open" ? "new_events"
    : kind === "event_updated" || kind === "event_cancelled" || kind === "event_postponed" ||
        kind === "organizer_message" ? "updates"
    : kind === "reminder_1d" || kind === "reminder_1h" || kind === "registration_closing" ||
        kind === "feedback_request" ? "reminders"
    : "admin";
  return `${base}_${vibrate ? "v" : "q"}`;
}

export interface PersonMessage {
  kind: Kind;
  title: string;
  body: string;
  eventId?: string | null;
  /** Person id → inbox item id, so a tap can mark the item read (spec 9.10). */
  notificationIds?: Map<string, string>;
  data?: Record<string, string>;
}

/** Loads rows for many people with short "in" filters. */
async function loadFor<T>(db: SupabaseClient, table: string, columns: string, ids: string[]): Promise<T[]> {
  const out: T[] = [];
  for (const part of chunks(ids, 150)) {
    const { data, error } = await db.from(table).select(columns).in("user_id", part);
    if (error) throw new Error(`${table}: ${error.message}`);
    out.push(...((data ?? []) as T[]));
  }
  return out;
}

/** Preferences of many people (missing rows mean the B3 defaults). */
export async function loadPrefs(db: SupabaseClient, ids: string[]): Promise<Map<string, Prefs>> {
  const rows = await loadFor<Prefs>(db, "notification_preferences", "*", [...new Set(ids)]);
  return new Map(rows.map((p) => [p.user_id, p]));
}

export const defaultPrefs = (userId: string): Prefs => ({
  user_id: userId,
  master: true,
  new_events: true,
  updates: true,
  cancellations: true,
  reminder_1d: true,
  reminder_1h: true,
  frequency: "all",
  quiet_enabled: true,
  quiet_start: "23:00:00",
  quiet_end: "07:00:00",
  notif_vibration: true,
  admin_coadmin_changes: true,
  super_new_reports: true,
  super_admin_changes: true,
  registration_deadlines: true,
  email_major_changes: false,
  admin_reports: true,
});

/**
 * Per-person delivery (spec 9.3): every token of each person, after the
 * preference checks. Runs about 10 sends at a time. Returns the people
 * held back by quiet hours.
 */
export async function sendToPeople(
  db: SupabaseClient,
  userIds: string[],
  msg: PersonMessage,
  opts: { followedOrganizerIds?: Set<string> } = {},
): Promise<{ sent: number; heldForQuiet: string[] }> {
  const ids = [...new Set(userIds)];
  if (ids.length === 0 || !pushEnabled()) return { sent: 0, heldForQuiet: [] };
  const [prefById, tokens] = await Promise.all([
    loadPrefs(db, ids),
    loadFor<{ token: string; user_id: string }>(db, "device_tokens", "token, user_id", ids),
  ]);
  const held: string[] = [];
  const jobs: Array<() => Promise<void>> = [];
  let sent = 0;
  for (const t of tokens) {
    const p = prefById.get(t.user_id) ?? defaultPrefs(t.user_id);
    if (!allowed(msg.kind, p, opts.followedOrganizerIds?.has(t.user_id) ?? false)) continue;
    if (!urgent(msg.kind) && inQuietHours(p)) {
      if (!held.includes(t.user_id)) held.push(t.user_id);
      continue;
    }
    const channel = channelFor(msg.kind, p.notif_vibration);
    const data: Record<string, string> = {
      type: msg.kind,
      event_id: msg.eventId ?? "",
      notification_id: msg.notificationIds?.get(t.user_id) ?? "",
      title: msg.title,
      body: msg.body,
      channel,
      ...(msg.data ?? {}),
    };
    // Spec 9.4: per-person messages carry a notification so Android shows
    // them even if the app was swiped away.
    const message = {
      token: t.token,
      notification: { title: msg.title, body: msg.body },
      data,
      android: {
        priority: "high",
        notification: {
          channel_id: channel,
          icon: "ic_stat_pulse",
          color: "#14967F",
          tag: msg.eventId ? `${msg.kind}-${msg.eventId}` : undefined,
        },
      },
    };
    jobs.push(async () => {
      const r = await send(message);
      if (r === "ok") sent++;
      if (r === "unregistered") await db.from("device_tokens").delete().eq("token", t.token);
    });
  }
  for (let i = 0; i < jobs.length; i += 10) {
    await Promise.all(jobs.slice(i, i + 10).map((j) => j().catch((e) => console.error(e))));
  }
  return { sent, heldForQuiet: held };
}

/**
 * Topic prefix (spec 3.1, 9.2): "dev_" on the development project so test
 * messages never reach production phones. Set FCM_TOPIC_PREFIX to override;
 * without it, only the production project uses no prefix.
 */
export function topicPrefix(): string {
  const set = Deno.env.get("FCM_TOPIC_PREFIX");
  if (set !== undefined) return set.trim();
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  return url.includes("djmvjuhdsvcuasjiymdy") ? "" : "dev_";
}

/**
 * New-event broadcast (spec 9.2): one data-only message with a topic
 * condition — the phone applies quiet hours and vibration itself.
 */
export async function sendNewEventBroadcast(
  ev: {
    id: string;
    title: string;
    body: string;
    organizerId: string;
    categoryId: string;
    notificationId: string;
    actorId?: string | null;
    type?: "new_event" | "registration_open";
  },
): Promise<boolean> {
  if (!pushEnabled()) return false;
  const prefix = topicPrefix();
  const condition =
    `'${prefix}all_new_events' in topics || '${prefix}org_${ev.organizerId}' in topics || ` +
    `'${prefix}cat_${ev.categoryId}' in topics`;
  const r = await send({
    condition,
    data: {
      type: ev.type ?? "new_event",
      event_id: ev.id,
      notification_id: ev.notificationId,
      organizer_id: ev.organizerId,
      category_id: ev.categoryId,
      actor_id: ev.actorId ?? "",
      title: ev.title,
      body: ev.body,
    },
    android: { priority: "high", ttl: "86400s" },
  });
  return r === "ok";
}

/**
 * CR-05.3.2: an announcement goes to every signed-in phone through the
 * "announcements" topic (each phone with notifications on subscribes to
 * it). Data-only: the phone shows it on the Announcements channel, ignores
 * the frequency level and shows it silently during quiet hours.
 */
export async function sendAnnouncementBroadcast(a: {
  id: string;
  title: string;
  body: string;
  link: string | null;
  notificationId: string;
  actorId?: string | null;
}): Promise<boolean> {
  if (!pushEnabled()) return false;
  const r = await send({
    topic: `${topicPrefix()}announcements`,
    data: {
      type: "announcement",
      announcement_id: a.id,
      notification_id: a.notificationId,
      actor_id: a.actorId ?? "",
      link: a.link ?? "",
      title: a.title,
      body: a.body,
    },
    android: { priority: "high", ttl: "86400s" },
  });
  return r === "ok";
}

/** Lets inbox.ts push account and admin messages. */
export function installPush(): void {
  setPushSender(async (db: SupabaseClient, userIds: string[], item: InboxItem, ids: Map<string, string>) => {
    const kind: Kind = item.type === "account_change" ? "account_change"
      : item.type === "coadmin_change" ? "coadmin_change"
      : item.type === "report_on_event" ? "report_on_event"
      : item.type === "report_outcome" ? "report_outcome"
      : "admin_change";
    await sendToPeople(db, userIds, {
      kind,
      title: item.title,
      body: item.body,
      eventId: item.eventId ?? null,
      notificationIds: ids,
    });
  });
}
