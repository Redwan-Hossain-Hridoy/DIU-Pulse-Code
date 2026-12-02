-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 12 · Registration data (CR-12, B15.1 row 2)
--
-- Users keep only their name and DIU email. Type, ID, department, office,
-- designation and mobile become empty for Users and stay required for
-- Admins and Super Admins (checked by role).
--
-- ⚠ One-time clean-up (CR-12.4.1): the stored type, ID, department,
--   office, designation and mobile number of every existing User are
--   deleted. Names and emails stay. Staff accounts keep all their details.
--
-- Also: complete_registration takes the name only (the password is set
-- through Supabase Auth, as before); new update_my_name; a role change to
-- User clears the staff details (CR-12.3.2); IDs stay unique among staff.
-- ════════════════════════════════════════════════════════════════════════

-- ── 1. Columns may be empty ─────────────────────────────────────────────
alter table public.profiles alter column person_type drop not null;
alter table public.profiles alter column mobile drop not null;
alter table public.profiles alter column id_number drop not null;

alter table public.profiles drop constraint if exists profiles_student_department;
alter table public.profiles drop constraint if exists profiles_student_id_digits;
alter table public.profiles drop constraint if exists profiles_employee_office;
alter table public.profiles drop constraint if exists profiles_user_minimal;
alter table public.profiles drop constraint if exists profiles_staff_details;

-- ── 2. One-time clean-up of existing Users (CR-12.4.1) ──────────────────
update public.profiles
   set person_type = null, mobile = null, id_number = null, department_id = null,
       office_or_department = null, designation = null
 where role = 'user'
   and (person_type, mobile, id_number, department_id, office_or_department, designation)
       is distinct from (null::person_type, null::text, null::text, null::uuid, null::text, null::text);

-- ── 3. Rules by role ────────────────────────────────────────────────────
alter table public.profiles add constraint profiles_user_minimal check (
  role <> 'user' or (person_type is null and mobile is null and id_number is null and department_id is null
                     and office_or_department is null and designation is null));

-- CR-12.2.1: staff details are complete (format rules of v2.0 R2.5 stay in
-- the column checks: mobile 01XXXXXXXXX, ID 4–20 characters).
alter table public.profiles add constraint profiles_staff_details check (
  role = 'user' or (
        person_type is not null and mobile is not null and id_number is not null
    and (person_type <> 'student' or (department_id is not null and id_number ~ '^[0-9]+(-[0-9]+)*$'))
    and (person_type <> 'employee' or (office_or_department is not null and designation is not null))));

-- CR-12.6.2: an ID number is unique among staff accounts. Users have no ID
-- (empty values never clash in a unique index), so the existing index
-- profiles_id_number_key (lower(id_number), Original excepted) already
-- enforces exactly this rule. It is recreated here only to document it.
drop index if exists public.profiles_id_number_key;
create unique index profiles_id_number_key on public.profiles (lower(id_number))
  where id_number is not null and not is_original_super_admin;

-- ── 4. A role change to User clears the staff details (CR-12.3.2) ───────
create or replace function public.profiles_role_change()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.role = 'user' and old.role <> 'user' then
    new.person_type := null;
    new.mobile := null;
    new.id_number := null;
    new.department_id := null;
    new.office_or_department := null;
    new.designation := null;
  end if;
  return new;
end $$;

drop trigger if exists profiles_role_change on public.profiles;
create trigger profiles_role_change before update of role on public.profiles
  for each row execute function public.profiles_role_change();

-- ── 5. Name rule shared by registration and Settings (CR-12.1.1) ────────
-- 3–60 characters; letters (any script), spaces, dots, hyphens and
-- apostrophes. Digits, symbols and control characters are refused.
create or replace function public.clean_person_name(p_name text)
returns text language plpgsql immutable set search_path = '' as $$
declare
  v text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if char_length(v) not between 3 and 60 then
    raise exception 'Enter your name (3–60 characters).' using errcode = 'P0001';
  end if;
  if v !~ '[[:alpha:]]' or v ~ '[0-9[:cntrl:]!"#$%&()*+,/:;<=>?@^_`{|}~\\\[\]]' then
    raise exception 'Use only letters, spaces, dots, hyphens and apostrophes in your name.' using errcode = 'P0001';
  end if;
  return v;
end $$;

-- ── 6. complete_registration(name) ──────────────────────────────────────
drop function if exists public.complete_registration(public.person_type, text, text, text, uuid, text, text);

create or replace function public.complete_registration(p_full_name text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := require_user();
  v_email text;
  v_domain text;
  v_name text;
begin
  if exists (select 1 from profiles where id = v_uid) then
    raise exception 'Your profile is already complete.' using errcode = 'P0001';
  end if;
  select lower(email) into v_email from auth.users where id = v_uid;
  v_domain := split_part(v_email, '@', 2);
  if not exists (select 1 from allowed_email_domains where domain = v_domain) then
    raise exception 'Please use your official DIU email address.' using errcode = 'P0001';
  end if;
  v_name := clean_person_name(p_full_name);

  insert into profiles (id, role, full_name, email) values (v_uid, 'user', v_name, v_email);

  -- R2.4: store the accepted Terms and Privacy versions with the time.
  insert into consent_records (user_id, document, version) values
    (v_uid, 'terms', config_text('terms_version')),
    (v_uid, 'privacy', config_text('privacy_version'));

  return my_profile();
exception
  when unique_violation then
    raise exception 'This email is already registered to another account.' using errcode = 'P0001';
end $$;

-- ── 7. update_my_name (Users, CR-12.5.2) ────────────────────────────────
-- Staff names are changed by a Super Admin (A3 #23).
create or replace function public.update_my_name(p_name text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
  v_name text;
begin
  if v.role <> 'user' then
    raise exception 'Admin and Super Admin names are changed by a Super Admin.' using errcode = 'P0001';
  end if;
  v_name := clean_person_name(p_name);
  if v_name is distinct from v.full_name then
    update profiles set full_name = v_name where id = v.id;
  end if;
  return my_profile();
end $$;

-- ── 8. update_my_mobile: staff only (CR-12.5.3) ─────────────────────────
create or replace function public.update_my_mobile(p_mobile text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  if v.role = 'user' then
    raise exception 'DIU Pulse does not keep a mobile number for User accounts.' using errcode = 'P0001';
  end if;
  if btrim(coalesce(p_mobile, '')) !~ '^01[0-9]{9}$' then
    raise exception 'The mobile number must be 11 digits starting with 01.' using errcode = 'P0001';
  end if;
  update profiles set mobile = btrim(p_mobile) where id = v.id;
  return my_profile();
end $$;

-- protect_profile_columns (migration 2) keeps refusing direct changes by
-- the app roles; update_my_name runs as the function owner.

-- ── 9. Rights ───────────────────────────────────────────────────────────
revoke execute on function public.profiles_role_change() from public, anon, authenticated;
revoke execute on function public.clean_person_name(text) from public, anon, authenticated;
revoke execute on function public.complete_registration(text), public.update_my_name(text),
  public.update_my_mobile(text) from public, anon;
grant execute on function public.complete_registration(text), public.update_my_name(text),
  public.update_my_mobile(text) to authenticated;
