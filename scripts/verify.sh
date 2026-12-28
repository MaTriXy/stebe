#!/usr/bin/env bash
# Single honest verification entrypoint proving the Stebe core operating path end to end.
# Generated Swift + real domain stores + adapters compile in ONE swiftc module and execute.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BLOOD="${BLOOD:-blood}"
cd "$ROOT"

echo "=== 1. Blood 0.0.25 workspace: check, lint (lexicon: true, allow: []), test, repo-check ==="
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

echo "=== 4. Verify SwiftUI expressiveness (Shape, Canvas, GeometryReader, if let, ephemeral @State, @GestureState, DragGesture, tabs) ==="
EXPR_DIR="$WORK/expr_app"
mkdir -p "$EXPR_DIR"
cat > "$EXPR_DIR/Expressive.stebe" <<'STEBE'
module Expressive;

/// Design system for expressiveness check.
export designsystem ExpressiveDesign {
    color accent #1B4F9C #8FB8FF;
    color ink #14181F #F2F4F8;
    surface canvas #FFFFFF #121212;
    type screenTitle title2;
    type rowTitle body;
    space m 16;
    hitTarget tap 44;
    motion snap spring(response: 0.25, damping: 0.85) reduced: dissolve(100ms);
    icon star "star.fill";
}

/// Copy deck.
export copydeck ExpressiveCopy {
    tabHome = "Home";
    tabDraw = "Draw";
    heading = "Expressive SwiftUI";
    fallbackText = "None";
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

/// View using if let, Canvas, GeometryReader, ephemeral @State, @GestureState, and DragGesture.
export struct ExpressiveCanvasView: View {
    let maybeNote: String?
    @State private var isHighlighted: Bool = false
    @GestureState private var dragOffset: CGFloat = 0.0
    emits {
        CloseView;
    }
    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: ExpressiveDesign.m) {
                Text(ExpressiveCopy.heading)
                if let note = maybeNote {
                    Text(note)
                } else {
                    Text(ExpressiveCopy.fallbackText)
                }
                WaveArcShape(progress: 0.75)
                .stroke(ExpressiveDesign.accent)
                Canvas { context, size in
                    let rect = CGRect(x: 0.0, y: 0.0, width: size.width, height: size.height)
                    context.stroke(Path(rect), with: .color(.blue), lineWidth: 2.0)
                }
                Button(ExpressiveCopy.doneAction, emit: CloseView)
            }
            .offset(y: dragOffset)
            .gesture(DragGesture())
        }
        .padding(ExpressiveDesign.m)
    }
}

/// Tab child flow.
export screenflow HomeTabFlow() {
    initial state ready;
    at ready {
        show ExpressiveCanvasView(maybeNote: nil) {
            CloseView -> return;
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
grep -q "if let note = maybeNote" "$WORK/out_expr/Expressive.swift"
grep -q "TabView(selection:" "$WORK/out_expr/Expressive.swift"
grep -q "@GestureState private var dragOffset" "$WORK/out_expr/Expressive.swift"
echo "ok: Shape, Canvas, GeometryReader, if let, ephemeral @State, @GestureState, DragGesture, and tabs compiled & iOS-typechecked"

echo "=== 5. Compile & EXECUTE root-driven SyncUps end-to-end binary (ONE swiftc invocation) ==="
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

echo "=== 7. Planted-bug negative mutation gates (18 fail-closed checks + build parity) ==="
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
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "call SyncUpsStore.refresh()", "call SyncUpsStore.nonexistentOp()"),
    "E_UNRESOLVED_SYMBOL")

run_check_expect("guaranteed_action_noop_stay", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe",
        'AddSyncUp -> present sheet SyncUpEditorFlow(syncUpId: "") {\n                cancel -> stay;\n            };',
        "AddSyncUp -> stay;"),
    "E_GUARANTEE_VIOLATED")

run_check_expect("guarantee_shows_nonexistent", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe",
        "at SyncUpsRootFlow.ready offers SyncUpsListView.AddSyncUp direct;",
        "at SyncUpsRootFlow.ready shows Nonexistent.thing;"),
    "E_GUARANTEE_VIOLATED")

run_check_expect("editor_initial_no_exit", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsFlows.stebe", "CancelEdit -> discard draft, return;", "CancelEdit -> stay;"),
    "E_DEADLOCK_STATE")

run_check_expect("heading_smaller_than_body", "examples/syncups",
    lambda d: replace_in(d, "SyncUpsDesign.stebe", "type screenTitle title2;", "type screenTitle caption2;"),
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
PY

echo "=== 8. Verify native stdio MCP server & Ring 4 JSON APIs ==="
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
PORT=18089
"$WORK/stebe" serve "$SERVE_DIR" --port "$PORT" --canvas "$ROOT/canvas" > "$WORK/serve.log" 2>&1 &
SERVER_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    if curl -sf "http://127.0.0.1:${PORT}/api/health" > /dev/null; then
        break
    fi
    sleep 0.2
done
curl -sf "http://127.0.0.1:${PORT}/api/health" | grep -q '"healthy":true'
curl -sf -X POST "http://127.0.0.1:${PORT}/api/copy-edit" \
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
    -H "Content-Type: application/json" \
    -d '{"copyKey":"SyncUpCopy.screenTitle","text":"Blocked Edit","lock":false}')
test "$LOCK_CODE" = "409"
grep -q "E_LOCKED_COPY" "$WORK/lock_reply.json"
echo "ok: /api/copy-edit enforced E_LOCKED_COPY (HTTP 409)"

echo "ALL STEBE CORE, EXPRESSIVENESS, MUTATION & ROOT-DRIVEN E2E GATES PASSED"
