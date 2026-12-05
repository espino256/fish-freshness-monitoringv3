-- Forward migration. Review production-preflight.sql output BEFORE approval.
-- This changes policies/bucket restrictions only; it never deletes objects.
begin;

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('fish-inspections', 'fish-inspections', false, 10485760,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create function public.aquasense_verified_human_v2()
returns boolean language sql stable set search_path = '' as $$
  select coalesce(
    auth.jwt()->>'iss' = 'https://securetoken.google.com/fish-freshness-monitor'
    and auth.jwt()->>'aud' = 'fish-freshness-monitor'
    and auth.jwt()->>'role' = 'authenticated'
    and auth.jwt()->>'email_verified' = 'true'
    and auth.jwt()->>'sub' ~ '^[A-Za-z0-9_-]{1,128}$'
    and auth.jwt()->>'app_role' in ('consumer','vendor','inspector','admin')
    and coalesce(auth.jwt()->>'role','') not in ('ph_device','camera_device')
    and coalesce(auth.jwt()->>'app_role','') not in ('ph_device','camera_device'), false);
$$;
create function public.aquasense_owned_image_v2(object_name text)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(public.aquasense_verified_human_v2()
    and split_part(object_name, '/', 1) = auth.jwt()->>'sub'
    and object_name ~ '^[A-Za-z0-9_-]{1,128}/(gills|eyes|scales|whole-fish)/[A-Za-z0-9_-]{1,128}\.jpg$', false);
$$;
revoke all on function public.aquasense_verified_human_v2() from public;
revoke all on function public.aquasense_owned_image_v2(text) from public;
grant execute on function public.aquasense_verified_human_v2() to anon, authenticated;
grant execute on function public.aquasense_owned_image_v2(text) to anon, authenticated;

-- Restrictive guards intersect ALL permissive policies, including overlooked
-- legacy policies. They apply only to this bucket, leaving other buckets alone.
create policy "AquaSense v2 identity guard" on storage.objects as restrictive
for all to public
using (bucket_id <> 'fish-inspections' or public.aquasense_verified_human_v2())
with check (bucket_id <> 'fish-inspections' or public.aquasense_verified_human_v2());

create policy "AquaSense v2 read guard" on storage.objects as restrictive
for select to public using (bucket_id <> 'fish-inspections' or (
  public.aquasense_owned_image_v2(name)
  or (public.aquasense_verified_human_v2() and auth.jwt()->>'app_role' = 'admin')
));
create policy "AquaSense v2 insert guard" on storage.objects as restrictive
for insert to public with check (bucket_id <> 'fish-inspections' or public.aquasense_owned_image_v2(name));
create policy "AquaSense v2 immutable guard" on storage.objects as restrictive
for update to public using (bucket_id <> 'fish-inspections')
with check (bucket_id <> 'fish-inspections');
create policy "AquaSense v2 deletion guard" on storage.objects as restrictive
for delete to public using (bucket_id <> 'fish-inspections' or (
  public.aquasense_owned_image_v2(name) and auth.jwt()->>'app_role' in ('inspector','admin')
));

drop policy if exists "AquaSense owners read private inspection images" on storage.objects;
drop policy if exists "AquaSense owners upload private inspection images" on storage.objects;
drop policy if exists "AquaSense owners delete private inspection images" on storage.objects;

create policy "AquaSense owners read private inspection images" on storage.objects
for select to authenticated using (bucket_id = 'fish-inspections' and (
  public.aquasense_owned_image_v2(name)
  or (public.aquasense_verified_human_v2() and auth.jwt()->>'app_role' = 'admin')
));
-- Metadata size/mimetype may be absent during INSERT authorization. Enforce
-- request size and type at the bucket layer; the client decodes/re-encodes JPEG.
create policy "AquaSense owners upload private inspection images" on storage.objects
for insert to authenticated with check (bucket_id = 'fish-inspections'
  and public.aquasense_owned_image_v2(name));
create policy "AquaSense owners delete private inspection images" on storage.objects
for delete to authenticated using (bucket_id = 'fish-inspections'
  and public.aquasense_owned_image_v2(name)
  and auth.jwt()->>'app_role' in ('inspector','admin'));

commit;
