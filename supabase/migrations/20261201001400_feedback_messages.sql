-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 24 · Feedback, organizer messages,
-- announcements and Unpublish (B15.1 row 10, unpublish_event of row 9)
--
-- CR-03.6  event_feedback: one rating (1–5) and an optional comment
--          (≤ 200) per person per event, from the end until deletion, only
--          for people who marked the event Interested, never for cancelled
--          events. Admins see the average, the number of ratings and
--          numbered comments, never who wrote them. Admins of the organizer
--          hide a comment (the rating still counts); Super Admins delete it.
-- CR-04.4  event_messages: up to 300 characters to the event's interested
--          people, 3 per event per (Dhaka) day, deleted with the event.
-- CR-05.3  announcements: title ≤ 80, text ≤ 300, optional safe link, one
--          per (Dhaka) day, kept 15 days.
-- CR-05.2  unpublish_event(): back to drafts with a reason (3–300), open
--          reports of the event become "unpublished", the organizer's
--          Admins are told; interested people are not.
-- Feedback requests (1 h after the end) are sent by the reminders job
-- (migration 27).
-- ════════════════════════════════════════════════════════════════════════

-- ── 1. Tables ───────────────────────────────────────────────────────────
create table if not exists public.event_feedback (
  id         uuid primary key default gen_random_uuid(),
  event_id   uuid not null references public.events (id) on delete cascade,
  user_id    uuid references public.profiles (id) on delete cascade,
  stars      smallint not null check (stars between 1 and 5),
  comment    text check (comment is null or char_length(comment) between 1 and 200),
  hidden     boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (event_id, user_id)
);
create index if not exists event_feedback_event_idx on public.event_feedback (event_id);

create table if not exists public.event_messages (
  id         uuid primary key default gen_random_uuid(),
  event_id   uuid not null references public.events (id) on delete cascade,
  body       text not null check (char_length(body) between 1 and 300),
  sent_by    uuid references public.profiles (id) on delete set null,
  sender_name text,
  created_at timestamptz not null default now()
);
create index if not exists event_messages_event_idx on public.event_messages (event_id, created_at desc);

