"""Models Feudline's finer figures and houses: the spearman, and the farm with its barn and mill.

  /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/gen_feud_models.py -- [names]
  $GODOT --headless --path . --import

Writes assets/feud/<name>.glb. Names: spearman spearman_far farm0 farm1 farm2. None makes all, a few seconds.

What assets/shaders/feud_figure.gdshader expects, and this keeps to:
  colour   sRGB paint with the shade of corners baked in; alpha 0: cloth in the side's colour, its red says how bright
  UV.x     what moves: 1 / 2 legs, 3 weapon arm, 4 cloth in the wind (UV.y: how far from the pole)
Here x is right, y is back and z is up, a figure faces -y; in the game that is +z, as in feud_meshes.gd."""
import math, os, random, sys
import bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "feud")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
pi = math.pi

def hx(s): return tuple(int(s[i:i + 2], 16) / 255 for i in (1, 3, 5))
SKIN, STEEL, IRON = hx("#d9a57c"), hx("#b4bcc4"), hx("#6d747c")
WOOD, WOOD_DARK, WOOD_PALE = hx("#7a5330"), hx("#4c3220"), hx("#a67c4c")
LEATHER, LEATHER_DARK = hx("#6a472d"), hx("#432c1c")
STONE, STONE_DARK = hx("#a39c8f"), hx("#7b756b")
THATCH, TILE, PLASTER = hx("#b0935a"), hx("#94492f"), hx("#eaddbd")
LINEN, STRAW, GLASS = hx("#cdbf9f"), hx("#d2ae58"), hx("#2b2f33")

