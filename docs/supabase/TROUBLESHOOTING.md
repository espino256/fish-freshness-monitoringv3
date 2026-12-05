# Troubleshooting

- **Storage is not configured:** pass `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` with `--dart-define`; restart the app.
- **Claim or permission failure:** verify Firebase email, `role: authenticated`, `app_role: inspector` or `admin`, and refresh the ID token. Device roles cannot upload.
- **Bucket missing:** apply the SQL migration in Supabase SQL Editor.
- **Upload denied:** confirm Firebase project ID in Supabase Third-Party Auth and apply all storage policies. Keep the bucket private.
- **Image missing in history:** confirm Firebase `imageStorage.objectPath` exactly matches the object in the user's UID folder. Signed URLs are temporary and regenerated for previews.
- **Firebase write failed after upload:** check `/visual_inspections/{id}` before retrying. If absent, retry Save; if the error reports an unconfirmed write, use the reported object path for a reviewed cleanup/reconciliation.
- **Old image unavailable:** records without a Supabase reference continue through the existing Firebase Storage mechanism where used; an absent reference shows a placeholder.
