// In-app inbox rows (backend spec 9.9). Every push has a matching inbox
// item, written first, so the Alerts tab is right even if a push fails.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { chunks } from "./common.ts";

export type NotifType =
  | "new_event" | "event_updated" | "event_cancelled" | "event_postponed"
  | "event_reminder" | "coadmin_change" | "new_report"
  | "account_change" | "admin_change" | "general"
  | "registration_open" | "registration_closing" | "report_on_event" | "report_outcome"
  | "organizer_message" | "announcement" | "feedback_request";

export interface InboxItem {
  type: NotifType;
  title: string;
  body: string;
  eventId?: string | null;
  data?: Record<string, unknown>;
}

const clip = (s: string, n: number) => (s.length <= n ? s : s.slice(0, n - 1) + "…");

/** One row per person. Returns person id → inbox item id. */
export async function insertForUsers(
  db: SupabaseClient,
  userIds: string[],
  item: InboxItem,
): Promise<Map<string, string>> {
  const ids = new Map<string, string>();
  for (const part of chunks([...new Set(userIds)], 500)) {
    const { data, error } = await db.from("notifications").insert(part.map((u) => ({
      type: item.type,
      audience: "user",
      target_user: u,
      event_id: item.eventId ?? null,
      title: clip(item.title, 200),
      body: clip(item.body, 1000),
      data: item.data ?? {},
    }))).select("id, target_user");
    if (error) throw new Error(`inbox insert failed: ${error.message}`);
    for (const r of data ?? []) ids.set(r.target_user as string, r.id as string);
  }
  return ids;
}

/** One row for a whole audience (followers, an organizer's admins, Super Admins, everyone). */
export async function insertForAudience(
  db: SupabaseClient,
  audience: "everyone" | "organizer_admins" | "super_admins",
  item: InboxItem,
  scope: { organizerId?: string | null; categoryId?: string | null } = {},
): Promise<string> {
  const { data, error } = await db.from("notifications").insert({
    type: item.type,
    audience,
    organizer_id: scope.organizerId ?? null,
    category_id: scope.categoryId ?? null,
    event_id: item.eventId ?? null,
    title: clip(item.title, 200),
    body: clip(item.body, 1000),
    data: item.data ?? {},
  }).select("id").single();
  if (error) throw new Error(`inbox insert failed: ${error.message}`);
  return data.id as string;
}

// ── Account and admin changes (spec 9.1 "Account change", B7) ──────────

export type Push = (db: SupabaseClient, userIds: string[], item: InboxItem, ids: Map<string, string>) => Promise<void>;

/** Push sender installed by push.ts (installPush). */
let pushSender: Push | null = null;
export function setPushSender(p: Push): void {
  pushSender = p;
}

export async function toUser(db: SupabaseClient, userId: string, item: InboxItem): Promise<void> {
  const ids = await insertForUsers(db, [userId], item);
  if (pushSender) await pushSender(db, [userId], item, ids).catch((e) => console.error(e));
}

export async function toSuperAdmins(db: SupabaseClient, item: InboxItem): Promise<void> {
  const id = await insertForAudience(db, "super_admins", item);
  if (pushSender) {
    const { data } = await db.from("profiles").select("id").eq("role", "super_admin").eq("status", "active");
    const actor = item.data?.actor_id as string | undefined;
    const people = (data ?? []).map((r: { id: string }) => r.id).filter((x: string) => x !== actor);
    await pushSender(db, people, item, new Map(people.map((p) => [p, id]))).catch((e) => console.error(e));
  }
}
