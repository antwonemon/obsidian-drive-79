#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Obsidian Drive 79.app"
VERSION="1.2.1"
BUILD="14"

NO_LAUNCH=0
OUT_DIR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --no-launch) NO_LAUNCH=1; shift ;;
    --out-dir)   OUT_DIR="$2"; shift 2 ;;
    *) echo "Unknown arg: $1"; exit 1 ;;
  esac
done

# Default destination: /Applications (falls back to ~/Applications if not writable)
if [ -n "$OUT_DIR" ]; then
  DEST_DIR="$OUT_DIR"
elif [ -w "/Applications" ]; then
  DEST_DIR="/Applications"
else
  DEST_DIR="$HOME/Applications"
fi

APP="$DEST_DIR/$APP_NAME"
STAGE="$(mktemp -d)/$APP_NAME"
MACOS="$STAGE/Contents/MacOS"
RES="$STAGE/Contents/Resources"

echo "Building Obsidian Drive '79 v${VERSION} (Build ${BUILD})..."
mkdir -p "$MACOS" "$RES"

xcrun swiftc -O -whole-module-optimization \
  Sources/Config.swift \
  Sources/MeshLoader.swift \
  Sources/EnvironmentIBL.swift \
  Sources/VehicleRig.swift \
  Sources/Renderer.swift \
  Sources/SpriteOverlayView.swift \
  Sources/SeasonalEffectView.swift \
  Sources/SettingsWindow.swift \
  Sources/OverlayController.swift \
  Sources/main.swift \
  -framework AppKit \
  -framework SwiftUI \
  -framework Metal \
  -framework QuartzCore \
  -framework CoreGraphics \
  -framework ServiceManagement \
  -o "$MACOS/ObsidianDrive"

cp Resources/Shaders.metal "$RES/Shaders.metal"
cp Resources/porsche911sc.od3d "$RES/porsche911sc.od3d"
cp Resources/ObsidianDrive.icns "$RES/ObsidianDrive.icns"

cat > "$STAGE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ObsidianDrive</string>
  <key>CFBundleIdentifier</key><string>local.obsidian.drive79</string>
  <key>CFBundleName</key><string>Obsidian Drive 79</string>
  <key>CFBundleDisplayName</key><string>Obsidian Drive '79</string>
  <key>CFBundleIconFile</key><string>ObsidianDrive.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>${BUILD}</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$STAGE"

if [ ! -x "$STAGE/Contents/MacOS/ObsidianDrive" ]; then
  echo "ERROR: Staged executable missing!"
  exit 1
fi

if [ -z "$OUT_DIR" ] && pgrep -f "$APP_NAME/Contents/MacOS/ObsidianDrive" >/dev/null 2>&1; then
  echo "Stopping previous Obsidian Drive '79..."
  osascript -e 'tell application id "local.obsidian.drive79" to quit' >/dev/null 2>&1 || true
  sleep 0.6
  pkill -f "$APP_NAME/Contents/MacOS/ObsidianDrive" >/dev/null 2>&1 || true
fi

mkdir -p "$DEST_DIR"
rm -rf "$APP"
mv "$STAGE" "$APP"
rmdir "$(dirname "$STAGE")" 2>/dev/null || true

echo "Built & placed at: $APP"
if [ "$NO_LAUNCH" -eq 0 ]; then
  open "$APP"
  echo "Launched Obsidian Drive '79 v${VERSION}!"
fi
