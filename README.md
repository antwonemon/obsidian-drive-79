# Obsidian Drive '79 (v0.3.1)

Native macOS desktop companion featuring a charming, miniature, glossy **3D 1979 Porsche 911 SC Coupé** powered by **Apple Metal** and **ProMotion 120 FPS** transparent overlay rendering.

## Highlights
- **Miniature Stylized 1979 Porsche 911 SC Coupé** (`72 pt` default, adjustable `48–180 pt`): Deep Steel Blue Metallic paint with subtle glossy reflections, dark smoked tinted windows, darker rich contact shadows, classic vintage **`PORSCHE` lower-side lettering decal** on both doors, circular H4 chrome headlights, impact bumpers with rubber bellows, split rear strip, 13-slat engine grille, red rear reflector bar, single left exhaust pipe, and forged 5-petal Fuchs alloy wheels.
- **Playful Horizontal Screen Patrol + Edge Turnaround** (default): Drives smoothly left and right across the visible screen; at both edges it gently bumps with suspension compression, performs a small cartoon hop, spins 180° in midair (while the grounded shadow softens below), lands with a damped suspension bounce, and accelerates smoothly back across. Classic **Window Perimeter** mode remains selectable in Settings.
- **ProMotion 120 FPS & Low Overhead**: Automatically detects `NSScreen.maximumFramesPerSecond` (`120 Hz` on ProMotion Liquid Retina XDR, auto-fallback on 60 Hz displays), `0.134 ms` avg GPU frame time on **High** (`MSAA 4×`, `1024` shadow map), pauses rendering completely when hidden, and tracks monitor scaling/hotplugging cleanly.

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
