#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$ROOT/.." && pwd)"
BLOOD="${BLOOD:-blood}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/stebe-lang-verify.XXXXXX")"
cleanup() {
    if [ "${STEBE_KEEP_WORK:-0}" != "1" ] && [ -d "$WORK" ]; then
        rm -r "$WORK"
    fi
}
trap cleanup EXIT

echo "=== 1. File-size discipline check ==="
for f in "$ROOT"/src/*.blood; do
    lines=$(wc -l < "$f" | tr -d ' ')
    if [ "$lines" -gt 350 ]; then
        echo "FAIL: $f has $lines lines (> 350 limit)" >&2
        exit 1
    fi
done
# The compiler applies the size limit to parsed declarations in each example.
echo "PASS: compiler modules <= 350 lines"

echo "=== 2. Blood checks and tests ==="
export BLOOD_DB="${BLOOD_DB:-$WORK/db}"
(
    cd "$ROOT"
    "$BLOOD" check --all-errors
    "$BLOOD" lint
    "$BLOOD" test
)
echo "=== 3. Package the Blood compiler and native renderer ==="
"$REPO_ROOT/scripts/build.sh" "$WORK/package"
ln -s "$WORK/package/stebe" "$WORK/stebe"

# The package must run from outside the checkout.
cd "$WORK"
echo "=== 4. Canonical formatter check (stebe fmt --check) ==="
for example_dir in "$ROOT"/examples/*; do
    "$WORK/stebe" fmt --check "$example_dir"
done

echo "=== Exhaustive switches follow the Swift model ==="
mkdir "$WORK/loans"
cat > "$WORK/loans/Loan.swift" <<'SWIFT'
enum Loan { case available, borrowed(until: String) }
SWIFT
cat > "$WORK/loans/Shelf.stebe" <<'STEBE'
module Shelf;
copy Words { available = "Available"; }
component LoanStatus(loan: Loan) {
    switch loan {
    case .available: Text(Words.available)
    case .borrowed(let date): Text(date)
    }
}
STEBE
"$WORK/stebe" check "$WORK/loans"
echo 'enum Loan { case available, borrowed(until: String), reserved }' > "$WORK/loans/Loan.swift"
if "$WORK/stebe" check "$WORK/loans" > "$WORK/new_case.log" 2>&1; then
    echo "FAIL: a new Swift case must require a presentation" >&2
    exit 1
fi
grep -q 'switch must be exhaustive' "$WORK/new_case.log"
grep -q 'missing case: .*reserved' "$WORK/new_case.log"

echo "=== 5. Full native builds and storyboard audits ==="
"$WORK/stebe" build "$ROOT/examples/syncups" --out "$WORK/gen_syncups"
test -x "$WORK/gen_syncups/SyncUps.app/SyncUps"
(cd "$ROOT" && "$BLOOD" run --dev stebe.optical_checks.main -- "$WORK/package/lang/optical_redline" "$WORK/gen_syncups")
test -s "$WORK/gen_syncups/layout.png"
test -s "$WORK/gen_syncups/layout.txt"
test -s "$WORK/gen_syncups/app.sig"
grep -q "0 errors" "$WORK/gen_syncups/layout.txt"
echo "PASS: SyncUps.app, layout.png, layout.txt (0 errors), and app.sig verified"

"$WORK/stebe" build "$ROOT/examples/apple_reminders" --out "$WORK/gen_reminders"
test -x "$WORK/gen_reminders/AppleReminders.app/AppleReminders"
test -s "$WORK/gen_reminders/layout.png"
test -s "$WORK/gen_reminders/layout.txt"
test -s "$WORK/gen_reminders/app.sig"
grep -q "0 errors, 0 warnings" "$WORK/gen_reminders/layout.txt"
if grep -rn "import SwiftUI" "$ROOT/examples/apple_reminders/"; then
    echo "FAIL: hand-written SwiftUI import found in apple_reminders" >&2
    exit 1
fi
echo "PASS: AppleReminders.app, layout.png, layout.txt (0 errors, 0 warnings), zero SwiftUI imports, and app.sig verified"

"$WORK/stebe" build "$ROOT/examples/flighty" --out "$WORK/gen_flighty"
test -x "$WORK/gen_flighty/Flighty.app/Flighty"
test -s "$WORK/gen_flighty/layout.png"
test -s "$WORK/gen_flighty/layout.txt"
test -s "$WORK/gen_flighty/app.sig"
grep -q "0 errors, 0 warnings" "$WORK/gen_flighty/layout.txt"
if grep -rn "import SwiftUI" "$ROOT/examples/flighty/"; then
    echo "FAIL: hand-written SwiftUI import found in flighty" >&2
    exit 1
fi
echo "PASS: Flighty.app, layout.png, layout.txt (0 errors, 0 warnings), zero SwiftUI imports, and app.sig verified"

echo "=== 6. Signature index, map, and impact checks ==="
"$WORK/stebe" sig "$ROOT/examples/syncups" > "$WORK/syncups.sig"
grep -q "service SchemaAndWorld.Clock" "$WORK/syncups.sig"
grep -q "palette DesignSystem.SyncUpPalette" "$WORK/syncups.sig"
grep -q "flow SyncUpsFlow.SyncUpsMainFlow" "$WORK/syncups.sig"
"$WORK/stebe" map "$ROOT/examples/syncups" | grep -q "SwipeAction SyncCopy.editLabel -> sheet SyncUpFormSheet"
"$WORK/stebe" map "$ROOT/examples/syncups" | grep -q "ToolbarButton SyncCopy.editLabel -> sheet SyncUpFormSheet"
"$WORK/stebe" map "$ROOT/examples/syncups" | grep -q "request reloadSyncUps"
"$WORK/stebe" impact "$ROOT/examples/syncups" SyncUpFormSheet | grep -q "SyncUpsFlow.SyncUpsMainFlow"
"$WORK/stebe" impact "$ROOT/examples/syncups" SyncUpFormSheet.SyncUpFormSheet | grep -q "SyncUpsFlow.SyncUpsMainFlow"
"$WORK/stebe" impact "$ROOT/examples/syncups" openEditSyncUp | grep -q "(3 direct callers)"
"$WORK/stebe" impact "$ROOT/examples/syncups" SyncUpsFlow.SyncUpsMainFlow.openEditSyncUp | grep -q "(3 direct callers)"
"$WORK/stebe" impact "$ROOT/examples/syncups" SyncUp | grep -q "editor SyncUpFormSheet.SyncUpFormSheet"
"$WORK/stebe" impact "$ROOT/examples/syncups" SyncUp | grep -q "SyncUpsFlow.SyncUpsMainFlow.list"
"$WORK/stebe" impact "$ROOT/examples/syncups" SyncUp | grep -q "SyncUpsFlow.SyncUpsMainFlow.detail"
"$WORK/stebe" sig "$ROOT/examples/apple_reminders" > "$WORK/reminders.sig"
grep -q "service SchemaAndWorld.Clock" "$WORK/reminders.sig"
grep -q "palette DesignSystem.ReminderListPalette" "$WORK/reminders.sig"
grep -q "flow RemindersFlow.RemindersMainFlow" "$WORK/reminders.sig"
"$WORK/stebe" map "$ROOT/examples/apple_reminders" | grep -q "request reloadReminders"
"$WORK/stebe" impact "$ROOT/examples/apple_reminders" Reminder | grep -q "editor NewReminderSheet.NewReminderSheet"
"$WORK/stebe" impact "$ROOT/examples/apple_reminders" Reminder | grep -q "editor ReminderInspectorSheet.ReminderInspectorSheet"
"$WORK/stebe" sig "$ROOT/examples/flighty" > "$WORK/flighty.sig"
grep -q "service SchemaAndWorld.Clock" "$WORK/flighty.sig"
grep -q "flow FlightsFlow.MyFlightsFlow" "$WORK/flighty.sig"
echo "PASS: sig, map, and impact checks verified (SyncUps, Apple Reminders & Flighty)"

echo "=== 7. Structural regression gate (stebe compare) ==="
mkdir -p "$WORK/weakened_role_syncups"
cp "$ROOT/examples/syncups"/*.stebe "$ROOT/examples/syncups"/*.proto "$ROOT/examples/syncups"/*.textproto "$WORK/weakened_role_syncups/"
sed -i '' '/export role cardHeadline {/,/}/s/type: cardHead;/type: bodyRow;/' "$WORK/weakened_role_syncups/DesignSystem.stebe"
set +e
"$WORK/stebe" compare "$ROOT/examples/syncups" "$WORK/weakened_role_syncups" > "$WORK/compare_role.txt"
COMPARE_RC=$?
set -e
if [ "$COMPARE_RC" -ne 3 ]; then
    echo "FAIL: expected compare exit code 3 on weakened role, got $COMPARE_RC" >&2
    exit 1
fi
grep -q "weakened visual role DesignSystem.cardHeadline" "$WORK/compare_role.txt"
echo "PASS: compare rejected weakened visual role (exit 3)"

mkdir -p "$WORK/rewired_syncups"
cp "$ROOT/examples/syncups"/*.stebe "$ROOT/examples/syncups"/*.proto "$ROOT/examples/syncups"/*.textproto "$WORK/rewired_syncups/"
sed -i '' 's/Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp));/Button(SyncCopy.editLabel, action: requestDelete(syncUp.id));/' "$WORK/rewired_syncups/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" check "$WORK/rewired_syncups" > "$WORK/rewired_check.txt" 2>&1
REWIRE_CHECK_RC=$?
set -e
if [ "$REWIRE_CHECK_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject unwired openEditSyncUp after Edit->Delete mutation" >&2
    exit 1
fi
grep -q "E_UNWIRED_ACTION" "$WORK/rewired_check.txt"
sed -i '' 's/action openEditSyncUp(syncUp: SyncUp) from list, detail/action openEditSyncUp(syncUp: SyncUp) from list/' "$WORK/rewired_syncups/SyncUpsFlow.stebe"
sed -i '' '/capture detailScreen;/{n;s/tap openEditSyncUp;/tap requestDelete;/;}' "$WORK/rewired_syncups/SyncUpsApp.stebe"
sed -i '' 's/tap onSave;/dismiss;/g' "$WORK/rewired_syncups/SyncUpsApp.stebe"
sed -i '' '/journey editSecondSyncUpCancelAndSave/,/}/d' "$WORK/rewired_syncups/SyncUpsApp.stebe"
set +e
"$WORK/stebe" compare "$ROOT/examples/syncups" "$WORK/rewired_syncups" > "$WORK/rewired_compare.txt"
REWIRE_CMP_RC=$?
set -e
if [ "$REWIRE_CMP_RC" -ne 3 ]; then
    echo "FAIL: expected compare exit code 3 on Edit->Delete rewire, got $REWIRE_CMP_RC" >&2
    exit 1
fi
grep -q "changed/removed wired control" "$WORK/rewired_compare.txt"
echo "PASS: Edit->Delete mutation caught by both check (E_UNWIRED_ACTION) and compare (exit 3)"

mkdir -p "$WORK/reversed_sheet_syncups"
cp "$ROOT/examples/syncups"/*.stebe "$ROOT/examples/syncups"/*.proto "$ROOT/examples/syncups"/*.textproto "$WORK/reversed_sheet_syncups/"
sed -i '' 's/Button(SyncCopy.doneLabel, action: onSave(edited), dismiss);/Button(SyncCopy.doneLabel, action: dismiss);/' "$WORK/reversed_sheet_syncups/SyncUpFormSheet.stebe"
set +e
"$WORK/stebe" check "$WORK/reversed_sheet_syncups" > "$WORK/sheet_check.txt" 2>&1
SHEET_CHECK_RC=$?
set -e
if [ "$SHEET_CHECK_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject dropped onSave on Done inside SyncUpFormSheet" >&2
    exit 1
fi
grep -q "E_JOURNEY_ILLEGAL" "$WORK/sheet_check.txt"
sed -i '' 's/tap onSave;/dismiss;/g' "$WORK/reversed_sheet_syncups/SyncUpsApp.stebe"
set +e
"$WORK/stebe" compare "$ROOT/examples/syncups" "$WORK/reversed_sheet_syncups" > "$WORK/sheet_compare.txt"
SHEET_CMP_RC=$?
set -e
if [ "$SHEET_CMP_RC" -ne 3 ]; then
    echo "FAIL: expected compare exit code 3 when Done drops onSave inside SyncUpFormSheet, got $SHEET_CMP_RC" >&2
    exit 1
fi
grep -q "SyncUpFormSheet.SyncUpFormSheet.sheet" "$WORK/sheet_compare.txt"
echo "PASS: dropped Done onSave inside shared SyncUpFormSheet caught by both check (E_JOURNEY_ILLEGAL) and compare (exit 3)"

echo "=== 8. Gate 1 compile-time & Astra mutation regression checks ==="
mkdir -p "$WORK/empty_delete_reminders"
cp "$ROOT/examples/apple_reminders"/*.stebe "$ROOT/examples/apple_reminders"/*.proto "$ROOT/examples/apple_reminders"/*.textproto "$WORK/empty_delete_reminders/"
sed -i '' '/Button(RemindersCopy.deleteReminder/,/\.frame(maxWidth: \.infinity);/d' "$WORK/empty_delete_reminders/ReminderInspectorSheet.stebe"
set +e
"$WORK/stebe" check "$WORK/empty_delete_reminders" > "$WORK/empty_delete_check.txt" 2>&1
EMPTY_DEL_RC=$?
set -e
if [ "$EMPTY_DEL_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject empty slot deleteAction in ReminderInspectorSheet" >&2
    exit 1
fi
grep -q "E_EMPTY_SLOT" "$WORK/empty_delete_check.txt"
grep -q "E_UNUSED_EFFECT" "$WORK/empty_delete_check.txt"

mkdir -p "$WORK/text_delete_reminders"
cp "$ROOT/examples/apple_reminders"/*.stebe "$ROOT/examples/apple_reminders"/*.proto "$ROOT/examples/apple_reminders"/*.textproto "$WORK/text_delete_reminders/"
sed -i '' 's/Button(RemindersCopy.deleteReminder, role: .destructive, action: onDelete(edited.id), dismiss)/Text(RemindersCopy.deleteReminder)/' "$WORK/text_delete_reminders/ReminderInspectorSheet.stebe"
set +e
"$WORK/stebe" check "$WORK/text_delete_reminders" > "$WORK/text_delete_check.txt" 2>&1
TEXT_DEL_RC=$?
set -e
if [ "$TEXT_DEL_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject Text-only slot deleteAction in ReminderInspectorSheet" >&2
    exit 1
fi
grep -q "E_UNUSED_EFFECT" "$WORK/text_delete_check.txt"

mkdir -p "$WORK/dead_guard_reminders"
cp "$ROOT/examples/apple_reminders"/*.stebe "$ROOT/examples/apple_reminders"/*.proto "$ROOT/examples/apple_reminders"/*.textproto "$WORK/dead_guard_reminders/"
sed -i '' 's/slot deleteAction {/slot deleteAction { when(false) {/' "$WORK/dead_guard_reminders/ReminderInspectorSheet.stebe"
sed -i '' 's/\.frame(maxWidth: \.infinity);/.frame(maxWidth: .infinity); }/' "$WORK/dead_guard_reminders/ReminderInspectorSheet.stebe"
set +e
"$WORK/stebe" check "$WORK/dead_guard_reminders" > "$WORK/dead_guard_check.txt" 2>&1
DEAD_GUARD_RC=$?
set -e
if [ "$DEAD_GUARD_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject Delete inside when(false) in ReminderInspectorSheet" >&2
    exit 1
fi
grep -q "E_DEAD_GUARD" "$WORK/dead_guard_check.txt"
grep -q "E_UNUSED_EFFECT" "$WORK/dead_guard_check.txt"
echo "PASS: catalogue & dead-guard mutations caught at compile time (E_EMPTY_SLOT, E_DEAD_GUARD, E_UNUSED_EFFECT)"

mkdir -p "$WORK/disabled_done_syncups"
cp "$ROOT/examples/syncups"/*.stebe "$ROOT/examples/syncups"/*.proto "$ROOT/examples/syncups"/*.textproto "$WORK/disabled_done_syncups/"
sed -i '' 's/Button(SyncCopy.doneLabel, action: onSave(edited), dismiss);/Button(SyncCopy.doneLabel, action: onSave(edited), dismiss).disabled(true);/' "$WORK/disabled_done_syncups/SyncUpFormSheet.stebe"
set +e
"$WORK/stebe" check "$WORK/disabled_done_syncups" > "$WORK/disabled_done_check.txt" 2>&1
DIS_DONE_RC=$?
set -e
if [ "$DIS_DONE_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject .disabled(true) on Done in SyncUpFormSheet" >&2
    exit 1
fi
grep -q "E_CONTROL_DISABLED" "$WORK/disabled_done_check.txt"
echo "PASS: permanently disabled Done rejected at compile time (E_CONTROL_DISABLED)"

mkdir -p "$WORK/wrong_entity_syncups"
cp "$ROOT/examples/syncups"/*.stebe "$ROOT/examples/syncups"/*.proto "$ROOT/examples/syncups"/*.textproto "$WORK/wrong_entity_syncups/"
sed -i '' 's/tap openDetail("eng");/tap openDetail("a1");/' "$WORK/wrong_entity_syncups/SyncUpsApp.stebe"
set +e
"$WORK/stebe" check "$WORK/wrong_entity_syncups" > "$WORK/wrong_entity_check.txt" 2>&1
WRONG_ENT_RC=$?
set -e
if [ "$WRONG_ENT_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject Attendee ID 'a1' in tap openDetail(\"a1\")" >&2
    exit 1
fi
grep -q "E_UNKNOWN_RECORD_ID" "$WORK/wrong_entity_check.txt"
echo "PASS: Attendee ID 'a1' rejected for SyncUp route (E_UNKNOWN_RECORD_ID)"

mkdir -p "$WORK/cheat_syncups"
cp "$ROOT/examples/syncups"/*.stebe "$ROOT/examples/syncups"/*.proto "$ROOT/examples/syncups"/*.textproto "$WORK/cheat_syncups/"
sed -i '' '/journey lastSpeakerSaveOnlyAlert/,/}/ {/tap nextSpeaker;/d;}' "$WORK/cheat_syncups/SyncUpsApp.stebe"
set +e
"$WORK/stebe" check "$WORK/cheat_syncups" > "$WORK/cheat_check.txt" 2>&1
CHEAT_RC=$?
set -e
if [ "$CHEAT_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject speaker-1 finishLastSpeaker cheat in SyncUps" >&2
    exit 1
fi
grep -q "E_JOURNEY_GUARD_FALSE" "$WORK/cheat_check.txt"
grep -q "1 of 6" "$WORK/cheat_check.txt"
grep -q "Next Speaker" "$WORK/cheat_check.txt"

mkdir -p "$WORK/cheat_noid_syncups"
cp "$ROOT/examples/syncups"/*.stebe "$ROOT/examples/syncups"/*.proto "$ROOT/examples/syncups"/*.textproto "$WORK/cheat_noid_syncups/"
sed -i '' '/journey lastSpeakerSaveOnlyAlert/,/}/ {/tap nextSpeaker;/d; s/tap openDetail("design");/tap openDetail;/;}' "$WORK/cheat_noid_syncups/SyncUpsApp.stebe"
set +e
"$WORK/stebe" check "$WORK/cheat_noid_syncups" > "$WORK/cheat_noid_check.txt" 2>&1
CHEAT_NOID_RC=$?
set -e
if [ "$CHEAT_NOID_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject unparameterized openDetail + finishLastSpeaker cheat" >&2
    exit 1
fi
grep -q "E_JOURNEY_GUARD_FALSE" "$WORK/cheat_noid_check.txt"
grep -q "1 of 6" "$WORK/cheat_noid_check.txt"
echo "PASS: SyncUps speaker-1 finishLastSpeaker cheat rejected both with and without record ID (1 of 6)"

mkdir -p "$WORK/needs_mismatch_syncups"
cp "$ROOT/examples/syncups"/*.stebe "$ROOT/examples/syncups"/*.proto "$ROOT/examples/syncups"/*.textproto "$WORK/needs_mismatch_syncups/"
sed -i '' 's/model SyncUpsStore;/model SyncUpsStore needs { Clock, Persistence };/' "$WORK/needs_mismatch_syncups/SyncUpsApp.stebe"
set +e
"$WORK/stebe" check "$WORK/needs_mismatch_syncups" > "$WORK/needs_mismatch_check.txt" 2>&1
NEEDS_MM_RC=$?
set -e
if [ "$NEEDS_MM_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject incomplete app model needs { Clock, Persistence }" >&2
    exit 1
fi
grep -q "E_STORE_NEEDS_MISMATCH" "$WORK/needs_mismatch_check.txt"
grep -q "LiveSystemSettings()" "$WORK/gen_syncups/Application.swift"
if grep -q "PreviewSystemSettings" "$WORK/gen_syncups/Application.swift"; then
    echo "FAIL: production Application.swift must never use PreviewSystemSettings" >&2
    exit 1
fi
echo "PASS: single store.needs enforced (E_STORE_NEEDS_MISMATCH + live Application.swift injects LiveSystemSettings)"

# Astra executable-binding mutation checks (must fail without special cases!)
mkdir -p "$WORK/mut_orig_draft"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_orig_draft/"
sed -i '' 's/onSave(edited)/onSave(draft)/g' "$WORK/mut_orig_draft/SyncUpFormSheet.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_orig_draft" --out "$WORK/mut_orig_draft_out" --no-render > "$WORK/mut_orig_draft.txt" 2>&1
MUT1_RC=$?
set -e
if [ "$MUT1_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject Done saving original draft instead of edited" >&2
    exit 1
fi

mkdir -p "$WORK/mut_del_textfield"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_del_textfield/"
sed -i '' '/TextField(SyncCopy.titlePlaceholder/d' "$WORK/mut_del_textfield/SyncUpFormSheet.stebe"
set +e
"$WORK/stebe" check "$WORK/mut_del_textfield" > "$WORK/mut_del_textfield.txt" 2>&1
MUT2_RC=$?
set -e
if [ "$MUT2_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject deleted title TextField (E_UNWIRED_EDIT)" >&2
    exit 1
fi
grep -q "E_UNWIRED_EDIT" "$WORK/mut_del_textfield.txt"

mkdir -p "$WORK/mut_nav_title"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_nav_title/"
sed -i '' 's/openDetail(item.id)/openDetail(item.title)/g' "$WORK/mut_nav_title/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_nav_title" --out "$WORK/mut_nav_title_out" --no-render > "$WORK/mut_nav_title.txt" 2>&1
MUT3_RC=$?
set -e
if [ "$MUT3_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject NavigationLink passing item.title instead of item.id" >&2
    exit 1
fi

mkdir -p "$WORK/mut_preview_live"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_preview_live/"
sed -i '' 's/SystemSettings.Live;/SystemSettings.Preview;/' "$WORK/mut_preview_live/SyncUpsApp.stebe"
set +e
"$WORK/stebe" check "$WORK/mut_preview_live" > "$WORK/mut_preview_live.txt" 2>&1
MUT4_RC=$?
set -e
if [ "$MUT4_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject SystemSettings.Preview in provide live" >&2
    exit 1
fi
grep -q "E_PREVIEW_ADAPTER_IN_LIVE" "$WORK/mut_preview_live.txt"

mkdir -p "$WORK/mut_nav_err"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_nav_err/"
sed -i '' 's/openDetail(item.id)/openDetail(store.loadErrorMessage)/g' "$WORK/mut_nav_err/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_nav_err" --out "$WORK/mut_nav_err_out" --no-render > "$WORK/mut_nav_err.txt" 2>&1
MUT5_RC=$?
set -e
if [ "$MUT5_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject openDetail(store.loadErrorMessage)" >&2
    exit 1
fi

mkdir -p "$WORK/mut_cond_title"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_cond_title/"
sed -i '' 's/TextField(SyncCopy.titlePlaceholder, text: \$edited.title)\.focused(\$focusedField, equals: \.title);/when(let _ = edited.meetings.first) { TextField(SyncCopy.titlePlaceholder, text: \$edited.title); }/' "$WORK/mut_cond_title/SyncUpFormSheet.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_cond_title" --out "$WORK/mut_cond_title_out" --no-render > "$WORK/mut_cond_title.txt" 2>&1
MUT6_RC=$?
set -e
if [ "$MUT6_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject conditional TextField missing on Engineering" >&2
    exit 1
fi
grep -q "Precondition failed" "$WORK/mut_cond_title.txt"

mkdir -p "$WORK/mut_cancel_saves"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_cancel_saves/"
sed -i '' 's/Button(SyncCopy.cancelLabel, action: dismiss);/Button(SyncCopy.cancelLabel, action: onSave(edited), dismiss);/' "$WORK/mut_cancel_saves/SyncUpFormSheet.stebe"
set +e
"$WORK/stebe" check "$WORK/mut_cancel_saves" > "$WORK/mut_cancel_saves.txt" 2>&1
MUT7_RC=$?
set -e
if [ "$MUT7_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject Cancel button calling onSave(edited), dismiss" >&2
    exit 1
fi
grep -q "E_CANCEL_MUTATES" "$WORK/mut_cancel_saves.txt"

mkdir -p "$WORK/mut_ctor_alias"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_ctor_alias/"
sed -i '' 's/SystemSettings.Live;/SystemSettings = PreviewSystemSettings.init();/' "$WORK/mut_ctor_alias/SyncUpsApp.stebe"
set +e
"$WORK/stebe" check "$WORK/mut_ctor_alias" > "$WORK/mut_ctor_alias.txt" 2>&1
MUT8_RC=$?
set -e
if [ "$MUT8_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject aliased constructor PreviewSystemSettings.init() in provide live" >&2
    exit 1
fi
grep -q "E_PREVIEW_ADAPTER_IN_LIVE" "$WORK/mut_ctor_alias.txt"

mkdir -p "$WORK/mut_slider_999"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_slider_999/"
sed -i '' 's/edit title = "Platform";/edit durationMinutes = 999; edit title = "Platform";/' "$WORK/mut_slider_999/SyncUpsApp.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_slider_999" --out "$WORK/mut_slider_999_out" --no-render > "$WORK/mut_slider_999.txt" 2>&1
MUT9_RC=$?
set -e
if [ "$MUT9_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject out-of-range Slider value 999 (range 5...30)" >&2
    exit 1
fi

mkdir -p "$WORK/mut_wrong_edit_rec"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_wrong_edit_rec/"
sed -i '' 's/public func syncUp(id:/public var firstSyncUp: SyncUp { syncUps[0] }\n    public func syncUp(id:/' "$WORK/mut_wrong_edit_rec/SyncUpsStore.swift"
sed -i '' 's/query syncUps: \[SyncUp\];/query syncUps: [SyncUp];\n    query firstSyncUp: SyncUp;/' "$WORK/mut_wrong_edit_rec/SchemaAndWorld.stebe"
sed -i '' 's/Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp));/Button(SyncCopy.editLabel, action: openEditSyncUp(store.firstSyncUp));/' "$WORK/mut_wrong_edit_rec/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_wrong_edit_rec" --out "$WORK/mut_wrong_edit_rec_out" --no-render > "$WORK/mut_wrong_edit_rec.txt" 2>&1
MUT10_RC=$?
set -e
if [ "$MUT10_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject Detail Edit button passing store.firstSyncUp instead of syncUp" >&2
    exit 1
fi

mkdir -p "$WORK/mut_hidden_title"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_hidden_title/"
sed -i '' 's/TextField(SyncCopy.titlePlaceholder, text: \$edited.title)\.focused(\$focusedField, equals: \.title);/TextField(SyncCopy.titlePlaceholder, text: \$edited.title).hidden();/' "$WORK/mut_hidden_title/SyncUpFormSheet.stebe"
set +e
"$WORK/stebe" check "$WORK/mut_hidden_title" > "$WORK/mut_hidden_title.txt" 2>&1
MUT11_RC=$?
set -e
if [ "$MUT11_RC" -eq 0 ]; then
    echo "FAIL: expected check to reject .hidden() TextField" >&2
    exit 1
fi

mkdir -p "$WORK/mut_slider_step"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_slider_step/"
sed -i '' 's/step: 1/step: 5/' "$WORK/mut_slider_step/SyncUpFormControls.stebe"
sed -i '' 's/edit title = "Platform";/edit durationMinutes = 12; edit title = "Platform";/' "$WORK/mut_slider_step/SyncUpsApp.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_slider_step" --out "$WORK/mut_slider_step_out" --no-render > "$WORK/mut_slider_step.txt" 2>&1
MUT12_RC=$?
set -e
if [ "$MUT12_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject unaligned Slider value 12 with step: 5" >&2
    exit 1
fi

mkdir -p "$WORK/mut_corrupt_persist"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_corrupt_persist/"
for f in "$WORK/mut_corrupt_persist"/*.stebe "$WORK/mut_corrupt_persist"/*.swift "$WORK/mut_corrupt_persist"/Tests/*.swift "$WORK/mut_corrupt_persist"/Adapters/*.swift; do
    [ -f "$f" ] || continue
    sed -i '' 's/FailingPersistence/CorruptPersistence/g; s/Persistence\.Failing/Persistence.Corrupt/g' "$f"
done
"$WORK/stebe" build "$WORK/mut_corrupt_persist" --out "$WORK/mut_corrupt_persist_out" --no-render > "$WORK/mut_corrupt_persist.txt" 2>&1
grep -q '"SyncUpsLoadErrorView"' "$WORK/mut_corrupt_persist_out/resolved_expected_screens.json"

mkdir -p "$WORK/mut_mutex_edit"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_mutex_edit/"
sed -i '' 's/public func syncUp(id:/public var firstSyncUp: SyncUp { syncUps[0] }\n    public func syncUp(id:/' "$WORK/mut_mutex_edit/SyncUpsStore.swift"
sed -i '' 's/query syncUps: \[SyncUp\];/query syncUps: [SyncUp];\n    query firstSyncUp: SyncUp;/' "$WORK/mut_mutex_edit/SchemaAndWorld.stebe"
sed -i '' 's/Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp));/when(syncUp.meetings.count > 0) { Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp)); } else { Button(SyncCopy.editLabel, action: openEditSyncUp(store.firstSyncUp)); }/' "$WORK/mut_mutex_edit/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_mutex_edit" --out "$WORK/mut_mutex_edit_out" --no-render > "$WORK/mut_mutex_edit.txt" 2>&1
MUT13_RC=$?
set -e
if [ "$MUT13_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject mutually exclusive Edit buttons where rendered branch edits Design instead of Engineering" >&2
    exit 1
fi
grep -q "Precondition failed" "$WORK/mut_mutex_edit.txt"

mkdir -p "$WORK/mut_ambig_edit"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_ambig_edit/"
sed -i '' 's/public func syncUp(id:/public var firstSyncUp: SyncUp { syncUps[0] }\n    public func syncUp(id:/' "$WORK/mut_ambig_edit/SyncUpsStore.swift"
sed -i '' 's/query syncUps: \[SyncUp\];/query syncUps: [SyncUp];\n    query firstSyncUp: SyncUp;/' "$WORK/mut_ambig_edit/SchemaAndWorld.stebe"
sed -i '' 's/Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp));/Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp)); Button(SyncCopy.editLabel, action: openEditSyncUp(store.firstSyncUp));/' "$WORK/mut_ambig_edit/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_ambig_edit" --out "$WORK/mut_ambig_edit_out" --no-render > "$WORK/mut_ambig_edit.txt" 2>&1
MUT14_RC=$?
set -e
if [ "$MUT14_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject two simultaneously live Edit buttons passing different records" >&2
    exit 1
fi
grep -q "ambiguous live controls" "$WORK/mut_ambig_edit.txt"

mkdir -p "$WORK/mut_shadow_done"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_shadow_done/"
sed -i '' 's/Button(SyncCopy.doneLabel, action: onSave(edited), dismiss);/when(let edited = Optional(draft)) { Button(SyncCopy.doneLabel, action: onSave(edited), dismiss); }/' "$WORK/mut_shadow_done/SyncUpFormSheet.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_shadow_done" --out "$WORK/mut_shadow_done_out" --no-render > "$WORK/mut_shadow_done.txt" 2>&1
MUT15_RC=$?
set -e
if [ "$MUT15_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject Done saving shadowed let edited = Optional(draft)" >&2
    exit 1
fi
grep -q "Precondition failed" "$WORK/mut_shadow_done.txt"

mkdir -p "$WORK/mut_filter_prod"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_filter_prod/"
sed -i '' 's/public func syncUp(id:/public var nonProdSyncUps: [SyncUp] { syncUps.filter { $0.id != "prod" } }\n    public func syncUp(id:/' "$WORK/mut_filter_prod/SyncUpsStore.swift"
sed -i '' 's/query syncUps: \[SyncUp\];/query syncUps: [SyncUp];\n    query nonProdSyncUps: [SyncUp];/' "$WORK/mut_filter_prod/SchemaAndWorld.stebe"
sed -i '' 's/ForEach(store.syncUps)/ForEach(store.nonProdSyncUps)/' "$WORK/mut_filter_prod/SyncUpsFlow.stebe"
sed -i '' 's/tap openDetail("eng");/tap openDetail("prod");/' "$WORK/mut_filter_prod/SyncUpsApp.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_filter_prod" --out "$WORK/mut_filter_prod_out" --no-render > "$WORK/mut_filter_prod.txt" 2>&1
MUT16_RC=$?
set -e
if [ "$MUT16_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject selecting filtered-out record 'prod' instead of silently falling back to Design" >&2
    exit 1
fi
grep -q "no enabled control matched 'openDetail' (record 'prod')" "$WORK/mut_filter_prod.txt"

# Astra Round-8 checks: reusable Edit component (correct + broken + dual-invocation) & Edit/Revise runtime control identity
mkdir -p "$WORK/mut_comp_edit_ok"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_comp_edit_ok/"
cat >> "$WORK/mut_comp_edit_ok/SyncUpDetailScreen.stebe" <<'EOF'

export component DetailEditAction(syncUp: SyncUp, onEdit: effect(SyncUp)) requires {
    slot editTrigger;
} {
    slot editTrigger {
        Button(SyncCopy.editLabel, action: onEdit(syncUp));
    }
}
EOF
sed -i '' 's/Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp));/DetailEditAction(syncUp: syncUp, onEdit: openEditSyncUp);/' "$WORK/mut_comp_edit_ok/SyncUpsFlow.stebe"
"$WORK/stebe" build "$WORK/mut_comp_edit_ok" --out "$WORK/mut_comp_edit_ok_out" --no-render > "$WORK/mut_comp_edit_ok.txt" 2>&1
python3 - "$WORK/mut_comp_edit_ok_out/application_screen_graph.json" <<'PY'
import json, sys
g = json.load(open(sys.argv[1]))
by_id = {j["journeyId"]: j["steps"] for j in g.get("journeys", [])}
e_step1 = by_id["editSecondSyncUpCancelAndSave"][1]
assert e_step1["controlId"] == "SyncUpDetailScreen.DetailEditAction.component.Button.onEdit.1", f"Expected rendered leaf component button ID, got: {e_step1}"
edit = by_id["editSecondSyncUpCancelAndSave"]
assert edit[3]["actionName"] == "dismiss" and '"Engineering"' in edit[3]["verifiedConditions"][0]
assert edit[6]["actionName"] == "onSave" and '"Platform"' in edit[6]["verifiedConditions"][0]
assert not edit[7]["verifiedConditions"]
PY

mkdir -p "$WORK/mut_comp_disabled_branch"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_comp_disabled_branch/"
cat >> "$WORK/mut_comp_disabled_branch/SyncUpDetailScreen.stebe" <<'EOF'

export component DetailEditAction(syncUp: SyncUp, onEdit: effect(SyncUp)) requires {
    slot editTrigger;
} {
    slot editTrigger {
        when(syncUp.attendees.count < 3) {
            Button(SyncCopy.editLabel, action: onEdit(syncUp)).disabled(syncUp.attendees.count < 3);
        } else {
            Button(SyncCopy.editLabel, action: onEdit(syncUp));
        }
    }
}
EOF
sed -i '' 's/Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp));/DetailEditAction(syncUp: syncUp, onEdit: openEditSyncUp);/' "$WORK/mut_comp_disabled_branch/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_comp_disabled_branch" --out "$WORK/mut_comp_disabled_branch_out" --no-render > "$WORK/mut_comp_disabled_branch.txt" 2>&1
MUT18_RC=$?
set -e
if [ "$MUT18_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject disabled small-team Edit branch inside reusable component DetailEditAction" >&2
    exit 1
fi
grep -Eq "E_CONTROL_DISABLED|Precondition failed" "$WORK/mut_comp_disabled_branch.txt"

mkdir -p "$WORK/mut_comp_shadow_rec"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_comp_shadow_rec/"
sed -i '' 's/public func syncUp(id:/public var firstSyncUp: SyncUp { syncUps[0] }\n    public func syncUp(id:/' "$WORK/mut_comp_shadow_rec/SyncUpsStore.swift"
sed -i '' 's/query syncUps: \[SyncUp\];/query syncUps: [SyncUp];\n    query firstSyncUp: SyncUp;/' "$WORK/mut_comp_shadow_rec/SchemaAndWorld.stebe"
cat >> "$WORK/mut_comp_shadow_rec/SyncUpDetailScreen.stebe" <<'EOF'

export component DetailEditAction(syncUp: SyncUp, fallback: SyncUp, onEdit: effect(SyncUp)) requires {
    slot editTrigger;
} {
    slot editTrigger {
        when(let syncUp = Optional(fallback)) {
            Button(SyncCopy.editLabel, action: onEdit(syncUp));
        }
    }
}
EOF
sed -i '' 's/Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp));/DetailEditAction(syncUp: syncUp, fallback: store.firstSyncUp, onEdit: openEditSyncUp);/' "$WORK/mut_comp_shadow_rec/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_comp_shadow_rec" --out "$WORK/mut_comp_shadow_rec_out" --no-render > "$WORK/mut_comp_shadow_rec.txt" 2>&1
MUT19_RC=$?
set -e
if [ "$MUT19_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject shadowed record when(let syncUp = Optional(fallback)) inside reusable component DetailEditAction" >&2
    exit 1
fi
grep -q "Precondition failed" "$WORK/mut_comp_shadow_rec.txt"

mkdir -p "$WORK/mut_comp_edit_bad"
cp -R "$WORK/mut_comp_edit_ok"/. "$WORK/mut_comp_edit_bad/"
sed -i '' 's/public func syncUp(id:/public var firstSyncUp: SyncUp { syncUps[0] }\n    public func syncUp(id:/' "$WORK/mut_comp_edit_bad/SyncUpsStore.swift"
sed -i '' 's/query syncUps: \[SyncUp\];/query syncUps: [SyncUp];\n    query firstSyncUp: SyncUp;/' "$WORK/mut_comp_edit_bad/SchemaAndWorld.stebe"
sed -i '' 's/DetailEditAction(syncUp: syncUp, onEdit: openEditSyncUp);/when(syncUp.meetings.count > 0) { DetailEditAction(syncUp: syncUp, onEdit: openEditSyncUp); } else { DetailEditAction(syncUp: store.firstSyncUp, onEdit: openEditSyncUp); }/' "$WORK/mut_comp_edit_bad/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_comp_edit_bad" --out "$WORK/mut_comp_edit_bad_out" --no-render > "$WORK/mut_comp_edit_bad.txt" 2>&1
MUT17_RC=$?
set -e
if [ "$MUT17_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject dual-invocation DetailEditAction passing store.firstSyncUp on Engineering" >&2
    exit 1
fi
grep -q "Precondition failed" "$WORK/mut_comp_edit_bad.txt"

mkdir -p "$WORK/mut_edit_revise_id"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_edit_revise_id/"
sed -i '' 's/editLabel = "Edit";/editLabel = "Edit";\n    reviseLabel = "Revise";/' "$WORK/mut_edit_revise_id/CopyDeck.stebe"
sed -i '' 's/Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp));/when(syncUp.meetings.count > 0) { Button(SyncCopy.editLabel, action: openEditSyncUp(syncUp)); } else { Button(SyncCopy.reviseLabel, action: openEditSyncUp(syncUp)); }/' "$WORK/mut_edit_revise_id/SyncUpsFlow.stebe"
"$WORK/stebe" build "$WORK/mut_edit_revise_id" --out "$WORK/mut_edit_revise_id_out" --no-render > "$WORK/mut_edit_revise_id.txt" 2>&1
python3 - "$WORK/mut_edit_revise_id_out/application_screen_graph.json" <<'PY'
import json, sys
g = json.load(open(sys.argv[1]))
by_id = {j["journeyId"]: j["steps"] for j in g.get("journeys", [])}
d_step = by_id["editFromListAndDetail"][3]
e_step1 = by_id["editSecondSyncUpCancelAndSave"][1]
e_step4 = by_id["editSecondSyncUpCancelAndSave"][4]
assert d_step["humanLabel"] == "Edit" and d_step["controlId"].endswith(".1"), f"Design step mismatch: {d_step}"
assert e_step1["humanLabel"] == "Revise" and e_step1["controlId"].endswith(".2"), f"Eng step1 mismatch: {e_step1}"
assert e_step4["humanLabel"] == "Revise" and e_step4["controlId"].endswith(".2"), f"Eng step4 mismatch: {e_step4}"
PY

# Astra Round-10 checks: honest runtime-derived captions (cleared title -> Untitled, rejected duplicate -> Engineering) & reusable bound field with local Bool
mkdir -p "$WORK/mut_clear_title"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_clear_title/"
sed -i '' 's/edit title = "Platform";/edit title = "";/g; s/store.syncUp(id: "eng")?.title == "Platform"/store.syncUp(id: "eng")?.title == ""/' "$WORK/mut_clear_title/SyncUpsApp.stebe"
"$WORK/stebe" build "$WORK/mut_clear_title" --out "$WORK/mut_clear_title_out" --no-render > "$WORK/mut_clear_title.txt" 2>&1
python3 - "$WORK/mut_clear_title_out/application_screen_graph.json" <<'PY'
import json, sys
g = json.load(open(sys.argv[1]))
by_id = {j["journeyId"]: j["steps"] for j in g.get("journeys", [])}
s6 = by_id["editSecondSyncUpCancelAndSave"][6]
assert s6["stateSummary"] == "Untitled", f"Expected runtime nav title Untitled after clearing title, got: {s6}"
PY

mkdir -p "$WORK/mut_dup_reject"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_dup_reject/"
sed -i '' 's/syncUps\[idx\] = cleaned/if !syncUps.contains(where: { $0.id != cleaned.id \&\& $0.title == cleaned.title }) { syncUps[idx] = cleaned }/' "$WORK/mut_dup_reject/SyncUpsStore.swift"
sed -i '' 's/edit title = "Platform";/edit title = "Design";/g; s/store.syncUp(id: "eng")?.title == "Platform"/store.syncUp(id: "eng")?.title == "Engineering"/' "$WORK/mut_dup_reject/SyncUpsApp.stebe"
"$WORK/stebe" build "$WORK/mut_dup_reject" --out "$WORK/mut_dup_reject_out" --no-render > "$WORK/mut_dup_reject.txt" 2>&1
python3 - "$WORK/mut_dup_reject_out/application_screen_graph.json" <<'PY'
import json, sys
g = json.load(open(sys.argv[1]))
by_id = {j["journeyId"]: j["steps"] for j in g.get("journeys", [])}
s6 = by_id["editSecondSyncUpCancelAndSave"][6]
assert s6["stateSummary"] == "Engineering", f"Expected runtime nav title Engineering when duplicate rejected, got: {s6}"
PY

mkdir -p "$WORK/mut_bound_field_local"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_bound_field_local/"
cat >> "$WORK/mut_bound_field_local/SyncUpFormControls.stebe" <<'EOF'

export component GuardedTitleField(title: binding(String), placeholder: LocalizedStringResource) requires {
    slot input;
} {
    local canEdit: Bool = false;
    slot input {
        when(canEdit) {
            TextField(placeholder, text: $title);
        }
    }
}
EOF
sed -i '' 's/TextField(SyncCopy.titlePlaceholder, text: \$edited.title)\.focused(\$focusedField, equals: \.title);/GuardedTitleField(title: $edited.title, placeholder: SyncCopy.titlePlaceholder);/' "$WORK/mut_bound_field_local/SyncUpFormSheet.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_bound_field_local" --out "$WORK/mut_bound_field_local_out" --no-render > "$WORK/mut_bound_field_local.txt" 2>&1
MUT20_RC=$?
set -e
if [ "$MUT20_RC" -eq 0 ]; then
    echo "FAIL: expected build to reject editing GuardedTitleField whose local canEdit is false" >&2
    exit 1
fi
grep -q "Precondition failed" "$WORK/mut_bound_field_local.txt"

# Astra Gate 2 checks: capability-derived Info.plist, session deletion rejected by check & compare,
# alert push cycle rejected by E_NAV_CYCLE, accurate pop/alert graph transitions
grep -q "NSSpeechRecognitionUsageDescription" "$WORK/gen_syncups/SyncUps.app/Info.plist"
grep -q "NSMicrophoneUsageDescription" "$WORK/gen_syncups/SyncUps.app/Info.plist"

mkdir -p "$WORK/mut_drop_session"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_drop_session/"
sed -i '' '/session recordingSession/d' "$WORK/mut_drop_session/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" check "$WORK/mut_drop_session" > "$WORK/mut_drop_session_check.txt" 2>&1
MUT_SES_CHK=$?
set -e
if [ "$MUT_SES_CHK" -eq 0 ] || ! grep -q "E_JOURNEY_SESSION" "$WORK/mut_drop_session_check.txt"; then
    echo "FAIL: expected check to reject deleted recordingSession (E_JOURNEY_SESSION)" >&2
    exit 1
fi
sed -i '' '/journey autoFinishRecording/,/}/d' "$WORK/mut_drop_session/SyncUpsApp.stebe"
set +e
"$WORK/stebe" compare "$ROOT/examples/syncups" "$WORK/mut_drop_session" > "$WORK/mut_drop_session_cmp.txt" 2>&1
MUT_SES_CMP=$?
set -e
if [ "$MUT_SES_CMP" -ne 3 ] || ! grep -q "changed/removed session" "$WORK/mut_drop_session_cmp.txt"; then
    echo "FAIL: expected compare to exit 3 on deleted recordingSession (got $MUT_SES_CMP)" >&2
    exit 1
fi

mkdir -p "$WORK/mut_alert_cycle"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_alert_cycle/"
sed -i '' '/alert speechRestricted/,/}/ s/push recording(syncUpId);/push detail(syncUpId);/' "$WORK/mut_alert_cycle/SyncUpsFlow.stebe"
set +e
"$WORK/stebe" check "$WORK/mut_alert_cycle" > "$WORK/mut_alert_cycle.txt" 2>&1
MUT_CYC_RC=$?
set -e
if [ "$MUT_CYC_RC" -eq 0 ] || ! grep -q "E_NAV_CYCLE" "$WORK/mut_alert_cycle.txt"; then
    echo "FAIL: expected check to reject alert push cycle onto detail (E_NAV_CYCLE)" >&2
    exit 1
fi

mkdir -p "$WORK/mut_session_outcome"
cp -R "$ROOT/examples/syncups"/. "$WORK/mut_session_outcome/"
sed -i '' 's/run recordingSession(completeRecording);/run recordingSession(reportSpeechFailure);/' "$WORK/mut_session_outcome/SyncUpsApp.stebe"
sed -i '' '/meetings.count == 2/d' "$WORK/mut_session_outcome/SyncUpsApp.stebe"
sed -i '' '/meetings.first?.transcript/d' "$WORK/mut_session_outcome/SyncUpsApp.stebe"
set +e
"$WORK/stebe" build "$WORK/mut_session_outcome" --out "$WORK/mut_session_outcome_out" --no-render > "$WORK/mut_session_outcome.txt" 2>&1
MUT_SES_OUT_RC=$?
set -e
if [ "$MUT_SES_OUT_RC" -eq 0 ] || ! grep -q "expected outcome 'reportSpeechFailure'" "$WORK/mut_session_outcome.txt"; then
    echo "FAIL: expected build to reject session journey expecting reportSpeechFailure when stream succeeds (got $MUT_SES_OUT_RC)" >&2
    exit 1
fi

python3 - "$WORK/gen_syncups/application_screen_graph.json" <<'PY'
import json, sys
g = json.load(open(sys.argv[1]))
edges = g.get("transitionEdges", [])
comp = [e for e in edges if e.get("actionName") == "completeRecording"]
assert comp and all(e.get("targetScreenSiteId") == "SyncUpsMainFlow.detail" for e in comp), f"completeRecording must target detail: {comp}"
alert_push = [e for e in edges if e.get("sourceScreenSiteId") == "SyncUpsMainFlow.alert.speechDenied" and e.get("targetScreenSiteId") == "SyncUpsMainFlow.recording"]
assert alert_push, "missing alert speechDenied -> recording edge"
alert_pop = [e for e in edges if e.get("sourceScreenSiteId") == "SyncUpsMainFlow.alert.endMeeting" and e.get("targetScreenSiteId") == "SyncUpsMainFlow.detail"]
assert alert_pop, "missing alert endMeeting -> detail pop edge"
by_id = {j["journeyId"]: j for j in g.get("journeys", [])}
af = by_id["autoFinishRecording"]
assert af.get("startRenderedPngPath"), f"autoFinishRecording missing startRenderedPngPath: {af}"
assert all(s.get("renderedPngPath") for s in af.get("steps", [])), f"autoFinishRecording missing step PNGs: {af}"
PY
echo "PASS: Astra executable-binding, reusable-component, honest-caption, local-bound-field & Gate 2 checks verified"

echo "=== Verify that failure preserves the previous app and browser bundle ==="
mkdir "$WORK/publish"
cp -R "$WORK/gen_syncups/." "$WORK/publish/"
if "$WORK/stebe" build "$WORK/needs_mismatch_syncups" --out "$WORK/publish" > "$WORK/failure.txt" 2>&1; then
    echo "Expected the missing dependency to prevent publication" >&2
    exit 1
fi
grep -q E_STORE_NEEDS_MISMATCH "$WORK/failure.txt"
diff -qr "$WORK/gen_syncups" "$WORK/publish"

echo "=== 9. Decode compiled graphs with Protobuf schema ==="
test -s "$WORK/gen_syncups/app_graph.pb"
"${PROTOC:-protoc}" -I "$ROOT/proto" --decode=stebe.lang.v1.CompiledApplicationGraph \
    stebe_lang_graph.proto < "$WORK/gen_syncups/app_graph.pb" > "$WORK/syncups_graph.txt"
grep -q "resolved_steps {" "$WORK/syncups_graph.txt"
grep -q "control_id:" "$WORK/syncups_graph.txt"
grep -q "guard_expr:" "$WORK/syncups_graph.txt"
grep -q "record_binding:" "$WORK/syncups_graph.txt"
grep -q "start_screen_site_id:" "$WORK/syncups_graph.txt"
grep -q "display_title:" "$WORK/syncups_graph.txt"
grep -q "expected_text_count:" "$WORK/syncups_graph.txt"
grep -q "expected_components:" "$WORK/syncups_graph.txt"
grep -q 'state_summary: "Next Speaker"' "$WORK/syncups_graph.txt"
python3 - "$WORK/gen_syncups/application_screen_graph.json" <<'PY'
import json, sys
g = json.load(open(sys.argv[1]))
by_id = {j["journeyId"]: j["steps"] for j in g.get("journeys", [])}
steps = by_id["editSecondSyncUpCancelAndSave"]
assert steps[0]["stateSummary"] == "Engineering", steps[0]
assert steps[3]["stateSummary"] == "Engineering", steps[3]
assert steps[6]["stateSummary"] == "Platform", steps[6]
PY
grep -q "journey.editSecondSyncUpCancelAndSave.step_0" "$WORK/gen_syncups/StebeStoryboardHost.swift"
grep -q "journey.editSecondSyncUpCancelAndSave.step_7" "$WORK/gen_syncups/StebeStoryboardHost.swift"
grep -q "journey.lastSpeakerSaveOnlyAlert.step_6" "$WORK/gen_syncups/StebeStoryboardHost.swift"
test -s "$WORK/gen_reminders/app_graph.pb"
"${PROTOC:-protoc}" -I "$ROOT/proto" --decode=stebe.lang.v1.CompiledApplicationGraph \
    stebe_lang_graph.proto < "$WORK/gen_reminders/app_graph.pb" > /dev/null
test -s "$WORK/gen_flighty/app_graph.pb"
"${PROTOC:-protoc}" -I "$ROOT/proto" --decode=stebe.lang.v1.CompiledApplicationGraph \
    stebe_lang_graph.proto < "$WORK/gen_flighty/app_graph.pb" > /dev/null
echo "ALL CHECKS PASSED."
