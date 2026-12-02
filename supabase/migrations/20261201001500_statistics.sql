-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 25 · Statistics (B15.1 row 11; CR-05.1,
-- CR-05.4, CR-04.1, CR-03.6.3)
--
-- Events are deleted 24 hours after they end, so the Overview chart, the
-- top-5 list, the monthly report and the 30-day rating need numbers that
-- outlive them. stats_daily keeps counts per Dhaka day, organizer and
-- category; stats_monthly_ratings keeps each organizer's rating total and
-- count per month. Neither holds names, IDs of people or text (CR-05.4.2);
-- both are kept 24 months (weekly purge, migration 27).
--
-- Interested numbers are not counted anywhere (your decision D-1.1-5), so
-- the interested_added column of B15.1 is left out. Event emails keep
-- their daily numbers in email_daily_counts (migration 22).
--
-- "None" for announcements (no organizer/category) is the nil UUID, so the
-- primary key needs no NULLs. There are no foreign keys: the numbers stay
-- when an organizer or category is deleted.
-- ════════════════════════════════════════════════════════════════════════

create table if not exists public.stats_daily (
  day                 date not null,
  organizer_id        uuid not null default '00000000-0000-0000-0000-000000000000',
  category_id         uuid not null default '00000000-0000-0000-0000-000000000000',
  published           int not null default 0,
  cancelled           int not null default 0,
  postponed           int not null default 0,
  messages            int not null default 0,
  announcements       int not null default 0,
  reports             int not null default 0,
  reports_closed      int not null default 0,
  reports_dismissed   int not null default 0,
  reports_unpublished int not null default 0,
  rating_sum          int not null default 0,
  rating_count        int not null default 0,
  primary key (day, organizer_id, category_id)
);
create index if not exists stats_daily_day_idx on public.stats_daily (day);

create table if not exists public.stats_monthly_ratings (
  month        date not null,      -- first day of the month (Dhaka)
  organizer_id uuid not null,
  rating_sum   int not null default 0,
  rating_count int not null default 0,
  primary key (month, organizer_id)
);

alter table public.stats_daily           enable row level security;
alter table public.stats_monthly_ratings enable row level security;
revoke all on public.stats_daily, public.stats_monthly_ratings from anon, authenticated;
grant all on public.stats_daily, public.stats_monthly_ratings to service_role;
-- Read only through the functions below.

-- ── 1. Writing the numbers ──────────────────────────────────────────────
create or replace function public.dhaka_today()
returns date language sql stable set search_path = public as $$
  select (now() at time zone 'Asia/Dhaka')::date
$$;

create or replace function public.stats_add(
  p_day date, p_organizer uuid, p_category uuid, p_column text, p_amount int default 1)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_column not in ('published', 'cancelled', 'postponed', 'messages', 'announcements', 'reports',
                      'reports_closed', 'reports_dismissed', 'reports_unpublished', 'rating_sum', 'rating_count') then
    raise exception 'Unknown statistics column %', p_column;
  end if;
  execute format(
    'insert into stats_daily (day, organizer_id, category_id, %1$I) values ($1, $2, $3, $4)
     on conflict (day, organizer_id, category_id) do update set %1$I = stats_daily.%1$I + excluded.%1$I',
    p_column)
  using p_day,
        coalesce(p_organizer, '00000000-0000-0000-0000-000000000000'::uuid),
        coalesce(p_category, '00000000-0000-0000-0000-000000000000'::uuid),
        p_amount;
end $$;

-- Published (first time only), cancelled, postponed (CR-05.1.7).
create or replace function public.stats_on_event()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.published_at is not null and (tg_op = 'INSERT' or old.published_at is null) then
    perform stats_add(dhaka_today(), new.organizer_id, new.category_id, 'published');
  end if;
  if tg_op = 'UPDATE' then
    if new.status = 'cancelled' and old.status <> 'cancelled' then
      perform stats_add(dhaka_today(), new.organizer_id, new.category_id, 'cancelled');
    end if;
    if new.status = 'postponed'
       and (old.status <> 'postponed' or new.starts_at is distinct from old.starts_at) then
      perform stats_add(dhaka_today(), new.organizer_id, new.category_id, 'postponed');
    end if;
  end if;
  return null;
