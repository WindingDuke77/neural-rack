"""Builds every Neural Rack model and texture: SMD + TGA sources -> studiomdl / vtex -> models/nrack, materials/nrack.
Geometry follows SPEC.md. Run: python -I tools/build_models.py"""
import json, math, os, re, shutil, subprocess, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFont

ROOT = Path(__file__).resolve().parent.parent
GAME = Path(os.environ.get('GMOD_DIR', r'C:\Program Files (x86)\Steam\steamapps\common\GarrysMod'))  # set GMOD_DIR to your game folder
BIN, SRC = GAME / 'bin', ROOT / 'modelsrc'
MODELS, MATS = ROOT / 'models' / 'nrack', ROOT / 'materials' / 'nrack'
U, BASE, DEPTH = 1.75, 4.0, 22.0
RAIL_IN, RAIL_OUT, HOLE_Y = 8.875, 10.25, 9.156   # EIA-310: 17.75 in opening, hole centres 18.312 apart
RACK_BACK = -37.5                                  # 39 in (1000 mm) deep with the 1.5 in front posts
ICONS = ROOT / 'materials' / 'entities'
FONT = ROOT / 'design' / 'fonts' / 'Roboto-Bold.ttf'
warnings = []

# ---------------------------------------------------------------- meshes
FACES = {  # outward normal, viewer's right, viewer's up (u grows right, SMD v grows up)
    '+x': ((1, 0, 0), (0, 1, 0), (0, 0, 1)), '-x': ((-1, 0, 0), (0, -1, 0), (0, 0, 1)),
    '+y': ((0, 1, 0), (-1, 0, 0), (0, 0, 1)), '-y': ((0, -1, 0), (1, 0, 0), (0, 0, 1)),
    '+z': ((0, 0, 1), (0, -1, 0), (1, 0, 0)), '-z': ((0, 0, -1), (0, 1, 0), (1, 0, 0)),
}

class Mesh:
    def __init__(self):
        self.tris = []

    def box(self, x0, x1, y0, y1, z0, z1, mat, uv=None, tile=16.0):
        """mat: material name or {face: name}; uv: {face: fn(point) -> (u, v)} overrides the default tiling."""
        lo, hi = (x0, y0, z0), (x1, y1, z1)
        for f, (n, right, up) in FACES.items():
            axis, sign = 'xyz'.index(f[1]), f[0] == '+'
            fixed = (hi if sign else lo)[axis]
            a, b = [i for i in range(3) if i != axis]
            pts = []
            for ca, cb in ((0, 0), (1, 0), (1, 1), (0, 1)):
                p = [0, 0, 0]; p[axis] = fixed; p[a] = (lo, hi)[ca][a]; p[b] = (lo, hi)[cb][b]; pts.append(tuple(p))
            m = mat.get(f, mat.get('*')) if isinstance(mat, dict) else mat
            fn = (uv or {}).get(f) or (lambda p, r=right, u_=up: (np.dot(p, r) / tile, np.dot(p, u_) / tile))
            self.quad(m, pts, n, fn)

    def quad(self, mat, pts, n, uvfn):
        e1, e2 = np.subtract(pts[1], pts[0]), np.subtract(pts[2], pts[0])
        if np.dot(np.cross(e1, e2), n) < 0:   # wind counter-clockwise seen from outside, as studiomdl expects
            pts = pts[::-1]
        for tri in ((pts[0], pts[1], pts[2]), (pts[0], pts[2], pts[3])):
            self.tris.append((mat, [(p, n, uvfn(p)) for p in tri]))

    def tri(self, mat, pts, n, uvfn):
        if np.dot(np.cross(np.subtract(pts[1], pts[0]), np.subtract(pts[2], pts[0])), n) < 0:
            pts = pts[::-1]
        self.tris.append((mat, [(p, n, uvfn(p)) for p in pts]))

    def prism(self, ax, t0, t1, poly, mat, tile=8.0):
        """Extrude a convex 2D polygon (CCW in the two other axes, in cyclic order) along axis ax from t0 to t1."""
        i, j = (ax + 1) % 3, (ax + 2) % 3
        def P(a, b, t):
            p = [0.0, 0.0, 0.0]; p[i], p[j], p[ax] = a, b, t; return tuple(p)
        for t, s in ((t1, 1), (t0, -1)):
            n = [0, 0, 0]; n[ax] = s
            for k in range(1, len(poly) - 1):
                self.tri(mat, [P(*poly[0], t), P(*poly[k], t), P(*poly[k + 1], t)], tuple(n), planar(n, tile))
        for k in range(len(poly)):
            (a0, b0), (a1, b1) = poly[k], poly[(k + 1) % len(poly)]
            n = [0.0, 0.0, 0.0]; ln = np.hypot(b1 - b0, a1 - a0); n[i], n[j] = (b1 - b0) / ln, -(a1 - a0) / ln
            self.quad(mat, [P(a0, b0, t0), P(a1, b1, t0), P(a1, b1, t1), P(a0, b0, t1)], tuple(n), planar(n, tile))

    def decal(self, face, fixed, a0, a1, b0, b1, mat, uv=None):
        """One flat quad on a face plane, e.g. a vent slot sitting just above a surface."""
        n, _, _ = FACES[face]; ax = [abs(c) for c in n].index(1); i, j = [k for k in range(3) if k != ax]
        pts = []
        for ca, cb in ((a0, b0), (a1, b0), (a1, b1), (a0, b1)):
            p = [0.0, 0.0, 0.0]; p[ax], p[i], p[j] = fixed, ca, cb; pts.append(tuple(p))
        self.quad(mat, pts, n, uv or planar(n, 1.0))

    def check(self):
        for mat, vs in self.tris:
            (p0, n, _), (p1, _, _), (p2, _, _) = vs
            assert np.dot(np.cross(np.subtract(p1, p0), np.subtract(p2, p0)), n) > 0, f'inward triangle in {mat}'
        pts = np.array([v[0] for _, vs in self.tris for v in vs])
        return pts.min(0), pts.max(0)

    def smd(self, path):
        out = ['version 1', 'nodes', '0 "root" -1', 'end', 'skeleton', 'time 0', '0 0 0 0 0 0 0', 'end', 'triangles']
        for mat, vs in self.tris:
            out.append(mat)
            out += ['0 %.4f %.4f %.4f %d %d %d %.5f %.5f' % (*yaw_m90(p), *yaw_m90(n), *uv) for p, n, uv in vs]
        path.write_text('\n'.join(out + ['end', '']))

def planar(n, tile):
    """Tiling UVs from a plane projection, for prism sides and decals."""
    n = np.array(n, float); ref = (0, 0, 1) if abs(n[2]) < 0.9 else (1, 0, 0)
    tu = np.cross(ref, n); tu /= np.linalg.norm(tu); tv = np.cross(n, tu)
    return lambda p: (np.dot(p, tu) / tile, np.dot(p, tv) / tile)

def octagon(ca, cb, ha, hb, c):
    """Rectangle centred (ca, cb), half sizes ha/hb, corners chamfered by c; CCW."""
    return [(ca - ha + c, cb - hb), (ca + ha - c, cb - hb), (ca + ha, cb - hb + c), (ca + ha, cb + hb - c),
            (ca + ha - c, cb + hb), (ca - ha + c, cb + hb), (ca - ha, cb + hb - c), (ca - ha, cb - hb + c)]

def circle(ca, cb, r, n=8):
    return [(ca + r * np.cos(2 * np.pi * k / n + np.pi / n), cb + r * np.sin(2 * np.pi * k / n + np.pi / n)) for k in range(n)]

def yaw_m90(v):
    """studiomdl turns SMD geometry +90 degrees about Z; pre-turn -90 so the compiled model faces +X as SPEC.md says (measured in game)."""
    return (v[1], -v[0], v[2])

def phys(*boxes):
    """Collision boxes; one normal per corner (pointing away from the box centre) so studiomdl welds each box into one convex piece."""
    m = Mesh()
    for b in boxes:
        start, c = len(m.tris), np.array([(b[0] + b[1]) / 2, (b[2] + b[3]) / 2, (b[4] + b[5]) / 2])
        m.box(*b, 'phy')
        for i in range(start, len(m.tris)):
            mat, vs = m.tris[i]
            m.tris[i] = (mat, [(p, tuple(np.sign(np.subtract(p, c)).astype(int)), (0, 0)) for p, _, _ in vs])
    return m

def device(u):
    h, m = u * U, Mesh()
    front = {'+x': lambda p: ((p[1] + 9.5) / 19, p[2] / h)}   # SPEC: u left->right across 19 in, v = 0 at the bottom (top of image = top of face)
    rear = {'-x': lambda p: ((8.6 - p[1]) / 17.2, (p[2] - 0.1) / (h - 0.2))}   # seen from behind, +y is on the left
    # front slab with 45 degree chamfers on its top and bottom front edges; the flat front keeps the face UVs
    c, z0, z1, start = 0.06, 0.02, h - 0.02, len(m.tris)
    m.prism(1, -9.5, 9.5, [(z0, -0.25), (z1, -0.25), (z1, -c), (z1 - c, 0), (z0 + c, 0), (z0, -c)], 'body', tile=16)
    for k in range(start, len(m.tris)):
        mat, vs = m.tris[k]
        if np.allclose(vs[0][1], (1, 0, 0)):
            m.tris[k] = (f'front_{u}u', [(p, n, front['+x'](p)) for p, n, _ in vs])
    m.box(-DEPTH, -0.25, -8.6, 8.6, 0.1, h - 0.1, {'-x': f'rear_{u}u', '*': 'body'}, rear)
    for s in (1, -1):
        m.decal('+x', 0.004, *sorted((s * 8.86, s * 8.92)), 0.1, h - 0.1, 'vent')          # seam between ear and face
        for k in range(u):                                                                 # ear screws: small dark pan heads with a cross slot
            for z in (k * U + 0.3, (k + 1) * U - 0.3):
                y = s * HOLE_Y
                m.prism(0, 0, 0.035, circle(y, z, 0.085, 12), 'screw')
                m.decal('+x', 0.037, y - 0.05, y + 0.05, z - 0.01, z + 0.01, 'vent')
                m.decal('+x', 0.037, y - 0.01, y + 0.01, z - 0.05, z + 0.05, 'vent')
        if u >= 2:                                                                         # pull handle on the ear: round bar on two standoffs
            yc, z0, z1 = s * 9.4, 0.7, h - 0.7
            m.prism(2, z0 - 0.06, z1 + 0.06, octagon(0.22, yc, 0.06, 0.06, 0.02), 'handle')
            for z in (z0, z1):
                m.prism(0, 0, 0.18, circle(yc, z, 0.055, 8), 'handle')
        half = min(0.5, h / 2 - 0.35)
        for k in range(14):                                                                # side vents near the front
            x0 = -16 + k * 0.8
            m.decal('+y' if s > 0 else '-y', s * 8.604, x0, x0 + 0.3, h / 2 - half, h / 2 + half, 'vent')
    rows = 2 if h - 0.2 > 3.4 else 1                                                       # power supply pull handles at the back (rear_tex layout)
    psu_h = min(h - 0.5, 1.5)
    for k in range(rows):
        zc = h / 2 + (k - (rows - 1) / 2) * (psu_h + 0.15)
        m.box(-DEPTH - 0.3, -DEPTH, -7.95, -7.75, zc - psu_h * 0.3, zc + psu_h * 0.3, 'handle')
    for k in range(10):                                                                    # top vents at the back
        x0 = -20 + k * 0.7
        m.decal('+z', h - 0.096, x0, x0 + 0.3, -6, 6, 'vent')
    return m, phys((-DEPTH, 0, -8.6, 8.6, 0.1, h - 0.1))

