-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse 1.1 · Migration 28 · Storage rules for covers and logos
-- (CR-27.6.1, CR-27.2.3)
--
-- Files are written only into the organizer's own folder (upload policies
-- of migration 6). Video covers and logos must also be WebP or JPEG and at
-- most 100 KB (cover) / 200 KB (logo). The size and type are known only
-- after the upload, so the check runs when the file is attached to the
-- event or the organizer: a cover or logo that breaks the rule is refused
-- (and the file is removed by the nightly orphan clean-up). A cover taken
-- from an event photo must be one of that event's photos.
-- ════════════════════════════════════════════════════════════════════════

create or replace function public.stored_image_ok(p_path text, p_max_bytes bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from storage.objects o
     where o.bucket_id = 'event-photos'
       and o.name = p_path
       and coalesce((o.metadata ->> 'size')::bigint, 0) between 1 and p_max_bytes
       and lower(coalesce(o.metadata ->> 'mimetype', '')) in ('image/webp', 'image/jpeg'))
$$;

create or replace function public.check_video_cover()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.video_cover_path is null
     or (tg_op = 'UPDATE' and new.video_cover_path is not distinct from old.video_cover_path) then
    return new;
  end if;
  -- Folder of the event's own organizer (no covers from another club).
  if split_part(new.video_cover_path, '/', 1) <> new.organizer_id::text then
    raise exception 'The video cover must be stored in the organizer''s folder.' using errcode = 'P0001';
  end if;
  if new.video_cover_source = 'photo' then
    if not exists (select 1 from event_photos p where p.event_id = new.id and p.full_path = new.video_cover_path) then
      raise exception 'The video cover must be one of the event''s photos.' using errcode = 'P0001';
    end if;
  elsif not stored_image_ok(new.video_cover_path, 102400) then
    raise exception 'The video cover must be a WebP or JPEG picture of at most 100 KB.' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists check_video_cover on public.events;
create trigger check_video_cover before insert or update of video_cover_path, video_cover_source on public.events
  for each row execute function public.check_video_cover();

create or replace function public.check_organizer_logo()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.logo_path is null or (tg_op = 'UPDATE' and new.logo_path is not distinct from old.logo_path) then
    return new;
  end if;
  if split_part(new.logo_path, '/', 1) <> new.id::text then
    raise exception 'The logo must be stored in the organizer''s folder.' using errcode = 'P0001';
  end if;
  if not stored_image_ok(new.logo_path, 204800) then
    raise exception 'The logo must be a WebP or JPEG picture of at most 200 KB.' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists check_organizer_logo on public.organizers;
create trigger check_organizer_logo before insert or update of logo_path on public.organizers
  for each row execute function public.check_organizer_logo();

revoke execute on function public.stored_image_ok(text, bigint), public.check_video_cover(),
  public.check_organizer_logo() from public, anon, authenticated;
