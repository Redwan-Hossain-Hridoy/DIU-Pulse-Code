import { assert, assertEquals } from "jsr:@std/assert@1";
import { bodyFor, dueGroups, linkToken, type QueueRow, sameToken, subjectFor } from "../email/lib.ts";

const row = (min: number, kind: QueueRow["kind"], details: string, user = "u1", event = "e1"): QueueRow => ({
  id: crypto.randomUUID(),
  user_id: user,
  event_id: event,
  kind,
  event_title: "CPC Hackathon",
  details,
  created_at: new Date(Date.UTC(2026, 10, 19, 10, min)).toISOString(),
});

Deno.test("changes within 15 minutes become one email (CR-17.2.3)", () => {
  const now = new Date(Date.UTC(2026, 10, 19, 10, 20));
  const rows = [row(0, "time", "New time: Fri 3:00 PM"), row(14, "venue", "New venue: Hall B"), row(15, "time", "x", "u2")];
  const due = dueGroups(rows, now);
  assertEquals(due.length, 1, "u2's change is not 15 minutes old yet");
  assertEquals(due[0].length, 2);
  assertEquals(subjectFor(due[0]), "Changed: CPC Hackathon");
  const b = bodyFor(due[0], "Ayesha", "https://x/functions/v1/email?u=1&t=2");
  assert(b.text.includes("New venue: Hall B") && b.text.includes("New time: Fri 3:00 PM"));
  assert(b.text.includes("Turn off these emails: https://x/functions/v1/email?u=1&t=2"));
});

Deno.test("cancellation wins the subject; text is escaped in HTML", () => {
  const g = [row(0, "time", "New time"), row(1, "cancelled", "Reason: <rain>")];
  assertEquals(subjectFor(g), "Cancelled: CPC Hackathon");
  assert(bodyFor(g, "A&B", "u").html.includes("Reason: &lt;rain&gt;"));
  assert(bodyFor(g, "A&B", "u").html.includes("Hi A&amp;B"));
});

Deno.test("turn-off tokens are per person and checked in constant time", async () => {
  const key = "k".repeat(64);
  const a = await linkToken(key, "11111111-1111-1111-1111-111111111111");
  const b = await linkToken(key, "22222222-2222-2222-2222-222222222222");
  assertEquals(a.length, 64);
  assert(a !== b);
  assert(sameToken(a, a) && !sameToken(a, b) && !sameToken(a, a.slice(1)));
});
