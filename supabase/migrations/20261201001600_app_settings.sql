-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 26 · App settings and Activity Log filters
-- (B15.1 row 12 settings part, B15.4; CR-05.5, CR-05.6, CR-25)
--
-- update_app_setting(key, value): Super Admins change the settings of
-- CR-05.5 with their allowed values; min_app_version only the Original
-- Super Admin (CR-05.5.3); every change is logged with the old and the new
-- value (CR-05.5.4). The app cannot write app_config directly.
-- Update settings (CR-25): latest_app_version, latest_app_notes (≤ 5 lines),
-- apk_url (only release downloads of the DIU Pulse release repository),
-- apk_sha256 (64 hex characters), play_store_url.
-- activity_log_search(): filters by type, person, dates and text (CR-05.6).
-- ════════════════════════════════════════════════════════════════════════

insert into public.app_config (key, value) values
  ('latest_app_notes', '""'),
  ('apk_url',          '""'),
  ('apk_sha256',       '""'),
  ('play_store_url',   '""')
on conflict (key) do nothing;

-- The release repository of CR-25.2 (fixed here and in the app, so a
-- changed setting can never point the app at another download).
create or replace function public.apk_url_ok(p_url text)
returns boolean language sql immutable set search_path = public as $$
  select p_url ~ '^https://github\.com/Redwan-Hossain-Hridoy/diu-pulse-releases/releases/download/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+\.apk$'
$$;