class Kit:
    """Gathers shapes, each with its paint, into one mesh."""
    def __init__(k, seed=1):
        k.bm = bmesh.new(); k.col = k.bm.loops.layers.float_color.new("Color"); k.uv = k.bm.loops.layers.uv.new("UVMap")
        k.m = Matrix.Identity(4); k.r = random.Random(seed); k.part = 0.0

    def add(k, b, paint, cloth=False, smooth=True, m=None, vary=0.0, sway=None):
        """Takes over a bmesh. paint: a colour, or (point, normal) -> colour in the shape's own space."""
        mm = k.m @ (m or Matrix.Identity(4)); new = {}
        b.normal_update()
        flip = mm.to_3x3().determinant() < 0
        for v in b.verts: new[v] = k.bm.verts.new(mm @ v.co)
        tone = 1.0 + k.r.uniform(-vary, vary)
        for f in b.faces:
            vs = [new[v] for v in f.verts]
            try: g = k.bm.faces.new(vs[::-1] if flip else vs)
            except ValueError: continue
            g.smooth = smooth
            back = {new[v]: v for v in f.verts}
            for l in g.loops:
                o = back[l.vert]
                c = paint(o.co, f.normal) if callable(paint) else paint
                l[k.col] = (*(min(1.0, max(0.0, x * tone)) for x in c), 0.0 if cloth else 1.0)
                l[k.uv].uv = (k.part, 1.0 - (sway(o.co) if sway else 0.0))
        b.free()

    def box(k, pos, size, paint, bevel=0.03, top=1.0, m=None, jitter=0.0, **kw):
        """Stands on pos."""
        b = bmesh.new(); bmesh.ops.create_cube(b, size=1.0)
        for v in b.verts:
            t = top if v.co.z > 0 else 1.0
            v.co = Vector((v.co.x * size[0] * t, v.co.y * size[1] * t, (v.co.z + 0.5) * size[2]))
            v.co += Vector(k.r.uniform(-jitter, jitter) for _ in range(3))
        if bevel > 0: bmesh.ops.bevel(b, geom=b.edges[:], offset=min(bevel, min(size) * 0.3), segments=1, affect="EDGES")
        kw.setdefault("smooth", False)
        k.add(b, paint, m=Matrix.Translation(pos) @ (m or Matrix.Identity(4)), **kw)

    def lathe(k, rings, paint, sides=10, m=None, squash=1.0, cap=True, **kw):
        """rings: (radius, height) from below, or (radius x, radius y, height)."""
        b = bmesh.new(); rows = []
        for q in rings:
            rx, ry, z = q if len(q) == 3 else (q[0], q[0] * squash, q[1])
            rows.append([b.verts.new((math.cos(a) * rx, math.sin(a) * ry, z)) for a in (2 * pi * i / sides for i in range(sides))] if rx > 1e-4 else [b.verts.new((0, 0, z))])
        for p, q in zip(rows, rows[1:]):
            for i in range(sides):
                j = (i + 1) % sides
                if len(p) == 1 and len(q) == 1: continue
                if len(p) == 1: b.faces.new((p[0], q[j], q[i]))
                elif len(q) == 1: b.faces.new((p[i], p[j], q[0]))
                else: b.faces.new((p[i], p[j], q[j], q[i]))
        if cap:
            if len(rows[0]) > 1: b.faces.new(rows[0][::-1])
            if len(rows[-1]) > 1: b.faces.new(rows[-1])
        k.add(b, paint, m=m, **kw)

    def rod(k, a, z, r0, r1, paint, sides=8, **kw):
        a, z = Vector(a), Vector(z); d = z - a
        k.lathe([(r0, 0), (r1, d.length)], paint, sides, m=Matrix.Translation(a) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4(), **kw)

    def shade(k, reach, strength, rays=40, ground=True):
        """Bakes the shade of corners into the paint."""
        k.bm.normal_update()
        tree = BVHTree.FromBMesh(k.bm); r = random.Random(3); dirs = []
        while len(dirs) < rays:
            d = Vector((r.uniform(-1, 1), r.uniform(-1, 1), r.uniform(-1, 1)))
            if 0.1 < d.length < 1: dirs.append(d.normalized())
        seen = {}
        for f in k.bm.faces:
            for l in f.loops:
                n = (l.vert.normal if f.smooth else f.normal)
                key = (l.vert.index, tuple(round(x, 2) for x in n), l.vert.co.to_tuple(3))
                if key not in seen:
                    o = l.vert.co.lerp(f.calc_center_median(), 0.08) + n * 0.012; hit = 0.0
                    for d in dirs:
                        if d.dot(n) < 0.05: d = -d
                        if d.dot(n) < 0.05: continue
                        t = tree.ray_cast(o, d, reach)[3]
                        if t is not None: hit += 1 - t / reach
                        elif ground and d.z < 0 and o.z / -d.z < reach: hit += 0.6 * (1 - o.z / -d.z / reach)
                    seen[key] = 1 - strength * min(1.0, hit / rays * 1.5)
                c = l[k.col]; s = seen[key]
                l[k.col] = (c[0] * s, c[1] * s, c[2] * s, c[3])

    def write(k, name, reach=0.5, strength=0.75, ground=True):
        k.bm.verts.index_update(); k.shade(reach, strength, ground=ground)
        for o in list(bpy.data.objects): bpy.data.objects.remove(o)
        me = bpy.data.meshes.new(name); k.bm.to_mesh(me); k.bm.free()
        me.color_attributes.active_color_index = 0; me.color_attributes.render_color_index = 0
        ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); ob.select_set(True)
        os.makedirs(OUT, exist_ok=True); path = os.path.join(OUT, name + ".glb")
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_materials="NONE",
            export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_animations=False, export_yup=True)
        print("MODEL", name, sum(len(p.vertices) - 2 for p in me.polygons), "triangles")

def turn(axis, a): return Matrix.Rotation(a, 4, axis)
def move(x, y, z): return Matrix.Translation((x, y, z))

# ------------------------------------------------------------------------------- the spearman

