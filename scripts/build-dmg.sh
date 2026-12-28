#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="1.2.2"
APP_NAME="Obsidian Drive 79.app"
DIST_DIR="$PWD/dist"
DMG_PATH="$DIST_DIR/ObsidianDrive79-v${VERSION}.dmg"
DMG_STAGE="$(mktemp -d)"
trap 'rm -rf "$DMG_STAGE"' EXIT

mkdir -p "$DIST_DIR"
rm -rf "$DIST_DIR/$APP_NAME" "$DMG_PATH"
bash ./install.command --no-launch --out-dir "$DIST_DIR"

# The disk image intentionally holds only one visible item: the app.
cp -R "$DIST_DIR/$APP_NAME" "$DMG_STAGE/$APP_NAME"
test "$(find "$DMG_STAGE" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" = 1

hdiutil create -volname "Obsidian Drive 79" \
  -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH"

echo "App bundle: $DIST_DIR/$APP_NAME"
echo "DMG:        $DMG_PATH"
shasum -a 256 "$DMG_PATH"
