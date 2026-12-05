# Supabase setup

Production project: https://lctbjufgqmuvkzshhsdl.supabase.co
Firebase project: fish-freshness-monitor. Bucket: fish-inspections, private.

The existing supabase/.env is local-only. Copy supabase/.env.example only for a
new workstation and fill its two placeholders with the existing project's URL
and publishable key (or matching legacy anon key). Never use a service-role,
sb_secret, database password or service-account key for a client build.
The scripts whitelist only these two values and validate the expected project.
They do not source .env as executable code or inject its other entries.

## Owner approval gate

1. Run docs/cloud-integration/production-preflight.sql in Supabase SQL Editor.
   Export every result, especially ALL storage.objects/buckets policies and
   original_policy_ddl. Review broad permissive policies, bucket restrictions,
   RLS status and legacy object path count. Source migrations are not evidence
   of current production policies.
2. In Authentication > Third-party Auth confirm the Firebase integration uses
   fish-freshness-monitor. Local config.toml alone does not configure production.
3. Test the forward migration in isolated local/staging infrastructure. Review
   the restrictive identity/read/insert/update/delete guards, which intersect
   even broader legacy permissive policies for this bucket only.
4. Obtain explicit production approval before executing policy changes.

## Exact SQL to execute after approval

Open and execute the complete file:

supabase/migrations/202612050001_verified_human_inspection_storage.sql

It is transactional. It preserves existing objects and unrelated bucket policies.
It validates issuer, audience, subject, verified status, role and app_role.
Bucket restrictions enforce 10 MiB and JPEG/PNG/WebP content types. New client
uploads always decode and convert to JPEG. INSERT policies intentionally do not
require metadata.size or metadata.mimetype before Supabase populates them.
Object UPDATE is denied, including attempted upsert through a broader old policy.

New object paths are UID/gills/ID.jpg, UID/eyes/ID.jpg or UID/scales/ID.jpg.
The policy also supports UID/whole-fish/ID.jpg. The existing app has only three
fish-part/model choices; no unqualified whole-fish AI feature was introduced.
Authenticated read-back verifies SHA-256. Preview URLs expire in five minutes
and visible thumbnails request replacements after four minutes. URLs are not
stored in RTDB/Firestore. No getPublicUrl is used for private objects.

## Trusted provisioning deployment (after separate approval)

The function uses current Firebase account state, validates Firebase JWTs and
sets default claims through Identity Toolkit; ordinary users cannot set roles.
FIREBASE_SERVICE_ACCOUNT and FIREBASE_DATABASE_URL belong in Edge Function
secrets only. Prefer the dashboard secret editor or a secured external secrets
file. Do not put their values in this repository, build defines or shell history.

```powershell
supabase functions deploy admin-roles --project-ref lctbjufgqmuvkzshhsdl --no-verify-jwt
```

verify_jwt=false is necessary because the function verifies Firebase tokens
itself rather than expecting a Supabase-issued JWT. Firebase current-account
lookup rejects disabled users and revoked sessions on function calls. No paid
Firebase provisioning service was added.

## Local/staging policy tests

Requires Supabase CLI and a running Docker engine. Create an isolated local
project with the migration and enable its Firebase test project integration;
never reset a linked production project. Run:

```powershell
supabase start
supabase migration up --local
supabase test db supabase/tests/database/inspection_storage.test.sql
node tools/supabase-storage-api.test.mjs
```

The HTTP test requires SUPABASE_TEST_URL, SUPABASE_TEST_PUBLISHABLE_KEY and
SUPABASE_TEST_{CONSUMER,VENDOR,INSPECTOR,ADMIN,SUPER_ADMIN,UNVERIFIED,PH_DEVICE,
CAMERA_DEVICE,EXPIRED,DISABLED}_TOKEN in the process environment. Supply real
signed test-account Firebase ID tokens. DISABLED must be an actual disabled
account test, not a fictional disabled custom claim. The script refuses the
production host, never prints tokens, retains small fixture objects for reviewed
cleanup, and exits BLOCKED before sending requests when configuration is absent.
The SQL suite rolls back every fixture and includes a deliberately permissive
legacy policy to verify restrictive guards cannot be bypassed. SQL fixtures test
RLS; actual MIME/oversize HTTP enforcement requires the HTTP suite.

Local SQL/HTTP policy execution is currently blocked by the absent Docker daemon
and missing staging credentials. A successful health response is not upload proof.

## Rollback

Execute docs/cloud-integration/rollback-storage.sql for a non-destructive return
to staff-only access with the new identity/path protections retained. It leaves
consumer/vendor images intact. For exact production policy restoration, apply
reviewed preflight DDL and drop only the specifically named AquaSense v2 guards
and functions after checking dependencies. Never drop the bucket or delete rows.
