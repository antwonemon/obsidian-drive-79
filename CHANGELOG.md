# Changelog

## 1.2.3 (Build 16) - Icon refresh

- Refresh the app and repository icon with a centered black classic coupe on a light gray cloud background, without an oversized rear wing.
- Replace the status icon with a two-wheel outline and reduce its display size from 34 × 18 to 24 × 13 points while preserving adaptive system tinting.

## 1.2.2 (Build 15) - 911 Desktop Buddy

### Fixed
- Extend vertical positioning down to −120 points and decouple the visual road from the panel origin. The lowest display position retains a two-point reveal strip and respects a visible Dock.
- Rebase the car's patrol when switching windows or displays, including during an edge turnaround, to prevent the car from traveling outside the new strip.
- Restore missing non-activating overlay panels after Space and full-screen transitions and keep a clearance from physical screen edges to reduce interference with native Dock and menu bar reveal zones.

### Changed
- Rename Obsidian Drive '79 to 911 Desktop Buddy with the existing bundle identifier and preferences preserved.
- Replace the menu bar text with an adaptive original coupe silhouette and refresh the app/repository icon with a minimal charcoal-green design.
- Add optional local cursor brushing of snow, leaf, and blossom piles, and puddle splashes; preserve existing weather pool limits and click-through behavior.
- Add optional infrequent driving boosts and miniature hops with no new GPU render pass; skip the extra antics in Low Power Mode.
- Refined depth-dependent rain streaks and puddle reflections, crystalline snowflakes, layered drifting fog, and cached sunbeams. Preserve weather particles and accumulation when resizing the tracked window.
- Retain the existing bounded weather pools and Low Power Mode behavior.
- Added non-destructive overlay and weather regression checks to the macOS CI build.

## 1.2.1 (Build 14) - Branding and minimal disk image

- Added an original classic coupe silhouette as the repository logo and macOS app icon.
- The DMG contains only the app bundle, with no installation text or Applications shortcut.
- App behavior is unchanged from v1.2.0.

## 1.2.0 (Build 13) — Car-Driven Weather, Capped Buildup, Toggles & DMG Release Packaging
- **Weather Follows the Car (NOT Cursor):** Removed all `NSEvent.mouseLocation` polling from `SeasonalEffectView` and `OverlayController`. Wind drift, slipstream wake, fog parting, sunbeam tilt, and headlight illumination now follow the **Porsche's direction and movement** cleanly.
- **Capped Interactive Ground Buildup (`SeasonalEffectView.swift`):**
  - Strictly pooled at `maxAccum = 28` reusable `CALayer`s (zero unbounded growth — merges/reinforces existing mounds once capped) with organic feathered `CGImage` sprites:
    - **Snow:** Soft rounded snow drifts plowed/scattered into puffs when the car drives through.
    - **Rain:** Feathered glossy slate-blue puddles that slowly evaporate and kick up tire spray splashes when crossed.
    - **Autumn Leaves:** Clustered amber/crimson/ochre leaf piles scattered as the car passes.
    - **Cherry Blossoms:** Soft pink petal drifts fluttered by the car's wake.
- **Independent Master Toggles (`Config.swift`, `SettingsWindow.swift`, `OverlayController.swift`):**
  - Added **`Enable Porsche Car`**, **`Enable Weather Effects`**, **`Ground Buildup`**, and **`Follow Car Direction & Wake`** toggles in Settings, plus **`Show Porsche`** / **`Show Weather`** checkmarks in the `911` menu bar.
  - Drops to `0 FPS` (`0%` CPU) when both car and weather are disabled/paused, or `30 FPS` in weather-only mode.
- **Distribution & Packaging:**
  - Updated `install.command` to install into `/Applications` (fallback `~/Applications`), supporting `--no-launch` and `--out-dir`.
  - Added `scripts/build-dmg.sh` to compile `dist/Obsidian Drive 79.app` and `dist/ObsidianDrive79-v1.2.0.dmg` (drag-to-Applications installer with `/Applications` symlink + `README-INSTALL.txt`).
  - Added `.gitignore` (excludes `dist/`, `*.dmg`, `*.app/`) and `packaging/homebrew/obsidian-drive-79.rb` cask template.
