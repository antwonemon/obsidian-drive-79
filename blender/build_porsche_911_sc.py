"""
Original parametric 3D model generator for a 1979 Porsche 911 SC Coupe (G-series).
All geometry is authored originally from published factory exterior dimensions:
  Length:    4,291 mm (nose +2.145, tail -2.146)
  Width:     1,652 mm (rear SC flared haunches +/-0.826)
  Height:    1,320 mm (roof peak)
  Wheelbase: 2,268 mm (front axle +1.199, rear axle -1.069)
  Track:     1,372 mm front / 1,379 mm rear
  Wheels:    15" forged Fuchs (front 6J 185/70VR15, rear 7J 215/60VR15)

Outputs:
  - assets/porsche_911_sc_1979.blend
  - assets/porsche_911_sc_1979.glb
  - Resources/porsche911sc.od3d (compact binary mesh + pivots + AO for native Metal)
  - Verification studio renders (when --render is passed)

Run:
  blender --background --python blender/build_porsche_911_sc.py -- --out <dir> --render <rdir>
"""

import bpy
import bmesh
import math
import os
import sys
import struct
import json
from mathutils import Vector, Matrix, Euler
from mathutils.bvhtree import BVHTree

# ---------------------------------------------------------------------------
# Factory Dimensions (meters). Blender coords: +X front, +Y left, +Z up
# ---------------------------------------------------------------------------
LENGTH = 4.291
HALF_L = LENGTH * 0.5
NOSE_X = 2.145
TAIL_X = -2.146
FRONT_AXLE_X = 1.199      # 0.946m front overhang
REAR_AXLE_X = -1.069      # 1.077m rear overhang (wheelbase = 2.268m)
FRONT_TRACK_HALF = 0.686  # 1,372 mm
REAR_TRACK_HALF = 0.690   # 1,379 mm
WHEEL_R = 0.320           # ~185/70VR15 & 215/60VR15 outer radius
RIM_R = 0.204             # Crisp 15"/16" Fuchs visual proportion
FRONT_TIRE_W = 0.190
REAR_TIRE_W = 0.222
ARCH_R_F = 0.358
ARCH_R_R = 0.362
WHEEL_Z = WHEEL_R

# Shared exact hood & decklid seam half-width so fenders & hood lock together with ZERO gaps!
def hood_half_w(x):
    return 0.492 - 0.058 * smoothstep(0.805, 1.995, x)

def deck_half_w(x):
    return 0.555 - 0.068 * smoothstep(-1.280, -1.985, x)

# Material IDs (must match Metal Shaders.metal)
MAT_BODY_PAINT     = 0
MAT_TRIM_BLACK     = 1
MAT_RUBBER         = 2
MAT_GLASS          = 3
MAT_CHROME         = 4
MAT_HEADLIGHT_LENS = 5
MAT_AMBER_LIGHT    = 6
MAT_RED_REFLECTOR  = 7
MAT_TAILLIGHT_RED  = 8
MAT_FUCHS_SILVER   = 9
MAT_FUCHS_BLACK    = 10
MAT_INTERIOR       = 11
MAT_UNDERBODY      = 12
MAT_EXHAUST        = 13
MAT_BRAKE_DISC     = 14
MAT_CREST_GOLD     = 15
MAT_LICENSE_PLATE  = 16

MAT_DEFS = {
    MAT_BODY_PAINT:     ("BodyPaint",     (0.30, 0.44, 0.57, 1.0), 0.72, 0.22, 1.0),
    MAT_TRIM_BLACK:     ("TrimBlack",     (0.035, 0.038, 0.042, 1.0), 0.35, 0.36, 0.0),
    MAT_RUBBER:         ("Rubber",        (0.040, 0.042, 0.045, 1.0), 0.0,  0.78, 0.0),
    MAT_GLASS:          ("Glass",         (0.07, 0.10, 0.13, 0.42), 0.0,  0.04, 1.0),
    MAT_CHROME:         ("Chrome",        (0.84, 0.86, 0.88, 1.0), 0.98, 0.10, 0.0),
    MAT_HEADLIGHT_LENS: ("HeadlightLens", (0.94, 0.95, 0.92, 1.0), 0.15, 0.12, 1.0),
    MAT_AMBER_LIGHT:    ("AmberLight",    (0.88, 0.36, 0.03, 1.0), 0.05, 0.16, 0.85),
    MAT_RED_REFLECTOR:  ("RedReflector",  (0.56, 0.03, 0.04, 1.0), 0.08, 0.18, 0.85),
    MAT_TAILLIGHT_RED:  ("TaillightRed",  (0.72, 0.04, 0.05, 1.0), 0.06, 0.16, 0.90),
    MAT_FUCHS_SILVER:   ("FuchsSilver",   (0.82, 0.83, 0.84, 1.0), 0.94, 0.18, 0.0),
    MAT_FUCHS_BLACK:    ("FuchsBlack",    (0.045, 0.047, 0.050, 1.0), 0.25, 0.38, 0.0),
    MAT_INTERIOR:       ("Interior",      (0.045, 0.048, 0.054, 1.0), 0.0,  0.85, 0.0),
    MAT_UNDERBODY:      ("Underbody",     (0.030, 0.032, 0.035, 1.0), 0.15, 0.85, 0.0),
    MAT_EXHAUST:        ("Exhaust",       (0.40, 0.39, 0.38, 1.0), 0.88, 0.38, 0.0),
    MAT_BRAKE_DISC:     ("BrakeDisc",     (0.44, 0.45, 0.46, 1.0), 0.85, 0.42, 0.0),
    MAT_CREST_GOLD:     ("CrestGold",     (0.78, 0.62, 0.25, 1.0), 0.90, 0.25, 0.0),
    MAT_LICENSE_PLATE:  ("LicensePlate",  (0.11, 0.13, 0.16, 1.0), 0.20, 0.42, 0.0),
}

# ---------------------------------------------------------------------------
# Smooth Interpolation Helpers
# ---------------------------------------------------------------------------
def clamp(v, lo, hi):
    return lo if v < lo else (hi if v > hi else v)

def smoothstep(e0, e1, x):
    t = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)

def catmull_rom_table(pts, x):
    """Evaluate smooth piecewise cubic Catmull-Rom curve from sorted (x, y) list."""
    if x <= pts[0][0]:
        return pts[0][1]
    if x >= pts[-1][0]:
        return pts[-1][1]
    for i in range(len(pts) - 1):
        x1, y1 = pts[i]
        x2, y2 = pts[i + 1]
        if x1 <= x <= x2:
            t = (x - x1) / max(1e-6, (x2 - x1))
            p0 = pts[max(0, i - 1)]
            p3 = pts[min(len(pts) - 1, i + 2)]
            # Fritsch-Carlson / safe slope to avoid overshoot on flat regions
            m1 = (y2 - p0[1]) / max(1e-6, (x2 - p0[0])) * (x2 - x1)
            m2 = (p3[1] - y1) / max(1e-6, (p3[0] - x1)) * (x2 - x1)
            t2, t3 = t * t, t * t * t
            h00 = 2*t3 - 3*t2 + 1
            h10 = t3 - 2*t2 + t
            h01 = -2*t3 + 3*t2
            h11 = t3 - t2
            return h00 * y1 + h10 * m1 + h01 * y2 + h11 * m2
    return pts[-1][1]

# ---------------------------------------------------------------------------
# Master 1979 Porsche 911 SC Coupe Profile Curves (calibrated to factory dims)
# ---------------------------------------------------------------------------
# Centerline height (hood -> windshield -> roof -> fastback -> decklid -> tail)
CENTER_TOP_Z = [
    (-2.030, 0.560),
    (-1.970, 0.650),
    (-1.820, 0.720),
    (-1.600, 0.790),
    (-1.380, 0.875),
    (-1.280, 0.905),  # decklid upper edge / rear glass bottom
    (-1.020, 1.075),  # rear glass mid
    (-0.740, 1.215),  # rear glass top / C-pillar crown
    (-0.420, 1.292),
    (-0.100, 1.318),
    ( 0.080, 1.320),  # peak roof height (1,320 mm)
    ( 0.300, 1.300),  # windshield header
    ( 0.560, 1.060),  # windshield mid
    ( 0.805, 0.835),  # windshield cowl
    ( 1.050, 0.778),  # hood rear
    ( 1.380, 0.715),  # hood mid
    ( 1.700, 0.635),  # hood front
    ( 1.900, 0.578),  # hood nose
    ( 1.990, 0.538),  # hood leading lip
]

# Beltline height (bottom edge of side windows / top crease of doors)
BELTLINE_Z = [
    # Rear haunch / C-pillar blending edge
    (-1.985, 0.585),
    (-1.760, 0.725),
    (-1.450, 0.818),
    (-1.120, 0.865),  # rear quarter bottom
    (-0.780, 0.870),
    (-0.300, 0.848),  # door top
    ( 0.250, 0.836),
    ( 0.720, 0.832),  # A-pillar base
    ( 1.150, 0.818),
    ( 1.560, 0.785),
    ( 1.880, 0.725),
]

# Side body max half-width at wheel-arch/waist height (SC flared hips!)
BODY_HALF_W = [
    (-2.020, 0.675),
    (-1.860, 0.748),
    (-1.550, 0.790),
    (-1.260, 0.822),
    (-1.069, 0.826),  # rear SC fender peak (1,652 mm total!)
    (-0.820, 0.815),
    (-0.520, 0.768),
    (-0.200, 0.748),  # door mid
    ( 0.300, 0.746),
    ( 0.680, 0.752),
    ( 0.940, 0.784),
    ( 1.199, 0.796),  # front fender peak
    ( 1.480, 0.788),
    ( 1.760, 0.762),
    ( 1.940, 0.724),
    ( 2.020, 0.682),
]