def spearman(name, fine):
    """A levy soldier: padded coat in his lord's colour, mail collar, kettle hat, round shield, long spear."""
    k = Kit(4); n = 12 if fine else 6
    cloth = lambda c: (c, c, c)
    fold = lambda p, _: cloth(0.62 + (0.16 * math.sin(math.atan2(p.y, p.x) * 7) if fine else 0))
    for part, x in ((1.0, -0.13), (2.0, 0.13)):
        k.part = part
        k.lathe([(0.075, 0.1), (0.085, 0.3), (0.1, 0.42), (0.115, 0.78)], LINEN if fine else LEATHER, 8 if fine else 4, m=move(x, 0, 0))
        k.lathe([(0.085, 0.13, 0.0), (0.09, 0.13, 0.06), (0.085, 0.095, 0.13), (0.1, 0.1, 0.36), (0.112, 0.112, 0.4)], LEATHER_DARK, 8 if fine else 4, m=move(x, -0.02, 0))
        if fine: k.lathe([(0.075, 0.0), (0.08, 0.05), (0.05, 0.1)], LEATHER_DARK, 8, m=move(x, -0.15, 0))
    k.part = 0.0
    # The coat: a skirt that flares, a belt, a chest.
    k.lathe([(0.33, 0.26, 0.55), (0.3, 0.235, 0.72), (0.255, 0.195, 0.9)], fold, n * 2 if fine else n, cloth=True)
    k.lathe([(0.27, 0.21, 0.88), (0.275, 0.215, 0.91), (0.275, 0.215, 0.95), (0.265, 0.205, 0.98)], LEATHER, n)
    k.lathe([(0.255, 0.195, 0.96), (0.3, 0.215, 1.15), (0.31, 0.205, 1.3), (0.22, 0.16, 1.41), (0.1, 0.1, 1.45)], cloth(0.56), n, cloth=True)
    if fine:
        k.box((0, -0.222, 0.885), (0.1, 0.03, 0.1), STEEL, 0.012)
        k.box((-0.2, -0.16, 0.72), (0.14, 0.09, 0.17), LEATHER, 0.025, m=turn("Z", 0.5))
        for x in (-0.12, 0.0, 0.12):   # quilting
            k.rod((x, -0.2, 0.99), (x * 1.1, -0.205, 1.3), 0.012, 0.012, cloth(0.3), 4, cloth=True)
    # Mail collar, head, kettle hat.
    k.lathe([(0.27, 0.215, 1.27), (0.25, 0.2, 1.36), (0.15, 0.14, 1.46), (0.13, 0.13, 1.5)], IRON, n)
    k.lathe([(0.08, 1.42), (0.12, 1.5), (0.145, 1.6), (0.14, 1.7), (0.09, 1.78)], SKIN, n if fine else 6, squash=1.05)
    if fine:
        k.box((0, -0.16, 1.585), (0.04, 0.05, 0.07), SKIN, 0.012, top=0.6)
        for x in (-0.05, 0.05): k.box((x, -0.147, 1.645), (0.032, 0.014, 0.022), LEATHER_DARK, 0)
        k.lathe([(0.115, 0.125, 1.485), (0.137, 0.147, 1.53), (0.13, 0.14, 1.565)], hx("#7d4f2a"), n, m=move(0, -0.012, 0))
    k.lathe([(0.3, 1.665), (0.31, 1.675), (0.19, 1.75), (0.175, 1.82), (0.12, 1.92), (0.045, 1.965), (0.0, 1.975)], STEEL, n + 2 if fine else 8)
    if fine: k.lathe([(0.197, 1.742), (0.2, 1.76), (0.19, 1.782)], IRON, n + 2)
    # Arms: the left behind the shield, the right on the spear.
    for s in (-1, 1):
        a, e, h = Vector((s * 0.29, 0, 1.31)), Vector((s * 0.385, -0.03, 1.05)), Vector((0.36, -0.2, 0.98) if s > 0 else (-0.29, -0.2, 1.02))
        k.part = 3.0 if s > 0 else 0.0
        k.rod(a, e, 0.095, 0.08, cloth(0.5), 8 if fine else 4, cloth=True); k.rod(e, h, 0.078, 0.06, LINEN, 8 if fine else 4)
        if fine: k.lathe([(0.0, -0.13), (0.09, -0.08), (0.115, 0.0), (0.09, 0.07), (0.0, 0.1)], cloth(0.62), 8, m=move(*a), cloth=True)
        k.lathe([(0.0, -0.065), (0.06, -0.03), (0.065, 0.02), (0.0, 0.065)], LEATHER if fine else SKIN, 6, m=move(*h))
    # The spear leans as the old one did: 0.3 forward.
    k.part = 3.0
    m = move(0.38, -0.14, 1.05) @ turn("X", 0.3)
    k.lathe([(0.026, -1.08), (0.026, 1.6)], WOOD_PALE, 6 if fine else 4, m=m)
    k.lathe([(0.036, 1.52), (0.04, 1.66), (0.085, 1.76), (0.05, 1.9), (0.0, 2.02)], STEEL, 4, m=m, squash=0.45, smooth=False)
    k.part = 0.0
    # The shield: boards in the side's colour, a pale cross, an iron rim and boss.
    m = move(-0.3, -0.27, 1.02) @ turn("Z", -0.12) @ turn("X", pi / 2 - 0.06)
    paint = lambda p, _: cloth(0.5 + 0.12 * math.sin(p.x * 60))   # boards
    k.lathe([(0.4, 0.0), (0.4, 0.035), (0.24, 0.075), (0.0, 0.09)], paint, 20 if fine else 8, m=m, cloth=True)
    k.lathe([(0.425, -0.01), (0.43, 0.045), (0.385, 0.052)], IRON, 20 if fine else 8, m=m, cap=False)
    if fine:
        for a in (0, pi / 2): k.add(_bar(), LINEN, m=m @ turn("Z", a), smooth=False)
    k.lathe([(0.125, 0.07), (0.12, 0.1), (0.075, 0.15), (0.0, 0.17)], STEEL, 10 if fine else 5, m=m)
    k.write(name, 0.45, 0.85)

