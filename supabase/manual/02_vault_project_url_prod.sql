-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Stage 9 · Tell the database where its Edge Functions live
-- Project: PROD (https://djmvjuhdsvcuasjiymdy.supabase.co)
--
-- Run ONCE in that project's Dashboard → SQL Editor, after "supabase db push".
-- The project URL is not a secret. The shared secret "cron_key" was already
-- created by migration 9; nothing secret is typed here.
-- ════════════════════════════════════════════════════════════════════════
do $$
declare
  v_url constant text := 'https://djmvjuhdsvcuasjiymdy.supabase.co';
  v_id uuid;
begin
  select id into v_id from vault.secrets where name = 'project_url';
  if v_id is null then
    perform vault.create_secret(v_url, 'project_url', 'DIU Pulse: project URL for database → Edge Function calls');
  else
    perform vault.update_secret(v_id, v_url);
  end if;
end $$;

-- Check: both rows must be listed (values are hidden on purpose).
select name, description from vault.secrets where name in ('project_url', 'cron_key') order by name;
