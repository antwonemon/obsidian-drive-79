#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="911 Desktop Buddy.app"
LEGACY_APP_NAME="Obsidian Drive 79.app"
VERSION="1.2.2"
BUILD="15"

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

echo "Building 911 Desktop Buddy v${VERSION} (Build ${BUILD})..."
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
cp Resources/MenuBarCar.png "$RES/MenuBarCar.png"

cat > "$STAGE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ObsidianDrive</string>
  <key>CFBundleIdentifier</key><string>local.obsidian.drive79</string>
  <key>CFBundleName</key><string>911 Desktop Buddy</string>
  <key>CFBundleDisplayName</key><string>911 Desktop Buddy</string>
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

if [ -z "$OUT_DIR" ] && { pgrep -f "$APP_NAME/Contents/MacOS/ObsidianDrive" >/dev/null 2>&1 || pgrep -f "$LEGACY_APP_NAME/Contents/MacOS/ObsidianDrive" >/dev/null 2>&1; }; then
  echo "Stopping previous 911 Desktop Buddy..."
  osascript -e 'tell application id "local.obsidian.drive79" to quit' >/dev/null 2>&1 || true
  sleep 0.6
  pkill -f "$APP_NAME/Contents/MacOS/ObsidianDrive" >/dev/null 2>&1 || true
  pkill -f "$LEGACY_APP_NAME/Contents/MacOS/ObsidianDrive" >/dev/null 2>&1 || true
fi

mkdir -p "$DEST_DIR"
rm -rf "$APP"
mv "$STAGE" "$APP"
rmdir "$(dirname "$STAGE")" 2>/dev/null || true

# During an in-place rename, move only a verified prior bundle in the same
# destination to Trash after the new build has been installed. Never touch
# a prior installation during packaging or CI, nor remove preferences.
if [ -z "$OUT_DIR" ]; then
  LEGACY_APP="$DEST_DIR/$LEGACY_APP_NAME"
  if [ -d "$LEGACY_APP" ] &&
     [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$LEGACY_APP/Contents/Info.plist" 2>/dev/null || true)" = "local.obsidian.drive79" ]; then
    TRASH_PATH="$HOME/.Trash/Obsidian Drive 79-$(date +%Y%m%d-%H%M%S)-$$.app"
    if mv "$LEGACY_APP" "$TRASH_PATH"; then
      echo "Previous named app moved to Trash; your preferences were preserved."
    else
      echo "Please move the previous Obsidian Drive 79.app to Trash manually."
    fi
  fi
fi

echo "Built & placed at: $APP"
if [ "$NO_LAUNCH" -eq 0 ]; then
  open "$APP"
  echo "Launched 911 Desktop Buddy v${VERSION}!"
fi
