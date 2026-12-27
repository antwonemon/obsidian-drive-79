#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="1.2.0"
APP_NAME="Obsidian Drive 79.app"
DIST_DIR="$PWD/dist"
DMG_NAME="ObsidianDrive79-v${VERSION}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
DMG_STAGE="$(mktemp -d)"

mkdir -p "$DIST_DIR"
rm -rf "$DIST_DIR/$APP_NAME" "$DMG_PATH"

# 1. Compile app straight into dist/ (without launching or installing into Applications)
bash ./install.command --no-launch --out-dir "$DIST_DIR"

# 2. Prepare clean DMG staging folder with /Applications symlink (drag-to-install!)
cp -R "$DIST_DIR/$APP_NAME" "$DMG_STAGE/$APP_NAME"
ln -s /Applications "$DMG_STAGE/Applications"

cat > "$DMG_STAGE/README-INSTALL.txt" <<'TXT'
Obsidian Drive '79 — Quick Install
===================================

1. Drag "Obsidian Drive 79.app" onto the "Applications" shortcut.
2. Open Obsidian Drive 79 from Applications (or Spotlight).
3. If macOS says the app cannot be opened (unsigned open-source build):
   - Right-click the app -> Open -> Open
   - Or run in Terminal:
     xattr -dr com.apple.quarantine "/Applications/Obsidian Drive 79.app"
4. Look for the "911" icon in your macOS menu bar.
TXT

# 3. Build compressed UDZO DMG
hdiutil create -volname "Obsidian Drive 79" \
  -srcfolder "$DMG_STAGE" \
  -ov -format UDZO \
  "$DMG_PATH"

rm -rf "$DMG_STAGE"

SHA=$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')
echo ""
echo "=== PACKAGE COMPLETE ==="
echo "App bundle: $DIST_DIR/$APP_NAME"
echo "DMG:        $DMG_PATH"
echo "SHA-256:    $SHA"