def rack(n):
    top = BASE + n * U; H = top + 3
    m, f = Mesh(), 'rack_frame'
    m.box(-37, 1, -11.75, 11.75, 1.5, BASE, f, tile=24)                                    # plinth
    for x in (-35.75, -0.25):                                                              # casters
        for y in (-10.5, 10.5):
            m.box(x - 0.7, x + 0.7, y - 0.7, y + 0.7, 0.95, 1.5, 'trim')
            m.prism(1, y - 0.25, y + 0.25, circle(0.475, x, 0.475, 8), 'vent')
    for x in (-34.5, -1.5):                                                                # levelling feet beside the casters
        for y in (-8.8, 8.8):
            m.prism(2, 0, 0.18, circle(x, y, 0.6, 8), 'trim'); m.prism(2, 0.18, 1.5, circle(x, y, 0.28, 6), 'handle')
    for x in (RACK_BACK + 0.75, 0.75):                                                     # corner posts, chamfered
        for y in (-11.25, 11.25):
            m.prism(2, 1.5, H, octagon(x, y, 0.75, 0.75, 0.25), f, tile=24)
    for s in (1, -1):
        sideuv = lambda p: ((p[0] - RACK_BACK - 1.5) / (-RACK_BACK - 1.5), (p[2] - BASE) / (H - 0.6 - BASE))
        m.box(RACK_BACK + 1.5, 0, *sorted((s * 11.3, s * 11.9)), BASE, H - 0.6, {('+y' if s > 0 else '-y'): 'rack_side', '*': f},
              {'+y': sideuv, '-y': sideuv}, tile=8)                                     # side panels: one texture per panel
        y0, y1 = sorted((s * RAIL_IN, s * RAIL_OUT))
        side = 'r' if s > 0 else 'l'
        m.box(-0.4, 0, y0, y1, BASE, top, {'+x': f'rails_{n}u_{side}', '*': f},
              {'+x': lambda p, a=y0: ((p[1] - a) / (RAIL_OUT - RAIL_IN), (p[2] - BASE) / (n * U))}, tile=24)
        m.box(-2, -0.4, *sorted((s * 10.1, s * RAIL_OUT)), BASE, top, f, tile=24)          # rail flange
        m.box(-24.4, -24, y0, y1, BASE, top, f, tile=24)                                   # rear rails
    back = {'-x': lambda p: ((11 - p[1]) / 6, p[2] / 6), '+x': lambda p: ((p[1] + 11) / 6, p[2] / 6)}   # perforation repeats every 6 in
    m.box(RACK_BACK + 0.3, RACK_BACK + 0.9, -11, 11, BASE, H - 0.6, {'-x': 'rack_back', '+x': 'rack_back', '*': f}, back)
    m.box(-0.6, 1.5, -11.25, 11.25, top, H - 0.6, f, tile=24)                              # front header (name plate sits here)
    m.box(RACK_BACK, RACK_BACK + 1.5, -11.25, 11.25, top, H - 0.6, f, tile=24)             # rear header
    ox0, ox1 = -26, -12                                                                    # roof with a brushed cable entry
    m.box(ox1, 1.5, -12, 12, H - 0.6, H, f, tile=24); m.box(RACK_BACK, ox0, -12, 12, H - 0.6, H, f, tile=24)
    m.box(ox0, ox1, -12, -6, H - 0.6, H, f, tile=24); m.box(ox0, ox1, 6, 12, H - 0.6, H, f, tile=24)
    m.decal('+z', H - 0.3, ox0, ox1, -6, 6, 'brush', lambda p: ((p[0] - ox0) / 14, (p[1] + 6) / 12))
    m.box(RACK_BACK + 1, RACK_BACK + 1.3, -10.9, -10.6, BASE + 4, min(30, top - 2), 'copper')  # grounding bar, inside even the 12U
    solids = [(RACK_BACK, 1.5, -12, 12, 0, BASE), (RACK_BACK, 1.5, -12, 12, H - 0.6, H),
              (RACK_BACK, 1.5, 11.25, 12, BASE, H), (RACK_BACK, 1.5, -12, -11.25, BASE, H), (RACK_BACK, RACK_BACK + 1, -12, 12, BASE, H)]
    return m, phys(*solids)

def rack_door(n):
    """Optional perforated front door (bodygroup "door"); hinged on the left post."""
    H = BASE + n * U + 3; m, f = Mesh(), 'rack_frame'
    for y0, y1 in ((-12, -11), (11, 12)):
        m.box(1.5, 2.1, y0, y1, 1.5, H, f, tile=24)
    m.box(1.5, 2.1, -11, 11, 1.5, 2.5, f, tile=24); m.box(1.5, 2.1, -11, 11, H - 1, H, f, tile=24)
    door = lambda p: ((p[1] + 11) / 6, (p[2] - 2.5) / 6)
    m.decal('+x', 1.8, -11, 11, 2.5, H - 1, 'rack_door', door); m.decal('-x', 1.8, -11, 11, 2.5, H - 1, 'rack_door', door)
    m.box(2.1, 2.5, 10.3, 10.6, H / 2 - 4, H / 2 + 4, 'trim')                              # handle
    for z in (8, H - 8):
        m.box(1.4, 2.2, -12.3, -11.8, z - 1.5, z + 1.5, 'trim')                            # hinges
    return m

def wallport():
    m = Mesh()
    m.prism(0, 0, 0.6, octagon(0, 0, 3, 4, 0.4), 'wallport_side', tile=4)
    m.box(0.6, 2, -2.7, 2.7, -3.7, 3.7, {'+x': 'wallport', '*': 'wallport_side'}, {'+x': lambda p: ((p[1] + 2.7) / 5.4, (p[2] + 3.7) / 7.4)}, tile=4)
    m.box(2, 2.15, -0.55, 0.55, -1.32, -0.68, 'trim')                                      # SFP cage around port1 (2, 0, -1)
    m.decal('+x', 2.152, -0.42, 0.42, -1.18, -0.82, 'vent')
    m.box(2, 2.08, 1.15, 1.45, -1.15, -0.85, 'vent')                                       # status LED housing
    return m, phys((0, 2, -3, 3, -4, 4))

FIBER_PORTS = [(-2.1, -2.0), (-0.7, -2.0), (0.7, -2.0), (2.1, -2.0)]   # (y, z) of each SFP port centre, left to right from the front
FIBER_W, FIBER_H, FIBER_FRONT = 3.35, 4.35, 2.4                       # body half width / half height, front face x

def fiberpoint():
    """Wall-mounted 4-port fibre box: origin at the centre of its back, front +X; attachments port1..port4 at the SFP mouths."""
    m = Mesh()
    m.prism(0, 0, 0.5, octagon(0, 0, 3.5, 4.5, 0.4), 'wallport_side', tile=4)                                 # wall plate
    m.box(0.5, FIBER_FRONT, -FIBER_W, FIBER_W, -FIBER_H, FIBER_H, {'+x': 'fiberpoint', '*': 'wallport_side'},
          {'+x': lambda p: ((p[1] + FIBER_W) / (2 * FIBER_W), (p[2] + FIBER_H) / (2 * FIBER_H))}, tile=4)
    for y in (-2.2, 2.2):                                                                                       # lid hinges on top
        m.box(1.9, 2.3, y - 0.45, y + 0.45, FIBER_H, FIBER_H + 0.12, 'trim')
    for y, z in FIBER_PORTS:
        m.box(FIBER_FRONT, FIBER_FRONT + 0.1, y - 0.39, y + 0.39, z - 0.2, z + 0.2, 'trim')                     # SFP cage
        m.decal('+x', FIBER_FRONT + 0.102, y - 0.31, y + 0.31, z - 0.12, z + 0.12, 'vent')
        m.box(FIBER_FRONT, FIBER_FRONT + 0.05, y - 0.09, y + 0.09, z + 0.42, z + 0.56, 'led')                   # status LED
    attach = [(FIBER_FRONT + 0.1, y, z) for y, z in FIBER_PORTS]
    return m, phys((0, FIBER_FRONT, -3.5, 3.5, -4.5, 4.5)), attach

def antenna():
    m = Mesh()
    m.prism(2, 0, 2, octagon(0, 0, 8, 8, 1.5), 'ballast', tile=8)                          # weighted base: dark ballast, not a white slab
    m.box(-3, 3, -3, 3, 2, 2.6, 'trim')
    m.prism(2, 2.6, 62, circle(0, 0, 0.9, 8), 'antenna', tile=8)                          # pole
    m.decal('+x', 4.004, -0.7, 0.7, 63.2, 63.5, 'led')                                     # status light on the panel front
    for z in (49, 63):
        m.box(0.6, 1.8, -0.6, 0.6, z - 0.4, z + 0.4, 'trim')                              # clamps
    m.prism(2, 46, 66, octagon(2.9, 0, 1.1, 5, 0.5), 'antenna', tile=8)                    # panel antenna
    m.prism(2, 44.8, 46, circle(2.9, 0, 0.3, 6), 'vent')                                   # cable gland
    # the feed cable runs inside the pole (an outside one read as a black half of the pole)
    # base housing: RJ45 socket, port1 (8, 0, 3), and a dark window the Lua signal bars sit in (cl_init.lua BARS_AT)
    m.box(4.6, 8, -1.4, 3.3, 2, 4.3, 'antenna_base')
    m.decal('+x', 8.004, -0.3, 0.3, 2.8, 3.2, 'vent')
    m.decal('+x', 8.004, 0.6, 3.1, 2.5, 4.05, 'vent')
    return m, phys((-8, 8, -8, 8, 0, 2), (4.6, 8, -1.4, 3.3, 2, 4.3), (-1, 1, -1, 1, 2, 62), (1.8, 4, -5, 5, 46, 66))

# ---------------------------------------------------------------- connectors (drawn by lua/nrack/client/cables.lua)
# Origin = centre of the port mouth, +X out of the port, built for a nominal port box; Lua scales them to each port.
PLUG_NOMINAL = {'rj45': (0.52, 0.42), 'sfp': (0.70, 0.32)}   # port width, height the plugs are modelled for

def ccw(poly):
    """Reorder a 2D polygon counter-clockwise (Mesh.prism derives outward normals from that order)."""
    area = sum(a0 * b1 - a1 * b0 for (a0, b0), (a1, b1) in zip(poly, poly[1:] + poly[:1]))
    return poly if area > 0 else poly[::-1]

def plug_rj45():
    """Clear RJ45 plug: body with the 8 gold contacts underneath, latch lever on top. Bottom-row ports roll it 180 degrees."""
    m = Mesh()
    m.prism(1, -0.235, 0.235, ccw([(-0.17, -0.32), (-0.17, 0.40), (-0.13, 0.46), (0.15, 0.46), (0.15, -0.24), (0.11, -0.32)]), 'plug_clear', tile=1)
    for k in range(8):                                     # contacts, seen through the clear body
        y = -0.19 + k * 0.054
        m.box(-0.31, -0.10, y, y + 0.024, -0.165, -0.13, 'gold')
    m.prism(1, -0.085, 0.085, ccw([(0.15, -0.14), (0.18, -0.14), (0.27, 0.36), (0.24, 0.36)]), 'plug_clear', tile=1)   # latch lever
    return m, phys((-0.3, 0.45, -0.2, 0.2, -0.15, 0.15))