create or replace function public.update_app_setting(p_key text, p_value jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_old jsonb;
  v_text text := btrim(coalesce(p_value #>> '{}', ''));
  v_value jsonb := p_value;
  v_num numeric;
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can change App settings.' using errcode = '42501';
  end if;
  perform require_active_profile();
  if p_key not in ('max_lead_days', 'max_photos', 'max_photo_mb', 'storage_quota_mb', 'email_daily_budget',
                   'support_reply_text', 'min_app_version', 'latest_app_version', 'latest_app_notes',
                   'apk_url', 'apk_sha256', 'terms_version', 'privacy_version', 'play_store_url') then
    raise exception 'This setting can''t be changed in the app.' using errcode = 'P0001';
  end if;
  if p_key = 'min_app_version' and not is_original_super_admin() then
    raise exception 'Only the Original Super Admin can change the minimum app version.' using errcode = '42501';
  end if;

  if p_key in ('max_lead_days', 'max_photos', 'max_photo_mb', 'storage_quota_mb', 'email_daily_budget') then
    begin
      v_num := v_text::numeric;
    exception when others then
      raise exception 'Enter a whole number.' using errcode = 'P0001';
    end;
    if v_num <> trunc(v_num) then
      raise exception 'Enter a whole number.' using errcode = 'P0001';
    end if;
    v_value := to_jsonb(v_num::int);           -- ranges: app_config_ranges() (migration 15)
  elsif p_key in ('min_app_version', 'latest_app_version') then
    if v_text !~ '^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$' then
      raise exception 'Enter a version like 1.1.0.' using errcode = 'P0001';
    end if;
    v_value := to_jsonb(v_text);
  elsif p_key in ('terms_version', 'privacy_version') then
    if v_text !~ '^[0-9]{1,3}(\.[0-9]{1,3}){1,2}$' then
      raise exception 'Enter a version like 1.1.' using errcode = 'P0001';
    end if;
    v_value := to_jsonb(v_text);
  elsif p_key = 'latest_app_notes' then
    if char_length(v_text) > 500 or array_length(string_to_array(v_text, E'\n'), 1) > 5 then
      raise exception 'Notes can have at most 5 lines (500 characters).' using errcode = 'P0001';
    end if;
    v_value := to_jsonb(v_text);
  elsif p_key = 'apk_url' then
    if v_text <> '' and not apk_url_ok(v_text) then
      raise exception 'Use the download link of a release in github.com/Redwan-Hossain-Hridoy/diu-pulse-releases (…/releases/download/v1.1.0/diu-pulse-1.1.0.apk).'
        using errcode = 'P0001';
    end if;
    v_value := to_jsonb(v_text);
  elsif p_key = 'apk_sha256' then
    v_text := lower(v_text);
    if v_text <> '' and v_text !~ '^[0-9a-f]{64}$' then
      raise exception 'The SHA-256 hash has 64 characters 0–9 and a–f.' using errcode = 'P0001';
    end if;
    v_value := to_jsonb(v_text);
  elsif p_key = 'play_store_url' then
    if v_text <> '' and v_text !~ '^https://play\.google\.com/store/apps/details\?id=com\.redwanhridoy\.diupulse(&[A-Za-z0-9=._-]*)?$' then
      raise exception 'Use the app''s Google Play link (https://play.google.com/store/apps/details?id=com.redwanhridoy.diupulse).'
        using errcode = 'P0001';
    end if;
    v_value := to_jsonb(v_text);
  elsif p_key = 'support_reply_text' then
    v_value := to_jsonb(v_text);               -- 3–60 characters: app_config_ranges()
  end if;

  select value into v_old from app_config where key = p_key;
  if v_old is not distinct from v_value then
    return;
  end if;
  insert into app_config (key, value) values (p_key, v_value)
  on conflict (key) do update set value = excluded.value;
  perform log_action('settings.changed', 'setting', null, p_key,
                     jsonb_build_object('key', p_key, 'old', v_old, 'new', v_value));
end $$;

-- ── Activity Log filters (CR-05.6.1) ────────────────────────────────────
-- Types: events, admins, organizers, reports, settings, system.
create or replace function public.activity_type_of(p_action text)
returns text language sql immutable set search_path = public as $$
  select case
    when p_action like 'event.%' or p_action like 'going_list.%' then 'events'
    when p_action like 'admin.%' or p_action like 'super_admin.%' or p_action like 'original.%'
      or p_action like 'account.%' or p_action like 'staff%' then 'admins'
    when p_action like 'organizer.%' or p_action like 'category.%' then 'organizers'
    when p_action like 'report.%' or p_action like 'feedback.%' then 'reports'
    when p_action like 'settings.%' then 'settings'
    else 'system'
  end
$$;

create or replace function public.activity_log_search(
  p_type text default null, p_actor uuid default null, p_from date default null, p_to date default null,
  p_query text default null, p_before bigint default null, p_limit int default 50)
returns setof public.activity_log
language plpgsql stable security definer set search_path = public as $$
declare
  v_q text := nullif(btrim(coalesce(p_query, '')), '');
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see the Activity Log.' using errcode = '42501';
  end if;
  return query
    select * from activity_log l
     where (p_type is null or activity_type_of(l.action) = p_type)
       and (p_actor is null or l.actor_id = p_actor)
       and (p_from is null or l.created_at >= (p_from::timestamp at time zone 'Asia/Dhaka'))
       and (p_to is null or l.created_at < ((p_to + 1)::timestamp at time zone 'Asia/Dhaka'))
       and (v_q is null or l.actor_name ilike '%' || v_q || '%' or l.target_label ilike '%' || v_q || '%'
            or l.action ilike '%' || v_q || '%' or l.details::text ilike '%' || v_q || '%')
       and (p_before is null or l.id < p_before)
     order by l.id desc
     limit least(greatest(coalesce(p_limit, 50), 1), 1000);
end $$;

-- People who appear in the log (for the person filter).
create or replace function public.activity_log_people()
returns table (actor_id uuid, actor_name text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see the Activity Log.' using errcode = '42501';
  end if;
  return query
    select distinct on (l.actor_id) l.actor_id, l.actor_name
      from activity_log l
     where l.actor_id is not null
     order by l.actor_id, l.id desc;
end $$;

-- CR-05.6.2: the export itself is recorded.
create or replace function public.log_activity_export(p_rows int, p_filters jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can export the Activity Log.' using errcode = '42501';
  end if;
  perform log_action('activity_log.exported', 'activity_log', null, 'Activity Log',
                     jsonb_build_object('rows', p_rows, 'filters', coalesce(p_filters, '{}'::jsonb)));
end $$;

-- CR-05.4.3: creating the monthly report is recorded too.
create or replace function public.log_report_export(p_month date)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can create the monthly report.' using errcode = '42501';
  end if;
  perform log_action('monthly_report.created', 'report', null, to_char(p_month, 'FMMonth YYYY'), '{}'::jsonb);
end $$;

revoke execute on function public.update_app_setting(text, jsonb), public.activity_log_search(text, uuid, date, date, text, bigint, int),
  public.activity_log_people(), public.log_activity_export(int, jsonb), public.log_report_export(date) from public, anon;
grant execute on function public.update_app_setting(text, jsonb), public.activity_log_search(text, uuid, date, date, text, bigint, int),
  public.activity_log_people(), public.log_activity_export(int, jsonb), public.log_report_export(date) to authenticated;
grant execute on function public.apk_url_ok(text), public.activity_type_of(text) to authenticated;
