// Shared helpers for DIU Pulse Edge Functions (backend spec section 12).
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";

export const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

/** JSON response. Errors use `{ error: "message for the user" }`. */
export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

export class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

export const fail = (status: number, message: string): never => {
  throw new HttpError(status, message);
};

/**
 * The project's secret key, only ever used inside Edge Functions
 * (spec 3.3). New projects expose SUPABASE_SECRET_KEYS (JSON), older ones
 * SUPABASE_SERVICE_ROLE_KEY; SERVICE_KEY can be set by hand as a fallback.
 */
export function serviceKey(): string {
  const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (keys) {
    try {
      const parsed = JSON.parse(keys) as Record<string, string>;
      const value = parsed["default"] ?? Object.values(parsed)[0];
      if (value) return value;
    } catch {
      // fall through
    }
  }
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SERVICE_KEY");
  if (!key) throw new HttpError(500, "Server key is not configured.");
  return key;
}

export function adminClient(): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, serviceKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export interface CallerProfile {
  id: string;
  role: "user" | "admin" | "super_admin";
  status: "active" | "suspended";
  full_name: string;
  email: string;
  is_original_super_admin: boolean;
}

/** Reads the caller from the Authorization header and loads their profile. */
export async function requireCaller(req: Request, db: SupabaseClient): Promise<CallerProfile> {
  const auth = req.headers.get("Authorization") ?? "";
  const token = auth.replace(/^Bearer\s+/i, "").trim();
  if (!token) fail(401, "Please sign in again.");
  const { data, error } = await db.auth.getUser(token);
  if (error || !data?.user) fail(401, "Your session has expired. Please sign in again.");
  const { data: profile } = await db
    .from("profiles")
    .select("id, role, status, full_name, email, is_original_super_admin")
    .eq("id", data!.user!.id)
    .maybeSingle();
  if (!profile) fail(403, "Please complete your profile first.");
  if (profile!.status !== "active") fail(403, "This account is suspended. Contact support.");
  return profile as CallerProfile;
}

/**
 * Database triggers and scheduled jobs call functions with a random shared
 * secret, never a user token (decision D7). The secret lives in Supabase
 * Vault as "cron_key" (created by migration 9) and is checked through the
 * service-role-only database function verify_cron_key(). A function secret
 * CRON_SECRET, if set, is accepted as well (useful for manual tests).
 */
export async function requireCronSecret(req: Request, db: SupabaseClient): Promise<void> {
  const got = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (got.length < 32) fail(401, "Not allowed.");
  const manual = Deno.env.get("CRON_SECRET");
  if (manual && manual.length >= 32 && timingSafeEqual(got, manual)) return;
  const { data, error } = await db.rpc("verify_cron_key", { p_key: got });
  if (error) {
    console.error("verify_cron_key failed", error.message);
    fail(500, "Server is not configured.");
  }
  if (data !== true) fail(401, "Not allowed.");
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/** Splits a list into chunks (keeps PostgREST "in" filters short). */
export function chunks<T>(list: T[], size: number): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < list.length; i += size) out.push(list.slice(i, i + size));
  return out;
}

// ── Dates in Asia/Dhaka (UTC+6, no daylight saving) ─────────────────────

const DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

function dhaka(iso: string | Date): Date {
  const d = typeof iso === "string" ? new Date(iso) : iso;
  return new Date(d.getTime() + 6 * 3600 * 1000);
}

