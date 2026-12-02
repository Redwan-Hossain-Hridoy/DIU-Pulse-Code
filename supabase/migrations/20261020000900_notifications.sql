-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Migration 9 · Notification triggers and helpers
-- (backend spec 5.4 notify_on_change, 9.1–9.12, 11, 12)
--
-- Database changes call the Edge Function "notify" through pg_net. pg_net
-- queues the request inside the transaction, so nothing is sent when the
-- change is rolled back. Calls carry a random shared secret ("cron_key")
-- that this migration creates in Supabase Vault; the project's real secret
-- key is never copied into SQL. The project URL is stored once by hand
-- (supabase/manual/02_vault_project_url.sql). Until it exists the triggers
-- do nothing, so the app keeps working before Stage 9 is configured.
-- ════════════════════════════════════════════════════════════════════════

create extension if not exists pg_net with schema extensions;

-- ── Shared secret (spec 11, decision D7) ────────────────────────────────
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'cron_key') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'cron_key',
                                'DIU Pulse: shared secret for database and cron calls to Edge Functions');
  end if;
end $$;

-- Edge Functions check a caller's bearer token with this (service role only).
create or replace function public.verify_cron_key(p_key text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(char_length(p_key) >= 32, false)
     and exists (select 1 from vault.decrypted_secrets where name = 'cron_key' and decrypted_secret = p_key)
$$;

-- POST {project_url}/functions/v1/{function} with the shared secret.
-- Never makes the calling transaction fail.
create or replace function public.call_edge(p_function text, p_body jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_url text;
  v_key text;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'cron_key';
  if v_url is null or v_key is null then
    return;   -- Stage 9 not configured yet
  end if;
  perform net.http_post(
    url := rtrim(v_url, '/') || '/functions/v1/' || p_function,
    body := p_body,
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_key),
    timeout_milliseconds := 10000);
exception when others then
  raise warning 'call_edge(%) failed: %', p_function, sqlerrm;
end $$;

-- ── notify_on_change (spec 5.4) ─────────────────────────────────────────
-- Publish, edit, cancel and postpone → "notify" decides who hears about it.
create or replace function public.notify_event_change()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- Going / Saved counter updates come from nested triggers: not news.
  if pg_trigger_depth() > 1 or new.status = 'draft' then
    return null;
  end if;
  if tg_op = 'UPDATE'
     and (new.status, new.title, new.venue, new.starts_at, new.ends_at, new.status_note)
         is not distinct from (old.status, old.title, old.venue, old.starts_at, old.ends_at, old.status_note) then
    return null;
  end if;
  perform call_edge('notify', jsonb_build_object(
    'kind', 'event_change',
    'op', tg_op,
    'actor_id', auth.uid(),
    'old', case when tg_op = 'UPDATE' then to_jsonb(old) - 'description_md' end,
    'new', to_jsonb(new) - 'description_md'));
  return null;
end $$;

drop trigger if exists notify_on_change on public.events;
create trigger notify_on_change after insert or update on public.events
  for each row execute function public.notify_event_change();

-- A person deleting an upcoming event: the Going / Saved lists are removed
-- together with the event, so the recipients are collected first.
-- Automatic clean-up of ended events (no signed-in person) sends nothing.
create or replace function public.notify_event_deleted()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_people uuid[];
begin
  if auth.uid() is null or old.status = 'draft' or coalesce(old.ends_at, old.starts_at) < now() then
    return old;
  end if;
  select coalesce(array_agg(distinct u), '{}') into v_people
    from (select user_id as u from event_going where event_id = old.id
          union select user_id from event_saves where event_id = old.id) s;
  perform call_edge('notify', jsonb_build_object(
    'kind', 'event_deleted',
    'actor_id', auth.uid(),
    'old', to_jsonb(old) - 'description_md',
    'recipients', to_jsonb(v_people)));
  return old;
end $$;

drop trigger if exists notify_on_delete on public.events;
create trigger notify_on_delete before delete on public.events
  for each row execute function public.notify_event_deleted();

-- A new date means new reminders (spec 9.11).
create or replace function public.reset_reminders()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.starts_at is distinct from old.starts_at then
    delete from reminders_sent where event_id = new.id;
  end if;
  return null;
end $$;

drop trigger if exists reset_reminders on public.events;
create trigger reset_reminders after update of starts_at on public.events
  for each row execute function public.reset_reminders();

-- New report → push to Super Admins (the inbox row is written by report_event()).
create or replace function public.notify_new_report()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform call_edge('notify', jsonb_build_object('kind', 'new_report', 'report_id', new.id));
  return null;
end $$;

drop trigger if exists notify_new_report on public.event_reports;
create trigger notify_new_report after insert on public.event_reports
  for each row execute function public.notify_new_report();

-- ── Helpers for the reminders function (service role only) ─────────────

-- Going marks whose reminder is due (spec 9.11). The window starts 10
-- minutes early (the job runs every 10 minutes) and stays open so that a
-- reminder held back by quiet hours can still go out afterwards. People
-- who marked Going after the reminder moment get no reminder of that kind.
create or replace function public.due_reminders(p_kind text, p_limit int default 500)
returns table (event_id uuid, user_id uuid, title text, venue text, starts_at timestamptz, organizer_name text)
language sql stable security definer set search_path = public as $$
  select e.id, g.user_id, e.title, e.venue, e.starts_at, o.name
    from events e
    join event_going g on g.event_id = e.id
    join organizers o on o.id = e.organizer_id
    join profiles p on p.id = g.user_id and p.status = 'active'
   where e.status in ('published', 'postponed')
     and case p_kind
           when '1d' then e.starts_at <= now() + interval '24 hours 10 minutes'
                      and e.starts_at > now() + interval '2 hours'
                      and g.created_at <= e.starts_at - interval '23 hours 50 minutes'
           when '1h' then e.starts_at <= now() + interval '70 minutes'
                      and e.starts_at > now()
                      and g.created_at <= e.starts_at - interval '50 minutes'
           else false
         end
     and not exists (select 1 from reminders_sent r
                      where r.event_id = e.id and r.user_id = g.user_id and r.kind = p_kind)
   order by e.starts_at, e.id
   limit least(greatest(coalesce(p_limit, 500), 1), 2000)
$$;

-- New Going marks per organizer since a moment (daily summary, B3.8).
create or replace function public.going_summary(p_since timestamptz)
returns table (organizer_id uuid, organizer_name text, total int, events jsonb)
language sql stable security definer set search_path = public as $$
  with per_event as (
    select e.organizer_id, e.id, e.title, count(*)::int as n
      from event_going g
      join events e on e.id = g.event_id
     where g.created_at >= p_since
       and e.status <> 'draft'
     group by e.organizer_id, e.id, e.title)
  select x.organizer_id, o.name, sum(x.n)::int,
         jsonb_agg(jsonb_build_object('event_id', x.id, 'title', x.title, 'count', x.n) order by x.n desc, x.title)
    from per_event x
    join organizers o on o.id = x.organizer_id
   group by x.organizer_id, o.name
$$;

-- Going ∪ Saved of one event (who hears about updates and cancellations).
create or replace function public.event_audience(p_event_id uuid)
returns table (user_id uuid)
language sql stable security definer set search_path = public as $$
  select g.user_id from event_going g where g.event_id = p_event_id
  union
  select s.user_id from event_saves s where s.event_id = p_event_id
$$;

-- Active admins of an organizer.
create or replace function public.organizer_admin_ids(p_organizer_id uuid)
returns table (user_id uuid)
language sql stable security definer set search_path = public as $$
  select a.admin_id from organizer_admins a
    join profiles p on p.id = a.admin_id
   where a.organizer_id = p_organizer_id and p.role = 'admin' and p.status = 'active'
$$;

-- ── Execute rights ──────────────────────────────────────────────────────
do $$
declare
  f text;
begin
  foreach f in array array[
    'verify_cron_key(text)', 'call_edge(text, jsonb)', 'notify_event_change()', 'notify_event_deleted()',
    'reset_reminders()', 'notify_new_report()', 'due_reminders(text, int)', 'going_summary(timestamptz)',
    'event_audience(uuid)', 'organizer_admin_ids(uuid)']
  loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array[
    'verify_cron_key(text)', 'due_reminders(text, int)', 'going_summary(timestamptz)',
    'event_audience(uuid)', 'organizer_admin_ids(uuid)']
  loop
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;
