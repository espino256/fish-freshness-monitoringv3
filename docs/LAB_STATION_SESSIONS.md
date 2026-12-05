# Lab station sessions and attribution

AquaSense is used as a lab tool. There is **one shared station** (an ESP32 pH
sensor and an ESP32-CAM) and many students and faculty, each with their own
account. A *station session* records who currently holds the station, and
every capture or pH record made while they hold it is credited to them.

Status (2026-12-03): live. The station, support and audit rules are deployed
on `fish-freshness-monitor`, and the `admin-roles` Edge Function is deployed
on Supabase project `lctbjufgqmuvkzshhsdl` with its secrets set. No Firebase
billing (Blaze) and no Firebase Storage are needed.

## Data model (Realtime Database)

RTDB is used because the pH ESP32 and the app already write there. The
existing inspection and pH record formats are **not changed**: their rules
guard evidence fields tightly. Credit lives in a separate attribution record
that uses the same record ID.

| Path | What it holds | Who writes |
|---|---|---|
| `/stations/{stationId}/current` | Live session: `sessionId`, `holderKind` (`account`/`walkin`), `holderName`, `holderUid` (accounts only), `section`, `startedBy`, `startedAt`, `lastActiveAt`. Absent when the station is free. | Inspectors and faculty, see the transitions below |
| `/stations/{stationId}/name`, `phDeviceUid`, `cameraDeviceUid` | Optional station metadata. The device UIDs map an ESP32 to its station (the default is `lab-1`). | Faculty |
| `/station_sessions/{sessionId}` | Append-only log: the holder fields plus `stationId`, `startedBy`, `startedAt`, `endedAt`, `endedBy`, `endReason` (`ended`/`taken_over`/`timeout`) | The starter creates it; anyone closes it once |
| `/attributions/{captures\|measurements\|readings}/{recordId}` | `stationId`, `status` (`attributed`/`unclaimed`/`assigned`), `sessionId`, holder fields, `attributedBy`, `attributedAt`, `assignedBy`, `assignedAt` | The record's creator (once), the server function (readings), faculty (assign) |

Station ID: `lab-1` (`defaultStationId` in `lib/models/station.dart`).

### Session transitions (enforced in `database.rules.json`)

- **Start / take over.** Any verified inspector or faculty member can do this.
  They may start a session for themselves (`holderUid == auth.uid`) or for a
  walk-in (no `holderUid`; name and section required). Starting replaces any
  running session. The app closes the previous log entry in the same update:
  `taken_over` if it was still active, `timeout` if it was idle.
- **End.** Allowed for the holder, the person who started a walk-in session,
  or faculty. Anyone can end a session once it has been idle for **20 minutes**.
- **Keep alive.** The person in charge can bump only `lastActiveAt`, and only
  to the server time. Every capture or pH save by the person in charge bumps
  it too.
- **Idle timeout.** 20 minutes (`stationIdleTimeout` in Dart, `1200000` ms in
  the rules, `STATION_IDLE_TIMEOUT_MS` in the function). Change all three
  together.

### Attribution rules

- When an in-app capture (`/visual_inspections`) or a recorded pH value
  (`/measurement_history`) is saved, the app writes its attribution right
  after. Its status is `attributed` (credited to the live holder) or
  `unclaimed` if no session is active. The rules check that the writer
  created the record, and that an `attributed` stamp matches the station's
  **current, non-expired** session exactly. A student cannot credit someone
  who isn't holding the station.
- A capture saved by *another* student's phone during Ana's session is
  credited to Ana. This is by design: credit follows the station holder.
- Stamps are write-once for students. Attribution is best-effort. The record
  itself is already saved, so a failed stamp is logged and the capture still
  shows up in the faculty list.
- Raw ESP32 `/readings` are credited **in the app**. `holderAt()` in
  `lib/models/station.dart` matches each reading's time against the
  `/station_sessions` log, so no server job is needed. Clients cannot write
  `/attributions/readings`. Faculty can still assign a reading by hand.
- **Faculty assign.** Faculty can credit any capture, measurement or reading
  that exists to an account holder from a recent session, or to a name and
  section. The original `attributedBy`/`attributedAt` are kept, and
  `assignedBy`/`assignedAt` record who changed the credit.

### Faculty role

Faculty use the existing **`admin`** claim (`npm run role -- UID admin` in
`tools/`). Adding a separate `faculty` claim would mean editing every role
check in both rules files. That is a reasonable follow-up if admin is too
broad for teaching staff.

## App

- `lib/models/station.dart`: session, holder and attribution model, plus the
  pure logic (timeout, who may end a session, the attribution stamp).
- `lib/services/station_service.dart`: RTDB reads and writes (start, walk-in,
  end, heartbeat, attribute, assign, watch).
- `lib/widgets/station_bar.dart`: the bar above the workspace. It is shown to
  verified inspectors and faculty only, and is hidden in demo mode.
- `lib/screens/unclaimed_captures_screen.dart`: the faculty list. It shows
  captures stamped `unclaimed`, plus cloud captures from the last 14 days that
  were never stamped, so older history doesn't flood it.
- `lib/screens/app_shell.dart`: wraps the existing cloud savers to stamp
  attribution after each save.

Not covered yet: the History screen doesn't show "credited to" on each
record, there is no per-student report/export, and recorded pH measurements
are stamped but don't yet have their own faculty list.

## Tests

- `tools/station-rules.test.mjs`: 13 emulator tests for the station rules
  (`cd tools && npm run test:rules` runs them with the existing 50).
