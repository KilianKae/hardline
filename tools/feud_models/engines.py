"""Feudline's engines of war: the trebuchets, the rolling keep and the war elephant."""
from kit import *
from people import man, flag, spear, PALE, HIDE

def beam(k, a, z, w=0.13, paint=WOOD_DARK, bevel=0.018):
    a, z = Vector(a), Vector(z); d = z - a
    k.box((0, 0, 0), (w, w, d.length), paint, bevel, m=move(*a) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4(), jitter=0.008, vary=0.12)

def wheel(k, x, y, z, r, w, spokes=8, solid=False):
    """Its axle runs along x."""
    m = move(x, y, z) @ turn("Y", pi / 2); n = 16
    k.lathe([(r * 0.84, -w / 2), (r, -w / 2), (r, w / 2), (r * 0.84, w / 2), (r * 0.84, -w / 2)], WOOD_PALE, n, m=m, cap=False, smooth=False)
    k.lathe([(r * 1.02, -w * 0.3), (r * 1.03, 0), (r * 1.02, w * 0.3)], IRON, n, m=m, cap=False)
    if solid: k.lathe([(r * 0.86, -w * 0.3), (r * 0.86, w * 0.3)], lambda p, _: darker(WOOD, 0.85 + 0.2 * (int(p.x * 5 + 20) % 2)), n, m=m, smooth=False)
    else:
        for i in range(spokes): k.box((0, 0, 0), (w * 0.4, w * 0.4, r * 0.88), WOOD, 0, m=m @ turn("Z", 2 * pi * i / spokes) @ turn("X", pi / 2))
    k.lathe([(r * 0.24, -w * 0.75), (r * 0.26, 0), (r * 0.24, w * 0.75)], IRON, 9, m=m)

def crew(k, x, y, a, s=1.0, z=0.0, **kw):
    old = k.m; k.m = old @ move(x, y, z) @ turn("Z", a) @ Matrix.Scale(s, 4)
    man(k, False, swing=0.0, **kw); k.m = old

