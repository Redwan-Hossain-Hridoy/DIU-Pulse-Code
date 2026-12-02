// ════════════════════════════════════════════════════════════════════════
// Edge Function: notify  (backend spec 5.4, 9.1–9.4, 12)
//
// Called only by database triggers (pg_net) with the shared secret from
// Vault. Works out who should hear about an event change, writes the inbox
// items first and then sends the pushes.
//
//   { kind: "event_change",  op, actor_id, old, new }   publish / edit / cancel / postpone
//   { kind: "event_deleted", actor_id, old, recipients } an upcoming event removed by a person
//   { kind: "new_report",    report_id }                  Super Admins + the organizer's Admins (CR-20.5)
//   { kind: "report_outcome", report_id, actor_id }       the organizer's Admins (CR-20.4)
//   { kind: "organizer_message", message_id, actor_id }   the event's interested people (CR-04.4)
//   { kind: "announcement", announcement_id, actor_id }   everyone (CR-05.3)
//   { kind: "event_unpublished", event_id, reason }       the organizer's Admins (CR-05.2)
//
// 1.1: change alerts go only to people who marked the event Interested
// (CR-17.1.1), also for new registration dates; description, photo, video
// and card-label edits send nothing (CR-17.1.3). Cancellations, new dates
// and new venues are also queued as emails for people who turned email
// alerts on (CR-17.2); the email function sends them.
//
// Deploy:  supabase functions deploy notify --no-verify-jwt --use-api
// ════════════════════════════════════════════════════════════════════════
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { adminClient, dhakaWhen, json, requireCronSecret, serve } from "../_shared/common.ts";
import { insertForAudience, insertForUsers, type NotifType } from "../_shared/inbox.ts";
import { type Kind, sendAnnouncementBroadcast, sendNewEventBroadcast, sendToPeople } from "../_shared/push.ts";

interface EventRow {
  id: string;
  organizer_id: string;
  category_id: string;
  title: string;
  venue: string;
  starts_at: string;
  ends_at: string | null;
  status: "draft" | "published" | "cancelled" | "postponed";
  status_note: string | null;
  registration_opens_at?: string | null;
  registration_closes_at?: string | null;
  unpublished_at?: string | null;
}

const quote = (t: string) => `“${t}”`;

async function organizerName(db: SupabaseClient, id: string): Promise<string> {
  const { data } = await db.from("organizers").select("name").eq("id", id).maybeSingle();
  return (data?.name as string | undefined) ?? "The organizer";
}

async function personName(db: SupabaseClient, id: string | null): Promise<string | null> {
  if (!id) return null;
  const { data } = await db.from("profiles").select("full_name").eq("id", id).maybeSingle();
  return (data?.full_name as string | undefined) ?? null;
}

async function ids(db: SupabaseClient, fn: string, args: Record<string, unknown>): Promise<string[]> {
  const { data, error } = await db.rpc(fn, args);
  if (error) throw new Error(`${fn}: ${error.message}`);
  return ((data ?? []) as Array<{ user_id: string }>).map((r) => r.user_id);
}

const sameMoment = (a: string | null, b: string | null) =>
  (a === null && b === null) || (a !== null && b !== null && new Date(a).getTime() === new Date(b).getTime());

/** What changed, in words ("New time: …", "New venue: …"). */
export function describeChanges(o: EventRow, n: EventRow): string[] {
  const out: string[] = [];
  if (!sameMoment(o.starts_at, n.starts_at) || !sameMoment(o.ends_at, n.ends_at)) out.push(`New time: ${dhakaWhen(n.starts_at)}`);
  if (o.venue !== n.venue) out.push(`New venue: ${n.venue}`);
  if (o.title !== n.title) out.push(`Renamed from ${quote(o.title)}`);
  const oc = o.registration_closes_at ?? null, nc = n.registration_closes_at ?? null;
  const oo = o.registration_opens_at ?? null, no = n.registration_opens_at ?? null;
  if (!sameMoment(oo, no) && no) out.push(`Registration opens: ${dhakaWhen(no)}`);
  if (!sameMoment(oc, nc)) out.push(nc ? `Registration closes: ${dhakaWhen(nc)}` : "Registration deadline removed");
  return out;
}

