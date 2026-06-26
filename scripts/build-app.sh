#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
swift build -c release --package-path "$ROOT"

BIN="$ROOT/.build/release/SessionDots"
APP="$ROOT/plugin/bin/SessionDots.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/SessionDots"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# Ad-hoc sign so macOS gives the bundle a stable TCC identity.
codesign --force --deep --sign - "$APP" 2>/dev/null || true

echo "Built $APP"
