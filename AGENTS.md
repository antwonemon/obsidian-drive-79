# AGENTS.md — Obsidian Drive '79 Persistent Project Memory

## Project Location & Identity
- Source repo: `~/Downloads/ObsidianDrive79-v2` (git-tracked, `main` branch)
- Installed app: `~/Applications/Obsidian Drive 79.app`
- Bundle ID: `local.obsidian.drive79` (`LSUIElement=true`, accessory agent, no Dock icon)
- Baseline backup: `~/Downloads/ObsidianDrive79-backup-v0.2.0/` (git tag/commit `85f1010`)
- Note: When this overhaul began, v0.2.0 `Obsidian Drive 79.app` was running and disappeared from `~/Applications` before backup copy completed; v0.2.0 source files were fully preserved in both git commit `85f1010` and `~/Downloads/ObsidianDrive79-backup-v0.2.0/`.

## Current State (v0.3.1, Build 4)
- Default mode: **Screen Patrol** (horizontal back-and-forth across visible display with playful bump → squash → cartoon hop → midair 180° turnaround → bounce landing on both edges). **Window Perimeter** mode preserved in Settings.
- Visual tuning: Compact `72 pt` default size (`48–180 pt`), **Deep Steel Blue Metallic** (`0.14, 0.27, 0.42`), subtle glossy clearcoat (`1.15`), darker smoked tinted glass (`0.84`), darker richer ground shadows (`0.80`, hop-attenuated), playful stylized shading, and CoreGraphics-generated vintage **`PORSCHE` lower-side decal** on both doors (un-mirrored).
- Performance: Auto-targets **120 FPS** on ProMotion displays via `NSScreen.maximumFramesPerSecond` with automatic fallback; `0.134 ms` avg GPU frame time on High (`MSAA 4×`, `1024` shadow).
- Checkpoint tags: `v0.3.0-checkpoint` (`27504a5`), v0.2.0 baseline (`85f1010`).
## Architecture Decision
- **Selected:** Native **Apple Metal + MetalKit (`MTKView` / `CAMetalLayer`)** with `isOpaque = false` and premultiplied alpha compositing.
- **Why not SceneKit:** Officially deprecated by Apple.
- **Why not RealityKit:** Lacks deterministic, per-parameter control over transparent shadow-catcher compositing, custom clearcoat intensity, custom SSAO, FXAA/MSAA switching, motion blur, bloom, exposure, and custom exhaust vapor particles inside a borderless click-through `NSPanel`.
- **Why not game engines (Unity/Unreal/Godot):** Unnecessary footprint for a lightweight macOS desktop companion.

## 3D Model & Pipeline
- **Generator:** `blender/build_porsche_911_sc.py` (original parametric Blender 5.3.1 script)
- **Specs:** 1979 Porsche 911 SC Coupé (no Turbo whale-tail spoiler): L `4.336 m` (spec `4.291`), W `1.800 m` incl. mirrors (`~1.652 m` body), H `1.325 m` (spec `1.320`), WB `2.268 m`, 15"/16" forged Fuchs 5-petal wheels.
- **Stats:** 40 rigged submeshes, 39,560 triangles, `1.23 MB` binary `Resources/porsche911sc.od3d` (includes BVH ray-traced per-vertex AO, wheel pivots, exhaust anchor).
- **Exports:** `assets/porsche_911_sc_1979.blend`, `assets/porsche_911_sc_1979.glb`, `Resources/porsche911sc.od3d`.

## Key Source Files
- `Sources/Config.swift` — Presets (`Low`/`Medium`/`High`/`Ultra`), authentic Porsche paint swatches, persisted `GraphicsSettings` (`UserDefaults`).
- `Sources/MeshLoader.swift` — Loads `OD3D` binary format into Metal buffers.
- `Sources/EnvironmentIBL.swift` — Procedural HDR studio cubemap (`rgba16Float`, 6 mips), irradiance cube, Split-Sum BRDF LUT.
- `Sources/VehicleRig.swift` — Delta-time kinematic rig, rounded-rectangle perimeter path, steering, wheel spin, pitch/roll/suspension, brake light state, exhaust vapor particles.
- `Sources/Renderer.swift` — Multi-pass Metal renderer (shadow map -> transparent HDR scene w/ MSAA 4x -> post-processing FXAA/SSAO/bloom/motion blur/exposure/ACES/sRGB).
- `Sources/OpenCodeMonitor.swift` — Non-invasive local activity monitor (plugin `status.json` or `stat()`-only `opencode.db-wal` mtime).
- `Sources/OverlayController.swift` — Native click-through `NSPanel`, VS Code window tracking, menu bar `911` menu, adaptive FPS & render suspension.
- `Sources/SettingsWindow.swift` — Native SwiftUI **Obsidian Graphite Blue** settings UI.
- `Sources/main.swift` — App entry point + `--verify-render <dir>` verification/benchmark mode.
- `Resources/Shaders.metal` — Complete MSL shader suite compiled at runtime via `makeLibrary(source:)`.

## Build, Verify & Change Rules
1. Build & install: `bash install.command` (builds to temp staging bundle, ad-hoc signs, quits running instance, atomically replaces `~/Applications/Obsidian Drive 79.app`, launches).
2. Headless render + GPU benchmark + settings diff check:
   `~/Applications/"Obsidian Drive 79.app"/Contents/MacOS/ObsidianDrive --verify-render /tmp/od79_verify`
3. Rebuild 3D asset:
   `blender --background --python blender/build_porsche_911_sc.py -- --out .`
4. Keep `CFBundleIdentifier` = `local.obsidian.drive79`. Never modify user's Obsidian VS Code theme. Never commit unauthorized commercial assets.
5. Maintain `AGENTS.md`, `CHANGELOG.md`, `ASSETS.md`, `DESIGN.md`, and `README.md` when making changes.
