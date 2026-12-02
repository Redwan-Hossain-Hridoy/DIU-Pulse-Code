-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Migration 5 · Database functions called by the app
-- (backend spec 5.5). All are SECURITY DEFINER with a fixed search_path,
-- check the caller first and raise messages written for users.
-- ════════════════════════════════════════════════════════════════════════

-- ── Helpers ─────────────────────────────────────────────────────────────
create or replace function public.config_text(p_key text)
returns text language sql stable security definer set search_path = public as $$
  select value #>> '{}' from app_config where key = p_key
$$;

create or replace function public.require_user()
returns uuid language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Please sign in again.' using errcode = 'P0001';
  end if;
  return auth.uid();
end $$;

create or replace function public.require_active_profile()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare
  v profiles;
begin
  select * into v from profiles where id = auth.uid();
  if v.id is null then
    raise exception 'Please complete your profile first.' using errcode = 'P0001';
  end if;
  if v.status <> 'active' then
    raise exception 'This account is suspended. Contact support.' using errcode = 'P0001';
  end if;
  return v;
end $$;

-- ── my_profile(): everything the app needs after sign-in ────────────────
create or replace function public.my_profile()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v jsonb;
begin
  if v_uid is null then
    return null;
  end if;
  select jsonb_build_object(
           'id', p.id,
           'role', p.role,
           'person_type', p.person_type,
           'full_name', p.full_name,
           'email', p.email,
           'mobile', p.mobile,
           'department_id', p.department_id,
           'department_name', d.name,
           'office_or_department', p.office_or_department,
           'id_number', p.id_number,
           'designation', p.designation,
           'status', p.status,
           'is_original_super_admin', p.is_original_super_admin,
           'created_at', p.created_at,
           'organizer_id', o.id,
           'organizer_name', o.name,
           'organizer_type', o.type,
           'terms_accepted', (select c.version from consent_records c
                               where c.user_id = p.id and c.document = 'terms'
                               order by c.accepted_at desc limit 1),
           'privacy_accepted', (select c.version from consent_records c
                                 where c.user_id = p.id and c.document = 'privacy'
                                 order by c.accepted_at desc limit 1),
           'terms_version', config_text('terms_version'),
           'privacy_version', config_text('privacy_version'))
    into v
    from profiles p
    left join departments d on d.id = p.department_id
    left join organizer_admins a on a.admin_id = p.id and p.role = 'admin'
    left join organizers o on o.id = a.organizer_id
   where p.id = v_uid;
  return v;
end $$;

