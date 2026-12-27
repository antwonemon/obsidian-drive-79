# Obsidian Drive '79 (v1.0.1)

Lightweight, customizable native macOS desktop companion featuring a miniature **1979 Porsche 911 SC Coupé** driving smoothly along the bottom edge of your screen with soft **headlight beams** and **dashed white road markings**—designed to run all day with minimal battery impact.

## Performance (Measured on MacBook Pro M3 Pro)
- **Before (v0.4.0 w/ live 3D `v5` prefs):** `22.3%` CPU | `211 MB` RAM | `22.3` POWER
- **After (v1.0.1 Hybrid Sprite Engine):** **`1.8–2.6%` CPU** | **`25 MB` flat RAM** | **`1.9–2.8` POWER**
- Automatically drops to **30 FPS** in macOS Low Power Mode, and suspends to **`0%` CPU / GPU** when paused, display is asleep, system sleeps, or screen is locked.

## Customization (`911` menu bar icon → `Settings…`)
- **Car Appearance:** Paint Color (8 Porsche swatches + native `ColorPicker`), Paint Finish (`Gloss / Satin / Metallic / Matte`), Rim Style (`Fuchs 5-Petal / Cup Alloy / Classic Dish`), Rim Color (`Silver / Black / Gold / Gunmetal`), Brake Caliper Color (`Red / Yellow / Silver / Black / Blue`), Window Tint, PORSCHE Side Lettering, Headlights (On/Off, Brightness, **Beam Length**, Color Temp `3000–6500 K`), Taillights (On/Off).
- **Lighting & Environment:** Ambient Lighting, Lighting Intensity, Lighting Direction (`-180°..+180°`), Shadow Intensity, Reflection Intensity, **Road Line visibility & Opacity**.
- **General:** Car Size (`20–120 pt`), Driving Speed (`20–220 pt/s`), Vertical Position (`-6..120 pt`), **Launch at Login**, and **Reset to Defaults**.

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