# Lower sill half-width (tuck-in below widest point)
LOWER_HALF_W = [
    (-2.020, 0.625),
    (-1.600, 0.708),
    (-1.069, 0.730),
    (-0.400, 0.682),
    ( 0.400, 0.680),
    ( 1.199, 0.715),
    ( 1.760, 0.685),
    ( 2.020, 0.620),
]

# Raised front fender crest height (iconic 911 tubular fender barrels!)
FENDER_FRONT_Z = [
    ( 0.620, 0.834),
    ( 0.860, 0.838),
    ( 1.120, 0.836),
    ( 1.360, 0.826),
    ( 1.620, 0.808),
    ( 1.840, 0.780),
    ( 1.945, 0.755),  # just behind H4 headlight ring
]

# Cabin greenhouse top half-width (tapers inward toward roof)
ROOF_HALF_W = [
    (-1.350, 0.600),
    (-1.000, 0.568),
    (-0.680, 0.535),
    (-0.300, 0.520),
    ( 0.080, 0.518),
    ( 0.300, 0.526),
    ( 0.560, 0.585),
    ( 0.805, 0.648),
]

# Rear haunch crest height (swells gently above beltline around rear wheel)
def rear_haunch_height(x, abs_y):
    dx = x - REAR_AXLE_X
    bell_x = math.exp(-(dx * dx) / (0.50 * 0.50))
    bell_y = smoothstep(0.45, 0.71, abs_y)
    return 0.048 * bell_x * bell_y

def bottom_z_at(x):
    if x < -1.80:
        return 0.255 + 0.045 * smoothstep(-1.80, -2.04, x)
    if x > 1.72:
        return 0.200 + 0.035 * smoothstep(1.72, 2.02, x)
    return 0.148

def wheel_arch_lift(x):
    """Returns min Z allowed on side skin to form clean circular wheel arch cutouts."""
    z_min = bottom_z_at(x)
    # Front arch
    df = x - FRONT_AXLE_X
    if abs(df) < ARCH_R_F:
        zf = WHEEL_Z + math.sqrt(max(0.0, ARCH_R_F * ARCH_R_F - df * df))
        z_min = max(z_min, zf)
    # Rear arch
    dr = x - REAR_AXLE_X
    if abs(dr) < ARCH_R_R:
        zr = WHEEL_Z + math.sqrt(max(0.0, ARCH_R_R * ARCH_R_R - dr * dr))
        z_min = max(z_min, zr)
    return z_min

def arch_flare_offset(x, z):
    """Crisp rolled wheel lip flare right around front/rear arches."""
    flare = 0.0
    for ax, ar in ((FRONT_AXLE_X, ARCH_R_F), (REAR_AXLE_X, ARCH_R_R)):
        d = math.hypot(x - ax, z - WHEEL_Z)
        if z > WHEEL_Z - 0.12 and d >= ar - 0.01 and d <= ar + 0.10:
            t = 1.0 - (d - ar) / 0.10
            t = clamp(t, 0.0, 1.0)
            flare = max(flare, 0.022 * t * t)
    return flare

# ---------------------------------------------------------------------------
# Blender Scene & Mesh Helpers
# ---------------------------------------------------------------------------
def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def get_or_create_material(mat_id):
    name, rgba, metallic, roughness, clearcoat = MAT_DEFS[mat_id]
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name=name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (rgba[0], rgba[1], rgba[2], 1.0)
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
        if "Coat Weight" in bsdf.inputs:
            bsdf.inputs["Coat Weight"].default_value = clearcoat
            bsdf.inputs["Coat Roughness"].default_value = 0.045
        if mat_id == MAT_GLASS:
            bsdf.inputs["Alpha"].default_value = rgba[3]
            if "IOR" in bsdf.inputs:
                bsdf.inputs["IOR"].default_value = 1.52
        elif mat_id == MAT_HEADLIGHT_LENS:
            if "Emission Color" in bsdf.inputs:
                bsdf.inputs["Emission Color"].default_value = (1.0, 0.96, 0.88, 1.0)
                bsdf.inputs["Emission Strength"].default_value = 0.55
        elif mat_id == MAT_TAILLIGHT_RED:
            if "Emission Color" in bsdf.inputs:
                bsdf.inputs["Emission Color"].default_value = (0.95, 0.06, 0.05, 1.0)
                bsdf.inputs["Emission Strength"].default_value = 0.8
    return m

def make_obj(name, bm, mat_id, collection, smooth=True):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj["od_mat_id"] = int(mat_id)
    obj["od_part"] = name
    collection.objects.link(obj)
    obj.data.materials.append(get_or_create_material(mat_id))
    if smooth:
        for poly in obj.data.polygons:
            poly.use_smooth = True
    return obj

def loft_grid(bm, grid, closed_u=False, closed_v=False):
    """Create quad faces from 2D list of Vectors [rows][cols]."""
    nu = len(grid)
    nv = len(grid[0])
    verts = [[bm.verts.new(grid[i][j]) for j in range(nv)] for i in range(nu)]
    u_lim = nu if closed_u else nu - 1
    v_lim = nv if closed_v else nv - 1
    for i in range(u_lim):
        ni = (i + 1) % nu
        for j in range(v_lim):
            nj = (j + 1) % nv
            try:
                bm.faces.new((verts[i][j], verts[ni][j], verts[ni][nj], verts[i][nj]))
            except ValueError:
                pass
    return verts

def add_mirror_y(bm):
    """Duplicate existing faces mirrored across Y=0 with reversed winding."""
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    res = bmesh.ops.duplicate(bm, geom=geom)
    dup_verts = [e for e in res["geom"] if isinstance(e, bmesh.types.BMVert)]
    dup_faces = [e for e in res["geom"] if isinstance(e, bmesh.types.BMFace)]
    for v in dup_verts:
        v.co.y = -v.co.y
    bmesh.ops.reverse_faces(bm, faces=dup_faces)

def add_box(bm, center, size, rot_euler=(0, 0, 0), bevel=0.0):
    m = Matrix.Translation(center) @ Euler(rot_euler).to_matrix().to_4x4() @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    res = bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    verts = res["verts"]
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=2, affect='EDGES', clamp_overlap=True)
    return verts

def add_cylinder(bm, center, radius, depth, segs=32, axis='Y', radius2=None, cap=True):
    r2 = radius if radius2 is None else radius2
    if axis == 'Y':
        rot = Euler((math.pi * 0.5, 0, 0)).to_matrix().to_4x4()
    elif axis == 'X':
        rot = Euler((0, math.pi * 0.5, 0)).to_matrix().to_4x4()
    else:
        rot = Matrix.Identity(4)
    m = Matrix.Translation(center) @ rot
    return bmesh.ops.create_cone(
        bm, cap_ends=cap, cap_tris=False, segments=segs,
        radius1=radius, radius2=r2, depth=depth, matrix=m
    )

def add_tube_curve(bm, points, radius, segs=10, closed=False):
    """Sweep a circular tube along a 3D polyline."""
    rings = []
    n = len(points)
    for i, p in enumerate(points):
        if i == 0:
            t = (points[1] - p).normalized()
        elif i == n - 1:
            t = (p - points[i - 1]).normalized()
        else:
            t = (points[i + 1] - points[i - 1]).normalized()
        up = Vector((0, 0, 1)) if abs(t.z) < 0.92 else Vector((1, 0, 0))
        b = t.cross(up).normalized()
        u = b.cross(t).normalized()
        ring = []
        for s in range(segs):
            a = 2.0 * math.pi * s / segs
            ring.append(p + (u * math.cos(a) + b * math.sin(a)) * radius)
        rings.append(ring)
    loft_grid(bm, rings, closed_u=closed, closed_v=True)

# ---------------------------------------------------------------------------
# 1. Main Sculpted Lower Body Side Shell + Hood + Decklid + Rear Tail
# ---------------------------------------------------------------------------
def build_lower_body_side(col):
    """Build smooth continuous left+right sculpted lower flanks with circular wheel arch cutouts and closed front/rear returns."""
    bm = bmesh.new()
    n_seg = 104
    xs = [-2.020 + (4.000) * (i / n_seg) for i in range(n_seg + 1)]

    nz = 16
    grid = []
    for x in xs:
        z_bot = wheel_arch_lift(x)
        z_top = catmull_rom_table(BELTLINE_Z, x)
        if x > 0.65:
            z_top = max(z_top, catmull_rom_table(FENDER_FRONT_Z, x) - 0.058)
        w_mid = catmull_rom_table(BODY_HALF_W, x)
        w_bot = catmull_rom_table(LOWER_HALF_W, x)
        row = []
        for j in range(nz):
            t = j / (nz - 1)
            z = z_bot + (z_top - z_bot) * t
            bulge = math.sin(t * math.pi * 0.88)
            y = w_bot + (w_mid - w_bot) * bulge
            if t > 0.72:
                rt = (t - 0.72) / 0.28
                y -= rt * rt * 0.048
            if x < -0.45 and t > 0.35:
                y += 0.018 * smoothstep(-0.45, -1.07, x) * smoothstep(0.35, 0.75, t)
            y += arch_flare_offset(x, z)
            row.append(Vector((x, y, z)))
        grid.append(row)

    loft_grid(bm, grid)
    # Inward rolled fender arch lip (returns into dark wheel well)
    lip_grid = [[grid[i][0], Vector((xs[i], grid[i][0].y - 0.042, grid[i][0].z - 0.006))] for i in range(len(xs))]
    loft_grid(bm, lip_grid)

    # Smoothly close front flank corner inward (behind bumper bellows)
    front_col = grid[-1]
    f_cap = [[front_col[j], Vector((front_col[j].x - 0.025, front_col[j].y - 0.14, front_col[j].z))] for j in range(nz)]
    loft_grid(bm, f_cap)

    # Smoothly close rear flank corner inward (behind taillight panel & bellows)
    rear_col = grid[0]
    r_cap = [[Vector((rear_col[j].x + 0.032, rear_col[j].y - 0.14, rear_col[j].z)), rear_col[j]] for j in range(nz)]
    loft_grid(bm, r_cap)

    add_mirror_y(bm)
    return make_obj("Body_Flanks", bm, MAT_BODY_PAINT, col, smooth=True)

