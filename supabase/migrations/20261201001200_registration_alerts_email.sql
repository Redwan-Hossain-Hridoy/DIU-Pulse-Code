-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 22 · Registration alerts and email alerts
-- (CR-01.2.6, CR-01.2.7, CR-17.2; the Phase 2 part of B15.1 row 14)
--
-- 1. Helpers for the reminders job: "Registration open: <event>" for
--    followers when registration opens later than the event was published,
--    and "Registration closes tomorrow: <event>" for interested people,
--    24 hours before the deadline, only while more than 3 hours remain.
-- 2. Email alerts (opt-in, CR-17.2): a queue written by the notify
--    function, sent by the email function every 5 minutes. Changes to the
--    same event within 15 minutes go out as one email. A daily budget stops
--    sending before the provider's limit; only numbers are kept.
-- 3. A random secret in Vault signs the "Turn off these emails" link.
-- 4. Jobs: send-emails every 5 minutes.
-- ════════════════════════════════════════════════════════════════════════

-- ── 1. Registration alerts ──────────────────────────────────────────────
alter table public.reminders_sent drop constraint if exists reminders_sent_kind_check;
alter table public.reminders_sent add constraint reminders_sent_kind_check
  check (kind in ('1d', '1h', 'reg_close'));

create or replace function public.due_registration_open(p_limit int default 50)
returns table (event_id uuid, organizer_id uuid, category_id uuid, title text, organizer_name text,
               closes_at timestamptz)
language sql stable security definer set search_path = public as $$
  select e.id, e.organizer_id, e.category_id, e.title, o.name, e.registration_closes_at
    from events e join organizers o on o.id = e.organizer_id
   where e.status in ('published', 'postponed')
     and e.registration_opens_at is not null
     and e.registration_opens_at <= now()
     and e.registration_opens_at > coalesce(e.published_at, e.created_at)
     and e.registration_closes_at > now()
     and not e.registration_open_notified
   order by e.registration_opens_at
   limit least(greatest(coalesce(p_limit, 50), 1), 200)
$$;

create or replace function public.mark_registration_open_sent(p_event_id uuid)
returns void language sql security definer set search_path = public as $$
  update events set registration_open_notified = true where id = p_event_id
$$;

create or replace function public.due_registration_closing(p_limit int default 500)
returns table (event_id uuid, user_id uuid, title text, closes_at timestamptz, organizer_name text)
language sql stable security definer set search_path = public as $$
  select e.id, i.user_id, e.title, e.registration_closes_at, o.name
    from events e
    join event_interests i on i.event_id = e.id
    join organizers o on o.id = e.organizer_id
    join profiles p on p.id = i.user_id and p.status = 'active'
   where e.status in ('published', 'postponed')
     and e.registration_closes_at is not null
     and e.registration_closes_at <= now() + interval '24 hours 10 minutes'
     and e.registration_closes_at > now() + interval '3 hours'
     and (e.registration_opens_at is null or e.registration_opens_at <= now())
     -- CR-01.2.13: not for events published less than 24 hours before the deadline.
     and coalesce(e.published_at, e.created_at) <= e.registration_closes_at - interval '24 hours'
     and not exists (select 1 from reminders_sent r
                      where r.event_id = e.id and r.user_id = i.user_id and r.kind = 'reg_close')
   order by e.registration_closes_at, e.id
   limit least(greatest(coalesce(p_limit, 500), 1), 2000)
$$;

-- A new deadline means a new "closes tomorrow" alert.
create or replace function public.reset_registration_reminder()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.registration_closes_at is distinct from old.registration_closes_at then
    delete from reminders_sent where event_id = new.id and kind = 'reg_close';
  end if;
  return null;
end $$;
drop trigger if exists reset_registration_reminder on public.events;
create trigger reset_registration_reminder after update of registration_closes_at on public.events
  for each row execute function public.reset_registration_reminder();

-- ── 2. Email queue (CR-17.2) ────────────────────────────────────────────
create table if not exists public.email_queue (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  event_id   uuid references public.events (id) on delete set null,
  kind       text not null check (kind in ('cancelled', 'postponed', 'time', 'venue')),
  event_title text not null,
  details    text not null default '',
  created_at timestamptz not null default now(),
  sent_at    timestamptz,
  skipped    boolean not null default false
);
create index if not exists email_queue_pending_idx on public.email_queue (created_at) where sent_at is null and not skipped;
alter table public.email_queue enable row level security;
revoke all on public.email_queue from anon, authenticated;
grant all on public.email_queue to service_role;

-- Numbers only (CR-17.2.4): emails sent and skipped per day.
create table if not exists public.email_daily_counts (
  day     date primary key,
  sent    int not null default 0,
  skipped int not null default 0
);
alter table public.email_daily_counts enable row level security;
revoke all on public.email_daily_counts from anon, authenticated;
grant all on public.email_daily_counts to service_role;

create or replace function public.count_email(p_sent int, p_skipped int)
returns void language sql security definer set search_path = public as $$
  insert into email_daily_counts (day, sent, skipped)
  values ((now() at time zone 'Asia/Dhaka')::date, greatest(p_sent, 0), greatest(p_skipped, 0))
  on conflict (day) do update set sent = email_daily_counts.sent + excluded.sent,
                                  skipped = email_daily_counts.skipped + excluded.skipped
$$;

-- People who asked for emails about this event's major changes.
create or replace function public.email_audience(p_event_id uuid)
returns table (user_id uuid)
language sql stable security definer set search_path = public as $$
  select i.user_id
    from event_interests i
    join profiles p on p.id = i.user_id and p.status = 'active'
    join notification_preferences n on n.user_id = i.user_id
   where i.event_id = p_event_id and n.email_major_changes and n.master
$$;

-- ── 3. Signing secret for the turn-off link ─────────────────────────────
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'email_link_key') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'email_link_key',
                                'Signs the "Turn off these emails" link in event emails');
  end if;
end $$;

create or replace function public.email_link_key()
returns text language sql stable security definer set search_path = public as $$
  select decrypted_secret from vault.decrypted_secrets where name = 'email_link_key'
$$;

-- The link turns email alerts off for that person (no sign-in needed).
create or replace function public.turn_off_email_alerts(p_user uuid)
returns boolean language sql security definer set search_path = public as $$
  with u as (update notification_preferences set email_major_changes = false, updated_at = now()
              where user_id = p_user returning 1)
  select exists (select 1 from u)
$$;

revoke execute on function public.due_registration_open(int), public.mark_registration_open_sent(uuid),
  public.due_registration_closing(int), public.reset_registration_reminder(), public.count_email(int, int),
  public.email_audience(uuid), public.email_link_key(), public.turn_off_email_alerts(uuid)
  from public, anon, authenticated;
grant execute on function public.due_registration_open(int), public.mark_registration_open_sent(uuid),
  public.due_registration_closing(int), public.count_email(int, int), public.email_audience(uuid),
  public.email_link_key(), public.turn_off_email_alerts(uuid) to service_role;

-- ── 4. Jobs ─────────────────────────────────────────────────────────────
select cron.schedule('send-emails', '*/5 * * * *',
  $job$ select public.call_edge('email', '{"task":"send"}'::jsonb, 60000) $job$);
