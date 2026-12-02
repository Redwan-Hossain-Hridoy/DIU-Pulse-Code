// ════════════════════════════════════════════════════════════════════════
// Edge Function: email  (CR-17.2 — opt-in emails for major changes)
//
//   POST {"task":"send"} with the cron secret   every 5 minutes (job send-emails)
//        Sends queued emails through Brevo: one email per person and event for
//        all changes within 15 minutes; stops at email_daily_budget (counted
//        as skipped); push and inbox are not affected.
//   GET or POST ?u=<user id>&t=<token>          the "Turn off these emails" link
//        (also the List-Unsubscribe one-click target). Answers in plain text,
//        because Supabase functions on the free domain cannot serve web pages
//        (your decision D-1.1-6).
//
// Secrets (Edge Functions → Secrets): BREVO_API_KEY (required to send),
// EMAIL_SENDER (optional, default hossain78.cse@gmail.com).
// Deploy:  supabase functions deploy email --no-verify-jwt --use-api
// ════════════════════════════════════════════════════════════════════════
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { adminClient, HttpError, json, requireCronSecret } from "../_shared/common.ts";
import { bodyFor, dueGroups, linkToken, type QueueRow, sameToken, subjectFor } from "./lib.ts";

const text = (body: string, status = 200) =>
  new Response(body, { status, headers: { "Content-Type": "text/plain; charset=utf-8" } });

async function signingKey(db: SupabaseClient): Promise<string> {
  const { data, error } = await db.rpc("email_link_key");
  if (error || typeof data !== "string" || data.length < 32) throw new HttpError(500, "Email link key is missing.");
  return data;
}

function offUrl(userId: string, token: string): string {
  const base = (Deno.env.get("SUPABASE_URL") ?? "").replace(/\/$/, "");
  return `${base}/functions/v1/email?u=${encodeURIComponent(userId)}&t=${token}`;
}

async function turnOff(db: SupabaseClient, url: URL): Promise<Response> {
  const u = url.searchParams.get("u") ?? "";
  const t = url.searchParams.get("t") ?? "";
  if (!/^[0-9a-f-]{36}$/i.test(u) || !/^[0-9a-f]{64}$/i.test(t)) {
    return text("This link is not complete. Open DIU Pulse → Settings → Notification settings to turn email alerts off.", 400);
  }
  const expected = await linkToken(await signingKey(db), u.toLowerCase());
  if (!sameToken(expected, t.toLowerCase())) {
    return text("This link is not valid. Open DIU Pulse → Settings → Notification settings to turn email alerts off.", 400);
  }
  const { error } = await db.rpc("turn_off_email_alerts", { p_user: u });
  if (error) {
    console.error("turn_off_email_alerts", error.message);
    return text("Something went wrong. Please try again in a moment.", 500);
  }
  return text(
    "DIU Pulse event emails are now turned off.\n\n" +
      "You will still see changes in the app. To get emails again, open DIU Pulse → Settings → " +
      "Notification settings → Email for major changes.",
  );
}

async function sendMail(to: string, name: string, subject: string, body: { text: string; html: string }, off: string) {
  const key = Deno.env.get("BREVO_API_KEY");
  if (!key) return "no_key" as const;
  const sender = Deno.env.get("EMAIL_SENDER") ?? "hossain78.cse@gmail.com";
  const res = await fetch("https://api.brevo.com/v3/smtp/email", {
    method: "POST",
    headers: { "api-key": key, "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({
      sender: { name: "DIU Pulse", email: sender },
      to: [{ email: to, name }],
      subject,
      textContent: body.text,
      htmlContent: body.html,
      headers: {
        "List-Unsubscribe": `<${off}>`,
        "List-Unsubscribe-Post": "List-Unsubscribe=One-Click",
      },
    }),
  });
  if (!res.ok) {
    console.error("brevo", res.status, (await res.text()).slice(0, 300));
    return "error" as const;
  }
  return "ok" as const;
}

async function sendQueued(db: SupabaseClient) {
  const now = new Date();
  const { data, error } = await db.from("email_queue")
    .select("id, user_id, event_id, kind, event_title, details, created_at")
    .is("sent_at", null).eq("skipped", false).order("created_at").limit(500);
  if (error) throw new Error(`email_queue: ${error.message}`);
  const groups = dueGroups((data ?? []) as QueueRow[], now);
  if (groups.length === 0) return { due: 0, sent: 0, skipped: 0 };

  const { data: cfg } = await db.from("app_config").select("value").eq("key", "email_daily_budget").maybeSingle();
  const budget = Number(cfg?.value ?? 200);
  const today = new Date(now.getTime() + 6 * 3600000).toISOString().slice(0, 10);
  const { data: counts } = await db.from("email_daily_counts").select("sent").eq("day", today).maybeSingle();
  let used = Number(counts?.sent ?? 0);

  const userIds = [...new Set(groups.map((g) => g[0].user_id))];
  const { data: people } = await db.from("profiles").select("id, full_name, email, status").in("id", userIds);
  const byId = new Map((people ?? []).map((p: { id: string; full_name: string; email: string; status: string }) => [p.id, p]));
  const key = await signingKey(db);

  let sent = 0, skipped = 0;
  for (const g of groups) {
    const ids = g.map((r) => r.id);
    const person = byId.get(g[0].user_id);
    let outcome: "ok" | "error" | "no_key" | "budget" | "gone" = "gone";
    if (person && person.status === "active") {
      if (used >= budget) {
        outcome = "budget";
      } else {
        const off = offUrl(person.id, await linkToken(key, person.id));
        outcome = await sendMail(person.email, person.full_name, subjectFor(g), bodyFor(g, person.full_name, off), off);
      }
    }
    if (outcome === "ok") {
      used++;
      sent++;
      await db.from("email_queue").update({ sent_at: new Date().toISOString() }).in("id", ids);
    } else if (outcome === "error") {
      // Left in the queue: tried again on the next run; dropped after 7 days.
    } else {
      skipped++;
      await db.from("email_queue").update({ skipped: true }).in("id", ids);
    }
  }
  const { error: ce } = await db.rpc("count_email", { p_sent: sent, p_skipped: skipped });
  if (ce) console.error("count_email", ce.message);
  return { due: groups.length, sent, skipped };
}

Deno.serve(async (req) => {
  const db = adminClient();
  const url = new URL(req.url);
  try {
    if (url.searchParams.has("u")) return await turnOff(db, url);
    if (req.method !== "POST") return text("Not found.", 404);
    await requireCronSecret(req, db);
    const body = await req.json().catch(() => ({})) as Record<string, unknown>;
    if (body.task === "send") return json({ task: "send", ...(await sendQueued(db)) });
    return json({ error: "Unknown task." }, 400);
  } catch (e) {
    if (e instanceof HttpError) return json({ error: e.message }, e.status);
    console.error(e);
    return json({ error: "The server could not complete this request." }, 500);
  }
});
