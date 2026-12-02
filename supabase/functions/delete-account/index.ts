// ════════════════════════════════════════════════════════════════════════
// Edge Function: delete-account  (backend spec 4.10, R2.12, Google Play
// account-deletion requirement)
//
// Called by the signed-in person from Settings → Delete account with
// { "confirm": "DELETE" }. Deletes the profile — Interested marks, ratings and
// comments (CR-03.6), deleted-
// alert records, staff details, follows, notification settings, phones,
// consent records and inbox rows go with it — and then the sign-in account itself. Events the person
// posted as an admin stay until they expire (created_by becomes empty).
// The Original Super Admin must transfer that status first.
//
// Deploy:  supabase functions deploy delete-account --no-verify-jwt --use-api
// ════════════════════════════════════════════════════════════════════════
import { adminClient, fail, json, logActivity, requireCaller, serve } from "../_shared/common.ts";

serve(async (req) => {
  const db = adminClient();
  const me = await requireCaller(req, db);
  const body = await req.json().catch(() => ({})) as Record<string, unknown>;
  if (body.confirm !== "DELETE") fail(400, 'Type DELETE to confirm.');
  if (me.is_original_super_admin) {
    fail(409, "You are the Original Super Admin. Transfer that status to another Super Admin first " +
      "(Settings → Super Admins), then delete this account.");
  }

  // 1. The profile and everything that belongs only to it (cascades).
  const { error: pe } = await db.from("profiles").delete().eq("id", me.id);
  if (pe) {
    console.error("profile delete failed", pe.message);
    fail(500, "Your account could not be deleted. Please try again or contact support.");
  }

  // 2. The sign-in account. If this fails, the account has no profile left
  //    and the nightly clean-up removes it within a day (spec 4.3).
  const { error: ae } = await db.auth.admin.deleteUser(me.id);
  if (ae) console.error("auth delete failed (nightly clean-up will retry)", ae.message);

  // 3. Accountability for staff accounts only; a User's name is not kept.
  const staff = me.role !== "user";
  await logActivity(db, null, "account.deleted", "profile", null,
    staff ? `${me.full_name} (${me.role === "admin" ? "Admin" : "Super Admin"})` : "A User", {})
    .catch((e) => console.error("activity log", e));

  return json({ ok: true });
});
