"""Feudline's trees, stones, ore and ploughed soil. Trees are drawn by the hundred: _far is a plain one."""
from kit import *

BARK, FIR, LEAF = hx("#5a4330"), hx("#3b6130"), hx("#5d8432")

def fir(k, fine):
    """Boughs in whorls that droop and end ragged."""
    k.lathe([(0.27, -0.2), (0.19, 0.3), (0.13, 1.6), (0.03, 4.2)], BARK, 7 if fine else 4)
    tiers = 6 if fine else 4
    for i in range(tiers):
        t = i / (tiers - 1); z = 0.95 + 3.0 * t; r = (1.5 - 1.2 * t ** 0.9) * k.r.uniform(0.93, 1.06); n = (9 if t < 0.5 else 7) if fine else 6; rise = (1.25 if fine else 1.5) - 0.25 * t
        b = bmesh.new(); tip = b.verts.new((0, 0, z + rise)); a0 = k.r.random() * 6; mid, out = [], []
        for j in range(n * 2):
            a = a0 + pi * j / n; long = j % 2 == 0; q = r * (k.r.uniform(0.9, 1.12) if long else 0.6)
            mid.append(b.verts.new((math.cos(a) * r * 0.5, math.sin(a) * r * 0.5, z + rise * 0.42 + (0.05 if long else -0.03))))
            out.append(b.verts.new((math.cos(a) * q, math.sin(a) * q, z + (-0.16 if long else 0.1) + k.r.uniform(-0.05, 0.05))))
        for j in range(n * 2): q = (j + 1) % (n * 2); b.faces.new((mid[j], mid[q], tip)); b.faces.new((out[j], out[q], mid[q], mid[j]))
        k.add(b, lambda p, _: darker(FIR, 0.72 + 0.5 * min(1.0, math.hypot(p.x, p.y) / r) + 0.12 * t), smooth=False, vary=0.06)

def broad(k, fine):
    """An oak: a forked trunk, crowns of leaves that catch the light."""
    k.lathe([(0.34, -0.2), (0.22, 0.25), (0.17, 1.4), (0.12, 2.2)], BARK, 7 if fine else 4)
    if fine:
        for a in (0.4, 2.5, 4.5): k.rod((0, 0, 1.2), (math.cos(a) * 0.75, math.sin(a) * 0.75, 2.3), 0.1, 0.05, BARK, 5)
    balls = [(0, 0, 2.95, 1.1), (0.75, 0.2, 2.3, 0.85), (-0.55, 0.65, 2.25, 0.85), (-0.45, -0.7, 2.2, 0.88), (0.45, -0.65, 2.7, 0.75)][:5 if fine else 4]
    def hidden(p, own, share): return any(j != own and Vector((p.x - q[0], p.y - q[1], (p.z - q[2]) / 0.82)).length < q[3] * share for j, q in enumerate(balls))   # inside another ball
    for i, (x, y, z, r) in enumerate(balls):
        if not fine: r *= 1.12
        b = bmesh.new(); bmesh.ops.create_icosphere(b, subdivisions=2 if fine else 1, radius=r)
        for v in b.verts: v.co *= k.r.uniform(0.86, 1.12); v.co.z *= 0.82
        tone = k.r.uniform(0.92, 1.08); at = move(x, y, z)
        bmesh.ops.delete(b, geom=[f for f in b.faces if all(hidden(at @ v.co, i, 0.84) for v in f.verts)], context="FACES")
        k.add(b, lambda p, _: darker(LEAF, tone * (0.78 + 0.3 * (p.z / r * 0.5 + 0.5))), smooth=False, m=at)
        for j in range(46 if fine else 0):   # sprigs that break the outline
            d = Vector((k.r.gauss(0, 1), k.r.gauss(0, 1), k.r.gauss(0.25, 1))).normalized()
            if d.z < -0.45 or hidden(at @ (d * r * 0.9), i, 0.95): continue   # nobody looks from below
            m = at @ move(d.x * r * 0.93, d.y * r * 0.93, d.z * r * 0.78) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4() @ turn("Z", k.r.random() * 6) @ turn("X", k.r.uniform(0.55, 1.3))
            w = k.r.uniform(0.15, 0.24); b = bmesh.new(); v = [b.verts.new(q) for q in ((0, 0, w * 2.6), (w, 0.03, w * 1.1), (0, 0, -w * 0.3), (-w, 0.03, w * 1.1))]; b.faces.new(v)
            k.add(b, darker(LEAF, 1.12), m=m, vary=0.16, smooth=False, thin=True)