- `test/station_test.dart`: model logic, faculty-list filter, and the station
  bar widget.

## Proposal: the station uploads its own photos and a server classifies them

Today the ESP32-CAM serves `/stream` and `/capture` only on the local Wi-Fi,
behind HTTP Basic auth. A signed-in phone pulls the frame and runs the TFLite
model on the device. The deployed site can't reach the camera. Proposed next
step:

1. **Camera identity.** Give the ESP32-CAM a Firebase account with the
   existing `camera_device` claim, the way the pH sensor uses `ph_device`. Set
   `/stations/lab-1/cameraDeviceUid` to that UID.
2. **Capture trigger.** Add a small queue at `/stations/lab-1/captureRequests`.
   The station holder taps "Capture" in the app or on the web, which writes a
   request with the fish part and fish ID. The camera polls or streams that
   node over HTTPS, takes a frame, and acknowledges the request. This works
   from anywhere, because the camera only makes outbound connections. A
   physical button on the station can create a request locally too.
3. **Upload.** The camera uploads the JPEG straight to Supabase Storage under
   a device prefix, for example `station/lab-1/{requestId}.jpg`. It uses a
   short-lived signed upload URL that a Cloud Function issues when the request
   is created, so no long-lived storage key goes on the device. It then writes
   `/station_uploads/{requestId}` with the path, sha256, size and capture
   time.
4. **Server classification.** A Cloud Function, or a Cloud Run job if the model
   is too heavy for Functions, triggers on `/station_uploads`. It downloads the
   image and runs the same V8 TFLite models. Python `tflite-runtime` on Cloud
   Run is the simplest route, and it reuses `tools/` preprocessing references
   so results match the phone. It then writes a normal `/visual_inspections`
   record with `imageSource: 'esp32cam'` and a server `createdBy`, and stamps
   `/attributions/captures` using the same `attributionFor` helper as
   readings. With no holder, the capture goes to the faculty list like any
   other.
5. **Rules.** Add a `station_uploads` path writable only by `camera_device`.
   Allow the server identity to create inspections. Today the rules require
   `createdBy == auth.uid`, so this needs either a trusted path or the Admin
   SDK, which bypasses rules.

Steps 1, 2 and 3 need a firmware change and reflashing the ESP32-CAM.
Steps 3, 4 and 5 need deploys. Each one waits for the owner's go-ahead.

## Super admin, support and complaints (added 2026-12-03)

**No Firebase billing needed.** Firebase stays on the free Spark plan and
Firebase Storage isn't used; images stay in Supabase. Everything that needs
Firebase Admin rights runs in one free **Supabase Edge Function**,
`supabase/functions/admin-roles`. It verifies the caller's Firebase ID token
and sets Firebase custom claims through the Identity Toolkit REST API, using
a service account held as a Supabase secret. It also writes `/admin_audit`.
The `functions/` folder (Firebase Cloud Functions) is not used by this
setup.

**Roles.** `inspector` is for students, `admin` for faculty, and the
**super admin** is `admin` plus the claim `super_admin: true`, so every
existing admin rule still applies. The app calls the Edge Function with
these actions:
- `ensureDefaultRole`: runs on every app start. An account with no role
  gets `consumer` plus `role: authenticated`, which Supabase storage
  requires. Existing, legacy and device roles are never changed.
- `listUsers`, `setRole`, `verifyEmail`: super admin only, using the
  account's *current* claims, so a demoted super admin loses access at once.
  Every change is logged to `/admin_audit`, which only the super admin can
  read. Nobody can change their own role, and device accounts can't be
  changed from the app.

The first super admin is set from a trusted workstation:
`cd tools && GOOGLE_CLOUD_PROJECT=fish-freshness-monitor npm run role -- someone@example.com super_admin`.
That uses the same service account, free.

**Help & complaints** (Account menu → Help & complaints). Any signed-in
account can file a request, including accounts with no role or an
unverified email. A request has a category, a subject and a message, plus
an optional record ID. Users see only their own requests and the replies.
Faculty and the super admin get an inbox where they accept, reply, resolve,
reject or escalate. Data lives in `/support_tickets`, tested in
`tools/support-rules.test.mjs`. Role logic is tested in
`tools/admin-roles.test.mjs`.

**Trade-offs compared with Firebase Cloud Functions:**
- A new account gets its starting role on its first app open, not at
  sign-up.
- A Firebase service-account key lives in Supabase secrets. Treat it like a
  password; it can be rotated in Firebase settings at any time.
- Free Supabase projects pause after about a week with no activity. While
  paused, role changes and image uploads stop until the project is resumed
  in the Supabase dashboard. No data is lost.

## Deploying (owner's go-ahead for each)

1. Firebase rules: `firebase deploy --only database --project fish-freshness-monitor`.
   This adds `/support_tickets` and `/admin_audit`. The station rules were
   deployed on 2026-12-02.
2. Supabase, once you have access:
   - Create a key: Firebase console → Project settings → Service accounts →
     Generate new private key.
   - `supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat key.json)" FIREBASE_DATABASE_URL=https://fish-freshness-monitor-default-rtdb.asia-southeast1.firebasedatabase.app`
   - `supabase functions deploy admin-roles --no-verify-jwt`
3. Make the first super admin with `tools/set-role.mjs`. Everything else is
   done from the app.
4. Build and release the app with `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`.
5. Optional and later: camera self-upload and server classification (see
   the proposal above). That needs a firmware flash; classification could
   run as another Supabase function or on a lab PC.