-- ── complete_registration (spec 4.3 step 5) ─────────────────────────────
create or replace function public.complete_registration(
  p_person_type   public.person_type,
  p_full_name     text,
  p_mobile        text,
  p_id_number     text,
  p_department_id uuid default null,
  p_office        text default null,
  p_designation   text default null
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := require_user();
  v_email text;
  v_domain text;
  v_name text := btrim(coalesce(p_full_name, ''));
  v_mobile text := btrim(coalesce(p_mobile, ''));
  v_id text := btrim(coalesce(p_id_number, ''));
begin
  if exists (select 1 from profiles where id = v_uid) then
    raise exception 'Your profile is already complete.' using errcode = 'P0001';
  end if;
  select lower(email) into v_email from auth.users where id = v_uid;
  v_domain := split_part(v_email, '@', 2);
  if not exists (select 1 from allowed_email_domains where domain = v_domain) then
    raise exception 'Please use your official DIU email address.' using errcode = 'P0001';
  end if;
  if char_length(v_name) not between 3 and 80 then
    raise exception 'Enter your full name (3–80 characters).' using errcode = 'P0001';
  end if;
  if v_mobile !~ '^01[0-9]{9}$' then
    raise exception 'The mobile number must be 11 digits starting with 01.' using errcode = 'P0001';
  end if;
  if char_length(v_id) not between 4 and 20 then
    raise exception 'The ID must be 4–20 characters.' using errcode = 'P0001';
  end if;
  if p_person_type = 'student' then
    if v_id !~ '^[0-9]+(-[0-9]+)*$' then
      raise exception 'A Student ID may contain only digits and single hyphens.' using errcode = 'P0001';
    end if;
    if p_department_id is null or not exists (select 1 from departments where id = p_department_id) then
      raise exception 'Choose your department.' using errcode = 'P0001';
    end if;
  else
    if v_id !~ '^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$' then
      raise exception 'An Employee ID may contain letters, digits and single hyphens.' using errcode = 'P0001';
    end if;
    if char_length(btrim(coalesce(p_office, ''))) < 2 then
      raise exception 'Enter your office or department name.' using errcode = 'P0001';
    end if;
    if char_length(btrim(coalesce(p_designation, ''))) < 2 then
      raise exception 'Enter your designation.' using errcode = 'P0001';
    end if;
  end if;
  -- R2.3: one account per DIU ID.
  if exists (select 1 from profiles where lower(id_number) = lower(v_id) and not is_original_super_admin) then
    raise exception 'This ID is already registered to another account.' using errcode = 'P0001';
  end if;

  insert into profiles (id, role, person_type, full_name, email, mobile, department_id,
                        office_or_department, id_number, designation)
  values (v_uid, 'user', p_person_type, v_name, v_email, v_mobile,
          case when p_person_type = 'student' then p_department_id end,
          case when p_person_type = 'employee' then btrim(p_office) end,
          v_id,
          case when p_person_type = 'employee' then btrim(p_designation) end);

  -- R2.4: store the accepted Terms and Privacy versions with the time.
  insert into consent_records (user_id, document, version) values
    (v_uid, 'terms', config_text('terms_version')),
    (v_uid, 'privacy', config_text('privacy_version'));

  return my_profile();
exception
  when unique_violation then
    raise exception 'This ID or email is already registered to another account.' using errcode = 'P0001';
end $$;

-- ── accept_terms / update_my_mobile ─────────────────────────────────────
create or replace function public.accept_terms()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  insert into consent_records (user_id, document, version) values
    (v.id, 'terms', config_text('terms_version')),
    (v.id, 'privacy', config_text('privacy_version'));
  return my_profile();
end $$;

create or replace function public.update_my_mobile(p_mobile text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  if btrim(coalesce(p_mobile, '')) !~ '^01[0-9]{9}$' then
    raise exception 'The mobile number must be 11 digits starting with 01.' using errcode = 'P0001';
  end if;
  update profiles set mobile = btrim(p_mobile) where id = v.id;
  return my_profile();
end $$;

-- ── Going / Saved (R4.4, R4.6) ──────────────────────────────────────────
create or replace function public.toggle_going(p_event_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
  v_going boolean;
begin
  perform 1 from events where id = p_event_id and status in ('published', 'postponed');
  if not found then
    raise exception 'This event is no longer available.' using errcode = 'P0001';
  end if;
  delete from event_going where event_id = p_event_id and user_id = v.id;
  if found then
    v_going := false;
  else
    insert into event_going (event_id, user_id) values (p_event_id, v.id);
    v_going := true;
  end if;
  return jsonb_build_object('going', v_going,
                            'count', (select going_count from events where id = p_event_id));
end $$;

create or replace function public.toggle_save(p_event_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
  v_saved boolean;
begin
  perform 1 from events where id = p_event_id and status <> 'draft';
  if not found then
    raise exception 'This event is no longer available.' using errcode = 'P0001';
  end if;
  delete from event_saves where event_id = p_event_id and user_id = v.id;
  if found then
    v_saved := false;
  else
    insert into event_saves (event_id, user_id) values (p_event_id, v.id);
    v_saved := true;
  end if;
  return jsonb_build_object('saved', v_saved,
                            'count', (select saved_count from events where id = p_event_id));
end $$;

-- ── Reports (R4.8) ──────────────────────────────────────────────────────
create or replace function public.report_event(p_event_id uuid, p_reason public.report_reason, p_details text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
  v_title text;
begin
  select title into v_title from events where id = p_event_id and status <> 'draft';
  if v_title is null then
    raise exception 'This event is no longer available.' using errcode = 'P0001';
  end if;
  if char_length(coalesce(p_details, '')) > 500 then
    raise exception 'Please keep the details under 500 characters.' using errcode = 'P0001';
  end if;
  if exists (select 1 from event_reports where event_id = p_event_id and reporter_id = v.id and status = 'open') then
    raise exception 'You have already reported this event. A Super Admin will review it.' using errcode = 'P0001';
  end if;
  insert into event_reports (event_id, reporter_id, reason, details)
  values (p_event_id, v.id, p_reason, nullif(btrim(coalesce(p_details, '')), ''));
  insert into notifications (type, audience, event_id, title, body, data)
  values ('new_report', 'super_admins', p_event_id, 'New report: ' || left(v_title, 150),
          case p_reason when 'false_information' then 'Reason: false information'
                        when 'inappropriate' then 'Reason: inappropriate content'
                        when 'spam' then 'Reason: spam'
                        when 'harmful_link' then 'Reason: harmful link'
                        else 'Reason: other' end,
          jsonb_build_object('actor_id', v.id, 'reason', p_reason));
end $$;

create or replace function public.review_report(p_report_id uuid, p_status public.report_status)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_event uuid;
  v_title text;
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can review reports.' using errcode = '42501';
  end if;
  if p_status = 'open' then
    raise exception 'Choose dismissed or actioned.' using errcode = 'P0001';
  end if;
  update event_reports set status = p_status, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_report_id returning event_id into v_event;
  if v_event is null then
    raise exception 'This report no longer exists.' using errcode = 'P0001';
  end if;
  select title into v_title from events where id = v_event;
  perform log_action('report.' || p_status::text, 'event', v_event, v_title);
end $$;

create or replace function public.open_reports()
returns table (report_id uuid, event_id uuid, event_title text, organizer_name text,
               reason public.report_reason, details text, reporter_name text, created_at timestamptz,
               open_count bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see reports.' using errcode = '42501';
  end if;
  return query
    select r.id, e.id, e.title, o.name, r.reason, r.details, p.full_name, r.created_at,
           count(*) over (partition by e.id)
      from event_reports r
      join events e on e.id = r.event_id
      join organizers o on o.id = e.organizer_id
      left join profiles p on p.id = r.reporter_id
     where r.status = 'open'
     order by r.created_at desc;
end $$;

-- ── Event lifecycle (R4.1, R4.3) ────────────────────────────────────────
create or replace function public.publish_event(p_event_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_status event_status;
begin
  perform require_active_profile();
  if not can_manage_event(p_event_id) then
    raise exception 'You can only publish events of your own organizer.' using errcode = '42501';
  end if;
  select status into v_status from events where id = p_event_id;
  if v_status <> 'draft' then
    raise exception 'Only drafts can be published.' using errcode = 'P0001';
  end if;
  update events set status = 'published' where id = p_event_id;   -- validate_event re-checks dates
end $$;

create or replace function public.cancel_event(p_event_id uuid, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_status event_status;
begin
  perform require_active_profile();
  if not can_manage_event(p_event_id) then
    raise exception 'You can only change events of your own organizer.' using errcode = '42501';
  end if;
  select status into v_status from events where id = p_event_id;
  if v_status not in ('published', 'postponed') then
    raise exception 'Only published or postponed events can be cancelled.' using errcode = 'P0001';
  end if;
  if char_length(btrim(coalesce(p_note, ''))) not between 3 and 300 then
    raise exception 'Give a short reason (3–300 characters).' using errcode = 'P0001';
  end if;
  update events set status = 'cancelled', status_note = btrim(p_note) where id = p_event_id;
end $$;

create or replace function public.postpone_event(p_event_id uuid, p_new_start timestamptz,
                                                 p_new_end timestamptz, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_status event_status;
begin
  perform require_active_profile();
  if not can_manage_event(p_event_id) then
    raise exception 'You can only change events of your own organizer.' using errcode = '42501';
  end if;
  select status into v_status from events where id = p_event_id;
  if v_status not in ('published', 'postponed') then
    raise exception 'Only published events can be postponed.' using errcode = 'P0001';
  end if;
  if p_new_start is null then
    raise exception 'Choose the new start date and time.' using errcode = 'P0001';
  end if;
  if char_length(btrim(coalesce(p_note, ''))) not between 3 and 300 then
    raise exception 'Give a short reason (3–300 characters).' using errcode = 'P0001';
  end if;
  update events
     set status = 'postponed', starts_at = p_new_start, ends_at = p_new_end, status_note = btrim(p_note)
   where id = p_event_id;   -- validate_event checks the 1 h – 14 days window and the 7-day limit
end $$;

-- ── Going list (R4.5) – never includes mobile numbers; every access is logged
create or replace function public.going_list(p_event_id uuid)
returns table (sl bigint, full_name text, id_number text, department_or_office text,
               person_type public.person_type, email text, marked_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_title text;
begin
  perform require_active_profile();
  if not can_manage_event(p_event_id) then
    raise exception 'Only this organizer''s admins and Super Admins can see the Going list.' using errcode = '42501';
  end if;
  select title into v_title from events where id = p_event_id;
  perform log_action('going_list.viewed', 'event', p_event_id, v_title);
  return query
    select row_number() over (order by p.full_name), p.full_name, p.id_number,
           coalesce(d.name, p.office_or_department), p.person_type, p.email, g.created_at
      from event_going g
      join profiles p on p.id = g.user_id
      left join departments d on d.id = p.department_id
     where g.event_id = p_event_id
     order by p.full_name;
end $$;

-- ── Insights (B5): published events per category, next 14 days ──────────
create or replace function public.insights_next_14_days()
returns table (category_id uuid, category_name text, event_count bigint)
language sql stable security definer set search_path = public as $$
  select c.id, c.name, count(e.id)
    from categories c
    join events e on e.category_id = c.id
   where e.status in ('published', 'postponed')
     and e.starts_at >= now() and e.starts_at < now() + interval '14 days'
   group by c.id, c.name
   order by count(e.id) desc, c.name
$$;

-- ── Inbox (spec 9.9) ────────────────────────────────────────────────────
create or replace function public.my_inbox(p_limit int default 30, p_before timestamptz default null)
returns table (id uuid, type public.notif_type, title text, body text, event_id uuid,
               data jsonb, created_at timestamptz, is_read boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
  v_prefs notification_preferences;
  v_follows_none boolean;
  v_org uuid := my_organizer_id();
begin
  select * into v_prefs from notification_preferences where user_id = v.id;
  v_follows_none := not exists (select 1 from followed_organizers where user_id = v.id)
                and not exists (select 1 from followed_categories where user_id = v.id);
  return query
    select n.id, n.type, n.title, n.body, n.event_id, n.data, n.created_at,
           exists (select 1 from notification_reads r where r.notification_id = n.id and r.user_id = v.id)
      from notifications n
     where n.created_at >= v.created_at - interval '1 day'
       and (p_before is null or n.created_at < p_before)
       and coalesce(n.data ->> 'actor_id', '') <> v.id::text
       and (
            (n.audience = 'user' and n.target_user = v.id)
         or (n.audience = 'everyone'
             and (n.type <> 'new_event'
                  or (coalesce(v_prefs.new_events, true)
                      and (v_follows_none
                           or n.organizer_id in (select f.organizer_id from followed_organizers f where f.user_id = v.id)
                           or n.category_id in (select f.category_id from followed_categories f where f.user_id = v.id)))))
         or (n.audience = 'organizer_followers'
             and n.organizer_id in (select f.organizer_id from followed_organizers f where f.user_id = v.id))
         or (n.audience = 'category_followers'
             and n.category_id in (select f.category_id from followed_categories f where f.user_id = v.id))
         or (n.audience = 'organizer_admins' and v.role = 'admin' and n.organizer_id = v_org
             and (n.type <> 'coadmin_change' or coalesce(v_prefs.admin_coadmin_changes, true)))
         or (n.audience = 'super_admins' and v.role = 'super_admin'
             and (n.type <> 'new_report' or coalesce(v_prefs.super_new_reports, true))
             and (n.type <> 'admin_change' or coalesce(v_prefs.super_admin_changes, true)))
       )
     order by n.created_at desc
     limit least(greatest(coalesce(p_limit, 30), 1), 100);
end $$;

create or replace function public.mark_read(p_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  insert into notification_reads (notification_id, user_id)
  select unnest(p_ids), v.id
  on conflict do nothing;
exception
  when foreign_key_violation then null;   -- an item was removed meanwhile
end $$;

create or replace function public.mark_all_read()
returns void language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  insert into notification_reads (notification_id, user_id)
  select i.id, v.id from my_inbox(100, null) i where not i.is_read
  on conflict do nothing;
end $$;

create or replace function public.unread_count()
returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from my_inbox(100, null) where not is_read
$$;

-- ── Device tokens (spec 9.7) – a token moves to whoever signs in on that phone
create or replace function public.register_device_token(p_token text, p_app_version text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  if char_length(coalesce(p_token, '')) < 20 then
    raise exception 'Invalid device token.' using errcode = 'P0001';
  end if;
  insert into device_tokens (token, user_id, app_version, last_seen_at)
  values (p_token, v.id, left(p_app_version, 20), now())
  on conflict (token) do update
    set user_id = excluded.user_id, app_version = excluded.app_version, last_seen_at = now();
end $$;

create or replace function public.unregister_device_token(p_token text)
returns void language plpgsql security definer set search_path = public as $$
begin
  delete from device_tokens where token = p_token and user_id = auth.uid();
end $$;

-- ── Organizer screens ───────────────────────────────────────────────────
-- Admins see the names of their co-admins (never contact details).
create or replace function public.my_organizer_admins()
returns table (admin_id uuid, full_name text, person_type public.person_type, is_me boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, p.person_type, p.id = auth.uid()
    from organizer_admins a
    join profiles p on p.id = a.admin_id
   where a.organizer_id = my_organizer_id() and p.role = 'admin'
   order by p.full_name
$$;

-- Super Admins: full details of an organizer's admins (B7 Organizers).
create or replace function public.organizer_admins_detail(p_organizer_id uuid)
returns table (admin_id uuid, full_name text, person_type public.person_type, email text, mobile text,
               id_number text, department_id uuid, department_name text, office_or_department text,
               designation text, status public.account_status, assigned_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see admin details.' using errcode = '42501';
  end if;
  return query
    select p.id, p.full_name, p.person_type, p.email, p.mobile, p.id_number, p.department_id, d.name,
           p.office_or_department, p.designation, p.status, a.assigned_at
      from organizer_admins a
      join profiles p on p.id = a.admin_id
      left join departments d on d.id = p.department_id
     where a.organizer_id = p_organizer_id
     order by p.full_name;
end $$;

-- Organizer list with admin and active-event counts (Super Admin Organizers tab).
create or replace function public.organizer_summaries()
returns table (id uuid, name text, type public.organizer_type, is_active boolean,
               admin_count bigint, active_event_count bigint)
language sql stable security definer set search_path = public as $$
  select o.id, o.name, o.type, o.is_active,
         (select count(*) from organizer_admins a where a.organizer_id = o.id),
         (select count(*) from events e where e.organizer_id = o.id
             and e.status in ('published', 'postponed') and e.delete_after > now())
    from organizers o
   order by lower(o.name)
$$;

-- R3.2: deleting a category moves its events to "Others".
create or replace function public.delete_category(p_category_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_others uuid;
  v_name text;
  v_system boolean;
  v_moved int;
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can delete categories.' using errcode = '42501';
  end if;
  select name, is_system into v_name, v_system from categories where id = p_category_id;
  if v_name is null then
    raise exception 'This category no longer exists.' using errcode = 'P0001';
  end if;
  if v_system then
    raise exception '"Others" cannot be deleted.' using errcode = 'P0001';
  end if;
  select id into v_others from categories where is_system order by sort_order limit 1;
  update events set category_id = v_others where category_id = p_category_id;
  get diagnostics v_moved = row_count;
  delete from followed_categories where category_id = p_category_id;
  delete from categories where id = p_category_id;   -- logged by trigger
  if v_moved > 0 then
    perform log_action('category.events_moved', 'category', v_others, 'Others',
                       jsonb_build_object('from', v_name, 'events', v_moved));
  end if;
end $$;

-- ── Super Admin Overview (B7) ───────────────────────────────────────────
create or replace function public.overview_stats()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see the overview.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'upcoming_events', (select count(*) from events
                         where status in ('published', 'postponed')
                           and coalesce(ends_at, starts_at) >= now()),
    'active_organizers', (select count(*) from organizers where is_active),
    'admins', (select count(*) from profiles where role = 'admin'),
    'super_admins', (select count(*) from profiles where role = 'super_admin'),
    'registered_users', (select count(*) from profiles where role = 'user'),
    'open_reports', (select count(*) from event_reports where status = 'open'),
    'drafts', (select count(*) from events where status = 'draft'));
end $$;

-- ── Rights: only signed-in people may call these ────────────────────────
do $$
declare
  f text;
begin
  foreach f in array array[
    'config_text(text)', 'require_user()', 'require_active_profile()'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array[
    'my_profile()',
    'complete_registration(public.person_type, text, text, text, uuid, text, text)',
    'accept_terms()', 'update_my_mobile(text)',
    'toggle_going(uuid)', 'toggle_save(uuid)',
    'report_event(uuid, public.report_reason, text)', 'review_report(uuid, public.report_status)', 'open_reports()',
    'publish_event(uuid)', 'cancel_event(uuid, text)', 'postpone_event(uuid, timestamptz, timestamptz, text)',
    'going_list(uuid)', 'insights_next_14_days()',
    'my_inbox(int, timestamptz)', 'mark_read(uuid[])', 'mark_all_read()', 'unread_count()',
    'register_device_token(text, text)', 'unregister_device_token(text)',
    'my_organizer_admins()', 'organizer_admins_detail(uuid)', 'organizer_summaries()',
    'delete_category(uuid)', 'overview_stats()'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
grant execute on function public.is_allowed_video_url(text) to authenticated;
