#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="${1:-$HOME/Applications/Modus.app}"

mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 6 -framework AppKit -framework CoreGraphics \
  "$DIR/FariAppStateGen.swift" \
  "$DIR/FariMenuGen.swift" \
  "$DIR/main.swift" \
  -o "$APP/Contents/MacOS/Modus"

cp "$DIR/Info.plist" "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "Built $APP ($(du -h "$APP/Contents/MacOS/Modus" | awk '{print $1}'))"
