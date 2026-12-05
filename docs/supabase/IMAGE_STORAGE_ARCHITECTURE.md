# Image storage flow

Capture, gallery selection, and ESP32-CAM snapshots all feed the existing image quality checks and AI analysis. Only after Save Inspection does the app create a Firebase inspection key, validate and optimize the storage copy, upload it to Supabase, then write the image reference and existing analysis metadata to Firebase. If the Firebase write errors, the app checks whether the row exists before deleting the uploaded object. An unconfirmed result preserves the object and reports its path for recovery. Firebase history remains the source for analytics.

Existing image processing/model inputs are untouched. The stored JPEG is a separate optimized copy; it is not the AI tensor input. Old Firebase Storage images are retained and old thumbnail fields remain readable. New private previews use 300-second signed URLs and do not persist URLs. Local-only fallback remains identified as local in the existing UI; current durable local history stores its thumbnail, not the full original image, so an offline unsaved full image remains only in the active camera screen memory.

Firebase history may be shared across accounts under existing read rules. Supabase images are owner-only by UID, so a different account that can read a shared Firebase inspection record will see an unavailable-image placeholder. Policies are not weakened to make shared images public.
