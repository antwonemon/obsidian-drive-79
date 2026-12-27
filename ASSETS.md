# Asset Provenance & Licenses

## 1979 Porsche 911 SC Coupé 3D Model
- **Origin:** 100% original procedural 3D geometry authored in Blender 5.3.1 via [`blender/build_porsche_911_sc.py`](blender/build_porsche_911_sc.py).
- **Third-Party Meshes Incorporated:** None. No commercial game rips, no scraped models, no unverified downloads.
- **License:** Original project-created geometry, distributed under the repository license. Third-party brand names and marks are not licensed.
- **Dimensional Basis:** Published Porsche 911 SC (G-series, 1979) factory specifications:
  - Wheelbase: `2,268 mm` (`2.268 m`)
  - Overall length: `4,291 mm` (built mesh: `4.336 m` incl. bumperettes/license plate)
  - Body width: `1,652 mm` (built mesh: `1.800 m` incl. exterior flag mirrors)
  - Overall height: `1,320 mm` (built mesh: `1.325 m`)
  - Track width: `1,372 mm` front / `1,379 mm` rear
  - Wheels: 15"/16"-proportioned forged 5-petal Fuchs alloys (wider rear dish & tire section)
- **Visual Comparison References (viewed only, not embedded):**
  - Wikimedia Commons `Category:Porsche_911_SC_coupes` (`1978–1983 Porsche 911SC 1 (cropped).jpg`, `1980 Porsche 911 SC (8952370830).jpg`, `1978 Porsche 911 SC, Dutch licence registratoin LT-67-HZ.JPG`).
  - Official Porsche Classic 911 SC reference: https://www.porsche.com/usa/accessoriesandservice/classic/models/911-g/911-sc/
- **Textures & Environment Maps:**
  - HDR studio cubemap, diffuse irradiance map, and Split-Sum BRDF LUT are procedurally synthesized at startup in `Sources/EnvironmentIBL.swift`.
  - Metallic flake micro-normal shimmer, vulcanized rubber sheen, exhaust vapor puffs, and soft contact shadows are procedurally computed in `Resources/Shaders.metal`.
  - Ambient occlusion is genuine 28-sample ray-traced per-vertex AO computed directly inside Blender using `mathutils.bvhtree.BVHTree`.
- **Paint Reference:**
  - Default **Steel Blue Metallic (`631`)**; additional period presets include **Minerva Blue Metallic (`304`)**, **Petrol Blue Metallic (`376`)**, **Light Blue Metallic (`L30T`)**, **Silver Metallic (`936`)**, **Guards Red (`027`)**, **Grand Prix White (`908`)**, **Oak Green Metallic (`265`)**, and **Obsidian Graphite**.
- **Generated Exports:**
  - `assets/porsche_911_sc_1979.blend` — master Blender source file
  - `assets/porsche_911_sc_1979.glb` — portable glTF 2.0 export
  - `Resources/porsche911sc.od3d` — compact custom binary mesh + pivots + exhaust anchor + baked AO (1.23 MB)
