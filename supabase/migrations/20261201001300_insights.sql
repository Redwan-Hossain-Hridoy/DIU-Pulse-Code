-- DIU Pulse 1.1 – Phase 2, migration 13: Insights (CR-07).
--
-- CR-07.2 / CR-07.3: Insights counts every upcoming event – published or
-- postponed and not ended (events happening now included). Drafts and
-- cancelled events are never counted. Because events start at most 60 days
-- ahead (CR-01.1) this covers at most the next 60 days; the 14-day window is
-- removed. The lists behind each number are read from feed_events with the
-- same rule, so a row's number always equals the length of its list.
--
-- insights_summary() returns one row:
--   total              – all counted events
--   registration_open  – counted events whose registration is open now
--   following          – counted events from followed organizers or
--                        categories; null when the caller follows nothing
--   categories         – [{category_id, category_name, event_count}], most
--                        events first, categories without events left out
-- Only public information is used (CR-07.4.4); no names.

create or replace function public.insights_summary()
returns table (total int, registration_open int, following int, categories jsonb)
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_follows boolean;
begin
  perform require_active_profile();
  v_follows := exists (select 1 from followed_organizers where user_id = v_me)
            or exists (select 1 from followed_categories where user_id = v_me);
  return query
  with counted as (
    select e.id, e.organizer_id, e.category_id, e.registration_opens_at, e.registration_closes_at
      from events e
     where e.status in ('published', 'postponed')
       and coalesce(e.ends_at, e.starts_at) >= now()
  )
  select (select count(*) from counted)::int,
         (select count(*) from counted c
           where c.registration_closes_at is not null
             and c.registration_closes_at > now()
             and (c.registration_opens_at is null or c.registration_opens_at <= now()))::int,
         case when v_follows then
           (select count(*) from counted c
             where c.organizer_id in (select organizer_id from followed_organizers where user_id = v_me)
                or c.category_id in (select category_id from followed_categories where user_id = v_me))::int
         end,
         coalesce((select jsonb_agg(jsonb_build_object('category_id', x.id, 'category_name', x.name,
                                                       'event_count', x.n) order by x.n desc, lower(x.name))
                     from (select g.id, g.name, count(*) as n
                             from counted c join categories g on g.id = c.category_id
                            group by g.id, g.name) x), '[]'::jsonb);
end $$;

revoke execute on function public.insights_summary() from public, anon;
grant execute on function public.insights_summary() to authenticated;

-- The 14-day function is no longer used by the app (CR-07.2.1).
drop function if exists public.insights_next_14_days();
