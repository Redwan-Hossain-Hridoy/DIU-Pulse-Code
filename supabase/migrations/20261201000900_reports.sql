-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 19 · Reports for organizers (CR-20; B15.1
-- row 9 without unpublish_event, which comes with CR-05.2 in Phase 3)
--
-- States: open → organizer_fixed (optional) → closed / dismissed /
-- unpublished ("actioned" becomes "closed"). Admins see reports on their
-- own organizer's events without the reporter's name or email, can respond
-- (≤ 300 characters) and mark them fixed. Super Admins close or dismiss;
-- the organizer's Admins get the outcome. Every action is logged.
-- ════════════════════════════════════════════════════════════════════════

alter table public.event_reports
  add column if not exists admin_response     text check (admin_response is null or char_length(admin_response) <= 300),
  add column if not exists admin_responded_at timestamptz,
  add column if not exists admin_responded_by uuid references public.profiles (id) on delete set null;

-- Still one unresolved report per person per event.
drop index if exists public.event_reports_one_open;
create unique index event_reports_one_open on public.event_reports (event_id, reporter_id)
  where status in ('open', 'organizer_fixed');

-- CR-20.1 / 20.2 / 20.8: the Admin's list, never with the reporter.
create or replace function public.my_organizer_reports()
returns table (report_id uuid, event_id uuid, event_title text, reason public.report_reason, details text,
               status public.report_status, created_at timestamptz, admin_response text,
               admin_responded_at timestamptz, reviewed_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare
  v_org uuid;
begin
  perform require_active_profile();
  v_org := my_organizer_id();
  if v_org is null then
    raise exception 'Only an organizer''s admins can see its reports.' using errcode = '42501';
  end if;
  return query
    select r.id, e.id, e.title, r.reason, r.details, r.status, r.created_at, r.admin_response,
           r.admin_responded_at, r.reviewed_at
      from event_reports r
      join events e on e.id = r.event_id
     where e.organizer_id = v_org
     order by (r.status in ('open', 'organizer_fixed')) desc, r.created_at desc
     limit 200;
end $$;

-- CR-20.3: respond and/or mark as fixed.
create or replace function public.respond_to_report(p_report_id uuid, p_response text, p_mark_fixed boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_event uuid;
  v_status report_status;
  v_title text;
  v_text text := nullif(btrim(coalesce(p_response, '')), '');
begin
  perform require_active_profile();
  select r.event_id, r.status into v_event, v_status from event_reports r where r.id = p_report_id;
  if v_event is null then
    raise exception 'This report no longer exists.' using errcode = 'P0001';
  end if;
  if not (is_super_admin() or exists (select 1 from events e where e.id = v_event and is_admin_of(e.organizer_id))) then
    raise exception 'Only this organizer''s admins can respond to its reports.' using errcode = '42501';
  end if;
  if v_status not in ('open', 'organizer_fixed') then
    raise exception 'This report was already reviewed.' using errcode = 'P0001';
  end if;
  if v_text is not null and char_length(v_text) > 300 then
    raise exception 'The response can have at most 300 characters.' using errcode = 'P0001';
  end if;
  if v_text is null and not coalesce(p_mark_fixed, false) then
    raise exception 'Write a response or mark the report as fixed.' using errcode = 'P0001';
  end if;
  update event_reports
     set admin_response     = coalesce(v_text, admin_response),
         admin_responded_at = case when v_text is not null then now() else admin_responded_at end,
         admin_responded_by = case when v_text is not null then auth.uid() else admin_responded_by end,
         status = case when coalesce(p_mark_fixed, false) then 'organizer_fixed'::report_status else status end
   where id = p_report_id;
  select title into v_title from events where id = v_event;
  perform log_action(case when coalesce(p_mark_fixed, false) then 'report.organizer_fixed' else 'report.responded' end,
                     'event', v_event, v_title, jsonb_build_object('report_id', p_report_id));
end $$;

-- CR-20.4: Super Admins close or dismiss; the organizer's Admins are told.
drop function if exists public.review_report(uuid, public.report_status);
create or replace function public.review_report(p_report_id uuid, p_status public.report_status)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_event uuid;
  v_title text;
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can review reports.' using errcode = '42501';
  end if;
  if p_status::text not in ('closed', 'dismissed') then
    raise exception 'Choose Close or Dismiss.' using errcode = 'P0001';
  end if;
  update event_reports set status = p_status, reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_report_id and status in ('open', 'organizer_fixed')
  returning event_id into v_event;
  if v_event is null then
    raise exception 'This report no longer exists or was already reviewed.' using errcode = 'P0001';
  end if;
  select title into v_title from events where id = v_event;
  perform log_action('report.' || p_status::text, 'event', v_event, v_title, jsonb_build_object('report_id', p_report_id));
  perform call_edge('notify', jsonb_build_object('kind', 'report_outcome', 'report_id', p_report_id,
                                                 'actor_id', auth.uid()));
end $$;

-- Super Admins' list: open and fixed-by-organizer reports, with the
-- organizer's response and the reporter (as before).
drop function if exists public.open_reports();
create or replace function public.open_reports()
returns table (report_id uuid, event_id uuid, event_title text, organizer_name text,
               reason public.report_reason, details text, reporter_name text, created_at timestamptz,
               open_count bigint, status public.report_status, admin_response text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see reports.' using errcode = '42501';
  end if;
  return query
    select r.id, e.id, e.title, o.name, r.reason, r.details, p.full_name, r.created_at,
           count(*) over (partition by e.id), r.status, r.admin_response
      from event_reports r
      join events e on e.id = r.event_id
      join organizers o on o.id = e.organizer_id
      left join profiles p on p.id = r.reporter_id
     where r.status in ('open', 'organizer_fixed')
     order by r.created_at desc;
end $$;

revoke execute on function public.my_organizer_reports(), public.respond_to_report(uuid, text, boolean),
  public.review_report(uuid, public.report_status), public.open_reports() from public, anon;
grant execute on function public.my_organizer_reports(), public.respond_to_report(uuid, text, boolean),
  public.review_report(uuid, public.report_status), public.open_reports() to authenticated;
