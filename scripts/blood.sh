#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -x "$REPO_ROOT/.devenv/profile/bin/blood" ]]; then
    REAL_BLOOD="$(readlink -f "$REPO_ROOT/.devenv/profile/bin/blood")"
    export BLOOD_CC="/usr/bin/clang"
    export BLOOD_STD_STORE="$(dirname "$REAL_BLOOD")/std-store"
    exec "$REAL_BLOOD" "$@"
fi
if command -v devenv >/dev/null 2>&1; then
    exec devenv shell -- blood "$@"
fi
exec blood "$@"