end $$;
drop trigger if exists stats_on_event on public.events;
create trigger stats_on_event after insert or update of status, published_at, starts_at on public.events
  for each row execute function public.stats_on_event();

-- Ratings are kept as numbers when the event is deleted (CR-03.6.3): on
-- the day and in the month the event ended.
create or replace function public.stats_keep_ratings()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_sum int;
  v_count int;
  v_day date := (coalesce(old.ends_at, old.starts_at) at time zone 'Asia/Dhaka')::date;
begin
  select coalesce(sum(stars), 0), count(*) into v_sum, v_count from event_feedback where event_id = old.id;
  if v_count > 0 then
    perform stats_add(v_day, old.organizer_id, old.category_id, 'rating_sum', v_sum);
    perform stats_add(v_day, old.organizer_id, old.category_id, 'rating_count', v_count);
    insert into stats_monthly_ratings (month, organizer_id, rating_sum, rating_count)
    values (date_trunc('month', v_day)::date, old.organizer_id, v_sum, v_count)
    on conflict (month, organizer_id) do update
       set rating_sum = stats_monthly_ratings.rating_sum + excluded.rating_sum,
           rating_count = stats_monthly_ratings.rating_count + excluded.rating_count;
  end if;
  return old;
end $$;
drop trigger if exists stats_keep_ratings on public.events;
create trigger stats_keep_ratings before delete on public.events
  for each row execute function public.stats_keep_ratings();

create or replace function public.stats_on_message()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  e events;
begin
  select * into e from events where id = new.event_id;
  perform stats_add(dhaka_today(), e.organizer_id, e.category_id, 'messages');
  return null;
end $$;
drop trigger if exists stats_on_message on public.event_messages;
create trigger stats_on_message after insert on public.event_messages
  for each row execute function public.stats_on_message();

create or replace function public.stats_on_announcement()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform stats_add(dhaka_today(), null, null, 'announcements');
  return null;
end $$;
drop trigger if exists stats_on_announcement on public.announcements;
create trigger stats_on_announcement after insert on public.announcements
  for each row execute function public.stats_on_announcement();

-- Reports received and how they were handled (CR-05.4.1).
create or replace function public.stats_on_report()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  e events;
begin
  select * into e from events where id = new.event_id;
  if tg_op = 'INSERT' then
    perform stats_add(dhaka_today(), e.organizer_id, e.category_id, 'reports');
  elsif new.status is distinct from old.status and new.status::text in ('closed', 'dismissed', 'unpublished') then
    perform stats_add(dhaka_today(), e.organizer_id, e.category_id, 'reports_' || new.status::text);
  end if;
  return null;
end $$;
drop trigger if exists stats_on_report on public.event_reports;
create trigger stats_on_report after insert or update of status on public.event_reports
  for each row execute function public.stats_on_report();

-- ── 2. Reading the numbers ──────────────────────────────────────────────
-- CR-05.1.4 / 05.1.5: events published per week for the last 8 weeks
-- (7-day periods ending today, oldest first) and the top 5 organizers of
-- this month by events published.
create or replace function public.overview_trends()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_today date := dhaka_today();
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see the overview.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'weeks', (
      select jsonb_agg(jsonb_build_object('start', w.start, 'published',
               coalesce((select sum(s.published) from stats_daily s
                          where s.day between w.start and w.start + 6), 0)) order by w.start)
        from (select v_today - 6 - 7 * g as start from generate_series(0, 7) g) w),
    'top_organizers', coalesce((
      select jsonb_agg(jsonb_build_object('organizer_id', t.organizer_id, 'name', coalesce(o.name, 'Deleted organizer'),
                                          'type', o.type, 'published', t.n) order by t.n desc, o.name)
        from (select s.organizer_id, sum(s.published)::int as n
                from stats_daily s
               where s.day >= date_trunc('month', v_today)::date
                 and s.organizer_id <> '00000000-0000-0000-0000-000000000000'
               group by s.organizer_id
              having sum(s.published) > 0
               order by n desc
               limit 5) t
        left join organizers o on o.id = t.organizer_id), '[]'::jsonb));
