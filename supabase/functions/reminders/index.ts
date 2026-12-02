// ════════════════════════════════════════════════════════════════════════
// Edge Function: reminders  (backend spec 9.11, 11; B3.3, B3.4, B3.8)
//
// Called by pg_cron with the shared secret from Vault:
//   { "task": "reminders" }      every 10 minutes – reminders 1 day / 1 hour before, for
//                                 everyone who marked the event Interested (CR-13.2), plus
//                                 "Registration open" (followers, CR-01.2.6) and
//                                 "Registration closes tomorrow" (interested, CR-01.2.7)
//
// 1.1: the daily summary to admins is removed — no Interested numbers are
// sent to anyone. Safe to run twice (reminders_sent) and handles a fixed
// batch per run.
//
// Deploy:  supabase functions deploy reminders --no-verify-jwt --use-api
// ════════════════════════════════════════════════════════════════════════
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { adminClient, chunks, dhakaDayDiff, dhakaTime, dhakaWhen, json, requireCronSecret, serve } from "../_shared/common.ts";
import { insertForAudience, insertForUsers } from "../_shared/inbox.ts";
import { allowed, defaultPrefs, inQuietHours, loadPrefs, sendNewEventBroadcast, sendToPeople } from "../_shared/push.ts";

interface DueRow {
  event_id: string;
  user_id: string;
  title: string;
  venue: string;
  starts_at: string;
  organizer_name: string;
}

type ReminderKind = "1d" | "1h";

function reminderText(kind: ReminderKind, row: DueRow, now: Date): { title: string; body: string } {
  const start = new Date(row.starts_at);
  const minutes = Math.max(1, Math.round((start.getTime() - now.getTime()) / 60000));
  const venue = row.venue ? ` · ${row.venue}` : "";
  if (kind === "1h") {
    const when = minutes >= 55 ? "in 1 hour" : `in ${minutes} minutes`;
    return { title: `Starts ${when}: ${row.title}`, body: `${dhakaTime(start)}${venue} · ${row.organizer_name}` };
  }
  const days = dhakaDayDiff(now, start);
  const day = days <= 0 ? "today" : days === 1 ? "tomorrow" : dhakaWhen(start);
  return {
    title: `Reminder: ${row.title} is ${day}`,
    body: `${days <= 1 ? dhakaTime(start) : dhakaWhen(start)}${venue} · ${row.organizer_name}`,
  };
}

/**
 * A reminder held back by quiet hours waits for the next run, as long as
 * there is still time before the event (spec 9.3). After that it is only
 * put in the inbox.
 */
function canWait(kind: ReminderKind, startsAt: string, now: Date): boolean {
  const left = new Date(startsAt).getTime() - now.getTime();
  return kind === "1h" ? left > 20 * 60000 : left > 3 * 3600000;
}

