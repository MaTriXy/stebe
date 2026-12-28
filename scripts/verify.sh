#!/usr/bin/env bash
# Single honest verification entrypoint for the Stebe Blood 0.0.25 workspace.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BLOOD="${BLOOD:-blood}"
cd "$ROOT"

echo "=== 1. Blood check, lint (lexicon: true, allow: []), test, and repo-check ==="
"$BLOOD" check --all-errors
"$BLOOD" lint
"$BLOOD" test
"$BLOOD" run stebe.repo_check.main

echo "=== 2. Build release stebe CLI and pinned SwiftSyntax lifter ==="
WORK="$(mktemp -d "${TMPDIR:-/tmp}/stebe-verify.XXXXXX")"
cleanup() {
    if [ -d "$WORK" ]; then
        rm -r "$WORK"
    fi
}
trap cleanup EXIT

"$BLOOD" build --release stebe.driver.main -o "$WORK/stebe"
(cd "$ROOT/tools/stebe-syntax" && swift build -c release)
SYNTAX_BIN="$ROOT/tools/stebe-syntax/.build/release/stebe-syntax"

echo "=== 3. Verify all public Stebe examples (fmt, check, build, lift round-trip) ==="
for ex in examples/field_tasks examples/syncups examples/apple_reminders examples/flighty; do
    "$WORK/stebe" fmt --check "$ex"
    "$WORK/stebe" check "$ex"
    OUT="$WORK/out_$(basename "$ex")"
    LIFT="$WORK/lift_$(basename "$ex")"
    "$WORK/stebe" build "$ex" --out "$OUT"
    "$WORK/stebe" lift "$OUT" --out "$LIFT" --syntax-bin "$SYNTAX_BIN"
done

echo "=== 4. Verify oneshot SwiftUI -> Stebe lift on untouched Trailbook app (0 E_PARSE) ==="
"$WORK/stebe" lift examples/Trailbook/Sources --out "$WORK/trailbook_lifted" --syntax-bin "$SYNTAX_BIN"
("$WORK/stebe" check --json "$WORK/trailbook_lifted" || true) | python3 -c '
import json, sys
d = json.load(sys.stdin)
parse_errs = [x for x in d["diagnostics"] if x["code"] == "E_PARSE"]
assert len(parse_errs) == 0, f"Unexpected E_PARSE: {parse_errs}"
err_count = d["errors"]
print(f"ok: Trailbook lifted with 0 E_PARSE and {err_count} explicit contract diagnostics")
'

echo "ALL STEBE VERIFICATION GATES PASSED"
