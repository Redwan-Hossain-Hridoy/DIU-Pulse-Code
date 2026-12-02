-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Migration 2 · Rule functions and triggers (backend spec 5.4)
-- Every rule here applies no matter how the database is reached (app,
-- API, dashboard), so the app's own checks can never be bypassed.
-- Error messages are written for users: the app shows them as they are.
-- ════════════════════════════════════════════════════════════════════════

-- ── Small helpers ───────────────────────────────────────────────────────

-- Video links: https only, from the hosts allowed in spec 7.4.
create or replace function public.is_allowed_video_url(url text)
returns boolean language sql immutable set search_path = '' as $$
  select url ~ '^https://[^\s]+$'
     and lower(substring(url from '^https://([^/:?#]+)')) ~
         '^(([a-z0-9-]+\.)*youtube\.com|youtu\.be|([a-z0-9-]+\.)*facebook\.com|fb\.watch|drive\.google\.com|([a-z0-9-]+\.)*vimeo\.com)$'
$$;

-- Writes one Activity Log line with the signed-in person as actor.
create or replace function public.log_action(
  p_action text, p_target_type text, p_target_id uuid, p_target_label text, p_details jsonb default '{}'::jsonb
) returns void language plpgsql security definer set search_path = public as $$
begin
  insert into activity_log (actor_id, actor_name, action, target_type, target_id, target_label, details)
  values (auth.uid(),
          (select full_name from profiles where id = auth.uid()),
          p_action, p_target_type, p_target_id, left(p_target_label, 200), coalesce(p_details, '{}'::jsonb));
end $$;
revoke execute on function public.log_action(text, text, uuid, text, jsonb) from public, anon, authenticated;

-- ── set_updated_at ──────────────────────────────────────────────────────
create or replace function public.set_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

create trigger profiles_updated_at  before update on public.profiles
  for each row execute function public.set_updated_at();
create trigger organizers_updated_at before update on public.organizers
  for each row execute function public.set_updated_at();
create trigger prefs_updated_at     before update on public.notification_preferences
  for each row execute function public.set_updated_at();
create trigger app_config_updated_at before update on public.app_config
  for each row execute function public.set_updated_at();

-- ── validate_event: lengths, date window, links, bookkeeping ────────────
create or replace function public.events_before_write()
returns trigger language plpgsql set search_path = public as $$
declare
  v_now timestamptz := now();
  v_dates_changed boolean;
  v_nested boolean := pg_trigger_depth() > 1;   -- e.g. Going counter updates