create table if not exists public.announcements (
  id         uuid primary key default gen_random_uuid(),
  title      text not null check (char_length(title) between 3 and 80),
  body       text not null check (char_length(body) between 3 and 300),
  link       text check (link is null or char_length(link) <= 500),
  sent_by    uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists announcements_created_idx on public.announcements (created_at desc);

alter table public.event_feedback enable row level security;
alter table public.event_messages enable row level security;
alter table public.announcements  enable row level security;

-- Unpublish keeps its reason on the event until it is published again.
alter table public.events
  add column if not exists unpublished_at   timestamptz,
  add column if not exists unpublish_reason text check (unpublish_reason is null or char_length(unpublish_reason) <= 300);

-- ── 2. Rights: nothing is written directly ───────────────────────────────
revoke all on public.event_feedback, public.event_messages, public.announcements from anon, authenticated;
grant all on public.event_feedback, public.event_messages, public.announcements to service_role;

-- Everyone reads only their own rating (the authors of others are never
-- readable, CR-27.10).
grant select (id, event_id, user_id, stars, comment, created_at, updated_at) on public.event_feedback to authenticated;
drop policy if exists "read own feedback" on public.event_feedback;
create policy "read own feedback" on public.event_feedback for select to authenticated
  using (user_id = auth.uid());

-- Messages: the event's Admins and Super Admins (CR-04.4.4).
grant select on public.event_messages to authenticated;
drop policy if exists "managers read messages" on public.event_messages;
create policy "managers read messages" on public.event_messages for select to authenticated
  using (can_manage_event(event_id));

-- Announcements: everyone signed in (they are also in Alerts).
grant select on public.announcements to authenticated;
drop policy if exists "read announcements" on public.announcements;
create policy "read announcements" on public.announcements for select to authenticated using (true);

-- ── 3. Feedback ─────────────────────────────────────────────────────────
-- The feedback window of an event for the caller: 'open', 'cancelled',
-- 'not_ended', 'not_interested' or 'gone'.
create or replace function public.feedback_state(p_event_id uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  e events;
begin
  select * into e from events where id = p_event_id;
  if e.id is null or e.status = 'draft' then
    return 'gone';
  end if;
  if e.status = 'cancelled' then
    return 'cancelled';
  end if;
  if coalesce(e.ends_at, e.starts_at) > now() then
    return 'not_ended';
  end if;
  if not exists (select 1 from event_interests where event_id = e.id and user_id = auth.uid()) then
    return 'not_interested';
  end if;
  return 'open';
end $$;

create or replace function public.rate_event(p_event_id uuid, p_stars int, p_comment text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_state text;
  v_comment text := nullif(btrim(coalesce(p_comment, '')), '');
begin
  perform require_active_profile();
  v_state := feedback_state(p_event_id);
  if v_state = 'cancelled' then
    raise exception 'Cancelled events don''t ask for feedback.' using errcode = 'P0001';
  elsif v_state = 'not_ended' then
    raise exception 'You can rate the event after it ends.' using errcode = 'P0001';
  elsif v_state = 'not_interested' then
    raise exception 'Only people who marked this event Interested can rate it.' using errcode = '42501';
  elsif v_state <> 'open' then
    raise exception 'This event is no longer available.' using errcode = 'P0001';
  end if;
  if p_stars is null or p_stars not between 1 and 5 then
    raise exception 'Choose 1 to 5 stars.' using errcode = 'P0001';
  end if;
  if char_length(coalesce(v_comment, '')) > 200 then
    raise exception 'A comment can have at most 200 characters.' using errcode = 'P0001';
  end if;
  -- One rating per person and event; changing it replaces it (CR-03.6.4).
  insert into event_feedback (event_id, user_id, stars, comment)
  values (p_event_id, auth.uid(), p_stars, v_comment)
  on conflict (event_id, user_id) do update
     set stars = excluded.stars,
         comment = excluded.comment,
         hidden = case when excluded.comment is distinct from event_feedback.comment then false
                       else event_feedback.hidden end,
         updated_at = now();
end $$;

-- Average, number of ratings and numbered comments — never the authors
-- (CR-03.6.2). Hidden comments are listed only for the organizer's Admins
-- and Super Admins, marked hidden, so they can be shown again.
create or replace function public.event_feedback_summary(p_event_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not can_manage_event(p_event_id) then
    raise exception 'Only the organizer''s Admins and Super Admins can see feedback.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'average', (select round(avg(stars)::numeric, 1) from event_feedback where event_id = p_event_id),
    'count',   (select count(*) from event_feedback where event_id = p_event_id),
    'comments', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'number', c.n, 'comment', c.comment,
                                          'created_at', c.created_at, 'hidden', c.hidden)
                       order by c.n)
        from (select f.id, f.comment, f.created_at, f.hidden,
                     row_number() over (order by f.created_at, f.id) as n
                from event_feedback f
               where f.event_id = p_event_id and f.comment is not null) c), '[]'::jsonb));
end $$;

