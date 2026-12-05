#!/bin/bash
# AquaSense V8 — round 2: build native image lib, compare tests (new vs original), debug APK.
cd "$(dirname "$0")" || exit 1
ROOT="$PWD"
LOG="$ROOT/build_v8_log2.txt"
AI_TESTS="test/ai_inference_service_test.dart test/gills_v3_contract_test.dart test/experimental_inspection_details_test.dart test/ai_inference_diagnostics_test.dart test/visual_inspection_service_test.dart test/gills_preprocessing_reference_test.dart"
{
  echo "=== round 2  $(date)"; df -h / | tail -1
  echo "--- tools"; which cmake && cmake --version | head -1; which cc; git --version

  echo; echo "=== build native image library"
  if which cmake >/dev/null; then
    cmake -S native -B build/native-image-host -DCMAKE_BUILD_TYPE=Release 2>&1 | tail -5
    cmake --build build/native-image-host --config Release --target aquasense_image 2>&1 | tail -5
  else
    echo "cmake not installed (brew install cmake) — native tests will report runtimeUnavailable"
  fi
  LIB=$(find "$ROOT/build/native-image-host" -name "libaquasense_image.*" -type f 2>/dev/null | head -1)
  echo "native lib: ${LIB:-NOT BUILT}"
  [ -n "$LIB" ] && export AQUASENSE_IMAGE_LIB_PATH="$LIB"

  echo; echo "=== git status (changed files)"; git status --short | head -40

  echo; echo "=== AI tests — NEW code"
  flutter test --no-pub $AI_TESTS 2>&1 | grep -E "\[E\]|Expected|Actual|Which|threw|Some tests failed|All tests passed|^[0-9]{2}:[0-9]{2} \+[0-9]+.*: (Some|All)" | head -120
  flutter test --no-pub $AI_TESTS 2>&1 | tail -3

  echo; echo "=== AI tests — ORIGINAL code (git HEAD, for comparison)"
  rm -rf /tmp/aq_base; git worktree add --detach /tmp/aq_base HEAD >/dev/null 2>&1
  if [ -d /tmp/aq_base/lib ]; then
    (cd /tmp/aq_base && flutter pub get >/dev/null 2>&1 && flutter test --no-pub $AI_TESTS 2>&1 | tail -25)
    git worktree remove --force /tmp/aq_base >/dev/null 2>&1
  else
    echo "could not create baseline worktree"
  fi

  echo; echo "=== flutter build apk --debug (release needs signing key)"
  flutter build apk --debug 2>&1 | tail -25; echo "EXIT build: ${PIPESTATUS[0]}"
  ls -la build/app/outputs/flutter-apk/ 2>/dev/null
  echo; echo "=== flutter build web --release"
  flutter build web --release 2>&1 | tail -25; echo "EXIT web build: ${PIPESTATUS[0]}"
  ls -la build/web/assets/assets/models/v8/eyes 2>/dev/null
  echo "=== DONE $(date)"
} > "$LOG" 2>&1
echo "Finished. Log: $LOG"
