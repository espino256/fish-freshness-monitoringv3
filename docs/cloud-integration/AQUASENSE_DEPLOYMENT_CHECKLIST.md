# Deployment checklist

## Build/run using existing local public configuration

From the project root (Node 22 and Flutter are required):

```powershell
flutter.bat pub get
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run-aquasense.ps1 -DeviceId chrome
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run-aquasense.ps1 -DeviceId YOUR_ANDROID_DEVICE_ID
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run-aquasense.ps1 -Build web --release
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run-aquasense.ps1 -Build apk -DebugBuild
# Verified ARM64 target (universal currently fails on Windows native metadata locks):
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run-aquasense.ps1 -Build apk -DebugBuild --target-platform android-arm64
```

Use -DebugBuild for PowerShell builds: --debug can be consumed as PowerShell's
common Debug parameter and can accidentally leave Flutter's release default.
A release APK requires the existing release keystore procedure; never bypass it.
If the shell inherits _JAVA_OPTIONS=-Xmx512M, the build can spend excessive time
in garbage collection. For this build process only, use `$env:_JAVA_OPTIONS = '-Xmx2G'`
before launching the script. This does not change global Java settings.
If IDE synchronization overlaps a CLI native build, the wrapper isolates CMake
metadata in .cxx/cli (IDE uses .cxx/ide). To isolate another concurrent build, set
`$env:AQUASENSE_NATIVE_STAGE = 'verification'` in its shell only.
The Web output is build/web; APK output is build/app/outputs/flutter-apk/app-debug.apk.

The reviewed ARM64-targeted artifact is copied to
build/app/outputs/flutter-apk/app-arm64-debug.apk. Its Flutter runtime supports
ARM64 only, even though dependencies include some libraries for other ABIs.
It has not been installed or tested on a physical Android device.
If Windows native metadata locks persist, create an independent snapshot without
stopping the existing IDE. The helper excludes generated configuration, dumps,
logs, caches and privileged keys; it validates and copies only public env values:

```powershell
$snapshotPath = python tools/create_android_build_snapshot.py | Select-Object -First 1
Push-Location -LiteralPath $snapshotPath
try {
    $env:_JAVA_OPTIONS = '-Xmx2G'
    $env:AQUASENSE_NATIVE_STAGE = 'verification'
    flutter.bat pub get
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run-aquasense.ps1 -Build apk -DebugBuild --target-platform android-arm64
} finally {
    Pop-Location
}
```

Run that example in a dedicated build shell; environment settings are local to
that shell. The helper writes ANDROID_SNAPSHOT.json with copied-source hashes;
check it before distributing an artifact. Never substitute this workaround for
live account, cloud authorization or physical-device acceptance tests.

macOS/Linux:

```bash
bash scripts/run-aquasense.sh -d chrome
bash scripts/run-aquasense.sh -d YOUR_ANDROID_DEVICE_ID
bash scripts/run-aquasense.sh --build web --release
bash scripts/run-aquasense.sh --build apk --debug
```

Equivalent direct Flutter command (replace placeholders with PUBLIC client values):

```powershell
flutter.bat run -d chrome --dart-define=SUPABASE_URL=https://lctbjufgqmuvkzshhsdl.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLIC_KEY
flutter.bat build apk --debug --dart-define=SUPABASE_URL=https://lctbjufgqmuvkzshhsdl.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLIC_KEY
```

Users install an already configured build; they do not enter an API key. CI must
use the same two-value injection. Server secrets must never be injected into
Flutter, JavaScript, Android resources, firmware or checked-in env templates.

## Owner actions before production acceptance

- Export deployed Firebase rules and all Supabase policies using the read-only
  preflight. Review actual current policies, including broad grants.
- Verify Supabase Firebase third-party Auth for fish-freshness-monitor.
- Configure admin-roles secrets outside this repository; validate current-account
  lookup/claim updates in staging. Review disabled/stale-token limitations.
- Run local/staging SQL and Storage HTTP suites and the live-user access matrix.
- Approve and apply the exact forward SQL migration, deploy admin-roles and then
  the reviewed RTDB/Firestore rules. Commands are in their setup documents.
- Sign in a newly registered verified consumer, an existing consumer with missing
  claims, vendor, inspector, admin and super admin. Confirm roles are preserved.
- Capture/select actual images for each available part; save Inconclusive too.
  Verify private upload SHA-256, RTDB row, mirror and History/Dashboard previews.
- Interrupt upload and metadata responses; verify same-ID recovery after actual
  browser refresh and Android restart. Sign in on a second device.
- Test actual disabled accounts, expired tokens, cross-user access, MIME/size/path
  rejects. Immediate stale-JWT revocation is a separate acceptance blocker.
- Test pH hardware physically without flashing, resetting NVS, recalibrating or
  activating FISH/LIVE experiments. Confirm current timestamps/diagnostics and
  distinguish stale/offline data. Preserve ESP32-CAM local settings.
- Apply approved rollback files if needed; preserve every record and object.

No production changes, commits or pushes were performed by this task.