def build_front_fender_barrels(col):
    """Iconic 911 raised tubular front fender barrels, locked seamlessly to hood seam & terminating cleanly behind H4 headlight."""
    bm = bmesh.new()
    xs = [0.64 + (1.965 - 0.64) * (i / 38) for i in range(39)]
    nt = 20
    grid = []
    for x in xs:
        z_crest = catmull_rom_table(FENDER_FRONT_Z, x)
        # Match exact hood edge height seamlessly (zero gaps, zero cowl spike!)
        y_inner = hood_half_w(max(x, 0.805)) if x >= 0.805 else (0.648 - 0.156 * smoothstep(0.64, 0.805, x))
        zc = catmull_rom_table(CENTER_TOP_Z, max(x, 0.805))
        z_hood_edge = zc - 0.016 - 0.018 * smoothstep(1.91, 1.995, max(x, 0.805))
        if x < 0.805:
            z_hood_edge = catmull_rom_table(BELTLINE_Z, x) - 0.010

        # Blend fender crest smoothly down to cowl right at windshield base (eliminates triangular spikes!)
        cowl_blend = smoothstep(0.64, 0.90, x)
        z_crest_eff = z_hood_edge * (1.0 - cowl_blend) + z_crest * cowl_blend + 0.008 * cowl_blend

        w_outer = catmull_rom_table(BODY_HALF_W, x) - 0.048
        z_shoulder = max(catmull_rom_table(BELTLINE_Z, x), z_crest - 0.058)
        row = []
        for j in range(nt):
            t = j / (nt - 1)  # 0 = locked inner hood seam, 1 = outer side shoulder
            if t < 0.36:
                u = t / 0.36
                peak_y = y_inner + (w_outer - y_inner) * 0.44
                y = y_inner + (peak_y - y_inner) * u
                z = z_hood_edge + (z_crest_eff - z_hood_edge) * math.sin(u * math.pi * 0.5)
            else:
                u = (t - 0.36) / 0.64
                ang = u * math.pi * 0.5
                peak_y = y_inner + (w_outer - y_inner) * 0.44
                y = peak_y + (w_outer - peak_y) * math.sin(ang)
                z = z_shoulder + (z_crest_eff - z_shoulder) * math.cos(ang)
            row.append(Vector((x, y, z)))
        grid.append(row)
    loft_grid(bm, grid)

    # Close front face of headlight fender barrel slightly BEHIND the H4 chrome bezel!
    end_row = grid[-1]
    cap_grid = []
    for j in range(nt):
        p = end_row[j]
        cap_grid.append([
            p,
            Vector((p.x - 0.004, p.y, min(p.z, 0.525))),
            Vector((p.x - 0.024, p.y, 0.445)),
        ])
    loft_grid(bm, cap_grid)

    # Sculpted rounded headlight bucket housing blending barrel to chrome bezel
    add_cylinder(bm, (1.910, 0.595, 0.642), radius=0.114, depth=0.115, segs=28, axis='X', radius2=0.106, cap=True)

    add_mirror_y(bm)
    return make_obj("Body_FrontFenders", bm, MAT_BODY_PAINT, col, smooth=True)

def build_hood_and_decklid(col):
    """Low sloping front luggage hood + clean SC sloping rear engine decklid (NO Turbo wing!)."""
    bm = bmesh.new()
    # --- Front Hood (X = 0.805 .. 1.995) ---
    hx = [0.805 + (1.995 - 0.805) * (i / 28) for i in range(29)]
    hy_n = 15
    hgrid = []
    for x in hx:
        zc = catmull_rom_table(CENTER_TOP_Z, x)
        hw = hood_half_w(x)
        row = []
        for j in range(hy_n):
            v = (j / (hy_n - 1)) * 2.0 - 1.0  # -1..1
            y = v * hw
            crown = -0.016 * (v * v) + 0.004 * (1.0 - v * v) * smoothstep(0.85, 1.85, x)
            lip = -0.018 * smoothstep(1.91, 1.995, x)
            row.append(Vector((x, y, zc + crown + lip)))
        hgrid.append(row)
    loft_grid(bm, hgrid)

    # --- Front Valance / Nose Panel under hood between fenders (X = 1.94 .. 2.02) ---
    vgrid = []
    for i in range(8):
        t = i / 7.0
        z = 0.215 + (0.542 - 0.215) * t
        x = 1.965 + 0.042 * math.sin(t * math.pi * 0.72)
        row = []
        for j in range(19):
            v = (j / 18.0) * 2.0 - 1.0
            y = v * 0.735
            xb = x - 0.056 * (v * v)
            row.append(Vector((xb, y, z)))
        vgrid.append(row)
    loft_grid(bm, vgrid)

    # --- Sloping Rear Engine Decklid (X = -1.985 .. -1.280) ---
    dx = [-1.985 + (-1.280 - (-1.985)) * (i / 24) for i in range(25)]
    dgrid = []
    for x in dx:
        zc = catmull_rom_table(CENTER_TOP_Z, x)
        hw = deck_half_w(x)
        row = []
        for j in range(15):
            v = (j / 14.0) * 2.0 - 1.0
            y = v * hw
            crown = -0.018 * (v * v)
            row.append(Vector((x, y, zc + crown)))
        dgrid.append(row)
    loft_grid(bm, dgrid)

    # --- Rear Fender Upper Shoulders blending smoothly behind pointed teardrop quarter window ---
    for sign in (1.0, -1.0):
        sgrid = []
        rx = [-2.01 + (-0.98 - (-2.01)) * (i / 30) for i in range(31)]
        for x in rx:
            zc = catmull_rom_table(CENTER_TOP_Z, x)
            zb = catmull_rom_table(BELTLINE_Z, x)
            if x < -1.28:
                hw_in = deck_half_w(x)
                z_in = zc - 0.018
            else:
                hw_in = catmull_rom_table(ROOF_HALF_W, x) - 0.042
                z_in = zc - 0.028
            hw_out = catmull_rom_table(BODY_HALF_W, x) - 0.050
            row = []
            for j in range(14):
                t = j / 13.0
                y = sign * (hw_in + (hw_out - hw_in) * t)
                if x < -1.28:
                    haunch = rear_haunch_height(x, abs(y))
                    z = z_in + (zb - z_in) * (t * t) + haunch * math.sin(t * math.pi)
                else:
                    # Keep sail panel cleanly BELOW/BEHIND the curved rear window arch (no vertical step!)
                    z = z_in + (zb - z_in) * (t * t * 0.85 + t * 0.15)
                row.append(Vector((x, y, z)))
            if sign < 0:
                row.reverse()
            sgrid.append(row)
        loft_grid(bm, sgrid)

    # --- Rear Tail Panel (meets decklid trailing edge cleanly, tucked slightly inside taillights!) ---
    rgrid = []
    for i in range(10):
        t = i / 9.0
        z = 0.215 + (0.646 - 0.215) * t
        x = -2.002 + 0.022 * t
        row = []
        for j in range(23):
            v = (j / 22.0) * 2.0 - 1.0
            y = v * 0.700
            xb = x + 0.068 * (v * v)
            row.append(Vector((xb, y, z)))
        rgrid.append(row)
    loft_grid(bm, rgrid)

    # --- Windshield cowl panel ---
    cgrid = []
    for i in range(4):
        t = i / 3.0
        x = 0.765 + 0.065 * t
        zc = 0.840 - 0.012 * t
        row = []
        for j in range(17):
            v = (j / 16.0) * 2.0 - 1.0
            y = v * 0.675
            row.append(Vector((x - 0.025 * (v * v), y, zc - 0.012 * (v * v))))
        cgrid.append(row)
    loft_grid(bm, cgrid)

    return make_obj("Body_HoodDeck", bm, MAT_BODY_PAINT, col, smooth=True)