-- CR-03.6.6: an Admin of the organizer hides (or shows again) a comment.
create or replace function public.hide_feedback(p_feedback_id uuid, p_hidden boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_event uuid;
  v_org uuid;
  v_title text;
begin
  perform require_active_profile();
  select f.event_id, e.organizer_id, e.title into v_event, v_org, v_title
    from event_feedback f join events e on e.id = f.event_id
   where f.id = p_feedback_id and f.comment is not null;
  if v_event is null then
    raise exception 'This comment no longer exists.' using errcode = 'P0001';
  end if;
  if not is_admin_of(v_org) then
    raise exception 'Only the organizer''s Admins can hide comments.' using errcode = '42501';
  end if;
  update event_feedback set hidden = coalesce(p_hidden, true) where id = p_feedback_id;
  perform log_action(case when coalesce(p_hidden, true) then 'feedback.hidden' else 'feedback.shown' end,
                     'event', v_event, v_title, '{}'::jsonb);
end $$;

-- CR-03.6.6: a Super Admin deletes a comment. The rating stays (it is not
-- the comment); only the text is removed.
create or replace function public.delete_feedback(p_feedback_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_event uuid;
  v_title text;
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can delete comments.' using errcode = '42501';
  end if;
  update event_feedback set comment = null, hidden = false
   where id = p_feedback_id and comment is not null
  returning event_id into v_event;
  if v_event is null then
    raise exception 'This comment no longer exists.' using errcode = 'P0001';
  end if;
  select title into v_title from events where id = v_event;
  perform log_action('feedback.deleted', 'event', v_event, v_title, '{}'::jsonb);
end $$;

-- ── 4. Organizer messages (CR-04.4) ─────────────────────────────────────
create or replace function public.send_event_message(p_event_id uuid, p_body text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  e events;
  v_body text := btrim(coalesce(p_body, ''));
  v_id uuid;
  v_today timestamptz := ((now() at time zone 'Asia/Dhaka')::date)::timestamp at time zone 'Asia/Dhaka';
begin
  perform require_active_profile();
  select * into e from events where id = p_event_id;
  if e.id is null or not can_manage_event(p_event_id) then
    raise exception 'Only the organizer''s Admins and Super Admins can message interested people.' using errcode = '42501';
  end if;
  if e.status not in ('published', 'postponed') then
    raise exception 'Messages can be sent only for published or postponed events.' using errcode = 'P0001';
  end if;
  if char_length(v_body) not between 1 and 300 then
    raise exception 'Write a message of 1–300 characters.' using errcode = 'P0001';
  end if;
  if (select count(*) from event_messages where event_id = p_event_id and created_at >= v_today) >= 3 then
    raise exception 'An event can have at most 3 messages per day. Try again tomorrow.' using errcode = 'P0001';
  end if;
  insert into event_messages (event_id, body, sent_by, sender_name)
  values (p_event_id, v_body, auth.uid(), (select full_name from profiles where id = auth.uid()))
  returning id into v_id;
  perform log_action('event.message', 'event', e.id, e.title, jsonb_build_object('message', left(v_body, 300)));
  perform call_edge('notify', jsonb_build_object('kind', 'organizer_message', 'message_id', v_id,
                                                 'actor_id', auth.uid()));
  return v_id;
end $$;

-- ── 5. Announcements (CR-05.3) ──────────────────────────────────────────
-- "This will notify all N people": active accounts of every role.
create or replace function public.announcement_audience()
returns int language plpgsql stable security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can send announcements.' using errcode = '42501';
  end if;
  return (select count(*) from profiles where status = 'active');
end $$;

create or replace function public.send_announcement(p_title text, p_body text, p_link text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_title text := btrim(coalesce(p_title, ''));
  v_body text := btrim(coalesce(p_body, ''));
  v_link text := nullif(btrim(coalesce(p_link, '')), '');
  v_id uuid;
  v_today timestamptz := ((now() at time zone 'Asia/Dhaka')::date)::timestamp at time zone 'Asia/Dhaka';
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can send announcements.' using errcode = '42501';
  end if;
  perform require_active_profile();
  if char_length(v_title) not between 3 and 80 then
    raise exception 'Give a title of 3–80 characters.' using errcode = 'P0001';
  end if;
  if char_length(v_body) not between 3 and 300 then
    raise exception 'Write a text of 3–300 characters.' using errcode = 'P0001';
  end if;
  if v_link is not null and not is_safe_link(v_link) then
    raise exception 'This doesn''t look like a safe web link.' using errcode = 'P0001';
  end if;
  -- One per day for the whole app (CR-05.3.3).
  perform pg_advisory_xact_lock(hashtext('send_announcement'));
  if exists (select 1 from announcements where created_at >= v_today) then
    raise exception 'Only one announcement can be sent per day. Try again tomorrow.' using errcode = 'P0001';
  end if;
  insert into announcements (title, body, link, sent_by) values (v_title, v_body, v_link, auth.uid())
  returning id into v_id;
  perform log_action('announcement.sent', 'announcement', v_id, v_title, jsonb_build_object('body', v_body));
  perform call_edge('notify', jsonb_build_object('kind', 'announcement', 'announcement_id', v_id,
                                                 'actor_id', auth.uid()));
  return v_id;
end $$;

-- ── 6. Unpublish while a report is reviewed (CR-05.2) ───────────────────
create or replace function public.unpublish_event(p_event_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare
  e events;
  v_reason text := btrim(coalesce(p_reason, ''));
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can unpublish events.' using errcode = '42501';
  end if;
  select * into e from events where id = p_event_id for update;
  if e.id is null or e.status not in ('published', 'postponed') then
    raise exception 'Only published or postponed events can be unpublished.' using errcode = 'P0001';
  end if;
  if char_length(v_reason) not between 3 and 300 then
    raise exception 'Give a short reason (3–300 characters).' using errcode = 'P0001';
  end if;
  -- Back to drafts. Interested marks stay (CR-05.2.2); a draft sends no
  -- alert to interested people (notify_event_change ignores drafts).
  update events set status = 'draft', unpublished_at = now(), unpublish_reason = v_reason
   where id = p_event_id;
  update event_reports set status = 'unpublished', reviewed_by = auth.uid(), reviewed_at = now()
   where event_id = p_event_id and status in ('open', 'organizer_fixed');
  perform log_action('event.unpublished', 'event', e.id, e.title, jsonb_build_object('reason', v_reason));
  perform call_edge('notify', jsonb_build_object('kind', 'event_unpublished', 'event_id', e.id,
                                                 'reason', v_reason, 'actor_id', auth.uid()));
end $$;

-- Publishing again clears the unpublish note (the notify function then
-- knows it is not a new event, see migration 27 / notify).
create or replace function public.events_clear_unpublish()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.status in ('published', 'postponed') and old.status = 'draft' then
    new.unpublished_at := null;
    new.unpublish_reason := null;
  end if;
  return new;
end $$;
drop trigger if exists events_clear_unpublish on public.events;
create trigger events_clear_unpublish before update of status on public.events
  for each row execute function public.events_clear_unpublish();

-- My Club shows the reason on the draft (column added at the end).
create or replace view public.feed_events with (security_invoker = true) as
select e.id,
       e.organizer_id,
       o.name  as organizer_name,
       o.type  as organizer_type,
       e.category_id,
       c.name  as category_name,
       e.title,
       e.venue,
       e.description_md,
       e.description_doc,
       e.description_text,
       e.starts_at,
       e.ends_at,
       coalesce(e.ends_at, e.starts_at) as ends_effective,
       e.delete_after,
       e.status,
       e.status_note,
       e.registration_url,
       e.registration_opens_at,
       e.registration_closes_at,
       e.card_date_mode,
       e.card_date_text,
       e.video_url,
       e.video_platform,
       e.video_kind,
       e.video_title,
       e.video_duration_s,
       e.video_cover_path,
       e.video_cover_source,
       e.video_playable,
       e.published_at,
       e.created_at,
       e.updated_at,
       (select p.thumb_path from public.event_photos p
         where p.event_id = e.id order by p.sort_order, p.created_at limit 1) as thumb_path,
       (select count(*)::int from public.event_photos p where p.event_id = e.id) as photo_count,
       exists (select 1 from public.event_interests i
                where i.event_id = e.id and i.user_id = auth.uid()) as is_interested,
       e.unpublish_reason
  from public.events e
  join public.organizers o on o.id = e.organizer_id
  join public.categories c on c.id = e.category_id;

-- ── 7. Function rights ──────────────────────────────────────────────────
revoke execute on function public.feedback_state(uuid), public.rate_event(uuid, int, text),
  public.event_feedback_summary(uuid), public.hide_feedback(uuid, boolean), public.delete_feedback(uuid),
  public.send_event_message(uuid, text), public.announcement_audience(),
  public.send_announcement(text, text, text), public.unpublish_event(uuid, text)
  from public, anon;
grant execute on function public.feedback_state(uuid), public.rate_event(uuid, int, text),
  public.event_feedback_summary(uuid), public.hide_feedback(uuid, boolean), public.delete_feedback(uuid),
  public.send_event_message(uuid, text), public.announcement_audience(),
  public.send_announcement(text, text, text), public.unpublish_event(uuid, text)
  to authenticated;
revoke execute on function public.events_clear_unpublish() from public, anon, authenticated;
