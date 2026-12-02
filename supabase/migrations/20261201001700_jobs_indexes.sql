-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 27 · Scheduled work and indexes (B15.1 row 14,
-- B15.5)
--
-- * Feedback requests (CR-03.6.1): due_feedback_requests() for the
--   reminders job — interested people of events that ended at least 1 hour
--   ago, not cancelled, not yet deleted; once per person (reminders_sent
--   kind 'feedback').
-- * Announcements are kept 15 days (CR-05.3.4): purge_announcements(), run
--   by the nightly clean-up. Their dismissals go with them (cascade).
-- * Statistics older than 24 months: purge_old_statistics(), weekly job
--   'purge-statistics' (Sunday 03:30 Dhaka).
-- * Indexes of B15.5 that do not exist yet.
-- The statistics of deleted events are written by the BEFORE DELETE
-- trigger of migration 25, so every way of deleting an event keeps them.
-- ════════════════════════════════════════════════════════════════════════

alter table public.reminders_sent drop constraint if exists reminders_sent_kind_check;
alter table public.reminders_sent add constraint reminders_sent_kind_check
  check (kind in ('1d', '1h', 'reg_close', 'feedback'));

create or replace function public.due_feedback_requests(p_limit int default 500)
returns table (event_id uuid, user_id uuid, title text, organizer_name text, delete_after timestamptz)
language sql stable security definer set search_path = public as $$
  select e.id, i.user_id, e.title, o.name, e.delete_after
    from events e
    join event_interests i on i.event_id = e.id
    join organizers o on o.id = e.organizer_id
    join profiles p on p.id = i.user_id and p.status = 'active'
   where e.status in ('published', 'postponed')
     and coalesce(e.ends_at, e.starts_at) <= now() - interval '1 hour'
     and e.delete_after > now() + interval '30 minutes'
     and not exists (select 1 from event_feedback f where f.event_id = e.id and f.user_id = i.user_id)
     and not exists (select 1 from reminders_sent r
                      where r.event_id = e.id and r.user_id = i.user_id and r.kind = 'feedback')
   order by coalesce(e.ends_at, e.starts_at), e.id
   limit least(greatest(coalesce(p_limit, 500), 1), 2000)
$$;

create or replace function public.purge_announcements()
returns int language plpgsql security definer set search_path = public as $$
declare
  n int;
begin
  delete from notifications where type = 'announcement' and created_at < now() - interval '15 days';
  with d as (delete from announcements where created_at < now() - interval '15 days' returning 1)
  select count(*)::int into n from d;
  return n;
end $$;

create or replace function public.purge_old_statistics()
returns int language plpgsql security definer set search_path = public as $$
declare
  v_cut date := (date_trunc('month', dhaka_today()) - interval '24 months')::date;
  a int;
  b int;
begin
  with d as (delete from stats_daily where day < v_cut returning 1) select count(*)::int into a from d;
  with d as (delete from stats_monthly_ratings where month < v_cut returning 1) select count(*)::int into b from d;
  return a + b;
end $$;

revoke execute on function public.due_feedback_requests(int), public.purge_announcements(),
  public.purge_old_statistics() from public, anon, authenticated;
grant execute on function public.due_feedback_requests(int), public.purge_announcements(),
  public.purge_old_statistics() to service_role;

-- Sunday 21:30 UTC = Monday 03:30 Dhaka, after the nightly clean-up.
select cron.schedule('purge-statistics', '30 21 * * 0', $job$ select public.purge_old_statistics() $job$);

-- ── B15.5 indexes not created earlier ───────────────────────────────────
create index if not exists events_registration_closes_idx on public.events (registration_closes_at)
  where registration_closes_at is not null;
create index if not exists event_reports_event_status_idx on public.event_reports (event_id, status);
create index if not exists notifications_type_created_idx on public.notifications (type, created_at);
