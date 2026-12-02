-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 20 · Super Admin contacts and staff directory
-- (CR-21, CR-23; part of B15.1 row 12 — the App settings part comes with
-- CR-05.5 in Phase 3)
-- ════════════════════════════════════════════════════════════════════════

-- CR-21.4: each Super Admin decides whether Admins see their mobile.
alter table public.profiles add column if not exists show_mobile_to_admins boolean not null default true;

-- Super Admins change only their own switch.
create or replace function public.set_show_mobile_to_admins(p_show boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  if v.role <> 'super_admin' then
    raise exception 'Only Super Admins have this setting.' using errcode = '42501';
  end if;
  update profiles set show_mobile_to_admins = coalesce(p_show, true) where id = v.id;
end $$;

-- CR-21.1 / 21.5: Admins and Super Admins only; the Original first, then A–Z.
create or replace function public.super_admin_contacts()
returns table (id uuid, full_name text, person_type public.person_type, designation text,
               department_or_office text, email text, mobile text, is_original boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  if v.role not in ('admin', 'super_admin') then
    raise exception 'Only Admins and Super Admins can see this list.' using errcode = '42501';
  end if;
  return query
    select p.id, p.full_name, p.person_type, p.designation,
           coalesce(d.name, p.office_or_department), p.email,
           case when p.show_mobile_to_admins or v.role = 'super_admin' then p.mobile end,
           p.is_original_super_admin
      from profiles p
      left join departments d on d.id = p.department_id
     where p.role = 'super_admin' and p.status = 'active'
     order by p.is_original_super_admin desc, lower(p.full_name);
end $$;

-- CR-23: the data for the staff directory PDF (Super Admins only, logged).
-- kind: 'super_admin' rows, then 'admin' rows grouped by organizer (Clubs
-- A–Z, then Institutes A–Z), then 'no_admin' rows for organizers without
-- an Admin.
create or replace function public.staff_directory()
returns table (kind text, organizer_name text, organizer_type public.organizer_type, full_name text,
               person_type public.person_type, id_number text, department_or_office text, designation text,
               email text, mobile text, is_original boolean, admin_since timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can create the staff directory.' using errcode = '42501';
  end if;
  perform log_action('staff_directory.exported', 'staff', null, 'Staff directory (PDF)');
  return query
    select 'super_admin'::text, null::text, null::organizer_type, p.full_name, p.person_type, p.id_number,
           coalesce(d.name, p.office_or_department), p.designation, p.email, p.mobile,
           p.is_original_super_admin, null::timestamptz
      from profiles p left join departments d on d.id = p.department_id
     where p.role = 'super_admin' and p.status = 'active'
    union all
    select 'admin', o.name, o.type, p.full_name, p.person_type, p.id_number,
           coalesce(d.name, p.office_or_department), p.designation, p.email, p.mobile, false, a.assigned_at
      from organizer_admins a
      join profiles p on p.id = a.admin_id and p.role = 'admin' and p.status = 'active'
      join organizers o on o.id = a.organizer_id
      left join departments d on d.id = p.department_id
    union all
    select 'no_admin', o.name, o.type, null, null, null, null, null, null, null, false, null
      from organizers o
     where o.is_active and not exists (select 1 from organizer_admins a join profiles p on p.id = a.admin_id
                                        where a.organizer_id = o.id and p.role = 'admin' and p.status = 'active')
    order by 1 desc, 3, 2, 4;
end $$;

revoke execute on function public.set_show_mobile_to_admins(boolean), public.super_admin_contacts(),
  public.staff_directory() from public, anon;
grant execute on function public.set_show_mobile_to_admins(boolean), public.super_admin_contacts(),
  public.staff_directory() to authenticated;
