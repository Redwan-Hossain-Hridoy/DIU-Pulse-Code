-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 18 · New alert kinds and switches (rest of
-- B15.1 row 8)
--
-- Kinds: registration_open, registration_closing (CR-01.2.6/01.2.7),
-- report_on_event, report_outcome (CR-20.4/20.5), organizer_message,
-- announcement, feedback_request (Phase 3 features; added now so the type
-- changes once). Switches: registration_deadlines (Users, default on),
-- email_major_changes (CR-17.2.1, default off), admin_reports ("Reports on
-- our events", default on).
-- "Registration open" follows the same rules as "New event"; report
-- alerts to admins follow their switch.
-- ════════════════════════════════════════════════════════════════════════

alter type public.notif_type add value if not exists 'registration_open';
alter type public.notif_type add value if not exists 'registration_closing';
alter type public.notif_type add value if not exists 'report_on_event';
alter type public.notif_type add value if not exists 'report_outcome';
alter type public.notif_type add value if not exists 'organizer_message';
alter type public.notif_type add value if not exists 'announcement';
alter type public.notif_type add value if not exists 'feedback_request';

alter table public.notification_preferences
  add column if not exists registration_deadlines boolean not null default true,
  add column if not exists email_major_changes    boolean not null default false,
  add column if not exists admin_reports          boolean not null default true;

-- ── Inbox rules with the new kinds ──────────────────────────────────────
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
             and (n.type not in ('new_event', 'registration_open')
                  or (coalesce(v_prefs.new_events, true)
                      and (v_follows_none
                           or n.organizer_id in (select f.organizer_id from followed_organizers f where f.user_id = v.id)
                           or n.category_id in (select f.category_id from followed_categories f where f.user_id = v.id)))))
         or (n.audience = 'organizer_followers'
             and n.organizer_id in (select f.organizer_id from followed_organizers f where f.user_id = v.id))
         or (n.audience = 'category_followers'
             and n.category_id in (select f.category_id from followed_categories f where f.user_id = v.id))
         or (n.audience = 'organizer_admins' and v.role = 'admin' and n.organizer_id = v_org
             and (n.type <> 'coadmin_change' or coalesce(v_prefs.admin_coadmin_changes, true))
             and (n.type not in ('report_on_event', 'report_outcome') or coalesce(v_prefs.admin_reports, true)))
         or (n.audience = 'super_admins' and v.role = 'super_admin'
             and (n.type <> 'new_report' or coalesce(v_prefs.super_new_reports, true))
             and (n.type <> 'admin_change' or coalesce(v_prefs.super_admin_changes, true)))
       );
end $$;

revoke execute on function public.inbox_items(uuid) from public, anon, authenticated;
