-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 16 · Photos and storage (CR-08; B15.1 row 5)
--
-- 1. Up to max_photos photos per event (setting, default 5, range 1–5).
-- 2. Video covers and organizer logos live in the same bucket, inside the
--    organizer's folder, so the existing upload rules cover them:
--      {organizer_id}/{event_id}/cover_{uuid}.webp
--      {organizer_id}/logo/{uuid}.webp
--    The nightly orphan clean-up keeps every file still in use.
-- 3. photo_storage_used() for the Overview storage line (CR-08.4.4).
-- ════════════════════════════════════════════════════════════════════════

-- The logo column belongs to migration 17 (organizer pages); it is created
-- here because the orphan clean-up below must already know it.
alter table public.organizers add column if not exists logo_path text
  check (logo_path is null or char_length(logo_path) <= 300);

alter table public.event_photos drop constraint if exists event_photos_sort_order_check;
alter table public.event_photos add constraint event_photos_sort_order_check check (sort_order between 0 and 4);

create or replace function public.event_photos_limit()
returns trigger language plpgsql set search_path = public as $$
declare
  v_max int := public.config_int('max_photos', 5);
begin
  if (select count(*) from event_photos where event_id = new.event_id) >= v_max then
    raise exception 'An event can have at most % photos.', v_max using errcode = 'P0001';
  end if;
  return new;
end $$;

-- Files with no owner any more, older than a day.
create or replace function public.orphan_photo_paths(p_limit int default 200)
returns table (path text)
language sql stable security definer set search_path = public as $$
  select o.name
    from storage.objects o
   where o.bucket_id = 'event-photos'
     and o.created_at < now() - interval '1 day'
     and not exists (select 1 from event_photos p where p.full_path = o.name or p.thumb_path = o.name)
     and not exists (select 1 from events e where e.video_cover_path = o.name)
     and not exists (select 1 from organizers g where g.logo_path = o.name)
   order by o.created_at
   limit least(greatest(coalesce(p_limit, 200), 1), 1000)
$$;

-- CR-08.4.4: "Photo storage: 312 MB of 1 GB used" (Super Admins only).
create or replace function public.photo_storage_used()
returns table (used_bytes bigint, quota_mb int)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_super_admin() then
    raise exception 'Only Super Admins can see storage use.' using errcode = '42501';
  end if;
  return query
    select coalesce(sum((o.metadata ->> 'size')::bigint), 0)::bigint,
           public.config_int('storage_quota_mb', 1024)
      from storage.objects o
     where o.bucket_id = 'event-photos';
end $$;

revoke execute on function public.photo_storage_used() from public, anon;
grant execute on function public.photo_storage_used() to authenticated;
revoke execute on function public.orphan_photo_paths(int) from public, anon, authenticated;
grant execute on function public.orphan_photo_paths(int) to service_role;
