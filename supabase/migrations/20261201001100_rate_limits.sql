-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 21 · Rate limits (CR-27.3; B15.1 row 13)
--
-- check_rate_limit(action, limit, window) counts the caller's recent uses
-- of an action and refuses the one over the limit. Applied here to:
--   report an event      5 per hour        (trigger on event_reports)
--   Interested taps     60 per minute      (trigger on event_interests)
--   name changes         5 per day         (trigger on profiles)
--   link checks         30 per hour        (link-preview function, service role)
-- Organizer messages, announcements and feedback get theirs in Phase 3.
-- ════════════════════════════════════════════════════════════════════════

create table if not exists public.rate_limit_hits (
  user_id uuid not null,
  action  text not null,
  at      timestamptz not null default now()
);
create index if not exists rate_limit_hits_idx on public.rate_limit_hits (user_id, action, at);
alter table public.rate_limit_hits enable row level security;
revoke all on public.rate_limit_hits from anon, authenticated;

create or replace function public.check_rate_limit_for(p_user uuid, p_action text, p_limit int, p_window interval)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_user is null then
    return;
  end if;
  delete from rate_limit_hits where user_id = p_user and action = p_action and at < now() - p_window;
  if (select count(*) from rate_limit_hits where user_id = p_user and action = p_action) >= p_limit then
    raise exception 'Too many tries. Please wait a little and try again.' using errcode = 'P0001';
  end if;
  insert into rate_limit_hits (user_id, action) values (p_user, p_action);
end $$;

create or replace function public.check_rate_limit(p_action text, p_limit int, p_window interval)
returns void language sql security definer set search_path = public as $$
  select public.check_rate_limit_for(auth.uid(), p_action, p_limit, p_window)
$$;

create or replace function public.rate_limit_reports()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform check_rate_limit('report_event', 5, interval '1 hour');
  return new;
end $$;
drop trigger if exists rate_limit_reports on public.event_reports;
create trigger rate_limit_reports before insert on public.event_reports
  for each row execute function public.rate_limit_reports();

create or replace function public.rate_limit_interest()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- Only the person's own taps count (not marks removed with a deleted event).
  if auth.uid() is not null and coalesce(new.user_id, old.user_id) = auth.uid() and pg_trigger_depth() = 1 then
    perform check_rate_limit('interested', 60, interval '1 minute');
  end if;
  return coalesce(new, old);
end $$;
drop trigger if exists rate_limit_interest on public.event_interests;
create trigger rate_limit_interest before insert or delete on public.event_interests
  for each row execute function public.rate_limit_interest();

create or replace function public.rate_limit_name()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.full_name is distinct from old.full_name and auth.uid() = new.id and new.role = 'user' then
    perform check_rate_limit('name_change', 5, interval '1 day');
  end if;
  return new;
end $$;
drop trigger if exists rate_limit_name on public.profiles;
create trigger rate_limit_name before update of full_name on public.profiles
  for each row execute function public.rate_limit_name();

-- Old hits are removed by the nightly clean-up.
create or replace function public.purge_rate_limit_hits()
returns int language sql security definer set search_path = public as $$
  with d as (delete from rate_limit_hits where at < now() - interval '2 days' returning 1)
  select count(*)::int from d
$$;

revoke execute on function public.check_rate_limit_for(uuid, text, int, interval),
  public.purge_rate_limit_hits() from public, anon, authenticated;
grant execute on function public.check_rate_limit_for(uuid, text, int, interval),
  public.purge_rate_limit_hits() to service_role;
revoke execute on function public.check_rate_limit(text, int, interval) from public, anon;
grant execute on function public.check_rate_limit(text, int, interval) to authenticated;
revoke execute on function public.rate_limit_reports(), public.rate_limit_interest(), public.rate_limit_name()
  from public, anon, authenticated;
