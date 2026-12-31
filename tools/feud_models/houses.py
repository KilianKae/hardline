"""Feudline's buildings. The game's (x, y, z) is (x, -z, y) here."""
from kit import *
from people import flag, PALE
from engines import beam, merlons, wheel, crew

# ------------------------------------------------------------------------------- the farm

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

def straw_roof(k, sx, sy, z, rise, colour, shingle=False, tile=False):
    """A gable along x: bundles of straw in overlapping courses with a ragged edge, shakes (shingle) or clay tiles."""
    half = sy / 2; slope = math.atan2(rise, half); run = math.hypot(rise, half)
    shingle = shingle or tile
    rows, wide, thick, lean = (max(5, round(run / 0.34)), 0.3, 0.07, -0.06) if tile else (7, 0.34, 0.055, -0.045) if shingle else (5, 0.115, 0.15, -0.075)
    step = run / rows
    for s in (-1, 1):
        for i in range(rows):
            n = int(sx / wide); w = sx / n; course = k.r.uniform(0.95, 1.05) * (0.9 + 0.1 * i / rows)
            for j in range(n):
                rag = 0.025 if shingle else (0.15 if i == 0 else 0.09)
                lo = i * step - k.r.uniform(0, rag); hi = (i + 1) * step + 0.12
                x = -sx / 2 + (j + 0.5 + (0.5 * (i % 2) - 0.25 if shingle else 0)) * w
                m = turn("Z", 0 if s < 0 else pi) @ move(x, -half, z) @ turn("X", slope) @ move(0, (lo + hi) / 2, 0.03 + k.r.uniform(-0.014, 0.014))
                k.box((0, 0, 0), (w * (0.95 if shingle else 1.25), hi - lo, thick), tuple(c * course for c in colour), 0.012 if shingle and not tile else 0, m=m @ turn("X", lean) @ turn("Z", 0 if shingle else k.r.uniform(-0.05, 0.05)), jitter=0.01, vary=0.13 if shingle else 0.09)
    if shingle:
        for i in range(int(sx / 0.4)): k.box((-sx / 2 + (i + 0.5) * sx / int(sx / 0.4), 0, z + rise), (0.42, 0.22, 0.12), darker(colour, 0.85) if tile else WOOD_DARK, 0.03, vary=0.12)
        return
    n = int(sx / 0.13)   # the ridge: straw folded over it, held by rods and crossed spars
    for j in range(n):
        x = -sx / 2 + (j + 0.5) * sx / n; c = tuple(q * 0.88 for q in colour)
        for s in (-1, 1): k.box((0, 0, 0), (sx / n * 1.2, 0.36 + k.r.uniform(-0.03, 0.04), 0.09), c, 0, m=move(x, s * 0.15, z + rise + 0.03) @ turn("X", -s * slope), vary=0.09)
    for s in (-1, 1):
        for d in (0.12, 0.3):
            k.rod((-sx / 2, s * d, z + rise + 0.17 - d * math.tan(slope)), (sx / 2, s * d, z + rise + 0.17 - d * math.tan(slope)), 0.018, 0.018, WOOD, 4)

def house(k, sx, sy, h, rise, roof, over=0.3, shingle=False, barn=False, tile=False, wins=(-0.01,), posts=(-0.18, 0.16), door=0.3):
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
            for x in posts: beam(k, (x * sx, s * (hy + e), foot), (x * sx, s * (hy + e), h), 0.12)
            beam(k, (-hx_ + 0.06, s * (hy + e * 0.8), foot + 0.1), (-0.2 * sx, s * (hy + e * 0.8), h - 0.12), 0.09)
            beam(k, (s * (hx_ + e), 0, foot), (s * (hx_ + e), 0, h + rise * 0.9), 0.13)
            beam(k, (s * (hx_ + e * 0.8), -hy + 0.1, h), (s * (hx_ + e * 0.8), -0.05, h + rise * 0.55), 0.09)
            beam(k, (s * (hx_ + e * 0.8), hy - 0.1, h), (s * (hx_ + e * 0.8), 0.05, h + rise * 0.55), 0.09)
    # The door, and windows with shutters.
    dx = sx * door; dw = 0.62 if not barn else 1.1; dh = 1.22 if not barn else 1.45
    if barn: dx = 0
    k.box((dx, -hy - 0.03, 0.02), (dw + 0.2, 0.1, dh + 0.1), WOOD_DARK, 0.02)
    for i in range(5 if not barn else 8):
        n = 5 if not barn else 8
        k.box((dx - dw / 2 + (i + 0.5) * dw / n, -hy - 0.085, 0.04), (dw / n * 0.93, 0.05, dh), WOOD if not barn else WOOD_PALE, 0.01, vary=0.15)
    for z in (0.3, 0.92): k.box((dx, -hy - 0.12, z), (dw * 0.94, 0.02, 0.05), IRON, 0.0)
    k.box((dx, -hy - 0.22, -0.02), (dw + 0.3, 0.4, 0.09), STONE, 0.03)
    if not barn:
        for m in [move(sx * w, -hy, 0.78) for w in wins] + [turn("Z", pi) @ move(sx * w, -hy, 0.78) for w in wins] + [turn("Z", pi / 2) @ move(-sy * 0.24, -hx_, 0.72)]:
            old = k.m; k.m = old @ m
            k.box((0, -0.02, 0), (0.44, 0.09, 0.48), WOOD_DARK, 0.015); k.box((0, -0.062, 0.05), (0.33, 0.02, 0.38), GLASS, 0)
            k.box((0, -0.075, 0.05), (0.03, 0.02, 0.38), WOOD_DARK, 0); k.box((0, -0.075, 0.22), (0.33, 0.02, 0.03), WOOD_DARK, 0)
            for s in (-1, 1): k.box((s * 0.34, -0.055, 0.02), (0.22, 0.04, 0.44), WOOD, 0.01, vary=0.1)
            k.box((0, -0.1, -0.05), (0.56, 0.12, 0.05), WOOD, 0.01); k.m = old
    straw_roof(k, sx + over * 2, sy + over * 2.2, h - 0.12, rise + 0.22, roof, shingle=shingle, tile=tile)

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
    flag(k, 2.7, -0.6, 1.95, 0.98, 0.68, 0.0, 0.05)
    k.write("farm%d" % level, 0.55, 0.6)


# ------------------------------------------------------------------------------- walls and goods

def wall(k, m, w, h, paint=STONE, bw=0.6, bh=0.34, d=0.07, t=0.0, holes=()):
    """Courses of dressed stone on a face that looks to -y; t narrows it upwards. holes: (x0, x1, z0, z1) left free."""
    rows = max(1, round(h / bh)); bh = h / rows
    k.sheet(1, 1, lambda u, v: Vector(((u - 0.5) * w * (1 - t * v), 0, h * v)), darker(STONE_DARK, 0.6), m=m)
    for i in range(rows):
        ww = w * (1 - t * (i + 0.5) / rows); x = -ww / 2; first = True
        while x < ww / 2 - 0.02:
            b = bw * k.r.uniform(0.7, 1.3) * (0.5 if first and i % 2 else 1); first = False
            if ww / 2 - x - b < bw * 0.4: b = ww / 2 - x
            c = x + b / 2; z = (i + 0.5) * bh
            if not any(x0 < c < x1 and z0 < z < z1 for x0, x1, z0, z1 in holes):
                k.slab(m @ move(c, 0, i * bh), b * 0.98, bh * 0.97, d * k.r.uniform(0.5, 1.15), paint if k.r.random() < 0.8 else STONE_DARK, 0.1)
            x += b

def keep(k, x, y, z, sx, sy, h, paint=STONE, **kw):
    """A square tower of four walls."""
    for w, o, a in ((sx, sy, 0), (sx, sy, pi), (sy, sx, pi / 2), (sy, sx, -pi / 2)): wall(k, move(x, y, z) @ turn("Z", a) @ move(0, -o / 2, 0), w, h, paint, **kw)
    k.sheet(1, 1, lambda u, v: Vector((x + (u - 0.5) * sx, y + (v - 0.5) * sy, z + h)), STONE_DARK)

