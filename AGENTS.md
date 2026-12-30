# AGENTS.md — 911 Desktop Buddy Persistent Project Memory

## Project Location & Identity
- Source repo: `antwonemon/obsidian-drive-79` (`main` branch)
- Default install path: `/Applications/911 Desktop Buddy.app` (fallback `~/Applications`); compiled release artifacts in `dist/` (gitignored)
- Former name: Obsidian Drive '79. Repository slug, executable, and bundle ID remain unchanged for compatibility.
- Bundle ID: `local.obsidian.drive79` (`LSUIElement=true`, accessory agent, no Dock icon)

## Current State (v1.2.2, Build 15)
- **Branding:** Unreleased refresh uses a 24 × 13 pt adaptive black-outline classic coupe with two wheels in the menu bar and a centered black coupe on a soft gray cloud background for the app and repository icon. Offline packaging: `scripts/render-branding.py`.
- **Headlight Beams & Dashed Road:** Cached feathered headlight cone + road glow pool (zero hard edge; brightness, beam length `0.4–2.5×`, Kelvin `3000–6500 K`; completely hidden when off) and **7 zero-mask reusable dashed white road `CALayer`s** locked to world coordinates with smooth ahead/behind fade + opacity slider.
- **Window/Space Tracking & Car-Driven Seasons:** `.canJoinAllSpaces` + `CGWindowListCopyWindowInfo` focused-window tracking (`Active Window` / `Active Display`) and pooled `CALayer` weather that follows the **car's direction** (optional ground-only cursor brushing) with **capped organic ground buildup** (`maxAccum = 28`: snow drifts, rain puddles, leaf/petal piles). Independent toggles for `carEnabled`, `weatherEnabled`, `weatherAccumulationEnabled`, and `weatherWakeEnabled`.
- **Overlay and weather fixes:** Non-activating panels, adjustable lower road position with small bottom-edge clearance, optional ground-only pointer brushing and bounded playful boosts/hops, patrol rebasing on window/display movement, Space recovery, detailed cached weather sprites, and preserved bounded accumulation during resizing. The user verified the updated app locally; new performance measurements remain pending.
- **Measured Footprint (60 FPS active):** **`4.2%` CPU / `27 MB` RAM / `4.3` POWER** with interactive Snow + window tracking active (~`1.8–2.6%` CPU / `25 MB` when Season is `Off`). Drops to `30 FPS` (half particles) in Low Power Mode and `0 FPS` when paused (with weather `Off`), display asleep, or screen locked.
- **Preserved Defaults:** User's `v5` visual baseline (`Oak Green Metallic 265`, `24 pt`, `5.4 pt` offset, `109 pt/s`, dark tint `1.0`, shadow `0.86`, road line ON). Migrates automatically from `settings.v5`.
- **Checkpoints:** `v0.4.0-checkpoint`, `v0.3.1-checkpoint`, `v0.3.0-checkpoint`, v0.2.0 (`85f1010`).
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
- `Sources/SeasonalEffectView.swift` — Pure pooled-`CALayer` interactive seasonal engine (snow, rain, fog, sunbeams, leaves, blossoms; cursor brush/gust, car wake, headlight glow).
- `Sources/OverlayController.swift` — Native click-through car & weather `NSPanel`s (`.canJoinAllSpaces`), focused-window tracking, menu bar `911` menu with `Follow` & `Season` submenus, adaptive FPS & render suspension.
- `Sources/SettingsWindow.swift` — Native SwiftUI **Obsidian Graphite Blue** settings UI.
- `Sources/main.swift` — App entry point, non-destructive `--verify-overlay` checks, and `--verify-final <dir>` render/benchmark mode.
- `Resources/Shaders.metal` — Complete MSL shader suite compiled at runtime via `makeLibrary(source:)`.

## Build, Verify & Change Rules
1. Build & install: `bash install.command` (builds to temp staging bundle, ad-hoc signs, quits running instance, atomically replaces `~/Applications/911 Desktop Buddy.app`, launches).
2. Run non-destructive regression checks: `"/Applications/911 Desktop Buddy.app/Contents/MacOS/ObsidianDrive" --verify-overlay` (use `~/Applications` if installed there). Optionally append `--weather-preview /tmp/od79_weather` to export synthetic weather snapshots. The separate `--verify-final <dir>` mode writes settings; do not run it against a personal installation without isolating preferences.
3. Rebuild 3D asset:
   `blender --background --python blender/build_porsche_911_sc.py -- --out .`
4. Keep `CFBundleIdentifier` = `local.obsidian.drive79`. Never modify user's Obsidian VS Code theme. Never commit unauthorized commercial assets.
5. Maintain `AGENTS.md`, `CHANGELOG.md`, `ASSETS.md`, `DESIGN.md`, and `README.md` when making changes.