/** CR-17.2.2: cancelled, postponed, new date or time, new venue → email (opt-in). */
async function queueEmails(
  db: SupabaseClient,
  eventId: string,
  actorId: string | null,
  rows: Array<{ kind: "cancelled" | "postponed" | "time" | "venue"; title: string; details: string }>,
): Promise<number> {
  if (rows.length === 0) return 0;
  const people = (await ids(db, "email_audience", { p_event_id: eventId })).filter((x) => x !== actorId);
  if (people.length === 0) return 0;
  const insert = people.flatMap((u) => rows.map((r) => ({
    user_id: u,
    event_id: eventId,
    kind: r.kind,
    event_title: r.title,
    details: r.details,
  })));
  const { error } = await db.from("email_queue").insert(insert);
  if (error) console.error(`email_queue: ${error.message}`);
  return people.length;
}

/** Inbox rows + pushes for the people who marked an event Interested (CR-17.1.1). */
async function tellAudience(
  db: SupabaseClient,
  people: string[],
  type: NotifType,
  kind: Kind,
  title: string,
  body: string,
  eventId: string | null,
  extra: Record<string, unknown> = {},
): Promise<number> {
  if (people.length === 0) return 0;
  const inboxIds = await insertForUsers(db, people, { type, title, body, eventId, data: extra });
  const r = await sendToPeople(db, people, { kind, title, body, eventId, notificationIds: inboxIds });
  return r.sent;
}

/** "Changes made by co-admins" (B5 admins, spec 9.1). */
async function tellCoAdmins(
  db: SupabaseClient,
  organizerId: string,
  actorId: string | null,
  title: string,
  body: string,
  eventId: string | null,
): Promise<void> {
  if (!actorId) return;   // system changes are not co-admin changes
  const admins = (await ids(db, "organizer_admin_ids", { p_organizer_id: organizerId })).filter((x) => x !== actorId);
  const id = await insertForAudience(db, "organizer_admins", {
    type: "coadmin_change",
    title,
    body,
    eventId,
    data: { actor_id: actorId },
  }, { organizerId });
  if (admins.length > 0) {
    await sendToPeople(db, admins, {
      kind: "coadmin_change",
      title,
      body,
      eventId,
      notificationIds: new Map(admins.map((a) => [a, id])),
    });
  }
}

