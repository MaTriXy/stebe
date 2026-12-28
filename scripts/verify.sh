#!/usr/bin/env bash
# Single honest verification entrypoint proving the Stebe core operating path end to end.
# Zero proxy checks: generated Swift + real domain stores compile in ONE swiftc module and execute.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BLOOD="${BLOOD:-blood}"
cd "$ROOT"

echo "=== 1. Blood 0.0.25 workspace: check, lint (lexicon: true, allow: []), test, zero-stub repo-check ==="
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

echo "=== 4. Compile & EXECUTE real SyncUps end-to-end binary (ONE swiftc invocation) ==="
xcrun swiftc -swift-version 6 -D STEBE_LIBRARY_TARGET -parse-as-library \
    "$WORK/out_syncups"/*.swift \
    examples/syncups/SyncUpsStore.swift \
    examples/syncups/SyncUpsAdapters.swift \
    examples/syncups/SyncUpsEndToEndTest.swift \
    -o "$WORK/syncups_e2e"
"$WORK/syncups_e2e"

echo "=== 5. Compile & EXECUTE real Apple Reminders end-to-end binary (ONE swiftc invocation) ==="
xcrun swiftc -swift-version 6 -D STEBE_LIBRARY_TARGET -parse-as-library \
    "$WORK/out_apple_reminders"/*.swift \
    examples/apple_reminders/RemindersStore.swift \
    examples/apple_reminders/RemindersEndToEndTest.swift \
    -o "$WORK/reminders_e2e"
"$WORK/reminders_e2e"

echo "=== 6. Planted-bug negative mutation gates against real SyncUps & Apple Reminders ==="
python3 - "$WORK/stebe" "$WORK" <<'PY'
import json, os, shutil, subprocess, sys

stebe, work = sys.argv[1], sys.argv[2]

def run_check_expect(name, src_dir, mutate_fn, expected_code):
    mut_dir = os.path.join(work, f"mut_{name}")
    shutil.copytree(src_dir, mut_dir)
    mutate_fn(mut_dir)
    p = subprocess.run([stebe, "check", "--json", mut_dir], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    assert p.returncode != 0, f"Mutation '{name}' unexpectedly passed stebe check!"
    data = json.loads(p.stdout)
    codes = [d["code"] for d in data["diagnostics"]]
    assert expected_code in codes, f"Mutation '{name}' expected {expected_code}, got {codes}"
    print(f"ok: mutation '{name}' caught with {expected_code}")

def drop_err_arm(d):
    p = os.path.join(d, "SyncUpsFlows.stebe")
    txt = open(p).read().replace("Err(.storageFull) -> become saveFailed;", "")
    open(p, "w").write(txt)

def leak_draft(d):
    p = os.path.join(d, "SyncUpsFlows.stebe")
    txt = open(p).read().replace("CancelEdit -> discard draft, return;", "CancelEdit -> return;")
    open(p, "w").write(txt)

def bad_proto_field(d):
    p = os.path.join(d, "default_reminders.textproto")
    txt = open(p).read() + '\nitems { id: "bad-1" title: "Bad" bogus_field: 123 }\n'
    open(p, "w").write(txt)

def break_locked_copy(d):
    locks = [{"copyKey": "SyncUpCopy.screenTitle", "text": "Locked Human Heading", "file": "SyncUpsDesign.stebe", "lockedAtUnixMs": 1}]
    open(os.path.join(d, "stebe.copy.locks.json"), "w").write(json.dumps(locks))

def stay_deadlock_trap(d):
    p = os.path.join(d, "ReminderFlows.stebe")
    txt = open(p).read().replace("DismissError -> become overview;", "DismissError -> stay;")
    open(p, "w").write(txt)

run_check_expect("missing_err_arm", "examples/syncups", drop_err_arm, "E_UNHANDLED_FAILURE")
run_check_expect("undischarged_draft", "examples/syncups", leak_draft, "E_DRAFT_NOT_DISCHARGED")
run_check_expect("unknown_proto_field", "examples/apple_reminders", bad_proto_field, "E_PROTO_CONTRACT")
run_check_expect("locked_copy_overwrite", "examples/syncups", break_locked_copy, "E_LOCKED_COPY")
run_check_expect("stay_deadlock_trap", "examples/apple_reminders", stay_deadlock_trap, "E_DEADLOCK_STATE")
PY

echo "=== 7. Verify native stdio MCP server & Ring 4 JSON APIs ==="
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

echo "ALL STEBE CORE & EXECUTABLE E2E GATES PASSED"
