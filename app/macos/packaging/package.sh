#!/bin/bash
# Packs Spytify.app as a universal .dmg.
# Usage: app/macos/packaging/package.sh <output dir>, after `flutter build macos --release`.
set -euo pipefail

OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
APP_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$APP_DIR/build/macos/Build/Products/Release/Spytify.app"
VERSION="$(sed -nE 's/^version: *([^+[:space:]]+).*/\1/p' "$APP_DIR/pubspec.yaml")"

for file in "$APP/Contents/MacOS/Spytify" "$APP/Contents/Frameworks/ferrum_core.framework/ferrum_core"; do
  lipo "$file" -verify_arch arm64 x86_64 || { echo "$file is not universal" >&2; exit 1; }
done
codesign --verify --deep --strict "$APP"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname Spytify -srcfolder "$STAGE" -format UDZO -ov "$OUT/Spytify_${VERSION}_universal.dmg"

cd "$OUT"
shasum -a 256 -- *.dmg > SHA256SUMS-macos.txt