begin
  new.title := btrim(new.title);
  new.venue := btrim(coalesce(new.venue, ''));
  new.description_md := btrim(coalesce(new.description_md, ''));
  new.video_url := nullif(btrim(coalesce(new.video_url, '')), '');
  new.registration_url := nullif(btrim(coalesce(new.registration_url, '')), '');
  new.status_note := nullif(btrim(coalesce(new.status_note, '')), '');

  if tg_op = 'INSERT' then
    new.created_by := coalesce(new.created_by, auth.uid());
    new.updated_by := new.created_by;
    new.going_count := 0;
    new.saved_count := 0;
    v_dates_changed := true;
  else
    v_dates_changed := new.starts_at is distinct from old.starts_at
                    or new.ends_at   is distinct from old.ends_at;
    if not v_nested then
      new.updated_at := v_now;
      new.updated_by := coalesce(auth.uid(), new.updated_by);
    end if;
    if new.organizer_id is distinct from old.organizer_id then
      raise exception 'An event cannot be moved to another organizer.' using errcode = 'P0001';
    end if;
  end if;

  -- Friendly messages for the duration rules (also table constraints).
  if new.ends_at is not null and new.ends_at < new.starts_at then
    raise exception 'The end must be after the start.' using errcode = 'P0001';
  end if;
  if new.ends_at is not null and new.ends_at > new.starts_at + interval '7 days' then
    raise exception 'An event can last at most 7 days.' using errcode = 'P0001';
  end if;

  -- Links (R4 table).
  if new.registration_url is not null and new.registration_url !~ '^https://[^\s]+$' then
    raise exception 'The registration link must start with https://' using errcode = 'P0001';
  end if;
  if new.video_url is not null and not public.is_allowed_video_url(new.video_url) then
    raise exception 'The video link must be an https link from YouTube, Facebook, Google Drive or Vimeo.'
      using errcode = 'P0001';
  end if;

  -- Visible events must be complete (drafts may be unfinished).
  if new.status <> 'draft' then
    if char_length(new.title) < 5 then
      raise exception 'The title needs at least 5 characters.' using errcode = 'P0001';
    end if;
    if char_length(new.venue) < 3 then
      raise exception 'The venue needs at least 3 characters.' using errcode = 'P0001';
    end if;
    if char_length(new.description_md) < 20 then
      raise exception 'The description needs at least 20 characters.' using errcode = 'P0001';
    end if;
  end if;

  -- Date window (B2.5): checked when an event goes live or its dates change.
  -- A 5-minute grace absorbs small clock differences between phone and server.
  if new.status in ('published', 'postponed')
     and (tg_op = 'INSERT' or old.status = 'draft' or old.status = 'cancelled' or v_dates_changed) then
    if new.starts_at < v_now + interval '55 minutes' then
      raise exception 'The event must start at least 1 hour from now.' using errcode = 'P0001';
    end if;
    if new.starts_at > v_now + interval '14 days 5 minutes' then
      raise exception 'The event can start at most 14 days from now.' using errcode = 'P0001';
    end if;
  end if;

  if new.status = 'published' and new.published_at is null then
    new.published_at := v_now;
  end if;

  -- R4.2: deleted 24 hours after the end (end = start when no end is given).
  new.delete_after := coalesce(new.ends_at, new.starts_at) + interval '24 hours';
  return new;
end $$;

create trigger validate_event before insert or update on public.events
  for each row execute function public.events_before_write();

-- ── limit_photos: at most 3 per event ───────────────────────────────────
create or replace function public.event_photos_limit()
returns trigger language plpgsql set search_path = public as $$
begin
  if (select count(*) from event_photos where event_id = new.event_id) >= 3 then
    raise exception 'An event can have at most 3 photos.' using errcode = 'P0001';
  end if;
  return new;
end $$;

create trigger limit_photos before insert on public.event_photos
  for each row execute function public.event_photos_limit();

-- ── count_going / count_saves ───────────────────────────────────────────
create or replace function public.count_going()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    update events set going_count = going_count + 1 where id = new.event_id;
  else
    update events set going_count = greatest(going_count - 1, 0) where id = old.event_id;
  end if;
  return null;
end $$;

create trigger count_going after insert or delete on public.event_going
  for each row execute function public.count_going();

create or replace function public.count_saves()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    update events set saved_count = saved_count + 1 where id = new.event_id;
  else
    update events set saved_count = greatest(saved_count - 1, 0) where id = old.event_id;
  end if;
  return null;
end $$;

create trigger count_saves after insert or delete on public.event_saves
  for each row execute function public.count_saves();

-- ── block_going_after_start (R4.4) ──────────────────────────────────────
create or replace function public.going_window()
returns trigger language plpgsql set search_path = public as $$
declare
  v_status event_status;
  v_start timestamptz;
begin
  -- Rows removed because the event or the account is deleted are always allowed.
  if tg_op = 'DELETE' and pg_trigger_depth() > 1 then
    return old;
  end if;
  select status, starts_at into v_status, v_start
    from events where id = coalesce(new.event_id, old.event_id);
  if v_status is null then
    return coalesce(new, old);
  end if;
  if v_status not in ('published', 'postponed') then
    raise exception 'Going is only available for published events.' using errcode = 'P0001';
  end if;
  if v_start <= now() then
    raise exception 'This event has already started, so Going can no longer be changed.' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end $$;

