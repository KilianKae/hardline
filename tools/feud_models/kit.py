"""Shapes, paint and baked shade for Feudline's models (tools/gen_feud_models.py)."""
import math, os, random
import bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "feud")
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
        k.bm = bmesh.new(); k.col = k.bm.loops.layers.float_color.new("Color"); k.uv = k.bm.loops.layers.uv.new("UVMap"); k.thin = k.bm.faces.layers.int.new("thin")
        k.m = Matrix.Identity(4); k.r = random.Random(seed); k.part = 0.0

    def add(k, b, paint, cloth=False, smooth=True, m=None, vary=0.0, sway=None, thin=False):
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
            g.smooth = smooth; g[k.thin] = thin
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

    def loft(k, pts, paint, sides=8, recalc=True, **kw):
        """A limb or a trunk: pts are (x, y, z, half width, half height) along it."""
        b = bmesh.new(); rows = []; c = [Vector(p[:3]) for p in pts]
        for i, p in enumerate(pts):
            d = (c[min(i + 1, len(c) - 1)] - c[max(i - 1, 0)]).normalized()
            side = d.cross(Vector((0, 0, 1))); side = side.normalized() if side.length > 0.05 else Vector((1, 0, 0))
            if side.x < 0: side = -side
            up = side.cross(d)
            rows.append([b.verts.new(c[i] + side * math.cos(a) * p[3] + up * math.sin(a) * p[4]) for a in (2 * pi * j / sides for j in range(sides))] if p[3] > 1e-4 else [b.verts.new(c[i])])
        for p, q in zip(rows, rows[1:]):
            for i in range(sides):
                j = (i + 1) % sides
                if len(p) == 1 and len(q) == 1: continue
                b.faces.new((p[0], q[j], q[i]) if len(p) == 1 else (p[i], p[j], q[0]) if len(q) == 1 else (p[i], p[j], q[j], q[i]))
        for r in (rows[0], rows[-1]):
            if len(r) > 1: b.faces.new(r)
        bmesh.ops.recalc_face_normals(b, faces=b.faces[:])
        k.add(b, paint, **kw)

    def sheet(k, nu, nv, at, paint, **kw):
        """Cloth, sails, shields: at(u, v) with u and v from 0 to 1."""
        b = bmesh.new(); g = [[b.verts.new(at(i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu + 1)]
        for i in range(nu):
            for j in range(nv): b.faces.new((g[i][j], g[i + 1][j], g[i + 1][j + 1], g[i][j + 1]))
        k.add(b, paint, thin=True, **kw)

    def slab(k, m, w, h, d, paint, vary=0.12, cloth=False):
        """One dressed stone or board of a wall that faces -y: no back, its edges chamfered by their slope."""
        b = bmesh.new(); e = min(0.03, w * 0.15, h * 0.15)
        o = [b.verts.new((x * w / 2, 0, z)) for x, z in ((-1, 0), (1, 0), (1, h), (-1, h))]
        i = [b.verts.new((x * (w / 2 - e), -d, z)) for x, z in ((-1, e), (1, e), (1, h - e), (-1, h - e))]
        b.faces.new(i)
        for q in range(4): b.faces.new((o[q], o[(q + 1) % 4], i[(q + 1) % 4], i[q]))
        k.add(b, paint, m=m, smooth=False, vary=vary, cloth=cloth)

    def boulder(k, m, r, paint, points=14, bevel=0.0, vary=0.05, flat=0.8):
        """A broken stone: the hull of a few points on a ball."""
        b = bmesh.new()
        for i in range(points):
            d = Vector((k.r.gauss(0, 1), k.r.gauss(0, 1), k.r.gauss(0, 1))).normalized() * r * k.r.uniform(0.82, 1.05)
            b.verts.new((d.x, d.y, d.z * flat))
        out = bmesh.ops.convex_hull(b, input=b.verts[:])
        bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS")
        bmesh.ops.dissolve_limit(b, angle_limit=0.3, verts=b.verts[:], edges=b.edges[:])
        if bevel: bmesh.ops.bevel(b, geom=b.edges[:], offset=bevel, segments=1, affect="EDGES")
        bmesh.ops.recalc_face_normals(b, faces=b.faces[:])
        k.add(b, paint, m=m, smooth=False, vary=vary)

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
                    hits = []
                    for n in ((n, -n) if f[k.thin] else (n,)):   # cloth is as bright as its brighter side
                        o = l.vert.co.lerp(f.calc_center_median(), 0.08) + n * 0.012; hit = 0.0
                        for d in dirs:
                            if d.dot(n) < 0: d = -d
                            if d.dot(n) < 0.05: continue
                            t = tree.ray_cast(o, d, reach)[3]
                            if t is not None: hit += 1 - t / reach
                            elif ground and d.z < 0 and o.z / -d.z < reach: hit += 0.6 * (1 - o.z / -d.z / reach)
                        hits.append(hit)
                    hit = min(hits)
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

GOLD, BLACK, HAIR = hx("#e0b64a"), hx("#17130f"), hx("#6e4424")
def cloth(c=0.5): return (c, c, c)
def darker(c, f): return tuple(x * f for x in c)

def turn(axis, a): return Matrix.Rotation(a, 4, axis)
def move(x, y, z): return Matrix.Translation((x, y, z))
