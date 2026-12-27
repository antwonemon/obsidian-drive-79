# Changelog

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
