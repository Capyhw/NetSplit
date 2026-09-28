#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -parse-as-library -framework AppKit -framework Network \
  "$ROOT/Sources/SplitEngine.swift" "$ROOT/Sources/SplitSettings.swift" \
  "$ROOT/Tests/RecoveryTests.swift" -o "$TEST_DIR/recovery-tests"
"$TEST_DIR/recovery-tests"
swiftc -parse-as-library "$ROOT/Sources/SplitSettings.swift" \
  "$ROOT/Tests/SettingsTests.swift" -o "$TEST_DIR/settings-tests"
"$TEST_DIR/settings-tests"