def build_greenhouse_and_pillars(col):
    """Distinctive curved 911 fastback roofline, thin A-pillars, B-pillars, wide C-pillars, window trim & flush curved glass."""
    bm_paint = bmesh.new()
    bm_trim = bmesh.new()
    bm_glass = bmesh.new()

    # --- Curved Roof Panel (X = -0.82 .. +0.34) ---
    rxs = [-0.82 + (0.34 - (-0.82)) * (i / 28) for i in range(29)]
    rgrid = []
    for x in rxs:
        zc = catmull_rom_table(CENTER_TOP_Z, x)
        hw = catmull_rom_table(ROOF_HALF_W, x)
        row = []
        for j in range(17):
            v = (j / 16.0) * 2.0 - 1.0
            y = v * hw
            # Authentic transverse dome of the 911 steel roof
            dome = -0.044 * (v * v) - 0.010 * (v ** 4)
            # Subtle curvature forward/back around windshield header
            row.append(Vector((x - 0.018 * (v * v), y, zc + dome)))
        rgrid.append(row)
    loft_grid(bm_paint, rgrid)

    # --- Curved Windshield Glass (X = 0.315 .. 0.805) ---
    wxs = [0.315 + (0.805 - 0.315) * (i / 14) for i in range(15)]
    wgrid = []
    for x in wxs:
        zc = catmull_rom_table(CENTER_TOP_Z, x)
        hw = catmull_rom_table(ROOF_HALF_W, x) - 0.018
        row = []
        for j in range(15):
            v = (j / 14.0) * 2.0 - 1.0
            y = v * hw
            curve_x = -0.068 * (v * v)
            curve_z = -0.022 * (v * v)
            row.append(Vector((x + curve_x, y, zc + curve_z)))
        wgrid.append(row)
    loft_grid(bm_glass, wgrid)

    # --- Curved Fastback Rear Window Glass (X = -1.27 .. -0.78) ---
    bxs = [-1.27 + (-0.78 - (-1.27)) * (i / 14) for i in range(15)]
    bgrid = []
    for x in bxs:
        zc = catmull_rom_table(CENTER_TOP_Z, x)
        hw = catmull_rom_table(ROOF_HALF_W, x) - 0.042
        row = []
        for j in range(15):
            v = (j / 14.0) * 2.0 - 1.0
            y = v * hw
            curve_x = 0.065 * (v * v)
            curve_z = -0.026 * (v * v)
            row.append(Vector((x + curve_x, y, zc + curve_z)))
        bgrid.append(row)
    loft_grid(bm_glass, bgrid)

    # --- Side Windows (Door glass + classic pointed rear quarter window!) ---
    for sign in (1.0, -1.0):
        # Continuous side daylight opening curve X: -1.16 (sharp point!) to +0.72 (A-pillar base)
        sxs = [-1.14 + (0.71 - (-1.14)) * (i / 36) for i in range(37)]
        sgrid = []
        top_edge = []
        bot_edge = []
        for x in sxs:
            # Top arch drops cleanly into rear pointed tip at x = -1.14
            z_roof_edge = catmull_rom_table(CENTER_TOP_Z, x) - 0.050
            z_belt = catmull_rom_table(BELTLINE_Z, x)
            if x < -0.55:
                # Iconic 911 quarter window sweeps down to a rounded point behind B-pillar
                t = smoothstep(-1.14, -0.55, x)
                z_top = z_belt + 0.012 + (z_roof_edge - (z_belt + 0.012)) * math.pow(t, 0.72)
                z_bot = z_belt + 0.032 * (1.0 - t)
            else:
                z_top = z_roof_edge
                z_bot = z_belt + 0.008
            if z_top < z_bot + 0.010:
                z_top = z_bot + 0.010
            y_roof = catmull_rom_table(ROOF_HALF_W, x) - 0.006
            y_belt = catmull_rom_table(BODY_HALF_W, x) - 0.054
            row = []
            for k in range(6):
                tk = k / 5.0
                z = z_bot + (z_top - z_bot) * tk
                y = sign * (y_belt + (y_roof - y_belt) * tk - 0.010)
                row.append(Vector((x, y, z)))
            if sign < 0:
                row.reverse()
            sgrid.append(row)
            bot_edge.append(Vector((x, sign * (y_belt - 0.004), z_bot)))
            top_edge.append(Vector((x, sign * (y_roof - 0.002), z_top)))
        loft_grid(bm_glass, sgrid)

        # Black anodized window surround gasket (top arch, bottom sill, front/rear join)
        add_tube_curve(bm_trim, bot_edge, 0.012, segs=8)
        add_tube_curve(bm_trim, top_edge, 0.012, segs=8)

        # Thin painted A-pillar bridging windshield outer edge to door glass front
        a_pts_in = []
        a_pts_out = []
        for i in range(10):
            t = i / 9.0
            x = 0.805 + (0.315 - 0.805) * t
            z = catmull_rom_table(CENTER_TOP_Z, x)
            hw = catmull_rom_table(ROOF_HALF_W, x)
            a_pts_in.append(Vector((x - 0.055, sign * (hw - 0.022), z - 0.018)))
            a_pts_out.append(Vector((x - 0.095, sign * (hw + 0.022), z - 0.036)))
        add_tube_curve(bm_paint, [0.5 * (a + b) for a, b in zip(a_pts_in, a_pts_out)], 0.026, segs=10)
        # Windshield perimeter black rubber seal
        add_tube_curve(bm_trim, a_pts_in, 0.012, segs=8)

        # Black vertical B-pillar divider (between door window & quarter window)
        bx_bot = -0.27
        bx_top = -0.20
        bp_bot = Vector((bx_bot, sign * (catmull_rom_table(BODY_HALF_W, bx_bot) - 0.056), catmull_rom_table(BELTLINE_Z, bx_bot) + 0.006))
        bp_top = Vector((bx_top, sign * (catmull_rom_table(ROOF_HALF_W, bx_top) - 0.006), catmull_rom_table(CENTER_TOP_Z, bx_top) - 0.048))
        add_tube_curve(bm_trim, [bp_bot, bp_top], 0.016, segs=8)

        # Vent window subtle divider bar near front of door glass
        vx_bot = 0.56
        vx_top = 0.44
        vp_bot = Vector((vx_bot, sign * (catmull_rom_table(BODY_HALF_W, vx_bot) - 0.058), catmull_rom_table(BELTLINE_Z, vx_bot) + 0.008))
        vp_top = Vector((vx_top, sign * (catmull_rom_table(ROOF_HALF_W, vx_top) - 0.012), catmull_rom_table(CENTER_TOP_Z, vx_top) - 0.052))
        add_tube_curve(bm_trim, [vp_bot, vp_top], 0.008, segs=6)

        # Roof edge header rail smoothly capping door/quarter glass arc
        header_pts = []
        for i in range(20):
            t = i / 19.0
            x = 0.34 + (-0.82 - 0.34) * t
            z = catmull_rom_table(CENTER_TOP_Z, x) - 0.036
            y = sign * (catmull_rom_table(ROOF_HALF_W, x) - 0.004)
            header_pts.append(Vector((x, y, z)))
        add_tube_curve(bm_paint, header_pts, 0.022, segs=10)

        # Roof rain-gutter drip rail (iconic 911 crisp dark anodized arc)
        drip_pts = []
        for i in range(20):
            t = i / 19.0
            x = 0.34 + (-1.12 - 0.34) * t
            z = catmull_rom_table(CENTER_TOP_Z, x) - 0.044
            if x < -0.58:
                z -= 0.022 * smoothstep(-0.58, -1.12, x)
            y = sign * (catmull_rom_table(ROOF_HALF_W, x) + 0.004)
            drip_pts.append(Vector((x, y, z)))
        add_tube_curve(bm_trim, drip_pts, 0.0065, segs=6)

    # Windshield top/bottom black trim seals
    for x0 in (0.315, 0.805):
        pts = []
        zc = catmull_rom_table(CENTER_TOP_Z, x0)
        hw = catmull_rom_table(ROOF_HALF_W, x0) - 0.018
        for j in range(15):
            v = (j / 14.0) * 2.0 - 1.0
            pts.append(Vector((x0 - 0.068 * v * v, v * hw, zc - 0.022 * v * v)))
        add_tube_curve(bm_trim, pts, 0.013, segs=8)

    # Rear glass perimeter black trim seal
    for x0 in (-1.27, -0.78):
        pts = []
        zc = catmull_rom_table(CENTER_TOP_Z, x0)
        hw = catmull_rom_table(ROOF_HALF_W, x0) - 0.042
        for j in range(15):
            v = (j / 14.0) * 2.0 - 1.0
            pts.append(Vector((x0 + 0.065 * v * v, v * hw, zc - 0.026 * v * v)))
        add_tube_curve(bm_trim, pts, 0.013, segs=8)
    for sign in (1.0, -1.0):
        pts = []
        for i in range(12):
            t = i / 11.0
            x = -1.27 + (-0.78 - (-1.27)) * t
            zc = catmull_rom_table(CENTER_TOP_Z, x)
            hw = catmull_rom_table(ROOF_HALF_W, x) - 0.042
            pts.append(Vector((x + 0.065, sign * hw, zc - 0.026)))
        add_tube_curve(bm_trim, pts, 0.013, segs=8)

    # Twin black windshield wipers resting on windshield base
    for y_base, angle_z in ((0.30, -0.22), (-0.12, -0.18)):
        p0 = Vector((0.77, y_base, 0.855))
        p1 = Vector((0.68, y_base - 0.34, 0.905))
        add_tube_curve(bm_trim, [p0, p1], 0.008, segs=6)

    o1 = make_obj("Body_Greenhouse", bm_paint, MAT_BODY_PAINT, col, smooth=True)
    o2 = make_obj("Trim_Windows", bm_trim, MAT_TRIM_BLACK, col, smooth=True)
    o3 = make_obj("Glass_Windows", bm_glass, MAT_GLASS, col, smooth=True)
    return o1, o2, o3

