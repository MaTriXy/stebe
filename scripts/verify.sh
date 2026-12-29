#!/usr/bin/env bash
# Single honest verification entrypoint proving the Stebe core operating path end to end.
# Generated Swift + real domain stores + adapters compile in ONE swiftc module and execute.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BLOOD="${BLOOD:-$ROOT/scripts/blood.sh}"
cd "$ROOT"

echo "=== 1. Blood 0.0.26 workspace: check, lint (lexicon: true, allow: []), test, repo-check ==="
"$BLOOD" check --all-errors
"$BLOOD" lint
"$BLOOD" test
"$BLOOD" run stebe.repo_check.main

echo "=== 2. Build release stebe CLI ==="
WORK="$(mktemp -d "${TMPDIR:-/tmp}/stebe-verify.XXXXXX")"
SERVER_PID=""
cleanup() {
    if [ -n "$SERVER_PID" ] && kill -0 "$SERVER_PID" 2>/dev/null; then
        kill "$SERVER_PID" 2>/dev/null || true
        wait "$SERVER_PID" 2>/dev/null || true
    fi
    if [ -d "$WORK" ]; then
        rm -r "$WORK"
    fi
}
trap cleanup EXIT

"$BLOOD" build --release stebe.driver.main -o "$WORK/stebe"

echo "=== 3. Verify all 4 public apps compile in ONE iOS 27 Simulator swiftc module with real stores ==="
for ex in examples/field_tasks examples/syncups examples/apple_reminders examples/flighty; do
    "$WORK/stebe" fmt --check "$ex"
    "$WORK/stebe" check "$ex"
    OUT="$WORK/out_$(basename "$ex")"
    "$WORK/stebe" build "$ex" --out "$OUT" --typecheck
    test -s "$OUT/ProtoModels.swift"
    test -s "$OUT/StebeSampleData.swift"
    test -s "$OUT/copy_catalog.json"
done

echo "=== 4. Verify SwiftUI expressiveness (Shape, Canvas, GeometryReader, TimelineView, ButtonStyle, ViewModifier, ternary, switch default, @FocusState, .glassEffect, .onDelete, DragGesture.updating, ToolbarItem, tabs) ==="
EXPR_DIR="$WORK/expr_app"
mkdir -p "$EXPR_DIR"
cat > "$EXPR_DIR/items.proto" <<'PROTO'
syntax = "proto3";
package expr.v1;
message DemoRow {
  string id = 1;
  string title = 2;
}
PROTO
cat > "$EXPR_DIR/Expressive.stebe" <<'STEBE'
module Expressive;

import proto "items.proto";

/// Design system for expressiveness check.
export designsystem ExpressiveDesign {
    color accent #1B4F9C #8FB8FF;
    color ink #14181F #F2F4F8;
    surface canvas #FFFFFF #121212;
    type screenTitle title2;
    type rowTitle body;
    space s 8;
    space m 16;
    radius card 12;
    stroke line 2;
    hitTarget tap 44;
    motion snap spring(response: 0.25, damping: 0.85) reduced: dissolve(100ms);
    icon star "star.fill";
}

/// Copy deck.
export copydeck ExpressiveCopy {
    tabHome = "Home";
    tabDraw = "Draw";
    heading = "Expressive SwiftUI";
    active = "Active";
    idle = "Idle";
    fallbackText = "None";
    toggleAction = "Toggle";
    prompt = "Filter";
    cancelAction = "Cancel";
    doneAction = "Done";
}

/// Real custom Shape with path(in:).
export struct WaveArcShape: Shape {
    let progress: Double
    func path(in rect: CGRect) -> Path {
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX * progress, y: rect.midY))
        }
    }
}

/// Custom ButtonStyle using configuration.label.
export struct PillButtonStyle: ButtonStyle {
    var body: some View {
        configuration.label
        .padding(ExpressiveDesign.s)
        .background(ExpressiveDesign.accent)
        .clipShape(Capsule())
    }
}

/// Custom ViewModifier using content.
export struct CardSurfaceModifier: ViewModifier {
    var body: some View {
        content
        .padding(ExpressiveDesign.m)
        .background(ExpressiveDesign.canvas)
        .clipShape(RoundedRectangle(cornerRadius: ExpressiveDesign.card))
    }
}

/// View exercising broad native SwiftUI expressiveness without escape hatches.
export struct ExpressiveCanvasView: View {
    let maybeNote: String?
    let step: Int
    let on: Bool
    let rows: [DemoRow]
    let anchorDate: Date
    @Binding var query: String
    @State private var isHighlighted: Bool = false
    @GestureState private var dragOffset: CGFloat = 0.0
    @FocusState private var isFocused: Bool
    @Namespace private var heroNamespace
    @Environment(\.colorScheme) private var colorScheme
    emits {
        CloseView;
        CancelView;
    }
    func scaledOpacity(_ flag: Bool) -> Double {
        flag ? 1.0 : 0.6
    }
    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: ExpressiveDesign.m) {
                Text(isHighlighted ? ExpressiveCopy.active : ExpressiveCopy.idle)
                .bold()
                .opacity(on ? 1.0 : 0.5)
                .matchedGeometryEffect(id: step, in: heroNamespace)
                .animation(ExpressiveDesign.snap, value: isHighlighted)
                if let note = maybeNote {
                    Text(note)
                    .glassEffect()
                } else {
                    Text(ExpressiveCopy.fallbackText)
                }
                switch step {
                case 0:
                    Text(ExpressiveCopy.idle)
                default:
                    Text(ExpressiveCopy.active)
                }
                TextField(ExpressiveCopy.prompt, text: $query, purpose: .shortTitle)
                .focused($isFocused)
                Button(ExpressiveCopy.toggleAction) {
                    isHighlighted.toggle()
                }
                .buttonStyle(PillButtonStyle())
                WaveArcShape(progress: 0.75)
                .stroke(ExpressiveDesign.accent, lineWidth: ExpressiveDesign.line)
                .offset(y: dragOffset)
                .gesture(DragGesture().updating($dragOffset) { value, state, _ in state = value.translation.height }.onEnded { _ in })
                Canvas { context, size in
                    let rect = CGRect(x: 0.0, y: 0.0, width: size.width, height: size.height)
                    context.stroke(Path(rect), with: .color(.blue), lineWidth: 2.0)
                }
                TimelineView(.periodic(from: anchorDate, by: 1.0)) { context in
                    Text(String(Int(proxy.size.width + context.date.timeIntervalSince1970)))
                }
                List {
                    ForEach(rows, id: \.id) { row in
                        Text(row.title)
                    }
                }
            }
            .modifier(CardSurfaceModifier())
        }
        .padding(ExpressiveDesign.m)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(ExpressiveCopy.cancelAction, emit: CancelView)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(ExpressiveCopy.doneAction, emit: CloseView)
            }
        }
    }
}