def _bar():
    """An arm of the painted cross: it follows the shield's curve."""
    b = bmesh.new(); rows = []
    for x in (-0.39, -0.24, -0.1, 0.1, 0.24, 0.39):
        z = 0.043 + 0.05 * (1 - (abs(x) / 0.4)) ** 0.8
        rows.append([b.verts.new((x, y, z)) for y in (-0.045, 0.045)])
    for p, q in zip(rows, rows[1:]): b.faces.new((p[0], q[0], q[1], p[1]))
    return b

# ------------------------------------------------------------------------------- the farm

def beam(k, a, z, w=0.13, paint=WOOD_DARK):
    a, z = Vector(a), Vector(z); d = z - a
    k.box((0, 0, 0), (w, w, d.length), paint, 0.018, m=move(*a) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4(), jitter=0.008, vary=0.12)

def wall_stones(k, sx, sy, h):
    """A dry stone foot around a house."""
    for side in range(4):
        long, off = (sx, sy) if side % 2 == 0 else (sy, sx)
        x = -long / 2 - 0.06
        while x < long / 2:
            w = k.r.uniform(0.24, 0.44)
            m = turn("Z", side * pi / 2) @ move(x + w / 2, -off / 2 - 0.02, -0.04)
            k.box((0, 0, 0), (w * 0.95, 0.2, h * k.r.uniform(0.75, 1.15)), STONE if k.r.random() < 0.55 else STONE_DARK, 0.04, m=m, top=0.9, jitter=0.015, vary=0.14)
            x += w

