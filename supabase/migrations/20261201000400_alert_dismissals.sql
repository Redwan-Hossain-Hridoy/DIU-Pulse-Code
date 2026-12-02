-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 14 · Deleting alerts (CR-18.3; the dismissal
-- part of B15.1 row 8)
--
-- Each person can delete alerts from their own Alerts tab. Alerts shared
-- with others (a new-event alert) disappear only for that person
-- (CR-18.3.4). Deletions are stored on the server, so they stay deleted
-- after a refresh, on another phone and after reinstalling (CR-18.3.5).
-- The new notification types and preferences of row 8 come with the
-- features that use them (Phase 2 and 3).
-- ════════════════════════════════════════════════════════════════════════

create table if not exists public.notification_dismissals (
  notification_id uuid not null references public.notifications (id) on delete cascade,
  user_id         uuid not null references public.profiles (id) on delete cascade,
  dismissed_at    timestamptz not null default now(),
  primary key (notification_id, user_id)
);
create index if not exists notification_dismissals_user_idx on public.notification_dismissals (user_id);
alter table public.notification_dismissals enable row level security;

revoke all on public.notification_dismissals from anon, authenticated;
grant select on public.notification_dismissals to authenticated;   -- own rows; writes via the functions below
grant all on public.notification_dismissals to service_role;
drop policy if exists "read own dismissals" on public.notification_dismissals;
create policy "read own dismissals" on public.notification_dismissals for select to authenticated
  using (user_id = auth.uid());

-- ── Every alert the signed-in person can see (no paging) ────────────────
-- Same rules as my_inbox() in migration 5, minus the deleted ones. Used by
-- my_inbox, mark_all_read and clear_all_notifications so all three always
-- agree on what "my alerts" are.
create or replace function public.inbox_items(p_uid uuid)
returns table (id uuid, type public.notif_type, title text, body text, event_id uuid,
               data jsonb, created_at timestamptz, is_read boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  v profiles;
  v_prefs notification_preferences;
  v_follows_none boolean;
  v_org uuid;
begin
  select * into v from profiles where profiles.id = p_uid and status = 'active';
  if v.id is null then
    return;
  end if;
  select * into v_prefs from notification_preferences where user_id = v.id;
  select a.organizer_id into v_org from organizer_admins a where a.admin_id = v.id and v.role = 'admin';
  v_follows_none := not exists (select 1 from followed_organizers where user_id = v.id)
                and not exists (select 1 from followed_categories where user_id = v.id);
  return query
    select n.id, n.type, n.title, n.body, n.event_id, n.data, n.created_at,
           exists (select 1 from notification_reads r where r.notification_id = n.id and r.user_id = v.id)
      from notifications n
     where n.created_at >= v.created_at - interval '1 day'
       and coalesce(n.data ->> 'actor_id', '') <> v.id::text
       and not exists (select 1 from notification_dismissals d where d.notification_id = n.id and d.user_id = v.id)
       and (
            (n.audience = 'user' and n.target_user = v.id)
         or (n.audience = 'everyone'
             and (n.type <> 'new_event'
                  or (coalesce(v_prefs.new_events, true)
                      and (v_follows_none
                           or n.organizer_id in (select f.organizer_id from followed_organizers f where f.user_id = v.id)
                           or n.category_id in (select f.category_id from followed_categories f where f.user_id = v.id)))))
         or (n.audience = 'organizer_followers'
             and n.organizer_id in (select f.organizer_id from followed_organizers f where f.user_id = v.id))
         or (n.audience = 'category_followers'
             and n.category_id in (select f.category_id from followed_categories f where f.user_id = v.id))
         or (n.audience = 'organizer_admins' and v.role = 'admin' and n.organizer_id = v_org
             and (n.type <> 'coadmin_change' or coalesce(v_prefs.admin_coadmin_changes, true)))
         or (n.audience = 'super_admins' and v.role = 'super_admin'
             and (n.type <> 'new_report' or coalesce(v_prefs.super_new_reports, true))
             and (n.type <> 'admin_change' or coalesce(v_prefs.super_admin_changes, true)))
       );
end $$;

create or replace function public.my_inbox(p_limit int default 30, p_before timestamptz default null)
returns table (id uuid, type public.notif_type, title text, body text, event_id uuid,
               data jsonb, created_at timestamptz, is_read boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  return query
    select i.* from inbox_items(v.id) i
     where p_before is null or i.created_at < p_before
     order by i.created_at desc, i.id
     limit least(greatest(coalesce(p_limit, 30), 1), 100);
end $$;

create or replace function public.mark_all_read()
returns void language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
begin
  insert into notification_reads (notification_id, user_id)
  select i.id, v.id from inbox_items(v.id) i where not i.is_read
  on conflict do nothing;
end $$;

create or replace function public.unread_count()
returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from inbox_items(auth.uid()) where not is_read
$$;

-- ── CR-18.3.1 / 18.3.2: delete one or several alerts (and Undo) ─────────
create or replace function public.delete_notifications(p_ids uuid[])
returns int language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
  v_n int;
begin
  if coalesce(array_length(p_ids, 1), 0) > 500 then
    raise exception 'Delete at most 500 alerts at a time.' using errcode = 'P0001';
  end if;
  insert into notification_dismissals (notification_id, user_id)
  select i.id, v.id from inbox_items(v.id) i where i.id = any(p_ids)
  on conflict do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end $$;

create or replace function public.restore_notifications(p_ids uuid[])
returns int language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
  v_n int;
begin
  delete from notification_dismissals where user_id = v.id and notification_id = any(p_ids);
  get diagnostics v_n = row_count;
  return v_n;
end $$;

-- ── CR-18.3.3: Clear all ────────────────────────────────────────────────
create or replace function public.clear_all_notifications()
returns int language plpgsql security definer set search_path = public as $$
declare
  v profiles := require_active_profile();
  v_n int;
begin
  insert into notification_dismissals (notification_id, user_id)
  select i.id, v.id from inbox_items(v.id) i
  on conflict do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end $$;

-- ── Rights ──────────────────────────────────────────────────────────────
revoke execute on function public.inbox_items(uuid) from public, anon, authenticated;
do $$
declare
  f text;
begin
  foreach f in array array[
    'my_inbox(int, timestamptz)', 'mark_all_read()', 'unread_count()',
    'delete_notifications(uuid[])', 'restore_notifications(uuid[])', 'clear_all_notifications()']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
