#!/bin/bash
# AquaSense V8 — verify and build. Writes everything to build_v8_log.txt next to this script.
cd "$(dirname "$0")" || exit 1
LOG="$PWD/build_v8_log.txt"
{
  echo "=== AquaSense V8 build check  $(date)"
  echo "--- free disk"; df -h / | tail -1
  echo "--- flutter"; flutter --version 2>&1 | head -3
  echo; echo "=== flutter pub get"; flutter pub get 2>&1; echo "EXIT pub get: $?"
  echo; echo "=== flutter analyze lib test"; flutter analyze lib test 2>&1 | tail -80; echo "EXIT analyze: ${PIPESTATUS[0]}"
  echo; echo "=== flutter test (AI tests)"
  flutter test test/ai_inference_service_test.dart test/gills_v3_contract_test.dart test/experimental_inspection_details_test.dart test/ai_inference_diagnostics_test.dart 2>&1 | tail -80
  echo "EXIT ai tests: ${PIPESTATUS[0]}"
  echo; echo "=== flutter test (all)"; flutter test 2>&1 | tail -60; echo "EXIT all tests: ${PIPESTATUS[0]}"
  echo; echo "=== flutter build apk --release"; flutter build apk --release 2>&1 | tail -60; echo "EXIT build: ${PIPESTATUS[0]}"
  ls -la build/app/outputs/flutter-apk/ 2>/dev/null
  echo "=== DONE $(date)"
} > "$LOG" 2>&1
echo "Finished. Log: $LOG"
