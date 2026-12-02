-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 13 · New organizers and list helpers
-- (CR-16, CR-02.6.4, CR-22.4; the organizer part of B15.1 row 7)
--
-- • Adds Psychological Services Center (institute) and Green Earth Club,
--   Software Quality Assurance & Testing Club and Industrial Innovation
--   Club (clubs) only if they are missing, so running it twice is safe.
--   Result: 57 clubs and 12 institutes (Appendix 1).
-- • upcoming_event_counts(): the pulse-icon numbers of the Organizer and
--   Category lists (upcoming = published or postponed, not ended).
-- • category_active_events(): the number shown in the category delete
--   confirmation (drafts, published or postponed events not ended).
-- Organizer logos, links and contact persons (rest of row 7) come with
-- the organizer pages in Phase 2.
-- ════════════════════════════════════════════════════════════════════════

-- ── CR-16.1, CR-16.2: new organizers (insert if missing) ────────────────
insert into public.organizers (name, type)
select v.name, v.type::public.organizer_type
  from (values ('Green Earth Club', 'club'),
               ('Industrial Innovation Club', 'club'),
               ('Software Quality Assurance & Testing Club', 'club'),
               ('Psychological Services Center', 'institute')) as v(name, type)
 where not exists (select 1 from public.organizers o where lower(o.name) = lower(v.name));

-- ── CR-02.6.4: upcoming events per organizer and per category ───────────
create or replace function public.upcoming_event_counts()
returns table (kind text, ref_id uuid, upcoming bigint)
language sql stable security definer set search_path = public as $$
  with up as (
    select organizer_id, category_id
      from events
     where status in ('published', 'postponed')
       and coalesce(ends_at, starts_at) >= now())
  select 'organizer', organizer_id, count(*) from up group by organizer_id
  union all
  select 'category', category_id, count(*) from up group by category_id
$$;

-- ── CR-22.4.2: active events of a category (before deleting it) ─────────
create or replace function public.category_active_events(p_category_id uuid)
returns int language plpgsql stable security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can delete categories.' using errcode = '42501';
  end if;
  return (select count(*)::int from events
           where category_id = p_category_id
             and (status = 'draft'
                  or (status in ('published', 'postponed') and coalesce(ends_at, starts_at) >= now())));
end $$;

-- Index for the "upcoming" lists (B15.5: events(status, starts_at, organizer_id)).
create index if not exists events_status_start_org_idx on public.events (status, starts_at, organizer_id);

revoke execute on function public.upcoming_event_counts(), public.category_active_events(uuid) from public, anon;
grant execute on function public.upcoming_event_counts(), public.category_active_events(uuid) to authenticated;