def drum(k, x, y, z, r0, r1, h, paint=STONE, bw=0.55, bh=0.36):
    """A round tower."""
    k.lathe([(r0, 0), (r1, h)], darker(STONE_DARK, 0.6), 18, m=move(x, y, z)); rows = round(h / bh)
    for i in range(rows):
        r = r0 + (r1 - r0) * (i + 0.5) / rows; n = max(8, round(2 * pi * r / bw)); b = 2 * r * math.sin(pi / n)
        for j in range(n): k.slab(move(x, y, z + i * h / rows) @ turn("Z", 2 * pi * (j + 0.5 * (i % 2)) / n) @ move(0, -r * math.cos(pi / n), 0), b * 0.98, h / rows * 0.97, 0.07 * k.r.uniform(0.6, 1.2), paint if k.r.random() < 0.8 else STONE_DARK, 0.1)

def spire(k, x, y, z, r, h, paint, dye=False, sides=12):
    """A tiled cone, or one of cloth in the side's colour."""
    k.lathe([(r * 0.97, 0), (r * 0.5, h * 0.44), (0.0, h * 0.98)], cloth(0.3) if dye else darker(paint, 0.6), sides, m=move(x, y, z), cloth=dye, smooth=False)
    rows = max(4, round(math.hypot(r, h) / 0.36)); s = math.atan2(h, r)
    for i in range(rows):
        t = i / rows; rad = r * (1 - t) * (1.03 - 0.1 * math.sin(pi * t)); n = max(5, round(2 * pi * rad / 0.36))
        for j in range(n):
            m = move(x, y, z + h * t - 0.04) @ turn("Z", 2 * pi * (j + 0.5 * (i % 2)) / n) @ move(0, -rad, 0) @ turn("X", -(pi / 2 - s))
            k.slab(m, 2 * pi * rad / n, math.hypot(r, h) / rows * 1.18, 0.05, cloth(0.52 + k.r.uniform(-0.09, 0.09)) if dye else paint, 0.0 if dye else 0.16, cloth=dye)
    k.lathe([(0.05, -0.1), (0.1, 0.05), (0.04, 0.12), (0.0, 0.45)], GOLD, 7, m=move(x, y, z + h * 0.96))

def barrel(k, x, y, z=0.0, s=1.0, lie=None):
    m = move(x, y, z) if lie is None else move(x, y, z + 0.24 * s) @ turn("Z", lie) @ turn("X", pi / 2) @ move(0, 0, -0.33 * s)
    k.lathe([(0.2 * s, 0), (0.25 * s, 0.2 * s), (0.25 * s, 0.46 * s), (0.2 * s, 0.66 * s)], lambda p, _: darker(WOOD, 0.85 + 0.25 * (int(math.atan2(p.y, p.x) * 4 + 20) % 2)), 11, m=m, smooth=False)
    for q in (0.1, 0.5): k.lathe([(0.245 * s, q * s), (0.255 * s, (q + 0.06) * s)], IRON, 11, m=m, cap=False)

def sack(k, x, y, z=0.0, s=1.0, c=None):
    k.lathe([(0.0, 0), (0.2, 0.02), (0.25, 0.16), (0.2, 0.36), (0.07, 0.46), (0.1, 0.55), (0.0, 0.53)], c or hx("#b89d6c"), 9, m=move(x, y, z) @ turn("Z", k.r.random() * 6) @ turn("X", k.r.uniform(-0.12, 0.12)) @ Matrix.Scale(s, 4), squash=0.8, vary=0.12)

def crate(k, x, y, z=0.0, s=0.5, a=0.0):
    m = move(x, y, z) @ turn("Z", a); k.box((0, 0, 0.02), (s * 0.92, s * 0.92, s * 0.94), WOOD, 0, m=m)
    for i in (-1, 1):
        for j in (-1, 1): k.box((i * s * 0.44, j * s * 0.44, 0), (s * 0.14, s * 0.14, s), WOOD_PALE, 0.01, m=m)
        for q in (0, s * 0.87):
            k.box((0, i * s * 0.46, q), (s, s * 0.08, s * 0.13), WOOD_PALE, 0, m=m); k.box((i * s * 0.46, 0, q), (s * 0.08, s, s * 0.13), WOOD_PALE, 0, m=m)

def heap(k, x, y, r, n, paints, size=0.28):
    """Ore or stones, piled."""
    for i in range(n):
        t = math.sqrt(i / n); a = i * 2.4
        k.boulder(move(x + math.cos(a) * r * t, y + math.sin(a) * r * t, (1 - t) * r * 0.75 + size * 0.3) @ turn("Z", a), size * k.r.uniform(0.75, 1.2), paints[i % len(paints)], 11, vary=0.14)

def yard_floor(k, half, c, cobbles=0):
    """Trodden ground with a ragged edge."""
    n = 32; b = bmesh.new(); mid = b.verts.new((0, 0, 0.06)); ring, low = [], []
    for i in range(n):
        a = 2 * pi * i / n; e = half / max(abs(math.cos(a)), abs(math.sin(a))); e = min(e, half * 1.25) * k.r.uniform(0.95, 1.02)
        ring.append(b.verts.new((math.cos(a) * e * 0.96, math.sin(a) * e * 0.96, 0.05))); low.append(b.verts.new((math.cos(a) * e * 1.04, math.sin(a) * e * 1.04, -0.4)))
    for i in range(n): j = (i + 1) % n; b.faces.new((mid, ring[i], ring[j])); b.faces.new((ring[i], low[i], low[j], ring[j]))
    k.add(b, c, smooth=False)
    for i in range(cobbles):
        x, y = k.r.uniform(-half, half) * 0.92, k.r.uniform(-half, half) * 0.92
        k.lathe([(0.17, 0), (0.13, 0.05), (0.0, 0.06)], STONE if i % 3 else STONE_DARK, 6, m=move(x, y, 0.045) @ turn("Z", i), vary=0.15, smooth=False)

def torch(k, x, y, z):
    k.rod((x, y, z), (x, y, z + 0.45), 0.03, 0.05, WOOD_DARK, 5); k.lathe([(0.06, 0), (0.09, 0.08), (0.0, 0.3)], hx("#ffb040"), 6, m=move(x, y, z + 0.42))

# ------------------------------------------------------------------------------- the buildings

RUST, SLATE, FLOOR = hx("#8a5038"), hx("#5a5a60"), hx("#8d7146")

def headframe(k, half_x, half_y, h, top, w):
    """Four leaning legs with braces."""
    c = [(sx, sy) for sx in (-1, 1) for sy in (-1, 1)]
    for sx, sy in c: beam(k, (sx * half_x, sy * half_y, 0), (sx * half_x * top, sy * half_y * top, h), w, WOOD)
    at = lambda sx, sy, q: (sx * half_x * (1 + (top - 1) * q), sy * half_y * (1 + (top - 1) * q), h * q)
    for q in (0.42, 0.75):
        for s in (-1, 1): beam(k, at(-1, s, q), at(1, s, q), w * 0.65); beam(k, at(s, -1, q), at(s, 1, q), w * 0.65)
    for s in (-1, 1): beam(k, at(s, -1, 0.42), at(s, 1, 0.75), w * 0.55); beam(k, at(-1, s, 0.42), at(1, s, 0.75), w * 0.55)

def shaft(k, r, n):
    for q in range(2):
        for i in range(n): k.box((0, 0, 0), (2 * pi * r / n * 0.95, 0.42, 0.24), STONE if (i + q) % 3 else STONE_DARK, 0.04, m=turn("Z", 2 * pi * (i + q * 0.5) / n) @ move(0, -r + q * 0.05, q * 0.2 - 0.03), jitter=0.02, vary=0.14)
    k.lathe([(r * 0.86, 0.1), (r * 0.85, 0.12)], BLACK, 14)

def cart(k, x, y, a, load):
    old = k.m; k.m = old @ move(x, y, 0.0) @ turn("Z", a)
    for s in (-1, 1):
        k.box((s * 0.33, 0, 0.0), (0.06, 1.5, 0.05), IRON, 0)
        for q in (-0.25, 0.25): wheel(k, s * 0.33, q, 0.2, 0.16, 0.06, solid=True)
    k.box((0, 0, 0.28), (0.62, 0.9, 0.08), WOOD_DARK, 0)
    for s in (-1, 1): k.box((s * 0.32, 0, 0.32), (0.05, 0.95, 0.38), WOOD, 0.01, vary=0.1); k.box((0, s * 0.46, 0.32), (0.66, 0.05, 0.38), WOOD, 0.01, vary=0.1)
    for i in range(9): k.boulder(move(k.r.uniform(-0.2, 0.2), k.r.uniform(-0.32, 0.32), 0.66 + 0.05 * (i % 3)), 0.17, load[i % len(load)], 10, vary=0.15)
    k.m = old