async function eventChange(db: SupabaseClient, op: string, actorId: string | null, o: EventRow | null, n: EventRow) {
  const org = await organizerName(db, n.organizer_id);

  // CR-05.2.4: an event a Super Admin unpublished and its Admin published
  // again is not new: followers already heard about it, interested people
  // still have it.
  if (o?.status === "draft" && o.unpublished_at) return { kind: "republished" };

  // 1. Published (directly or from a draft) → broadcast to followers.
  if (n.status === "published" && (op === "INSERT" || o?.status === "draft")) {
    const title = `New event: ${n.title}`;
    const body = `${org} · ${dhakaWhen(n.starts_at)}${n.venue ? ` · ${n.venue}` : ""}`;
    const id = await insertForAudience(db, "everyone", {
      type: "new_event",
      title,
      body,
      eventId: n.id,
      data: { actor_id: actorId },
    }, { organizerId: n.organizer_id, categoryId: n.category_id });
    const pushed = await sendNewEventBroadcast({
      id: n.id,
      title,
      body,
      organizerId: n.organizer_id,
      categoryId: n.category_id,
      notificationId: id,
      actorId,
    });
    return { kind: "new_event", pushed };
  }
  if (!o) return { kind: "none" };

  const actor = (await personName(db, actorId)) ?? "Someone";
  const people = (await ids(db, "event_audience", { p_event_id: n.id })).filter((x) => x !== actorId);

  // 2. Cancelled.
  if (n.status === "cancelled" && o.status !== "cancelled") {
    const body = n.status_note ? `Reason: ${n.status_note}` : `${org} cancelled this event.`;
    const sent = await tellAudience(db, people, "event_cancelled", "event_cancelled", `Cancelled: ${n.title}`, body, n.id);
    await tellCoAdmins(db, n.organizer_id, actorId, `${actor} cancelled ${quote(n.title)}`, body, n.id);
    await queueEmails(db, n.id, actorId, [{ kind: "cancelled", title: n.title, details: body }]);
    return { kind: "event_cancelled", people: people.length, sent };
  }

  // 3. Postponed (first time, or moved again).
  const moved = !sameMoment(o.starts_at, n.starts_at) || !sameMoment(o.ends_at, n.ends_at);
  if (n.status === "postponed" && (o.status !== "postponed" || moved)) {
    const body = `New date: ${dhakaWhen(n.starts_at)}${n.status_note ? `. ${n.status_note}` : ""}`;
    const sent = await tellAudience(db, people, "event_postponed", "event_postponed", `Postponed: ${n.title}`, body, n.id);
    await tellCoAdmins(db, n.organizer_id, actorId, `${actor} postponed ${quote(n.title)}`, body, n.id);
    await queueEmails(db, n.id, actorId, [{ kind: "postponed", title: n.title, details: body }]);
    return { kind: "event_postponed", people: people.length, sent };
  }

  // 4. Date, time, venue or title edited.
  const changes = describeChanges(o, n);
  if (changes.length > 0 && (n.status === "published" || n.status === "postponed")) {
    const body = changes.join(" · ");
    const sent = await tellAudience(db, people, "event_updated", "event_updated", `Updated: ${n.title}`, body, n.id);
    await tellCoAdmins(db, n.organizer_id, actorId, `${actor} edited ${quote(n.title)}`, body, n.id);
    const mails: Array<{ kind: "time" | "venue"; title: string; details: string }> = [];
    if (!sameMoment(o.starts_at, n.starts_at) || !sameMoment(o.ends_at, n.ends_at)) {
      mails.push({ kind: "time", title: n.title, details: `New time: ${dhakaWhen(n.starts_at)}` });
    }
    if (o.venue !== n.venue) mails.push({ kind: "venue", title: n.title, details: `New venue: ${n.venue}` });
    await queueEmails(db, n.id, actorId, mails);
    return { kind: "event_updated", people: people.length, sent };
  }
  return { kind: "none" };
}

async function eventDeleted(db: SupabaseClient, actorId: string | null, o: EventRow, recipients: string[]) {
  const org = await organizerName(db, o.organizer_id);
  const actor = (await personName(db, actorId)) ?? "Someone";
  const people = recipients.filter((x) => x !== actorId);
  const body = `${org} removed this event (${dhakaWhen(o.starts_at)}).`;
  // The event no longer exists, so the inbox items carry no link.
  const sent = await tellAudience(db, people, "event_cancelled", "event_cancelled", `Removed: ${o.title}`, body, null, {
    event_title: o.title,
  });
  await tellCoAdmins(db, o.organizer_id, actorId, `${actor} deleted ${quote(o.title)}`, body, null);
  return { kind: "event_deleted", people: people.length, sent };
}

