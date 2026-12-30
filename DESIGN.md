# DESIGN.md — Rendering Architecture & Technical Notes

## Framework Evaluation
| Technology | Transparent Overlay | Custom PBR & Controls | Status / Verdict |
|---|---|---|---|
| **Apple Metal + MetalKit (`MTKView`)** | Native (`isOpaque = false`, premultiplied alpha, `cornerAlpha = 0`) | Full MSL shader & pass control | **Selected** |
| Apple RealityKit (`RealityView`) | Possible via AppKit host | Limited custom clearcoat, shadow-catcher, SSAO, FXAA/MSAA, bloom, motion blur | Deferred |
| Apple SceneKit | Native | Legacy PBR | **Rejected (deprecated by Apple)** |
| Blender Cycles / EEVEE | Offline / asset pipeline | Asset authoring, AO baking, verification renders | **Used for asset pipeline** |
| Pre-rendered 3D sprites | Native | Fixed angles, no dynamic lighting/color/steering | Low-power fallback concept |
| Unity / Unreal / Godot | Heavyweight | Full control | **Rejected (excessive overhead)** |

## Real-Time Metal PBR Pipeline (`Resources/Shaders.metal`)
1. **Pass 1 — Directional Shadow Map (`depth32Float`)**: Configurable `Off / 512 / 1024 / 2048` with depth bias + slope bias to prevent shadow acne and detached shadows.
2. **Pass 2 — Transparent HDR Scene (`rgba16Float`, optional MSAA 4x)**:
   - **Transparent Shadow Catcher:** Invisible plane outputting RGB `0` (premultiplied) and alpha equal to combined 9-tap PCF soft directional shadow + analytical tire contact ellipses + diffused chassis belly AO. Zero visible rectangle or opaque ground plane.
   - **Opaque PBR Car:** Cook-Torrance GGX specular + multi-scattering-aware diffuse + dual-lobe automotive Clearcoat (IOR 1.50) + procedural micro-metallic flakes + angle-dependent metallic flop + BVH ray-traced per-vertex AO + HDR neutral studio IBL (`rgba16Float` 6-mip cubemap, irradiance, Split-Sum BRDF LUT) + key & cool fill lighting.
   - **Translucent Glass:** Fresnel reflection approximation (IOR 1.52) with vintage Sekurit blue-green tint showing interior bucket seats, headrests, and 3-spoke steering wheel.
   - **Exhaust Vapor Particles:** Soft billboarded wisps emitted from the exact rear-left tailpipe anchor (`(-2.19, 0.228, -0.485)` in Metal Y-up coords), velocity advection, gentle curl turbulence, expansion, and opacity fade.
3. **Pass 3 — Post-Processing (`bgra8Unorm`, premultiplied alpha)**:
   - Optional velocity-based **Motion Blur**.
   - Optional **FXAA** anti-aliasing fallback (when not using MSAA 4x).
   - Optional depth-based **SSAO** (on Ultra / manual toggle).
   - Optional thresholded HDR **Bloom**.
   - **Exposure (EV)** -> **ACES Filmic tone mapping** -> linear-to-sRGB -> un-premultiply/re-premultiply cleanly to prevent black/white transparency halos.

## Camera & Driving Rig
- **Default Camera:** Low-perspective (`28°` FOV) elevated 3/4 view balancing unmistakable 911 SC roofline/fenders/Fuchs proportions with natural desktop integration.
- **Alternative:** Selectable **Orthographic** projection in Settings.
- **Pathing:** Smooth rounded-rectangle perimeter around the active VS Code window; tangent-derived 3D yaw with smooth damping; front-wheel steering anticipating corner curvature; wheel spin locked to linear travel distance; subtle acceleration squat, braking dive, cornering roll, suspension bob, and brake-light activation on deceleration.

## Benchmarks (Apple M3 Pro, 512×512 Retina Overlay Drawable)
| Preset | Scale | Shadow | AA | SSAO | Avg GPU | Wall Time | Headroom |
|---|---:|---:|---|---|---:|---:|---:|
| Low | 0.75× | Off | Off | Off | 0.082 ms | 0.387 ms | ~2,586 FPS |
| Medium | 1.00× | 512 | FXAA | Off | 0.139 ms | 0.426 ms | ~2,346 FPS |
| High | 1.00× | 1024 | MSAA 4× | Off | 0.135 ms | 0.428 ms | ~2,336 FPS |
| Ultra | 1.25× | 2048 | MSAA 4× | On | 0.184 ms | 0.483 ms | ~2,071 FPS |

At 60 FPS High, GPU frame cost is **< 1%** of the 16.67 ms budget. Memory footprint at idle: **~50.4 MB RSS**.


## Overlay Reliability and Seasonal Rendering (v1.2.2)
- Both click-through panels are non-activating, leave an eight-point side and upper screen-edge gutter (with adjustable bottom clearance described below), and use the actual frontmost window to locate its display. A delayed Space recovery and periodic visibility check restore missing panels; native Dock behavior is not modified.
- Rebase the patrol and reset stale edge turnarounds when the horizontal travel bounds change. Snap between displays/windows rather than animating through off-screen coordinates, and clamp narrow-window patrol limits.
- Weather uses shared cached procedural layer contents for rain, snow, fog, and sunbeams; depth changes are driven by particle scale, speed, and opacity. Puddles include soft reflections. Existing pools cap particles at 64, splashes at 14, and accumulation at 28. Resizing preserves active particles and ground buildup. No new continuous Metal render loop is introduced.
- The regression verifier covers screen-edge geometry, patrol transitions, weather pool caps, resizing, and disabling weather. Live macOS Space/Dock behavior and updated resource measurements require device testing.


## Lower Road, Ground Brushing, and Playful Driving (v1.2.2)
- The visual road baseline is independent of the panel origin, allowing a lower road without an offscreen hit region. The panel retains at least two points at the physical bottom edge and honors the OS visible frame when the Dock is open. The horizontal and upper gutters are unchanged.
- When enabled, sample the current pointer position only within the weather panel; no event monitor, clicks, or pointer history beyond the previous local sample. Sweeping over ground moves existing snow/leaves/petals into nearby deposits with capped mass transfer. Rain uses the existing splash pool. No new per-frame layers.
- Playful driving optionally adds a roughly 1.25-second speed pulse (up to 27%) with alternating tiny hop arcs, roughly every 18–35 seconds of driving when enough road is clear. Disabled when paused, turned off, or in Low Power Mode. No ramp asset or new render pass is needed.

## Branding Refresh (unreleased)
- The bundled app icon uses a centered black classic coupe on a pale gray cloud background. The separate black outline menu bar template has two wheels, renders at 24 × 13 points, and uses AppKit tinting for light and dark appearances. No overlay, settings, or rendering behavior changes.
