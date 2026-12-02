// Unit tests for the notification rules (spec 9.3, 9.12) and Dhaka dates.
// Run:  deno test supabase/functions/tests/
import { assert, assertEquals } from "jsr:@std/assert@1";
import { dhakaDayDiff, dhakaTime, dhakaWhen } from "../_shared/common.ts";
import { allowed, defaultPrefs, inQuietHours, type Prefs } from "../_shared/push.ts";

const base = (over: Partial<Prefs> = {}): Prefs => ({ ...defaultPrefs("u"), ...over });

Deno.test("quiet hours 23:00–07:00 Dhaka", () => {
  const p = base();
  assert(inQuietHours(p, new Date("2026-10-20T17:30:00Z")), "23:30 Dhaka is quiet");
  assert(inQuietHours(p, new Date("2026-10-20T00:59:00Z")), "06:59 Dhaka is quiet");
  assert(!inQuietHours(p, new Date("2026-10-20T01:00:00Z")), "07:00 Dhaka is not quiet");
  assert(!inQuietHours(p, new Date("2026-10-20T14:00:00Z")), "20:00 Dhaka is not quiet");
  assert(!inQuietHours(base({ quiet_enabled: false }), new Date("2026-10-20T18:00:00Z")), "switched off");
  const day = base({ quiet_start: "13:00:00", quiet_end: "15:00:00" });
  assert(inQuietHours(day, new Date("2026-10-20T07:30:00Z")), "13:30 Dhaka inside a daytime window");
  assert(!inQuietHours(day, new Date("2026-10-20T09:30:00Z")), "15:30 Dhaka outside it");
});

Deno.test("frequency levels (spec 9.12)", () => {
  const all = base();
  const important = base({ frequency: "important" });
  const minimal = base({ frequency: "minimal" });
  assert(allowed("event_updated", all));
  assert(!allowed("event_updated", important), "updates only on All");
  assert(allowed("new_event", important, true), "followed organizer on Important");
  assert(!allowed("new_event", important, false), "other organizers not on Important");
  assert(!allowed("new_event", minimal, true));
  assert(allowed("event_cancelled", minimal), "cancellations always");
  assert(allowed("reminder_1h", minimal), "1-hour reminder on Minimal");
  assert(!allowed("reminder_1d", minimal), "1-day reminder not on Minimal");
  assert(!allowed("reminder_1h", base({ reminder_1h: false })));
  assert(!allowed("event_cancelled", base({ master: false })), "master switch wins");
  assert(!allowed("event_cancelled", base({ cancellations: false })));
  assert(!allowed("new_report", base({ super_new_reports: false })));
  assert(allowed("account_change", minimal));
});

Deno.test("Dhaka formatting", () => {
  assertEquals(dhakaTime("2026-10-24T09:00:00Z"), "3:00 PM");
  assertEquals(dhakaTime("2026-10-24T18:05:00Z"), "12:05 AM");
  assertEquals(dhakaWhen("2026-10-24T09:00:00Z"), "Sat, 24 Oct · 3:00 PM");
  assertEquals(dhakaDayDiff("2026-10-24T17:00:00Z", "2026-10-24T19:00:00Z"), 1, "23:00 → 01:00 next day in Dhaka");
  assertEquals(dhakaDayDiff("2026-10-24T03:00:00Z", "2026-10-24T09:00:00Z"), 0);
});

Deno.test("Phase 3 kinds: organizer messages and feedback requests (CR-04.4.3, CR-03.6.1, CR-17.3)", () => {
  const all = base();
  const important = base({ frequency: "important" });
  const minimal = base({ frequency: "minimal" });
  assert(allowed("organizer_message", all));
  assert(allowed("organizer_message", important), "organizer messages are on Important");
  assert(!allowed("organizer_message", minimal), "but not on Minimal");
  assert(!allowed("organizer_message", base({ updates: false })), "they follow the Event updates switch");
  assert(!allowed("organizer_message", base({ master: false })));
  assert(allowed("feedback_request", important));
  assert(!allowed("feedback_request", minimal));
});