def plug_boot():
    """Snagless strain-relief boot behind the RJ45 plug, tinted with the cable colour in Lua. Cable leaves at x = 1.0."""
    m = Mesh()
    m.box(0.36, 0.56, -0.13, 0.13, 0.10, 0.30, 'plug_boot', tile=1)                 # hood over the latch
    for k in range(5):                                                                 # ribbed, tapering sleeve
        x0, rib = 0.46 + k * 0.1, 0.02 if k % 2 == 0 else 0
        w, h = 0.40 - k * 0.03 + rib, 0.32 - k * 0.022 + rib
        m.box(x0, x0 + 0.1, -w / 2, w / 2, -h / 2 - 0.01, h / 2 - 0.01, 'plug_boot', tile=1)
    m.box(0.96, 1.0, -0.1, 0.1, -0.11, 0.09, 'plug_boot', tile=1)
    return m, phys((0.4, 1.0, -0.2, 0.2, -0.17, 0.3))

def plug_sfp():
    """SFP/SFP+ module seated in the cage: metal shell and a front collar."""
    m = Mesh()
    m.box(-0.45, 0.55, -0.30, 0.30, -0.12, 0.12, 'plug_metal', tile=1)
    m.box(0.55, 0.66, -0.33, 0.33, -0.145, 0.145, 'plug_metal', tile=1)
    m.decal('+x', 0.662, -0.26, 0.26, -0.09, 0.09, 'vent')                          # dark face of the collar
    return m, phys((-0.45, 0.66, -0.33, 0.33, -0.15, 0.15))

def plug_tab():
    """DAC: cable boot out of the module and the pull tab above it, tinted in Lua. Cable leaves at x = 0.9."""
    m = Mesh()
    m.box(0.66, 0.9, -0.12, 0.12, -0.10, 0.08, 'plug_boot', tile=1)
    m.box(0.66, 1.05, -0.2, 0.2, 0.09, 0.14, 'plug_boot', tile=1)                   # pull tab
    m.box(1.05, 1.13, -0.24, 0.24, 0.07, 0.16, 'plug_boot', tile=1)
    return m, phys((0.66, 1.13, -0.24, 0.24, -0.1, 0.16))

def plug_lc():
    """Duplex LC fibre connector in front of the module: two aqua bodies with latch arms and a duplex clip."""
    m = Mesh()
    for y in (-0.16, 0.16):
        m.box(0.66, 0.98, y - 0.1, y + 0.1, -0.09, 0.09, 'lc_aqua', tile=1)
        m.prism(1, y - 0.04, y + 0.04, ccw([(0.09, 0.70), (0.12, 0.70), (0.17, 0.92), (0.14, 0.92)]), 'lc_aqua', tile=1)   # latch arm
        m.box(0.62, 0.66, y - 0.05, y + 0.05, -0.05, 0.05, 'plug_clear', tile=1)    # ferrule
    m.box(0.86, 0.96, -0.28, 0.28, 0.09, 0.13, 'lc_aqua', tile=1)                     # duplex clip
    return m, phys((0.62, 0.98, -0.28, 0.28, -0.1, 0.17))

def plug_lcboot():
    """Boots of the two fibres, tinted with the cable colour in Lua. Cable leaves at x = 1.3."""
    m = Mesh()
    for y in (-0.16, 0.16):
        for k in range(3):
            x0 = 0.98 + k * 0.1; r = 0.085 - k * 0.02
            m.box(x0, x0 + 0.1, y - r, y + r, -r, r, 'plug_boot', tile=1)
    m.box(1.26, 1.3, -0.2, 0.2, -0.05, 0.05, 'plug_boot', tile=1)
    return m, phys((0.98, 1.3, -0.25, 0.25, -0.09, 0.09))

PLUGS = {'plug_rj45': plug_rj45, 'plug_boot': plug_boot, 'plug_sfp': plug_sfp, 'plug_tab': plug_tab, 'plug_lc': plug_lc, 'plug_lcboot': plug_lcboot}

# ---------------------------------------------------------------- textures
def hexc(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))

def font(px):
    return ImageFont.truetype(str(FONT), max(8, int(px)))

def noise_tex(size, base, amp, brushed=False, seed=1):
    rng = np.random.default_rng(seed)
    n = rng.normal(0, 1, (size, size))
    if brushed:   # streaks along u: average each row with a wide box filter
        k = np.ones(31) / 31
        n = np.array([np.convolve(np.pad(r, 15, mode='wrap'), k, 'valid') for r in n]) * 3
    a = np.clip(np.array(base)[None, None, :] + n[..., None] * amp, 0, 255).astype(np.uint8)
    return Image.fromarray(a, 'RGB')

def rails_tex(n, side):
    ppi = 96   # draw large, then squash to power-of-two sizes so the numbers stay crisp
    w = RAIL_OUT - RAIL_IN
    W, H = int(w * ppi), int(n * U * ppi)
    hole = (HOLE_Y - RAIL_IN) / w; num = 0.7
    if side == 'l':
        hole, num = 1 - hole, 1 - num
    im = Image.new('RGB', (W, H), (30, 32, 36)); d = ImageDraw.Draw(im); f = font(0.5 * ppi)
    for u in range(1, n + 1):
        top = H - u * U * ppi
        d.line([(0, top), (W, top)], fill=(62, 66, 73), width=2)
        for off in (0.25, 0.875, 1.5):   # EIA-310 hole spacing inside one U
            cy, s = top + (U - off) * ppi, 0.375 * ppi
            d.rectangle([hole * W - s / 2, cy - s / 2, hole * W + s / 2, cy + s / 2], fill=(5, 5, 6))
            d.line([hole * W - s / 2, cy + s / 2, hole * W + s / 2, cy + s / 2], fill=(70, 74, 80), width=2)   # lit lower edge
        d.text((num * W, top + U * ppi / 2), str(u), font=f, fill=(246, 247, 249), anchor='mm')
    h2 = 1 << (H - 1).bit_length()
    return im.resize((128, min(4096, h2)), Image.LANCZOS)

def wallport_tex():
    ppi = 80; W, H = 5.4, 7.4
    im = Image.new('RGB', (int(W * ppi), int(H * ppi)), (238, 240, 242)); d = ImageDraw.Draw(im)
    d.rounded_rectangle([0.15 * ppi, 0.15 * ppi, (W - 0.15) * ppi, (H - 0.15) * ppi], radius=0.35 * ppi, outline=(214, 218, 223), width=4)
    d.rounded_rectangle([1.7 * ppi, 0.55 * ppi, 3.7 * ppi, 0.72 * ppi], radius=0.08 * ppi, fill=(206, 211, 217))   # status light bar
    d.text((W / 2 * ppi, 1.6 * ppi), 'FIBRE', font=font(0.42 * ppi), fill=(128, 136, 146), anchor='mm')
    d.text((W / 2 * ppi, 6.6 * ppi), 'LINE', font=font(0.3 * ppi), fill=(160, 166, 174), anchor='mm')
    return im.resize((256, 256), Image.LANCZOS)

def fiberpoint_tex():
    ppi = 80; W, H = 2 * FIBER_W, 2 * FIBER_H
    im = Image.new('RGB', (int(W * ppi), int(H * ppi)), (236, 238, 241)); d = ImageDraw.Draw(im)
    P = lambda y, z: ((y + FIBER_W) * ppi, (FIBER_H - z) * ppi)                       # model (y, z) -> texture pixels
    d.rounded_rectangle([0.12 * ppi, 0.12 * ppi, (W - 0.12) * ppi, (H - 0.12) * ppi], radius=0.3 * ppi, outline=(212, 216, 221), width=4)
    y0 = P(0, 0.9)[1]                                                                 # lid seam with two latch notches
    d.line([(0.12 * ppi, y0), ((W - 0.12) * ppi, y0)], fill=(196, 201, 207), width=4)
    d.line([(0.12 * ppi, y0 + 4), ((W - 0.12) * ppi, y0 + 4)], fill=(250, 251, 252), width=2)
    for y in (-2.6, 2.6):
        x, _ = P(y, 0)
        d.rounded_rectangle([x - 0.35 * ppi, y0 - 0.1 * ppi, x + 0.35 * ppi, y0 + 0.14 * ppi], radius=0.05 * ppi, fill=(210, 214, 220))
    a, b = P(-2.6, 3.6), P(2.6, 1.6)                                                  # label area (ISP-neutral)
    d.rounded_rectangle([a, b], radius=0.12 * ppi, fill=(225, 228, 232), outline=(206, 210, 216), width=2)
    d.text((W / 2 * ppi, P(0, 3.0)[1]), 'FIBRE ACCESS', font=font(0.42 * ppi), fill=(112, 120, 130), anchor='mm')
    d.text((W / 2 * ppi, P(0, 2.35)[1]), 'POINT  ·  4 LINES', font=font(0.24 * ppi), fill=(140, 147, 156), anchor='mm')
    a, b = P(-2.95, -1.2), P(2.95, -2.75)                                             # recessed port panel
    d.rounded_rectangle([a, b], radius=0.1 * ppi, fill=(214, 218, 223), outline=(196, 201, 207), width=2)
    for k, (y, z) in enumerate(FIBER_PORTS):
        x, yy = P(y - 0.35, z + 0.16)
        draw_sfp(d, ppi, x / ppi, yy / ppi, 0.7, 0.32)
        d.text((P(y, 0)[0], P(0, -2.55)[1]), str(k + 1), font=font(0.22 * ppi), fill=(120, 127, 136), anchor='mm')
    d.text((W / 2 * ppi, P(0, -3.6)[1]), 'CLASS 1 LASER  ·  DO NOT LOOK INTO PORTS', font=font(0.15 * ppi), fill=(150, 156, 164), anchor='mm')
    return im.resize((256, 256), Image.LANCZOS)

