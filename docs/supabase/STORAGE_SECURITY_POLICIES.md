# Storage security policies

The bucket is private and limited to 10 MiB and JPEG/PNG/WebP request types. The app's upload pipeline currently emits optimized JPEG. `supabase/migrations/202611250001_fish_inspection_storage.sql` is the authoritative, version-controlled SQL for bucket configuration and policies.

Reads, inserts, and deletes require a verified Firebase JWT with Postgres role `authenticated`, `app_role` inspector/admin, and first object folder equal to `auth.jwt() ->> 'sub'`. This uses Firebase's string UID and deliberately does not use `auth.uid()`. Object names are constrained to the expected fish-part directory and safe `.jpg` identifier. No update policy exists, preventing overwrite. There is no public read policy and no service-role key in the client.

Apply via Supabase SQL Editor, then validate with two staging Firebase inspector identities: each may upload/read/delete only inside its own UID folder; anonymous, unverified, consumer, device, and cross-user requests must fail. Dashboard SQL policies cannot be proven from this local checkout, so staging authorization verification remains pending.