create trigger block_going_after_start before insert or delete on public.event_going
  for each row execute function public.going_window();

-- ── New profile → default notification settings (B3) ───────────────────
create or replace function public.profiles_after_insert()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into notification_preferences (user_id) values (new.id) on conflict do nothing;
  return null;
end $$;

create trigger profiles_default_prefs after insert on public.profiles
  for each row execute function public.profiles_after_insert();

-- ── protect_profile_columns (R2.11) ─────────────────────────────────────
-- The app has no direct UPDATE right on profiles (all changes go through
-- database functions or the admin-accounts Edge Function). This trigger is
-- a second guard in case a grant is ever added by mistake.
create or replace function public.protect_profile_columns()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') and (
       new.role is distinct from old.role
    or new.email is distinct from old.email
    or new.id_number is distinct from old.id_number
    or new.full_name is distinct from old.full_name
    or new.person_type is distinct from old.person_type
    or new.department_id is distinct from old.department_id
    or new.office_or_department is distinct from old.office_or_department
    or new.designation is distinct from old.designation
    or new.status is distinct from old.status
    or new.is_original_super_admin is distinct from old.is_original_super_admin) then
    raise exception 'Only your mobile number can be changed. Ask Help & Support to correct other details.'
      using errcode = '42501';
  end if;
  return new;
end $$;

create trigger protect_profile_columns before update on public.profiles
  for each row execute function public.protect_profile_columns();

-- ── log_activity (B7 Activity Log) ──────────────────────────────────────
-- Changes made by people in the app are logged here. Changes made by
-- server code (Edge Functions, scheduled jobs) write their own entries.
create or replace function public.log_event_activity()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_action text;
begin
  if auth.uid() is null or pg_trigger_depth() > 1 then
    return null;
  end if;
  if tg_op = 'INSERT' then
    v_action := 'event.created';
  elsif tg_op = 'DELETE' then
    perform log_action('event.deleted', 'event', old.id, old.title,
                       jsonb_build_object('organizer_id', old.organizer_id, 'status', old.status));
    return null;
  elsif new.status is distinct from old.status then
    v_action := case new.status
                  when 'published' then 'event.published'
                  when 'cancelled' then 'event.cancelled'
                  when 'postponed' then 'event.postponed'
                  else 'event.status_changed' end;
  elsif (new.title, new.venue, new.description_md, new.starts_at, new.ends_at, new.category_id,
         new.video_url, new.registration_url)
        is distinct from
        (old.title, old.venue, old.description_md, old.starts_at, old.ends_at, old.category_id,
         old.video_url, old.registration_url) then
    v_action := 'event.edited';
  else
    return null;
  end if;
  perform log_action(v_action, 'event', new.id, new.title,
                     jsonb_build_object('organizer_id', new.organizer_id, 'status', new.status));
  return null;
end $$;

create trigger log_event_activity after insert or update or delete on public.events
  for each row execute function public.log_event_activity();

create or replace function public.log_reference_activity()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_kind text := case tg_table_name when 'organizers' then 'organizer' else 'category' end;
begin
  if auth.uid() is null then
    return null;
  end if;
  if tg_op = 'INSERT' then
    perform log_action(v_kind || '.created', v_kind, new.id, new.name);
  elsif tg_op = 'DELETE' then
    perform log_action(v_kind || '.deleted', v_kind, old.id, old.name);
  elsif new.name is distinct from old.name then
    perform log_action(v_kind || '.renamed', v_kind, new.id, new.name,
                       jsonb_build_object('old_name', old.name));
  end if;
  return null;
end $$;

create trigger log_organizer_activity after insert or update or delete on public.organizers
  for each row execute function public.log_reference_activity();
create trigger log_category_activity after insert or delete on public.categories
  for each row execute function public.log_reference_activity();