def mine(k):
    ores = [RUST, IRON, hx("#6b4a3e")]
    shaft(k, 1.35, 15); headframe(k, 1.3, 1.2, 3.55, 0.6, 0.2)
    k.rod((-1.0, 0, 1.75), (1.0, 0, 1.75), 0.06, 0.06, IRON, 7); k.lathe([(0.2, -0.55), (0.2, 0.55)], WOOD_PALE, 10, m=move(0, 0, 1.75) @ turn("Y", pi / 2))
    for i in range(4): k.lathe([(0.215, -0.42 + i * 0.22), (0.215, -0.3 + i * 0.22)], PALE, 10, m=move(0, 0, 1.75) @ turn("Y", pi / 2), cap=False)
    k.rod((0, -0.2, 1.75), (0, -0.2, 0.7), 0.02, 0.02, PALE, 4); k.lathe([(0.16, 0), (0.21, 0.34)], WOOD, 9, m=move(0, -0.2, 0.38)); k.lathe([(0.2, 0.05), (0.205, 0.1)], IRON, 9, m=move(0, -0.2, 0.38), cap=False)
    for i in range(5): k.boulder(move(0.1 * (i % 3 - 1), -0.2 + 0.08 * (i % 2), 0.72), 0.1, ores[i % 3], 9)
    straw_roof(k, 2.5, 2.4, 3.4, 0.95, hx("#94663a"), shingle=True)
    heap(k, 1.5, -1.5, 0.62, 16, ores, 0.26); heap(k, -1.55, -1.45, 0.45, 9, [IRON, STONE_DARK], 0.22)
    cart(k, 0.15, -1.95, pi / 2 - 0.15, ores); crate(k, 1.65, 1.3, 0, 0.55, 0.3); barrel(k, 1.1, 1.65); torch(k, 0.95, -1.12, 1.3)
    k.rod((-0.5, -1.55, 0), (-0.75, -1.3, 0.95), 0.025, 0.025, WOOD_PALE, 5); k.box((-0.75, -1.3, 0.9), (0.5, 0.06, 0.07), IRON, 0.02)
    flag(k, -1.6, 1.5, 2.2, 1.0, 0.7)

def deep(k):
    ores = [RUST, IRON, hx("#6b4a3e")]
    shaft(k, 1.6, 17); headframe(k, 1.5, 1.35, 5.4, 0.55, 0.26)
    k.box((0, 0, 5.3), (1.95, 1.75, 0.2), WOOD_DARK, 0.03); wheel(k, 0.0, 0, 5.75, 1.3, 0.26, 10)
    for s in (-1, 1): beam(k, (s * 0.3, -0.7, 5.4), (s * 0.3, 0, 5.8), 0.14); beam(k, (s * 0.3, 0.7, 5.4), (s * 0.3, 0, 5.8), 0.14)
    k.rod((0, -1.28, 5.7), (0, -0.3, 0.9), 0.03, 0.03, PALE, 4); k.box((0, -0.3, 0.42), (0.7, 0.7, 0.5), WOOD, 0.03)
    for i in range(6): k.boulder(move(0.16 * (i % 3 - 1), -0.42 + 0.22 * (i % 2), 0.95), 0.16, ores[i % 3], 10)
    k.m = move(1.55, 1.2, 0) @ turn("Z", -0.0); house(k, 1.55, 1.7, 1.45, 0.8, TILE, 0.18, tile=True, wins=(), posts=(), door=0.0); k.m = Matrix.Identity(4)
    heap(k, 1.65, -1.65, 0.75, 20, ores, 0.28); heap(k, -1.7, -1.6, 0.62, 14, [IRON, RUST], 0.26); cart(k, 0.2, -2.05, pi / 2 + 0.1, ores)
    barrel(k, -1.75, 0.6); barrel(k, -1.75, 1.05); crate(k, -1.25, 1.75, 0, 0.55, 0.2); torch(k, -0.95, -1.25, 1.6); torch(k, 0.95, -1.25, 1.6)
    flag(k, -1.8, 1.7, 3.4, 1.3, 0.9, 0.0, 0.06)

def smithy(k):
    yard_floor(k, 2.9, hx("#77705f"), 60)
    k.m = move(0, 1.2, 0)
    k.box((0, 0, 0), (4.4, 2.6, 2.2), darker(STONE_DARK, 0.6), 0)
    keep(k, 0, 0, 0, 4.5, 2.7, 2.2, holes=()); straw_roof(k, 5.2, 3.4, 2.1, 1.65, SLATE, tile=True)
    for s in (-1, 1): k.sheet(1, 1, lambda u, v: Vector((s * 2.2, (u - 0.5) * 2.7 * (1 - v), 2.2 + 1.5 * v)), STONE_DARK)
    k.box((1.35, -1.4, 0.02), (0.95, 0.1, 1.55), WOOD_DARK, 0.02)
    for i in range(5): k.box((1.0 + i * 0.175, -1.46, 0.04), (0.16, 0.05, 1.42), WOOD, 0.01, vary=0.15)
    k.box((0.2, -1.42, 0.95), (0.6, 0.08, 0.55), WOOD_DARK, 0.02); k.box((0.2, -1.46, 1.01), (0.48, 0.03, 0.43), hx("#ff9a3c"), 0)
    for x in (0.08, 0.32): k.box((x, -1.48, 1.0), (0.03, 0.03, 0.45), IRON, 0)
    k.m = Matrix.Identity(4)
    for i, z in enumerate((0, 1.7, 3.3)): keep(k, -1.6, 1.4, z, 1.15 - i * 0.14, 1.15 - i * 0.14, 1.72 if i < 2 else 1.6, STONE_DARK, bw=0.4, bh=0.3)
    k.box((-1.6, 1.4, 4.88), (1.05, 1.05, 0.14), STONE, 0.04); k.box((-1.6, 1.4, 5.0), (0.6, 0.6, 0.04), BLACK, 0)
    for x in (-2.3, 0.0, 2.3): beam(k, (x, -2.35, 0), (x, -2.35, 1.8), 0.2)   # the lean-to over the forge
    beam(k, (-2.5, -2.35, 1.8), (2.5, -2.35, 1.8), 0.18)
    for i in range(13): k.box((0, 0, 0), (0.37, 2.75, 0.07), WOOD if i % 4 else WOOD_PALE, 0.01, m=move(-2.28 + i * 0.38, -1.2, 2.18) @ turn("X", 0.3), vary=0.16)
    keep(k, -1.0, -1.1, 0, 1.3, 1.0, 0.85, STONE_DARK, bw=0.35, bh=0.21); k.lathe([(0.55, 0.38, 0), (0.45, 0.3, 0.1), (0, 0.14)], hx("#ffa23a"), 10, m=move(-1.0, -1.1, 0.84), smooth=False)
    for i in range(12): k.boulder(move(-1.0 + k.r.uniform(-0.5, 0.5), -1.1 + k.r.uniform(-0.36, 0.36), 0.92), 0.1, BLACK if i % 2 else hx("#ff6a1e"), 8)
    k.loft([(-1.9, -1.1, 0.75, 0.05, 0.05), (-2.05, -1.1, 0.8, 0.1, 0.25), (-2.5, -1.1, 0.9, 0.12, 0.32), (-2.6, -1.1, 0.9, 0, 0)], LEATHER, 8)   # bellows
    k.lathe([(0.3, 0), (0.27, 0.5)], WOOD_DARK, 10, m=move(0.7, -1.7, 0), smooth=False); k.box((0.7, -1.7, 0.5), (0.42, 0.24, 0.1), IRON, 0.02); k.box((0.7, -1.7, 0.6), (0.26, 0.16, 0.1), IRON, 0)
    k.box((0.72, -1.7, 0.7), (0.66, 0.26, 0.15), STEEL, 0.03); k.loft([(0.4, -1.7, 0.78, 0.1, 0.06), (0.1, -1.7, 0.81, 0.0, 0.0)], STEEL, 6)
    k.box((0.75, -1.72, 0.86), (0.5, 0.06, 0.03), hx("#ff7a28"), 0)
    beam(k, (1.4, -0.75, 1.0), (2.6, -0.75, 1.0), 0.09); beam(k, (1.4, -0.75, 0.0), (1.4, -0.75, 1.0), 0.09); beam(k, (2.6, -0.75, 0), (2.6, -0.75, 1.0), 0.09)   # blades and shields for sale
    for i in range(5):
        m = move(1.55 + i * 0.22, -0.95, 0.05) @ turn("X", -0.17); k.lathe([(0.0, 0), (0.045, 0.014, 0.2), (0.05, 0.016, 1.0)], hx("#cfd6dc"), 4, m=m, smooth=False); k.box((0, 0, 1.0), (0.18, 0.05, 0.04), GOLD, 0, m=m); k.lathe([(0.02, 1.02), (0.025, 1.2)], LEATHER, 5, m=m)
    for i, x in enumerate((-1.9, -0.65)): k.lathe([(0.3, 0), (0.28, 0.04), (0.0, 0.1)], cloth(0.55), 14, m=move(x, -2.47, 1.35) @ turn("X", pi / 2), cloth=True); k.lathe([(0.09, 0.07), (0, 0.15)], STEEL, 7, m=move(x, -2.47, 1.35) @ turn("X", pi / 2))
    barrel(k, 2.35, -1.75); k.lathe([(0.21, 0), (0.0, 0.01)], hx("#4d6b78"), 10, m=move(2.35, -1.75, 0.66)); heap(k, -2.25, -1.95, 0.32, 9, [BLACK, hx("#2b2724")], 0.17); crate(k, 2.45, 2.75 - 0.4, 0, 0.5, 0.2)
    flag(k, 2.6, 2.6, 3.0, 1.1, 0.8)

