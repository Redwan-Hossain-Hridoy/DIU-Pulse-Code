-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Migration 8 · Admin management helpers (spec 4.8, Stage 7)
-- Used only by the admin-accounts Edge Function (secret key).
-- ════════════════════════════════════════════════════════════════════════

-- "Transfer Original status" (New-7) in one transaction: the unique index
-- allows only one Original, so the old flag is cleared before the new one
-- is set.
create or replace function public.transfer_original_status(p_from uuid, p_to uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = p_from and is_original_super_admin) then
    raise exception 'Only the Original Super Admin can transfer the status.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from profiles where id = p_to and role = 'super_admin' and status = 'active') then
    raise exception 'Original status can only go to an active Super Admin.' using errcode = 'P0001';
  end if;
  update profiles set is_original_super_admin = false where id = p_from;
  update profiles set is_original_super_admin = true where id = p_to;
end $$;

revoke execute on function public.transfer_original_status(uuid, uuid) from public, anon, authenticated;
grant execute on function public.transfer_original_status(uuid, uuid) to service_role;
