// ════════════════════════════════════════════════════════════════════════
// DIU Pulse · Edge Function "admin-accounts" (backend spec 4.8 and 12)
//
// Every Admin / Super Admin change goes through here. The function checks
// the caller's session and role FIRST, then uses the secret key, writes the
// Activity Log and tells the affected people (inbox, and push from Stage 9).
//
// v1.1 (CR-12, CR-22.2): Users have no staff details, so "Create new Admin"
// and every promotion take the full staff form (type first). The database
// refuses a staff account without complete details (profiles_staff_details)
// and clears them when a role goes back to User (profiles_role_change).
//
// Deploy:  supabase functions deploy admin-accounts --no-verify-jwt
// Called by the app with:  { action: "...", ...fields }
// ════════════════════════════════════════════════════════════════════════
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import {
  adminClient,
  type CallerProfile,
  diuEmail,
  fail,
  idNumber,
  json,
  logActivity,
  mobile,
  password,
  requireCaller,
  serve,
  str,
  uuid,
} from "../_shared/common.ts";
import { toSuperAdmins, toUser } from "../_shared/inbox.ts";
import { installPush } from "../_shared/push.ts";

installPush();

type Body = Record<string, unknown>;

interface StaffFields {
  person_type: "student" | "employee";
  full_name: string;
  mobile: string;
  id_number: string;
  department_id: string | null;
  office_or_department: string | null;
  designation: string | null;
}

async function staffFields(db: SupabaseClient, b: Body): Promise<StaffFields> {
  const personType = b.person_type === "employee" ? "employee" : b.person_type === "student" ? "student" : null;
  if (!personType) fail(400, "Choose Student or Employee.");
  const employee = personType === "employee";
  const fields: StaffFields = {
    person_type: personType!,
    full_name: str(b.full_name, "Full name", 3, 80),
    mobile: mobile(b.mobile),
    id_number: idNumber(b.id_number, employee),
    department_id: null,
    office_or_department: null,
    designation: null,
  };
  if (employee) {
    fields.office_or_department = str(b.office, "Office / Department", 2, 120);
    fields.designation = str(b.designation, "Designation", 2, 80);
  } else {
    const dep = uuid(b.department_id, "Department");
    const { data } = await db.from("departments").select("id").eq("id", dep).maybeSingle();
    if (!data) fail(400, "Choose a department from the list.");
    fields.department_id = dep;
  }
  return fields;
}

async function idTaken(db: SupabaseClient, id: string, exceptProfile?: string): Promise<boolean> {
  // CR-12.6.2: IDs are unique among staff accounts (Users have none).
  let q = db.from("profiles").select("id").ilike("id_number", id).eq("is_original_super_admin", false).neq("role", "user");
  if (exceptProfile) q = q.neq("id", exceptProfile);
  const { data } = await q.limit(1);
  return (data ?? []).length > 0;
}

async function organizer(db: SupabaseClient, id: unknown): Promise<{ id: string; name: string }> {
  const orgId = uuid(id, "Organizer");
  const { data } = await db.from("organizers").select("id, name").eq("id", orgId).maybeSingle();
  if (!data) fail(404, "This organizer no longer exists.");
  return data as { id: string; name: string };
}

async function profileById(db: SupabaseClient, id: unknown) {
  const pid = uuid(id, "Account");
  const { data } = await db
    .from("profiles")
    .select("id, role, status, full_name, email, is_original_super_admin")
    .eq("id", pid)
    .maybeSingle();
  if (!data) fail(404, "This account no longer exists.");
  return data as CallerProfile;
}

async function profileByEmail(db: SupabaseClient, email: string) {
  const { data } = await db
    .from("profiles")
    .select("id, role, status, full_name, email, is_original_super_admin, person_type, id_number, mobile, " +
      "department_id, office_or_department, designation, departments(name)")
    .eq("email", email)
    .maybeSingle();
  return data as (CallerProfile & {
    person_type: string | null;
    id_number: string | null;
    mobile: string | null;
    department_id: string | null;
    office_or_department: string | null;
    designation: string | null;
    departments: { name: string } | null;
  }) | null;
}

