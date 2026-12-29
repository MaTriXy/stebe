#!/usr/bin/env bash
# Build static multi-app Stebe storyboard site (Apple Reminders, Flighty, SyncUps).
set -euo pipefail
OUT_DIR="${1:?Usage: $0 <outDir>}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/stebe-demo.XXXXXX")"
trap 'rm -r "$WORK"' EXIT
"$ROOT/scripts/blood.sh" build --release stebe.driver.main -o "$WORK/stebe"
STAGE="$WORK/site"
mkdir -p "$STAGE/apps"
cp -R "$ROOT/canvas/." "$STAGE/"
"$WORK/stebe" build "$ROOT/examples/apple_reminders" --out "$STAGE/apps/reminders"
"$WORK/stebe" build "$ROOT/examples/flighty" --out "$STAGE/apps/flighty"
"$WORK/stebe" build "$ROOT/examples/syncups" --out "$STAGE/apps/syncups"
printf '{"defaultAppId":"reminders","apps":[{"id":"reminders","name":"Apple Reminders","basePath":"./apps/reminders"},{"id":"flighty","name":"Flighty","basePath":"./apps/flighty"},{"id":"syncups","name":"SyncUps","basePath":"./apps/syncups"}]}\n' > "$STAGE/apps.json"
mkdir -p "$(dirname "$OUT_DIR")"
[ ! -d "$OUT_DIR" ] || rm -r "$OUT_DIR"
mv "$STAGE" "$OUT_DIR"
