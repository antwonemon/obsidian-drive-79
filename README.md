# Obsidian Drive '79 (v0.4.0)

Native macOS desktop companion featuring a razor-sharp, charming miniature **1979 Porsche 911 SC Coupé** driving smoothly along the bottom edge of your screen at up to **120 FPS ProMotion**.

## Highlights
- **Razor-Sharp Illustrated Cartoon Style** (default, infinite Retina vector resolution — zero pixelation at any size from `24 pt` to `140 pt`): smooth rounded outlines, chunky 5-petal Fuchs wheels, deep saturated cel-shaded paint, dark smoked tinted glass with comic sheen slashes, crisp un-mirrored **`PORSCHE` side lettering**, darker soft grounded shadow, and subtle tailpipe vapor puffs.
- **Miniature Bottom-Edge Positioning**: Defaults to **`38 pt`** (`verticalOffset = 4 pt`) with real-time **Vehicle Size** (`24–140 pt`) and **Vertical Offset** (`-6` to `120 pt`) sliders. Automatically tracks visible **and auto-hidden** macOS Dock positions with smooth easing.
- **Animated White Road Line**: Thin rounded-cap translucent white line fades smoothly in ahead of the car and out behind it, reversing direction automatically and staying grounded during midair hops (`Animated Road Line` toggle in Settings / `911` menu).
- **Playful Edge Turnaround + ProMotion 120 FPS**: Driven by native `NSView.displayLink` targeting `120 Hz` on ProMotion displays (`0.187 ms/frame` @ `38 pt` 2× Retina, ~2.2% of budget) with automatic fallback on 60 Hz monitors. Full **3D Metal PBR** mode remains selectable anytime in Settings or `911` menu → **Toggle Cartoon / 3D Mode**.

## Build & Install
Requires Xcode or Command Line Tools (macOS 14+).
```bash
bash install.command
```
Compiles into a temporary staging bundle, ad-hoc codesigns, safely quits any running instance, atomically replaces `~/Applications/Obsidian Drive 79.app` (preserving bundle ID `local.obsidian.drive79`), and launches it.

## Optional OpenCode Activity Integration
Switch **Drive Mode** to **OpenCode Activity** in Settings. The Porsche drives when OpenCode is active and brakes to a park when idle.
- Zero AI tokens consumed; zero conversation content read or transmitted.
- Works out of the box via `stat()` modification time on `~/.local/share/opencode/opencode.db-wal`.
- For explicit event updates (`session.status` / `session.idle`), optionally copy `opencode-plugin/obsidian-drive-79.ts` to `~/.config/opencode/plugins/obsidian-drive-79.ts`.

## Verification & Benchmarks
```bash
~/Applications/"Obsidian Drive 79.app"/Contents/MacOS/ObsidianDrive --verify-render /tmp/od79_verify
```
Renders multi-angle PNGs, checks transparent corner alpha (`0`), runs 60-frame GPU benchmarks for all 4 presets, and prints pixel-delta verification for settings toggles.

## Known Limitations & Future Improvements
- **3D Model Craftsmanship:** The 1979 911 SC mesh is an original parametric Blender build (~39.6k tris) accurately matching factory proportions and defining details; however, fine panel curvature around the front bumper corners, rear reflector typography (`PORSCHE`), and tire tread grooves can be further hand-sculpted in Blender (or upgraded if a verified CC0/CC-BY G-series scan is provided by the user).
- **Color Picker:** The settings window provides 9 authentic Porsche paint swatches; a freeform RGB `ColorPicker` can be added next if desired.
- **Permissions:** Only Core Graphics window bounds (`CGWindowListCopyWindowInfo`) are used—no Screen Recording pixels captured, no Accessibility control required, zero network calls.
- **Uninstall:** Quit from the `911` menu bar icon and delete `~/Applications/Obsidian Drive 79.app`.
