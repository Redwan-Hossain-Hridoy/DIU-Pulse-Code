// ════════════════════════════════════════════════════════════════════════
// Edge Function: cleanup  (backend spec 7.3, 9.7, 9.9, 11, 4.3)
//
// Called by pg_cron with the shared secret from Vault:
//   { "task": "expired_events" }  every 30 min – events past delete_after (24 h after
//                                  they end): photos through the Storage API, then rows
//   { "task": "nightly" }         03:00 Dhaka – drafts idle draft_idle_days (60), inbox items
//                                  over 30 days, Activity Log and reports over 180 days,
//                                  phones unseen 60 days, sign-ups unfinished after 24 h,
//                                  photo, cover and logo files that belong to nothing,
//                                  rate-limit counters, sent emails over 7 days
//
// 1.1: an event's video cover is deleted with its photos (CR-10.3.2).
// Ratings, messages and report numbers are kept as statistics by a
// database trigger before an event row is deleted (CR-05.1.7, CR-05.4.2);
// announcements go after 15 days (CR-05.3.4); statistics older than 24
// months are purged by the weekly job "purge-statistics".
//
// Every step is idempotent and works in fixed batches, so a backlog clears
// over a few runs without hitting the Edge Function time limits.
//
// Deploy:  supabase functions deploy cleanup --no-verify-jwt --use-api
// ════════════════════════════════════════════════════════════════════════
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { adminClient, chunks, json, logActivity, requireCronSecret, serve } from "../_shared/common.ts";

const BUCKET = "event-photos";
const BATCH = 50;
const started = () => Date.now();
/** Stop starting new batches after this much wall-clock time (limit is 150 s). */
const BUDGET_MS = 100_000;

const daysAgo = (d: number) => new Date(Date.now() - d * 86400000).toISOString();

/** Photos first (Storage API, spec 7.3), then the event rows (cascade). */
async function deleteEvents(db: SupabaseClient, ids: string[]): Promise<{ events: number; files: number }> {
  if (ids.length === 0) return { events: 0, files: 0 };
  const { data: photos, error: pe } = await db.from("event_photos").select("full_path, thumb_path").in("event_id", ids);
  if (pe) throw new Error(`event_photos: ${pe.message}`);
  const { data: covers, error: ce } = await db.from("events").select("video_cover_path").in("id", ids)
    .not("video_cover_path", "is", null);
  if (ce) throw new Error(`events covers: ${ce.message}`);
  const paths = [
    ...(photos ?? []).flatMap((p: { full_path: string; thumb_path: string }) => [p.full_path, p.thumb_path]),
    ...(covers ?? []).map((c: { video_cover_path: string }) => c.video_cover_path),
  ];
  let files = 0;
  for (const part of chunks(paths, 100)) {
    const { data, error } = await db.storage.from(BUCKET).remove(part);
    // A missing file is not an error; anything else stops before rows are deleted,
    // so the files are retried on the next run instead of being orphaned.
    if (error) throw new Error(`storage remove: ${error.message}`);
    files += data?.length ?? 0;
  }
  const { error: de, count } = await db.from("events").delete({ count: "exact" }).in("id", ids);
  if (de) throw new Error(`events delete: ${de.message}`);
  return { events: count ?? ids.length, files };
}

/** Repeats [select → delete] in batches while time remains. */
async function inBatches(
  t0: number,
  select: () => Promise<string[]>,
  remove: (ids: string[]) => Promise<{ events: number; files: number }>,
): Promise<{ events: number; files: number; more: boolean }> {
  let events = 0, files = 0;
  for (;;) {
    const ids = await select();
    if (ids.length === 0) return { events, files, more: false };
    const r = await remove(ids);
    events += r.events;
    files += r.files;
    if (ids.length < BATCH) return { events, files, more: false };
    if (Date.now() - t0 > BUDGET_MS) return { events, files, more: true };
  }
}

async function expiredEvents(db: SupabaseClient, t0: number) {
  return await inBatches(t0, async () => {
    const { data, error } = await db.from("events").select("id")
      .lte("delete_after", new Date().toISOString()).order("delete_after").limit(BATCH);
    if (error) throw new Error(`events: ${error.message}`);
    return (data ?? []).map((r: { id: string }) => r.id);
  }, (ids) => deleteEvents(db, ids));
}