def straw_roof(k, sx, sy, z, rise, colour, shingle=False):
    """A gable along x: bundles of straw in overlapping courses with a ragged edge, or shakes (shingle)."""
    half = sy / 2; slope = math.atan2(rise, half); run = math.hypot(rise, half)
    rows, wide, thick, lean = (7, 0.34, 0.055, -0.045) if shingle else (5, 0.115, 0.15, -0.075)
    step = run / rows
    for s in (-1, 1):
        for i in range(rows):
            n = int(sx / wide); w = sx / n; course = k.r.uniform(0.95, 1.05) * (0.9 + 0.1 * i / rows)
            for j in range(n):
                rag = 0.025 if shingle else (0.15 if i == 0 else 0.09)
                lo = i * step - k.r.uniform(0, rag); hi = (i + 1) * step + 0.12
                x = -sx / 2 + (j + 0.5 + (0.5 * (i % 2) - 0.25 if shingle else 0)) * w
                m = turn("Z", 0 if s < 0 else pi) @ move(x, -half, z) @ turn("X", slope) @ move(0, (lo + hi) / 2, 0.03 + k.r.uniform(-0.014, 0.014))
                k.box((0, 0, 0), (w * (0.95 if shingle else 1.25), hi - lo, thick), tuple(c * course for c in colour), 0.012 if shingle else 0, m=m @ turn("X", lean) @ turn("Z", 0 if shingle else k.r.uniform(-0.05, 0.05)), jitter=0.01, vary=0.13 if shingle else 0.09)
    if shingle: k.box((0, 0, z + rise), (sx + 0.05, 0.2, 0.1), WOOD_DARK, 0.03); return
    n = int(sx / 0.13)   # the ridge: straw folded over it, held by rods and crossed spars
    for j in range(n):
        x = -sx / 2 + (j + 0.5) * sx / n; c = tuple(q * 0.88 for q in colour)
        for s in (-1, 1): k.box((0, 0, 0), (sx / n * 1.2, 0.36 + k.r.uniform(-0.03, 0.04), 0.09), c, 0, m=move(x, s * 0.15, z + rise + 0.03) @ turn("X", -s * slope), vary=0.09)
    for s in (-1, 1):
        for d in (0.12, 0.3):
            k.rod((-sx / 2, s * d, z + rise + 0.17 - d * math.tan(slope)), (sx / 2, s * d, z + rise + 0.17 - d * math.tan(slope)), 0.018, 0.018, WOOD, 4)

