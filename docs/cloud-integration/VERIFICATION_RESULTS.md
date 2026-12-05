# Executed verification and artifacts

| Command / operation | Actual result |
|---|---|
| flutter.bat --version | Flutter 3.41.8, Dart 3.11.5 |
| flutter.bat pub get | PASS |
| npm.cmd --prefix tools ci --no-audit --no-fund | PASS, 219 locked packages installed |
| flutter.bat analyze | PASS, no issues after brace fixes and excluding the standalone legacy-runtime reference snippet from analysis |
| Existing native CMake configure/build | PASS, aquasense_image.dll built from the pinned vendored source |
| AQUASENSE_IMAGE_LIB_PATH=...; flutter.bat test --reporter expanded | PASS, 275 tests |
| flutter.bat test test/cloud_inspection_retry_test.dart test/workspace_data_test.dart test/firestore_sync_coordinator_test.dart --reporter expanded | PASS, 20 tests after immediate mirror-status update |
| firebase.cmd --config firebase.cloud-test.json emulators:exec --only database,firestore,storage --project demo-aquasense "npm.cmd --prefix tools test" | PASS, 83 tests |
| node --test tools/client-config.test.mjs tools/admin-roles.test.mjs | PASS, 7 tests, including the final strict key-shape validation |
| flutter.bat test --no-pub --platform chrome test/cloud_inspection_retry_test.dart --verbose | PASS, 10 tests with the separate unchanged-SDK CanvasKit asset workaround; default Windows test bootstrap was blocked by asset 404s |
| Git Bash syntax check of scripts/run-aquasense.sh | PASS |
| node tools/supabase-storage-api.test.mjs | BLOCKED, exit 2, no staging configuration/tokens; no write requests sent |
| docker.exe version | BLOCKED, Docker daemon not running; Supabase SQL policy suite not executed |
| Read-only Supabase auth health / anonymous bucket lookup | HTTP 200 / HTTP 400; authenticated upload NOT tested |

Final Web build: PASS, 147.8 seconds for the final source. Output: build/web.
Source, Web bundle and APK credential-pattern scan: PASS, 229 files, zero findings.
ARM64-targeted debug APK: PASS, 124.0 seconds; copied to
build/app/outputs/flutter-apk/app-arm64-debug.apk after checking snapshot hashes,
archive CRC, native decoder/model assets and ARM64 Flutter runtime. Artifact
sizes/SHA-256 values are in ARTIFACTS.json. No Android install/runtime test occurred.
No mock, unit, emulator, syntax or build result is reported as a successful real
production upload, Firebase login, production rule deployment or hardware test.

## Native test prerequisites

```powershell
& 'C:/Program Files/Microsoft Visual Studio/18/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe' -S native -B build/native-image-host
& 'C:/Program Files/Microsoft Visual Studio/18/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe' --build build/native-image-host --config Release --target aquasense_image
$env:AQUASENSE_IMAGE_LIB_PATH = (Resolve-Path build/native-image-host/Release/aquasense_image.dll).Path
flutter.bat test --reporter expanded
```

The original first full run was 233 pass/30 fail due primarily to absent native
host preprocessing and stale test fixtures. Configured native run was 271 pass/2
stale historical-hash comparisons; repaired fixture tests and final full run
passed all 273, followed by 275 after adding the pending-listener and legacy-role
regressions. Expected historical hashes were taken from existing project
audit documents. No model file or inference threshold/mapping was altered.

## Build commands

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run-aquasense.ps1 -Build web --release
$env:_JAVA_OPTIONS = '-Xmx2G' # this shell/build process only
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run-aquasense.ps1 -Build apk -DebugBuild --target-platform android-arm64
python tools/scan-client-secrets.py lib assets web android build/web build/app/outputs/flutter-apk/app-arm64-debug.apk
```

An initial --debug argument was consumed as PowerShell's common Debug option;
release signing correctly refused that accidental release build. Use -DebugBuild.
The next debug build exposed absent google-services.json; explicit existing
FirebaseOptions now support email/password initialization without inventing native
OAuth configuration. A subsequent build was stopped after diagnosing severe
CPU/GC pressure with inherited _JAVA_OPTIONS=-Xmx512M and restarted with a
process-local 2 GiB heap. Global Java settings and release signing were preserved.

## Primary references consulted

- https://supabase.com/docs/guides/auth/third-party/firebase-auth
- https://firebase.google.com/docs/auth/admin/manage-sessions

These document third-party Firebase token integration and the already-issued
ID-token revocation boundary. Live project configuration still requires owner review.

The 2 GiB Android retry then exposed Ninja's 260-character generated path limit
inside FetchContent. The dependency name was shortened from aquasense_jpeg to
aqj; vendored archive/hash/compiler options and native implementation were not
changed. The resulting APK build is recorded below.

The Gradle retry then also found native metadata locked in flutter_litert's
shared Pub cache. The root build now scopes that plugin's CMake staging to
.cxx/flutter_litert inside this workspace and app staging to .cxx/app, rather
than changing cached dependency files or stopping unrelated user processes.
These generated directories are ignored by Git. No AGP/model/runtime versions
or native numerical compiler settings were changed.

Final native staging also supports AQUASENSE_NATIVE_STAGE: wrapper CLI builds
default to cli, IDE configuration defaults to ide, and verification uses its own
label. This separates simultaneous CMake metadata writers without changing
models, cached package sources, AGP versions or user IDE processes.

File locks also recurred in Gradle's per-module intermediate logs despite
separate CMake staging. A final Android verification therefore uses an exact
client-source snapshot in a new temporary directory, without stopping the user
IDE/build. tools/create_android_build_snapshot.py verifies copied source hashes
and copies only the two validated public environment values. ANDROID_SNAPSHOT.json
records all 175 matching files and the source/snapshot paths. The APK result
from that isolated build is reported below; no snapshot source replaces workspace
files and no model/runtime versions are changed.

The default-workspace verification retry also encountered JNI package native
metadata locks, so staging isolation covers both native plugins (flutter_litert
and jni). The first snapshot was created under sandbox permissions and Flutter
could not access its Android directory; it was recreated with standard user
permissions before the isolated build. Neither failure is reported as a pass.

Universal Android build from the verified, user-accessible snapshot: FAILED,
exit 1 after 369.5 seconds. :app:configureCMakeDebug[x86_64] could not write
metadata_generation_command.txt because of a Windows file lock. An ARM64-only
debug build subsequently PASSED in 124.0 seconds after making native library
builds follow Gradle's requested target-platform. The successful command was run
inside the verified snapshot with AQUASENSE_NATIVE_STAGE=verification and a
process-local 2 GiB Java heap:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/run-aquasense.ps1 -Build apk -DebugBuild --target-platform android-arm64
```

The APK contains libflutter.so only for arm64-v8a; some dependencies additionally
package v7a/x86_64 libraries. Those extra libraries do not make it a universal
runtime build. No universal APK pass is claimed. The snapshot manifest contains
175 matching files, including generated local configuration and a Java crash
dump that were not packaged in the APK. The snapshot helper now excludes those
generated files, logs, secrets, caches and keystores from future snapshots.

Final evidence: flutter-analyze-final.log (no issues), flutter-test-final.log
(275 pass), flutter-chrome-final.log (10 pass, exit 0),
flutter-web-final-source.log and flutter-android-arm64-final.log. Logs are under
evidence/ and are not intended for publication without review.