# ---------------------------------------------------------------------------
# 2. Impact Bumpers, Rubber Impact Strips, Pleated Accordion Bellows, Valance
# ---------------------------------------------------------------------------
def build_bumpers(col):
    bm_paint = bmesh.new()
    bm_rubber = bmesh.new()

    # --- FRONT IMPACT BUMPER (curved aluminum blade X = 1.94 .. 2.145) ---
    fb_grid = []
    # Cross section profile: front bottom -> front face -> top deck -> back edge
    prof_f = [(0.0, 0.295), (0.045, 0.305), (0.055, 0.365), (0.052, 0.435), (0.032, 0.456), (-0.095, 0.460)]
    for j in range(25):
        v = (j / 24.0) * 2.0 - 1.0
        y = v * 0.725
        # Smooth wrap-around nose plan curve
        curve_x = 2.088 - 0.140 * (v * v) - 0.045 * (v ** 4)
        row = []
        for dx, z in prof_f:
            row.append(Vector((curve_x + dx, y, z)))
        fb_grid.append(row)
    loft_grid(bm_paint, fb_grid)

    # Front black rubber impact strip spanning the bumper blade
    fr_pts = []
    for j in range(25):
        v = (j / 24.0) * 2.0 - 1.0
        y = v * 0.735
        x = 2.145 - 0.140 * (v * v) - 0.045 * (v ** 4)
        fr_pts.append(Vector((x, y, 0.398)))
    # Build rectangular rubber strip along curve
    r_grid = []
    for p in fr_pts:
        r_grid.append([
            p + Vector((-0.032, 0, -0.028)),
            p + Vector(( 0.012, 0, -0.024)),
            p + Vector(( 0.012, 0,  0.024)),
            p + Vector((-0.032, 0,  0.028)),
        ])
    loft_grid(bm_rubber, r_grid, closed_v=True)

    # Front lower black rubber chin spoiler lip
    lip_grid = []
    for j in range(23):
        v = (j / 22.0) * 2.0 - 1.0
        y = v * 0.69
        x = 2.025 - 0.125 * (v * v)
        lip_grid.append([
            Vector((x - 0.075, y, 0.175)),
            Vector((x + 0.015, y, 0.175)),
            Vector((x + 0.010, y, 0.255)),
            Vector((x - 0.075, y, 0.255)),
        ])
    loft_grid(bm_rubber, lip_grid, closed_v=True)

    # --- REAR IMPACT BUMPER (curved aluminum blade X = -1.96 .. -2.146) ---
    rb_grid = []
    prof_r = [(0.0, 0.310), (-0.042, 0.318), (-0.052, 0.382), (-0.048, 0.448), (-0.028, 0.470), (0.095, 0.472)]
    for j in range(25):
        v = (j / 24.0) * 2.0 - 1.0
        y = v * 0.745
        curve_x = -2.092 + 0.145 * (v * v) + 0.042 * (v ** 4)
        row = []
        for dx, z in prof_r:
            row.append(Vector((curve_x + dx, y, z)))
        rb_grid.append(row)
    loft_grid(bm_paint, rb_grid)

    # Rear thick black rubber impact strip (split cleanly around license plate bay between bumperettes!)
    for sign in (1.0, -1.0):
        rr_grid = []
        for j in range(10):
            v = sign * (0.375 + (1.0 - 0.375) * (j / 9.0))
            y = v * 0.755
            x = -2.144 + 0.145 * (v * v) + 0.042 * (v ** 4)
            p = Vector((x, y, 0.405))
            rr_grid.append([
                p + Vector(( 0.032, 0, -0.028)),
                p + Vector((-0.014, 0, -0.024)),
                p + Vector((-0.014, 0,  0.024)),
                p + Vector(( 0.032, 0,  0.028)),
            ])
        loft_grid(bm_rubber, rr_grid, closed_v=True)

    # Twin vertical rear rubber bumperettes flanking license plate
    for sign in (1.0, -1.0):
        add_box(bm_rubber, (-2.125, sign * 0.285, 0.405), (0.088, 0.090, 0.188), bevel=0.016)

    # --- PLEATED ACCORDION RUBBER BELLOWS (signature G-series feature!) ---
    for sign in (1.0, -1.0):
        # Front accordion bellows (proud enough to show crisp pleated ribs around bumper corner!)
        for pleat in range(5):
            px = 1.882 - pleat * 0.024
            r_scale = 1.0 if pleat % 2 == 0 else 0.78
            add_box(bm_rubber, (px, sign * 0.724, 0.376), (0.020, 0.062 * r_scale, 0.146), bevel=0.004)
        # Rear accordion bellows (proud enough to show crisp pleated ribs around rear haunch!)
        for pleat in range(5):
            px = -1.898 + pleat * 0.024
            r_scale = 1.0 if pleat % 2 == 0 else 0.78
            add_box(bm_rubber, (px, sign * 0.742, 0.386), (0.020, 0.064 * r_scale, 0.152), bevel=0.004)

    # --- Side Rocker Panel Black Rubber Trim Strips (between arches) ---
    for sign in (1.0, -1.0):
        add_box(bm_rubber, (0.065, sign * 0.706, 0.186), (1.490, 0.038, 0.052), bevel=0.008)

    o1 = make_obj("Bumpers_Paint", bm_paint, MAT_BODY_PAINT, col, smooth=True)
    o2 = make_obj("Bumpers_Rubber", bm_rubber, MAT_RUBBER, col, smooth=True)
    return o1, o2

# ---------------------------------------------------------------------------
# 3. Lights, Reflector Bar, Engine Grille, Mirrors, Handles, Panel Seams, Exhaust
# ---------------------------------------------------------------------------
def build_lights_and_details(col):
    bm_chrome = bmesh.new()
    bm_head_lens = bmesh.new()
    bm_amber = bmesh.new()
    bm_red_ref = bmesh.new()
    bm_tail_red = bmesh.new()
    bm_trim = bmesh.new()
    bm_mirrors = bmesh.new()
    bm_exhaust = bmesh.new()
    bm_crest = bmesh.new()
    bm_plate = bmesh.new()

    for sign in (1.0, -1.0):
        # --- Iconic Circular H4 Headlights proud & clean at front tip of raised fender barrels ---
        hx, hy, hz = 1.982, sign * 0.595, 0.642
        tilt = Euler((0, math.radians(-14.0), sign * math.radians(4.0))).to_matrix().to_4x4()
        # Chrome outer bezel torus ring
        segs_u, segs_v = 28, 12
        R_maj, R_min = 0.104, 0.017
        ring_grid = []
        for i in range(segs_u):
            a = 2.0 * math.pi * i / segs_u
            row = []
            for j in range(segs_v):
                b = 2.0 * math.pi * j / segs_v
                p_loc = Vector((
                    R_min * math.sin(b),
                    (R_maj + R_min * math.cos(b)) * math.cos(a),
                    (R_maj + R_min * math.cos(b)) * math.sin(a),
                ))
                row.append(Vector((hx, hy, hz)) + (tilt @ p_loc))
            ring_grid.append(row)
        loft_grid(bm_chrome, ring_grid, closed_u=True, closed_v=True)

        # Slightly convex H4 glass headlight lens
        l_rings = []
        for ri in range(1, 6):
            rf = ri / 5.0
            rad = 0.098 * rf
            bulge = 0.022 * (1.0 - rf * rf)
            ring = []
            for j in range(24):
                a = 2.0 * math.pi * j / 24
                p_loc = Vector((bulge + 0.004, rad * math.cos(a), rad * math.sin(a)))
                ring.append(Vector((hx, hy, hz)) + (tilt @ p_loc))
            l_rings.append(ring)
        loft_grid(bm_head_lens, l_rings, closed_v=True)
        # Center lens cap face
        cap_vs = [bm_head_lens.verts.new(p) for p in l_rings[0]]
        bm_head_lens.faces.new(cap_vs)

        # --- Front Bumper Amber Turn Signal Lenses ---
        add_box(bm_amber, (2.092, sign * 0.505, 0.340), (0.044, 0.165, 0.046),
                rot_euler=(0, 0, sign * math.radians(-16.0)), bevel=0.006)
        # Subtle foglight dark recess beneath front bumper
        add_box(bm_trim, (2.025, sign * 0.440, 0.252), (0.036, 0.115, 0.044),
                rot_euler=(0, 0, sign * math.radians(-14.0)), bevel=0.005)

        # --- Rear Wrap-Around Taillights (red brake/tail + outer amber turn, fully clear of tail panel) ---
        add_box(bm_tail_red, (-2.018, sign * 0.530, 0.515), (0.062, 0.195, 0.072),
                rot_euler=(0, 0, sign * math.radians(13.0)), bevel=0.007)
        add_box(bm_amber, (-1.985, sign * 0.668, 0.515), (0.064, 0.102, 0.070),
                rot_euler=(0, 0, sign * math.radians(24.0)), bevel=0.007)
        # Crisp black housing dividers on taillights
        for dy in (0.435, 0.620, 0.718):
            dx = -2.036 + 0.068 * ((dy / 0.725) ** 2)
            add_box(bm_trim, (dx, sign * dy, 0.515), (0.068, 0.011, 0.078))

        # --- Body-Colored "Flag" Exterior Mirrors on curved black stalks ---
        mx, my, mz = 0.545, sign * 0.818, 0.892
        add_box(bm_mirrors, (mx, my, mz), (0.095, 0.155, 0.092),
                rot_euler=(0, 0, sign * math.radians(12.0)), bevel=0.018)
        # Mirror glass insert (facing rear)
        add_box(bm_chrome, (mx - 0.045, my, mz), (0.010, 0.132, 0.074),
                rot_euler=(0, 0, sign * math.radians(12.0)))
        # Black mirror stalk base anchored cleanly to door shoulder
        add_box(bm_trim, (mx + 0.010, sign * 0.735, 0.848), (0.065, 0.068, 0.045),
                rot_euler=(sign * math.radians(28.0), 0, 0), bevel=0.008)

        # --- Period Black Anodized Door Handles ---
        add_box(bm_trim, (-0.185, sign * 0.742, 0.742), (0.145, 0.028, 0.026), bevel=0.005)
        add_box(bm_trim, (-0.238, sign * 0.750, 0.742), (0.026, 0.018, 0.018), bevel=0.004)

        # --- Recessed Door / Hood / Decklid Panel Seams (thin crisp dark curves) ---
        # Front door seam
        ds_f = [
            Vector((0.66, sign * 0.748, 0.815)),
            Vector((0.67, sign * 0.766, 0.650)),
            Vector((0.66, sign * 0.748, 0.440)),
            Vector((0.64, sign * 0.715, 0.235)),
        ]
        add_tube_curve(bm_trim, ds_f, 0.0040, segs=5)
        # Rear door seam (sweeps smoothly along SC arch lead!)
        ds_r = [
            Vector((-0.36, sign * 0.750, 0.835)),
            Vector((-0.38, sign * 0.772, 0.660)),
            Vector((-0.44, sign * 0.756, 0.450)),
            Vector((-0.52, sign * 0.720, 0.235)),
        ]
        add_tube_curve(bm_trim, ds_r, 0.0040, segs=5)
        # Front hood left/right seam line
        hs = []
        for i in range(14):
            t = i / 13.0
            x = 0.81 + (1.97 - 0.81) * t
            hw = hood_half_w(x)
            z = catmull_rom_table(CENTER_TOP_Z, x) - 0.012
            hs.append(Vector((x, sign * hw, z)))
        add_tube_curve(bm_trim, hs, 0.0038, segs=5)
        # Rear decklid left/right seam line
        dls = []
        for i in range(12):
            t = i / 11.0
            x = -1.29 + (-1.97 - (-1.29)) * t
            hw = deck_half_w(x)
            z = catmull_rom_table(CENTER_TOP_Z, x) - 0.014
            dls.append(Vector((x, sign * hw, z)))
        add_tube_curve(bm_trim, dls, 0.0038, segs=5)

    # Front hood leading edge seam
    add_tube_curve(bm_trim, [Vector((1.985, (j/10.0*2-1)*0.44, 0.515)) for j in range(11)], 0.0042, segs=5)
    # Fuel filler door outline on front left fender
    ff_pts = []
    for i in range(16):
        a = 2.0 * math.pi * i / 16
        ff_pts.append(Vector((0.88 + 0.052 * math.cos(a), 0.770 + 0.002 * math.sin(a), 0.705 + 0.044 * math.sin(a))))
    add_tube_curve(bm_trim, ff_pts, 0.0032, segs=5, closed=True)

    # --- Signature Full-Width Red "PORSCHE" Rear Reflector Bar ---
    add_box(bm_red_ref, (-2.044, 0.0, 0.515), (0.052, 0.870, 0.068), bevel=0.006)
    # Subtle horizontal lens ribs & dark frame
    add_box(bm_trim, (-2.042, 0.0, 0.551), (0.056, 0.882, 0.009))
    add_box(bm_trim, (-2.042, 0.0, 0.479), (0.056, 0.882, 0.009))

    # --- Rear License Plate Panel (flush inside open rear bumper bay between twin rubber bumperettes!) ---
    add_box(bm_plate, (-2.142, 0.0, 0.395), (0.014, 0.330, 0.124), bevel=0.004)
    add_box(bm_trim, (-2.136, 0.0, 0.395), (0.012, 0.350, 0.140), bevel=0.005)
    # Front Porsche hood crest badge
    add_box(bm_crest, (1.895, 0.0, 0.580), (0.048, 0.036, 0.008),
            rot_euler=(0, math.radians(20.0), 0), bevel=0.003)

    # --- Rear Decklid Slotted Engine Ventilation Grille (14 crisp black louvers!) ---
    add_box(bm_trim, (-1.535, 0.0, 0.816), (0.285, 0.680, 0.024),
            rot_euler=(0, math.radians(-19.5), 0), bevel=0.004)
    for si in range(13):
        tx = (si / 12.0) - 0.5
        gx = -1.535 + tx * 0.255
        gz = catmull_rom_table(CENTER_TOP_Z, gx) + 0.006
        add_box(bm_trim, (gx, 0.0, gz), (0.010, 0.640, 0.016),
                rot_euler=(0, math.radians(-19.5), 0))

    # --- Single Circular Left-Side Exhaust Tailpipe ---
    ex_x, ex_y, ex_z = -2.065, 0.485, 0.228
    # Outer pipe barrel
    add_cylinder(bm_exhaust, (ex_x, ex_y, ex_z), radius=0.036, depth=0.22, segs=24, axis='X', cap=False)
    # Rolled lip
    add_cylinder(bm_exhaust, (ex_x - 0.105, ex_y, ex_z), radius=0.039, depth=0.018, segs=24, axis='X', cap=False)
    # Dark interior exhaust bore
    add_cylinder(bm_trim, (ex_x - 0.04, ex_y, ex_z), radius=0.030, depth=0.14, segs=20, axis='X', cap=True)

    # Exact exhaust tip anchor exported for live Metal particle emitter!
    exhaust_anchor = (ex_x - 0.125, ex_y, ex_z)

    make_obj("Headlight_Bezels", bm_chrome, MAT_CHROME, col, smooth=True)
    make_obj("Headlight_Lenses", bm_head_lens, MAT_HEADLIGHT_LENS, col, smooth=True)
    make_obj("Lights_Amber", bm_amber, MAT_AMBER_LIGHT, col, smooth=True)
    make_obj("Rear_ReflectorBar", bm_red_ref, MAT_RED_REFLECTOR, col, smooth=True)
    make_obj("Taillights_Red", bm_tail_red, MAT_TAILLIGHT_RED, col, smooth=True)
    make_obj("Trim_Details", bm_trim, MAT_TRIM_BLACK, col, smooth=True)
    make_obj("Mirrors_Paint", bm_mirrors, MAT_BODY_PAINT, col, smooth=True)
    make_obj("Exhaust_Pipe", bm_exhaust, MAT_EXHAUST, col, smooth=True)
    make_obj("Crest_Badge", bm_crest, MAT_CREST_GOLD, col, smooth=True)
    make_obj("License_Plate", bm_plate, MAT_LICENSE_PLATE, col, smooth=True)
    return exhaust_anchor

