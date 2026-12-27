# Obsidian Drive '79 (v0.3.0)

Native macOS desktop companion featuring a real-time, physically based **3D 1979 Porsche 911 SC Coupé** driving smoothly around your active VS Code window using **Apple Metal** and **transparent overlay compositing**.

## Highlights
- **Accurate 1979 Porsche 911 SC Coupé** (no Turbo spoiler): raised front fender barrels, circular H4 chrome headlights, low front hood with crest badge, impact bumpers with black rubber bellows & split rear strip, obsidian license plate between bumperettes, black window surrounds & door handles, body-color flag mirrors, curved windshield/rear/quarter glass with visible interior, slotted rear engine grille, full-width red rear reflector bar, single left exhaust pipe, and **15"/16"-proportioned forged Fuchs 5-petal alloy wheels**.
- **Metal PBR Rendering**: Cook-Torrance GGX, dual-lobe clearcoat, micro-metallic steel blue flakes, Fresnel glass (IOR 1.52), procedural HDR studio IBL, 9-tap PCF directional shadows, transparent shadow catcher with tire contact AO (zero opaque ground box!), optional SSAO, MSAA 4× / FXAA, subtle bloom, motion blur, exposure, and ACES Filmic tone mapping.
- **Exhaust Vapor**: Soft faint mist emitted directly from the rear-left tailpipe (configurable opacity, lifetime, trail length, or toggle off).
- **Graphics Settings (`911` menu bar icon → `Graphics Settings…`)**: Obsidian Graphite Blue native settings window with `Low`, `Medium`, `High`, and `Ultra` presets, 30/60/120 FPS targets, 9 classic Porsche paint colors, Low-Power Mode, camera switch (Low Perspective / Orthographic), and persistent preferences.
- **M3 Pro Performance**: `0.135 ms` avg GPU frame time on **High** (`MSAA 4×`, `1024` shadow map) and `0.184 ms` on **Ultra** (`1.25×` scale, `2048` shadow map, `SSAO`, `Bloom`, `Motion Blur`). Pauses GPU rendering completely when hidden and drops frame rate when parked or in Low Power Mode.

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