async function newReport(db: SupabaseClient, reportId: string) {
  const { data: report } = await db
    .from("event_reports")
    .select("id, event_id, reporter_id, reason, events(title)")
    .eq("id", reportId)
    .maybeSingle();
  if (!report) return { kind: "none" };
  const eventTitle = ((report.events as unknown as { title: string } | null)?.title) ?? "an event";
  const { data: item } = await db
    .from("notifications")
    .select("id, title, body")
    .eq("type", "new_report")
    .eq("event_id", report.event_id)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  const { data: supers } = await db.from("profiles").select("id").eq("role", "super_admin").eq("status", "active");
  const people = (supers ?? []).map((r: { id: string }) => r.id).filter((x: string) => x !== report.reporter_id);
  const title = (item?.title as string | undefined) ?? `New report: ${eventTitle}`;
  const body = (item?.body as string | undefined) ?? "Open Events → Reported to review it.";
  const r = await sendToPeople(db, people, {
    kind: "new_report",
    title,
    body,
    eventId: report.event_id as string,
    notificationIds: item ? new Map(people.map((p: string) => [p, item.id as string])) : undefined,
  });

  // CR-20.5: the organizer's Admins too, without the reporter.
  const { data: ev } = await db.from("events").select("organizer_id").eq("id", report.event_id).maybeSingle();
  let admins = 0;
  if (ev?.organizer_id) {
    const adminIds = (await ids(db, "organizer_admin_ids", { p_organizer_id: ev.organizer_id }))
      .filter((x) => x !== report.reporter_id);
    const reason = REASONS[report.reason as string] ?? "Reported";
    const id = await insertForAudience(db, "organizer_admins", {
      type: "report_on_event",
      title: `New report on ${eventTitle}: ${reason}`,
      body: "Open My Club → Reports to see it and respond.",
      eventId: report.event_id as string,
    }, { organizerId: ev.organizer_id as string });
    const a = await sendToPeople(db, adminIds, {
      kind: "report_on_event",
      title: `New report on ${eventTitle}: ${reason}`,
      body: "Open My Club → Reports to see it and respond.",
      eventId: report.event_id as string,
      notificationIds: new Map(adminIds.map((p) => [p, id])),
    });
    admins = a.sent;
  }
  return { kind: "new_report", sent: r.sent, admins };
}

const REASONS: Record<string, string> = {
  false_information: "False or wrong information",
  inappropriate: "Inappropriate content",
  spam: "Spam",
  harmful_link: "Harmful link",
  other: "Other",
};

/** CR-20.4: the organizer's Admins hear how the Super Admin decided. */
async function reportOutcome(db: SupabaseClient, reportId: string) {
  const { data: report } = await db
    .from("event_reports")
    .select("id, event_id, status, events(title, organizer_id)")
    .eq("id", reportId)
    .maybeSingle();
  if (!report) return { kind: "none" };
  const ev = report.events as unknown as { title: string; organizer_id: string } | null;
  if (!ev) return { kind: "none" };
  const word = report.status === "closed" ? "closed (resolved)"
    : report.status === "dismissed" ? "dismissed (no problem found)"
    : report.status === "unpublished" ? "handled: the event was unpublished"
    : String(report.status);
  const title = `Report on ${ev.title} ${word}`;
  const body = "A Super Admin reviewed the report.";
  const adminIds = await ids(db, "organizer_admin_ids", { p_organizer_id: ev.organizer_id });
  const id = await insertForAudience(db, "organizer_admins", {
    type: "report_outcome",
    title,
    body,
    eventId: report.event_id as string,
  }, { organizerId: ev.organizer_id });
  const r = await sendToPeople(db, adminIds, {
    kind: "report_outcome",
    title,
    body,
    eventId: report.event_id as string,
    notificationIds: new Map(adminIds.map((p) => [p, id])),
  });
  return { kind: "report_outcome", sent: r.sent };
}

/** CR-04.4: "Message from <organizer>: <event>" to the event's interested people. */
async function organizerMessage(db: SupabaseClient, messageId: string, actorId: string | null) {
  const { data: m } = await db.from("event_messages")
    .select("id, body, event_id, events(title, organizer_id, status)")
    .eq("id", messageId).maybeSingle();
  if (!m) return { kind: "none" };
  const ev = m.events as unknown as { title: string; organizer_id: string; status: string } | null;
  if (!ev || (ev.status !== "published" && ev.status !== "postponed")) return { kind: "none" };
  const org = await organizerName(db, ev.organizer_id);
  const people = (await ids(db, "event_audience", { p_event_id: m.event_id })).filter((p) => p !== actorId);
  if (people.length === 0) return { kind: "organizer_message", people: 0, sent: 0 };
  const title = `Message from ${org}: ${ev.title}`;
  const body = String(m.body);
  const inboxIds = await insertForUsers(db, people, {
    type: "organizer_message",
    title,
    body,
    eventId: m.event_id as string,
    data: { actor_id: actorId },
  });
  const r = await sendToPeople(db, people, {
    kind: "organizer_message",
    title,
    body,
    eventId: m.event_id as string,
    notificationIds: inboxIds,
  });
  return { kind: "organizer_message", people: people.length, sent: r.sent };
}