end $$;

-- CR-05.1.3 "Needs attention". "n with no one interested" is left out
-- (D-1.1-5).
create or replace function public.needs_attention()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_budget int := config_int('email_daily_budget', 200);
  v_sent int;
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see the overview.' using errcode = '42501';
  end if;
  select coalesce(sum(sent), 0) into v_sent from email_daily_counts where day = dhaka_today();
  return jsonb_build_object(
    'reports', (select count(*) from event_reports where status in ('open', 'organizer_fixed')),
    'drafts', (select count(*) from events where status = 'draft'),
    'organizers_without_admin', (select count(*) from organizers o
                                  where o.is_active
                                    and not exists (select 1 from organizer_admins a
                                                      join profiles p on p.id = a.admin_id and p.role = 'admin'
                                                     where a.organizer_id = o.id)),
    'suspended_admins', (select count(*) from profiles where role = 'admin' and status = 'suspended'),
    'starting_24h', (select count(*) from events
                      where status in ('published', 'postponed')
                        and starts_at > now() and starts_at <= now() + interval '24 hours'),
    'email_limit_reached', v_budget > 0 and v_sent >= v_budget);
end $$;

-- The lists behind "Organizers without an Admin" and "Suspended Admins".
create or replace function public.organizers_without_admin()
returns table (id uuid, name text, type public.organizer_type)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see this list.' using errcode = '42501';
  end if;
  return query
    select o.id, o.name, o.type from organizers o
     where o.is_active
       and not exists (select 1 from organizer_admins a join profiles p on p.id = a.admin_id and p.role = 'admin'
                        where a.organizer_id = o.id)
     order by o.type, o.name;
end $$;

-- CR-05.4: the monthly report (numbers only). p_month is any day of the
-- month; the report covers that Dhaka month.
create or replace function public.monthly_report(p_month date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_from date := date_trunc('month', p_month)::date;
  v_to date := (date_trunc('month', p_month) + interval '1 month')::date - 1;
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can create the monthly report.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'month', v_from,
    'totals', (select jsonb_build_object(
                 'published', coalesce(sum(published), 0), 'cancelled', coalesce(sum(cancelled), 0),
                 'postponed', coalesce(sum(postponed), 0), 'messages', coalesce(sum(messages), 0),
                 'announcements', coalesce(sum(announcements), 0), 'reports', coalesce(sum(reports), 0),
                 'reports_closed', coalesce(sum(reports_closed), 0),
                 'reports_dismissed', coalesce(sum(reports_dismissed), 0),
                 'reports_unpublished', coalesce(sum(reports_unpublished), 0))
                 from stats_daily where day between v_from and v_to),
    'rating', (select jsonb_build_object('sum', coalesce(sum(rating_sum), 0), 'count', coalesce(sum(rating_count), 0))
                 from stats_monthly_ratings where month = v_from),
    'by_category', coalesce((
      select jsonb_agg(jsonb_build_object('name', coalesce(c.name, 'Deleted category'), 'published', t.n)
                       order by t.n desc, c.name)
        from (select category_id, sum(published)::int as n from stats_daily
               where day between v_from and v_to and category_id <> '00000000-0000-0000-0000-000000000000'
               group by category_id having sum(published) > 0) t
        left join categories c on c.id = t.category_id), '[]'::jsonb),
    'by_organizer', coalesce((
      select jsonb_agg(jsonb_build_object('name', coalesce(o.name, 'Deleted organizer'), 'type', o.type,
                                          'published', t.n, 'cancelled', t.c, 'postponed', t.p,
                                          'rating_sum', coalesce(r.rating_sum, 0), 'rating_count', coalesce(r.rating_count, 0))
                       order by t.n desc, o.name)
        from (select organizer_id, sum(published)::int as n, sum(cancelled)::int as c, sum(postponed)::int as p
                from stats_daily
               where day between v_from and v_to and organizer_id <> '00000000-0000-0000-0000-000000000000'
               group by organizer_id
              having sum(published) + sum(cancelled) + sum(postponed) > 0) t
        left join organizers o on o.id = t.organizer_id
        left join stats_monthly_ratings r on r.organizer_id = t.organizer_id and r.month = v_from), '[]'::jsonb));
