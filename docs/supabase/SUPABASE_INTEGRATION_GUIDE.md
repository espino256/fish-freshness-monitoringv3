# Fish-Freshness Monitoring Supabase image storage setup

## Implemented architecture

Firebase remains the only sign-in system and remains authoritative for sensor data, pH measurements, inspections, analytics, and user records. Supabase Storage holds optimized private JPEG copies. New Firebase inspection rows keep an `imageStorage` object (provider, bucket, objectPath, contentType, sizeBytes, sha256) and `imageSource`. Existing Firebase Storage paths and older Base64 thumbnails continue to parse. New full image data and thumbnails are not written to Firebase Realtime Database.

Storage paths are `{firebase-uid}/{gills|eyes|scales}/{realtime-database-inspection-key}.jpg`. Uploads happen after the user confirms Save. The image is decoded, orientation is applied, EXIF/GPS metadata is removed by JPEG re-encoding, the longest edge is capped at 1600 pixels, quality is 85, and the stored copy is capped at 10 MiB. The image used by the existing AI pipeline is not changed.

## Dashboard setup

1. Create a Supabase project and copy its Project URL and publishable key. `supabase/.env.example` shows placeholder names only. Do not use a service-role or secret key in Flutter.
2. In Supabase **Authentication â†’ Third-Party Auth**, connect Firebase using project ID `fish-freshness-monitor` (or the actual Firebase project ID in `lib/firebase_options.dart`).
3. Open SQL Editor and run `supabase/migrations/202611250001_fish_inspection_storage.sql`. It creates or repairs the private bucket and its owner-only read, insert, and delete policies. Do not make the bucket public.
4. Configure trusted Firebase Admin claim management as described in `FIREBASE_AUTH_INTEGRATION.md`.
5. Apply the updated Realtime Database rules from the project root. Do not deploy until you review them against your current Firebase rules.

## Flutter commands (PowerShell)

For routine local launches, keep the project URL and publishable key in the
ignored `supabase/.env` file and run `./scripts/run-aquasense.ps1`. The script
passes both as Flutter compile-time dart-defines and does not print their
values. Extra Flutter arguments are accepted, for example
`./scripts/run-aquasense.ps1 -d chrome`.

```powershell
flutter pub get
flutter run `
  --dart-define="SUPABASE_URL=https://YOUR_PROJECT.supabase.co" `
  --dart-define="SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY"
```

Run a debug APK build with the same defines:

```powershell
flutter build apk --debug `
  --dart-define="SUPABASE_URL=https://YOUR_PROJECT.supabase.co" `
  --dart-define="SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY"
```

Capture/select an image (or capture from ESP32-CAM), complete the existing analysis, and press Save Inspection. Confirm the private object appears under the user's UID in Storage and the matching Firebase `/visual_inspections/{id}` row contains `imageStorage`. Signed URLs last 300 seconds and are not written to Firebase or CSV.

## Platform scope

The storage service uses bytes and has no `dart:io` dependency. Image preview URLs use Flutter's network image support. Existing camera/gallery/ESP32-CAM support remains governed by each platform's existing permissions and configuration.