/// Tab child flow.
export screenflow HomeTabFlow() {
    local query: String;
    initial state ready;
    at ready {
        show ExpressiveCanvasView(maybeNote: nil, step: 0, on: true, rows: [], anchorDate: Date(timeIntervalSince1970: 0), query: $query) {
            CloseView -> return;
            CancelView -> return;
        }
    }
}

/// Root tabbed flow.
export screenflow ExpressiveTabsRootFlow() {
    tabs {
        Home(title: ExpressiveCopy.tabHome, icon: ExpressiveDesign.star) -> HomeTabFlow();
        Draw(title: ExpressiveCopy.tabDraw, icon: ExpressiveDesign.star) -> HomeTabFlow();
    }
}
STEBE
"$WORK/stebe" check "$EXPR_DIR"
"$WORK/stebe" build "$EXPR_DIR" --out "$WORK/out_expr" --typecheck
grep -q "public struct WaveArcShape: Shape" "$WORK/out_expr/Expressive.swift"
grep -q "public struct PillButtonStyle: ButtonStyle" "$WORK/out_expr/Expressive.swift"
grep -q "public struct CardSurfaceModifier: ViewModifier" "$WORK/out_expr/Expressive.swift"
grep -q "if let note = maybeNote" "$WORK/out_expr/Expressive.swift"
grep -q "TabView(selection:" "$WORK/out_expr/Expressive.swift"
grep -q "@GestureState private var dragOffset" "$WORK/out_expr/Expressive.swift"
grep -q "@FocusState private var isFocused" "$WORK/out_expr/Expressive.swift"
grep -q ".glassEffect()" "$WORK/out_expr/Expressive.swift"
echo "ok: full SwiftUI expressiveness suite compiled & iOS-typechecked"

echo "=== 5. Full single-command stebe build (unmodified .app + Info.plist + Light+Dark PNGs + hard optical redline + motion audit + canvas_graph.json) & E2E binaries ==="
"$WORK/stebe" build examples/syncups --out "$WORK/app_syncups"
test -x "$WORK/app_syncups/SyncUpsApplication.app/SyncUpsApplication"
grep -q "NSSpeechRecognitionUsageDescription" "$WORK/app_syncups/SyncUpsApplication.app/Info.plist"
grep -q "NSMicrophoneUsageDescription" "$WORK/app_syncups/SyncUpsApplication.app/Info.plist"
test -s "$WORK/app_syncups/canvas_graph.json"
test -s "$WORK/app_syncups/layout_audit.json"
test -s "$WORK/app_syncups/motion_audit.json"
python3 - "$WORK/app_syncups" <<'PY'
import glob, json, os, sys
out = sys.argv[1]
pngs = glob.glob(os.path.join(out, "renders", "*.reference.png"))
assert len(pngs) >= 30, f"expected >= 30 Light+Dark rendered PNGs, got {len(pngs)}"
audit = json.load(open(os.path.join(out, "layout_audit.json")))
assert audit["error_count"] == 0, f"optical redline reported errors: {audit}"
assert audit["warning_count"] == 0, f"optical redline reported warnings: {audit}"
incomplete = [s["screen_site_id"] for s in audit.get("screens", []) if s.get("coverage_status") != "MEASUREMENT_COVERAGE_STATUS_COMPLETE"]
assert not incomplete, f"optical redline reported incomplete screens: {incomplete}"
motion = json.load(open(os.path.join(out, "motion_audit.json")))
assert motion["total_motion_tokens"] >= 1 and motion["missing_reduced_count"] == 0, f"motion audit failed: {motion}"
graph = json.load(open(os.path.join(out, "canvas_graph.json")))
assert len(graph["screenSites"]) >= 15 and len(graph["transitionEdges"]) >= 50, f"expected rich transition edges, got {len(graph['transitionEdges'])}"
print(f"ok: SyncUps full build produced signed .app + Info.plist, {len(pngs)} Light+Dark PNGs (all complete, 0 errors, 0 warnings), motion audit ok, and {len(graph['transitionEdges'])} canvas edges")
PY

"$WORK/stebe" build examples/apple_reminders --out "$WORK/app_reminders"
test -x "$WORK/app_reminders/RemindersApplication.app/RemindersApplication"
test -s "$WORK/app_reminders/canvas_graph.json"
test -s "$WORK/app_reminders/layout_audit.json"
test -s "$WORK/app_reminders/motion_audit.json"
python3 - "$WORK/app_reminders" <<'PY'
import glob, json, os, sys
out = sys.argv[1]
pngs = glob.glob(os.path.join(out, "renders", "*.reference.png"))
assert len(pngs) >= 34, f"expected >= 34 Light+Dark rendered PNGs for Reminders, got {len(pngs)}"
audit = json.load(open(os.path.join(out, "layout_audit.json")))
assert audit["error_count"] == 0, f"Reminders optical redline reported errors: {audit}"
assert audit["warning_count"] == 0, f"Reminders optical redline reported warnings: {audit}"
incomplete = [s["screen_site_id"] for s in audit.get("screens", []) if s.get("coverage_status") != "MEASUREMENT_COVERAGE_STATUS_COMPLETE"]
assert not incomplete, f"Reminders optical redline reported incomplete screens: {incomplete}"
motion = json.load(open(os.path.join(out, "motion_audit.json")))
assert motion["total_motion_tokens"] >= 2 and motion["missing_reduced_count"] == 0, f"Reminders motion audit failed: {motion}"
graph = json.load(open(os.path.join(out, "canvas_graph.json")))
reusable_records = graph.get("reusableComponents", [])
assert all(isinstance(r, dict) and "componentName" in r and isinstance(r.get("usedInScreenSiteIds"), list) for r in reusable_records), f"reusableComponents must be objects for canvas/js/inspection.js, got {reusable_records}"
reusable = {r["componentName"] for r in reusable_records}
for comp in ("ReminderSmartListTileView", "ReminderCustomListRowView", "ReminderRowView"):
    assert comp in reusable, f"Expected reusable component {comp} in canvas_graph.json, got {sorted(reusable)}"