end $$;

-- ── 3. My Club dashboard (CR-04.1, your decision D-1.1-8: 3 cards) ──────
-- Upcoming events, drafts, open reports, the rating of the last 30 days
-- (kept numbers + events not yet deleted), the next draft deletion and
-- each event's live rating for the rows.
create or replace function public.club_dashboard(p_organizer_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_idle int := config_int('draft_idle_days', 60);
  v_kept_sum int;
  v_kept_count int;
  v_live_sum int;
  v_live_count int;
begin
  if not (is_admin_of(p_organizer_id) or is_super_admin()) then
    raise exception 'Only the organizer''s Admins and Super Admins can see this.' using errcode = '42501';
  end if;
  select coalesce(sum(rating_sum), 0), coalesce(sum(rating_count), 0) into v_kept_sum, v_kept_count
    from stats_daily where organizer_id = p_organizer_id and day >= dhaka_today() - 29;
  select coalesce(sum(f.stars), 0), count(f.*) into v_live_sum, v_live_count
    from event_feedback f join events e on e.id = f.event_id
   where e.organizer_id = p_organizer_id and coalesce(e.ends_at, e.starts_at) >= now() - interval '30 days';
  return jsonb_build_object(
    'upcoming', (select count(*) from events where organizer_id = p_organizer_id
                   and status in ('published', 'postponed') and coalesce(ends_at, starts_at) >= now()),
    'drafts', (select count(*) from events where organizer_id = p_organizer_id and status = 'draft'),
    'reports', (select count(*) from event_reports r join events e on e.id = r.event_id
                 where e.organizer_id = p_organizer_id and r.status in ('open', 'organizer_fixed')),
    'rating_sum', v_kept_sum + v_live_sum,
    'rating_count', v_kept_count + v_live_count,
    -- CR-04.1.3: the next draft deletion by either rule, and which rule.
    'next_draft_deletion', (
      select jsonb_build_object('at', d.at, 'rule', d.rule)
        from (select least(e.delete_after, e.updated_at + make_interval(days => v_idle)) as at,
                     case when e.delete_after <= e.updated_at + make_interval(days => v_idle) then 'end' else 'idle' end as rule
                from events e where e.organizer_id = p_organizer_id and e.status = 'draft'
               order by 1 limit 1) d),
    'event_ratings', coalesce((
      select jsonb_object_agg(x.event_id, jsonb_build_object('average', x.average, 'count', x.n))
        from (select f.event_id, round(avg(f.stars)::numeric, 1) as average, count(*) as n
                from event_feedback f join events e on e.id = f.event_id
               where e.organizer_id = p_organizer_id
               group by f.event_id) x), '{}'::jsonb));
end $$;

revoke execute on function public.stats_add(date, uuid, uuid, text, int), public.stats_on_event(),
  public.stats_keep_ratings(), public.stats_on_message(), public.stats_on_announcement(),
  public.stats_on_report() from public, anon, authenticated;
revoke execute on function public.overview_trends(), public.needs_attention(), public.organizers_without_admin(),
  public.monthly_report(date), public.club_dashboard(uuid) from public, anon;
grant execute on function public.overview_trends(), public.needs_attention(), public.organizers_without_admin(),
  public.monthly_report(date), public.club_dashboard(uuid), public.dhaka_today() to authenticated;