def manor(k):
    yard_floor(k, 2.95, hx("#8d7b52"), 30)
    k.m = move(0.95, -0.6, 0); house(k, 3.5, 2.5, 2.75, 1.75, TILE, 0.3, tile=True, wins=(-0.32, -0.05), posts=(-0.18, 0.12))
    e = 1.285   # the upper floor
    for s in (-1, 1):
        beam(k, (-1.8, s * e, 1.62), (1.8, s * e, 1.62), 0.15)
        for x in (-1.15, -0.2, 0.95): k.box((x, s * (e + 0.01), 1.85), (0.46, 0.08, 0.56), WOOD_DARK, 0.015); k.box((x, s * (e + 0.05), 1.9), (0.36, 0.03, 0.46), GLASS, 0); k.box((x, s * (e + 0.07), 1.9), (0.03, 0.02, 0.46), WOOD_DARK, 0); k.box((x, s * (e + 0.07), 2.12), (0.36, 0.02, 0.03), WOOD_DARK, 0)
    k.box((-1.15, -e - 0.1, 1.72), (0.6, 0.18, 0.12), WOOD, 0.01)
    for i in range(6): k.lathe([(0.0, 0), (0.07, 0.05), (0, 0.12)], hx("#c8443c") if i % 2 else hx("#4e7a34"), 5, m=move(-1.38 + i * 0.09, -e - 0.12, 1.82))
    k.sheet(3, 5, lambda u, v: Vector((0.47 + (u - 0.5) * 0.5, -e - 0.09 - 0.03 * math.sin(v * 6), 2.6 - v * (1.0 + 0.14 * (1 - abs(2 * u - 1))))), cloth(0.55), cloth=True)
    keep(k, 1.25, 0.55, 3.1, 0.52, 0.52, 1.95, STONE_DARK, bw=0.28, bh=0.24); k.box((1.25, 0.55, 5.02), (0.66, 0.66, 0.1), STONE, 0.02); k.box((1.25, 0.55, 5.1), (0.34, 0.34, 0.03), BLACK, 0)
    k.m = move(1.5, 1.95, 0); house(k, 2.4, 1.5, 1.5, 0.95, hx("#94663a"), 0.22, shingle=True, wins=(), posts=(-0.2,))
    k.m = move(-2.0, 1.9, 0)   # the great mill
    k.lathe([(1.15, 0), (0.8, 4.4)], lambda p, n: tuple(c * (0.82 + 0.18 * min(1, p.z / 2)) for c in PLASTER), 18)
    for i in range(45):
        a = i * 2 * pi / 15 + (i // 15) * 0.21; k.box((0, 0, 0), (0.46, 0.16, 0.24), STONE if i % 3 else STONE_DARK, 0.04, m=turn("Z", a) @ move(0, -1.12 + 0.03 * (i // 15), (i // 15) * 0.23), vary=0.14, jitter=0.015)
    for z, a in ((1.3, -0.25), (2.7, 0.35)): k.box((0, 0, 0), (0.38, 0.1, 0.5), WOOD_DARK, 0.02, m=turn("Z", a) @ move(0, -1.13 + z * 0.08, z)); k.box((0, -0.05, 0.06), (0.26, 0.03, 0.38), GLASS, 0, m=turn("Z", a) @ move(0, -1.13 + z * 0.08, z))
    k.lathe([(0.92, 4.32), (0.94, 4.46), (0.8, 4.5)], WOOD_DARK, 18); spire(k, 0, 0, 4.42, 1.08, 1.3, TILE); k.rod((0, 0, 4.6), (0, -1.15, 4.6), 0.09, 0.09, WOOD_DARK, 7)
    k.m = Matrix.Identity(4)
    for x, y, s in ((-2.2, -1.0, 0.9), (-1.5, -2.2, 0.8)): k.lathe([(0.6, 0), (0.74, 0.18), (0.72, 0.42), (0.6, 0.7), (0.4, 0.96), (0.14, 1.18), (0.0, 1.24)], lambda p, _: tuple(c * (0.85 + 0.2 * k.r.random()) for c in STRAW), 14, m=move(x, y, 0) @ Matrix.Scale(s, 4), smooth=False)
    for i, (x, y) in enumerate(((-0.75, -2.15), (-0.45, -2.35), (-0.4, -2.0))): sack(k, x, y)
    barrel(k, 2.45, -2.25); barrel(k, 0.0, -2.35, 0, 1, 0.3)
    flag(k, 2.75, -2.6, 2.8, 1.2, 0.85)

def market(k):
    yard_floor(k, 2.95, hx("#a08a5e"), 90)
    def stall(goods):
        for i in range(6): k.box((-0.9 + i * 0.36, -0.7, 0.12), (0.34, 0.05, 0.66), WOOD if i % 2 else WOOD_PALE, 0.01, vary=0.12)
        for i in range(3): k.box((0, -0.55 + i * 0.27, 0.8), (2.15, 0.26, 0.06), WOOD_PALE, 0.01, vary=0.12)
        for x in (-1.05, 1.05):
            for y in (0.7, -0.75): k.lathe([(0.055, 0), (0.05, 2.5 if y > 0 else 2.0)], WOOD_DARK, 6, m=move(x, y, 0))
        def awning(u, v): return Vector(((u - 0.5) * 2.4, 0.95 - 1.95 * v, 2.55 - 0.6 * v - 0.1 * math.sin(pi * v) - 0.04 * math.sin(u * 5 * pi) ** 2))
        for i in range(6): k.sheet(2, 4, lambda u, v: awning((i + u) / 6, v), cloth(0.6) if i % 2 == 0 else PALE, cloth=i % 2 == 0)
        for i in range(6): k.sheet(2, 1, lambda u, v: awning((i + u) / 6, 1.0) + Vector((0, -0.02, -v * (0.26 if u in (0.5,) else 0.14))), cloth(0.6) if i % 2 == 0 else PALE, cloth=i % 2 == 0)
        goods()
    def bread():
        for i in range(10): k.lathe([(0.0, 0), (0.12, 0.03), (0.09, 0.1), (0, 0.12)], hx("#c48a45"), 7, m=move(-0.85 + (i % 5) * 0.22, -0.5 + (i // 5) * 0.3, 0.86), vary=0.15)
        for x in (0.45, 0.8): sack(k, x, -0.3, 0.86, 0.7)
    def fruit():
        for j, c in enumerate(("#b5362c", "#7f9a34", "#d98a2b", "#8c3a5a")):
            x = -0.78 + j * 0.52; k.box((x, -0.3, 0.86), (0.46, 0.6, 0.12), WOOD, 0.01)
            for i in range(9): k.lathe([(0.0, -0.07), (0.075, 0), (0, 0.07)], hx(c), 6, m=move(x - 0.13 + (i % 3) * 0.13, -0.48 + (i // 3) * 0.17, 1.0), vary=0.15)
    def iron():
        for i in range(8): k.box((-0.7 + (i % 4) * 0.26, -0.4 + 0.03 * (i // 4), 0.86 + (i // 4) * 0.09), (0.2, 0.42, 0.08), IRON, 0.02, vary=0.1)
        for i in range(3): k.lathe([(0.1, 0), (0.13, 0.14), (0.1, 0.24)], GOLD if i else STEEL, 9, m=move(0.45 + i * 0.26, -0.3, 0.86))
    def wool():
        for i, c in enumerate(("#8c2f39", "#c9a24a", "#3c6a5a", "#d9cfb6", "#5a4a86")): k.rod((-0.8 + i * 0.36, -0.6, 0.99), (-0.8 + i * 0.36, 0.05, 0.99), 0.13, 0.13, hx(c), 9)
    for (x, y, a), g in zip(((-1.6, 1.5, 0), (1.6, 1.5, 0), (-1.6, -1.6, pi), (1.7, -1.5, pi)), (bread, fruit, iron, wool)):
        k.m = move(x, y, 0) @ turn("Z", a); stall(g)
    k.m = Matrix.Identity(4)
    drum(k, 0, 0, 0, 0.72, 0.68, 0.45, bw=0.35, bh=0.225); k.lathe([(0.8, 0.45), (0.8, 0.55), (0.0, 0.56)], STONE, 14, smooth=False)   # the scales
    k.lathe([(0.12, 0.55), (0.16, 0.65), (0.08, 0.75), (0.07, 3.1), (0.12, 3.2), (0.0, 3.4)], WOOD_DARK, 8); k.loft([(x, 0, 3.2 + 0.1 * (1 - abs(x)), 0.05, 0.07) for x in (-1.0, -0.5, 0, 0.5, 1.0)], GOLD, 6)
    for x in (-0.95, 0.95):
        for a in range(3): k.rod((x, 0, 3.18), (x + 0.38 * math.cos(a * 2.1), 0.38 * math.sin(a * 2.1), 2.32), 0.012, 0.012, IRON, 3)
        k.lathe([(0.0, 2.2), (0.25, 2.23), (0.42, 2.34), (0.4, 2.34), (0.2, 2.26), (0.0, 2.25)], GOLD, 14, m=move(x, 0, 0))
    sack(k, -0.95, 0, 2.24, 0.5); k.box((0.95, 0, 2.26), (0.24, 0.24, 0.2), IRON, 0.03)
    for x, y in ((-0.15, 2.2), (0.2, 2.35), (0.05, -2.35)): sack(k, x, y)
    barrel(k, -0.2, -2.0); crate(k, 0.35, -1.9, 0, 0.45, 0.3); crate(k, 2.6, 0.1, 0, 0.5, 0.1); barrel(k, -2.6, 0.0); barrel(k, -2.55, 0.5)
    flag(k, 0, 0, 3.55, 1.1, 0.7, 3.2, 0.04)

def works(k):
    """The Great Yard: two sheds, a slip and the crane that lifts what is built there."""
    yard_floor(k, 5.9, hx("#86704c"), 80)
    for s in (-1, 1):
        k.m = move(s * 4.45, 0, 0) @ turn("Z", s * pi / 2); house(k, 9.4, 2.2, 3.0, 1.35, TILE, 0.3, tile=True, barn=True)
        for x in (-3.4, 3.4): k.sheet(3, 5, lambda u, v: Vector((x + (u - 0.5) * 0.9, -1.3, 2.75 - v * (1.7 + 0.2 * (1 - abs(2 * u - 1))))), cloth(0.55), cloth=True)
    k.m = Matrix.Identity(4)
    for y in range(-4, 5): beam(k, (-2.4, y * 0.95, 0.1), (2.4, y * 0.95, 0.1), 0.28)
    for s in (-1, 1): beam(k, (s * 1.6, -4.6, 0.32), (s * 1.6, 3.6, 0.32), 0.26, WOOD)
    for y in (-2.6, -0.4, 1.8):   # ribs of something great
        for s in (-1, 1): k.loft([(0, y, 0.55, 0.1, 0.1), (s * 1.0, y, 0.62, 0.1, 0.1), (s * 1.65, y, 1.1, 0.09, 0.09), (s * 1.85, y, 2.0, 0.07, 0.07)], WOOD_PALE, 5)
    beam(k, (0, -3.4, 0.55), (0, 2.8, 0.55), 0.26, WOOD_PALE)
    for x in (-1.7, 1.7):   # the crane
        beam(k, (x, 4.4, 0), (x, 4.4, 9.0), 0.42); beam(k, (x, 2.9, 0.1), (x, 4.3, 4.6), 0.24, WOOD); beam(k, (x, 5.6, 0.1), (x, 4.5, 3.6), 0.24, WOOD)
        for z in (2.5, 5.2, 7.6): k.box((x, 4.4, z), (0.52, 0.52, 0.16), IRON, 0.02)
    beam(k, (-1.7, 4.4, 5.2), (1.7, 4.4, 7.6), 0.2, WOOD); beam(k, (1.7, 4.4, 5.2), (-1.7, 4.4, 7.6), 0.2, WOOD); beam(k, (-2.3, 4.4, 8.8), (2.3, 4.4, 8.8), 0.5, WOOD)
    beam(k, (0, 5.4, 8.6), (0, -2.2, 11.0), 0.42, WOOD_PALE); beam(k, (0, 4.4, 9.0), (0, 4.4, 10.8), 0.3)
    for y, z in ((-2.0, 10.95), (1.0, 10.0)): k.rod((0, 4.4, 10.75), (0, y, z), 0.035, 0.035, PALE, 4)
    k.lathe([(0.3, -0.09), (0.3, 0.09)], IRON, 12, m=move(0, -2.1, 10.75) @ turn("Y", pi / 2)); k.rod((0, -2.35, 10.7), (0, -2.35, 5.4), 0.035, 0.035, PALE, 4)
    k.lathe([(0.1, 5.1), (0.14, 5.25), (0.0, 5.45)], IRON, 8, m=move(0, -2.35, 0))
    for sx in (-1, 1):
        for sy in (-1, 1): k.rod((0, -2.35, 5.2), (sx * 0.45, -2.35 + sy * 0.45, 4.55), 0.025, 0.025, PALE, 3)
    k.boulder(move(0, -2.35, 4.2), 0.72, IRON, 22, bevel=0.03)
    wheel(k, -0.75, 4.4, 1.6, 1.45, 0.7, 10); k.rod((-1.7, 4.4, 1.6), (1.7, 4.4, 1.6), 0.12, 0.12, WOOD_DARK, 8); k.rod((0.6, 4.4, 1.75), (0, 5.2, 8.7), 0.035, 0.035, PALE, 4)   # the wheel men walk in
    for x in (-0.55, 0.55): keep(k, x, 5.45, 0, 0.42, 0.9, 5.0, bw=0.4, bh=0.33)
    keep(k, 0, 5.45, 0, 1.5, 1.0, 1.2); keep(k, 0, 5.45, 5.0, 1.6, 1.0, 1.4); spire(k, 0, 5.45, 6.35, 1.15, 1.3, TILE, sides=8)
    k.lathe([(0.0, 5.0), (0.18, 4.95), (0.26, 4.5), (0.4, 4.2), (0.42, 4.12), (0.0, 4.14)], GOLD, 12, m=move(0, 5.2, 0))
    for i in range(12): k.rod((2.55 - (i % 4) * 0.27 - (i // 4) * 0.1, -5.3, 0.18 + (i // 4) * 0.24), (2.55 - (i % 4) * 0.27 - (i // 4) * 0.1, -2.9, 0.18 + (i // 4) * 0.24), 0.14, 0.13, WOOD if i % 3 else WOOD_PALE, 8)
    heap(k, -2.45, -4.7, 0.6, 14, [IRON, STONE_DARK], 0.25); crate(k, -2.5, -3.5, 0, 0.6, 0.2); crate(k, -2.4, -2.8, 0, 0.5, 0.5); barrel(k, 2.6, 2.9); barrel(k, 2.6, 3.4)
    wheel(k, 2.75, -1.8, 0.7, 0.7, 0.2, 8); crew(k, -0.9, -5.0, 0.4, head="straw", collar=None, coat=hx("#c4b088"), sleeve=SKIN); crew(k, 1.0, -4.9, -0.5, head="straw", collar=None, coat=hx("#c4b088"), sleeve=SKIN)
    for x in (-5.0, 5.0): flag(k, x, -5.3, 5.0, 2.0, 1.4, 0.0, 0.09)

def castle(k):
    light, pale = hx("#ada698"), hx("#b9b2a3")
    k.box((0, 0, -0.5), (11.3, 11.3, 0.86), STONE_DARK, 0.1)
    for i in range(26):
        for a in range(4): k.box((0, 0, 0), (0.46, 0.34, 0.5), STONE if (i + a) % 3 else STONE_DARK, 0.06, m=turn("Z", a * pi / 2) @ move(-5.55 + i * 0.44, -5.62, -0.12), jitter=0.03, vary=0.14)
    for i in range(110): k.lathe([(0.2, 0), (0.15, 0.05), (0, 0.06)], STONE if i % 3 else light, 6, m=move(k.r.uniform(-4.3, 4.3), k.r.uniform(-4.3, 4.3), 0.36) @ turn("Z", i), vary=0.14, smooth=False)
    for a in range(4):   # the outer wall, its walk and its merlons
        m = turn("Z", a * pi / 2); gate = ((-1.0, 1.0, 0, 2.6),) if a == 0 else ()
        wall(k, m @ move(0, -5.45, 0.3), 8.3, 2.95, holes=gate); wall(k, m @ move(0, -4.55, 0.3) @ turn("Z", pi), 8.3, 2.95, bw=0.8, bh=0.5)
        k.box((0, 0, 0), (8.6, 0.95, 0.14), STONE_DARK, 0.02, m=m @ move(0, -5.0, 3.2))
        for i in range(9): k.box((0, 0, 0), (0.55, 0.26, 0.62), light, 0.04, m=m @ move(-3.8 + i * 0.95, -5.36, 3.3), vary=0.1)
        for x in (-3.1, 3.1) if a else (): k.box((0, 0, 0), (0.14, 0.12, 0.8), BLACK, 0, m=m @ move(x, -5.5, 1.5))
    for x in (-5.0, 5.0):
        for y in (-5.0, 5.0):   # corner towers with roofs in the side's colour
            drum(k, x, y, -0.1, 1.3, 1.12, 4.7, light); k.lathe([(1.12, 4.45), (1.36, 4.75), (1.38, 4.95), (1.2, 4.98)], STONE, 16, m=move(x, y, 0), smooth=False)
            for i in range(9): k.box((0, 0, 0), (0.5, 0.2, 0.36), pale, 0.03, m=move(x, y, 4.93) @ turn("Z", 2 * pi * i / 9) @ move(0, -1.22, 0), vary=0.1)
            k.lathe([(1.05, 4.9), (1.05, 5.3)], WOOD_DARK, 12, m=move(x, y, 0)); spire(k, x, y, 5.25, 1.5, 2.3, None, dye=True)
            for a in (0.0, pi / 2, pi, -pi / 2): k.box((0, 0, 0), (0.14, 0.12, 0.8), BLACK, 0, m=move(x, y, 2.6) @ turn("Z", a) @ move(0, -1.21, 0))
    keep(k, 0, 1.2, 0.3, 5.5, 4.3, 6.1, light, bw=0.7, bh=0.42)   # the hall
    for sx in (-1, 1):
        for sy in (-1, 1):
            for z in (0.3, 2.3, 4.3): k.box((sx * 2.75, 1.2 + sy * 2.15, z), (0.6, 0.6, 2.0 if z < 4 else 2.05), pale, 0.05, top=0.96, vary=0.06)
    k.m = move(0, 1.2, 0); straw_roof(k, 6.0, 4.9, 6.35, 2.35, TILE, tile=True)
    for s in (-1, 1): k.sheet(1, 1, lambda u, v: Vector((s * 2.8, (u - 0.5) * 4.4 * (1 - v), 6.4 + 2.2 * v)), light); k.lathe([(0.42, 0), (0.42, 0.06), (0.0, 0.07)], hx("#c98f3a"), 14, m=move(s * 2.82, 0, 7.15) @ turn("Y", s * pi / 2))
    k.m = Matrix.Identity(4)
    for y, a in ((-0.95, 0), (3.35, pi)):
        for x in (-1.8, -0.6, 0.6):
            m = move(0, 1.2, 0) @ turn("Z", a) @ move(x, -2.2, 3.6)
            k.box((0, 0, 0), (0.62, 0.14, 1.5), pale, 0.03, m=m); k.box((0, -0.06, 0.12), (0.4, 0.06, 1.0), hx("#c98f3a"), 0, m=m); k.lathe([(0.2, 0), (0.0, 0.01)], hx("#c98f3a"), 10, m=m @ move(0, -0.1, 1.12) @ turn("X", pi / 2)); k.box((0, -0.1, 0.12), (0.05, 0.03, 1.2), STONE_DARK, 0, m=m)
    k.box((-0.6, -1.0, 0.3), (1.3, 0.2, 1.9), pale, 0.04); k.box((-0.6, -1.08, 0.3), (0.95, 0.12, 1.65), WOOD_DARK, 0.02)
    for i in range(4): k.box((-0.6, -1.3 - i * 0.22, 0.3), (1.7, 0.5, 0.36 - i * 0.09), STONE, 0.03)
    keep(k, 2.6, -1.2, 0.3, 2.3, 2.3, 9.2, pale, bw=0.55, bh=0.4)   # the great tower
    k.box((2.6, -1.2, 9.25), (2.75, 2.75, 0.35), STONE, 0.05)
    old = k.m; k.m = move(2.6, -1.2, 0); merlons(k, 9.6, 1.34, 1.24, 0.46, 0.62, 0.24, light)
    for z in (3.0, 5.4, 7.6):
        for a in (2, 3): k.box((0, 0, 0), (0.16, 0.1, 0.9), BLACK, 0, m=turn("Z", a * pi / 2) @ move(0, -1.2, z))
    for a in (0, pi / 2): k.sheet(4, 7, lambda u, v: Vector(((u - 0.5) * 1.05, -1.27 - 0.05 * math.sin(v * 6), 8.9 - v * (3.0 + 0.35 * (1 - abs(2 * u - 1))))), cloth(0.55), m=turn("Z", a), cloth=True); k.sheet(1, 1, lambda u, v: Vector(((u - 0.5) * 0.45, -1.36, 7.2 + 0.5 * v)), GOLD, m=turn("Z", a))
    k.m = old
    for x in (-1.55, 1.55):   # the gate
        drum(k, x, -5.25, 0, 0.98, 0.88, 4.4, light); k.lathe([(0.88, 4.2), (1.08, 4.42), (1.0, 4.5)], STONE, 14, m=move(x, -5.25, 0), smooth=False); spire(k, x, -5.25, 4.45, 1.22, 1.6, TILE)
        k.box((x, -6.16, 2.5), (0.13, 0.1, 0.8), BLACK, 0); torch(k, x * 0.62, -6.05, 2.2)
    wall(k, move(0, -5.7, 2.65), 1.5, 1.1, light, bw=0.4, bh=0.28); k.box((0, -5.3, 3.72), (1.6, 0.9, 0.16), STONE, 0.03)
    for i in range(3): k.box((-0.5 + i * 0.5, -5.66, 3.86), (0.32, 0.2, 0.42), light, 0.03)
    for i in range(9): a = pi * (i + 0.5) / 9; k.box((0, 0, 0), (0.33, 0.22, 0.3), pale, 0.03, m=move(0, -5.78, 1.75) @ turn("Y", a - pi / 2) @ move(0, 0, 0.78), vary=0.08)
    k.box((0, -5.2, 0.3), (1.5, 0.1, 2.3), BLACK, 0)
    for i in range(6): k.box((-0.65 + i * 0.26, -5.5, 0.55), (0.06, 0.06, 2.05), IRON, 0)
    for i in range(4): k.box((0, -5.52, 0.85 + i * 0.45), (1.5, 0.05, 0.06), IRON, 0)
    for i in range(9): k.box((0, -5.95 - i * 0.16, 0.32 - i * 0.045), (1.7, 0.15, 0.09), WOOD if i % 3 else WOOD_PALE, 0.01, vary=0.12)
    for x in (-3.35, 3.35): k.sheet(4, 6, lambda u, v: Vector((x + (u - 0.5) * 0.95, -5.56 - 0.04 * math.sin(v * 6), 3.0 - v * (1.9 + 0.25 * (1 - abs(2 * u - 1))))), cloth(0.55), cloth=True); k.sheet(1, 1, lambda u, v: Vector((x + (u - 0.5) * 0.4, -5.63, 1.95 + 0.42 * v)), GOLD)
    k.m = move(-3.2, -2.9, 0.33); house(k, 1.9, 1.5, 1.25, 0.8, THATCH, 0.18, wins=(), posts=(-0.15,)); k.m = Matrix.Identity(4)
    drum(k, 0.7, -3.2, 0.33, 0.42, 0.42, 0.5, bw=0.3, bh=0.25); k.lathe([(0.32, 0), (0, 0.01)], hx("#35505c"), 12, m=move(0.7, -3.2, 0.84)); beam(k, (0.3, -3.2, 0.8), (0.3, -3.2, 1.6), 0.07); beam(k, (1.1, -3.2, 0.8), (1.1, -3.2, 1.6), 0.07); beam(k, (0.2, -3.2, 1.6), (1.2, -3.2, 1.6), 0.08)
    for x, y in ((3.9, -3.6), (3.5, -3.9), (-3.9, 3.8)): barrel(k, x, y, 0.35)
    crate(k, 3.9, -3.0, 0.35, 0.55, 0.3); crew(k, 2.0, -1.8, 0.2, 0.9, 9.6, legs=None, head="kettle"); crew(k, 3.3, -0.7, 0.9, 0.9, 9.6, legs=None, head="mail", collar=None); crew(k, -2.5, -5.0, 0, 0.95, 3.32, legs=None, head="kettle"); crew(k, 2.6, -5.0, 0.1, 0.95, 3.32, legs=None, head="hood", collar=None)
    flag(k, 2.6, -1.2, 12.0, 2.6, 1.5, 9.6, 0.09)

def yard(k):
    yard_floor(k, 3.95, FLOOR, 24)
    k.m = move(0, 2.3, 0); house(k, 6.4, 2.6, 2.2, 1.7, TILE, 0.32, tile=True, wins=(-0.36, -0.2, 0.36), posts=(-0.28, -0.12, 0.2, 0.43), door=0.06)
    k.sheet(3, 5, lambda u, v: Vector((-0.72 + (u - 0.5) * 0.6, -1.42, 2.05 - v * (1.1 + 0.14 * (1 - abs(2 * u - 1))))), cloth(0.55), cloth=True)
    k.m = Matrix.Identity(4)
    keep(k, -1.75, 2.9, 2.6, 0.55, 0.55, 1.75, STONE_DARK, bw=0.28, bh=0.25); k.box((-1.75, 2.9, 4.32), (0.7, 0.7, 0.1), STONE, 0.02)
    def stake(x, y): h = 1.45 * k.r.uniform(0.9, 1.1); k.lathe([(0.14, -0.05), (0.13, h), (0.0, h + 0.32)], WOOD, 6, m=move(x, y, 0) @ turn("X", k.r.uniform(-0.05, 0.05)) @ turn("Z", k.r.random()), vary=0.22, smooth=False)
    for i in range(25):
        q = 3.8 - i * 0.31
        for s in (-1, 1):
            stake(s * 3.85, q)
            if abs(q) > 1.15: stake(q, -3.85)
    for s in (-1, 1):
        beam(k, (s * 3.72, -3.8, 0.95), (s * 3.72, 3.6, 0.95), 0.09); beam(k, (s * 1.2, -3.72, 0.95), (s * 3.8, -3.72, 0.95), 0.09)
        beam(k, (s * 1.05, -3.85, 0), (s * 1.05, -3.85, 2.5), 0.24); torch(k, s * 1.05, -4.02, 1.6); k.lathe([(0.13, 0), (0.0, 0.2)], IRON, 5, m=move(s * 1.05, -3.85, 2.5))
        n = 8   # the tents: striped panels, a flap, a gilded knob
        for i in range(n):
            a0, a1 = 2 * pi * i / n - pi / 2, 2 * pi * (i + 1) / n - pi / 2
            if i == 0 or i == n - 1: a0, a1 = (a0 + 0.22, a1) if i == 0 else (a0, a1 - 0.22)
            ring = lambda u: Vector((math.cos(a0 + (a1 - a0) * u), math.sin(a0 + (a1 - a0) * u), 0))
            c = (cloth(0.62) if i % 2 else PALE)
            k.sheet(2, 1, lambda u, v: Vector((s * 2.2, -1.55, 0)) + ring(u) * (1.08 - 0.04 * v) + Vector((0, 0, 0.8 * v)), c, cloth=bool(i % 2))
            k.sheet(2, 4, lambda u, v: Vector((s * 2.2, -1.55, 0)) + ring(u) * (1.2 * (1 - v) ** 1.25) + Vector((0, 0, 0.74 + 1.35 * v)), c, cloth=bool(i % 2))
            k.sheet(2, 1, lambda u, v: Vector((s * 2.2, -1.55, 0)) + ring(u) * 1.2 + Vector((0, 0, 0.75 - v * (0.2 if u == 0.5 else 0.08))), GOLD)
        k.lathe([(0.03, 2.0), (0.08, 2.12), (0, 2.3)], GOLD, 7, m=move(s * 2.2, -1.55, 0))
    beam(k, (0, -1.2, 0), (0, -1.2, 1.75), 0.12); k.rod((-0.62, -1.2, 1.28), (0.62, -1.2, 1.28), 0.05, 0.05, WOOD, 6)   # the straw man
    k.lathe([(0.17, 0.7), (0.27, 0.85), (0.26, 1.2), (0.12, 1.42)], STRAW, 9, m=move(0, -1.2, 0), smooth=False, vary=0.1); k.lathe([(0.0, 1.45), (0.14, 1.55), (0.14, 1.7), (0.0, 1.84)], LINEN, 9, m=move(0, -1.2, 0)); k.lathe([(0.24, 1.68), (0.13, 1.76), (0.0, 1.9)], IRON, 9, m=move(0, -1.2, 0))
    for z in (0.9, 1.15): k.lathe([(0.285, z), (0.285, z + 0.05)], LEATHER, 9, m=move(0, -1.2, 0), cap=False)
    k.lathe([(0.28, 0), (0.26, 0.04), (0, 0.09)], cloth(0.55), 12, m=move(-0.55, -1.32, 1.1) @ turn("X", pi / 2), cloth=True)
    for x in (-0.95, 0.95): k.lathe([(0.42, -0.14), (0.42, 0.14)], STRAW, 14, m=move(x * 3.4, -3.1, 0.62) @ turn("X", pi / 2 - 0.12), smooth=False); [k.lathe([(r, 0.142 + i * 0.006), (0, 0.143 + i * 0.006)], c, 14, m=move(x * 3.4, -3.1, 0.62) @ turn("X", pi / 2 - 0.12)) for i, (r, c) in enumerate(((0.32, PALE), (0.21, hx("#b3352c")), (0.09, GOLD)))]   # targets
    beam(k, (1.2, 0.62, 0.95), (2.7, 0.62, 0.95), 0.08); beam(k, (1.25, 0.62, 0), (1.25, 0.62, 1.0), 0.08); beam(k, (2.65, 0.62, 0), (2.65, 0.62, 1.0), 0.08)
    for i in range(6): m = move(1.4 + i * 0.22, 0.42, 0) @ turn("X", -0.18); k.lathe([(0.022, 0), (0.022, 1.7)], WOOD_PALE, 5, m=m); k.lathe([(0.05, 1.68), (0.06, 1.78), (0, 2.0)], STEEL, 4, m=m, squash=0.4, smooth=False)
    barrel(k, -3.25, 0.35); barrel(k, -2.85, 0.55); crate(k, -2.2, 0.5, 0, 0.5, 0.2); k.lathe([(0.3, 0), (0.34, 0.08), (0.0, 0.1)], BLACK, 10, m=move(0.0, -2.6, 0.04))
    for i in range(5): k.rod((0.28 * math.cos(i * 1.26), -2.6 + 0.28 * math.sin(i * 1.26), 0.06), (0, -2.6, 0.32), 0.05, 0.04, WOOD_DARK, 5)
    k.lathe([(0.14, 0.1), (0.18, 0.22), (0.0, 0.6)], hx("#ffa030"), 7, m=move(0, -2.6, 0)); flag(k, 3.3, 3.3, 4.2, 1.8, 1.2, 0.0, 0.08)

def tower(k):
    at = lambda sx, sy, z: (sx * (1.4 - 0.07 * z), sy * (1.4 - 0.07 * z), z)
    for sx in (-1, 1):
        for sy in (-1, 1):
            beam(k, at(sx, sy, 0), at(sx, sy, 4.6), 0.26, WOOD); k.boulder(move(sx * 1.42, sy * 1.42, 0.02), 0.32, STONE, 12, vary=0.12)
            beam(k, (sx * 1.42, sy * 1.42, 4.6), (sx * 1.42, sy * 1.42, 6.85), 0.15, WOOD); beam(k, at(sx, sy, 3.7), (sx * 1.55, sy * 1.55, 4.45), 0.14)
    for z0, z1 in ((0.35, 2.15), (2.3, 4.2)):
        for s in (-1, 1): beam(k, at(-1, s, z0), at(1, s, z1), 0.13); beam(k, at(1, s, z0), at(-1, s, z1), 0.13); beam(k, at(s, -1, z0), at(s, 1, z1), 0.13); beam(k, at(s, 1, z0), at(s, -1, z1), 0.13)
    for z in (2.22, 4.3):
        for s in (-1, 1): beam(k, at(-1.1, s, z), at(1.1, s, z), 0.18); beam(k, at(s, -1.1, z), at(s, 1.1, z), 0.18)
    for i in range(8): k.box((-1.05 + i * 0.3, 0, 2.3), (0.28, 2.3, 0.07), WOOD_DARK if i % 3 else WOOD, 0.01, vary=0.15); 
    for i in range(10): k.box((-1.46 + i * 0.325, 0, 4.45), (0.31, 3.25, 0.12), WOOD if i % 3 else WOOD_PALE, 0.015, vary=0.15)
    for a in range(4):
        m = turn("Z", a * pi / 2)
        for i in range(9): k.box((0, 0, 0), (0.33, 0.08, 0.82 * k.r.uniform(0.95, 1.05)), WOOD_PALE if i % 3 else WOOD, 0.012, m=m @ move(-1.4 + i * 0.35, -1.6, 4.58), vary=0.15)
        k.box((0, 0, 0), (3.3, 0.16, 0.1), WOOD_DARK, 0.02, m=m @ move(0, -1.6, 5.36))
        k.lathe([(0.33, 0), (0.31, 0.05), (0, 0.11)], cloth(0.55), 14, m=m @ move(0, -1.65, 5.0) @ turn("X", pi / 2), cloth=True); k.lathe([(0.1, 0.09), (0, 0.17)], STEEL, 7, m=m @ move(0, -1.65, 5.0) @ turn("X", pi / 2))
        beam(k, tuple(m @ Vector((-1.42, -1.42, 6.75))), tuple(m @ Vector((1.42, -1.42, 6.75))), 0.14)
        def roof(u, v): r = 1.9 * (1 - v); return Vector(((u - 0.5) * 2 * r, -r, 6.72 + 1.6 * v ** 1.12 - 0.12 * math.sin(pi * v) * math.sin(pi * u)))
        for i in range(6): k.sheet(1, 5, lambda u, v: roof((i + u) / 6, v), cloth(0.42 if i % 2 else 0.6), m=m, cloth=True); k.sheet(2, 1, lambda u, v: roof((i + u) / 6, 0) + Vector((0, -0.02, -v * (0.3 if u == 0.5 else 0.16))), cloth(0.6) if i % 2 else PALE, m=m, cloth=bool(i % 2))
    k.lathe([(0.06, 8.2), (0.12, 8.36), (0.0, 8.65)], GOLD, 8)
    for x in (1.5, 1.9): k.rod((x, 0.25 * (1 if x > 1.6 else 1), 0), (x - 0.12, 0.25, 4.5), 0.045, 0.045, WOOD_PALE, 5)
    for i in range(12): k.rod((1.45 - i * 0.01, 0.25, 0.3 + i * 0.36), (1.93 - i * 0.01, 0.25, 0.3 + i * 0.36), 0.03, 0.03, WOOD, 5)
    crate(k, -0.8, 0.9, 0, 0.6, 0.3); barrel(k, 0.7, -0.95); sack(k, 0.2, -1.05); torch(k, -1.35, -1.55, 2.6)
    k.lathe([(0.0, 5.05), (0.14, 5.1), (0.14, 5.2), (0.0, 5.32)], PALE, 6, m=move(-0.9, 0.95, 0))

def sails(k):
    """They turn about y; the game puts them on the farm's mill and the manor's."""
    k.lathe([(0.16, -0.12), (0.17, 0.05), (0.08, 0.16), (0, 0.2)], WOOD_DARK, 8, m=turn("X", pi / 2))
    for i in range(4):
        m = turn("Y", i * pi / 2); k.box((0, 0, 0.05), (0.09, 0.08, 2.35), WOOD_DARK, 0.015, m=m)
        for q in range(7): k.box((0.22, -0.01, 0.55 + q * 0.28), (0.46, 0.035, 0.035), WOOD, 0, m=m)
        for x in (0.24, 0.45): k.box((x, -0.01, 0.52), (0.035, 0.035, 1.76), WOOD, 0, m=m)
        k.sheet(3, 6, lambda u, v: Vector((0.05 + 0.4 * u, -0.045 - 0.07 * math.sin(pi * u) * math.sin(pi * v), 0.56 + 1.68 * v)), PALE, m=m)

def scaffold(k, size):
    r, h = size / 2, 3.4; n = 3 if size < 7 else 5
    for i in range(n):
        q = -r + 2 * r * i / (n - 1)
        for s in (-1, 1):
            k.rod((q, s * r, 0), (q, s * r, h + k.r.uniform(-0.1, 0.35)), 0.07, 0.055, WOOD_PALE, 6)
            if 0 < i < n - 1: k.rod((s * r, q, 0), (s * r, q, h + k.r.uniform(-0.1, 0.35)), 0.07, 0.055, WOOD_PALE, 6)
    for a in range(4):
        m = turn("Z", a * pi / 2)
        for z in (h * 0.35, h * 0.75):
            k.box((0, 0, 0), (size + 0.4, 0.08, 0.08), WOOD, 0.01, m=m @ move(0, -r - 0.06, z - 0.08))
            for s in (-0.13, 0.13): k.box((0, 0, 0), (size * 0.98, 0.23, 0.05), WOOD if s > 0 else WOOD_PALE, 0.01, m=m @ move(0, -r + 0.12 + s, z), vary=0.15)
        k.box((0, 0, 0), (0.07, 0.05, 1.7), WOOD, 0.01, m=m @ move(-r + 0.2, -r - 0.1, 0.1) @ turn("Y", 0.75))
        k.box((0, 0, 0), (0.07, 0.05, 1.7), WOOD, 0.01, m=m @ move(r - 1.4, -r - 0.1, h * 0.38) @ turn("Y", 0.75))
    for x in (r - 0.55, r - 0.2): k.rod((x, -r - 0.65, 0), (x, -r - 0.05, h * 0.8), 0.035, 0.035, WOOD_PALE, 5)
    for i in range(8): k.rod((r - 0.57, -r - 0.6 + i * 0.07, 0.25 + i * 0.32), (r - 0.18, -r - 0.6 + i * 0.07, 0.25 + i * 0.32), 0.025, 0.025, WOOD, 4)

def building(name, make, *a, reach=0.8, strength=0.65):
    k = Kit(21); make(k, *a); k.write(name, reach, strength, ground=make is not sails)

MAKE = {"farm%d" % i: (lambda i=i: farm(i)) for i in range(3)}
MAKE |= {f.__name__: (lambda f=f: building(f.__name__, f)) for f in (mine, deep, smithy, manor, market, works, castle, yard, tower, sails)}
MAKE |= {"scaffold%d" % n: (lambda n=n: building("scaffold%d" % n, scaffold, n * 2 * 0.95)) for n in (2, 3, 4, 6)}