async function runReminders(db: SupabaseClient, kind: ReminderKind) {
  const now = new Date();
  const { data, error } = await db.rpc("due_reminders", { p_kind: kind, p_limit: 500 });
  if (error) throw new Error(`due_reminders: ${error.message}`);
  const rows = (data ?? []) as DueRow[];
  if (rows.length === 0) return { kind, due: 0, sent: 0, held: 0, skipped: 0 };

  const prefs = await loadPrefs(db, rows.map((r) => r.user_id));
  const byEvent = new Map<string, DueRow[]>();
  const done: Array<{ event_id: string; user_id: string; kind: ReminderKind }> = [];
  let held = 0, skipped = 0, sent = 0;

  for (const r of rows) {
    const p = prefs.get(r.user_id) ?? defaultPrefs(r.user_id);
    const wanted = kind === "1d" ? p.reminder_1d : p.reminder_1h;
    if (!wanted) {
      // Switched off: remember it, so the person is not checked again.
      done.push({ event_id: r.event_id, user_id: r.user_id, kind });
      skipped++;
      continue;
    }
    const wouldPush = allowed(kind === "1d" ? "reminder_1d" : "reminder_1h", p);
    if (wouldPush && inQuietHours(p, now) && canWait(kind, r.starts_at, now)) {
      held++;
      continue;
    }
    const list = byEvent.get(r.event_id) ?? [];
    list.push(r);
    byEvent.set(r.event_id, list);
  }

  for (const [eventId, list] of byEvent) {
    const text = reminderText(kind, list[0], now);
    const people = list.map((r) => r.user_id);
    const inboxIds = await insertForUsers(db, people, {
      type: "event_reminder",
      title: text.title,
      body: text.body,
      eventId,
      data: { reminder: kind },
    });
    for (const u of people) done.push({ event_id: eventId, user_id: u, kind });
    const r = await sendToPeople(db, people, {
      kind: kind === "1d" ? "reminder_1d" : "reminder_1h",
      title: text.title,
      body: text.body,
      eventId,
      notificationIds: inboxIds,
    });
    sent += r.sent;
  }

  for (const part of chunks(done, 500)) {
    const { error: e } = await db.from("reminders_sent").upsert(part, { ignoreDuplicates: true });
    if (e) console.error("reminders_sent", e.message);
  }
  return { kind, due: rows.length, sent, held, skipped };
}

/** CR-01.2.6: "Registration open: <event>" — same audience and rules as "New event". */
async function registrationOpen(db: SupabaseClient) {
  const { data, error } = await db.rpc("due_registration_open", { p_limit: 50 });
  if (error) throw new Error(`due_registration_open: ${error.message}`);
  const rows = (data ?? []) as Array<{
    event_id: string;
    organizer_id: string;
    category_id: string;
    title: string;
    organizer_name: string;
    closes_at: string;
  }>;
  let pushed = 0;
  for (const r of rows) {
    const title = `Registration open: ${r.title}`;
    const body = `${r.organizer_name} · closes ${dhakaWhen(r.closes_at)}`;
    const id = await insertForAudience(db, "everyone", {
      type: "registration_open",
      title,
      body,
      eventId: r.event_id,
    }, { organizerId: r.organizer_id, categoryId: r.category_id });
    if (await sendNewEventBroadcast({
      id: r.event_id,
      title,
      body,
      organizerId: r.organizer_id,
      categoryId: r.category_id,
      notificationId: id,
      type: "registration_open",
    })) pushed++;
    const { error: e } = await db.rpc("mark_registration_open_sent", { p_event_id: r.event_id });
    if (e) console.error("mark_registration_open_sent", e.message);
  }
  return { kind: "registration_open", due: rows.length, pushed };
}

/**
 * CR-01.2.7: "Registration closes tomorrow: <event>" 24 hours before the
 * deadline to interested people (switch "Registration deadlines"). Held by
 * quiet hours, and sent only while more than 3 hours remain (the database
 * query stops offering it after that).
 */
async function registrationClosing(db: SupabaseClient) {
  const now = new Date();
  const { data, error } = await db.rpc("due_registration_closing", { p_limit: 500 });
  if (error) throw new Error(`due_registration_closing: ${error.message}`);
  const rows = (data ?? []) as Array<{ event_id: string; user_id: string; title: string; closes_at: string; organizer_name: string }>;
  if (rows.length === 0) return { kind: "registration_closing", due: 0, sent: 0, held: 0 };
  const prefs = await loadPrefs(db, rows.map((r) => r.user_id));
  const byEvent = new Map<string, typeof rows>();
  const done: Array<{ event_id: string; user_id: string; kind: string }> = [];
  let held = 0, sent = 0;
  for (const r of rows) {
    const p = prefs.get(r.user_id) ?? defaultPrefs(r.user_id);
    if (!p.registration_deadlines || !p.master) {
      done.push({ event_id: r.event_id, user_id: r.user_id, kind: "reg_close" });
      continue;
    }
    if (allowed("registration_closing", p) && inQuietHours(p, now)) {
      held++;
      continue;
    }
    const list = byEvent.get(r.event_id) ?? [];
    list.push(r);
    byEvent.set(r.event_id, list);
  }
  for (const [eventId, list] of byEvent) {
    const first = list[0];
    const title = `Registration closes tomorrow: ${first.title}`;
    const body = `Deadline ${dhakaWhen(first.closes_at)} · ${first.organizer_name}`;
    const people = list.map((r) => r.user_id);
    const inboxIds = await insertForUsers(db, people, { type: "registration_closing", title, body, eventId });
    for (const u of people) done.push({ event_id: eventId, user_id: u, kind: "reg_close" });
    const r = await sendToPeople(db, people, { kind: "registration_closing", title, body, eventId, notificationIds: inboxIds });
    sent += r.sent;
  }
  for (const part of chunks(done, 500)) {
    const { error: e } = await db.from("reminders_sent").upsert(part, { ignoreDuplicates: true });
    if (e) console.error("reminders_sent", e.message);
  }
  return { kind: "registration_closing", due: rows.length, sent, held };
}

