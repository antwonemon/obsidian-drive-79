#!/bin/bash
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/Obsidian Drive 79.app"
mkdir -p "$APP/Contents/MacOS"
xcrun swiftc -O main.swift -o "$APP/Contents/MacOS/ObsidianDrive"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>ObsidianDrive</string><key>CFBundleIdentifier</key><string>local.obsidian.drive79</string><key>CFBundleName</key><string>Obsidian Drive 79</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>2</string><key>CFBundleShortVersionString</key><string>0.2.0</string><key>LSUIElement</key><true/></dict></plist>
PLIST
codesign --force --sign - "$APP"
open "$APP"
