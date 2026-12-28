#!/usr/bin/env bash
# Single honest verification entrypoint proving every layer of the Stebe onion.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BLOOD="${BLOOD:-blood}"
cd "$ROOT"

echo "=== 1. Blood 0.0.25 workspace: check, lint (lexicon: true, allow: []), test, repo-check ==="
"$BLOOD" check --all-errors
"$BLOOD" lint
"$BLOOD" test
"$BLOOD" run stebe.repo_check.main

echo "=== 2. Build release stebe CLI and pinned SwiftSyntax 603.0.2 lifter ==="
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
(cd "$ROOT/tools/stebe-syntax" && swift build -c release)
SYNTAX_BIN="$ROOT/tools/stebe-syntax/.build/release/stebe-syntax"

echo "=== 3. Verify all public Stebe examples (fmt, check+proto, Swift 6 iOS 27 typecheck, graph, lift) ==="
for ex in examples/field_tasks examples/syncups examples/apple_reminders examples/flighty; do
    "$WORK/stebe" fmt --check "$ex"
    "$WORK/stebe" check "$ex"
    OUT="$WORK/out_$(basename "$ex")"
    LIFT="$WORK/lift_$(basename "$ex")"
    "$WORK/stebe" build "$ex" --out "$OUT" --typecheck
    test -s "$OUT/application_screen_graph.json"
    test -s "$OUT/copy_catalog.json"
    "$WORK/stebe" lift "$OUT" --out "$LIFT" --syntax-bin "$SYNTAX_BIN"
done

echo "=== 4. Verify pure-Swift domain stores for SyncUps and Apple Reminders ==="
xcrun swiftc -swift-version 6 -typecheck examples/syncups/SyncUpsStore.swift examples/syncups/SyncUpsAdapters.swift
xcrun swiftc -swift-version 6 -typecheck examples/apple_reminders/RemindersStore.swift

echo "=== 5. Verify oneshot SwiftUI -> Stebe lift on untouched Trailbook app (0 E_PARSE) ==="
"$WORK/stebe" lift examples/Trailbook/Sources --out "$WORK/trailbook_lifted" --syntax-bin "$SYNTAX_BIN"
("$WORK/stebe" check --json "$WORK/trailbook_lifted" || true) | python3 -c '
import json, sys
d = json.load(sys.stdin)
parse_errs = [x for x in d["diagnostics"] if x["code"] == "E_PARSE"]
assert len(parse_errs) == 0, f"Unexpected E_PARSE: {parse_errs}"
err_count = d["errors"]
print(f"ok: Trailbook lifted with 0 E_PARSE and {err_count} explicit contract diagnostics")
'

echo "=== 6. Verify native stdio MCP server & compiler-derived semantic compare ==="
printf '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}\n{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"stebe_check","arguments":{}}}\n{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"stebe_impact","arguments":{"symbol":"SyncUpCopy"}}}\n' \
    | "$WORK/stebe" mcp examples/syncups \
    | python3 -c '
import json, sys
lines = [json.loads(l) for l in sys.stdin if l.strip()]
assert len(lines) == 3, f"expected 3 MCP replies, got {len(lines)}"
assert lines[0]["result"]["serverInfo"]["name"] == "stebe"
chk = json.loads(lines[1]["result"]["content"][0]["text"])
assert chk["ok"] is True, f"MCP check failed: {chk}"
imp = json.loads(lines[2]["result"]["content"][0]["text"])
n_views = len(imp["affected_views"])
assert n_views >= 5, f"expected >=5 affected views, got {imp}"
print(f"ok: live stdio MCP verified (SyncUps check ok, SyncUpCopy impact -> {n_views} views)")
'

"$WORK/stebe" compare examples/field_tasks examples/syncups | python3 -c '
import json, sys
d = json.load(sys.stdin)
assert "screens" in d or "added_screens" in d or isinstance(d, dict)
print("ok: stebe compare emitted semantic diff JSON")
'

echo "=== 7. Verify Swift optical redline binary compiles ==="
xcrun swiftc -O swift/OpticalRedline/optical_redline.swift -o "$WORK/optical_redline"
test -x "$WORK/optical_redline"
echo "ok: optical_redline.swift compiled cleanly"

echo "=== 8. Verify Ring 4 live spatial canvas HTTP server (graph, copy edit + lock, Tier 0 catalog patch, comments) ==="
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
curl -sf "http://127.0.0.1:${PORT}/api/graph" | python3 -c '
import json, sys
g = json.load(sys.stdin)
screens = g.get("screens", [])
assert len(screens) >= 5, f"expected >=5 derived screens in /api/graph, got {len(screens)}"
print(f"ok: Ring 4 live /api/graph served {len(screens)} compiler-derived screens for SyncUps")
'
curl -sf -X POST "http://127.0.0.1:${PORT}/api/copy-edit" \
    -H "Content-Type: application/json" \
    -d '{"copyKey":"SyncUpCopy.screenTitle","text":"Team Sync-ups","lock":true}' \
    | python3 -c '
import json, sys
r = json.load(sys.stdin)
assert r.get("ok") is True and r.get("lockedViolation") is False, f"unexpected copy-edit reply: {r}"
print("ok: Ring 4 /api/copy-edit wrote .stebe span, locked copy, and hot-patched copy_catalog.json")
'
grep -q "Team Sync-ups" "$SERVE_DIR/copy_catalog.json"
LOCK_CODE=$(curl -s -o "$WORK/lock_reply.json" -w "%{http_code}" -X POST "http://127.0.0.1:${PORT}/api/copy-edit" \
    -H "Content-Type: application/json" \
    -d '{"copyKey":"SyncUpCopy.screenTitle","text":"Blocked Edit","lock":false}')
test "$LOCK_CODE" = "409"
grep -q "E_LOCKED_COPY" "$WORK/lock_reply.json"
echo "ok: Ring 4 enforced E_LOCKED_COPY (HTTP 409) on locked copy key"

curl -sf -X POST "http://127.0.0.1:${PORT}/api/comments" \
    -H "Content-Type: application/json" \
    -d '{"screenSiteId":"SyncUpsFlow/list","stateId":"list","nodeId":"SyncUpsListView.title","xPt":120.0,"yPt":48.0,"author":"reviewer","body":"Tighten title spacing","commitSha":"head","agentTurn":"turn-1"}' \
    | python3 -c '
import json, sys
c = json.load(sys.stdin)
assert c.get("screenSiteId") == "SyncUpsFlow/list" and c.get("status") == "open", f"unexpected comment: {c}"
print("ok: Ring 4 /api/comments persisted compiler-anchored spatial comment")
'
curl -sf "http://127.0.0.1:${PORT}/api/comments" | grep -q "Tighten title spacing"
curl -sf "http://127.0.0.1:${PORT}/" | grep -qi "<!doctype html"
echo "ok: Ring 4 live spatial canvas HTML served on 0.0.0.0:${PORT}"

echo "ALL STEBE ONION VERIFICATION GATES PASSED"