def house(k, sx, sy, h, rise, roof, over=0.3, shingle=False, barn=False):
    """Timber frame on a stone foot. The door is at -y, the ridge runs along x."""
    foot = 0.28; paint = WOOD if barn else PLASTER
    def lime(p, _): return tuple(c * (0.86 + 0.14 * min(1.0, p.z / 0.8)) for c in paint)
    b = bmesh.new(); hx_, hy = sx / 2, sy / 2
    lo = [b.verts.new(v) for v in ((-hx_, -hy, 0), (hx_, -hy, 0), (hx_, hy, 0), (-hx_, hy, 0))]
    mid = [b.verts.new((v.co.x, v.co.y, foot + 0.35)) for v in lo]; up = [b.verts.new((v.co.x, v.co.y, h)) for v in lo]
    peak = [b.verts.new((-hx_, 0, h + rise * 0.96)), b.verts.new((hx_, 0, h + rise * 0.96))]
    for i in range(4):
        j = (i + 1) % 4; b.faces.new((lo[i], lo[j], mid[j], mid[i])); b.faces.new((mid[i], mid[j], up[j], up[i]))
    b.faces.new((up[1], up[2], peak[1])); b.faces.new((up[3], up[0], peak[0]))
    k.add(b, lime, smooth=False)
    wall_stones(k, sx, sy, foot)
    if barn:   # upright boards instead of plaster
        for s in (-1, 1):
            n = int(sx / 0.24)
            for i in range(n): k.box((-hx_ + (i + 0.5) * sx / n, s * (hy + 0.02), foot - 0.05), (sx / n * 0.92, 0.05, h - foot + 0.02), WOOD, 0.012, vary=0.2)
            n = int(sy / 0.24)
            for i in range(n):
                y = -hy + (i + 0.5) * sy / n; t = h + rise * (1 - abs(y) / hy) * 0.9
                k.box((s * (hx_ + 0.02), y, foot - 0.05), (0.05, sy / n * 0.92, t - foot), WOOD, 0.012, vary=0.2)
    e = 0.035
    for s in (-1, 1):
        for x in (-hx_, hx_): beam(k, (x, s * hy, 0.1), (x, s * hy, h), 0.17)
        beam(k, (-hx_ - 0.08, s * (hy + e), h - 0.08), (hx_ + 0.08, s * (hy + e), h - 0.08), 0.14)
        beam(k, (s * (hx_ + e), -hy - 0.08, h - 0.06), (s * (hx_ + e), hy + 0.08, h - 0.06), 0.14)
        if not barn:
            beam(k, (-hx_, s * (hy + e), foot + 0.05), (hx_, s * (hy + e), foot + 0.05), 0.11)
            for x in (-0.18, 0.16): beam(k, (x * sx, s * (hy + e), foot), (x * sx, s * (hy + e), h), 0.12)
            beam(k, (-hx_ + 0.06, s * (hy + e * 0.8), foot + 0.1), (-0.2 * sx, s * (hy + e * 0.8), h - 0.12), 0.09)
            beam(k, (s * (hx_ + e), 0, foot), (s * (hx_ + e), 0, h + rise * 0.9), 0.13)
            beam(k, (s * (hx_ + e * 0.8), -hy + 0.1, h), (s * (hx_ + e * 0.8), -0.05, h + rise * 0.55), 0.09)
            beam(k, (s * (hx_ + e * 0.8), hy - 0.1, h), (s * (hx_ + e * 0.8), 0.05, h + rise * 0.55), 0.09)
    # The door, and windows with shutters.
    dx = sx * 0.3; dw = 0.62 if not barn else 1.1; dh = 1.22 if not barn else 1.45
    if barn: dx = 0
    k.box((dx, -hy - 0.03, 0.02), (dw + 0.2, 0.1, dh + 0.1), WOOD_DARK, 0.02)
    for i in range(5 if not barn else 8):
        n = 5 if not barn else 8
        k.box((dx - dw / 2 + (i + 0.5) * dw / n, -hy - 0.085, 0.04), (dw / n * 0.93, 0.05, dh), WOOD if not barn else WOOD_PALE, 0.01, vary=0.15)
    for z in (0.3, 0.92): k.box((dx, -hy - 0.12, z), (dw * 0.94, 0.02, 0.05), IRON, 0.0)
    k.box((dx, -hy - 0.22, -0.02), (dw + 0.3, 0.4, 0.09), STONE, 0.03)
    if not barn:
        for m in (move(-sx * 0.01, -hy, 0.78), turn("Z", pi) @ move(0, -hy, 0.78), turn("Z", pi / 2) @ move(-sy * 0.24, -hx_, 0.72)):
            old = k.m; k.m = old @ m
            k.box((0, -0.02, 0), (0.44, 0.09, 0.48), WOOD_DARK, 0.015); k.box((0, -0.062, 0.05), (0.33, 0.02, 0.38), GLASS, 0)
            k.box((0, -0.075, 0.05), (0.03, 0.02, 0.38), WOOD_DARK, 0); k.box((0, -0.075, 0.22), (0.33, 0.02, 0.03), WOOD_DARK, 0)
            for s in (-1, 1): k.box((s * 0.34, -0.055, 0.02), (0.22, 0.04, 0.44), WOOD, 0.01, vary=0.1)
            k.box((0, -0.1, -0.05), (0.56, 0.12, 0.05), WOOD, 0.01); k.m = old
    straw_roof(k, sx + over * 2, sy + over * 2.2, h - 0.12, rise + 0.22, roof, shingle=shingle)

