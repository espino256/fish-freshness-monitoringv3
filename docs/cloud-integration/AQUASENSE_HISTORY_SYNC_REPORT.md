# History synchronization report

The normal sequence is: validate the draft and image; persist an owner-scoped
pending record including exact source bytes, stable ID and diagnostic evidence;
refresh Firebase identity; check the authoritative server for the ID; upload to
the stable private object path with upsert=false; download authenticated bytes;
compare SHA-256; write RTDB metadata; confirm it through a no-cache Firebase REST
read; compare owner, image reference/checksum and intended metadata; mirror the
confirmed server row to Firestore; remove the pending item after confirmation.

The server read uses the configured Firebase database URL and current ID token.
It does not treat an SDK offline-cache read as proof of a committed cloud write.
REST errors are replaced by fixed messages so auth query parameters never appear
in logs or UI. Firebase set has a timeout. A timeout never deletes the image;
a retry reuses the same ID/path and verifies existing evidence before adoption.
A conflicting record/object is retained for review and never overwritten.

The outbox is persisted before networking using one SharedPreferences key per
UID/ID. It stores full source images on-device only, not in RTDB or Firestore.
There is no record-count truncation or silent deletion. A quota/disk write failure
prevents a false local-save confirmation. Browser storage clearing, uninstall,
OS corruption or storage exhaustion can still destroy/prevent local retention;
this is an on-device retry queue, not an independent cloud backup. Browser
refresh/Android restart behavior is covered by reconstruction tests; actual live
cross-device/manual lifecycle acceptance remains pending.

Retry occurs after access provisioning/sign-in, app resume, every 45 seconds and
History Retry. Account switches stop the old workspace and never load another
UID's pending/local records. Demo local records use a separate namespace. Global
v1 local keys remain untouched and quarantined because their owner is unknown.
Pending inspections cannot be deleted through ordinary local-History deletion.

Saving states include Saving/preparing, Uploading image, Verifying image,
Saving inspection details, Saved to cloud, Saved locally ? pending synchronization,
and Cloud save failed ? Retry. History shows the pending count and safe recovery
instructions. Missing configuration explains which build values are required.
Dashboard and History use the same WorkspaceData and merge cloud/pending IDs
without duplicate rows. Owner-filtered RTDB queries work on another signed-in
device after deployment. Existing filters/details consume those same records.

Firestore uses deterministic document IDs. Its retry queue serializes concurrent
updates so profile, measurement and inspection references cannot overwrite each
other. Mirror confirmation reads the server. A mirror failure reports the primary
record as saved and queues recovery; if mirror-queue persistence fails, the image
outbox remains for recovery. Corrupt queue data is retained and surfaced. A local
cleanup failure also preserves a retry and reports the already confirmed cloud
save. Existing soft-delete reconciliation remains intact.

Private images use authenticated, expiring URLs, refreshed while thumbnails are
visible and reacquired when opening a full preview. Image-unavailable feedback
allows retry. Signed URLs/full image base64 are never written to cloud metadata.
Legacy HSV analysis and on-device pH records are preserved; historical local pH
records are not automatically turned into live sensor measurements.

Model hashes/mappings/thresholds/qualification flags and firmware are unchanged.
Inconclusive results retain their real image and encoded experimental diagnostics.
Tests with unavailable models remain saveable without inventing a freshness value.

Trusted default provisioning is invoked only for missing/legacy claims, not on
every background retry for already provisioned humans. Temporary HTTP clients
are closed after requests. Device markers take precedence over conflicting
human/admin claims in backend role management as well as database/storage rules.

An optimistic RTDB listener event is not accepted as server confirmation while
its inspection remains in the outbox. Unconfirmed entries stay visibly pending;
confirmed primary rows remain cloud records if mirror recovery is queued. Pending
records cannot be edited into conflict during recovery. Verified legacy staff
claims continue to authorize existing station/admin features while only the
Supabase save path waits for trusted role=authenticated claim repair.