def rock(k, _):
    k.boulder(move(0, 0, 0.35), 1.3, STONE, 26, bevel=0.05, flat=0.95); k.boulder(move(0.75, -0.55, 0.05), 0.72, STONE_DARK, 18, bevel=0.035); k.boulder(move(-0.8, 0.5, 0.0), 0.6, STONE, 16, bevel=0.03)
    for i in range(7): a = i * 2.3; k.boulder(move(math.cos(a) * 1.4, math.sin(a) * 1.4, 0.0), k.r.uniform(0.13, 0.27), STONE_DARK if i % 2 else STONE, 9)

def ore(k, _):
    """Broken ground with iron in it: grey stone, rust-red lumps, a glint of metal."""
    red = hx("#80503c")
    for i in range(12):
        a = i * 2.4; r = 0.28 + 0.125 * i; s = k.r.uniform(0.38, 0.6)
        k.boulder(move(math.cos(a) * r, math.sin(a) * r, s * 0.32) @ turn("Z", a), s, red if i % 2 == 0 else hx("#6a7079"), 15, bevel=0.02, vary=0.14)
        for j in range(3): b = a + j * 2; k.boulder(move(math.cos(a) * r + math.cos(b) * s * 0.75, math.sin(a) * r + math.sin(b) * s * 0.75, s * 0.55), 0.1, hx("#c9835c") if i % 2 == 0 else hx("#b9c2ca"), 8)
    for i in range(12): a = i * 1.7; k.boulder(move(math.cos(a) * 1.75, math.sin(a) * 1.75, 0.02), k.r.uniform(0.1, 0.2), red if i % 3 else STONE_DARK, 8, vary=0.15)

def stone(k, _): k.boulder(move(0, 0, 0), 0.6, STONE, 24, bevel=0.03, flat=1.0)

def plot(k, _):
    """Five ploughed ridges with clods."""
    soil, ridge = hx("#5a3d24"), hx("#6e4c2d")
    k.box((0, 0, -0.3), (3.8, 3.8, 0.35), soil, 0)
    for i in range(5):
        y = i * 0.72 - 1.44; k.loft([(-1.8, y, 0.04, 0.2, 0.05)] + [(-1.5 + j * 0.6, y + k.r.uniform(-0.03, 0.03), 0.06, 0.24, 0.1 * k.r.uniform(0.8, 1.2)) for j in range(1, 6, 2)] + [(1.8, y, 0.04, 0.2, 0.05)], ridge, 4, smooth=False, vary=0.08)
        for j in range(2): k.boulder(move(k.r.uniform(-1.7, 1.7), y + 0.36 * k.r.uniform(-1, 1), 0.06), 0.09, ridge, 5, vary=0.15)

def thing(name, make, fine=True, reach=0.8, strength=0.6, ground=True):
    k = Kit(31); make(k, fine); k.write(name, reach, strength, ground)

MAKE = {"tree0": lambda: thing("tree0", fir, True, 0.9, 0.75), "tree0_far": lambda: thing("tree0_far", fir, False, 0.9, 0.6), "tree1": lambda: thing("tree1", broad, True, 0.9, 0.75), "tree1_far": lambda: thing("tree1_far", broad, False, 0.9, 0.6),
    "rock": lambda: thing("rock", rock), "ore": lambda: thing("ore", ore), "stone": lambda: thing("stone", stone, ground=False), "plot": lambda: thing("plot", plot)}