def rear_tex(u):
    """Back of a device: fans on the left, power supplies on the right, a management port and labels."""
    ppi = 48; w, h = 17.2, u * U - 0.2
    im = Image.new('RGB', (int(w * ppi), int(h * ppi)), (38, 41, 47)); d = ImageDraw.Draw(im)
    fan = min(h - 0.3, 3.2); n = max(2, int(7.5 // (fan + 0.25)))
    for k in range(n):
        cx, cy, r = (0.5 + fan / 2 + k * (fan + 0.25)) * ppi, h / 2 * ppi, fan / 2 * ppi
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(16, 17, 20))
        for ring in (0.85, 0.6, 0.35):
            d.ellipse([cx - r * ring, cy - r * ring, cx + r * ring, cy + r * ring], outline=(70, 74, 82), width=2)
        d.line([cx - r, cy, cx + r, cy], fill=(70, 74, 82), width=2); d.line([cx, cy - r, cx, cy + r], fill=(70, 74, 82), width=2)
    psu_h = min(h - 0.3, 1.5); rows = 2 if h > 3.4 else 1
    for k in range(rows):
        y0 = (h / 2 - rows * (psu_h + 0.15) / 2 + k * (psu_h + 0.15)) * ppi
        x0 = (w - 4.4) * ppi
        d.rectangle([x0, y0, x0 + 4.0 * ppi, y0 + psu_h * ppi], fill=(28, 30, 34), outline=(80, 85, 94), width=2)
        d.rectangle([x0 + 0.3 * ppi, y0 + 0.25 * ppi, x0 + 1.1 * ppi, y0 + (psu_h - 0.25) * ppi], fill=(8, 9, 10))   # IEC inlet
        for g in range(8):
            gx = x0 + (1.6 + g * 0.28) * ppi
            d.line([gx, y0 + 0.25 * ppi, gx, y0 + (psu_h - 0.25) * ppi], fill=(12, 13, 15), width=3)
    mx = (w - 6.2) * ppi
    d.rectangle([mx, h / 2 * ppi - 0.25 * ppi, mx + 0.55 * ppi, h / 2 * ppi + 0.2 * ppi], fill=(8, 9, 10))   # management RJ45
    d.text((mx - 0.2 * ppi, h / 2 * ppi), 'MGMT', font=font(0.22 * ppi), fill=(140, 146, 156), anchor='rm')
    return im.resize((512, 1 << (64 * u - 1).bit_length()), Image.LANCZOS)

def hex_perf(size, hole, pitch, base, alpha=False, hole_c=None):
    """Perforated sheet: hex grid of round holes. With alpha the holes are transparent (door), else hole_c (default near black)."""
    im = Image.new('RGBA' if alpha else 'RGB', (size, size), base + ((255,) if alpha else ())); d = ImageDraw.Draw(im)
    hole_c = (0, 0, 0, 0) if alpha else (hole_c or (6, 7, 8))
    row = 0; y = 0.0
    while y < size + pitch:
        x = (pitch / 2 if row % 2 else 0.0)
        while x < size + pitch:
            d.ellipse([x - hole, y - hole, x + hole, y + hole], fill=hole_c); x += pitch
        y += pitch * 0.866; row += 1
    return im

def side_panel_tex():
    """Rack side panel, u along the depth, v up: matte powder coat, a pressed border and perforated vent bands top and bottom."""
    W, H, base = 512, 1024, (26, 27, 30)
    im = Image.new('RGB', (W, H), base); d = ImageDraw.Draw(im)
    for y0, y1 in ((40, 150), (H - 120, H - 40)):
        band = hex_perf(W - 80, 4, 14, base, hole_c=(14, 15, 17)).crop((0, 0, W - 80, y1 - y0))
        im.paste(band, (40, y0))
    d.rectangle([14, 14, W - 15, H - 15], outline=(34, 35, 39), width=3)
    return im

def normal_map(size, amp, brushed=False, seed=7, phong=200, blur=0):
    """Tangent-space normal map from a noise height field; alpha is the phong mask. blur (px) removes fine noise that shimmers."""
    rng = np.random.default_rng(seed); h = rng.normal(0, 1, (size, size))
    if blur:
        from PIL import ImageFilter
        img = Image.fromarray(np.clip(h * 40 + 128, 0, 255).astype(np.uint8), 'L').filter(ImageFilter.GaussianBlur(blur))
        h = (np.asarray(img, np.float32) - 128) / 40 * blur   # keep slopes similar after smoothing
    if brushed:
        k = np.ones(31) / 31
        h = np.array([np.convolve(np.pad(r, 15, mode='wrap'), k, 'valid') for r in h]) * 3
    gx, gy = np.gradient(h)
    n = np.dstack([-gy * amp, -gx * amp, np.ones_like(h)]); n /= np.linalg.norm(n, axis=2, keepdims=True)
    rgb = ((n * 0.5 + 0.5) * 255).astype(np.uint8)
    return Image.fromarray(np.dstack([rgb, np.full((size, size), phong, np.uint8)]), 'RGBA')

FACE = {'light': (226, 229, 233), 'server': (42, 46, 52), 'power': (38, 41, 46), 'display': (20, 22, 26), 'blank': (28, 30, 34)}

def face_plate(hin, S, base, seed):
    """Anodised plate: fine horizontal brushing, a soft top-to-bottom falloff and lit/shaded edges."""
    W, Hp = 4096, int(round(hin * S))
    n = np.random.default_rng(seed).normal(0, 1, (Hp, W))
    c = np.cumsum(np.pad(n, ((0, 0), (20, 20)), mode='wrap'), axis=1)
    n = (c[:, 40:] - c[:, :-40]) / 40 * 5   # brushing along u
    g = 1.04 - 0.08 * np.linspace(0, 1, Hp)[:, None]
    a = np.array(base, float)[None, None, :] * g[..., None] + n[..., None] * 1.6
    e = max(2, int(0.035 * S))
    a[:e] += 22; a[-e:] -= 22
    yy, xx = np.mgrid[0:Hp, 0:W]
    edge = np.minimum(np.minimum(yy, Hp - 1 - yy), np.minimum(xx, W - 1 - xx)) / S       # inches to the nearest plate edge
    rng = np.random.default_rng(seed + 1)
    wear = (rng.random((Hp, W)) < 0.35 * np.exp(-edge / 0.03)) & (edge > 0.012)          # chipped anodising: bright flecks on the edges
    a[wear] += 34
    a *= (1 - 0.10 * np.exp(-edge / 0.12))[..., None]                                   # contact shadow where the plate meets ears and rails
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), 'RGB')

def shade(c, f):
    return tuple(int(max(0, min(255, v * f))) for v in c)

RJ_FRAME = {True: (150, 156, 165), False: (92, 99, 110)}   # socket surround on silver / dark fronts: reads at a distance

def draw_rj45(d, S, x, y, w, h, up, light):
    """RJ45 socket filling box (x, y, w, h) in inches: metal surround, deep cavity, latch notch, 8 gold pins."""
    R = lambda X, Y, W, H, fill, r=0.03: d.rounded_rectangle([X * S, Y * S, (X + W) * S, (Y + H) * S], radius=r * S, fill=fill)
    R(x - 0.035, y - 0.035, w + 0.07, h + 0.07, RJ_FRAME[light], 0.05)
    R(x - 0.01, y - 0.01, w + 0.02, h + 0.02, shade(RJ_FRAME[light], 0.55), 0.04)
    notch = 0.1
    oy = y + notch if up else y                  # cavity below (or above) the latch notch
    R(x, oy, w, h - notch, (5, 6, 8), 0.03)
    R(x + w * 0.3, y if up else y + h - notch - 0.01, w * 0.4, notch + 0.012, (5, 6, 8), 0.015)
    for k in range(4):                           # inner shadow: darker towards the latch side
        f = k / 4
        sy = oy + (h - notch) * (0.08 + f * 0.1) if up else oy + (h - notch) * (0.82 - f * 0.1)
        d.rectangle([(x + 0.02) * S, sy * S, (x + w - 0.02) * S, (sy + 0.02) * S], fill=(12 + k * 3, 13 + k * 3, 16 + k * 3))
    R(x + w * 0.1, oy + (h - notch) * (0.46 if up else 0.1), w * 0.8, (h - notch) * 0.42, (26, 28, 33), 0.02)   # plastic tongue
    cy = oy + (h - notch) * (0.12 if up else 0.74)
    for i in range(8):                           # thin, dull gold contacts: at game distance the socket must still read as a dark hole
        cx = x + w * (0.16 + i * 0.095)
        d.rectangle([cx * S, cy * S, (cx + w * 0.03) * S, (cy + (h - notch) * 0.14) * S], fill=(150, 122, 60))

def draw_sfp(d, S, x, y, w, h):
    """SFP cage filling box (x, y, w, h): bright metal frame, dark interior with the module guide, spring tabs."""
    R = lambda X, Y, W, H, fill, r=0.02: d.rounded_rectangle([X * S, Y * S, (X + W) * S, (Y + H) * S], radius=r * S, fill=fill)
    R(x - 0.05, y - 0.05, w + 0.1, h + 0.1, (206, 211, 218), 0.03)
    R(x - 0.02, y - 0.02, w + 0.04, h + 0.04, (132, 138, 147), 0.025)
    R(x, y, w, h, (6, 7, 9), 0.02)
    R(x + w * 0.08, y + h * 0.36, w * 0.84, h * 0.28, (30, 33, 38), 0.01)
    R(x + w * 0.08, y + h * 0.36, w * 0.84, h * 0.05, (60, 64, 71), 0.005)
    for t_ in (0.2, 0.6):                        # spring tabs on the cage
        d.rectangle([(x + w * t_) * S, (y - 0.05) * S, (x + w * t_ + 0.08) * S, (y - 0.015) * S], fill=(150, 156, 164))


def perf(d, S, x, y, w, h, hole=0.026, pitch=0.075, fill=(9, 10, 12)):
    """Staggered round perforation (OEM grille). Fine pitch so it reads as mesh, never as ports."""
    row, yy = 0, y + pitch / 2
    while yy < y + h - pitch / 3:
        xx = x + pitch / 2 + (pitch / 2 if row % 2 else 0)
        while xx < x + w - pitch / 3:
            d.ellipse([(xx - hole) * S, (yy - hole) * S, (xx + hole) * S, (yy + hole) * S], fill=fill); xx += pitch
        yy += pitch * 0.866; row += 1

def recess(d, S, x, y, w, h, fill, r=0.05):
    """Panel set into the plate: shadow line on the top/left inner edge, highlight along the bottom (light from above)."""
    d.rounded_rectangle([x * S, y * S, (x + w) * S, (y + h) * S], radius=r * S, fill=shade(fill, 1.6))                 # bottom lip catches light
    d.rounded_rectangle([x * S, y * S, (x + w) * S, (y + h - 0.025) * S], radius=r * S, fill=shade(fill, 0.45))        # top shadow
    d.rounded_rectangle([(x + 0.02) * S, (y + 0.03) * S, (x + w - 0.01) * S, (y + h - 0.02) * S], radius=r * S, fill=fill)

def badge(d, S, x, y, text, size=0.11, dark=True):
    """Consistent model badge: small plate, light text, left-top anchored at (x, y)."""
    f = font(size * S); w = d.textlength(text, font=f) / S + 0.16
    d.rounded_rectangle([x * S, y * S, (x + w) * S, (y + size + 0.1) * S], radius=0.03 * S,
                        fill=(16, 18, 21) if dark else (196, 200, 206), outline=(78, 84, 93) if dark else (150, 155, 162), width=2)
    d.text(((x + 0.08) * S, (y + 0.05 + size / 2) * S), text, font=f, fill=(196, 202, 210) if dark else (60, 64, 70), anchor='lm')
    return w

