-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Migration 10 · Scheduled jobs (backend spec 11, 4.3, 7.3, 9.7, 9.9)
--
-- pg_cron runs every job inside Supabase. Each job only calls
-- call_edge(), which reads the project URL and the shared secret from
-- Vault – no key ever appears in the job text. Times are UTC (Dhaka = UTC+6).
--
--   reminders            */10 * * * *   every 10 min   Going reminders 1 day / 1 hour
--   cleanup-events       */30 * * * *   every 30 min   events past delete_after + their photos
--   daily-admin-summary  0 14 * * *     8:00 pm        new Going sign-ups to admins
--   nightly-purge        0 21 * * *     3:00 am        idle drafts, old inbox / log / reports,
--                                                      unused phones, unfinished sign-ups, stray photos
--   purge-cron-history   30 21 * * *    3:30 am        keeps cron's own run log small
-- ════════════════════════════════════════════════════════════════════════

create extension if not exists pg_cron;

-- call_edge() gains a timeout: clean-up can take longer than a trigger call.
drop function if exists public.call_edge(text, jsonb);
create or replace function public.call_edge(p_function text, p_body jsonb, p_timeout_ms int default 10000)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_url text;
  v_key text;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'cron_key';
  if v_url is null or v_key is null then
    return;   -- project URL not stored yet (supabase/manual/02_vault_project_url_*.sql)
  end if;
  perform net.http_post(
    url := rtrim(v_url, '/') || '/functions/v1/' || p_function,
    body := p_body,
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_key),
    timeout_milliseconds := greatest(1000, least(coalesce(p_timeout_ms, 10000), 300000)));
exception when others then
  raise warning 'call_edge(%) failed: %', p_function, sqlerrm;
end $$;
revoke execute on function public.call_edge(text, jsonb, int) from public, anon, authenticated;

-- ── Helpers for the cleanup function (service role only) ───────────────

-- Accounts whose email was verified but whose profile was never completed
-- within 24 hours (spec 4.3). Addresses on the email exception list (the
-- Original Super Admin) are never touched.
create or replace function public.unfinished_registrations(p_limit int default 50)
returns table (user_id uuid, email text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select u.id, u.email::text, u.created_at
    from auth.users u
   where u.created_at < now() - interval '24 hours'
     and not exists (select 1 from profiles p where p.id = u.id)
     and not exists (select 1 from email_exceptions x where lower(x.email) = lower(u.email))
   order by u.created_at
   limit least(greatest(coalesce(p_limit, 50), 1), 200)
$$;

-- Photo files with no event_photos row, older than a day (e.g. an upload
-- whose event save failed and whose files the app could not remove).
create or replace function public.orphan_photo_paths(p_limit int default 200)
returns table (path text)
language sql stable security definer set search_path = public as $$
  select o.name
    from storage.objects o
   where o.bucket_id = 'event-photos'
     and o.created_at < now() - interval '1 day'
     and not exists (select 1 from event_photos p where p.full_path = o.name or p.thumb_path = o.name)
   order by o.created_at
   limit least(greatest(coalesce(p_limit, 200), 1), 1000)
$$;

revoke execute on function public.unfinished_registrations(int), public.orphan_photo_paths(int)
  from public, anon, authenticated;
grant execute on function public.unfinished_registrations(int), public.orphan_photo_paths(int) to service_role;

-- ── The jobs (cron.schedule with an existing name updates that job) ─────

select cron.schedule('reminders', '*/10 * * * *',
  $job$ select public.call_edge('reminders', '{"task":"reminders"}'::jsonb, 60000) $job$);

select cron.schedule('cleanup-events', '*/30 * * * *',
  $job$ select public.call_edge('cleanup', '{"task":"expired_events"}'::jsonb, 120000) $job$);

select cron.schedule('daily-admin-summary', '0 14 * * *',
  $job$ select public.call_edge('reminders', '{"task":"daily_summary"}'::jsonb, 60000) $job$);

select cron.schedule('nightly-purge', '0 21 * * *',
  $job$ select public.call_edge('cleanup', '{"task":"nightly"}'::jsonb, 150000) $job$);

select cron.schedule('purge-cron-history', '30 21 * * *',
  $job$ delete from cron.job_run_details where end_time < now() - interval '7 days' $job$);