/** CR-05.3: one Alerts item for everyone and one topic message. */
async function announcement(db: SupabaseClient, announcementId: string, actorId: string | null) {
  const { data: a } = await db.from("announcements").select("id, title, body, link")
    .eq("id", announcementId).maybeSingle();
  if (!a) return { kind: "none" };
  const id = await insertForAudience(db, "everyone", {
    type: "announcement",
    title: String(a.title),
    body: String(a.body),
    data: { link: a.link ?? null, announcement_id: a.id },
  });
  const pushed = await sendAnnouncementBroadcast({
    id: a.id as string,
    title: String(a.title),
    body: String(a.body),
    link: (a.link as string | null) ?? null,
    notificationId: id,
    actorId,
  });
  return { kind: "announcement", pushed };
}

/** CR-05.2.3: the organizer's Admins hear why; interested people do not. */
async function eventUnpublished(db: SupabaseClient, eventId: string, reason: string) {
  const { data: ev } = await db.from("events").select("id, title, organizer_id").eq("id", eventId).maybeSingle();
  if (!ev) return { kind: "none" };
  const title = `Unpublished for review: ${ev.title}`;
  const body = `Reason: ${reason}. Fix the event and publish it again.`;
  const adminIds = await ids(db, "organizer_admin_ids", { p_organizer_id: ev.organizer_id });
  const id = await insertForAudience(db, "organizer_admins", {
    type: "report_outcome",
    title,
    body,
    eventId,
  }, { organizerId: ev.organizer_id as string });
  const r = await sendToPeople(db, adminIds, {
    kind: "report_outcome",
    title,
    body,
    eventId,
    notificationIds: new Map(adminIds.map((p) => [p, id])),
  });
  return { kind: "event_unpublished", sent: r.sent };
}

serve(async (req) => {
  const db = adminClient();
  await requireCronSecret(req, db);
  const body = await req.json().catch(() => ({})) as Record<string, unknown>;
  const actorId = typeof body.actor_id === "string" ? body.actor_id : null;
  switch (body.kind) {
    case "event_change":
      if (!body.new) return json({ error: "Missing event." }, 400);
      return json(await eventChange(db, String(body.op ?? "UPDATE"), actorId, (body.old ?? null) as EventRow | null,
        body.new as EventRow));
    case "event_deleted":
      if (!body.old) return json({ error: "Missing event." }, 400);
      return json(await eventDeleted(db, actorId, body.old as EventRow,
        Array.isArray(body.recipients) ? (body.recipients as string[]) : []));
    case "new_report":
      if (typeof body.report_id !== "string") return json({ error: "Missing report." }, 400);
      return json(await newReport(db, body.report_id));
    case "report_outcome":
      if (typeof body.report_id !== "string") return json({ error: "Missing report." }, 400);
      return json(await reportOutcome(db, body.report_id));
    case "organizer_message":
      if (typeof body.message_id !== "string") return json({ error: "Missing message." }, 400);
      return json(await organizerMessage(db, body.message_id, actorId));
    case "announcement":
      if (typeof body.announcement_id !== "string") return json({ error: "Missing announcement." }, 400);
      return json(await announcement(db, body.announcement_id, actorId));
    case "event_unpublished":
      if (typeof body.event_id !== "string") return json({ error: "Missing event." }, 400);
      return json(await eventUnpublished(db, body.event_id, String(body.reason ?? "")));
    default:
      return json({ error: "Unknown kind." }, 400);
  }
});