- **Verified:** `Metal bake=3.37 ms`, `Car update=0.0036 ms/frame`, `Snow(50) update=0.0161 ms/frame` (`~0.12%` est. combined CPU), `ACCUMULATION CAP CHECK: active=22 <= 28 -> PASS`, `PERSISTENCE ROUND-TRIP: PASS`, `AUTO SEASON CHECK: PASS`. DMG SHA-256: `8de15f35473a2f1326528e8324419185196940a2de43a5a68b8d77821bb0c63e`.

## 1.1.0 (Build 12) — Active Window / Space Following & Lightweight Interactive Seasons
- **Follows Focused Window, Spaces & Displays (`OverlayController.swift`):**
  - Switched `collectionBehavior` from `.moveToActiveSpace` → **`.canJoinAllSpaces`** (`[.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]`) so the overlay stays visible across **every Space, full-screen app, and tab** without dropping behind on transitions.
  - Added lightweight frontmost-window tracking via `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)` (no Accessibility or Screen Recording permissions required), with multi-monitor coordinate conversion and automatic fallback to the active display's `visibleFrame` (e.g., Finder desktop / full-screen apps).
  - Re-asserts panel ordering immediately on `activeSpaceDidChangeNotification`, `didActivateApplicationNotification`, and `didDeactivateApplicationNotification`, plus a gentle 4 Hz move/resize check while active (0 Hz when paused/asleep/locked).
  - Added **`Follow`** mode selector (`Active Window` / `Active Display`) in both Settings and the `911` menu bar.
- **Lightweight Interactive Seasonal Effects (`SeasonalEffectView.swift`, `Config.swift`, `SettingsWindow.swift`):**
  - Added pure pooled-`CALayer` seasonal overlay in a separate click-through `weatherPanel` (ordered behind the car strip; completely `orderOut(nil)` when `Off` for **0** extra CPU/RAM/surface).
  - Effects: **`Off`**, **`Auto (Season)`** (Dec–Feb Snow, Mar–May Blossoms, Jun–Aug Sunbeams, Sep–Nov Leaves), **`Snow`**, **`Rain`**, **`Fog`**, **`Sunbeams`**, **`Autumn Leaves`**, and **`Cherry Blossoms`**.
  - **100% click-through interactivity** (no permissions needed): cursor brush/repel + fast-swipe wind gusts via `NSEvent.mouseLocation`, Porsche slipstream wake lifting nearby flakes/leaves/petals, headlight beam illumination boost, road splash ripples & settling snow specks, and fog parting around the pointer.
  - Added **Intensity**, **Wind**, **Weather Area** (`Active Window` / `Full Display`), and **Interactive (Cursor & Car)** controls in Settings, plus quick **`Season`** submenu in the `911` menu bar.
  - Halves particle counts automatically in macOS Low Power Mode.
- **Measured Live Footprint (60 FPS active w/ Snow + Window Tracking):** **`4.2%` CPU**, **`27 MB` RAM**, **`4.3` POWER** (`0.0146 ms/frame` snow update, `0.0033 ms/frame` car update). Persistence round-trip & `Auto` season resolution PASS.
- **Cleanup:** Removed older `ObsidianDrive79`, `ObsidianDrive79-backup-v0.2.0`, and zip archives from `~/Downloads` (v0.2.0 baseline remains preserved in git commit `85f1010`).