# ---------------------------------------------------------------------------
# 4. Dark Interior Cabin, Underbody Floor Pan & Inner Wheel Wells
# ---------------------------------------------------------------------------
def build_interior_and_underbody(col):
    bm_int = bmesh.new()
    bm_ub = bmesh.new()

    # Cabin tub floor + dashboard cowling + low seat silhouettes visible through glass
    add_box(bm_int, (-0.12, 0.0, 0.44), (1.75, 1.18, 0.36))
    # Dashboard top binnacle
    add_box(bm_int, (0.56, 0.0, 0.80), (0.40, 1.24, 0.18), bevel=0.03)
    # Classic 3-spoke steering wheel on driver side (+Y)
    sw_c = Vector((0.36, 0.34, 0.80))
    sw_tilt = Euler((0, math.radians(-22.0), 0)).to_matrix().to_4x4()
    sw_ring = []
    for i in range(20):
        a = 2.0 * math.pi * i / 20
        row = []
        for j in range(8):
            b = 2.0 * math.pi * j / 8
            p = Vector((0.015 * math.sin(b), (0.165 + 0.015 * math.cos(b)) * math.cos(a), (0.165 + 0.015 * math.cos(b)) * math.sin(a)))
            row.append(sw_c + (sw_tilt @ p))
        sw_ring.append(row)
    loft_grid(bm_int, sw_ring, closed_u=True, closed_v=True)
    # Bucket seats + headrests
    for sign in (1.0, -1.0):
        add_box(bm_int, (-0.10, sign * 0.33, 0.68), (0.14, 0.42, 0.42), rot_euler=(0, math.radians(-16.0), 0), bevel=0.03)
        add_box(bm_int, (-0.18, sign * 0.33, 0.96), (0.10, 0.22, 0.20), rot_euler=(0, math.radians(-10.0), 0), bevel=0.03)
    # Rear parcel shelf
    add_box(bm_int, (-0.98, 0.0, 0.78), (0.58, 1.12, 0.12))

    # Solid dark underbody floor pan so low camera angles never see hollow underside
    add_box(bm_ub, (-0.02, 0.0, 0.165), (3.85, 1.24, 0.055), bevel=0.01)
    # Rear engine muffler box tucked cleanly inside rear valance (not protruding below sill)
    add_cylinder(bm_ub, (-1.80, 0.10, 0.28), radius=0.082, depth=0.62, segs=18, axis='Y', cap=True)
    # Inner dark wheel arch drums so you never see through wheel wells!
    for ax, ar, tw in ((FRONT_AXLE_X, ARCH_R_F, FRONT_TIRE_W + 0.14), (REAR_AXLE_X, ARCH_R_R, REAR_TIRE_W + 0.16)):
        for sign in (1.0, -1.0):
            yc = sign * (0.675 - 0.10)
            # Half-cylinder arch liner
            lgrid = []
            for i in range(17):
                a = math.pi * i / 16.0
                px = ax + (ar - 0.010) * math.cos(a)
                pz = WHEEL_Z + (ar - 0.010) * math.sin(a)
                lgrid.append([
                    Vector((px, yc - sign * (tw * 0.72), pz)),
                    Vector((px, yc + sign * (tw * 0.72), pz)),
                ])
            loft_grid(bm_ub, lgrid)
            # Flat inboard splash bulkhead
            add_cylinder(bm_ub, (ax, sign * 0.48, WHEEL_Z + 0.04), radius=ar - 0.02, depth=0.04, segs=20, axis='Y', cap=True)

    make_obj("Interior_Dark", bm_int, MAT_INTERIOR, col, smooth=True)
    make_obj("Underbody_WheelWells", bm_ub, MAT_UNDERBODY, col, smooth=True)

