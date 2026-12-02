-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 11 · Interested replaces Going and Saved
-- (Master Update Specification v3.0: CR-13, B15.1 row 1)
--
-- 1. New table event_interests (one mark per person per event). There is
--    NO counter: no screen, report or role ever sees how many people are
--    interested (your 1.1 decision, replacing CR-13.5, CR-13.8, CR-13.14).
-- 2. Every existing Going or Saved mark becomes ONE Interested mark
--    (CR-13.10); the Going lists, their counters, the toggle functions and
--    the Going-list Activity Log lines are removed (CR-13.7).
-- 3. Everything that used Going/Saved now uses Interested: feed_events
--    (is_interested), reminders (due_reminders), change-alert audiences
--    (event_audience) and the delete trigger. The daily Going summary to
--    admins, its scheduled job and its preference are removed, not replaced.
--
-- Run once: supabase db push. Safe on an empty or a filled database.
-- ════════════════════════════════════════════════════════════════════════

-- ── 1. Table and rules ─────────────────────────────────────────────────
create table if not exists public.event_interests (
  event_id   uuid not null references public.events (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (event_id, user_id)            -- also serves event_interests(event_id) (B15.5)
);
create index if not exists event_interests_user_idx on public.event_interests (user_id);
alter table public.event_interests enable row level security;

-- CR-13.10: Going ∪ Saved → one Interested mark per person per event
-- (the earliest of the two times is kept for the reminder rules).
insert into public.event_interests (event_id, user_id, created_at)
select event_id, user_id, min(created_at)
  from (select event_id, user_id, created_at from public.event_going
        union all
        select event_id, user_id, created_at from public.event_saves) m
 group by event_id, user_id
on conflict do nothing;

-- CR-13.12: marks can be added only on published or postponed events that
-- have not ended. Rows removed together with the event or the account
-- (nested deletes) are always allowed.
create or replace function public.interest_window()
returns trigger language plpgsql set search_path = public as $$
declare
  v_status event_status;
  v_end timestamptz;
begin
  if tg_op = 'DELETE' then
    return old;
  end if;
  select status, coalesce(ends_at, starts_at) into v_status, v_end from events where id = new.event_id;
  if v_status is null or v_status not in ('published', 'postponed') then
    raise exception 'Interested is only available for published events.' using errcode = 'P0001';
  end if;
  if v_end <= now() then
    raise exception 'This event has ended.' using errcode = 'P0001';
  end if;
  return new;
end $$;

drop trigger if exists interest_window on public.event_interests;
create trigger interest_window before insert on public.event_interests
  for each row execute function public.interest_window();

-- ── 2. validate_event without the old Going/Saved counters ──────────────
-- Same function as migration 2 (later changes keep it); the two counter
-- columns it reset are dropped below and nothing replaces them.
create or replace function public.events_before_write()
returns trigger language plpgsql set search_path = public as $$
declare
  v_now timestamptz := now();
  v_dates_changed boolean;
  v_nested boolean := pg_trigger_depth() > 1;   -- updates made by other triggers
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

  if new.ends_at is not null and new.ends_at < new.starts_at then
    raise exception 'The end must be after the start.' using errcode = 'P0001';
  end if;
  if new.ends_at is not null and new.ends_at > new.starts_at + interval '7 days' then
    raise exception 'An event can last at most 7 days.' using errcode = 'P0001';
  end if;

  if new.registration_url is not null and new.registration_url !~ '^https://[^\s]+$' then
    raise exception 'The registration link must start with https://' using errcode = 'P0001';
  end if;
  if new.video_url is not null and not public.is_allowed_video_url(new.video_url) then
    raise exception 'The video link must be an https link from YouTube, Facebook, Google Drive or Vimeo.'
      using errcode = 'P0001';
  end if;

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

  new.delete_after := coalesce(new.ends_at, new.starts_at) + interval '24 hours';
  return new;
end $$;

-- ── 3. toggle_interest (all roles) ──────────────────────────────────────
-- Returns only the caller's own state: the number is never sent to Users
-- (CR-13.4). Not on cancelled events, not after the event ended (CR-13.12).
create or replace function public.toggle_interest(p_event_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
  v_status event_status;
  v_end timestamptz;
begin
  select status, coalesce(ends_at, starts_at) into v_status, v_end from events where id = p_event_id;
  if v_status is null or v_status = 'draft' then
    raise exception 'This event is no longer available.' using errcode = 'P0001';
  end if;
  if v_status = 'cancelled' then
    raise exception 'This event was cancelled.' using errcode = 'P0001';
  end if;
  if v_end <= now() then
    raise exception 'This event has ended.' using errcode = 'P0001';
  end if;
  delete from event_interests where event_id = p_event_id and user_id = v.id;
  if found then
    return jsonb_build_object('interested', false);
  end if;
  insert into event_interests (event_id, user_id) values (p_event_id, v.id);
  return jsonb_build_object('interested', true);
end $$;

-- ── 4. feed_events with is_interested (drop: columns are removed) ───────
drop view if exists public.feed_events;
create view public.feed_events with (security_invoker = true) as
select e.id,
       e.organizer_id,
       o.name  as organizer_name,
       o.type  as organizer_type,
       e.category_id,
       c.name  as category_name,
       e.title,
       e.venue,
       e.description_md,
       e.starts_at,
       e.ends_at,
       coalesce(e.ends_at, e.starts_at) as ends_effective,
       e.delete_after,
       e.status,
       e.status_note,
       e.video_url,
       e.registration_url,
       e.published_at,
       e.created_at,
       e.updated_at,
       (select p.thumb_path from public.event_photos p
         where p.event_id = e.id order by p.sort_order, p.created_at limit 1) as thumb_path,
       exists (select 1 from public.event_interests i
                where i.event_id = e.id and i.user_id = auth.uid()) as is_interested
  from public.events e
  join public.organizers o on o.id = e.organizer_id
  join public.categories c on c.id = e.category_id;

revoke all on public.feed_events from anon, authenticated;
grant select on public.feed_events to authenticated;

-- ── 5. Helpers used by the server functions (service role only) ────────

-- Interested marks whose reminder is due (CR-13.2, spec 9.11). Same rules
-- as the old Going reminders.
create or replace function public.due_reminders(p_kind text, p_limit int default 500)
returns table (event_id uuid, user_id uuid, title text, venue text, starts_at timestamptz, organizer_name text)
language sql stable security definer set search_path = public as $$
  select e.id, i.user_id, e.title, e.venue, e.starts_at, o.name
    from events e
    join event_interests i on i.event_id = e.id
    join organizers o on o.id = e.organizer_id
    join profiles p on p.id = i.user_id and p.status = 'active'
   where e.status in ('published', 'postponed')
     and case p_kind
           when '1d' then e.starts_at <= now() + interval '24 hours 10 minutes'
                      and e.starts_at > now() + interval '2 hours'
                      and i.created_at <= e.starts_at - interval '23 hours 50 minutes'
           when '1h' then e.starts_at <= now() + interval '70 minutes'
                      and e.starts_at > now()
                      and i.created_at <= e.starts_at - interval '50 minutes'
           else false
         end
     and not exists (select 1 from reminders_sent r
                      where r.event_id = e.id and r.user_id = i.user_id and r.kind = p_kind)
   order by e.starts_at, e.id
   limit least(greatest(coalesce(p_limit, 500), 1), 2000)
$$;

-- CR-17.1.1: change alerts go only to the people who marked the event.
create or replace function public.event_audience(p_event_id uuid)
returns table (user_id uuid)
language sql stable security definer set search_path = public as $$
  select i.user_id from event_interests i where i.event_id = p_event_id
$$;

-- Deleting an upcoming event: the Interested marks go with the event, so
-- the recipients are collected first. Automatic clean-up sends nothing.
create or replace function public.notify_event_deleted()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_people uuid[];
begin
  if auth.uid() is null or old.status = 'draft' or coalesce(old.ends_at, old.starts_at) < now() then
    return old;
  end if;
  select coalesce(array_agg(distinct i.user_id), '{}') into v_people
    from event_interests i where i.event_id = old.id;
  perform call_edge('notify', jsonb_build_object(
    'kind', 'event_deleted',
    'actor_id', auth.uid(),
    'old', to_jsonb(old) - 'description_md',
    'recipients', to_jsonb(v_people)));
  return old;
end $$;

-- ── 6. Remove Going and Saved (CR-13.7, B18) ────────────────────────────
drop function if exists public.toggle_going(uuid);
drop function if exists public.toggle_save(uuid);
drop function if exists public.going_list(uuid);
drop function if exists public.going_summary(timestamptz);
drop trigger if exists count_going on public.event_going;
drop trigger if exists count_saves on public.event_saves;
drop trigger if exists block_going_after_start on public.event_going;
drop table if exists public.event_going;
drop table if exists public.event_saves;
drop function if exists public.count_going();
drop function if exists public.count_saves();
drop function if exists public.going_window();
alter table public.events drop column if exists going_count;
alter table public.events drop column if exists saved_count;
delete from public.activity_log where action = 'going_list.viewed';

-- The daily summary to admins is removed (no Interested numbers anywhere):
-- its scheduled job, its preference and its alerts. The enum value
-- 'going_summary' stays in the type (PostgreSQL cannot drop enum values)
-- but nothing creates it any more. The reminder kind is renamed.
do $$
begin
  if exists (select 1 from cron.job where jobname = 'daily-admin-summary') then
    perform cron.unschedule('daily-admin-summary');
  end if;
  if exists (select 1 from pg_enum e join pg_type t on t.oid = e.enumtypid
              where t.typname = 'notif_type' and e.enumlabel = 'going_reminder') then
    alter type public.notif_type rename value 'going_reminder' to 'event_reminder';
  end if;
end $$;
delete from public.notifications where type::text = 'going_summary';
alter table public.notification_preferences drop column if exists admin_going_summary;

-- ── 7. Rights ───────────────────────────────────────────────────────────
-- Supabase grants new tables and functions to the API roles by default,
-- so everything is closed first and only what is needed is opened.
revoke all on public.event_interests from anon, authenticated;
grant select on public.event_interests to authenticated;   -- own rows only (policy); writes via toggle_interest()
grant all on public.event_interests to service_role;

drop policy if exists "read own interests" on public.event_interests;
create policy "read own interests" on public.event_interests for select to authenticated
  using (user_id = auth.uid());

-- Column rights on events (unchanged list, re-applied after the drops).
revoke insert, update on public.events from authenticated;
grant insert (organizer_id, category_id, title, description_md, venue, starts_at, ends_at,
              video_url, registration_url)
  on public.events to authenticated;
grant update (category_id, title, description_md, venue, starts_at, ends_at,
              video_url, registration_url)
  on public.events to authenticated;

revoke execute on function public.interest_window(), public.events_before_write(),
  public.notify_event_deleted() from public, anon, authenticated;
revoke execute on function public.toggle_interest(uuid) from public, anon;
grant execute on function public.toggle_interest(uuid) to authenticated;
revoke execute on function public.due_reminders(text, int), public.event_audience(uuid)
  from public, anon, authenticated;
grant execute on function public.due_reminders(text, int), public.event_audience(uuid) to service_role;
