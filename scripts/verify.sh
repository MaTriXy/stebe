#!/usr/bin/env bash
# Lean pure Blood + Swift end-to-end verification gate (unit & negative suites live in `blood test`).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BLOOD="${BLOOD:-$ROOT/scripts/blood.sh}"
cd "$ROOT"

"$BLOOD" check --all-errors
"$BLOOD" lint
"$BLOOD" test
"$BLOOD" run stebe.repo_check.main

WORK="$(mktemp -d "${TMPDIR:-/tmp}/stebe-verify.XXXXXX")"
trap 'rm -r "$WORK"' EXIT

"$BLOOD" build --release stebe.driver.main -o "$WORK/stebe"

for ex in examples/field_tasks examples/syncups examples/apple_reminders examples/flighty; do
    "$WORK/stebe" fmt --check "$ex"
    "$WORK/stebe" check "$ex"
done
"$WORK/stebe" build examples/field_tasks --out "$WORK/out_field_tasks" --typecheck
"$WORK/stebe" build examples/flighty --out "$WORK/out_flighty" --typecheck

"$WORK/stebe" build examples/syncups --out "$WORK/app_syncups"
grep -q "NSSpeechRecognitionUsageDescription" "$WORK/app_syncups/SyncUpsApplication.app/Info.plist"
grep -q "NSMicrophoneUsageDescription" "$WORK/app_syncups/SyncUpsApplication.app/Info.plist"

"$WORK/stebe" build examples/apple_reminders --out "$WORK/app_reminders"
test -x "$WORK/app_reminders/RemindersApplication.app/RemindersApplication"

xcrun swiftc -swift-version 6 -warnings-as-errors -D STEBE_LIBRARY_TARGET -parse-as-library \
    "$WORK/app_syncups"/swift/*.swift examples/syncups/SyncUpsEndToEndTest.swift -o "$WORK/syncups_e2e"
"$WORK/syncups_e2e"
xcrun swiftc -swift-version 6 -warnings-as-errors -D STEBE_LIBRARY_TARGET -parse-as-library \
    "$WORK/app_reminders"/swift/*.swift examples/apple_reminders/RemindersEndToEndTest.swift -o "$WORK/reminders_e2e"
"$WORK/reminders_e2e"
echo "ok: all Stebe Blood tests, repo-check, full .app + storyboard builds, and Swift 6 E2E suites passed"