# ---------------------------------------------------------------------------
# 5. Authentic 15-inch Forged Fuchs 5-Petal Alloy Wheels + Staggered Tires
# ---------------------------------------------------------------------------
def build_fuchs_wheel(name, center, tire_w, is_left, col):
    """Build wheel centered at origin, parented/offset to exact axle pivot for 3D spin & steering."""
    sign = 1.0 if is_left else -1.0
    hw = tire_w * 0.5
    bm_tire = bmesh.new()
    bm_silver = bmesh.new()
    bm_black = bmesh.new()
    bm_disc = bmesh.new()
    bm_crest = bmesh.new()

    # --- Tire profile revolved around Y axis (realistic rounded sidewall bulge!) ---
    profile = [
        (RIM_R - 0.002, -hw * 0.86),
        (RIM_R + 0.032, -hw * 0.98),
        (RIM_R + 0.078, -hw * 1.03),
        (WHEEL_R - 0.022, -hw * 0.96),
        (WHEEL_R - 0.003, -hw * 0.84),
        (WHEEL_R,         -hw * 0.42),
        (WHEEL_R,          hw * 0.42),
        (WHEEL_R - 0.003,  hw * 0.84),
        (WHEEL_R - 0.022,  hw * 0.96),
        (RIM_R + 0.078,    hw * 1.03),
        (RIM_R + 0.032,    hw * 0.98),
        (RIM_R - 0.002,    hw * 0.86),
    ]
    n_ang = 40
    tgrid = []
    for i in range(n_ang):
        a = 2.0 * math.pi * i / n_ang
        ca, sa = math.cos(a), math.sin(a)
        row = []
        for r, y in profile:
            # Subtle tread groove modulation across flat crown
            rr = r
            if r >= WHEEL_R - 0.004 and abs(y) < hw * 0.72:
                groove = 0.0022 * math.sin(y * 130.0)
                rr += groove
            row.append(Vector((rr * ca, y, rr * sa)))
        tgrid.append(row)
    loft_grid(bm_tire, tgrid, closed_u=True, closed_v=True)

    # --- Deep Stepped Polished Anodized Fuchs Lip Dish (outer face at +sign * hw * 0.88) ---
    dish_outer = sign * hw * 0.88
    dish_mid = sign * hw * (0.48 if tire_w < 0.20 else 0.34)  # deeper dish on wider rear 7J wheel!
    lip_prof = [
        (RIM_R + 0.006, dish_outer - sign * 0.012),
        (RIM_R + 0.008, dish_outer),
        (RIM_R - 0.008, dish_outer + sign * 0.004),
        (RIM_R - 0.018, dish_outer - sign * 0.018),
        (RIM_R - 0.026, dish_mid + sign * 0.025),
        (RIM_R - 0.034, dish_mid),
        (RIM_R - 0.058, dish_mid - sign * 0.005),
        (RIM_R - 0.058, -sign * hw * 0.65),
        (RIM_R + 0.004, -sign * hw * 0.78),
    ]
    lgrid = []
    for i in range(n_ang):
        a = 2.0 * math.pi * i / n_ang
        ca, sa = math.cos(a), math.sin(a)
        lgrid.append([Vector((r * ca, y, r * sa)) for r, y in lip_prof])
    loft_grid(bm_silver, lgrid, closed_u=True, closed_v=True)

    # --- Satin Black Recessed Fuchs Inner Bowl ---
    add_cylinder(bm_black, (0.0, dish_mid - sign * 0.010, 0.0), radius=RIM_R - 0.032, depth=0.024, segs=32, axis='Y', cap=True)

    # --- 5 Iconic Forged Fuchs "Clover / Petal" Spokes ---
    spoke_y = dish_mid + sign * 0.012
    for si in range(5):
        a = 2.0 * math.pi * si / 5.0
        # Sculpted tapered petal spoke (wider at tip, slightly rounded)
        rot_m = Euler((0, a, 0)).to_matrix().to_4x4()
        p_grid = []
        r_steps = [0.044, 0.072, 0.105, 0.135, 0.156, 0.166]
        w_steps = [0.024, 0.032, 0.039, 0.042, 0.034, 0.018]
        for rs, ws in zip(r_steps, w_steps):
            row = [
                rot_m @ Vector((rs, spoke_y - sign * 0.018, -ws)),
                rot_m @ Vector((rs, spoke_y + sign * 0.014, -ws * 0.86)),
                rot_m @ Vector((rs, spoke_y + sign * 0.022,  0.0)),
                rot_m @ Vector((rs, spoke_y + sign * 0.014,  ws * 0.86)),
                rot_m @ Vector((rs, spoke_y - sign * 0.018,  ws)),
            ]
            p_grid.append(row)
        loft_grid(bm_silver, p_grid, closed_v=True)
        # Black center lug pocket + silver lug nut between spokes!
        la = a + math.pi / 5.0
        lx, lz = 0.068 * math.cos(la), 0.068 * math.sin(la)
        add_cylinder(bm_silver, (lx, spoke_y + sign * 0.008, lz), radius=0.010, depth=0.018, segs=6, axis='Y', cap=True)

    # Center hub cap (satin black + small gold crest emblem)
    add_cylinder(bm_black, (0.0, spoke_y + sign * 0.016, 0.0), radius=0.044, depth=0.026, segs=24, axis='Y', cap=True)
    add_cylinder(bm_crest, (0.0, spoke_y + sign * 0.030, 0.0), radius=0.016, depth=0.006, segs=16, axis='Y', cap=True)

    # Inner ventilated brake rotor + dark caliper
    add_cylinder(bm_disc, (0.0, -sign * 0.020, 0.0), radius=0.145, depth=0.024, segs=28, axis='Y', cap=True)
    add_box(bm_black, (-0.095, -sign * 0.020, 0.065), (0.075, 0.065, 0.115), bevel=0.012)

    parts = [
        (f"{name}_Tire", bm_tire, MAT_RUBBER),
        (f"{name}_RimSilver", bm_silver, MAT_FUCHS_SILVER),
        (f"{name}_RimBlack", bm_black, MAT_FUCHS_BLACK),
        (f"{name}_BrakeDisc", bm_disc, MAT_BRAKE_DISC),
        (f"{name}_Crest", bm_crest, MAT_CREST_GOLD),
    ]
    objs = []
    for pname, bm, mat_id in parts:
        o = make_obj(pname, bm, mat_id, col, smooth=True)
        o.location = Vector(center)
        o["od_wheel_group"] = name
        objs.append(o)
    return objs