def trebuchet(k, big):
    """big: the Warwolf. The game draws it 1.9 times as large, so its crew is made smaller."""
    s = 1 / 1.9 if big else 1.0
    for x in (-1.0, 1.0):
        beam(k, (x, -2.3, 0.4), (x, 2.3, 0.4), 0.3, WOOD)
        for y in (-1.0, 1.0):
            beam(k, (x, y * 1.75, 0.45), (x * 0.86, 0, 3.5), 0.24); beam(k, (x, y * 0.85, 0.5), (x * 0.95, y * 0.62, 2.35), 0.14, WOOD)
            wheel(k, x * 1.36, y * 1.8, 0.5, 0.52, 0.2)
        beam(k, (x * 0.94, -0.8, 2.05), (x * 0.94, 0.8, 2.05), 0.15, WOOD); beam(k, (x, 0, 0.4), (x * 0.86, 0, 3.4), 0.18, WOOD)
        k.lathe([(0.2, -0.16), (0.2, 0.16)], IRON, 10, m=move(x * 0.86, 0, 3.42) @ turn("Y", pi / 2))
        if big:
            beam(k, (x * 1.35, 0, 0.3), (x * 0.9, 0, 2.9), 0.16, WOOD_DARK)
            for z in (1.2, 2.6): k.box((x * 0.95, 0, z), (0.24, 0.24, 0.12), IRON, 0.01)
    for y in (-2.1, -1.0, 0.0, 1.0, 2.1): beam(k, (-1.15, y, 0.38), (1.15, y, 0.38), 0.2, WOOD)
    for i in range(7): k.box((0, -1.6 + i * 0.28, 0.5), (1.9, 0.25, 0.06), WOOD_PALE, 0.01, vary=0.2)
    k.rod((-1.0, 0, 3.42), (1.0, 0, 3.42), 0.09, 0.09, IRON, 8)
    m = move(0, 0, 3.42) @ turn("X", -0.85)   # the arm
    k.lathe([(0.2, 0.17, -1.35), (0.21, 0.18, 0.0), (0.14, 0.12, 2.2), (0.08, 0.08, 4.4)], WOOD_PALE, 8, m=m)
    for z in (-1.0, -0.5, 0.4, 1.2, 2.1, 3.0): k.lathe([(0.2 - 0.03 * max(z, 0), 0.0), (0.2 - 0.03 * max(z, 0), 0.12)], LEATHER if z > 0 else IRON, 8, m=m @ move(0, 0, z), cap=False)
    k.rod((0, 3.3, 6.3), (0, 2.5, 0.9), 0.025, 0.025, PALE, 4); k.rod((0.06, 3.3, 6.3), (0.1, 1.9, 0.75), 0.025, 0.025, PALE, 4)   # the sling
    k.sheet(4, 4, lambda u, v: Vector(((u - 0.5) * 0.6, 1.8 + 0.7 * v, 0.62 + 0.9 * ((u - 0.5) ** 2 + (v - 0.5) ** 2))), LEATHER)
    k.boulder(move(0, 2.15, 0.86), 0.28, STONE, 14)
    for x in (-0.55, 0.55): beam(k, (x, -0.95, 2.45), (x, -0.95, 1.2), 0.1, IRON)   # the box of stones
    k.box((0, -1.0, 1.25), (1.3, 1.0, 1.05), WOOD_DARK, 0.03, top=1.04)
    for z in (1.32, 2.05): k.box((0, -1.0, z), (1.42, 1.12, 0.12), IRON, 0.02)
    k.box((0, -1.0, 1.62), (1.4, 1.1, 0.3), cloth(0.5), 0.01, cloth=True)
    for i in range(9): k.boulder(move(-0.42 + (i % 3) * 0.42, -1.3 + (i // 3) * 0.3, 2.3), 0.24, STONE if i % 2 else STONE_DARK, 10, vary=0.15)
    k.lathe([(0.2, -0.6), (0.2, 0.6)], WOOD, 10, m=move(0, 1.35, 0.85) @ turn("Y", pi / 2))   # the winch
    for i in range(3): k.lathe([(0.215, -0.4 + i * 0.3), (0.215, -0.25 + i * 0.3)], PALE, 10, m=move(0, 1.35, 0.85) @ turn("Y", pi / 2), cap=False)
    for x in (-0.75, 0.75):
        for a in range(3): k.box((x, 1.35, 0.85), (0.05, 0.05, 0.9), WOOD_PALE, 0, m=turn("X", a * pi / 3) @ move(0, 0, -0.45))
    for i in range(6): k.boulder(move(1.75 + (i % 3) * 0.32 * s, -1.6 + (i // 3) * 0.4 * s, 0.2 * s + 0.0), 0.24 * s, STONE, 10, vary=0.15)
    crew(k, -1.95, 0.8, 0.9, s, head="kettle"); crew(k, 1.95, -0.4, -1.2, s, head="mail", collar=None); crew(k, 1.85, 1.6, -0.6, s, head="straw", collar=None, sleeve=SKIN)
    if big: crew(k, -1.9, -1.2, 1.4, s, head="kettle"); crew(k, -1.7, 2.3, 0.4, s, head="hood", collar=None)
    flag(k, -1.0, 2.2, 2.9, 1.1, 0.75, 0.5)

def merlons(k, z, half_x, half_y, w, h, d, paint, cy=0.0):
    for half, other, a in ((half_x, half_y, 0), (half_x, half_y, pi), (half_y, half_x, pi / 2), (half_y, half_x, -pi / 2)):
        n = max(2, round(2 * half / (w * 1.75)))
        for i in range(n):
            x = -half + (i + 0.5) * 2 * half / n
            k.box((0, 0, 0), (w, d, h), paint, 0.02, m=move(0, cy, z) @ turn("Z", a) @ move(x, -other, 0), vary=0.1)

def bastion(k, _):
    """A keep on six wheels, planked and banded with iron, a ram at its foot, men on both decks."""
    for x in (-1.0, 1.0):
        for y in (-2.2, 0.0, 2.2): wheel(k, x * 2.78, y, 0.9, 0.92, 0.42, solid=True)
        beam(k, (x * 2.45, -3.4, 0.95), (x * 2.45, 3.4, 0.95), 0.36)
    for y in (-2.2, 0.0, 2.2): k.rod((-2.9, y, 0.9), (2.9, y, 0.9), 0.12, 0.12, IRON, 7)
    k.box((0, 0, 1.0), (4.85, 6.1, 3.1), WOOD_DARK, 0)
    def planks(half_x, half_y, z, h, w, cy, batter=0.0):
        for half, other, a in ((half_x, half_y, 0), (half_x, half_y, pi), (half_y, half_x, pi / 2), (half_y, half_x, -pi / 2)):
            n = round(2 * half / w)
            for i in range(n): k.slab(move(0, cy, z) @ turn("Z", a) @ move(-half + (i + 0.5) * 2 * half / n, -other, 0) @ turn("X", -batter), 2 * half / n, h + k.r.uniform(-0.03, 0.03), 0.09, WOOD if i % 3 else WOOD_PALE, 0.2)
    planks(2.45, 3.07, 1.05, 3.05, 0.42, 0, 0.0)
    for z in (1.35, 2.5, 3.65):   # iron bands with their rivets
        for half, other, a in ((2.55, 3.17, 0), (2.55, 3.17, pi), (3.17, 2.55, pi / 2), (3.17, 2.55, -pi / 2)):
            k.box((0, 0, 0), (2 * half + 0.06, 0.06, 0.2), IRON, 0.012, m=move(0, 0, z) @ turn("Z", a) @ move(0, -other, 0))
            for i in range(int(half * 3)): k.box((0, 0, 0), (0.08, 0.05, 0.08), STEEL, 0.015, m=move(0, 0, z + 0.06) @ turn("Z", a) @ move(-half + (i + 0.5) * 2 * half / int(half * 3), -other - 0.04, 0))
    for x in (-1.65, 1.65):   # great banners beside the ram
        k.sheet(4, 6, lambda u, v: Vector((x + (u - 0.5) * 0.95, -3.27 - 0.05 * math.sin(v * 5 + u * 3), 3.75 - v * (2.0 + 0.25 * (1 - abs(2 * u - 1))))), cloth(0.55), cloth=True)
        k.sheet(1, 1, lambda u, v: Vector((x + (u - 0.5) * 0.4, -3.36, 2.75 + 0.4 * v)), GOLD); k.rod((x - 0.6, -3.3, 3.78), (x + 0.6, -3.3, 3.78), 0.05, 0.05, WOOD_DARK, 6)
    for a in (pi / 2, -pi / 2):   # loopholes and shields along the sides
        for i in range(4):
            m = turn("Z", a) @ move(-2.3 + i * 1.5, -2.6, 2.75); k.box((0, 0, 0), (0.24, 0.05, 0.75), BLACK, 0, m=m); k.box((0, 0.02, -0.08), (0.44, 0.05, 0.1), WOOD_DARK, 0.01, m=m)
            if i < 3: k.lathe([(0.42, 0), (0.4, 0.06), (0.2, 0.1), (0.0, 0.12)], cloth(0.55), 14, m=m @ move(0.75, 0, 0.1) @ turn("X", pi / 2), cloth=True); k.lathe([(0.13, 0.1), (0.0, 0.2)], STEEL, 7, m=m @ move(0.75, 0, 0.1) @ turn("X", pi / 2))
    k.box((0, 0, 4.1), (5.6, 6.8, 0.3), WOOD_DARK, 0.04)
    for i in range(16): k.box((0, -3.2 + i * 0.427, 4.38), (5.4, 0.4, 0.06), WOOD_PALE, 0, vary=0.2)
    for x in (-2.4, -0.8, 0.8, 2.4):
        for s in (-1, 1): beam(k, (x, s * 3.1, 3.5), (x, s * 3.38, 4.12), 0.16)
    merlons(k, 4.42, 2.68, 3.28, 0.62, 0.72, 0.16, WOOD)
    k.box((0, 0.8, 4.4), (3.1, 3.3, 2.75), WOOD_DARK, 0); planks(1.56, 1.66, 4.42, 2.72, 0.36, 0.8)
    for z in (4.75, 6.6):
        for hx2, hy2, a in ((1.66, 1.76, 0), (1.66, 1.76, pi), (1.76, 1.66, pi / 2), (1.76, 1.66, -pi / 2)): k.box((0, 0, 0), (2 * hx2 + 0.04, 0.05, 0.15), IRON, 0.01, m=move(0, 0.8, z) @ turn("Z", a) @ move(0, -hy2, 0))
    for a in range(4):
        for x in (-0.7, 0.7): k.box((0, 0, 0), (0.22, 0.05, 0.75), BLACK, 0, m=move(0, 0.8, 5.3) @ turn("Z", a * pi / 2) @ move(x, -1.77, 0))
    k.box((0, 0.8, 7.1), (3.8, 4.0, 0.25), WOOD_DARK, 0.04); merlons(k, 7.35, 1.78, 1.88, 0.5, 0.62, 0.14, WOOD, 0.8)
    for x, y, z, h in ((-1.9, -2.3, 4.45, "kettle"), (1.9, -2.3, 4.45, "kettle"), (0.2, -2.5, 4.45, "mail"), (-0.9, 0.0, 7.36, "kettle"), (0.9, 0.2, 7.36, "mail"), (-2.2, 1.6, 4.45, "hood"), (2.2, 1.9, 4.45, "hood")): crew(k, x, y, 0, 0.98, z, legs=None, head=h, skirt=0.1)
    k.box((0, -3.1, 1.5), (1.5, 0.5, 1.35), BLACK, 0.02); 
    for x in (-0.8, 0.8): beam(k, (x, -3.3, 1.35), (x, -3.3, 3.0), 0.2)
    beam(k, (-0.95, -3.3, 2.95), (0.95, -3.3, 2.95), 0.22)
    m = move(0, -3.0, 2.05) @ turn("X", pi / 2)   # the ram
    k.lathe([(0.3, 0), (0.31, 1.7)], WOOD, 10, m=m); k.lathe([(0.36, 1.55), (0.42, 1.75), (0.4, 2.0), (0.16, 2.4), (0.0, 2.5)], IRON, 10, m=m)
    for z in (0.6, 1.2): k.lathe([(0.33, z), (0.33, z + 0.14)], IRON, 10, m=m, cap=False)
    for s in (-1, 1): k.loft([(s * 0.36, -4.85, 2.2, 0.09, 0.09), (s * 0.62, -4.9, 2.35, 0.07, 0.07), (s * 0.66, -5.2, 2.55, 0.0, 0.0)], IRON, 6)   # its horns
    for y in (-3.5, -4.2): k.rod((0, y, 2.35), (0, -3.32, 2.95), 0.03, 0.03, IRON, 4)
    flag(k, 0, 1.6, 9.5, 2.6, 1.5, 7.3, 0.09)

def elephant(k, _):
    """Armoured head, painted cloths, a howdah with two men. The game draws it 1.6 times as large."""
    skin = lambda p, _: darker(HIDE, 0.95 + 0.07 * math.sin(p.z * 23 + p.y * 9)); dark = darker(HIDE, 0.8)
    k.loft([(0, 1.62, 2.1, 0, 0), (0, 1.52, 2.1, 0.45, 0.5), (0, 1.1, 2.15, 0.85, 0.85), (0, 0.3, 2.2, 0.95, 0.9), (0, -0.5, 2.25, 0.92, 0.88), (0, -1.2, 2.3, 0.75, 0.8), (0, -1.55, 2.4, 0.5, 0.6), (0, -1.65, 2.45, 0, 0)], skin, 16)
    k.loft([(0, -1.3, 2.7, 0, 0), (0, -1.4, 2.7, 0.45, 0.45), (0, -1.8, 2.72, 0.58, 0.6), (0, -2.2, 2.6, 0.5, 0.55), (0, -2.45, 2.4, 0.32, 0.38), (0, -2.55, 2.3, 0, 0)], skin, 14)
    for s in (-1, 1):
        for hind in (False, True):
            k.part = 5.0 if (s < 0) == hind else 6.0; y = 1.0 if hind else -1.0; x = s * 0.55
            k.loft([(x, y, 2.0, 0.4, 0.5), (x, y, 1.4, 0.34, 0.38), (x, y + (0.08 if hind else -0.03), 0.8, 0.27, 0.29), (x, y, 0.25, 0.27, 0.28), (x, y - 0.02, 0.0, 0.31, 0.33)], skin, 10)
            for i in range(4): a = (i - 1.5) * 0.45; k.lathe([(0.0, -0.05), (0.075, 0.0), (0.06, 0.06), (0.0, 0.1)], PALE, 6, m=move(x + math.sin(a) * 0.29, y - 0.02 - math.cos(a) * 0.3, 0.05))
            k.lathe([(0.29, 0.42), (0.3, 0.5), (0.29, 0.58)], GOLD, 10, m=move(x, y, 0), cap=False)
        k.part = 0.0
        def ear(u, v):   # a fan that hangs from behind the brow
            a = -1.15 + 2.3 * v; r = u * (1.45 - 0.35 * v) * (0.85 + 0.15 * math.cos(a * 2))
            return Vector((s * (0.5 + r * math.cos(a) * 0.72), -1.62 + 0.42 * u + 0.08 * math.sin(v * 9) * u, 2.68 - r * math.sin(a) - 0.12 * u))
        k.sheet(5, 8, ear, lambda p, _: darker(hx("#a08f88"), 0.85 + 0.25 * min(1, abs(p.x) - 0.4)))
        k.loft([(s * 0.3, -2.3, 2.15, 0.11, 0.11), (s * 0.42, -2.75, 1.85, 0.1, 0.1), (s * 0.45, -3.15, 1.85, 0.075, 0.075), (s * 0.4, -3.5, 2.1, 0.0, 0.0)], PALE, 8)
        k.loft([(s * 0.43, -2.95, 1.83, 0.105, 0.105), (s * 0.45, -3.12, 1.845, 0.095, 0.095)], GOLD, 8); k.box((s * 0.46, -2.22, 2.75), (0.06, 0.09, 0.09), BLACK, 0.02)
    k.part = 3.0; k.loft([(0, -2.35, 2.45, 0.3, 0.32), (0, -2.62, 2.1, 0.23, 0.23), (0, -2.75, 1.6, 0.18, 0.18), (0, -2.8, 1.05, 0.14, 0.14), (0, -2.95, 0.6, 0.11, 0.11), (0, -3.2, 0.42, 0.09, 0.09), (0, -3.4, 0.5, 0.07, 0.07)], lambda p, _: dark if int(p.z * 9) % 2 else HIDE, 10); k.part = 0.0
    k.loft([(0, 1.55, 2.4, 0.07, 0.07), (0, 1.75, 1.9, 0.05, 0.05), (0, 1.75, 1.3, 0.04, 0.04), (0, 1.74, 1.1, 0.08, 0.08), (0, 1.74, 0.95, 0, 0)], dark, 6)
    ring = [(-1.8, 2.72, 0.58, 0.6), (-2.2, 2.6, 0.5, 0.55), (-2.45, 2.4, 0.32, 0.38)]   # the brow plate lies on the head's own curve
    def brow(grow, wide, v0, v1):
        def f(u, v):
            t = (v0 + (v1 - v0) * v) * 2; i = min(1, int(t)); y, z, rx, rz = (a + (b - a) * (t - i) for a, b in zip(ring[i], ring[i + 1]))
            a = (u - 0.5) * wide * (1 - 0.25 * v); lean = 0.3 + 0.4 * t / 2
            return Vector((math.sin(a) * rx * grow, y - math.sin(lean) * math.cos(a) * rz * grow, z + math.cos(lean) * math.cos(a) * rz * grow))
        return f
    k.sheet(6, 6, brow(1.05, 1.5, 0.0, 1.0), GOLD); k.sheet(6, 6, brow(1.08, 1.2, 0.08, 0.92), cloth(0.55), cloth=True)
    def drape(o, y0, y1, low):
        def f(u, v):
            a = (v - 0.5) * 2; s = 1 if a > 0 else -1; q = abs(a); y = y0 + (y1 - y0) * u
            if q < 0.5: g = q * pi; return Vector((s * math.sin(g) * (0.98 + o), y, 2.2 + math.cos(g) * (0.93 + o)))
            t = (q - 0.5) * 2; return Vector((s * (0.98 + o + 0.04 * math.sin(y * 8) * t), y, 2.2 + (low - 2.2) * t))
        return f
    k.sheet(10, 14, drape(0.02, -0.95, 1.05, 1.1), GOLD); k.sheet(10, 14, drape(0.04, -0.87, 0.97, 1.2), lambda p, _: cloth(0.5 + 0.1 * math.sin(p.y * 8)), cloth=True)
    for s in (-1, 1): k.sheet(1, 1, lambda u, v: Vector((s * 1.08, 0.05 + (u - 0.5) * 0.6, 1.5 + 0.6 * v)), GOLD)
    k.box((0, 0.12, 3.12), (1.75, 1.95, 0.16), WOOD_DARK, 0.03)
    for i in range(5):
        for s in (-1, 1): k.box((s * 0.82, -0.72 + i * 0.42, 3.26), (0.07, 0.38, 0.6), WOOD_PALE, 0.015, vary=0.15)
    for i in range(4):
        for y in (-0.8, 1.04): k.box((-0.62 + i * 0.415, y, 3.26), (0.38, 0.07, 0.6), WOOD_PALE, 0.015, vary=0.15)
    for x in (-0.84, 0.84):
        for y in (-0.82, 1.06): k.lathe([(0.06, 3.2), (0.05, 3.95), (0.09, 4.02), (0.0, 4.14)], GOLD, 7, m=move(x, y, 0))
        k.lathe([(0.3, 0), (0.28, 0.05), (0.0, 0.1)], cloth(0.6), 12, m=move(x * 1.05, 0.12, 3.55) @ turn("Y", pi / 2 if x > 0 else -pi / 2), cloth=True)
    crew(k, -0.35, -0.25, 0.15, 0.78, 3.1, legs=None, head="mail", collar=None); crew(k, 0.4, 0.45, -0.2, 0.78, 3.1, legs=None, head="kettle")
    spear(k, True, move(0.68, -0.2, 4.1) @ turn("X", 0.7), -1.0, 1.4, True)
    k.box((0, -1.35, 3.12), (0.5, 0.4, 0.08), cloth(0.4), 0.02, cloth=True); crew(k, 0, -1.3, 0, 0.7, 2.75, legs=None, coat=PALE, head="hood", collar=None, sleeve=SKIN)   # who steers it
    flag(k, -0.68, 0.95, 4.7, 1.2, 0.9, 3.1)

def engine(name, make, arg=None, reach=0.8, strength=0.75):
    k = Kit(8); make(k, arg); k.write(name, reach, strength)
