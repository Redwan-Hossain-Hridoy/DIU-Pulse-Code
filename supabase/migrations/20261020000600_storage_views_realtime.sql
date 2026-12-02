-- ════════════════════════════════════════════════════════════════════════
-- DIU Pulse · Migration 6 · Photo storage, feed view, Realtime
-- (backend spec 7.1–7.2, 5.6 and 8.1)
-- ════════════════════════════════════════════════════════════════════════

-- ── 7.1 Bucket: public read, 5 MB limit, images only ────────────────────
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('event-photos', 'event-photos', true, 5242880,
        array['image/webp', 'image/jpeg', 'image/jpg', 'image/png'])
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ── 7.2 Upload rules: path {organizer_id}/{event_id}/{uuid}_full.webp ────
-- Only that organizer's admins and Super Admins may add, replace or remove
-- files. (Reading is public through the CDN; the select policy is needed
-- by the Storage API for replace and delete.)
create policy "event photos: managers read" on storage.objects for select to authenticated
  using (bucket_id = 'event-photos');
create policy "event photos: managers upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'event-photos'
              and public.can_manage_organizer_folder((storage.foldername(name))[1]));
create policy "event photos: managers replace" on storage.objects for update to authenticated
  using (bucket_id = 'event-photos'
         and public.can_manage_organizer_folder((storage.foldername(name))[1]))
  with check (bucket_id = 'event-photos'
              and public.can_manage_organizer_folder((storage.foldername(name))[1]));
create policy "event photos: managers delete" on storage.objects for delete to authenticated
  using (bucket_id = 'event-photos'
         and public.can_manage_organizer_folder((storage.foldername(name))[1]));

-- ── 5.6 feed_events view ────────────────────────────────────────────────
-- security_invoker = true: the caller's Row Level Security applies, so a
-- User never sees drafts and is_going / is_saved are the caller's own marks.
create or replace view public.feed_events with (security_invoker = true) as
select e.id,
       e.organizer_id,
       o.name  as organizer_name,
       o.type  as organizer_type,
       e.category_id,
       c.name  as category_name,
       e.title,
       e.venue,
       e.description_md,
       e.starts_at,
       e.ends_at,
       coalesce(e.ends_at, e.starts_at) as ends_effective,
       e.delete_after,
       e.status,
       e.status_note,
       e.video_url,
       e.registration_url,
       e.going_count,
       e.saved_count,
       e.published_at,
       e.created_at,
       e.updated_at,
       (select p.thumb_path from public.event_photos p
         where p.event_id = e.id order by p.sort_order, p.created_at limit 1) as thumb_path,
       exists (select 1 from public.event_going g where g.event_id = e.id and g.user_id = auth.uid()) as is_going,
       exists (select 1 from public.event_saves s where s.event_id = e.id and s.user_id = auth.uid()) as is_saved
  from public.events e
  join public.organizers o on o.id = e.organizer_id
  join public.categories c on c.id = e.category_id;

revoke all on public.feed_events from anon, authenticated;
grant select on public.feed_events to authenticated;

create index if not exists events_ends_effective_idx on public.events ((coalesce(ends_at, starts_at)));
create index if not exists events_published_at_idx on public.events (published_at desc);

-- ── 8.1 Realtime: open apps refresh event cards instantly ───────────────
-- Realtime applies the same Row Level Security, so drafts never reach Users.
do $$
begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'events') then
    alter publication supabase_realtime add table public.events;
  end if;
end $$;