/**
 * CR-03.6.1: "How was <event>?" one hour after the end to the people who
 * marked it Interested (not for cancelled events), on the Reminders channel.
 * Held during quiet hours while the event is still there afterwards; one
 * request per person (reminders_sent kind "feedback").
 */
async function feedbackRequests(db: SupabaseClient) {
  const now = new Date();
  const { data, error } = await db.rpc("due_feedback_requests", { p_limit: 500 });
  if (error) throw new Error(`due_feedback_requests: ${error.message}`);
  const rows = (data ?? []) as Array<{ event_id: string; user_id: string; title: string; organizer_name: string; delete_after: string }>;
  if (rows.length === 0) return { kind: "feedback_request", due: 0, sent: 0, held: 0 };
  const prefs = await loadPrefs(db, rows.map((r) => r.user_id));
  const byEvent = new Map<string, typeof rows>();
  const done: Array<{ event_id: string; user_id: string; kind: string }> = [];
  let held = 0, sent = 0;
  for (const r of rows) {
    const p = prefs.get(r.user_id) ?? defaultPrefs(r.user_id);
    const stillThere = new Date(r.delete_after).getTime() - now.getTime() > 2 * 3600_000;
    if (allowed("feedback_request", p) && inQuietHours(p, now) && stillThere) {
      held++;
      continue;
    }
    const list = byEvent.get(r.event_id) ?? [];
    list.push(r);
    byEvent.set(r.event_id, list);
  }
  for (const [eventId, list] of byEvent) {
    const first = list[0];
    const title = `How was ${first.title}?`;
    const body = `Rate it with 1–5 stars. ${first.organizer_name} sees only the average and anonymous comments.`;
    const people = list.map((r) => r.user_id);
    const inboxIds = await insertForUsers(db, people, { type: "feedback_request", title, body, eventId });
    for (const u of people) done.push({ event_id: eventId, user_id: u, kind: "feedback" });
    const r = await sendToPeople(db, people, { kind: "feedback_request", title, body, eventId, notificationIds: inboxIds });
    sent += r.sent;
  }
  for (const part of chunks(done, 500)) {
    const { error: e } = await db.from("reminders_sent").upsert(part, { ignoreDuplicates: true });
    if (e) console.error("reminders_sent", e.message);
  }
  return { kind: "feedback_request", due: rows.length, sent, held };
}

serve(async (req) => {
  const db = adminClient();
  await requireCronSecret(req, db);
  const body = await req.json().catch(() => ({})) as Record<string, unknown>;
  const task = typeof body.task === "string" ? body.task : "reminders";
  if (task === "reminders") {
    // The 1-hour reminders first: they are the most time-critical.
    const hour = await runReminders(db, "1h");
    const day = await runReminders(db, "1d");
    const open = await registrationOpen(db);
    const closing = await registrationClosing(db);
    const feedback = await feedbackRequests(db);
    return json({ task, results: [hour, day, open, closing, feedback] });
  }
  return json({ error: "Unknown task." }, 400);
});
