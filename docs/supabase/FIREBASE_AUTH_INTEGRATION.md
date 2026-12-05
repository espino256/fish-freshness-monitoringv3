# Firebase identity claims for Supabase

Firebase Auth remains the sole identity provider. Supabase's Firebase third-party integration validates the Firebase ID token. Flutter passes the current Firebase ID token dynamically through Supabase's `accessToken` callback; no Supabase login is created.

## Claim naming

Supabase requires top-level JWT `role: authenticated`. The application previously used top-level `role` for inspector/device permissions. Those concepts are now separated: `role` is `authenticated` for human accounts, and `app_role` is `inspector`, `admin`, `consumer`, or `vendor`. Device accounts keep a device role and do not get Supabase access. Firebase RTDB/Storage rules and the app accept `app_role` and retain legacy `role` compatibility during migration.

The Admin SDK helper in `tools/set-role.mjs` preserves unrelated custom claims, requires verified email before assigning inspector/admin, and puts application permissions in `app_role`. Use trusted workstation credentials only:

```powershell
$env:GOOGLE_CLOUD_PROJECT = "fish-freshness-monitor"
cd tools
npm run role -- FIREBASE_UID inspector
```

The optional deployment-ready `functions/index.js` assigns `role: authenticated` and a default `app_role: consumer` on new human account creation. It skips device identities and never grants inspector permission. Deploy only after reviewing the function and setting up Firebase Functions billing/runtime for your project:

```powershell
cd functions
npm install
firebase deploy --only functions:assignSupabaseAccessClaims
```

After any claim change, force refresh the Firebase token or sign out and back in. The app checks email verification and inspector/admin claims before upload; SQL independently checks role, verified email, app role, and JWT `sub` folder ownership. Never set Firebase claims from Flutter. Existing accounts need a one-time Admin SDK claim migration; run the helper only for each intended role. Device users must remain `ph_device` or `camera_device` and must never be assigned `role: authenticated`.