/** Creates the Auth user (confirmed, with the Super Admin's password) and the profile. */
async function createAccount(
  db: SupabaseClient,
  b: Body,
  role: "admin" | "super_admin",
): Promise<{ id: string; full_name: string; email: string }> {
  const email = diuEmail(b.email);
  const pw = password(b.password);
  const fields = await staffFields(db, b);
  if (await profileByEmail(db, email)) {
    fail(409, 'This email already has an account. Use "Promote existing User" instead.');
  }
  if (await idTaken(db, fields.id_number)) {
    fail(409, "This ID already belongs to another staff account.");
  }
  // Spec 4.8 (updated): the account works immediately — no activation code.
  const { data: created, error } = await db.auth.admin.createUser({
    email,
    password: pw,
    email_confirm: true,
  });
  if (error || !created?.user) {
    const msg = (error?.message ?? "").toLowerCase();
    if (msg.includes("already") || msg.includes("exists")) {
      fail(409, "This email is already registered. Ask the person to sign in, then promote the account.");
    }
    if (msg.includes("password")) fail(400, "The password does not meet the rules (8+ characters, at least one letter and one digit).");
    fail(400, `The account could not be created: ${error?.message ?? "unknown error"}`);
  }
  const userId = created!.user!.id;
  const { error: pErr } = await db.from("profiles").insert({ id: userId, role, email, ...fields });
  if (pErr) {
    await db.auth.admin.deleteUser(userId); // roll back the half-created account
    if (pErr.code === "23505") fail(409, "This ID or email already belongs to an account.");
    fail(400, `The profile could not be saved: ${pErr.message}`);
  }
  return { id: userId, full_name: fields.full_name, email };
}

async function assignOrganizer(db: SupabaseClient, adminId: string, organizerId: string, by: string) {
  const { error } = await db.from("organizer_admins").upsert({
    admin_id: adminId,
    organizer_id: organizerId,
    assigned_by: by,
    assigned_at: new Date().toISOString(),
  });
  if (error) fail(400, `Could not assign the organizer: ${error.message}`);
}

// ── Actions ─────────────────────────────────────────────────────────────