## 1.0.1 (Build 11) — Cached Headlight Beams & Visible Dashed White Road Markings
- **Headlight Beams (`SpriteOverlayView.swift`, `Renderer.swift`):** Added pre-rendered cached soft feathered headlight cone beam + subtle road illumination pool originating from the exact projected H4 headlight position (`headlightRightNorm` / `headlightLeftNorm`). Follows car direction, pitch, flip, and hop; customizable **Brightness**, **Beam Length (`0.4–2.5×`)**, and **Color Temperature (`3000–6500 K`)**; completely hidden when headlights are off.
- **Fixed Road Markings:** Replaced the faint masked solid line (which sat behind the shadow layer and triggered CoreAnimation offscreen mask allocations) with **7 reusable zero-mask rounded white dash `CALayer`s** locked to world coordinates so dashes smoothly scroll past in sync with driving speed, fading in ahead and out behind the car. Added **Road Line Opacity (`10–100%`)** slider alongside visibility toggle.
- **Zero-Leak Performance Verified (`top` on M3 Pro, 60 FPS active):** Removing `CALayer.mask` eliminated the brief offscreen IOSurface spike (`24%` / `50 MB+` → **`1.8–2.6%` CPU, `25 MB` flat RAM, `1.9–2.8` POWER**, `0.0039 ms/frame` update, `3.37 ms` one-shot Metal bake).