def farm(level):
    k = Kit(11 + level)
    # The game's (x, y, z) is (x, -z, y) here.
    k.m = move(-0.9, -0.9, 0)
    house(k, 3.1, 2.2, 1.7, 1.25, THATCH)
    k.m = move(-1.95, -0.5, 0)   # the chimney grows out of the roof
    for i in range(4):
        for j in range(4):
            a = j * pi / 2 + (i % 2) * 0.4
            k.box((math.cos(a) * 0.13, math.sin(a) * 0.13, 2.3 + i * 0.3), (0.32, 0.32, 0.31), STONE if (i + j) % 3 else STONE_DARK, 0.05, jitter=0.02, vary=0.12)
    k.box((0, 0, 3.5), (0.62, 0.62, 0.12), STONE_DARK, 0.03); k.box((0, 0, 3.6), (0.34, 0.34, 0.03), GLASS, 0)
    k.m = move(2.2, -2.2, 0)   # a rick, in layers
    k.lathe([(0.6, 0), (0.74, 0.18), (0.72, 0.42), (0.6, 0.7), (0.4, 0.96), (0.14, 1.18), (0.0, 1.24)], lambda p, _: tuple(c * (0.85 + 0.2 * k.r.random()) for c in STRAW), 14, smooth=False)
    k.rod((0, 0, 1.1), (0, 0, 1.5), 0.03, 0.025, WOOD, 5)
    k.m = Matrix.Identity(4)
    if level < 1:   # sacks and a woodpile where the barn will be
        for i in range(9): k.rod((0.9 + (i % 5) * 0.2 + (i // 5) * 0.1, 0.4, 0.1 + (i // 5) * 0.18), (0.9 + (i % 5) * 0.2 + (i // 5) * 0.1, 1.3, 0.1 + (i // 5) * 0.18), 0.1, 0.095, WOOD_PALE if i % 2 else WOOD, 7)
    if level >= 1:
        k.m = move(1.3, 1.3, 0) @ turn("Z", pi / 2)
        house(k, 2.9, 2.1, 1.9, 1.35, hx("#94663a"), shingle=True, barn=True)
    if level >= 2:   # the mill's tower; its sails are the game's
        k.m = move(-2.0, 1.9, 0)
        k.lathe([(1.06, 0), (1.02, 0.4), (0.98, 0.42), (0.86, 1.8), (0.74, 3.5)], lambda p, n: STONE if p.z < 0.41 else tuple(c * (0.82 + 0.18 * min(1, p.z / 2)) for c in PLASTER), 16)
        for i in range(26):
            a = i * 2 * pi / 13 + (i // 13) * 0.24
            k.box((0, 0, 0), (0.44, 0.16, 0.2), STONE if i % 3 else STONE_DARK, 0.04, m=turn("Z", a) @ move(0, -1.0 + 0.02 * (i // 13), (i // 13) * 0.2), vary=0.14, jitter=0.015)
        for i, z in enumerate((0.9, 2.2)): k.box((0, 0, 0), (0.34, 0.1, 0.42), WOOD_DARK, 0.02, m=turn("Z", 0.6 * i - 0.2) @ move(0, -0.94 + z * 0.075, z))
        k.lathe([(0.8, 3.44), (0.82, 3.56), (0.74, 3.6)], WOOD_DARK, 16)
        for r in range(6):   # shingled cap
            n = 14 - r * 2; z = 3.5 + r * 0.21; rad = 0.98 - r * 0.165
            for i in range(n):
                k.box((0, 0, 0), (2 * pi * rad / n * 0.98, 0.32, 0.05), TILE, 0.012, m=turn("Z", 2 * pi * (i + r * 0.5) / n) @ move(0, -rad, z) @ turn("X", 0.9), vary=0.16, jitter=0.01)
        k.lathe([(0.06, 4.6), (0.09, 4.72), (0.0, 4.95)], IRON, 6)
        k.rod((0, 0, 3.6), (0, -1.12, 3.6), 0.08, 0.08, WOOD_DARK, 7)
    k.m = Matrix.Identity(4)
    k.rod((2.7, -0.6, 0), (2.7, -0.6, 2.7), 0.06, 0.045, WOOD_DARK, 7); k.lathe([(0.0, 2.68), (0.07, 2.74), (0.0, 2.82)], hx("#e0b64a"), 7, m=move(2.7, -0.6, 0))
    b = bmesh.new(); g = [[b.verts.new((2.72 + 0.98 * i / 6 * (1 if j else 0.97), -0.6, 1.95 + 0.68 * j)) for j in (0, 1)] for i in range(7)]
    for p, q in zip(g, g[1:]): b.faces.new((p[0], q[0], q[1], p[1]))
    k.part = 4.0; k.add(b, (0.5, 0.5, 0.5), cloth=True, sway=lambda p: (p.x - 2.72) / 0.98); k.part = 0.0
    k.write("farm%d" % level, 0.55, 0.6)

MAKE = {"spearman": lambda: spearman("spearman", True), "spearman_far": lambda: spearman("spearman_far", False),
    "farm0": lambda: farm(0), "farm1": lambda: farm(1), "farm2": lambda: farm(2)}
for name in ARGS or MAKE: MAKE[name]()