/** "3:00 PM" */
export function dhakaTime(iso: string | Date): string {
  const d = dhaka(iso);
  const h = d.getUTCHours(), m = d.getUTCMinutes();
  return `${h % 12 === 0 ? 12 : h % 12}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
}

/** "Sat, 24 Oct · 3:00 PM" */
export function dhakaWhen(iso: string | Date): string {
  const d = dhaka(iso);
  return `${DAYS[d.getUTCDay()]}, ${d.getUTCDate()} ${MONTHS[d.getUTCMonth()]} · ${dhakaTime(iso)}`;
}

/** Whole days between the Dhaka calendar dates of two moments. */
export function dhakaDayDiff(from: string | Date, to: string | Date): number {
  const a = dhaka(from), b = dhaka(to);
  const da = Date.UTC(a.getUTCFullYear(), a.getUTCMonth(), a.getUTCDate());
  const db = Date.UTC(b.getUTCFullYear(), b.getUTCMonth(), b.getUTCDate());
  return Math.round((db - da) / 86400000);
}

export async function logActivity(
  db: SupabaseClient,
  actor: { id: string; full_name: string } | null,
  action: string,
  targetType: string,
  targetId: string | null,
  targetLabel: string,
  details: Record<string, unknown> = {},
): Promise<void> {
  await db.from("activity_log").insert({
    actor_id: actor?.id ?? null,
    actor_name: actor?.full_name ?? "System",
    action,
    target_type: targetType,
    target_id: targetId,
    target_label: targetLabel.slice(0, 200),
    details,
  });
}

/** Wraps a handler with CORS, method check and error → JSON mapping. */
export function serve(handler: (req: Request) => Promise<Response>): void {
  Deno.serve(async (req) => {
    if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
    if (req.method !== "POST") return json({ error: "Use POST." }, 405);
    try {
      return await handler(req);
    } catch (e) {
      if (e instanceof HttpError) return json({ error: e.message }, e.status);
      console.error(e);
      return json({ error: "The server could not complete this request. Please try again." }, 500);
    }
  });
}

// ── Validation (same rules as the app and the database) ─────────────────

export const ALLOWED_DOMAINS = ["diu.edu.bd", "s.diu.edu.bd", "daffodilvarsity.edu.bd", "hrdi.ac"];

export function str(v: unknown, field: string, min: number, max: number): string {
  const s = typeof v === "string" ? v.trim() : "";
  if (s.length < min || s.length > max) fail(400, `${field} must be ${min}–${max} characters.`);
  return s;
}

export function optStr(v: unknown, max: number): string | null {
  const s = typeof v === "string" ? v.trim() : "";
  return s.length === 0 ? null : s.slice(0, max);
}

export function uuid(v: unknown, field: string): string {
  const s = typeof v === "string" ? v.trim() : "";
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s)) fail(400, `${field} is missing.`);
  return s;
}

export function diuEmail(v: unknown): string {
  const e = (typeof v === "string" ? v : "").trim().toLowerCase();
  if (!/^[a-z0-9._%+\-]+@[a-z0-9.\-]+\.[a-z]{2,}$/.test(e)) fail(400, "Enter a valid email address.");
  if (!ALLOWED_DOMAINS.includes(e.split("@")[1])) {
    fail(400, "Please use an official DIU email address (@diu.edu.bd, @s.diu.edu.bd, @daffodilvarsity.edu.bd or @hrdi.ac).");
  }
  return e;
}

export function password(v: unknown): string {
  const p = typeof v === "string" ? v : "";
  if (p.length < 8 || !/[A-Za-z]/.test(p) || !/[0-9]/.test(p) || /\s/.test(p)) {
    fail(400, "The password must be at least 8 characters with letters and digits (no spaces).");
  }
  return p;
}

export function mobile(v: unknown): string {
  const m = (typeof v === "string" ? v : "").trim();
  if (!/^01[0-9]{9}$/.test(m)) fail(400, "The mobile number must be 11 digits starting with 01.");
  return m;
}

export function idNumber(v: unknown, employee: boolean): string {
  const id = (typeof v === "string" ? v : "").trim();
  const ok = employee ? /^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$/.test(id) : /^[0-9]+(-[0-9]+)*$/.test(id);
  if (id.length < 4 || id.length > 20 || !ok) {
    fail(400, employee
      ? "The Employee ID must be 4–20 letters, digits and single hyphens."
      : "The Student ID must be 4–20 digits and single hyphens.");
  }
  return id;
}