def front_tex(key, dfn, body, boxes, nic=None):
    """Static parts of the front; Lua draws every light (power, port, disk) and the screens on top.
    Built-in ports sit exactly on design/app.js portBoxes, which Lua uses for clicks and LEDs."""
    u, kind = dfn['u'], dfn['kind']
    hin, S = u * U, 4 * 1024 / 19   # 2x supersample of the 2048-wide final texture
    light = kind in ('gateway', 'switch', 'firewall', 'patch')
    base = FACE['light'] if light else FACE['server'] if kind in ('server', 'nas') else FACE['display'] if kind == 'display' else FACE['blank'] if kind == 'blank' else FACE['power']
    im = face_plate(hin, S, base, sum(map(ord, key))); d = ImageDraw.Draw(im)   # stable seed per device
    ink = (112, 120, 132) if light else (128, 136, 148)
    R = lambda x, y, w, h, fill, r=0.05, **kw: d.rounded_rectangle([x * S, y * S, (x + w) * S, (y + h) * S], radius=r * S, fill=fill, **kw)
    T = lambda x, y, s, size, fill, anchor='mm': d.text((x * S, y * S), s, font=font(size * S), fill=fill, anchor=anchor)

    def rj45(x, y, w, h, up):
        draw_rj45(d, S, x, y, w, h, up, light)

    def sfp(x, y, w, h):
        draw_sfp(d, S, x, y, w, h)

    def ports(bs, labels, back=True):
        for conn in ('rj45', 'sfp'):
            g = [b for b in bs if b['conn'] == conn]
            if not g or not back:
                continue
            x0, x1 = min(b['x'] for b in g), max(b['x'] + b['w'] for b in g)
            y0, y1 = min(b['y'] for b in g), max(b['y'] + b['h'] for b in g)
            R(x0 - 0.13, y0 - (0.2 if labels else 0.12), x1 - x0 + 0.26, y1 - y0 + (0.45 if labels else 0.27), shade(base, 0.92 if light else 0.75), 0.07)
        mid = hin / 2
        for b in bs:
            x, y, w, h = b['x'], b['y'], b['w'], b['h']
            (rj45(x, y, w, h, y < mid) if b['conn'] == 'rj45' else sfp(x, y, w, h))
            R(x, y + h + 0.03, w, 0.08, shade(base, 0.7 if light else 0.55), 0.02)   # port light window, lit by Lua
            if labels:
                lab = labels(b)
                T(x + w / 2, y - 0.12 if y < mid else y + h + 0.25, lab, 0.13, ink)

    nwan = sum(p[2] for p in dfn.get('ports', []) if p[0] == 'wan')
    label = lambda b: (f'W{b["i"]}' if b['i'] <= nwan else str(b['i'] - nwan))
    if kind in ('switch', 'firewall'):
        R(16.0, hin / 2 - 0.05, 2.2, 0.1, (204, 209, 215), 0.05, outline=shade(base, 0.8), width=3)   # status light bar (ports take the left)
        ports(boxes, label)
    if kind == 'gateway':                          # recessed status display (Lua draws WAN state in it)
        gx, gy, gw, gh = GATEWAY_SCREEN
        R(gx - 0.07, gy - 0.07, gw + 0.14, gh + 0.14, shade(base, 0.74), 0.1)
        R(gx, gy, gw, gh, (8, 11, 16), 0.07)
        R(gx, gy, gw, 0.05, (26, 32, 42), 0.02)
        ports(boxes, label)
    if kind == 'patch':
        for i in range(24):
            x = 1.2 + i * 0.66
            rj45(x, 0.65, 0.48, 0.42, True)
            T(x + 0.24, 0.45, str(i + 1), 0.13, ink)
    if kind in ('server', 'nas'):
        mid = hin / 2
        for xe in (0.0, 18.1):                      # ears a shade darker than the face, with a seam
            R(xe, 0, 0.9, hin, shade(base, 0.82), 0)
            d.rectangle([(xe + (0.88 if xe == 0 else 0)) * S, 0, (xe + (0.9 if xe == 0 else 0.02)) * S, hin * S], fill=shade(base, 0.5))
        # right ear control panel: ID button, NMI pin hole, service badge
        d.ellipse([(18.55 - 0.1) * S, (mid - 0.1) * S, (18.55 + 0.1) * S, (mid + 0.1) * S], fill=(22, 24, 28), outline=(96, 102, 112), width=4)
        d.ellipse([(18.55 - 0.03) * S, (mid + 0.24) * S, (18.55 + 0.03) * S, (mid + 0.3) * S], fill=(6, 7, 8))
        if hin > 2:
            R(18.25, 0.25, 0.6, 0.32, (196, 200, 206), 0.03); T(18.55, 0.41, 'SVC', 0.1, (60, 64, 70))
        bx0, by0 = min(b['x'] for b in boxes), min(b['y'] for b in boxes)
        bx1, by1 = max(b['x'] + b['w'] for b in boxes), max(b['y'] + b['h'] for b in boxes)
        # one I/O recess: onboard LAN on the left, the card slot beside it; nothing is drawn over a port box
        ix1 = nic['x1'] if nic else bx1
        iy0, iy1 = min(by0, nic['y0'] if nic else by0), max(by1, nic['y1'] if nic else by1)
        top = iy0 - (0.3 if hin > 2 else 0.26)
        recess(d, S, bx0 - 0.14, top, ix1 - bx0 + 0.28, iy1 + 0.2 - top, (17, 19, 22), 0.07)
        T(bx0, top + 0.12, 'LAN', 0.09, (140, 148, 160), 'lm')
        if nic:                                     # blanking bracket over the card slot (Lua draws the card's ports in these boxes)
            sx0, sx1 = nic['x0'] - 0.02, nic['x1'] + 0.02
            R(sx0, iy0 - 0.04, sx1 - sx0, iy1 - iy0 + 0.08, (46, 49, 55), 0.03, outline=(70, 75, 84), width=2)
            for k in range(int((sx1 - sx0 - 0.2) / 0.16)):                                   # vent slots in the bracket
                R(sx0 + 0.14 + k * 0.16, iy0 + 0.1, 0.07, iy1 - iy0 - 0.2, (20, 22, 26), 0.03)
            T(sx0, top + 0.12, 'PCIe', 0.09, (120, 128, 140), 'lm')
        ports(boxes, None, back=False)
        io = ix1 + 0.4
        d.ellipse([(io + 0.15 - 0.15) * S, (mid - 0.42) * S, (io + 0.15 + 0.15) * S, (mid - 0.12) * S], fill=(24, 26, 30), outline=(110, 116, 126), width=5)   # power button
        d.arc([(io + 0.15 - 0.07) * S, (mid - 0.34) * S, (io + 0.15 + 0.07) * S, (mid - 0.2) * S], 300, 240, fill=(110, 116, 126), width=3)
        d.ellipse([(io + 0.15 - 0.06) * S, (mid + 0.18) * S, (io + 0.15 + 0.06) * S, (mid + 0.3) * S], fill=(18, 20, 24), outline=(80, 86, 94), width=3)    # ID light
        R(io + 0.55, mid - 0.11, 0.6, 0.22, (10, 11, 13), 0.03); R(io + 0.62, mid - 0.03, 0.46, 0.06, (60, 90, 160), 0.01)   # USB
        gx0 = io + 1.45                             # honeycomb intake grille between the I/O cluster and the drive bays
        ngpu = dfn['slots'].get('gpu', 0)
        if ngpu >= 8 and hin > 6:                   # GPU box: hot-swap GPU sleds, two columns, a fan in each
            cols, rows = 2, ngpu // 2
            gw, gh = (9.95 - gx0 - 0.08) / cols, (hin - 0.84) / rows
            recess(d, S, gx0, 0.22, 9.95 - gx0, hin - 0.66, (12, 13, 15), 0.06)
            for k in range(ngpu):
                X, Y = gx0 + 0.04 + (k % cols) * gw, 0.26 + (k // cols) * gh
                R(X + 0.03, Y + 0.03, gw - 0.06, gh - 0.06, (34, 37, 43), 0.05, outline=(66, 71, 79), width=3)
                r = min(gw - 0.5, gh - 0.55) / 2
                cx, cy = X + gw / 2, Y + 0.12 + r + (gh - 0.55 - 2 * r) / 2
                d.ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=(10, 11, 13), outline=(78, 84, 93), width=4)
                for ring in (0.72, 0.45):           # fan guard rings
                    d.ellipse([(cx - r * ring) * S, (cy - r * ring) * S, (cx + r * ring) * S, (cy + r * ring) * S], outline=(46, 50, 57), width=3)
                for a in range(0, 360, 45):         # guard spokes
                    d.line([(cx * S, cy * S), ((cx + r * 0.95 * math.cos(math.radians(a))) * S, (cy + r * 0.95 * math.sin(math.radians(a))) * S)], fill=(46, 50, 57), width=3)
                d.ellipse([(cx - r * 0.2) * S, (cy - r * 0.2) * S, (cx + r * 0.2) * S, (cy + r * 0.2) * S], fill=(40, 43, 49), outline=(80, 86, 95), width=3)
                R(X + 0.2, Y + gh - 0.36, gw - 0.75, 0.16, (92, 98, 108), 0.04, outline=(54, 58, 65), width=2)   # pull handle
                T(X + gw - 0.32, Y + gh - 0.28, f'GPU{k + 1}', 0.09, (130, 138, 150))
            for gy0, gy1 in ((0.22, top - 0.25), (iy1 + 0.45, hin - 0.22)):   # intake grilles above and below the I/O cluster
                if gy1 - gy0 > 0.5:
                    recess(d, S, 1.2, gy0, gx0 - 1.45, gy1 - gy0, shade(base, 0.62), 0.06)
                    perf(d, S, 1.26, gy0 + 0.06, gx0 - 1.57, gy1 - gy0 - 0.12)
        else:
            recess(d, S, gx0, 0.22, 9.95 - gx0, hin - 0.44, shade(base, 0.62), 0.06)
            perf(d, S, gx0 + 0.06, 0.28, 9.95 - gx0 - 0.12, hin - 0.56)
        badge(d, S, gx0 + 0.1, hin - 0.34 if hin < 2 else hin - 0.42, dfn['name'].upper(), 0.09)
        n = dfn['slots']['disk']; cols = 6 if n > 8 else 4; rows = -(-n // cols)
        cx0, cx1 = 10.12, 17.95                    # drive cage spans the face up to the right ear (18.1), never into it
        bw, bh = (cx1 - cx0 - 0.16) / cols, min(0.9, (hin - 0.4) / rows); by = (hin - rows * bh) / 2
        cy0, cy1 = by - 0.06, by + rows * bh + 0.06
        recess(d, S, cx0, cy0, cx1 - cx0, cy1 - cy0, (10, 11, 13), 0.05)                       # drive cage
        for gy0, gy1 in ((0.22, cy0 - 0.15), (cy1 + 0.15, hin - 0.22)):                          # tall chassis: exhaust grille round the cage
            if gy1 - gy0 > 0.5:
                recess(d, S, cx0, gy0, cx1 - cx0, gy1 - gy0, shade(base, 0.62), 0.06)
                perf(d, S, cx0 + 0.06, gy0 + 0.06, cx1 - cx0 - 0.12, gy1 - gy0 - 0.12)
        for i in range(n):                         # hot-swap caddies: LED column, perforated face, latch handle
            X, Y = cx0 + 0.08 + (i % cols) * bw, by + (i // cols) * bh
            R(X + 0.03, Y + 0.03, bw - 0.06, bh - 0.06, (36, 39, 45), 0.04, outline=(70, 75, 83), width=3)
            R(X + 0.12, Y + 0.1, 0.36, bh - 0.2, (24, 26, 30), 0.03)                          # LED column
            R(X + 0.2, Y + bh / 2 - 0.04, 0.2, 0.08, (14, 16, 19), 0.02)                      # activity light, lit by Lua (DrawDisks)
            R(X + 0.2, Y + bh / 2 + 0.1, 0.2, 0.08, (14, 16, 19), 0.02)                       # fault light (stays dark)
            perf(d, S, X + 0.56, Y + 0.1, bw - 0.68, bh - 0.4, 0.02, 0.06, (12, 13, 15))
            R(X + 0.56, Y + bh - 0.27, bw - 0.66, 0.15, (92, 98, 108), 0.04, outline=(54, 58, 65), width=2)   # latch handle
            R(X + bw - 0.34, Y + bh - 0.24, 0.18, 0.09, (180, 60, 40) if kind == 'nas' else (200, 140, 40), 0.02)   # orange release (hot-swap colour)
    if kind in ('ups', 'battery'):
        if kind == 'ups':                          # LCD (Lua draws runtime and load in it) and buttons
            recess(d, S, 1.9, hin / 2 - 0.65, 3.6, 1.3, (60, 64, 70), 0.1)
            R(2, hin / 2 - 0.55, 3.4, 1.1, (10, 24, 17), 0.08)
            for i, sym in enumerate(('I', 'O', '...')):
                cx = 5.9 + i * 0.45
                d.ellipse([(cx - 0.14) * S, (hin / 2 - 0.14) * S, (cx + 0.14) * S, (hin / 2 + 0.14) * S], fill=(26, 28, 32), outline=(96, 102, 110), width=4)
                T(cx, hin / 2 + 0.3, sym, 0.09, ink)
        gx0 = 7.4 if kind == 'ups' else 1.4
        recess(d, S, gx0, 0.25, 17.7 - gx0, hin - 0.5, shade(base, 0.6), 0.08)                # full-width bezel grille
        perf(d, S, gx0 + 0.08, 0.32, 17.7 - gx0 - 0.16, hin - 0.64, 0.032, 0.09)
        badge(d, S, 17.7 - 1.6, hin - 0.45, 'ONLINE UPS' if kind == 'ups' else 'BATTERY EXT', 0.09)
        for xe in (0.0, 18.1):
            R(xe, 0, 0.9, hin, shade(base, 0.82), 0)
    if kind == 'pdu':
        for i in range(12):                        # IEC C13 outlets: chamfered bottom corners, three pin slots
            x, y, w, h = 3 + i * 1.25, 0.42, 0.8, 0.9
            R(x - 0.06, y - 0.06, w + 0.12, h + 0.12, shade(base, 0.6), 0.08)
            c = 0.22
            d.polygon([(x * S, y * S), ((x + w) * S, y * S), ((x + w) * S, (y + h - c) * S), ((x + w - c) * S, (y + h) * S), ((x + c) * S, (y + h) * S), (x * S, (y + h - c) * S)], fill=(14, 15, 17))
            for dx, dy in ((0.22, 0.38), (0.58, 0.38), (0.4, 0.66)):
                R(x + dx - 0.04, y + dy - 0.08, 0.08, 0.16, (3, 3, 4), 0.01)
            T(x + w / 2, y + h + 0.14, str(i + 1), 0.1, ink)
        badge(d, S, 1.0, hin - 0.42, '16A', 0.09)
    if key == 'cableman':
        for i in range(5):                         # D-rings
            R(2 + i * 3.5, 0.35, 1.6, 1.05, None, 0.3, outline=(70, 75, 83), width=int(0.12 * S))
            R(2 + i * 3.5 + 0.08, 0.43, 1.44, 0.15, (40, 43, 48), 0.07)
    if kind == 'blank' and key != 'cableman':      # stamped blanking plate: one pressed stiffening rib per U
        for row in range(u):
            cy = (row + 0.5) * U
            R(1.6, cy - 0.2, 15.8, 0.05, shade(base, 0.55), 0.02)
            R(1.6, cy + 0.15, 15.8, 0.05, shade(base, 1.5), 0.02)
    if kind == 'display':                          # monitor: thin bezel round a dark glass screen (DISPLAY_SCREEN)
        sx, sy, sw, sh = DISPLAY_SCREEN
        R(sx - 0.1, sy - 0.1, sw + 0.2, sh + 0.2, (8, 9, 11), 0.14)
        R(sx, sy, sw, sh, (4, 7, 12), 0.08)
        d.polygon([((sx + 9) * S, sy * S), ((sx + 12.5) * S, sy * S), ((sx + 8.5) * S, (sy + sh) * S), ((sx + 5) * S, (sy + sh) * S)], fill=(8, 12, 18))   # glass reflection
        d.ellipse([(9.5 - 0.05) * S, (hin - 0.3) * S, (9.5 + 0.05) * S, (hin - 0.2) * S], fill=(30, 34, 40))
    if kind not in ('blank', 'patch', 'display'):
        r = 0.17                                   # power light socket on the left ear, lit by Lua
        d.ellipse([(0.55 - r) * S, (hin / 2 - r) * S, (0.55 + r) * S, (hin / 2 + r) * S], fill=shade(base, 0.6), outline=shade(base, 0.45), width=4)
    if kind in ('gateway', 'switch', 'firewall'):
        T(18.3, 0.1, dfn['name'], 0.16, ink, 'rt')
    elif kind not in ('blank', 'display', 'patch', 'server', 'nas'):
        T(1.0, 0.1, dfn['name'], 0.16, ink, 'lt')
    fw = 1024 if kind == 'display' else 2048
    h2 = 1 << (fw // 8 * u - 1).bit_length()
    return im.resize((fw, h2), Image.LANCZOS)

DISPLAY_SCREEN = (1.3, 0.45, 16.4, 6 * U - 1.0)   # fx, fy, w, h in inches on the 6U status display
GATEWAY_SCREEN = (15.55, 0.3, 2.9, 1.15)          # gateway's small WAN screen (Lua: nrack_device/cl_init.lua)

def blank_front(u):
    return front_tex('blank', {'u': u, 'kind': 'blank', 'name': ''}, None, [])

VMT = {   # extra VMT lines per material; phong needs a bump map on VertexLitGeneric
    'powder': {'$bumpmap': 'nrack/frame_normal', '$phong': 1, '$phongexponent': 6, '$phongboost': 0.12, '$phongfresnelranges': '[0.1 0.3 0.6]'},
    'metal': {'$bumpmap': 'nrack/body_normal', '$phong': 1, '$phongexponent': 12, '$phongboost': 0.25, '$phongfresnelranges': '[0.2 0.4 0.8]'},   # satin: every metal part of the set
    'shiny': {'$bumpmap': 'nrack/body_normal', '$phong': 1, '$phongexponent': 12, '$phongboost': 0.25, '$phongfresnelranges': '[0.2 0.4 0.8]'},
    'frame': {'$bumpmap': 'nrack/frame_normal', '$phong': 1, '$phongexponent': 6, '$phongboost': 0.12, '$phongfresnelranges': '[0.1 0.3 0.6]'},   # same as powder
    'front': {'$bumpmap': 'nrack/flat_normal', '$phong': 1, '$phongexponent': 40, '$phongboost': 0.3, '$phongfresnelranges': '[0.2 0.5 1]'},
    'plastic': {'$bumpmap': 'nrack/flat_normal', '$phong': 1, '$phongexponent': 16, '$phongboost': 0.2, '$phongfresnelranges': '[0.2 0.5 1]'},
}
TEXTURES = {}   # name -> (RGB array, wraps) for the preview renderer

def vtex(img, name, outdir, flags='', vmt=None, wrap=True, extra=None):
    """Compile one image: TGA + .txt into modelsrc/materialsrc, VTF straight into our materials folder."""
    src = SRC / 'materialsrc' / outdir.relative_to(MATS); src.mkdir(parents=True, exist_ok=True)
    tga = src / f'{name}.tga'; img.save(tga); (src / f'{name}.txt').write_text(flags)
    outdir.mkdir(parents=True, exist_ok=True)
    r = subprocess.run([str(BIN / 'vtex.exe'), '-nopause', '-outdir', str(outdir), str(tga)], capture_output=True, text=True, timeout=120)
    if 'SUCCESS' not in r.stdout or not (outdir / f'{name}.vtf').exists():
        sys.exit(f'vtex failed for {name}:\n{r.stdout[-800:]}{r.stderr[-400:]}')
    rel = (outdir / name).relative_to(ROOT / 'materials').as_posix()
    if 'normal 1' in flags:
        return
    TEXTURES[rel.split('nrack/', 1)[1]] = (np.asarray(img.convert('RGB')), wrap)
    lines = {'$basetexture': rel, '$surfaceprop': 'metal', **VMT.get(vmt, {}), **(extra or {})}
    body = ''.join(f'\t"{k}" "{v}"\n' for k, v in lines.items())
    (outdir / f'{name}.vmt').write_text(f'"VertexLitGeneric"\n{{\n{body}}}\n')

# ---------------------------------------------------------------- compile
QC = '''$modelname "nrack/{name}.mdl"
$cdmaterials "nrack/"
$surfaceprop "metal"
$body "body" "{name}.smd"
{skins}{bodygroups}$sequence "idle" "{name}.smd" fps 30
{attach}$collisionmodel "{name}_phys.smd"
{{
{concave}	$mass {mass}
}}
'''

LIGHT_KINDS = ('gateway', 'switch', 'firewall', 'patch')   # network gear: skin 1 = silver body like the front

def studiomdl(name, ref, col, mass, concave=False, attach=None, door=None, skins=False):
    mdir = SRC / 'models'; mdir.mkdir(parents=True, exist_ok=True)
    lo, hi = ref.check(); col.check()
    ref.smd(mdir / f'{name}.smd'); col.smd(mdir / f'{name}_phys.smd')
    groups = ''
    if door:
        door.check(); door.smd(mdir / f'{name}_door.smd')
        groups = f'$bodygroup "door"\n{{\n\tblank\n\tstudio "{name}_door.smd"\n}}\n'   # 0 = no door (default), 1 = perforated door
    pts = [attach] if attach and not isinstance(attach[0], (tuple, list)) else (attach or [])   # one point, or a list: port1..portN
    att = ''.join('$attachment "port%d" "root" %s %s %s rotate 0 -90 0\n' % (i + 1, *yaw_m90(p)) for i, p in enumerate(pts))   # same -90 pre-turn as the mesh
    qc = mdir / f'{name}.qc'
    sk = '$texturegroup "skinfamilies"\n{\n\t{ "body" }\n\t{ "body_light" }\n}\n' if skins else ''
    qc.write_text(QC.format(name=name, attach=att, bodygroups=groups, skins=sk, mass=mass, concave='\t$concave\n\t$maxconvexpieces 16\n' if concave else ''))
    r = subprocess.run([str(BIN / 'studiomdl.exe'), '-nop4', '-game', str(SRC / 'game'), str(qc)], capture_output=True, text=True, timeout=300)
    log = r.stdout + r.stderr
    errs = [l for l in log.splitlines() if re.search(r'\bERROR\b', l)]
    warnings.extend(f'{name}: {l.strip()}' for l in log.splitlines() if re.search(r'\bWARNING\b', l, re.I) and 'mount.cfg' not in l)
    built = SRC / 'game' / 'models' / 'nrack'
    files = sorted(built.glob(f'{name}.*'))
    if errs or not any(f.suffix == '.mdl' for f in files):
        sys.exit(f'studiomdl failed for {name}:\n' + '\n'.join(errs or log.splitlines()[-25:]))
    MODELS.mkdir(parents=True, exist_ok=True)
    for f in files:
        shutil.copy2(f, MODELS / f.name)
    return len(ref.tris) + (len(door.tris) if door else 0), lo, hi, [f.name for f in files]

# ---------------------------------------------------------------- preview renderer (orthographic, z-buffered, textured)
def sample(tex, u, v):
    img, wrap = tex
    H, W = img.shape[:2]
    if wrap:
        u, v = u % 1, v % 1
    else:
        u, v = np.clip(u, 0, 1), np.clip(v, 0, 1)
    return img[np.clip(((1 - v) * H).astype(int), 0, H - 1), np.clip((u * W).astype(int), 0, W - 1)].astype(float)

def render(insts, size, view=None, margin=0.05):
    """insts: [(mesh, offset, {material: texture name})]. view None = straight at the front, else (yaw, pitch) degrees.
    Returns an RGBA image and a function mapping a spec-space point to pixels (for overlays)."""
    tris = []
    for mesh, off, remap in insts:
        for mat, vs in mesh.tris:
            tex = TEXTURES.get(remap.get(mat, mat))
            if tex is not None:
                tris.append((np.array([np.add(v[0], off) for v in vs], float), np.array(vs[0][1], float), np.array([v[2] for v in vs], float), tex))
    if view is None:
        f = np.array([-1.0, 0, 0])
    else:
        y, pch = np.radians(view)
        f = -np.array([np.cos(pch) * np.cos(y), np.cos(pch) * np.sin(y), np.sin(pch)])
    right = np.cross(f, (0, 0, 1)); right /= np.linalg.norm(right); up = np.cross(right, f)
    allp = np.concatenate([t[0] for t in tris]); sx, sy = allp @ right, allp @ up
    s = size * (1 - 2 * margin) / max(np.ptp(sx), np.ptp(sy))
    ox = (size - np.ptp(sx) * s) / 2 - sx.min() * s; oy = (size + np.ptp(sy) * s) / 2 + sy.min() * s
    light = -f * 0.55 + up * 0.6 - right * 0.35; light /= np.linalg.norm(light)
    img = np.zeros((size, size, 4)); zb = np.full((size, size), np.inf)
    for P, N, UV, tex in tris:
        if N @ f >= 0:
            continue
        X, Y, Z = ox + (P @ right) * s, oy - (P @ up) * s, P @ f
        x0, x1 = max(0, int(np.floor(X.min()))), min(size - 1, int(np.ceil(X.max())))
        y0, y1 = max(0, int(np.floor(Y.min()))), min(size - 1, int(np.ceil(Y.max())))
        d = (X[1] - X[0]) * (Y[2] - Y[0]) - (X[2] - X[0]) * (Y[1] - Y[0])
        if x1 < x0 or y1 < y0 or abs(d) < 1e-9:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        w1 = ((gx - X[0]) * (Y[2] - Y[0]) - (X[2] - X[0]) * (gy - Y[0])) / d
        w2 = ((X[1] - X[0]) * (gy - Y[0]) - (gx - X[0]) * (Y[1] - Y[0])) / d
        w0 = 1 - w1 - w2
        z = w0 * Z[0] + w1 * Z[1] + w2 * Z[2]
        sub, px = zb[y0:y1 + 1, x0:x1 + 1], img[y0:y1 + 1, x0:x1 + 1]
        m = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6) & (z < sub - 1e-4)
        if not m.any():
            continue
        u = w0 * UV[0, 0] + w1 * UV[1, 0] + w2 * UV[2, 0]; v = w0 * UV[0, 1] + w1 * UV[1, 1] + w2 * UV[2, 1]
        col = sample(tex, u[m], v[m]) * (0.42 + 0.7 * max(0.0, N @ light))
        sub[m] = z[m]
        px[m] = np.c_[np.clip(col, 0, 255), np.full(m.sum(), 255.0)]
    to_px = lambda q: (ox + np.dot(q, right) * s, oy - np.dot(q, up) * s)
    return Image.fromarray(img.astype(np.uint8), 'RGBA'), to_px

def dev_inst(mesh_by_u, key, defs, off=(0, 0, 0)):
    u = defs[key]['u']
    remap = {f'front_{u}u': f'fronts/{key}'}
    if defs[key]['kind'] in LIGHT_KINDS:
        remap['body'] = 'body_light'
    return (mesh_by_u[u], off, remap)

def previews(meshes, defs):
    """Front and 3/4 renders of a populated 42U rack, with the expected U boundaries drawn in red to prove alignment."""
    out = SRC / 'preview'; out.mkdir(exist_ok=True)
    img, to_px = render([dev_inst(meshes['dev'], 'ch_std', defs)], 3600, (35, 12), 0.02)   # ear close-up: screws and handle
    x, y = to_px((0, -9.5, 1.75)); img.crop((int(x) - 300, int(y) - 330, int(x) + 420, int(y) + 300)).save(out / 'ear_close.png')
    plan = [('sw24', 42), ('gw_pro', 41), ('patch', 40), ('ch_std', 36), ('ch_compact', 35), ('ch_gpu', 30), ('ch_store', 25), ('nas', 22), ('display', 5), ('pdu', 3), ('ups', 1)]
    insts = [(meshes['rack_42u'], (0, 0, 0), {})] + [dev_inst(meshes['dev'], k, defs, (0.3, 0, BASE + (u - 1) * U)) for k, u in plan]
    big, px = render(insts, 5400)                                                           # left rail close-up: device screws beside empty U
    x, y = px((0, -RAIL_OUT, BASE + 35 * U)); big.crop((int(x) - 260, int(y) - 520, int(x) + 520, int(y) + 380)).save(out / 'rail_close.png')
    img, to_px = render(insts, 1800)
    d = ImageDraw.Draw(img)
    for k in range(43):
        z = BASE + k * U
        a, b = to_px((0, -RAIL_OUT - 0.6, z)), to_px((0, -RAIL_OUT, z))
        d.line([a, b], fill=(255, 40, 40, 255), width=2)
        a, b = to_px((0, RAIL_OUT, z)), to_px((0, RAIL_OUT + 0.6, z))
        d.line([a, b], fill=(255, 40, 40, 255), width=2)
    img.save(out / 'rack_42u_front.png')
    top = img.crop((0, 0, 1800, 700)); top.save(out / 'rack_42u_front_top.png')
    render(insts, 1400, (35, 18))[0].save(out / 'rack_42u_34.png')
    render([(meshes['rack_42u'], (0, 0, 0), {}), (meshes['door_42'], (0, 0, 0), {})], 900, (35, 18))[0].save(out / 'rack_42u_door_34.png')
    for key in ('ch_gpu', 'ch_std', 'sw24', 'gw_pro', 'display'):
        render([dev_inst(meshes['dev'], key, defs)], 900, (30, 22))[0].save(out / f'{key}_34.png')
        render([dev_inst(meshes['dev'], key, defs)], 900, (210, 22))[0].save(out / f'{key}_rear.png')
    for name in ('wallport', 'antenna_5g'):
        render([(meshes[name], (0, 0, 0), {})], 700, (35, 15))[0].save(out / f'{name}_34.png')
    return out

def set_sheet(meshes, defs, fronts):
    """Every model in one scene at the same scale: the three racks, then every device stacked in columns, wall port and antenna."""
    insts, y = [], -60.0
    for n in (12, 24, 42):
        insts.append((meshes[f'rack_{n}u'], (0, y, 0), {})); y += 30
    col, z = 0, 0.0
    for k in fronts:
        h = defs[k]['u'] * U
        if z + h > 60:
            col, z = col + 1, 0.0
        insts.append(dev_inst(meshes['dev'], k, defs, (0, 40 + col * 24, z))); z += h + 1.2
    insts.append((meshes['wallport'], (0, 40 + (col + 1) * 24, 20), {}))
    insts.append((meshes['antenna_5g'], (0, 40 + (col + 2) * 24, 0), {}))
    for name, view in (('set_sheet', (28, 12)), ('set_sheet_front', None)):
        img = render(insts, 2400, view, margin=0.02)[0]
        bg = Image.new('RGBA', img.size, (112, 117, 124, 255)); bg.alpha_composite(img)   # mid grey so dark finishes stay readable
        bg.convert('RGB').save(SRC / 'preview' / f'{name}.png')

def front_sheet(defs, boxes, fronts):
    """Every front with its portBoxes outlined in red: the baked holes must sit inside the outlines."""
    rows = []
    for k in fronts:
        hin = defs[k]['u'] * U
        im = Image.fromarray(TEXTURES[f'fronts/{k}'][0]).resize((1520, int(1520 * hin / 19))).convert('RGB')
        d = ImageDraw.Draw(im); s = 1520 / 19
        for b in boxes[k]:
            d.rectangle([b['x'] * s, b['y'] * s, (b['x'] + b['w']) * s, (b['y'] + b['h']) * s], outline=(255, 40, 40), width=1)
        if k == 'display':
            x, y, w, h = DISPLAY_SCREEN; d.rectangle([x * s, y * s, (x + w) * s, (y + h) * s], outline=(255, 40, 40), width=2)
        rows.append(im)
    sheet = Image.new('RGB', (1520, sum(r.height + 8 for r in rows)), (255, 255, 255)); y = 0
    for r in rows:
        sheet.paste(r, (0, y)); y += r.height + 8
    sheet.save(SRC / 'preview' / 'fronts_check.png')

def plug_sheet(meshes):
    """Close-ups of each connector set as Lua assembles it (boots tinted like Cat6A white, DAC black, fibre amber)."""
    def tint(name, rgb):
        img, w = TEXTURES['plug_boot']; TEXTURES[name] = ((img.astype(float) * np.array(rgb) / 255).astype(np.uint8), w)
    tint('boot_white', (225, 228, 232)); tint('boot_blue', (60, 120, 220)); tint('boot_dark', (34, 36, 40)); tint('boot_amber', (235, 170, 30))
    sets = [('rj45, Cat6A', [('plug_rj45', {}), ('plug_boot', {'plug_boot': 'boot_white'})]),
            ('rj45, Cat5e', [('plug_rj45', {}), ('plug_boot', {'plug_boot': 'boot_blue'})]),
            ('DAC', [('plug_sfp', {}), ('plug_tab', {'plug_boot': 'boot_dark'})]),
            ('fibre LC', [('plug_sfp', {}), ('plug_lc', {}), ('plug_lcboot', {'plug_boot': 'boot_amber'})])]
    sheet = Image.new('RGBA', (4 * 500, 500), (112, 117, 124, 255))
    for k, (label, parts) in enumerate(sets):
        img = render([(meshes[n], (0, 0, 0), r) for n, r in parts], 500, (38, 22))[0]
        sheet.alpha_composite(img, (k * 500, 0)); ImageDraw.Draw(sheet).text((k * 500 + 12, 12), label, fill=(255, 255, 255, 255), font=font(28))
    sheet.convert('RGB').save(SRC / 'preview' / 'plugs.png')

def icons(meshes, defs, fronts):
    """Q menu icons: materials/entities/<spawn list name>.png, 128x128 with a transparent background."""
    ICONS.mkdir(parents=True, exist_ok=True)
    def save(img, name):
        img.resize((128, 128), Image.LANCZOS).save(ICONS / f'{name}.png')
    for n in (12, 24, 42):
        fill = [('sw24', n), ('ch_std', n - 3), ('ch_compact', n - 4)] if n > 6 else []
        save(render([(meshes[f'rack_{n}u'], (0, 0, 0), {})] + [dev_inst(meshes['dev'], k, defs, (0.3, 0, BASE + (u - 1) * U)) for k, u in fill], 512, (35, 15))[0], f'nrack_rack_{n}')
    for key in fronts:
        save(render([dev_inst(meshes['dev'], key, defs)], 512, (18, 10), margin=0.03)[0], f'nrack_dev_{key}')
    save(render([(meshes['wallport'], (0, 0, 0), {})], 512, (35, 15))[0], 'nrack_wallport')
    save(render([(meshes['fiberpoint'], (0, 0, 0), {})], 512, (35, 15))[0], 'nrack_fiberpoint')
    save(render([(meshes['antenna_5g'], (0, 0, 0), {})], 512, (35, 15))[0], 'nrack_antenna')
    im = Image.new('RGBA', (512, 512), (0, 0, 0, 0)); d = ImageDraw.Draw(im)   # cable tool: a coil of Cat6A and its plug
    for r in range(110, 40, -18):
        d.ellipse([190 - r, 230 - r, 190 + r, 230 + r], outline=(225, 228, 232, 255), width=16)
    d.line([(300, 230), (380, 330), (400, 380)], fill=(225, 228, 232, 255), width=16, joint='curve')
    plug = render([(meshes['plug_rj45'], (0, 0, 0), {}), (meshes['plug_boot'], (0, 0, 0), {'plug_boot': 'boot_white'})], 260, (150, 35), margin=0.02)[0]
    im.alpha_composite(plug, (250, 250))
    save(im, 'nrack_cabletool')

def main():
    design = json.loads(subprocess.run(['node', str(ROOT / 'tools' / 'export_design.js')], capture_output=True, text=True, check=True).stdout)
    DEFS, BODY, BOXES = design['DEFS'], design['BODY'], design['boxes']
    game = SRC / 'game'; game.mkdir(parents=True, exist_ok=True)
    # a private game dir so studiomdl writes here instead of the real GMod folder
    (game / 'gameinfo.txt').write_text('"GameInfo"\n{\n\tgame "nrack build"\n\tFileSystem\n\t{\n\t\tSteamAppId 4000\n\t\tSearchPaths\n\t\t{\n\t\t\tgame |gameinfo_path|.\n\t\t}\n\t}\n}\n')

    print('textures...')
    clamp, raw = 'clamps 1\nclampt 1\n', 'nocompress 1\nclamps 1\nclampt 1\n'
    vtex(normal_map(256, 2.5, brushed=True), 'body_normal', MATS, 'normal 1\nnocompress 1\n')
    vtex(normal_map(512, 0.5, seed=8, phong=60, blur=10), 'frame_normal', MATS, 'normal 1\nnocompress 1\n')
    vtex(Image.new('RGBA', (16, 16), (128, 128, 255, 160)), 'flat_normal', MATS, 'normal 1\nnocompress 1\n')
    vtex(noise_tex(256, (40, 43, 49), 2.2, brushed=True), 'body', MATS, vmt='metal')
    vtex(noise_tex(256, (104, 109, 117), 2, brushed=True, seed=4), 'trim', MATS, vmt='metal')
    vtex(noise_tex(256, (206, 210, 215), 2.2, brushed=True, seed=14), 'body_light', MATS, vmt='metal')
    vtex(noise_tex(64, (12, 13, 15), 1, seed=5), 'vent', MATS)
    vtex(noise_tex(64, (150, 92, 54), 4, brushed=True, seed=6), 'copper', MATS, vmt='metal')
    vtex(noise_tex(64, (14, 14, 16), 1, seed=9), 'cable', MATS, vmt='plastic')
    vtex(Image.new('RGB', (64, 64), (24, 25, 28)), 'rack_frame', MATS, vmt='powder')   # plain matte powder coat; grain comes from the soft normal map
    vtex(side_panel_tex(), 'rack_side', MATS, clamp, vmt='powder', wrap=False)
    vtex(Image.new('RGB', (64, 64), (21, 22, 25)), 'rack_back', MATS, vmt='powder')     # inside behind empty U: plain dark matte
    vtex(noise_tex(128, (34, 36, 40), 2, brushed=True, seed=12), 'handle', MATS, vmt='metal')        # black anodised handles
    vtex(noise_tex(32, (46, 48, 53), 1.5, seed=19), 'screw', MATS, vmt='metal')                     # dark pan-head screws
    vtex(noise_tex(32, (212, 220, 232), 1, seed=13), 'led', MATS, vmt='plastic')
    vtex(hex_perf(256, 7, 20, (30, 33, 38), alpha=True), 'rack_door', MATS, 'nocompress 1\n', vmt='frame', extra={'$alphatest': 1, '$nocull': 1})
    brush = noise_tex(128, (18, 19, 22), 2.5, brushed=True, seed=15); vtex(brush, 'brush', MATS)   # soft bristle streaks, no static
    vtex(noise_tex(128, (233, 236, 239), 2, seed=3), 'antenna', MATS, vmt='plastic')
    vtex(noise_tex(128, (226, 229, 233), 2, seed=10), 'antenna_base', MATS, vmt='plastic')
    vtex(noise_tex(128, (74, 78, 84), 3, seed=21), 'ballast', MATS, vmt='plastic')
    vtex(noise_tex(64, (232, 235, 238), 1.5, seed=11), 'wallport_side', MATS, vmt='plastic')
    vtex(wallport_tex(), 'wallport', MATS, raw, vmt='plastic', wrap=False)
    vtex(fiberpoint_tex(), 'fiberpoint', MATS, raw, vmt='plastic', wrap=False)
    for n in (12, 24, 42):
        for side in ('l', 'r'):
            vtex(rails_tex(n, side), f'rails_{n}u_{side}', MATS, raw, wrap=False)
    for u in (1, 2, 4, 6):
        vtex(blank_front(u), f'front_{u}u', MATS, clamp, vmt='front', wrap=False)
        vtex(rear_tex(u), f'rear_{u}u', MATS, clamp, vmt='front', wrap=False)
    fronts = [k for k, v in DEFS.items() if v.get('kind') in BODY and v.get('u') and not v.get('ext')]
    for k in fronts:
        vtex(front_tex(k, DEFS[k], BODY, BOXES[k], design['nic'].get(k)), k, MATS / 'fronts', clamp, vmt='front', wrap=False)
    for name, (w, h, draw) in {   # single sockets for network-card ports, drawn by Lua into the port box (latch up)
        'port_rj45': (0.52, 0.42, lambda d, S: draw_rj45(d, S, 0.035, 0.035, 0.45, 0.35, True, False)),
        'port_sfp': (0.7, 0.32, lambda d, S: draw_sfp(d, S, 0.05, 0.05, 0.6, 0.22)),
    }.items():
        S4 = 512 / w
        im = Image.new('RGB', (512, int(round(h * S4))), (40, 44, 50)); draw(ImageDraw.Draw(im), S4)
        vtex(im.resize((128, 128 if name == 'port_rj45' else 64), Image.LANCZOS), name, MATS, raw, wrap=False)
        (MATS / f'{name}.vmt').write_text(f'"UnlitGeneric"\n{{\n\t"$basetexture" "nrack/{name}"\n\t"$vertexcolor" "1"\n}}\n')
    vtex(noise_tex(32, (150, 158, 168), 1.2, seed=20), 'plug_clear', MATS, vmt='plastic', extra={'$phongboost': 0.6, '$phongexponent': 30})   # RJ45 plastic: opaque pale grey with a gloss (translucent near-white read as a white blob)
    vtex(noise_tex(32, (206, 166, 72), 2, seed=21), 'gold', MATS, vmt='metal')
    vtex(noise_tex(32, (208, 210, 213), 1.2, seed=22), 'plug_boot', MATS, vmt='plastic')   # light grey: Lua tints it with the cable colour (pure white boots read as a flat blob)
    vtex(noise_tex(64, (176, 182, 190), 2, brushed=True, seed=23), 'plug_metal', MATS, vmt='metal')
    vtex(noise_tex(32, (0, 178, 196), 1.5, seed=24), 'lc_aqua', MATS, vmt='plastic')
    for old in [*MATS.glob('rails_*u.v*')]:   # the single-sided rail textures of the first build
        old.unlink()

    print('models...')
    rows, meshes = [], {'dev': {}}
    for u, mass in ((1, 12), (2, 20), (4, 35), (6, 30)):
        ref, col = device(u); meshes['dev'][u] = ref
        rows.append((f'dev_{u}u', *studiomdl(f'dev_{u}u', ref, col, mass, skins=True)))
    for n in (12, 24, 42):
        ref, col = rack(n); door = rack_door(n); meshes[f'rack_{n}u'] = ref; meshes[f'door_{n}'] = door
        rows.append((f'rack_{n}u', *studiomdl(f'rack_{n}u', ref, col, 200, concave=True, door=door)))
    ref, col = wallport(); meshes['wallport'] = ref
    rows.append(('wallport', *studiomdl('wallport', ref, col, 3, attach=(2, 0, -1))))
    ref, col, att = fiberpoint(); meshes['fiberpoint'] = ref
    rows.append(('fiberpoint', *studiomdl('fiberpoint', ref, col, 4, attach=att)))
    ref, col = antenna(); meshes['antenna_5g'] = ref
    rows.append(('antenna_5g', *studiomdl('antenna_5g', ref, col, 25, concave=True, attach=(8, 0, 3))))

    for name, fn in PLUGS.items():
        ref, col = fn(); meshes[name] = ref
        rows.append((name, *studiomdl(name, ref, col, 1)))

    print('previews and icons...')
    plug_sheet(meshes)
    prev = previews(meshes, DEFS)
    front_sheet(DEFS, BOXES, fronts)
    set_sheet(meshes, DEFS, fronts)
    icons(meshes, DEFS, fronts)

    print(f'\n{"model":12} {"tris":>5}  mins -> maxs')
    for name, tris, lo, hi, files in rows:
        print(f'{name:12} {tris:5}  {tuple(np.round(lo, 2))} -> {tuple(np.round(hi, 2))}  [{", ".join(f.split(".", 1)[1] for f in files)}]')
    print(f'\nfronts ({len(fronts)}): {", ".join(fronts)}')
    print(f'previews: {prev}')
    print(f'icons: {len(list(ICONS.glob("*.png")))} in {ICONS}')
    print(f'studiomdl warnings: {len(warnings)}')
    for w in warnings:
        print('  ' + w)

def fiberpoint_only():
    """python -I tools/build_models.py fiberpoint: build just the fibre point model, its texture, preview and icon."""
    game = SRC / 'game'; game.mkdir(parents=True, exist_ok=True)
    raw = 'nocompress 1\nclamps 1\nclampt 1\n'
    vtex(fiberpoint_tex(), 'fiberpoint', MATS, raw, vmt='plastic', wrap=False)
    for name, img in (('wallport_side', noise_tex(64, (232, 235, 238), 1.5, seed=11)), ('trim', noise_tex(256, (104, 109, 117), 2, brushed=True, seed=4)),
                      ('vent', noise_tex(64, (12, 13, 15), 1, seed=5)), ('led', noise_tex(32, (212, 220, 232), 1, seed=13))):
        TEXTURES[name] = (np.asarray(img), True)   # the preview needs them; their VTFs already exist and stay untouched
    ref, col, att = fiberpoint()
    tris, lo, hi, files = studiomdl('fiberpoint', ref, col, 4, attach=att)
    out = SRC / 'preview'; out.mkdir(exist_ok=True)
    img, to_px = render([(ref, (0, 0, 0), {})], 900)
    d = ImageDraw.Draw(img)
    for i, p in enumerate(att):
        x, y = to_px(p); d.ellipse([x - 6, y - 6, x + 6, y + 6], outline=(255, 40, 40, 255), width=3); d.text((x - 4, y + 10), str(i + 1), fill=(255, 40, 40, 255))
    img.save(out / 'fiberpoint_front.png')
    render([(ref, (0, 0, 0), {})], 900, (35, 15))[0].save(out / 'fiberpoint_34.png')
    ICONS.mkdir(parents=True, exist_ok=True)
    render([(ref, (0, 0, 0), {})], 512, (35, 15))[0].resize((128, 128), Image.LANCZOS).save(ICONS / 'nrack_fiberpoint.png')
    print(f'fiberpoint {tris} tris  {tuple(np.round(lo, 2))} -> {tuple(np.round(hi, 2))}  {files}')
    print('attachments', [tuple(round(c, 2) for c in p) for p in att])
    print(f'studiomdl warnings: {len(warnings)}')
    for w in warnings:
        print('  ' + w)

if __name__ == '__main__':
    fiberpoint_only() if sys.argv[1:] == ['fiberpoint'] else main()