## 1.0.0 (Build 10) — Final Ultra-Lightweight Hybrid Sprite Edition
- **Profiled baseline (v0.4.0 w/ user's saved `v5` settings):** **`22.3%` CPU**, **`211 MB` RAM**, **`22.3` POWER impact** (caused by live 60 Hz 3D Metal rendering with `2048×2048` shadow map, `1.33×` render scale, MSAA 4×, bloom, motion blur, and per-frame `panel.setFrameOrigin()` WindowServer IPC).
- **Hybrid Cached Sprite Architecture (`PorscheSpriteBaker` + `SpriteOverlayView`):**
  - Renders the 3D 1979 Porsche 911 SC Coupé **once** (`2.89 ms` on M3 Pro) into crisp 4× supersampled, trilinear-filtered `CGImage` sprites (right, left, grounded shadow) whenever an appearance setting changes, immediately releasing temporary GPU render targets.
  - Cruises continuously via **stationary transparent bottom-strip `NSPanel`** + pure WindowServer `CALayer` transforms (`0.0018 ms/frame` CPU update, **zero Metal draws while cruising, zero per-frame `setFrameOrigin` IPC**).
- **Measured Final Performance (live `top` on M3 Pro, 60 FPS active):**
  - **CPU:** `22.3%` → **`~1.5–2.0%`** (~**11× reduction**; auto-drops to `30 FPS` in macOS Low Power Mode for ~`0.8–1.0%`; **`0.0%`** when paused/asleep/locked).
  - **Memory:** `211 MB` → **`24–25 MB`** (**8.4× reduction**).
  - **Energy / POWER:** `22.3` → **`~1.5–2.0`** (**11× reduction**).
- **Fixed `PORSCHE` Logo & Small-Detail Flickering:** Enabled full **GPU mipmap generation (`mipmapped: true`)** + **8× anisotropic trilinear filtering** on the `PORSCHE` side decal texture, eliminated high-frequency flake noise, and added `minificationFilter = .trilinear` across cached `CALayer` sprites so the logo, crest, headlights, and wheels remain rock-solid down to **`24 pt`**.
- **Power Management:** Added automatic suspension (`0 FPS`) for display sleep, system sleep, screen lock, and pause, plus macOS Low Power Mode detection (`30 FPS`) and timer coalescing (`tolerance = 12%`).
- **Final Minimal Native Settings UI:**
  - *Car Appearance:* Exterior Paint (8 swatches + native `ColorPicker`), Paint Finish (`Gloss / Satin / Metallic / Matte`), Rim Style (`Fuchs 5-Petal / Cup Alloy / Classic Dish`), Rim Color (`Silver / Black / Gold / Gunmetal`), Brake Caliper Color (`Red / Yellow / Silver / Black / Blue`), Window Tint, PORSCHE Side Lettering, Headlights On/Off + Brightness + Color Temp (`3000–6500 K`), Taillights On/Off.
  - *Lighting & Environment:* Ambient Lighting, Lighting Intensity, Lighting Direction (`-180°..+180°`), Shadow Intensity, Reflection Intensity, Road Line toggle.
  - *General:* Car Size (`20–120 pt`), Driving Speed (`20–220 pt/s`), Vertical Position (`-6..120 pt`), **Launch at Login** (`SMAppService.mainApp`), and **Reset to Defaults**.
- **Preserved User Baseline:** Migrated existing `v5` preferences automatically (`Oak Green Metallic 265`, `24 pt` size, `5.4 pt` vertical offset, `109 pt/s` speed, dark `100%` tint, `86%` shadow intensity, road line ON).

## 0.4.0 (Build 5) — Crisp Retina Vector Cartoon Porsche 911 SC & Animated White Road Line
- Investigated root cause of pixelation at miniature sizes: rendering a 39,560-triangle perspective 3D mesh with sub-pixel seams inside a ~`72 pt` overlay caused triangle/text aliasing.
- Built a brand-new, **infinite-resolution native Retina vector cartoon engine** (`Sources/CartoonPorscheView.swift`) as the new default **`Illustrated Cartoon`** style (while keeping the full **`3D Metal PBR`** engine selectable in Settings and the `911` menu bar icon!).
- **Cartoon aesthetic:** thicker smooth rounded charcoal-obsidian ink outlines, softer rounded miniature 1979 911 SC proportions, slightly exaggerated chunky 5-petal Fuchs wheels, deep saturated 3-band cel-shaded paint with simplified glossy highlight ribbons, dark smoked tinted windows with angled comic reflection slashes, simplified recognizable details (impact bumpers, H4 headlight, amber indicator, rear engine louvers, mirror, door handle, single exhaust pipe), darker softer grounded shadow, and crisp **un-mirrored CoreText vector `PORSCHE` side lettering** + horizontal pin-stripes legible even at `38 pt` in both directions.
- **Size & positioning:** reduced default car size by ~50% from `72 pt` → **`38 pt`** (real-time slider `24–140 pt`). Positioned snugly along the bottom screen edge (`verticalOffset = 4 pt`, adjustable `-6` to `120 pt`) with cached `NSScreen.visibleFrame` polling and smooth vertical easing for **visible & auto-hidden macOS Dock**.
- **Animated white road line:** added a thin rounded-cap translucent white road line fading smoothly in ahead of the car and out behind it, dynamically reversing on direction changes, remaining grounded during midair hops, and toggleable in Settings / menu bar (`Animated Road Line`).
- **Animation & ProMotion 120 FPS:** switched to native macOS 14+ **`NSView.displayLink`** (`CAFrameRateRange` targeting **120 Hz ProMotion**, auto-fallback on 60 Hz displays). Refined squash-and-stretch bump, restrained joyful hop, smooth midair horizontal flip with outline compensation, damped bounce landing, rotating Fuchs wheels, brake light halo, and soft exhaust puffs drifting cleanly from the rear tailpipe.
- Verified with `--verify-cartoon` (`0.187 ms/frame` @ 38 pt Retina 2×, ~2.2% of 120 Hz budget; both left & right edge turnarounds and Dock offset verified; visually inspected at `38 pt`, `96 pt`, `120 pt` right/left, bump, midair flip, landing, and Guards Red).

## 0.3.1 (Build 4) — Miniature Stylized Look, `PORSCHE` Side Decal, Cartoon Hop Turnaround & ProMotion 120 FPS
- Reduced default vehicle size from `128 pt` to **`72 pt`** (adjustable `48–180 pt`) so it remains a subtle miniature desktop accessory.
- Deepened default paint to rich **Deep Steel Blue Metallic (`0.14, 0.27, 0.42`)** with softer glossy reflections (`reflectionQuality = 0.72`, `clearcoatIntensity = 1.15`) and a cleaner, playful stylized finish (`stylizedLook = true`, adjustable toggle).
- Darkened and smoked window glass tint (`windowTint = 0.84`, adjustable `20–100%`).
- Darkened, sharpened, and enriched ground shadows (`shadowIntensity = 0.80`, tighter contact shadows, crisp PCF falloff) with dynamic shadow softening/shrinking during midair hops.
- Added classic vintage factory **`PORSCHE` side lettering + horizontal pin-stripe decal** generated via CoreGraphics/CoreText and mapped cleanly un-mirrored on BOTH doors (`sideDecalEnabled` toggle).
- Added default **Screen Patrol** horizontal back-and-forth driving across the display with a playful 4-stage edge turnaround at **both** left and right monitor edges:
  1. Gentle bump & suspension compression (`bumpSquash`)
  2. Exaggerated cartoon vertical hop (`hopSpin`)
  3. Smooth midair 180° turnaround (`hopSpin`)
  4. Damped suspension bounce landing & smooth acceleration in the opposite direction (`landBounce` → `driving`)
- Preserved existing **Window Perimeter** driving mode as a selectable option in Settings.
- Added automatic **ProMotion 120 FPS** targeting synced to the active display's `maximumFramesPerSecond`, with automatic fallback on 60 Hz monitors and `didChangeScreenParametersNotification` tracking across displays/scaling.
- Verified both edge turnarounds, 120 Hz ProMotion detection, 2× Retina backing scale, `PORSCHE` decal on both sides, dark tinted windows, darker shadows, and M3 Pro GPU timing (`0.134 ms` avg on High MSAA 4×).

## 0.3.0 (Build 3) — Photorealistic 3D Metal PBR Overhaul
- Replaced procedural 2D Core Graphics car with an original, blueprint-proportioned **3D 1979 Porsche 911 SC Coupé** authored in Blender 5.3.1 (40 rigged submeshes, 39,560 triangles, baked ray-traced per-vertex AO, 1.23 MB `.od3d` binary + `.blend` + `.glb`).
- Verified geometry from 6 studio angles (front, rear, side, top, front 3/4, rear 3/4) against Wikimedia Commons 911 SC reference photographs.
- Built a native real-time **Apple Metal + MetalKit** PBR renderer with transparent `NSPanel` compositing (`cornerAlpha = 0`, zero opaque ground plane, click-through, Retina 2x).
- Implemented Cook-Torrance GGX + dual-lobe clearcoat automotive paint (default **Steel Blue Metallic**), procedural micro-metallic flakes, angle flop, Fresnel glass (IOR 1.52), procedural HDR studio IBL cubemap + irradiance + Split-Sum BRDF LUT, soft 9-tap PCF shadows, true transparent shadow catcher + tire contact shadows, optional SSAO, MSAA 4x / FXAA, subtle bloom, motion blur, EV exposure, ACES Filmic tone mapping, and clean premultiplied alpha.
- Added subtle **exhaust vapor particle system** originating from the rear-left tailpipe anchor (default ~13% opacity, 0.58s lifetime, acceleration boost).
- Built articulated **3D vehicle rig** with rounded-corner perimeter tracking, steering pivots, synchronized wheel rotation, acceleration/braking pitch, cornering roll, suspension bob, dynamic brake lights, reverse mode, and parking animation.
- Added native **Obsidian Graphite Blue** SwiftUI Graphics Settings window with Low / Medium / High / Ultra presets, 9 authentic Porsche paint swatches, 30/60/120 FPS targeting, Low-Power Mode awareness, and full `UserDefaults` persistence.
- Added non-invasive **OpenCode activity integration** (`opencode-plugin/obsidian-drive-79.ts` optional plugin + `stat()`-only `opencode.db-wal` mtime fallback; zero tokens, zero content read).
- Added `--verify-render` headless multi-angle screenshot, M3 Pro GPU benchmark, and automated settings pixel-delta verification suite.
- Improved overlay behavior: instant hide on app switch, complete GPU suspension when hidden, `visibleFrame` clamping for notch/Vorssaint safety, multi-display & Space support.

## 0.2.0 (Build 2)
- Replaced generic car drawing with original layered 911 SC-inspired 2D vector artwork, gradients, wheel wells, Fuchs-style wheels, trim and lights. Enlarged overlay. Preserved window tracking and controls.

## 0.1.0 (Build 1)
- Initial native macOS overlay prototype.
