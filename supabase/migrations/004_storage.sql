-- =====================================================================
-- Linkora: image storage
-- Bucket "report-images" is public-read so listings can show photos.
-- The app never uploads identity-document photos (see report form), and
-- public_reports hides image_path for that category anyway.
-- Uploads must go into a folder named after the uploader's user id.
-- =====================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('report-images', 'report-images', true, 3145728, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create policy "report images are public" on storage.objects for select
  using (bucket_id = 'report-images');

create policy "users upload to own folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'report-images'
              and (storage.foldername(name))[1] = auth.uid()::text
              and public.is_active_user());

create policy "users delete own images" on storage.objects for delete to authenticated
  using (bucket_id = 'report-images' and (storage.foldername(name))[1] = auth.uid()::text);
