#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
TMPDIR_TEST="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_TEST"' EXIT

swiftc -swift-version 6 -framework AppKit \
  "$DIR/FariAppStateGen.swift" \
  "$DIR/FariMenuGen.swift" \
  "$DIR/tests/FariModusTests.swift" \
  -o "$TMPDIR_TEST/fari_modus_tests"

"$TMPDIR_TEST/fari_modus_tests"
