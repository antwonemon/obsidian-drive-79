# Obsidian Drive '79

A lightweight, native macOS desktop companion featuring an original **1979 Porsche 911 SC Coupé** rendered via one-shot Metal 3D sprites and driven smoothly across your focused window, Spaces, and full-screen apps using pure WindowServer `CALayer` transforms.

## Features
- **Follows Your Focus:** Tracks your active window, Spaces, full-screen apps, and displays (switchable between **Active Window** and **Active Display** — zero Accessibility or Screen Recording permissions required).
- **Interactive Car-Driven Seasonal Weather:** Choose **`Auto (Season)`**, **`Snow`**, **`Rain`**, **`Fog`**, **`Sunbeams`**, **`Autumn Leaves`**, **`Cherry Blossoms`**, or **`Off`**.
  - Weather follows the **Porsche's direction and movement** (slipstream wake, headlight illumination, sunbeam tilt, fog parting).
  - **Capped Ground Buildup:** Soft snow drifts (plowed by the car), feathered water puddles (tire splashes + evaporation), clustered autumn leaf piles, and petal drifts — strictly capped so memory and CPU stay flat.
- **Independent Controls:** Enable/disable the **Porsche**, **Weather Effects**, **Ground Buildup**, and **Car Interaction** independently from Settings or the `911` menu bar icon.
- **Deep Customization:** 8 classic Porsche paint swatches + custom ColorPicker, Gloss/Satin/Metallic/Matte finishes, Fuchs/Cup/Deep Dish rims, rim & caliper colors, window tint, `PORSCHE` side lettering, headlight brightness/length/Kelvin (`3000–6500 K`), dashed road line opacity, size, speed, vertical offset, and Launch at Login.
- **Ultra-Lightweight:** One-shot Metal sprite bake (~3.4 ms on settings change only), `~0.12%` est. update cost, automatic Low Power Mode throttling (`30 FPS` + half particles), and `0%` CPU suspension when hidden/asleep/locked.

## Install (macOS 13+)

### Option 1: Download DMG (Recommended — GitHub Releases)
1. Download **`ObsidianDrive79-v1.2.0.dmg`** from the **Releases** page.
2. Open the DMG and drag **`Obsidian Drive 79.app`** onto the **`Applications`** shortcut.
3. Launch from **Applications** (or Spotlight).
4. Because this is an unsigned open-source build, if macOS Gatekeeper warns you:
   - Right-click the app → **Open** → **Open**, **or**
   - Run: `xattr -dr com.apple.quarantine "/Applications/Obsidian Drive 79.app"`

### Option 2: Build from Source
Requires Xcode Command Line Tools (`xcode-select --install`).
```bash
git clone https://github.com/YOUR_GITHUB_USERNAME/obsidian-drive-79.git
cd obsidian-drive-79
./install.command
```
This compiles and installs straight into `/Applications/Obsidian Drive 79.app` (falling back to `~/Applications` if `/Applications` is not writable).

### Option 3: Build a Release DMG Locally
```bash
./scripts/build-dmg.sh
```
Outputs `dist/Obsidian Drive 79.app` and `dist/ObsidianDrive79-v1.2.0.dmg` with its SHA-256 checksum.

### Option 4: Homebrew Cask (Template)
A ready-to-publish cask template is included at `packaging/homebrew/obsidian-drive-79.rb`.

## Project Structure
- `Sources/` — Native Swift + AppKit + SwiftUI + Metal code
  - `Config.swift` — Persisted settings, paint swatches, `FollowMode`, `SeasonalEffect`
  - `Renderer.swift`, `MeshLoader.swift`, `EnvironmentIBL.swift` — One-shot Metal 3D sprite baker
  - `SpriteOverlayView.swift` — Zero-mask `CALayer` car, wheels, headlight beam & dashed road compositor
  - `SeasonalEffectView.swift` — Pooled `CALayer` car-driven weather + capped buildup engine
  - `OverlayController.swift` — Space/window tracking, car & weather panels, `911` menu bar
  - `SettingsWindow.swift` — Native dark SwiftUI settings UI
  - `VehicleRig.swift` — Delta-time driving kinematics & edge hop turnaround
- `Resources/` — `porsche911sc.od3d` 3D mesh & `Shaders.metal`
- `blender/` & `assets/` — Original parametric Blender generator + `.blend` / `.glb` exports
- `scripts/build-dmg.sh` — Builds release `.app` & drag-to-Applications `.dmg`
- `packaging/homebrew/` — Homebrew Cask template
- `install.command` — One-click source build & install to `/Applications`

## Verification & Benchmark
```bash
"/Applications/Obsidian Drive 79.app/Contents/MacOS/ObsidianDrive" --verify-final /tmp/od79_verify
```
