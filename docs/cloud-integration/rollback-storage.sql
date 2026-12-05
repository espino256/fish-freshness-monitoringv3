-- Safe rollback to staff-only access while keeping the identity/path guards.
-- No images/buckets are deleted. For exact restoration of production-specific
-- policies, use the exported preflight DDL reviewed by the project owner.
begin;
create or replace function public.aquasense_verified_human_v2()
returns boolean language sql stable set search_path = '' as $$
  select coalesce(
    auth.jwt()->>'iss' = 'https://securetoken.google.com/fish-freshness-monitor'
    and auth.jwt()->>'aud' = 'fish-freshness-monitor'
    and auth.jwt()->>'role' = 'authenticated'
    and auth.jwt()->>'email_verified' = 'true'
    and auth.jwt()->>'sub' ~ '^[A-Za-z0-9_-]{1,128}$'
    and auth.jwt()->>'app_role' in ('inspector','admin'), false);
$$;
alter policy "AquaSense v2 read guard" on storage.objects
using (bucket_id <> 'fish-inspections' or public.aquasense_owned_image_v2(name));
commit;
-- This intentionally retains private bucket restrictions and fixes to the old
-- metadata INSERT check. It is an access rollback, not a destructive undo.
