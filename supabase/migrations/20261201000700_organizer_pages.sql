-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 17 · Organizer pages (CR-03.5; rest of B15.1
-- row 7)
--
-- Organizers get a logo (column from migration 16), a description (≤ 500),
-- up to 10 links and up to 3 contact persons. Admins of the organizer and
-- Super Admins save everything in one call, which records each changed part
-- in the Activity Log. Name and type stay Super-Admin-only (the existing
-- organizer rules). Everything is deleted with the organizer.
-- ════════════════════════════════════════════════════════════════════════

alter table public.organizers
  add column if not exists description text not null default ''
    check (char_length(description) <= 500);

create table if not exists public.organizer_links (
  id           uuid primary key default gen_random_uuid(),
  organizer_id uuid not null references public.organizers (id) on delete cascade,
  sort_order   smallint not null check (sort_order between 0 and 9),
  label        text not null check (char_length(label) between 2 and 40),
  url          text not null check (char_length(url) <= 500),
  unique (organizer_id, sort_order)
);
create index if not exists organizer_links_org_idx on public.organizer_links (organizer_id, sort_order);

create table if not exists public.organizer_contacts (
  id           uuid primary key default gen_random_uuid(),
  organizer_id uuid not null references public.organizers (id) on delete cascade,
  sort_order   smallint not null check (sort_order between 0 and 2),
  name         text not null check (char_length(name) between 2 and 80),
  position     text check (position is null or char_length(position) <= 80),
  department   text check (department is null or char_length(department) <= 120),
  mobile       text check (mobile is null or mobile ~ '^01[3-9][0-9]{8}$'),
  email        text check (email is null or (char_length(email) <= 254 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')),
  consent_at   timestamptz,
  consent_by   uuid references public.profiles (id) on delete set null,
  check ((mobile is null and email is null) or consent_at is not null),
  unique (organizer_id, sort_order)
);
create index if not exists organizer_contacts_org_idx on public.organizer_contacts (organizer_id, sort_order);

alter table public.organizer_links enable row level security;
alter table public.organizer_contacts enable row level security;
revoke all on public.organizer_links, public.organizer_contacts from anon, authenticated;
grant select on public.organizer_links, public.organizer_contacts to authenticated;
drop policy if exists "read organizer links" on public.organizer_links;
create policy "read organizer links" on public.organizer_links for select to authenticated using (true);
drop policy if exists "read organizer contacts" on public.organizer_contacts;
create policy "read organizer contacts" on public.organizer_contacts for select to authenticated using (true);

-- Saves the editable parts of an organizer page at once (CR-03.5.4).
--   p_links:    [{"label": "...", "url": "..."}]                       (≤ 10)
--   p_contacts: [{"name","position","department","mobile","email","consent"}] (≤ 3)
-- Returns the previous logo path when the logo changed, so the app can
-- delete the old file at once (CR-03.5.4.3).
create or replace function public.save_organizer_profile(
  p_organizer_id uuid, p_description text, p_logo_path text, p_links jsonb, p_contacts jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_org      organizers%rowtype;
  v_link     jsonb;
  v_contact  jsonb;
  v_i        int := 0;
  v_url      text;
  v_label    text;
  v_mobile   text;
  v_email    text;
  v_old_links    jsonb;
  v_old_contacts jsonb;
  v_parts    text[] := '{}';
  v_desc     text := btrim(coalesce(p_description, ''));
  v_logo     text := nullif(btrim(coalesce(p_logo_path, '')), '');
begin
  perform require_active_profile();
  select * into v_org from organizers where id = p_organizer_id;
  if not found then
    raise exception 'This organizer no longer exists.' using errcode = 'P0001';
  end if;
  if not (is_super_admin() or is_admin_of(p_organizer_id)) then
    raise exception 'Only this organizer''s admins and Super Admins can edit its page.' using errcode = '42501';
  end if;
  if char_length(v_desc) > 500 then
    raise exception 'The description can have at most 500 characters.' using errcode = 'P0001';
  end if;
  if v_logo is not null and v_logo not like p_organizer_id::text || '/logo/%' then
    raise exception 'The logo must be stored in this organizer''s folder.' using errcode = 'P0001';
  end if;
  if jsonb_typeof(coalesce(p_links, '[]')) <> 'array' or jsonb_array_length(coalesce(p_links, '[]')) > 10 then
    raise exception 'An organizer page can have at most 10 links.' using errcode = 'P0001';
  end if;
  if jsonb_typeof(coalesce(p_contacts, '[]')) <> 'array' or jsonb_array_length(coalesce(p_contacts, '[]')) > 3 then
    raise exception 'An organizer page can have at most 3 contact persons.' using errcode = 'P0001';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('label', label, 'url', url) order by sort_order), '[]')
    into v_old_links from organizer_links where organizer_id = p_organizer_id;
  select coalesce(jsonb_agg(jsonb_build_object('name', name, 'position', position, 'department', department,
                                               'mobile', mobile, 'email', email) order by sort_order), '[]')
    into v_old_contacts from organizer_contacts where organizer_id = p_organizer_id;

  delete from organizer_links where organizer_id = p_organizer_id;
  for v_link in select * from jsonb_array_elements(coalesce(p_links, '[]')) loop
    v_label := btrim(coalesce(v_link ->> 'label', ''));
    v_url := btrim(coalesce(v_link ->> 'url', ''));
    if char_length(v_label) not between 2 and 40 then
      raise exception 'Each link needs a label of 2–40 characters.' using errcode = 'P0001';
    end if;
    if not (is_safe_link(v_url) or v_url ~* '^mailto:[^@\s]+@[^@\s]+\.[^@\s]+$') then
      raise exception 'The link "%" doesn''t look like a web link. Example: chat.whatsapp.com/abc or https://example.com', v_label
        using errcode = 'P0001';
    end if;
    insert into organizer_links (organizer_id, sort_order, label, url) values (p_organizer_id, v_i, v_label, v_url);
    v_i := v_i + 1;
  end loop;

  v_i := 0;
  delete from organizer_contacts where organizer_id = p_organizer_id;
  for v_contact in select * from jsonb_array_elements(coalesce(p_contacts, '[]')) loop
    v_mobile := nullif(regexp_replace(coalesce(v_contact ->> 'mobile', ''), '[\s-]', '', 'g'), '');
    v_email := nullif(lower(btrim(coalesce(v_contact ->> 'email', ''))), '');
    if char_length(btrim(coalesce(v_contact ->> 'name', ''))) < 2 then
      raise exception 'Each contact person needs a name.' using errcode = 'P0001';
    end if;
    if v_mobile is not null and v_mobile !~ '^01[3-9][0-9]{8}$' then
      raise exception 'Enter the contact''s mobile as 01XXXXXXXXX.' using errcode = 'P0001';
    end if;
    if (v_mobile is not null or v_email is not null) and coalesce((v_contact ->> 'consent')::boolean, false) is not true then
      raise exception 'Tick "This person agreed to show these details to everyone using DIU Pulse." first.'
        using errcode = 'P0001';
    end if;
    insert into organizer_contacts (organizer_id, sort_order, name, position, department, mobile, email,
                                    consent_at, consent_by)
    values (p_organizer_id, v_i, btrim(v_contact ->> 'name'),
            nullif(btrim(coalesce(v_contact ->> 'position', '')), ''),
            nullif(btrim(coalesce(v_contact ->> 'department', '')), ''),
            v_mobile, v_email,
            case when v_mobile is not null or v_email is not null then now() end,
            case when v_mobile is not null or v_email is not null then auth.uid() end);
    v_i := v_i + 1;
  end loop;

  update organizers set description = v_desc, logo_path = v_logo, updated_at = now() where id = p_organizer_id;

  if v_org.description is distinct from v_desc then v_parts := array_append(v_parts, 'description'); end if;
  if v_org.logo_path is distinct from v_logo then v_parts := array_append(v_parts, 'logo'); end if;
  if v_old_links is distinct from (select coalesce(jsonb_agg(jsonb_build_object('label', label, 'url', url)
                                    order by sort_order), '[]') from organizer_links where organizer_id = p_organizer_id) then
    v_parts := array_append(v_parts, 'links');
  end if;
  if v_old_contacts is distinct from (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'position', position,
                                       'department', department, 'mobile', mobile, 'email', email) order by sort_order), '[]')
                                       from organizer_contacts where organizer_id = p_organizer_id) then
    v_parts := array_append(v_parts, 'contacts');
  end if;
  if cardinality(v_parts) > 0 then
    perform log_action('organizer.profile_updated', 'organizer', p_organizer_id, v_org.name,
                       jsonb_build_object('parts', to_jsonb(v_parts)));
  end if;

  return case when v_org.logo_path is distinct from v_logo then v_org.logo_path end;
end $$;

revoke execute on function public.save_organizer_profile(uuid, text, text, jsonb, jsonb) from public, anon;
grant execute on function public.save_organizer_profile(uuid, text, text, jsonb, jsonb) to authenticated;
