-- Private fish inspection image storage. Apply in the Supabase SQL Editor.
insert into storage.buckets (
  id, name, public, file_size_limit, allowed_mime_types
)
values (
  'fish-inspections', 'fish-inspections', false, 10485760,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "AquaSense owners read private inspection images" on storage.objects;
create policy "AquaSense owners read private inspection images"
on storage.objects for select to authenticated
using (
  bucket_id = 'fish-inspections'
  and auth.jwt() ->> 'role' = 'authenticated'
  and auth.jwt() ->> 'email_verified' = 'true'
  and auth.jwt() ->> 'app_role' in ('inspector', 'admin')
  and (storage.foldername(name))[1] = auth.jwt() ->> 'sub'
  and (storage.foldername(name))[2] in ('gills', 'eyes', 'scales', 'whole-fish')
);

drop policy if exists "AquaSense owners upload private inspection images" on storage.objects;
create policy "AquaSense owners upload private inspection images"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'fish-inspections'
  and auth.jwt() ->> 'role' = 'authenticated'
  and auth.jwt() ->> 'email_verified' = 'true'
  and auth.jwt() ->> 'app_role' in ('inspector', 'admin')
  and (storage.foldername(name))[1] = auth.jwt() ->> 'sub'
  and (storage.foldername(name))[2] in ('gills', 'eyes', 'scales', 'whole-fish')
  and name ~ '^[^/]+/(gills|eyes|scales|whole-fish)/[A-Za-z0-9_-]{1,128}\.jpg$'
  and coalesce((metadata ->> 'mimetype') = 'image/jpeg', false)
  and coalesce((metadata ->> 'size')::bigint <= 10485760, false)
);

drop policy if exists "AquaSense owners delete private inspection images" on storage.objects;
create policy "AquaSense owners delete private inspection images"
on storage.objects for delete to authenticated
using (
  bucket_id = 'fish-inspections'
  and auth.jwt() ->> 'role' = 'authenticated'
  and auth.jwt() ->> 'email_verified' = 'true'
  and auth.jwt() ->> 'app_role' in ('inspector', 'admin')
  and (storage.foldername(name))[1] = auth.jwt() ->> 'sub'
);
