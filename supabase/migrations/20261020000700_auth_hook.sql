-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Migration 7 · Server-side email-domain check (spec 4.2)
--
-- Supabase calls this function just before it creates any account (code
-- sign-up, dashboard, admin API). Accounts outside the four DIU domains are
-- refused, except the Original Super Admin's personal email.
--
-- After `supabase db push`, switch it on in the dashboard:
--   Authentication → Auth Hooks → Add hook → "Before User Created"
--   → Postgres function → schema public → hook_before_user_created → Create
-- ════════════════════════════════════════════════════════════════════════

create or replace function public.hook_before_user_created(event jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_email  text := lower(coalesce(event -> 'user' ->> 'email', ''));
  v_domain text := split_part(v_email, '@', 2);
begin
  if exists (select 1 from allowed_email_domains d where d.domain = v_domain)
     or exists (select 1 from email_exceptions x where x.email = v_email) then
    return '{}'::jsonb;   -- allow
  end if;
  return jsonb_build_object('error', jsonb_build_object(
    'http_code', 400,
    'message', 'Please use your official DIU email address.'));
end $$;

grant usage on schema public to supabase_auth_admin;
grant execute on function public.hook_before_user_created(jsonb) to supabase_auth_admin;
revoke execute on function public.hook_before_user_created(jsonb) from public, anon, authenticated;

-- The hook reads these two tables as supabase_auth_admin.
grant select on public.allowed_email_domains, public.email_exceptions to supabase_auth_admin;
create policy "auth hook reads domains" on public.allowed_email_domains
  for select to supabase_auth_admin using (true);
create policy "auth hook reads exceptions" on public.email_exceptions
  for select to supabase_auth_admin using (true);