/** CR-01.3.2: a draft is also removed when it was not opened for draft_idle_days. */
async function idleDrafts(db: SupabaseClient, t0: number) {
  const { data: cfg } = await db.from("app_config").select("value").eq("key", "draft_idle_days").maybeSingle();
  const days = Math.max(1, Number(cfg?.value ?? 60) || 60);
  return await inBatches(t0, async () => {
    const { data, error } = await db.from("events").select("id")
      .eq("status", "draft").lt("updated_at", daysAgo(days)).order("updated_at").limit(BATCH);
    if (error) throw new Error(`drafts: ${error.message}`);
    return (data ?? []).map((r: { id: string }) => r.id);
  }, (ids) => deleteEvents(db, ids));
}

async function purgeOlder(db: SupabaseClient, table: string, column: string, days: number): Promise<number> {
  const { error, count } = await db.from(table).delete({ count: "exact" }).lt(column, daysAgo(days));
  if (error) throw new Error(`${table}: ${error.message}`);
  return count ?? 0;
}

/** Spec 4.3: verified email but no profile after 24 hours. */
async function unfinishedSignups(db: SupabaseClient): Promise<number> {
  const { data, error } = await db.rpc("unfinished_registrations", { p_limit: 100 });
  if (error) throw new Error(`unfinished_registrations: ${error.message}`);
  let removed = 0;
  for (const u of (data ?? []) as Array<{ user_id: string }>) {
    const { error: e } = await db.auth.admin.deleteUser(u.user_id);
    if (e) console.error(`deleteUser ${u.user_id}: ${e.message}`);
    else removed++;
  }
  return removed;
}

/** Files left behind by failed uploads (Storage "almost full", spec 18.4). */
async function strayFiles(db: SupabaseClient): Promise<number> {
  const { data, error } = await db.rpc("orphan_photo_paths", { p_limit: 500 });
  if (error) throw new Error(`orphan_photo_paths: ${error.message}`);
  const paths = ((data ?? []) as Array<{ path: string }>).map((r) => r.path);
  let removed = 0;
  for (const part of chunks(paths, 100)) {
    const { data: gone, error: e } = await db.storage.from(BUCKET).remove(part);
    if (e) throw new Error(`storage remove: ${e.message}`);
    removed += gone?.length ?? 0;
  }
  return removed;
}

async function nightly(db: SupabaseClient, t0: number) {
  const result: Record<string, unknown> = {};
  const errors: string[] = [];
  const step = async (name: string, run: () => Promise<unknown>) => {
    try {
      result[name] = await run();
    } catch (e) {
      console.error(name, e);
      errors.push(`${name}: ${(e as Error).message}`);
    }
  };
  await step("expired_events", () => expiredEvents(db, t0));
  await step("idle_drafts", () => idleDrafts(db, t0));
  await step("inbox_items", () => purgeOlder(db, "notifications", "created_at", 30));
  // CR-05.3.4: announcements (and their Alerts items) after 15 days.
  await step("announcements", async () => {
    const { data, error } = await db.rpc("purge_announcements");
    if (error) throw new Error(error.message);
    return data;
  });
  await step("activity_log", () => purgeOlder(db, "activity_log", "created_at", 180));
  await step("reports", () => purgeOlder(db, "event_reports", "created_at", 180));
  await step("device_tokens", () => purgeOlder(db, "device_tokens", "last_seen_at", 60));
  await step("unfinished_signups", () => unfinishedSignups(db));
  await step("stray_files", () => strayFiles(db));
  await step("rate_limits", async () => {
    const { data, error } = await db.rpc("purge_rate_limit_hits");
    if (error) throw new Error(error.message);
    return data;
  });
  await step("email_queue", async () => {
    const { error, count } = await db.from("email_queue").delete({ count: "exact" })
      .lt("created_at", daysAgo(7)).or("sent_at.not.is.null,skipped.eq.true");
    if (error) throw new Error(error.message);
    return count ?? 0;
  });
  if (errors.length > 0) result.errors = errors;

  // One readable line in the Activity Log for the Super Admins.
  await logActivity(db, null, "cleanup.nightly", "system", null, "Nightly clean-up", result)
    .catch((e) => console.error("activity log", e));
  return result;
}

serve(async (req) => {
  const t0 = started();
  const db = adminClient();
  await requireCronSecret(req, db);
  const body = await req.json().catch(() => ({})) as Record<string, unknown>;
  const task = typeof body.task === "string" ? body.task : "expired_events";
  if (task === "expired_events") return json({ task, ...(await expiredEvents(db, t0)) });
  if (task === "nightly") return json({ task, ...(await nightly(db, t0)) });
  return json({ error: "Unknown task." }, 400);
});
