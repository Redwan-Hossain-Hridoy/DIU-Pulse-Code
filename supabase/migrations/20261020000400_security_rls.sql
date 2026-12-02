-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Migration 4 · Role helpers, table rights and Row Level
-- Security (backend spec 4.9 and section 6, Table 6.1)
--
-- Principle: the app's publishable key is public, so the database itself
-- must refuse anything a role may not do. First every right is removed
-- from the app roles, then only what Table 6.1 allows is granted back.
-- Writes with extra rules go through the functions in migration 5.
-- ════════════════════════════════════════════════════════════════════════

-- ── 4.9 Role helper functions ───────────────────────────────────────────
-- They read the live profile on every request, so a role change or a
-- suspension takes effect immediately. Suspended accounts get no role.
create or replace function public.my_role()
returns public.user_role language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid() and status = 'active'
$$;

create or replace function public.is_super_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(my_role() = 'super_admin', false)
$$;

create or replace function public.is_original_super_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles
                 where id = auth.uid() and status = 'active'
                   and role = 'super_admin' and is_original_super_admin)
$$;

create or replace function public.is_admin_of(org uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(my_role() = 'admin', false)
     and exists (select 1 from organizer_admins a where a.admin_id = auth.uid() and a.organizer_id = org)
$$;

create or replace function public.my_organizer_id()
returns uuid language sql stable security definer set search_path = public as $$
  select a.organizer_id from organizer_admins a
   where a.admin_id = auth.uid() and coalesce(my_role() = 'admin', false)
$$;

create or replace function public.can_manage_event(ev uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from events e
                 where e.id = ev and (is_admin_of(e.organizer_id) or is_super_admin()))
$$;

-- Storage paths start with the organizer id: {organizer_id}/{event_id}/file.
create or replace function public.can_manage_organizer_folder(folder text)
returns boolean language sql stable security definer set search_path = public as $$
  select is_super_admin()
      or (coalesce(my_role() = 'admin', false)
          and exists (select 1 from organizer_admins a
                      where a.admin_id = auth.uid() and a.organizer_id::text = folder))
$$;

revoke execute on function public.my_role(), public.is_super_admin(), public.is_original_super_admin(),
  public.is_admin_of(uuid), public.my_organizer_id(), public.can_manage_event(uuid),
  public.can_manage_organizer_folder(text) from public, anon;
grant execute on function public.my_role(), public.is_super_admin(), public.is_original_super_admin(),
  public.is_admin_of(uuid), public.my_organizer_id(), public.can_manage_event(uuid),
  public.can_manage_organizer_folder(text) to authenticated;

-- Internal trigger/helper functions are never called by the app directly.
revoke execute on function public.set_updated_at(), public.events_before_write(), public.event_photos_limit(),
  public.count_going(), public.count_saves(), public.going_window(), public.profiles_after_insert(),
  public.protect_profile_columns(), public.log_event_activity(), public.log_reference_activity()
  from public, anon, authenticated;

-- ── Table rights: start from nothing, then grant Table 6.1 ──────────────
revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;

-- Read-only reference data. app_config and the domain list are also
-- readable before sign-in (System check, minimum-version check).
grant select on public.app_config, public.allowed_email_domains to anon, authenticated;
grant select on public.departments, public.organizers, public.categories to authenticated;
grant insert, update, delete on public.organizers to authenticated;
grant insert on public.categories to authenticated;
grant delete on public.categories to authenticated;

grant select on public.profiles to authenticated;               -- no direct writes (RPC / Edge Function)
grant select on public.organizer_admins to authenticated;       -- writes via Edge Function

grant select, delete on public.events to authenticated;
grant insert (organizer_id, category_id, title, description_md, venue, starts_at, ends_at,
              video_url, registration_url)
  on public.events to authenticated;
grant update (category_id, title, description_md, venue, starts_at, ends_at,
              video_url, registration_url)
  on public.events to authenticated;                           -- status changes via RPC only

grant select, delete on public.event_photos to authenticated;
grant insert (event_id, full_path, thumb_path, width, height, bytes, sort_order)
  on public.event_photos to authenticated;
grant update (sort_order) on public.event_photos to authenticated;

grant select on public.event_going, public.event_saves to authenticated;   -- writes via toggle_* RPC
grant select on public.event_reports to authenticated;                     -- writes via RPC
grant select on public.notification_reads to authenticated;                -- writes via mark_read RPC

grant select, insert, update on public.notification_preferences to authenticated;
grant select, insert, delete on public.followed_organizers, public.followed_categories to authenticated;
grant select, delete on public.device_tokens to authenticated;             -- writes via RPC
grant select on public.consent_records to authenticated;                   -- writes via RPC
grant select on public.activity_log to authenticated;                      -- Super Admins only (policy)
-- notifications, reminders_sent and email_exceptions: no app access at all.

-- ── Policies (Table 6.1) ────────────────────────────────────────────────

-- app_config, allowed_email_domains: everyone may read.
create policy "read config" on public.app_config for select to anon, authenticated using (true);
create policy "read domains" on public.allowed_email_domains for select to anon, authenticated using (true);

-- departments / organizers / categories: everyone signed in reads; Super Admins manage.
create policy "read departments" on public.departments for select to authenticated using (true);

create policy "read organizers" on public.organizers for select to authenticated using (true);
create policy "super admins add organizers" on public.organizers for insert to authenticated
  with check (public.is_super_admin());
create policy "super admins edit organizers" on public.organizers for update to authenticated
  using (public.is_super_admin()) with check (public.is_super_admin());
create policy "super admins delete organizers" on public.organizers for delete to authenticated
  using (public.is_super_admin());

create policy "read categories" on public.categories for select to authenticated using (true);
create policy "super admins add categories" on public.categories for insert to authenticated
  with check (public.is_super_admin() and not is_system);
create policy "super admins delete categories" on public.categories for delete to authenticated
  using (public.is_super_admin() and not is_system);

-- profiles: own row; Super Admins read every Admin and Super Admin.
create policy "read own profile" on public.profiles for select to authenticated
  using (id = auth.uid());
create policy "super admins read staff profiles" on public.profiles for select to authenticated
  using (role in ('admin', 'super_admin') and public.is_super_admin());

-- organizer_admins: an admin sees the rows of their organizer; Super Admins see all.
create policy "read organizer admins" on public.organizer_admins for select to authenticated
  using (public.is_super_admin() or organizer_id = public.my_organizer_id());

-- events
create policy "read visible events" on public.events for select to authenticated
  using (status in ('published', 'cancelled', 'postponed')
         or public.is_admin_of(organizer_id) or public.is_super_admin());
create policy "admins create events for own organizer" on public.events for insert to authenticated
  with check ((public.is_admin_of(organizer_id) or public.is_super_admin()) and status = 'draft');
create policy "admins edit own organizer events" on public.events for update to authenticated
  using (public.is_admin_of(organizer_id) or public.is_super_admin())
  with check (public.is_admin_of(organizer_id) or public.is_super_admin());
create policy "admins delete own organizer events" on public.events for delete to authenticated
  using (public.is_admin_of(organizer_id) or public.is_super_admin());

-- event_photos: visible with their event; managed by the event's managers.
create policy "read photos of visible events" on public.event_photos for select to authenticated
  using (exists (select 1 from public.events e where e.id = event_id));
create policy "managers add photos" on public.event_photos for insert to authenticated
  with check (public.can_manage_event(event_id));
create policy "managers reorder photos" on public.event_photos for update to authenticated
  using (public.can_manage_event(event_id)) with check (public.can_manage_event(event_id));
create policy "managers delete photos" on public.event_photos for delete to authenticated
  using (public.can_manage_event(event_id));

-- Going / Saved: own rows only (attendee lists only through going_list()).
create policy "read own going" on public.event_going for select to authenticated
  using (user_id = auth.uid());
create policy "read own saves" on public.event_saves for select to authenticated
  using (user_id = auth.uid());

-- Reports: reporters read their own; Super Admins read all.
create policy "read reports" on public.event_reports for select to authenticated
  using (reporter_id = auth.uid() or public.is_super_admin());

-- Inbox read marks
create policy "read own read marks" on public.notification_reads for select to authenticated
  using (user_id = auth.uid());

-- Preferences and follows: own rows.
create policy "own preferences read" on public.notification_preferences for select to authenticated
  using (user_id = auth.uid());
create policy "own preferences insert" on public.notification_preferences for insert to authenticated
  with check (user_id = auth.uid());
create policy "own preferences update" on public.notification_preferences for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy "own followed organizers" on public.followed_organizers for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own followed categories" on public.followed_categories for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Device tokens: own rows (registration goes through register_device_token()).
create policy "own device tokens read" on public.device_tokens for select to authenticated
  using (user_id = auth.uid());
create policy "own device tokens delete" on public.device_tokens for delete to authenticated
  using (user_id = auth.uid());

-- Consent history: own rows.
create policy "own consent records" on public.consent_records for select to authenticated
  using (user_id = auth.uid());

-- Activity Log: Super Admins read; nobody updates or deletes.
create policy "super admins read activity log" on public.activity_log for select to authenticated
  using (public.is_super_admin());