const handlers: Record<string, (db: SupabaseClient, me: CallerProfile, b: Body) => Promise<unknown>> = {
  // Find an existing account before promoting it (R2.10).
  async lookup_user(db, _me, b) {
    const email = String(b.email ?? "").trim().toLowerCase();
    const p = await profileByEmail(db, email);
    if (!p) return { user: null };
    return {
      user: {
        id: p.id,
        full_name: p.full_name,
        email: p.email,
        role: p.role,
        person_type: p.person_type,
        id_number: p.id_number,
        department_or_office: p.departments?.name ?? p.office_or_department ?? "",
        // Staff details already on file (Admins becoming Super Admins), so
        // the promote form can be filled in. Users have none (CR-12).
        mobile: p.mobile,
        department_id: p.department_id,
        office_or_department: p.office_or_department,
        designation: p.designation,
      },
    };
  },

  async create_admin(db, me, b) {
    const org = await organizer(db, b.organizer_id);
    const acc = await createAccount(db, b, "admin");
    await assignOrganizer(db, acc.id, org.id, me.id);
    await logActivity(db, me, "admin.created", "profile", acc.id, acc.full_name, { organizer: org.name });
    await toSuperAdmins(db, {
      type: "admin_change",
      title: "New Admin added",
      body: `${me.full_name} added ${acc.full_name} as Admin of ${org.name}.`,
      data: { actor_id: me.id },
    });
    return { id: acc.id };
  },

  async promote_user(db, me, b) {
    const org = await organizer(db, b.organizer_id);
    const p = await profileByEmail(db, String(b.email ?? "").trim().toLowerCase());
    if (!p) fail(404, "No account exists for this email. Create a new admin account instead.");
    if (p!.role !== "user") fail(409, "This account is already an Admin or Super Admin.");
    if (p!.status !== "active") fail(409, "This account is suspended. Reactivate it first.");
    // CR-12.3.1: refused until every staff detail is filled in.
    const fields = await staffFields(db, b);
    if (await idTaken(db, fields.id_number, p!.id)) fail(409, "This ID already belongs to another staff account.");
    const { error } = await db.from("profiles").update({ ...fields, role: "admin" }).eq("id", p!.id);
    if (error) fail(400, error.code === "23505" ? "This ID already belongs to another staff account." : error.message);
    await assignOrganizer(db, p!.id, org.id, me.id);
    await logActivity(db, me, "admin.promoted", "profile", p!.id, p!.full_name, { organizer: org.name });
    await toUser(db, p!.id, {
      type: "account_change",
      title: `You are now an Admin of ${org.name}`,
      body: "Sign in through the Admin Portal to manage your organizer's events. Your Interested events stay with you.",
      data: { actor_id: me.id },
    });
    await toSuperAdmins(db, {
      type: "admin_change",
      title: "Admin promoted",
      body: `${me.full_name} made ${p!.full_name} an Admin of ${org.name}.`,
      data: { actor_id: me.id },
    });
    return { id: p!.id };
  },

  async update_staff(db, me, b) {
    const target = await profileById(db, b.profile_id);
    if (target.role === "user") fail(400, "Only Admin and Super Admin details are edited here.");
    if (target.role === "super_admin" && !me.is_original_super_admin && target.id !== me.id) {
      fail(403, "Only the Original Super Admin can edit other Super Admins.");
    }
    const fields = await staffFields(db, b);
    if (await idTaken(db, fields.id_number, target.id)) fail(409, "This ID already belongs to another account.");
    const { error } = await db.from("profiles").update(fields).eq("id", target.id);
    if (error) fail(400, error.code === "23505" ? "This ID already belongs to another account." : error.message);
    if (target.role === "admin" && b.organizer_id) {
      const org = await organizer(db, b.organizer_id);
      await assignOrganizer(db, target.id, org.id, me.id);
    }
    await logActivity(db, me, "admin.updated", "profile", target.id, fields.full_name);
    return { id: target.id };
  },

  async remove_admin(db, me, b) {
    const target = await profileById(db, b.profile_id);
    if (target.role !== "admin") fail(400, "This account is not an Admin.");
    const { data: link } = await db.from("organizer_admins").select("organizers(name)").eq("admin_id", target.id).maybeSingle();
    await db.from("organizer_admins").delete().eq("admin_id", target.id);
    const { error } = await db.from("profiles").update({ role: "user" }).eq("id", target.id);
    if (error) fail(400, error.message);
    const orgName = (link as { organizers?: { name?: string } } | null)?.organizers?.name ?? "";
    await logActivity(db, me, "admin.role_removed", "profile", target.id, target.full_name, { organizer: orgName });
    await toUser(db, target.id, {
      type: "account_change",
      title: "Your Admin role was removed",
      body: "Your account is now a User account. Sign in through the User Portal.",
      data: { actor_id: me.id },
    });
    await toSuperAdmins(db, {
      type: "admin_change",
      title: "Admin removed",
      body: `${me.full_name} removed the Admin role of ${target.full_name}${orgName ? ` (${orgName})` : ""}.`,
      data: { actor_id: me.id },
    });
    return { id: target.id };
  },

  async create_super_admin(db, me, b) {
    requireOriginal(me);
    const acc = await createAccount(db, b, "super_admin");
    await logActivity(db, me, "super_admin.created", "profile", acc.id, acc.full_name);
    await toSuperAdmins(db, {
      type: "admin_change",
      title: "New Super Admin",
      body: `${me.full_name} added ${acc.full_name} as Super Admin.`,
      data: { actor_id: me.id },
    });
    return { id: acc.id };
  },

  async promote_super_admin(db, me, b) {
    requireOriginal(me);
    const p = await profileByEmail(db, String(b.email ?? "").trim().toLowerCase());
    if (!p) fail(404, "No account exists for this email. Create a new Super Admin account instead.");
    if (p!.role === "super_admin") fail(409, "This account is already a Super Admin.");
    if (p!.status !== "active") fail(409, "This account is suspended. Reactivate it first.");
    // CR-12.3.1 / CR-22.3: the same type-first staff form as for Admins.
    const fields = await staffFields(db, b);
    if (await idTaken(db, fields.id_number, p!.id)) fail(409, "This ID already belongs to another staff account.");
    const { error } = await db.from("profiles").update({ ...fields, role: "super_admin" }).eq("id", p!.id);
    if (error) fail(400, error.code === "23505" ? "This ID already belongs to another staff account." : error.message);
    await db.from("organizer_admins").delete().eq("admin_id", p!.id);
    await logActivity(db, me, "super_admin.promoted", "profile", p!.id, p!.full_name);
    await toUser(db, p!.id, {
      type: "account_change",
      title: "You are now a Super Admin",
      body: "Sign in through the Admin Portal to manage organizers, admins and events.",
      data: { actor_id: me.id },
    });
    return { id: p!.id };
  },

  async remove_super_admin(db, me, b) {
    requireOriginal(me);
    const target = await profileById(db, b.profile_id);
    if (target.role !== "super_admin") fail(400, "This account is not a Super Admin.");
    if (target.is_original_super_admin) fail(400, "The Original Super Admin cannot be removed.");
    const { error } = await db.from("profiles").update({ role: "user" }).eq("id", target.id);
    if (error) fail(400, error.message);
    await logActivity(db, me, "super_admin.removed", "profile", target.id, target.full_name);
    await toUser(db, target.id, {
      type: "account_change",
      title: "Your Super Admin role was removed",
      body: "Your account is now a User account. Sign in through the User Portal.",
      data: { actor_id: me.id },
    });
    return { id: target.id };
  },

  async transfer_original(db, me, b) {
    requireOriginal(me);
    const target = await profileById(db, b.profile_id);
    if (target.id === me.id) fail(400, "Choose another Super Admin.");
    if (target.role !== "super_admin" || target.status !== "active") {
      fail(400, "Original status can only go to an active Super Admin.");
    }
    // One transaction in the database (migration 8).
    const { error } = await db.rpc("transfer_original_status", { p_from: me.id, p_to: target.id });
    if (error) fail(400, error.message);
    await logActivity(db, me, "original.transferred", "profile", target.id, target.full_name);
    await toUser(db, target.id, {
      type: "account_change",
      title: "You are now the Original Super Admin",
      body: `${me.full_name} transferred the Original Super Admin status to you.`,
      data: { actor_id: me.id },
    });
    return { id: target.id };
  },

  async set_status(db, me, b) {
    const target = await profileById(db, b.profile_id);
    const status = b.status === "suspended" ? "suspended" : b.status === "active" ? "active" : null;
    if (!status) fail(400, "Choose active or suspended.");
    if (target.is_original_super_admin) fail(400, "The Original Super Admin cannot be suspended.");
    if (target.id === me.id) fail(400, "You cannot suspend your own account.");
    if (target.role === "super_admin" && !me.is_original_super_admin) {
      fail(403, "Only the Original Super Admin can suspend Super Admins.");
    }
    const { error } = await db.from("profiles").update({ status }).eq("id", target.id);
    if (error) fail(400, error.message);
    // Suspended accounts cannot sign in or refresh their session.
    await db.auth.admin.updateUserById(target.id, { ban_duration: status === "suspended" ? "876000h" : "none" });
    await logActivity(db, me, status === "suspended" ? "account.suspended" : "account.reactivated",
      "profile", target.id, target.full_name);
    if (status === "active") {
      await toUser(db, target.id, {
        type: "account_change",
        title: "Your account was reactivated",
        body: "You can sign in to DIU Pulse again.",
        data: { actor_id: me.id },
      });
    }
    return { id: target.id };
  },

  // R3.3 – typed confirmation; blocked while the organizer has active events;
  // its admins return to User accounts; remaining photos deleted via the Storage API.
  async delete_organizer(db, me, b) {
    const org = await organizer(db, b.organizer_id);
    if (String(b.confirm_name ?? "").trim() !== org.name) fail(400, "Type the organizer name exactly to confirm.");
    const nowIso = new Date().toISOString();
    const { data: active } = await db
      .from("events")
      .select("id")
      .eq("organizer_id", org.id)
      .in("status", ["published", "postponed"])
      .gt("delete_after", nowIso)
      .limit(1);
    if ((active ?? []).length > 0) {
      fail(409, "This organizer still has active events. Cancel or delete them first.");
    }
    const { data: events } = await db.from("events").select("id").eq("organizer_id", org.id);
    const ids = (events ?? []).map((e: { id: string }) => e.id);
    if (ids.length > 0) {
      const { data: photos } = await db.from("event_photos").select("full_path, thumb_path").in("event_id", ids);
      const paths = (photos ?? []).flatMap((p: { full_path: string; thumb_path: string }) => [p.full_path, p.thumb_path]);
      for (let i = 0; i < paths.length; i += 100) {
        await db.storage.from("event-photos").remove(paths.slice(i, i + 100));
      }
      await db.from("events").delete().in("id", ids);
    }
    const { data: admins } = await db.from("organizer_admins").select("admin_id").eq("organizer_id", org.id);
    const adminIds = (admins ?? []).map((a: { admin_id: string }) => a.admin_id);
    if (adminIds.length > 0) {
      await db.from("profiles").update({ role: "user" }).in("id", adminIds).eq("role", "admin");
    }
    const { error } = await db.from("organizers").delete().eq("id", org.id);
    if (error) fail(400, error.message);
    await logActivity(db, me, "organizer.deleted", "organizer", org.id, org.name,
      { events_removed: ids.length, admins_demoted: adminIds.length });
    for (const id of adminIds) {
      await toUser(db, id, {
        type: "account_change",
        title: "Your organizer was removed",
        body: `${org.name} was removed from DIU Pulse, so your account is now a User account.`,
        data: { actor_id: me.id },
      });
    }
    await toSuperAdmins(db, {
      type: "admin_change",
      title: "Organizer deleted",
      body: `${me.full_name} deleted ${org.name}.`,
      data: { actor_id: me.id },
    });
    return { ok: true };
  },
};

function requireOriginal(me: CallerProfile): void {
  if (!me.is_original_super_admin) fail(403, "Only the Original Super Admin can manage Super Admins.");
}

serve(async (req) => {
  const db = adminClient();
  const me = await requireCaller(req, db);
  if (me.role !== "super_admin") fail(403, "Only Super Admins can manage accounts.");
  let body: Body;
  try {
    body = (await req.json()) as Body;
  } catch {
    return json({ error: "Invalid request." }, 400);
  }
  const action = String(body.action ?? "");
  const handler = handlers[action];
  if (!handler) return json({ error: `Unknown action "${action}".` }, 400);
  const result = await handler(db, me, body);
  return json({ ok: true, ...(result as Record<string, unknown>) });
});
