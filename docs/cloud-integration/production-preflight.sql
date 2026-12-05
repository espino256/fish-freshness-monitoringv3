-- READ ONLY. Run in Supabase SQL Editor and export ALL result sets before
-- approving a migration. No credentials or object bodies are returned.
begin read only;
select current_database(), current_user, version();
select id, name, public, file_size_limit, allowed_mime_types
from storage.buckets where id = 'fish-inspections';
select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies where schemaname = 'storage' and tablename in ('objects','buckets')
order by tablename, policyname;
select c.relname, c.relrowsecurity, c.relforcerowsecurity
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'storage' and c.relname in ('objects','buckets');
select count(*) as existing_objects,
  count(*) filter (where name !~ '^[A-Za-z0-9_-]{1,128}/(gills|eyes|scales|whole-fish)/[A-Za-z0-9_-]{1,128}\.jpg$') as legacy_path_objects
from storage.objects where bucket_id = 'fish-inspections';
select policyname,
 format('create policy %I on %I.%I as %s for %s to %s%s%s;',
   policyname, schemaname, tablename, permissive, cmd,
   array_to_string(array(select case when r = 'public' then 'public' else quote_ident(r) end from unnest(roles) as r), ', '),
   case when qual is null then '' else ' using (' || qual || ')' end,
   case when with_check is null then '' else ' with check (' || with_check || ')' end)
 as original_policy_ddl
from pg_policies where schemaname = 'storage' and tablename = 'objects';
rollback;
