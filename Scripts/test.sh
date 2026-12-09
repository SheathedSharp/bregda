#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

TESTING_PLUGIN_DIR="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
if [[ -d "$TESTING_PLUGIN_DIR" ]]; then
    exec swift test -Xswiftc -plugin-path -Xswiftc "$TESTING_PLUGIN_DIR" "$@"
else
    exec swift test "$@"
fi
