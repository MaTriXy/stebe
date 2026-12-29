#!/usr/bin/env bash
# Record or inspect structured local compiler-friction feedback in .stebe/feedback.jsonl (gitignored).
# Inspired by Anomaly's blood-feedback.sh workflow so authoring pain feeds back into the language.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FEEDBACK_DIR="$ROOT/.stebe"
FEEDBACK_FILE="$FEEDBACK_DIR/feedback.jsonl"

usage() {
    cat <<'EOF'
Usage:
  scripts/stebe-feedback.sh add <category> <summary> [context] [example]
  scripts/stebe-feedback.sh list [limit]

Categories: syntax, diagnostic, codegen, lift, canvas, layout, perf, tooling
EOF
}

cmd="${1:-}"
case "$cmd" in
    add)
        if [ "$#" -lt 3 ]; then
            usage >&2
            exit 2
        fi
        category="$2"
        summary="$3"
        context="${4:-}"
        example="${5:-}"
        mkdir -p "$FEEDBACK_DIR"
        python3 - "$FEEDBACK_FILE" "$category" "$summary" "$context" "$example" <<'PY'
import datetime, json, sys
path, category, summary, context, example = sys.argv[1:6]
entry = {
    "ts": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "category": category,
    "summary": summary,
    "context": context,
    "example": example,
}
with open(path, "a", encoding="utf-8") as fh:
    fh.write(json.dumps(entry, ensure_ascii=False) + "\n")
print(f"recorded feedback ({category}) -> {path}")
PY
        ;;
    list)
        limit="${2:-50}"
        if [ ! -f "$FEEDBACK_FILE" ]; then
            echo "no feedback recorded yet ($FEEDBACK_FILE)"
            exit 0
        fi
        tail -n "$limit" "$FEEDBACK_FILE"
        ;;
    *)
        usage >&2
        exit 2
        ;;
esac