assert len(graph["screenSites"]) >= 16 and len(graph["transitionEdges"]) >= 40, f"expected rich Reminders graph, got {len(graph['screenSites'])} sites / {len(graph['transitionEdges'])} edges"
print(f"ok: Reminders full build produced signed .app, {len(pngs)} Light+Dark PNGs (all complete, 0 errors, 0 warnings), {len(reusable)} reusable components, motion audit ok, and {len(graph['transitionEdges'])} canvas edges")
PY

xcrun swiftc -swift-version 6 -warnings-as-errors -D STEBE_LIBRARY_TARGET -parse-as-library \
    "$WORK/out_syncups"/*.swift \
    examples/syncups/SyncUpsStore.swift \
    examples/syncups/SyncUpsAdapters.swift \
    examples/syncups/SyncUpsEndToEndTest.swift \
    -o "$WORK/syncups_e2e"
"$WORK/syncups_e2e"

echo "=== 6. Compile & EXECUTE root-driven Apple Reminders end-to-end binary (ONE swiftc invocation) ==="
xcrun swiftc -swift-version 6 -warnings-as-errors -D STEBE_LIBRARY_TARGET -parse-as-library \
    "$WORK/out_apple_reminders"/*.swift \
    examples/apple_reminders/RemindersStore.swift \
    examples/apple_reminders/RemindersAdapters.swift \
    examples/apple_reminders/RemindersEndToEndTest.swift \
    -o "$WORK/reminders_e2e"
"$WORK/reminders_e2e"

echo "=== 7. Planted-bug negative mutation gates (37 fail-closed checks + build parity) ==="
python3 - "$WORK/stebe" "$WORK" <<'PY'
import json, os, shutil, subprocess, sys

stebe, work = sys.argv[1], sys.argv[2]

def run_check_expect(name, src_dir, mutate_fn, expected_code, also_check_build=False):
    mut_dir = os.path.join(work, f"mut_{name}")
    shutil.copytree(src_dir, mut_dir)
    mutate_fn(mut_dir)
    p = subprocess.run([stebe, "check", "--json", mut_dir], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    assert p.returncode != 0, f"Mutation '{name}' unexpectedly passed stebe check!"
    data = json.loads(p.stdout)
    codes = [d["code"] for d in data["diagnostics"]]
    assert expected_code in codes, f"Mutation '{name}' expected {expected_code}, got {codes}"
    if also_check_build:
        bp = subprocess.run([stebe, "build", mut_dir, "--out", os.path.join(work, f"mut_out_{name}")], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        assert bp.returncode != 0, f"Mutation '{name}' passed stebe build despite failing stebe check!"
    print(f"ok: mutation '{name}' caught with {expected_code}")

def replace_in(d, fname, old, new):
    p = os.path.join(d, fname)
    txt = open(p).read()
    assert old in txt, f"Target {old!r} not found in {fname}"
    open(p, "w").write(txt.replace(old, new, 1))

def replace_all(d, fname, pairs):
    p = os.path.join(d, fname)
    txt = open(p).read()
    for old, new in pairs:
        assert old in txt, f"Target {old!r} not found in {fname}"
        txt = txt.replace(old, new)
    open(p, "w").write(txt)

run_check_expect("missing_err_arm", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "Err(.storageFull) -> become saveFailed;", ""),
    "E_UNHANDLED_FAILURE")

run_check_expect("undischarged_draft_bare_return", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "CancelEdit -> discard draft, return;", "CancelEdit -> return;"),
    "E_DRAFT_NOT_DISCHARGED")

run_check_expect("undischarged_draft_err_return", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "Err(.storageFull) -> become saveFailed;", "Err(.storageFull) -> return;"),
    "E_DRAFT_NOT_DISCHARGED")

run_check_expect("unknown_view_in_show", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "show SyncUpsLoadingView()", "show NonexistentGhostView()"),
    "E_UNRESOLVED_SYMBOL")

run_check_expect("missing_show_args", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe",
        "show SyncUpsDetailView(syncUp: SyncUpsStore.syncUp(syncUpId: syncUpId), meetings: SyncUpsStore.meetings(syncUpId: syncUpId))",
        "show SyncUpsDetailView()"),
    "E_UNRESOLVED_SYMBOL")

run_check_expect("missing_modal_arg", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe",
        "present alert SyncUpsDeleteAlertFlow(syncUpId: syncUpId)",
        "present alert SyncUpsDeleteAlertFlow()"),
    "E_UNRESOLVED_SYMBOL")

run_check_expect("misspelt_arg_label", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe",
        "show SyncUpsListView(syncUps: SyncUpsStore.syncUps)",
        "show SyncUpsListView(syncUpz: SyncUpsStore.syncUpz)"),
    "E_UNRESOLVED_SYMBOL")

run_check_expect("misspelt_draft_field", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "draftTitle: $draft.title", "draftTitle: $draft.titel"),
    "E_UNRESOLVED_SYMBOL")

run_check_expect("unknown_err_target", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "Err(.storageFull) -> become saveFailed;", "Err(.storageFull) -> become nowhere;"),
    "E_UNKNOWN_STATE_TARGET")

run_check_expect("unknown_store_op", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "call SyncUpsStore.load()", "call SyncUpsStore.nonexistentOp()"),
    "E_UNRESOLVED_SYMBOL")

run_check_expect("guaranteed_action_noop_stay", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe",
        'AddSyncUp -> present sheet SyncUpEditorFlow(syncUpId: nil) {\n                cancel -> stay;\n            };',
        "AddSyncUp -> stay;"),
    "E_GUARANTEE_VIOLATED")

run_check_expect("guarantee_shows_nonexistent", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe",
        "at SyncUpsRootFlow.ready offers SyncUpsListView.AddSyncUp direct;",
        "at SyncUpsRootFlow.ready shows Nonexistent.thing;"),
    "E_GUARANTEE_VIOLATED")

run_check_expect("editor_initial_no_exit", "examples/syncups",
    lambda d: replace_all(d, "SyncUpsFlows.stebe", [
        ("CancelEdit -> discard draft, return;", "CancelEdit -> stay;"),
        ("DiscardEdits -> discard draft, return;", "DiscardEdits -> stay;"),
    ]),
    "E_DEADLOCK_STATE")

run_check_expect("heading_smaller_than_body", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsDesign.stebe", "type screenTitle title2 rank 3;", "type screenTitle caption2 rank 3;"),
    "E_TYPE_HIERARCHY")

run_check_expect("renamed_heading_smaller_than_body", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsDesign.stebe", "type screenTitle title2 rank 3;", "type bigLine caption2 rank 3;"),
    "E_TYPE_HIERARCHY")

run_check_expect("incomplete_palette", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsDesign.stebe",
        '    case teal fill #0D5E60 #66D7D9 ink #FFFFFF #101418 label "Teal";\n', ""),
    "E_INCOMPLETE_PALETTE")

run_check_expect("swiftui_escape_in_store", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsStore.swift", "import Foundation", "import Foundation\nimport SwiftUI"),
    "E_SWIFT_BOUNDARY", also_check_build=True)

run_check_expect("ambient_date_now_in_store", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsStore.swift", "catalog.syncUps", "let _ = Date.now\n        return catalog.syncUps"),
    "E_AMBIENT_SIDE_EFFECT", also_check_build=True)

run_check_expect("crammed_middle_dot_blocks_build", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsDesign.stebe", 'screenTitle = "Daily Sync-ups";', 'screenTitle = "Daily · Sync-ups";'),
    "E_METADATA_CRAMMING", also_check_build=True)

run_check_expect("unknown_proto_field", "examples/apple_reminders",
    lambda d: open(os.path.join(d, "default_reminders.textproto"), "a").write('\nitems { id: "bad-1" title: "Bad" bogus_field: 123 }\n'),
    "E_PROTO_CONTRACT")

run_check_expect("locked_copy_overwrite", "examples/syncups",
    lambda d: open(os.path.join(d, "stebe.copy.locks.json"), "w").write(json.dumps(
        [{"copyKey": "SyncUpCopy.screenTitle", "text": "Locked Human Heading", "file": "SyncUpsDesign.stebe", "lockedAtUnixMs": 1}]
    )),
    "E_LOCKED_COPY")

run_check_expect("stay_deadlock_trap", "examples/apple_reminders",
    lambda d: replace_in(d, "ReminderFlows.stebe", "DismissError -> become overview;", "DismissError -> stay;"),
    "E_DEADLOCK_STATE")

run_check_expect("raw_spacing_int_padding", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", ".padding(SyncUpDesign.m)", ".padding(13)"),
    "E_RAW_SPACING", also_check_build=True)

run_check_expect("raw_spacing_float_padding", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", ".padding(SyncUpDesign.m)", ".padding(13.5)"),
    "E_RAW_SPACING", also_check_build=True)

run_check_expect("ambiguous_list_row_buttons", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "Button(SyncUpCopy.removeAction, emit: RemoveAttendee(attendee.id))\n                        .buttonStyle(.borderless)",
        "Button(SyncUpCopy.addAttendeeAction, emit: AddAttendee)\n                        Button(SyncUpCopy.removeAction, emit: RemoveAttendee(attendee.id))"),
    "E_AMBIGUOUS_LIST_ROW_BUTTONS", also_check_build=True)

run_check_expect("unwired_view_event", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", "Button(SyncUpCopy.cancelAction, emit: CancelEdit)", ""),
    "E_UNWIRED_EVENT", also_check_build=True)

run_check_expect("raw_string_in_view_helper", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "guard startedEpochSeconds > 0 else { return elapsedSeconds }",
        'let _ = "Hardcoded"\n        guard startedEpochSeconds > 0 else { return elapsedSeconds }'),
    "E_RAW_COPY", also_check_build=True)

run_check_expect("dangling_sample_ref", "examples/syncups",
    lambda d: replace_in(d, "default_syncups.textproto", 'sync_up_id: "eng"', 'sync_up_id: "ghost-syncup"'),
    "E_DANGLING_SAMPLE_REF", also_check_build=True)

run_check_expect("unknown_appworld_provider", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsApp.stebe", "SyncUpsStore: LiveSyncUpsStore;", "SyncUpsStore: GhostSyncUpsStore;"),
    "E_UNRESOLVED_SYMBOL", also_check_build=True)

run_check_expect("silent_failure_stay", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "Err(.storageFull) -> become saveFailed;", "Err(.storageFull) -> stay;"),
    "E_SILENT_FAILURE", also_check_build=True)

run_check_expect("raw_dot_shorthand_font", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", ".font(SyncUpDesign.cardHeadline)", ".font(.caption2)"),
    "E_RAW_FONT", also_check_build=True)

run_check_expect("raw_color_constructor", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", ".foregroundStyle(SyncUpDesign.danger)", ".foregroundStyle(Color(red: 1.0, green: 0.0, blue: 0.0))"),
    "E_RAW_COLOR", also_check_build=True)

run_check_expect("constant_expr_disabled", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", "Button(SyncUpCopy.saveAction, emit: SaveSyncUp)", "Button(SyncUpCopy.saveAction, emit: SaveSyncUp)\n                .disabled(1 == 1)"),
    "E_DEAD_CONTROL", also_check_build=True)

run_check_expect("unreachable_state", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "    state loadError;", "    state loadError;\n    state ghostUnreachable;"),
    "E_UNREACHABLE_STATE", also_check_build=True)

run_check_expect("raw_font_system_size", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", ".font(SyncUpDesign.cardHeadline)", ".font(.system(size: 9))"),
    "E_RAW_FONT", also_check_build=True)

run_check_expect("disabled_true_save_button", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", "Button(SyncUpCopy.saveAction, emit: SaveSyncUp)", "Button(SyncUpCopy.saveAction, emit: SaveSyncUp)\n                .disabled(true)"),
    "E_DEAD_CONTROL", also_check_build=True)

run_check_expect("if_false_delete_button", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", "Button(SyncUpCopy.deleteAction, role: .destructive, emit: DeleteSyncUp)", "if false {\n                Button(SyncUpCopy.deleteAction, role: .destructive, emit: DeleteSyncUp)\n            }"),
    "E_DEAD_CONTROL", also_check_build=True)

run_check_expect("deleted_editor_title_field", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe", "TextField(SyncUpCopy.titlePrompt, text: $draftTitle, purpose: .shortTitle)", "EmptyView()"),
    "E_UNWIRED_BINDING", also_check_build=True)

run_check_expect("live_world_uses_preview_provider", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsApp.stebe", "Persistence: FilePersistence;", "Persistence: InMemoryPersistence;"),
    "E_LIVE_PROVIDER_CONFLICT", also_check_build=True)

run_check_expect("nominal_id_mismatch", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "OpenMeeting(meetingId) -> push SyncUpsTranscriptFlow(meetingId: meetingId);", "OpenMeeting(meetingId) -> push SyncUpsDetailFlow(syncUpId: meetingId);"),
    "E_NOMINAL_ID_MISMATCH", also_check_build=True)

run_check_expect("view_helper_binding_mutation", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "        CancelEdit;\n    }\n    var body: some View {",
        "        CancelEdit;\n    }\n    func hackTitle() { draftTitle = draftTitle }\n    var body: some View {"),
    "E_VIEW_SIDE_EFFECT", also_check_build=True)

run_check_expect("view_button_raw_closure_call", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "Button(SyncUpCopy.addAttendeeAction, emit: AddAttendee)",
        "Button(SyncUpCopy.addAttendeeAction) { hackAction() }"),
    "E_VIEW_SIDE_EFFECT", also_check_build=True)

run_check_expect("view_id_fabrication", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "guard startedEpochSeconds > 0 else { return elapsedSeconds }",
        "let _ = Id<Attendee>(rawValue: String(startedEpochSeconds))\n        guard startedEpochSeconds > 0 else { return elapsedSeconds }"),
    "E_VIEW_SIDE_EFFECT", also_check_build=True)

run_check_expect("timeline_ambient_now", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "TimelineView(.periodic(from: clockAnchorDate, by: 1.0))",
        "TimelineView(.periodic(from: .now, by: 1.0))"),
    "E_AMBIENT_SIDE_EFFECT", also_check_build=True)

run_check_expect("raw_system_color_dot", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        ".foregroundStyle(SyncUpDesign.danger)",
        ".foregroundStyle(.red)"),
    "E_RAW_COLOR", also_check_build=True)

run_check_expect("wrong_token_category_font", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        ".font(SyncUpDesign.cardHeadline)",
        ".font(SyncUpDesign.accent)"),
    "E_RAW_FONT", also_check_build=True)

run_check_expect("wrong_token_category_color", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        ".foregroundStyle(SyncUpDesign.danger)",
        ".foregroundStyle(SyncUpDesign.m)"),
    "E_RAW_COLOR", also_check_build=True)

run_check_expect("wrong_token_category_padding", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        ".padding(SyncUpDesign.m)",
        ".padding(SyncUpDesign.danger)"),
    "E_RAW_SPACING", also_check_build=True)

run_check_expect("raw_frame_height_literal", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        ".frame(height: SyncUpDesign.progressBarHeight)",
        ".frame(height: 20)"),
    "E_RAW_SPACING", also_check_build=True)

run_check_expect("raw_rounded_rect_radius", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "RoundedRectangle(cornerRadius: SyncUpDesign.card)",
        "RoundedRectangle(cornerRadius: 12)"),
    "E_RAW_SPACING", also_check_build=True)

run_check_expect("invalid_input_purpose", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "purpose: .shortTitle",
        "purpose: .email"),
    "E_MISSING_INPUT_PURPOSE", also_check_build=True)

run_check_expect("invalid_type_style_token", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsDesign.stebe",
        "type caption caption rank 0;",
        "type caption bogusStyle rank 0;"),
    "E_RAW_FONT", also_check_build=True)

run_check_expect("lhs_string_concat", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "Text(attendee.name)",
        'Text("Hi " + attendee.name)'),
    "E_STRING_PROSE_ASSEMBLY", also_check_build=True)

run_check_expect("button_title_and_label_closure", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "Button(SyncUpCopy.editAction, emit: EditSyncUp)",
        "Button(SyncUpCopy.editAction, emit: EditSyncUp) {\n                    Text(SyncUpCopy.editAction)\n                }"),
    "E_PARSE", also_check_build=True)

run_check_expect("wcag_4_5_contrast_floor", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsDesign.stebe",
        "color secondary #4F5B6B #B8C2D1;",
        "color secondary #888888 #777777;"),
    "E_CONTRAST_WCAG", also_check_build=True)

run_check_expect("fake_vstack_alert_view", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "        AlertDialog(title: SyncUpCopy.deleteConfirmTitle, message: SyncUpCopy.deleteConfirmMessage) {\n            Button(SyncUpCopy.deleteAction, role: .destructive, emit: DeleteConfirmed)\n            Button(SyncUpCopy.cancelAction, role: .cancel, emit: DeleteCancelled)\n        }",
        "        VStack {\n            Text(SyncUpCopy.deleteConfirmTitle)\n            Button(SyncUpCopy.deleteAction, role: .destructive, emit: DeleteConfirmed)\n            Button(SyncUpCopy.cancelAction, role: .cancel, emit: DeleteCancelled)\n        }"),
    "E_PARSE", also_check_build=True)

run_check_expect("direct_guarantee_hidden_in_context_menu", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "                Button(SyncUpCopy.deleteAction, role: .destructive, emit: DeleteSyncUp)",
        "                Text(SyncUpCopy.deleteAction)\n                .contextMenu {\n                    Button(SyncUpCopy.deleteAction, role: .destructive, emit: DeleteSyncUp)\n                }"),
    "E_GUARANTEE_VIOLATED", also_check_build=True)

run_check_expect("faint_opacity_008", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        "Text(speakerName)",
        "Text(speakerName)\n                .opacity(0.08)"),
    "E_CONTRAST_WCAG", also_check_build=True)

run_check_expect("ambiguous_modal_return", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe",
        "DiscardRecording -> discard draft, return ok;",
        "DiscardRecording -> discard draft, return;"),
    "E_MODAL_TRAP", also_check_build=True)

run_check_expect("hidden_back_button_no_exit", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsViews.stebe",
        ".navigationTitle(syncUp.title)",
        ".navigationTitle(syncUp.title)\n        .navigationBarBackButtonHidden(true)"),
    "E_DEADLOCK_STATE", also_check_build=True)

# Verify stebe check --json reports real per-flow ProofVerdicts + semantic_digest
chk_json = subprocess.run([stebe, "check", "--json", "examples/syncups"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
assert chk_json.returncode == 0, f"SyncUps check --json failed: {chk_json.stderr}"
chk_data = json.loads(chk_json.stdout)
assert chk_data["ok"] is True and chk_data.get("semantic_digest"), f"Missing semantic_digest: {chk_data}"
proofs = chk_data.get("proofs", [])
assert len(proofs) >= 6, f"Expected >= 6 flow proofs, got {proofs}"
assert all(p["reachability"] == "Proved" and p["atl_recovery"] == "Proved" and p["modal_safety"] == "Proved" for p in proofs), f"Unexpected proof verdicts: {proofs}"
print(f"ok: stebe check --json emitted real Proved verdicts for {len(proofs)} SyncUps screenflows")
PY

echo "=== 8. Verify native stdio MCP server & Ring 4 JSON APIs ==="
"$WORK/stebe" guide language | grep -q "Stebe Language Reference"
"$WORK/stebe" impact examples/syncups SyncUpCopy | grep -q "affected view"
"$WORK/stebe" impact examples/apple_reminders ReminderRowView | grep -q "ReminderListDetailView"
echo "ok: CLI stebe impact matches unified stebe.core propagation (including reusable child View dependents)"
printf '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}\n{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"stebe_check","arguments":{}}}\n{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"stebe_impact","arguments":{"symbol":"SyncUpCopy"}}}\n' \
    | "$WORK/stebe" mcp examples/syncups \
    | python3 -c '
import json, sys
lines = [json.loads(l) for l in sys.stdin if l.strip()]
assert len(lines) == 3
chk = json.loads(lines[1]["result"]["content"][0]["text"])
assert chk["ok"] is True, f"MCP check failed: {chk}"
imp = json.loads(lines[2]["result"]["content"][0]["text"])
n_views = len(imp["affected_views"])
assert n_views >= 5
print(f"ok: live stdio MCP verified (SyncUps check ok, SyncUpCopy impact -> {n_views} views)")
'

SERVE_DIR="$WORK/serve_syncups"
cp -R examples/syncups "$SERVE_DIR"
cp "$WORK/out_syncups/copy_catalog.json" "$SERVE_DIR/copy_catalog.json"
TOKEN_FILE="$WORK/serve.token"
printf 'stebe-test-bearer-token-99\n' > "$TOKEN_FILE"
chmod 600 "$TOKEN_FILE"
PORT=18089
"$WORK/stebe" serve "$SERVE_DIR" --artifacts "$WORK/app_syncups" --extra-app reminders "Apple Reminders" "$WORK/app_reminders" --port "$PORT" --canvas "$ROOT/canvas" --write-token-file "$TOKEN_FILE" > "$WORK/serve.log" 2>&1 &
SERVER_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    if curl -sf "http://127.0.0.1:${PORT}/api/health" > /dev/null; then
        break
    fi
    sleep 0.2
done
curl -sf "http://127.0.0.1:${PORT}/api/health" | grep -q '"healthy":true'
curl -sf "http://127.0.0.1:${PORT}/apps.json" | grep -q '"live":true'
curl -sf "http://127.0.0.1:${PORT}/artifacts/canvas_graph.json" | grep -q '"screenSites"'
# Real end-to-end canvas JS execution against the live HTTP server (catches browser-side schema errors!)
NODE_CMD=(node)
if command -v nix-ephemeral >/dev/null 2>&1; then
    NODE_CMD=(nix-ephemeral nodejs node)
fi
"${NODE_CMD[@]}" --input-type=module - "$ROOT" "http://127.0.0.1:${PORT}" <<'JS'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

const [root, origin] = process.argv.slice(2)
globalThis.location = new URL(origin + '/')
globalThis.document = { baseURI: origin + '/', addEventListener() {} }
globalThis.IntersectionObserver = class { observe() {} unobserve() {} disconnect() {} }
const rawFetch = globalThis.fetch
globalThis.fetch = (u, opts) => rawFetch(new URL(u, origin + '/'), opts)

const { discoverApps, journeys, loadBundle } = await import(pathToFileURL(path.join(root, 'canvas/js/bundle.js')).href)
const { storyboard } = await import(pathToFileURL(path.join(root, 'canvas/js/storyboard.js')).href)
const { indexInspections } = await import(pathToFileURL(path.join(root, 'canvas/js/inspection.js')).href)

const catalog = await discoverApps()
if (!catalog || catalog.apps.length < 2) throw new Error(`Expected >= 2 apps in /apps.json, got ${JSON.stringify(catalog)}`)
for (const app of catalog.apps) {
  const model = await loadBundle(app.basePath, 'light', new AbortController().signal, new URLSearchParams(), true)
  Object.assign(model, storyboard(model))
  model.journeys = journeys(model)
  indexInspections(model)
  if ((model.screens || []).length < 15) throw new Error(`${app.id}: expected >= 15 rendered screens, got ${(model.screens || []).length}`)
  if ((model.order || []).length < 15) throw new Error(`${app.id}: expected >= 15 laid-out screens in storyboard order, got ${(model.order || []).length}`)
  if (app.id === 'reminders' && model.components.length < 3) throw new Error(`reminders: expected >= 3 reusable components, got ${model.components.length}`)
  console.log(`ok: live canvas JS loaded '${app.name}' (${model.order.length} screens on board, ${model.components.length} reusable components, 0 JS errors)`)
}
JS
UNAUTH_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "http://127.0.0.1:${PORT}/api/comments" \
    -H "Content-Type: application/json" \
    -d '{"screenSiteId":"SyncUpsRootFlow.ready","stateId":"preview","xPt":100,"yPt":200,"body":"Should fail 401"}')
test "$UNAUTH_CODE" = "401"
echo "ok: viewer rejected unauthenticated POST write (HTTP 401)"
curl -sf -X POST "http://127.0.0.1:${PORT}/api/comments" \
    -H "Authorization: Bearer stebe-test-bearer-token-99" \
    -H "Content-Type: application/json" \
    -d '{"screenSiteId":"SyncUpsRootFlow.ready","stateId":"preview","xPt":100,"yPt":200,"body":"Check button hierarchy"}' \
    | grep -q '"screenSiteId":"SyncUpsRootFlow.ready"'
"$WORK/stebe" comments "$SERVE_DIR" | grep -q "Check button hierarchy"
printf '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}\n{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"stebe_comments","arguments":{}}}\n' \
    | "$WORK/stebe" mcp "$SERVE_DIR" | grep -q "Check button hierarchy"
echo "ok: authenticated spatial canvas comment -> stebe comments CLI -> stebe_comments MCP verified"
PLURAL_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "http://127.0.0.1:${PORT}/api/copy-edit" \
    -H "Authorization: Bearer stebe-test-bearer-token-99" \
    -H "Content-Type: application/json" \
    -d '{"copyKey":"SyncUpCopy.attendeeProgress","text":"Corrupted","lock":false}')
test "$PLURAL_CODE" = "400"
echo "ok: /api/copy-edit blocked plural entry corruption (HTTP 400)"
curl -sf -X POST "http://127.0.0.1:${PORT}/api/copy-edit" \
    -H "Authorization: Bearer stebe-test-bearer-token-99" \
    -H "Content-Type: application/json" \
    -d '{"copyKey":"SyncUpCopy.screenTitle","text":"Team Sync-ups","lock":true}' \
    | python3 -c '
import json, sys
r = json.load(sys.stdin)
assert r.get("ok") is True and r.get("lockedViolation") is False
print("ok: /api/copy-edit wrote .stebe span, locked copy, and hot-patched copy_catalog.json")
'
grep -q "Team Sync-ups" "$SERVE_DIR/copy_catalog.json"
LOCK_CODE=$(curl -s -o "$WORK/lock_reply.json" -w "%{http_code}" -X POST "http://127.0.0.1:${PORT}/api/copy-edit" \
    -H "Authorization: Bearer stebe-test-bearer-token-99" \
    -H "Content-Type: application/json" \
    -d '{"copyKey":"SyncUpCopy.screenTitle","text":"Blocked Edit","lock":false}')
test "$LOCK_CODE" = "409"
grep -q "E_LOCKED_COPY" "$WORK/lock_reply.json"
echo "ok: /api/copy-edit enforced E_LOCKED_COPY (HTTP 409)"

# Verify CST token-spacing formatter catches messy intra-line spacing and normalizes canonically
FMT_DIR="$WORK/fmt_check"
mkdir -p "$FMT_DIR"
printf 'module  FmtDemo;\nexport   struct   MessyView :  View {\n    var   body : some   View {\n        Spacer()\n    }\n}\n' > "$FMT_DIR/FmtDemo.stebe"
! "$WORK/stebe" fmt --check "$FMT_DIR" > /dev/null 2>&1
"$WORK/stebe" fmt "$FMT_DIR"
grep -q '^export struct MessyView: View {$' "$FMT_DIR/FmtDemo.stebe"
"$WORK/stebe" fmt --check "$FMT_DIR"
echo "ok: CST token-spacing formatter normalized intra-line spacing and reached fixed point"

echo "=== 9. Verify bidirectional stebe lift -> stebe check (zero E_PARSE, honest typed holes) ==="
python3 - "$WORK/stebe" "$WORK" "$WORK/out_syncups" <<'PY'
import json, os, subprocess, sys

stebe, work, emitted_syncups = sys.argv[1], sys.argv[2], sys.argv[3]
lift_dir = os.path.join(work, "lift_check")
os.makedirs(lift_dir, exist_ok=True)
sample_swift = os.path.join(work, "SampleSwiftUI.swift")
open(sample_swift, "w").write("""
import SwiftUI

struct RecipeCardView: View {
    let title: String
    let subtitle: String?
    let tags: [String]
    let onOpen: () -> Void
    @State private var isExpanded: Bool = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "fork.knife")
                    .foregroundStyle(.red)
                Text(title)
                    .font(.headline)
                Spacer()
                Button("Open") {
                    onOpen()
                }
            }
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
            }
            ForEach(tags, id: \\.self) { tag in
                Text(tag)
            }
            Button("Toggle") {
                isExpanded.toggle()
            }
        }
        .padding(16)
        .sheet(isPresented: $isExpanded) {
            Text("Sheet")
        }
    }
}
""")
lifted_sample = os.path.join(lift_dir, "SampleSwiftUI.stebe")
lp = subprocess.run([stebe, "lift", sample_swift, "--out", lifted_sample], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
assert lp.returncode == 0, f"stebe lift failed: {lp.stderr}"
lifted_src = open(lifted_sample).read()
assert "ForEach(tags, id: \\.self) { tag in" in lifted_src, f"Lost ForEach binder:\n{lifted_src}"
assert 'Button(?copy("Open"), emit: OnOpen)' in lifted_src, f"Lost lifted callback emit:\n{lifted_src}"
cp = subprocess.run([stebe, "check", "--json", lift_dir], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
data = json.loads(cp.stdout)
codes = [d["code"] for d in data["diagnostics"]]
assert "E_PARSE" not in codes and "E_LEX" not in codes, f"stebe lift emitted unparseable Stebe: {data['diagnostics']}"
for expected_hole in ("E_HOLE_TOKEN", "E_HOLE_COPY", "E_HOLE_EFFECT", "E_HOLE_NAV", "E_UNSTABLE_FOREACH_ID"):
    assert expected_hole in codes, f"Expected {expected_hole} in lifted diagnostics, got {codes}"

# Also verify bidirectional round-trip on Stebe-emitted SyncUpsViews.swift AND full Trailbook SwiftUI app (zero E_PARSE / E_LEX)
rt_dir = os.path.join(work, "lift_rt_syncups")
os.makedirs(rt_dir, exist_ok=True)
rt_out = os.path.join(rt_dir, "SyncUpsViews.stebe")
rlp = subprocess.run([stebe, "lift", os.path.join(emitted_syncups, "SyncUpsViews.swift"), "--out", rt_out], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
assert rlp.returncode == 0, f"round-trip lift failed: {rlp.stderr}"
rcp = subprocess.run([stebe, "check", "--json", rt_dir], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
rdata = json.loads(rcp.stdout)
rcodes = [d["code"] for d in rdata["diagnostics"]]
assert "E_PARSE" not in rcodes and "E_LEX" not in rcodes, f"round-trip SyncUpsViews lift hit parse/lex errors: {[d for d in rdata['diagnostics'] if d['code'] in ('E_PARSE','E_LEX')]}"

# Verify real-world multi-file SwiftUI app (Trailbook) + Button { action } label: { Label } + UIViewRepresentable
tb_dir = os.path.join(work, "lift_trailbook")
os.makedirs(tb_dir, exist_ok=True)
for tb_file in ("Components.swift", "Screens.swift", "TrailbookApp.swift"):
    tb_in = os.path.join("examples/Trailbook/Sources", tb_file)
    tb_out = os.path.join(tb_dir, tb_file.replace(".swift", ".stebe"))
    tlp = subprocess.run([stebe, "lift", tb_in, "--out", tb_out], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    assert tlp.returncode == 0, f"Trailbook lift failed for {tb_file}: {tlp.stderr}"
    tcp = subprocess.run([stebe, "check", "--json", tb_dir], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    tdata = json.loads(tcp.stdout)
    tbad = [d for d in tdata["diagnostics"] if d["code"] in ("E_PARSE", "E_LEX")]
    assert not tbad, f"Trailbook lift hit parse/lex errors on {tb_file}: {tbad[:3]}"
screens_lifted = open(os.path.join(tb_dir, "Screens.stebe")).read()
assert 'Button(emit: ?effect(' in screens_lifted or 'emit: ?effect(' in screens_lifted, "Button { action } label: { ... } must preserve label UI with emit: ?effect(...)"
assert "{name)" not in screens_lifted, "String interpolation must convert \\(x) -> {x}, never {x)"

rep_swift = os.path.join(work, "MetalRepresentable.swift")
open(rep_swift, "w").write("""import SwiftUI
import UIKit
struct CameraMetalView: UIViewRepresentable {
    let exposure: Double
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
""")
rep_dir = os.path.join(work, "lift_rep")
os.makedirs(rep_dir, exist_ok=True)
rep_out = os.path.join(rep_dir, "CameraMetalView.stebe")
rep_lp = subprocess.run([stebe, "lift", rep_swift, "--out", rep_out], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
assert rep_lp.returncode == 0, f"UIViewRepresentable lift failed: {rep_lp.stderr}"
rep_src = open(rep_out).read()
assert "?view(UIViewRepresentable: CameraMetalView)" in rep_src, f"UIViewRepresentable must emit explicit typed hole:\n{rep_src}"
rep_cp = subprocess.run([stebe, "check", "--json", rep_dir], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
rep_codes = [d["code"] for d in json.loads(rep_cp.stdout)["diagnostics"]]
assert "E_HOLE_VIEW" in rep_codes and "E_PARSE" not in rep_codes, f"Expected E_HOLE_VIEW on UIViewRepresentable, got {rep_codes}"

# Verify optional chaining (?.), nil-coalescing (??), if case, multi-clause if, ViewModifier func body, and unconverted helper hole
adv_swift = os.path.join(work, "AdvancedPatterns.swift")
open(adv_swift, "w").write("""import SwiftUI

struct CardA11yModifier: ViewModifier {
    let isTop: Bool
    func body(content: Content) -> some View {
        content
            .accessibilityHidden(!isTop)
    }
}

struct InteractiveDeckView: View {
    let activeItem: String?
    let fallback: String
    let state: Int
    func dragGesture() -> String { "drag" }
    var body: some View {
        VStack {
            // Non-ASCII dash — and quote ’ inside comment
            if let a = activeItem, !a.isEmpty {
                Text(a)
            }
            if case let .some(val) = activeItem {
                Text(val ?? fallback)
            }
            Text(activeItem?.description ?? fallback)
        }
        .modifier(CardA11yModifier(isTop: true))
    }
}
""")
adv_dir = os.path.join(work, "lift_adv")
os.makedirs(adv_dir, exist_ok=True)
adv_out = os.path.join(adv_dir, "AdvancedPatterns.stebe")
adv_lp = subprocess.run([stebe, "lift", adv_swift, "--out", adv_out], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
assert adv_lp.returncode == 0, f"AdvancedPatterns lift failed: {adv_lp.stderr}"
adv_src = open(adv_out).read()
assert "unconverted_func dragGesture" in adv_src, f"Non-View helper must emit explicit hole, never silent drop:\n{adv_src}"
assert "accessibilityHidden" in adv_src, f"ViewModifier func body(content:) must be lifted, never empty:\n{adv_src}"
adv_cp = subprocess.run([stebe, "check", "--json", adv_dir], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
adv_bad = [d for d in json.loads(adv_cp.stdout)["diagnostics"] if d["code"] in ("E_PARSE", "E_LEX")]
assert not adv_bad, f"AdvancedPatterns lift hit parse/lex errors: {adv_bad}"
print(f"ok: stebe lift -> stebe check verified (Sample SwiftUI + SyncUpsViews + Trailbook + UIViewRepresentable + AdvancedPatterns, 0 E_PARSE, {len(codes)} sample holes)")
PY

echo "ALL STEBE CORE, EXPRESSIVENESS, MUTATION, LIFT & ROOT-DRIVEN E2E GATES PASSED"