# ---------------------------------------------------------------------------
# 6. Genuine BVH Ray-Traced Per-Vertex Ambient Occlusion Baking
# ---------------------------------------------------------------------------
def bake_vertex_ao(all_objs, num_samples=28, max_dist=0.55):
    """Compute smooth ray-traced ambient occlusion against the full car + ground plane."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    # Combine world-space triangles of opaque meshes (skip glass)
    verts_w = []
    tris = []
    for obj in all_objs:
        if obj.get("od_mat_id") == MAT_GLASS:
            continue
        me = obj.to_mesh()
        me.calc_loop_triangles()
        mw = obj.matrix_world
        base = len(verts_w)
        for v in me.vertices:
            verts_w.append(mw @ v.co)
        for t in me.loop_triangles:
            tris.append((base + t.vertices[0], base + t.vertices[1], base + t.vertices[2]))
        obj.to_mesh_clear()

    # Add ground plane at Z=0 so lower rocker panels, bumpers, and tire bottoms get real contact AO!
    gb = len(verts_w)
    verts_w.extend([Vector((-5, -5, 0)), Vector((5, -5, 0)), Vector((5, 5, 0)), Vector((-5, 5, 0))])
    tris.extend([(gb, gb+1, gb+2), (gb, gb+2, gb+3)])

    bvh = BVHTree.FromPolygons(verts_w, tris, epsilon=0.0)

    # Deterministic Fibonacci hemisphere directions (in +Z local space)
    dirs = []
    phi_gold = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(num_samples):
        z = (i + 0.5) / num_samples
        r = math.sqrt(max(0.0, 1.0 - z * z))
        theta = phi_gold * i
        dirs.append(Vector((r * math.cos(theta), r * math.sin(theta), z)))

    ao_map = {}
    for obj in all_objs:
        me = obj.data
        mw = obj.matrix_world
        rot = mw.to_3x3()
        arr = []
        if obj.get("od_mat_id") == MAT_GLASS:
            arr = [1.0] * len(me.vertices)
        else:
            for v in me.vertices:
                p = mw @ v.co
                n = (rot @ v.normal).normalized()
                if n.length < 0.1:
                    arr.append(1.0)
                    continue
                up = Vector((0, 0, 1)) if abs(n.z) < 0.92 else Vector((1, 0, 0))
                t1 = n.cross(up).normalized()
                t2 = n.cross(t1).normalized()
                origin = p + n * 0.008
                occ = 0.0
                for d in dirs:
                    wd = t1 * d.x + t2 * d.y + n * d.z
                    loc, _nor, _idx, dist = bvh.ray_cast(origin, wd, max_dist)
                    if loc is not None:
                        w = 1.0 - (dist / max_dist)
                        occ += w * w
                ao = 1.0 - clamp((occ / num_samples) * 1.45, 0.0, 0.78)
                arr.append(ao)
        ao_map[obj.name] = arr
    return ao_map

# ---------------------------------------------------------------------------
# 7. Export Compact Binary .od3d for Native Metal (Converted to Y-up!)
# ---------------------------------------------------------------------------
def b2m_pos(v):
    """Blender (X front, Y left, Z up) -> Metal (X front, Y up, Z right)."""
    return (v.x, v.z, -v.y)

def b2m_dir(v):
    return (v.x, v.z, -v.y)

def export_od3d(filepath, all_objs, ao_map, wheel_pivots, exhaust_anchor):
    """
    Binary format OD3D v1:
      Header: 4B magic "OD3D", uint32 version=1, uint32 mesh_count,
              float32 exhaust_anchor[3] (Metal coords),
              float32 wheel_pivots[4][3] (FL, FR, RL, RR in Metal coords)
      Per mesh:
        uint32 name_len, bytes name (utf-8)
        uint32 mat_id
        int32  wheel_index (-1 body, 0 FL, 1 FR, 2 RL, 3 RR)
        uint32 vert_count, uint32 index_count
        float32 pivot[3] (Metal coords)
        vertices[vert_count]: float32 pos[3], norm[3], uv[2], ao (9 floats = 36B each)
        indices[index_count]: uint32
    """
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    wheel_order = {"Wheel_FL": 0, "Wheel_FR": 1, "Wheel_RL": 2, "Wheel_RR": 3}

    with open(filepath, "wb") as f:
        f.write(b"OD3D")
        f.write(struct.pack("<II", 1, len(all_objs)))
        f.write(struct.pack("<3f", *b2m_pos(Vector(exhaust_anchor))))
        for k in ("Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"):
            f.write(struct.pack("<3f", *b2m_pos(Vector(wheel_pivots[k]))))

        total_tris = 0
        for obj in all_objs:
            me = obj.data
            me.calc_loop_triangles()
            # Ensure smooth vertex normals
            mat_id = int(obj.get("od_mat_id", 0))
            wg = obj.get("od_wheel_group", "")
            widx = wheel_order.get(wg, -1)
            pivot_b = obj.location if widx >= 0 else Vector((0, 0, 0))
            pivot_m = b2m_pos(pivot_b)
            name_b = obj.name.encode("utf-8")

            ao_arr = ao_map.get(obj.name, [1.0] * len(me.vertices))
            verts_bin = bytearray()
            for idx, v in enumerate(me.vertices):
                # Store wheel vertices in LOCAL pivot space for exact 3D spin/steer!
                pos = b2m_pos(v.co)
                nrm = b2m_dir(v.normal)
                nl = math.sqrt(nrm[0]*nrm[0] + nrm[1]*nrm[1] + nrm[2]*nrm[2])
                if nl > 1e-6:
                    nrm = (nrm[0]/nl, nrm[1]/nl, nrm[2]/nl)
                else:
                    nrm = (0.0, 1.0, 0.0)
                # Box-projected UVs (meters) for procedural metallic flake / rubber grain
                u = (v.co.x + 2.2) * 0.5
                w = (v.co.z + 0.5) * 0.5
                ao = ao_arr[idx]
                verts_bin.extend(struct.pack("<9f", pos[0], pos[1], pos[2], nrm[0], nrm[1], nrm[2], u, w, ao))

            # Flip triangle winding when transforming right-handed Z-up -> right-handed Y-up?
            # det([[1,0,0],[0,0,1],[0,-1,0]]) = +1 (pure rotation +90 deg around X!), so winding is preserved!
            indices_bin = bytearray()
            for tri in me.loop_triangles:
                indices_bin.extend(struct.pack("<3I", tri.vertices[0], tri.vertices[1], tri.vertices[2]))
            total_tris += len(me.loop_triangles)

            f.write(struct.pack("<I", len(name_b)))
            f.write(name_b)
            f.write(struct.pack("<IiII", mat_id, widx, len(me.vertices), len(me.loop_triangles) * 3))
            f.write(struct.pack("<3f", *pivot_m))
            f.write(verts_bin)
            f.write(indices_bin)

    size_kb = os.path.getsize(filepath) / 1024.0
    print(f"Exported {filepath}: {len(all_objs)} meshes, {total_tris} tris, {size_kb:.1f} KB")

# ---------------------------------------------------------------------------
# 8. Multi-Angle Blender Studio Verification Renders
# ---------------------------------------------------------------------------
def render_verification_views(render_dir):
    os.makedirs(render_dir, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_EEVEE_NEXT' if 'BLENDER_EEVEE_NEXT' in bpy.types.RenderSettings.bl_rna.properties['engine'].enum_items.keys() else 'BLENDER_EEVEE'
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = 'PNG'
    scene.view_settings.view_transform = 'AgX' if 'AgX' in [i.identifier for i in scene.view_settings.bl_rna.properties['view_transform'].enum_items] else 'Standard'

    # Neutral dark studio world + ground shadow plane
    world = bpy.data.worlds.new("Studio")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.14, 0.16, 0.20, 1.0)
        bg.inputs["Strength"].default_value = 0.9

    bpy.ops.mesh.primitive_plane_add(size=20.0, location=(0, 0, 0))
    ground = bpy.context.active_object
    gm = bpy.data.materials.new("StudioFloor")
    gm.use_nodes = True
    gbsdf = gm.node_tree.nodes.get("Principled BSDF")
    if gbsdf:
        gbsdf.inputs["Base Color"].default_value = (0.13, 0.15, 0.18, 1.0)
        gbsdf.inputs["Roughness"].default_value = 0.55
    ground.data.materials.append(gm)

    # Studio 3-point softbox lighting
    def add_area(name, loc, target, energy, size, color=(1,1,1)):
        ld = bpy.data.lights.new(name, type='AREA')
        ld.energy = energy
        ld.size = size
        ld.color = color
        lo = bpy.data.objects.new(name, ld)
        lo.location = Vector(loc)
        d = Vector(target) - Vector(loc)
        lo.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
        scene.collection.objects.link(lo)

    add_area("Key",  ( 4.5,  3.8, 4.2), (0, 0, 0.55), 520, 3.2, (1.0, 0.97, 0.93))
    add_area("Fill", (-4.2,  4.0, 2.8), (0, 0, 0.55), 240, 4.0, (0.82, 0.90, 1.0))
    add_area("Rim",  (-4.5, -3.2, 3.2), (0, 0, 0.55), 320, 3.0, (0.92, 0.96, 1.0))

    cam_d = bpy.data.cameras.new("Cam")
    cam_d.lens = 55
    cam = bpy.data.objects.new("Cam", cam_d)
    scene.collection.objects.link(cam)
    scene.camera = cam

    views = [
        ("front_34", ( 4.4,  3.6, 1.55), ( 0.05, 0.0, 0.54)),
        ("rear_34",  (-4.4,  3.5, 1.55), (-0.05, 0.0, 0.56)),
        ("side",     ( 0.0,  6.2, 0.92), ( 0.0,  0.0, 0.56)),
        ("front",    ( 5.8,  0.0, 0.92), ( 0.0,  0.0, 0.54)),
        ("rear",     (-5.8,  0.0, 0.96), ( 0.0,  0.0, 0.56)),
        ("top",      ( 0.0,  0.05, 7.2), ( 0.0,  0.0, 0.0)),
    ]
    for vname, loc, tgt in views:
        cam.location = Vector(loc)
        cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(render_dir, f"{vname}.png")
        bpy.ops.render.render(write_still=True)
        print(f"Rendered {vname}.png")

# ---------------------------------------------------------------------------
# Main Entry
# ---------------------------------------------------------------------------
def main():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    else:
        argv = []

    out_dir = "."
    render_dir = None
    i = 0
    while i < len(argv):
        if argv[i] == "--out" and i + 1 < len(argv):
            out_dir = argv[i + 1]
            i += 2
        elif argv[i] == "--render" and i + 1 < len(argv):
            render_dir = argv[i + 1]
            i += 2
        else:
            i += 1

    clear_scene()
    col = bpy.context.scene.collection

    print("Building 1979 Porsche 911 SC Coupe...")
    build_lower_body_side(col)
    build_front_fender_barrels(col)
    build_hood_and_decklid(col)
    build_greenhouse_and_pillars(col)
    build_bumpers(col)
    exhaust_anchor = build_lights_and_details(col)
    build_interior_and_underbody(col)

    wheel_pivots = {
        "Wheel_FL": (FRONT_AXLE_X,  FRONT_TRACK_HALF - 0.025, WHEEL_Z),
        "Wheel_FR": (FRONT_AXLE_X, -(FRONT_TRACK_HALF - 0.025), WHEEL_Z),
        "Wheel_RL": (REAR_AXLE_X,   REAR_TRACK_HALF - 0.015, WHEEL_Z),
        "Wheel_RR": (REAR_AXLE_X,  -(REAR_TRACK_HALF - 0.015), WHEEL_Z),
    }
    build_fuchs_wheel("Wheel_FL", wheel_pivots["Wheel_FL"], FRONT_TIRE_W, True,  col)
    build_fuchs_wheel("Wheel_FR", wheel_pivots["Wheel_FR"], FRONT_TIRE_W, False, col)
    build_fuchs_wheel("Wheel_RL", wheel_pivots["Wheel_RL"], REAR_TIRE_W,  True,  col)
    build_fuchs_wheel("Wheel_RR", wheel_pivots["Wheel_RR"], REAR_TIRE_W,  False, col)

    all_objs = [o for o in col.objects if o.type == 'MESH']
    bpy.context.view_layer.update()

    # Check overall bounding box against factory specs!
    xs, ys, zs = [], [], []
    for o in all_objs:
        for corner in o.bound_box:
            wc = o.matrix_world @ Vector(corner)
            xs.append(wc.x); ys.append(wc.y); zs.append(wc.z)
    print(f"Dimensions: L={max(xs)-min(xs):.3f}m (spec 4.291) | W={max(ys)-min(ys):.3f}m (spec 1.652+mirrors) | H={max(zs)-min(zs):.3f}m (spec 1.320) | groundZ={min(zs):.3f}")

    print("Baking ray-traced per-vertex ambient occlusion...")
    ao_map = bake_vertex_ao(all_objs, num_samples=28, max_dist=0.55)

    assets_dir = os.path.join(out_dir, "assets")
    res_dir = os.path.join(out_dir, "Resources")
    os.makedirs(assets_dir, exist_ok=True)
    os.makedirs(res_dir, exist_ok=True)

    # Export binary .od3d for Metal
    export_od3d(os.path.join(res_dir, "porsche911sc.od3d"), all_objs, ao_map, wheel_pivots, exhaust_anchor)

    # Save .blend and .glb
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(assets_dir, "porsche_911_sc_1979.blend"))
    try:
        bpy.ops.export_scene.gltf(filepath=os.path.join(assets_dir, "porsche_911_sc_1979.glb"), export_format='GLB')
        print("Exported assets/porsche_911_sc_1979.glb")
    except Exception as e:
        print(f"GLB export skipped: {e}")

    if render_dir:
        render_verification_views(render_dir)

if __name__ == "__main__":
    main()
