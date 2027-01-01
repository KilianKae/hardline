"""Feudline's soldiers, horses and the men on engines. fine: False makes the plain one for the view from high above."""
from kit import *

PALE, FUR, HIDE = hx("#ece4d0"), hx("#4a3a2c"), hx("#8b8580")

def folds(c=0.62, n=7, fine=True): return lambda p, _: cloth(c + (0.16 * math.sin(math.atan2(p.y, p.x) * n) if fine else 0))
def dyed(c, n=7): return lambda p, _: darker(c, 0.92 + 0.12 * math.sin(math.atan2(p.y, p.x) * n))

def man(k, fine, coat=None, legs="stand", hose=LINEN, boots=LEATHER_DARK, belt=LEATHER, collar=IRON, sleeve=None, fore=LINEN, glove=LEATHER,
        head="kettle", beard=None, right=(0.36, -0.2, 0.98), left=(-0.29, -0.2, 1.02), skirt=0.55, wide=1.0, pads=True, swing=3.0, lswing=0.0):
    """coat, sleeve: a colour, or None for cloth in the side's colour. right, left: where the hands are."""
    n = 9 if fine else 6; few = 6 if fine else 4
    dye = coat is None
    if legs == "stand":
        for part, x in ((1.0, -0.13), (2.0, 0.13)):
            k.part = part if swing else 0.0
            k.lathe([(0.075, 0.1), (0.085, 0.3), (0.1, 0.42), (0.115, 0.78)], hose if fine else boots, few, m=move(x, 0, 0))
            k.lathe([(0.085, 0.13, 0.0), (0.09, 0.13, 0.06), (0.085, 0.095, 0.13), (0.1, 0.1, 0.36), (0.112, 0.112, 0.4)], boots, few, m=move(x, -0.02, 0))
            if fine: k.lathe([(0.075, 0.0), (0.08, 0.05), (0.05, 0.1)], boots, 8, m=move(x, -0.15, 0))
    k.part = 0.0
    if legs == "ride":
        for s in (-1, 1):
            k.loft([(s * 0.16, 0.02, 0.72, 0.12, 0.13), (s * 0.4, -0.27, 0.55, 0.1, 0.1), (s * 0.41, -0.22, 0.42, 0.085, 0.09)], hose, few)
            k.loft([(s * 0.41, -0.25, 0.47, 0.1, 0.1), (s * 0.4, -0.12, 0.08, 0.075, 0.08), (s * 0.4, -0.14, -0.04, 0.07, 0.09)], boots, few)
            k.loft([(s * 0.4, -0.02, -0.04, 0.06, 0.05), (s * 0.4, -0.3, -0.05, 0.05, 0.04)], boots, few)
            if fine: k.box((s * 0.4, -0.14, -0.11), (0.15, 0.16, 0.025), IRON, 0)
    w = wide
    k.lathe([(0.33 * w, 0.26, skirt), (0.3 * w, 0.235, (skirt + 0.9) / 2), (0.255 * w, 0.195, 0.9)], folds(0.62, 7, fine) if dye else dyed(coat), n * 2 - 2 if fine else n, cloth=dye)
    k.lathe([(0.27 * w, 0.21, 0.88), (0.275 * w, 0.215, 0.91), (0.275 * w, 0.215, 0.95), (0.265 * w, 0.205, 0.98)], belt, n)
    k.lathe([(0.255 * w, 0.195, 0.96), (0.3 * w, 0.215, 1.15), (0.31 * w, 0.205, 1.3), (0.22 * w, 0.16, 1.41), (0.1, 0.1, 1.45)], cloth(0.56) if dye else coat, n, cloth=dye)
    if fine: k.box((0, -0.222, 0.885), (0.1, 0.03, 0.1), STEEL, 0.012)
    if collar: k.lathe([(0.27 * w, 0.215, 1.27), (0.25 * w, 0.2, 1.36), (0.15, 0.14, 1.46), (0.13, 0.13, 1.5)], collar, n)
    face(k, fine, head, beard)
    for s in (-1, 1):
        a = Vector((s * 0.29 * w, 0, 1.31)); h = Vector(right if s > 0 else left); k.part = swing if s > 0 else lswing
        e = (a + h) / 2 + Vector((s * 0.07, 0.07, -0.13))
        sd = sleeve is None
        k.rod(a, e, 0.095 * w, 0.08, cloth(0.5) if sd else sleeve, few, cloth=sd); k.rod(e, h, 0.078, 0.06, fore, few)
        if fine and pads: k.lathe([(0.0, -0.13), (0.11, -0.04), (0.1, 0.06), (0.0, 0.1)], cloth(0.62) if sd else sleeve, 7, m=move(*a), cloth=sd)
        k.lathe([(0.0, -0.065), (0.065, 0.0), (0.0, 0.065)], glove if fine else SKIN if glove == LEATHER else glove, 6, m=move(*h))
    k.part = 0.0

def face(k, fine, head, beard):
    n = 9 if fine else 6
    if head != "great":
        k.lathe([(0.08, 1.42), (0.12, 1.5), (0.145, 1.6), (0.14, 1.7), (0.09, 1.78), (0.0, 1.81)], SKIN, n, squash=1.05)
        if fine:
            k.box((0, -0.16, 1.585), (0.04, 0.05, 0.07), SKIN, 0.012, top=0.6)
            for x in (-0.05, 0.05): k.box((x, -0.147, 1.645), (0.032, 0.014, 0.022), LEATHER_DARK, 0)
    if beard:
        k.lathe([(0.0, 1.36), (0.07, 0.06, 1.4), (0.13, 0.135, 1.5), (0.13, 0.14, 1.565)], beard, n, m=move(0, -0.03, 0))
    if head == "kettle":
        k.lathe([(0.3, 1.665), (0.31, 1.675), (0.19, 1.75), (0.175, 1.82), (0.12, 1.92), (0.045, 1.965), (0.0, 1.975)], STEEL, n + 2)
        if fine: k.lathe([(0.197, 1.742), (0.2, 1.76), (0.19, 1.782)], IRON, n + 2)
    elif head == "hood":   # open at the face, its tip hangs back
        k.lathe([(0.29, 0.24, 1.3), (0.24, 0.21, 1.38), (0.15, 0.16, 1.47)], cloth(0.5), n, cloth=True)
        k.lathe([(0.15, 0.13, 1.46), (0.18, 0.15, 1.6), (0.17, 0.15, 1.74), (0.1, 0.1, 1.86), (0.0, 1.9)], cloth(0.52), n, m=move(0, 0.045, 0), cloth=True)
        if fine:
            k.sheet(8, 1, lambda u, v: Vector((math.cos(pi * (1.15 * u - 0.075)) * (0.155 + 0.02 * v), -0.07 - 0.075 * v, 1.63 + math.sin(pi * (1.15 * u - 0.075)) * (0.16 + 0.02 * v))), cloth(0.7), cloth=True)
            k.loft([(0, 0.12, 1.8, 0.08, 0.07), (0, 0.24, 1.76, 0.05, 0.05), (0, 0.32, 1.62, 0.02, 0.02)], cloth(0.45), 6, cloth=True)
    elif head == "hair":
        k.lathe([(0.15, 0.13, 1.55), (0.165, 0.15, 1.68), (0.12, 0.12, 1.82), (0.0, 1.87)], beard or HAIR, n, m=move(0, 0.045, 0))
        if fine:
            for i in range(9): k.box((0.13 * math.cos(pi * i / 8), 0.09 + 0.07 * math.sin(pi * i / 8), 1.42), (0.07, 0.05, 0.24), beard or HAIR, 0.015, vary=0.2, jitter=0.012)
            k.lathe([(0.155, 1.69), (0.16, 1.715), (0.152, 1.74)], LEATHER, n, squash=1.04, m=move(0, 0.01, 0))
    elif head == "great":   # a flat topped helm with a slit
        k.lathe([(0.14, 0.15, 1.42), (0.175, 0.19, 1.47), (0.18, 0.2, 1.66), (0.165, 0.18, 1.83), (0.12, 0.13, 1.87)], STEEL, n)
        if fine:
            k.sheet(8, 1, lambda u, v: Vector((math.sin(1.9 * (u - 0.5)) * 0.186, -math.cos(1.9 * (u - 0.5)) * 0.206, 1.65 + 0.028 * v)), BLACK)
            k.box((0, -0.2, 1.47), (0.035, 0.025, 0.38), GOLD, 0.005); k.box((0, -0.203, 1.675), (0.24, 0.02, 0.03), GOLD, 0.004)
            for x in (-0.09, -0.06, 0.06, 0.09):
                for z in (1.52, 1.57): k.box((x, -0.185, z), (0.014, 0.02, 0.02), BLACK, 0)
        else: k.box((0, -0.166, 1.64), (0.17, 0.03, 0.035), BLACK, 0)
    elif head == "straw":
        k.lathe([(0.37, 1.63), (0.375, 1.645), (0.17, 1.74), (0.14, 1.84), (0.05, 1.89), (0.0, 1.9)], lambda p, _: darker(STRAW, 0.8 + 0.25 * ((int(math.atan2(p.y, p.x) * 4) % 2))), n + 4)
        if fine: k.lathe([(0.178, 1.735), (0.17, 1.775)], cloth(0.5), n + 4, cloth=True, cap=False)
    elif head == "mail":   # a round helm with a nose guard over mail
        k.lathe([(0.3, 0.24, 1.3), (0.2, 0.19, 1.42), (0.165, 0.16, 1.55), (0.165, 0.155, 1.68)], IRON, n, m=move(0, 0.035, 0))
        k.lathe([(0.175, 0.19, 1.68), (0.17, 0.185, 1.76), (0.12, 0.13, 1.88), (0.03, 0.03, 1.96), (0.0, 1.98)], STEEL, n)
        k.box((0, -0.19, 1.57), (0.035, 0.02, 0.15), STEEL, 0.004)
        if fine: k.lathe([(0.18, 0.195, 1.68), (0.185, 0.2, 1.7), (0.178, 0.193, 1.725)], GOLD, n)
    elif head == "crown":
        k.lathe([(0.15, 0.13, 1.5), (0.165, 0.15, 1.66), (0.12, 0.12, 1.8), (0.0, 1.85)], beard or HAIR, n, m=move(0, 0.045, 0))
        k.lathe([(0.172, 1.7), (0.182, 1.72), (0.178, 1.77), (0.19, 1.8)], GOLD, n, cap=False)
        for i in range(8 if fine else 5):
            a = 2 * pi * i / (8 if fine else 5)
            k.lathe([(0.045, 0.02, 0), (0.03, 0.015, 0.08), (0.0, 0.15)], GOLD, 4, m=turn("Z", a) @ move(0, -0.18, 1.78), smooth=False)
            if fine: k.box((0, 0, 0), (0.035, 0.02, 0.035), hx("#b3202c") if i % 2 else hx("#2c5fa8"), 0.008, m=turn("Z", a) @ move(0, -0.187, 1.725))

def spear(k, fine, m, lo, hi, pennon=False):
    k.part = 3.0
    k.lathe([(0.026, lo), (0.026, hi)], WOOD_PALE, 6 if fine else 4, m=m)
    k.lathe([(0.036, hi - 0.08), (0.04, hi + 0.06), (0.085, hi + 0.16), (0.05, hi + 0.3), (0.0, hi + 0.42)], STEEL, 4, m=m, squash=0.45, smooth=False)
    if pennon:
        k.sheet(4, 2, lambda u, v: Vector((0.04 * math.sin(u * 7), -0.3 * u, hi - 0.08 - 0.32 * (0.5 + (v - 0.5) * (1 - 0.8 * u)) - 0.52 * u)), cloth(0.6), m=m, cloth=True)
    k.part = 0.0

def sword(k, fine, m, long=0.95):
    k.part = 3.0
    k.lathe([(0.05, 0.016, 0.06), (0.045, 0.014, long * 0.8), (0.0, long)], hx("#cfd6dc"), 4, m=m, smooth=False)
    k.box((0, 0, 0.02), (0.28, 0.05, 0.05), GOLD, 0.012, m=m)
    if fine: k.lathe([(0.0, -0.22), (0.045, -0.18), (0.022, -0.13), (0.024, 0.02)], LEATHER, 6, m=m); k.lathe([(0.0, -0.25), (0.04, -0.21), (0.0, -0.17)], GOLD, 6, m=m)
    k.part = 0.0

def heater(k, fine, m, w=0.56, h=0.82, cross=PALE):
    """A knight's shield, rounded across, pointed below; its middle is the hand."""
    nu, nv = (6, 5) if fine else (4, 3)
    def at(grow, off):
        def f(u, v):
            x = (u - 0.5) * 2; half = w / 2 * grow * (1 if v < 0.4 else math.sqrt(max(0.0, 1 - ((v - 0.4) / 0.6) ** 1.7)))
            return Vector((x * half, off + 0.35 * (x * half) ** 2 * 2, (0.5 - v) * h * grow))
        return f
    k.sheet(nu, nv, at(1.09, 0.012), IRON, m=m)
    k.sheet(nu, nv, at(1.0, -0.012), cloth(0.55), m=m, cloth=True)
    if fine and cross:
        k.sheet(1, 6, lambda u, v: Vector(((u - 0.5) * 0.09, -0.022, (0.48 - v * 0.9) * h)), cross, m=m)
        k.sheet(6, 1, lambda u, v: Vector(((u - 0.5) * w * 0.98, -0.022 + 0.7 * ((u - 0.5) * w) ** 2, h * (0.2 - 0.11 * v))), cross, m=m)

def cape(k, fine, top=1.36, low=0.3, w=0.62, back=0.45, c=0.4):
    nu, nv = (10, 5) if fine else (4, 2)
    def f(u, v):
        x = (u - 0.5) * 2; g = 0.62 + 0.38 * v
        return Vector((x * w / 2 * g * 1.15, 0.2 + back * v ** 1.3 - 0.16 * x * x + 0.05 * v * math.sin(u * 17), top + (low - top) * v))
    k.sheet(nu, nv, f, lambda p, _: cloth(c + 0.12 * math.sin(p.x * 34)), cloth=True)
    if fine: k.sheet(nu, 1, lambda u, v: f(u, 0.93 + 0.07 * v) + Vector((0, 0.012, 0)), GOLD)

# --- On foot -------------------------------------------------------------------------------

def spearman(k, fine):
    """A levy soldier: padded coat in his lord's colour, mail collar, kettle hat, round shield, long spear."""
    man(k, fine, beard=hx("#7d4f2a") if fine else None)
    if fine:
        k.box((-0.2, -0.16, 0.72), (0.14, 0.09, 0.17), LEATHER, 0.025, m=turn("Z", 0.5))
        for x in (-0.12, 0.0, 0.12): k.rod((x, -0.2, 0.99), (x * 1.1, -0.205, 1.3), 0.012, 0.012, cloth(0.3), 4, cloth=True)   # quilting
    spear(k, fine, move(0.38, -0.14, 1.05) @ turn("X", 0.3), -1.08, 1.6)
    round_shield(k, fine, move(-0.3, -0.27, 1.02) @ turn("Z", -0.12) @ turn("X", pi / 2 - 0.06))

def round_shield(k, fine, m, r=1.0):
    s = 14 if fine else 8
    k.lathe([(0.4 * r, 0.0), (0.4 * r, 0.035), (0.24 * r, 0.075), (0.0, 0.09)], lambda p, _: cloth(0.5 + 0.12 * math.sin(p.x * 60)), s, m=m, cloth=True)
    k.lathe([(0.425 * r, -0.01), (0.43 * r, 0.045), (0.385 * r, 0.052)], IRON, s, m=m, cap=False)
    if fine:
        for a in (0, pi / 2): k.add(_bar(), LINEN, m=m @ turn("Z", a), smooth=False)
    k.lathe([(0.125, 0.07), (0.12, 0.1), (0.075, 0.15), (0.0, 0.17)], STEEL, 10 if fine else 5, m=m)

def _bar():
    """An arm of the painted cross: it follows the shield's curve."""
    b = bmesh.new(); rows = []
    for x in (-0.39, -0.24, -0.1, 0.1, 0.24, 0.39):
        z = 0.043 + 0.05 * (1 - (abs(x) / 0.4)) ** 0.8
        rows.append([b.verts.new((x, y, z)) for y in (-0.045, 0.045)])
    for p, q in zip(rows, rows[1:]): b.faces.new((p[0], q[0], q[1], p[1]))
    return b

def archer(k, fine):
    """Light and quick: leather over linen, a hood, a longbow and a full quiver."""
    man(k, fine, coat=hx("#7d6540"), hose=hx("#6f6a4d"), sleeve=hx("#a08a62"), fore=LEATHER, collar=None, head="hood", glove=LEATHER, right=(0.1, -0.3, 1.24), left=(-0.3, -0.5, 1.2), lswing=3.0)
    if fine:
        k.rod((-0.24, -0.17, 1.36), (0.22, -0.2, 0.98), 0.03, 0.03, LEATHER_DARK, 4)
        for z in (1.06, 1.16): k.box((0, -0.21, z), (0.3, 0.02, 0.02), LEATHER_DARK, 0)
    m = move(0.13, 0.26, 1.02) @ turn("Y", 0.3)   # the quiver
    k.lathe([(0.075, -0.32), (0.09, 0.25)], LEATHER, 8 if fine else 4, m=m)
    if fine:
        k.lathe([(0.096, 0.18), (0.1, 0.2), (0.096, 0.24)], cloth(0.5), 8, m=m, cloth=True, cap=False)
        for i in range(6):
            q = m @ move(0.045 * math.cos(i), 0.045 * math.sin(i * 1.7), 0.2)
            k.lathe([(0.008, 0), (0.008, 0.2)], WOOD_PALE, 3, m=q)
            for a in (0, pi / 2): k.sheet(1, 1, lambda u, v: Vector((0.03 * (u - 0.5) * 2, 0, 0.1 + 0.12 * v)), PALE, m=q @ turn("Z", a))
    else: k.lathe([(0.07, 0.25), (0.05, 0.42)], PALE, 4, m=m)
    k.part = 3.0
    n = 10 if fine else 5; pts = []
    for i in range(n + 1):   # the bow, bent, a man high
        a = -1.05 + 2.1 * i / n; t = 0.026 - 0.014 * abs(a)
        pts.append((-0.3, -0.12 - math.cos(a) * 0.42, 1.2 + math.sin(a) * 0.98, t, t))
    k.loft(pts, WOOD_PALE, 5 if fine else 4)
    if fine:
        lo, hi = Vector(pts[0][:3]), Vector(pts[-1][:3]); nock = Vector((0.08, -0.28, 1.24))
        for e in (lo, hi): k.rod(e, nock, 0.005, 0.005, PALE, 3)
        k.rod(nock, (-0.32, -0.86, 1.21), 0.009, 0.009, WOOD_PALE, 3); k.lathe([(0.022, 0), (0.0, 0.07)], STEEL, 4, m=move(-0.32, -0.86, 1.21) @ turn("X", pi / 2))
        k.lathe([(0.034, -0.08), (0.036, 0.08)], LEATHER_DARK, 6, m=move(-0.3, -0.54, 1.2))
    k.part = 0.0

def axeman(k, fine):
    """A brute with bare arms, a wolf skin and an axe as long as his leg."""
    red = hx("#8f5426")
    man(k, fine, sleeve=SKIN, fore=SKIN, collar=None, head="hair", beard=red, wide=1.14, pads=False, hose=hx("#5e4a36"), right=(0.38, -0.24, 1.0), left=(-0.4, -0.12, 0.86), glove=SKIN)
    for i in range(26 if fine else 9):   # fur, tuft by tuft
        a = 2 * pi * i / (26 if fine else 9) * (2 if fine else 1); r = i // 13 if fine else 0
        k.lathe([(0.1, 0.05, 0), (0.08, 0.04, 0.12), (0.0, 0.26)] if fine else [(0.17, 0.07, 0), (0.0, 0.3)], darker(FUR, 1.0 + 0.35 * r), 4, m=turn("Z", a + r * 0.2) @ move(0, -(0.2 + 0.05 * (1 - r)), 1.44 + r * 0.06) @ turn("X", pi - 0.75 + 0.25 * r), vary=0.25, smooth=False)
    if fine:
        for s in (-1, 1):   # bracers
            h = Vector((0.38, -0.24, 1.0) if s > 0 else (-0.4, -0.12, 0.86)); k.part = 3.0 if s > 0 else 0.0
            k.lathe([(0.075, 0.05), (0.09, 0.16)], LEATHER_DARK, 8, m=move(*h) @ (Vector((s * 0.33, 0, 1.31)) - h + Vector((s * 0.2, 0.2, -0.3))).to_track_quat("Z", "Y").to_matrix().to_4x4(), cap=False)
        k.part = 0.0; k.rod((0.3, -0.18, 1.34), (-0.22, -0.22, 0.98), 0.035, 0.035, LEATHER, 4)
        k.box((0, -0.24, 0.87), (0.16, 0.05, 0.14), GOLD, 0.03)
    k.part = 3.0; m = move(0.4, -0.22, 1.0) @ turn("X", 0.45)
    k.lathe([(0.03, -0.75), (0.028, 0.95)], WOOD_PALE, 6 if fine else 4, m=m)
    if fine:
        for z in (-0.1, 0.0, 0.1): k.lathe([(0.036, z), (0.036, z + 0.05)], LEATHER, 6, m=m, cap=False)
    for s, big in ((1, 1.0), (-1, 0.7)):   # two bearded blades
        b = bmesh.new(); pts = [(0.0, 0.62), (0.16, 0.66), (0.36, 0.42), (0.4, 0.68), (0.34, 0.98), (0.14, 0.84), (0.0, 0.86)]
        mid = [b.verts.new((t * 0.035 * (1 if y < 0.3 else 0.15), -s * y * big, 0.74 + (z - 0.74) * big)) for t in (-1, 1) for y, z in pts]
        n = len(pts); b.faces.new(mid[:n]); b.faces.new(mid[n:][::-1])
        for i in range(n): b.faces.new((mid[i], mid[(i + 1) % n], mid[n + (i + 1) % n], mid[n + i]))
        bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); k.add(b, lambda p, _: hx("#dfe5ea") if abs(p.y) > 0.3 * big else IRON, m=m, smooth=False)
    k.part = 0.0

def monk(k, fine):
    """A white habit, a scapular in the side's colour, a tall gilded cross."""
    n = 9 if fine else 6; habit = lambda p, _: darker(PALE, 0.9 + 0.09 * math.sin(math.atan2(p.y, p.x) * 8))
    k.lathe([(0.36, 0.33, 0.04), (0.34, 0.31, 0.3), (0.27, 0.22, 0.85), (0.3, 0.21, 1.2), (0.29, 0.2, 1.32), (0.12, 0.12, 1.45)], habit, n * 2 - 2 if fine else n)
    for s in (-1, 1): k.lathe([(0.06, 0.1, 0.0), (0.07, 0.1, 0.07)], LEATHER, 6, m=move(s * 0.12, -0.3, 0))
    k.sheet(2, 6 if fine else 3, lambda u, v: Vector(((u - 0.5) * 0.27, -0.235 - 0.13 * max(0, v - 0.35) ** 1.0 - 0.02 * (u * (1 - u)) * 4, 1.3 - 1.12 * v)), cloth(0.55), cloth=True)
    k.sheet(2, 6 if fine else 3, lambda u, v: Vector(((u - 0.5) * 0.27, 0.235 + 0.13 * max(0, v - 0.35), 1.3 - 1.12 * v)), cloth(0.5), cloth=True)
    k.lathe([(0.29, 0.24, 0.87), (0.295, 0.245, 0.9), (0.285, 0.235, 0.93)], hx("#a58a54"), n)
    face(k, fine, "none", hx("#8d8478") if fine else None)
    k.lathe([(0.29, 0.25, 1.3), (0.25, 0.22, 1.4), (0.17, 0.17, 1.48)], cloth(0.5), n, cloth=True)
    k.lathe([(0.15, 0.13, 1.5), (0.172, 0.15, 1.62), (0.165, 0.145, 1.75), (0.09, 0.1, 1.87), (0.0, 1.9)], cloth(0.52), n, m=move(0, 0.05, 0), cloth=True)
    if fine:
        k.rod((0.14, -0.3, 0.9), (0.17, -0.36, 0.45), 0.013, 0.013, hx("#a58a54"), 4)
        k.box((-0.2, -0.27, 0.72), (0.18, 0.07, 0.22), LEATHER, 0.015, m=turn("Z", 0.25)); k.box((-0.2, -0.31, 0.78), (0.05, 0.02, 0.09), GOLD, 0, m=turn("Z", 0.25))
    for s in (-1, 1):   # wide sleeves
        h = (0.4, -0.24, 1.08) if s > 0 else (-0.16, -0.38, 1.08); k.part = 3.0 if s > 0 else 0.0
        k.loft([(s * 0.27, 0, 1.33, 0.09, 0.09), (s * 0.36, -0.05, 1.12, 0.1, 0.11), ((h[0] + s * 0.36) / 2, -0.2, 1.05, 0.11, 0.14)], habit, 8 if fine else 4)
        k.lathe([(0.0, -0.065), (0.06, 0.0), (0.0, 0.065)], SKIN, 6, m=move(*h))
    k.part = 3.0
    k.lathe([(0.026, 0.05), (0.026, 1.95)], WOOD_PALE, 6 if fine else 4, m=move(0.42, -0.24, 0))
    k.lathe([(0.03, 1.9), (0.06, 1.95), (0.03, 2.0)], GOLD, 6, m=move(0.42, -0.24, 0))
    k.box((0.42, -0.24, 1.98), (0.065, 0.05, 0.56), GOLD, 0.015); k.box((0.42, -0.24, 2.25), (0.42, 0.05, 0.065), GOLD, 0.015)
    if fine:
        for x, z in ((0.21, 2.28), (0.63, 2.28), (0.42, 2.55)): k.lathe([(0.0, -0.045), (0.045, 0.0), (0.0, 0.045)], GOLD, 6, m=move(x, -0.24, z))
        k.lathe([(0.12, -0.012), (0.12, 0.012), (0.09, 0.012), (0.09, -0.012)], GOLD, 14, m=move(0.42, -0.24, 2.28) @ turn("X", pi / 2), cap=False)
    k.part = 0.0

def man_at_arms(k, fine):
    """Plate and mail under a long surcoat, a great helm, sword and heater shield."""
    man(k, fine, legs="stand", hose=STEEL, boots=IRON, sleeve=IRON, fore=STEEL, glove=IRON, head="great", skirt=0.36, wide=1.08, pads=False, right=(0.37, -0.22, 1.0), left=(-0.3, -0.24, 1.0))
    for s in (-1, 1):
        k.part = 3.0 if s > 0 else 0.0
        k.lathe([(0.15, -0.09), (0.16, -0.02), (0.11, 0.08), (0.0, 0.12)], STEEL, 8 if fine else 5, m=move(s * 0.32, 0, 1.32) @ turn("Y", s * 0.45))
        if fine:
            k.lathe([(0.0, -0.09), (0.09, 0.0), (0.0, 0.09)], STEEL, 7, m=move(s * 0.4, -0.02, 1.03))
            k.part = 1.0 if s < 0 else 2.0; k.lathe([(0.0, -0.07), (0.075, 0.0), (0.0, 0.07)], STEEL, 7, m=move(s * 0.13, -0.09, 0.45))
    k.part = 0.0
    if fine:
        k.sheet(1, 4, lambda u, v: Vector(((u - 0.5) * 0.08, -0.235, 1.3 - 0.3 * v)), PALE); k.sheet(4, 1, lambda u, v: Vector(((u - 0.5) * 0.3, -0.232 + 0.4 * (u - 0.5) ** 2, 1.22 - 0.08 * v)), PALE)
        k.rod((-0.3, 0.12, 0.92), (-0.42, 0.42, 0.3), 0.035, 0.025, LEATHER_DARK, 6)
    heater(k, fine, move(-0.32, -0.34, 0.98) @ turn("Z", -0.12), 0.58, 0.86)
    sword(k, fine, move(0.38, -0.25, 1.0) @ turn("X", 0.5), 1.05)

def crossbow(k, fine):
    """A steel cap, a leather jack, and a pavise on his back."""
    man(k, fine, fore=IRON, head="kettle", hose=hx("#574a3c"), right=(0.16, -0.32, 1.17), left=(0.06, -0.62, 1.18), lswing=3.0, beard=None)
    k.lathe([(0.262, 0.2, 0.96), (0.31, 0.225, 1.14), (0.315, 0.215, 1.27)], LEATHER, 12 if fine else 6, cap=False)
    if fine:
        for z in (1.0, 1.08, 1.16):
            for x in (-0.16, 0, 0.16): k.box((x, -0.228, z), (0.025, 0.012, 0.025), STEEL, 0)
        k.box((0.24, -0.08, 0.62), (0.12, 0.13, 0.26), LEATHER_DARK, 0.02)
        for i in range(4): k.rod((0.21 + i * 0.02, -0.1 + 0.03 * (i % 2), 0.85), (0.21 + i * 0.02, -0.1, 0.95), 0.009, 0.009, PALE, 3)
    nu = 6 if fine else 3   # the pavise: a door of a shield with a ridge
    f = lambda o: lambda u, v: Vector(((u - 0.5) * (0.72 + o), 0.3 + o * -0.5 + 0.07 * (1 if 0.3 < u < 0.7 else 0) - 0.1 * (2 * u - 1) ** 2, 0.42 - o / 2 + (1.08 + o) * v))
    k.sheet(nu, 1, f(0.0), cloth(0.5), cloth=True); k.sheet(nu, 1, f(0.07), WOOD_DARK)
    if fine:
        g = f(0.0)
        for z in (0.12, 0.85): k.sheet(6, 1, lambda u, v: g(u, z + 0.05 * v) + Vector((0, 0.012, 0)), IRON)
        k.sheet(1, 1, lambda u, v: Vector(((u - 0.5) * 0.09, 0.385, 0.62 + 0.65 * v)), PALE)
    k.part = 3.0
    k.box((0.12, -0.6, 1.17), (0.075, 0.95, 0.08), WOOD_DARK, 0.015)
    k.box((0.12, -0.16, 1.1), (0.07, 0.24, 0.14), WOOD_DARK, 0.02)
    n = 8 if fine else 4
    k.loft([(0.12 + (u - 0.5) * 1.05, -1.02 + 0.75 * (u - 0.5) ** 2, 1.21, 0.03, 0.03) for u in (i / n for i in range(n + 1))], STEEL, 5 if fine else 4)
    if fine:
        for s in (-1, 1): k.rod((0.12 + s * 0.52, -0.83, 1.21), (0.12, -0.5, 1.265), 0.007, 0.007, PALE, 3)
        k.rod((0.12, -0.5, 1.27), (0.12, -1.06, 1.27), 0.011, 0.011, WOOD_PALE, 4)
        k.sheet(4, 1, lambda u, v: Vector((0.12 + (0.06) * math.cos(2 * pi * u) , -1.13 + 0.09 * math.sin(2 * pi * u), 1.19 + 0.03 * v)), IRON)
        k.box((0.12, -0.4, 1.06), (0.02, 0.22, 0.02), IRON, 0)
    k.part = 0.0

def mason(k, fine):
    """Straw hat, apron in the side's colour, rolled sleeves, a hammer; his tools on his back."""
    man(k, fine, coat=hx("#c4b088"), hose=hx("#7a6a50"), sleeve=hx("#cdbb94"), fore=SKIN, glove=SKIN, collar=None, head="straw", beard=hx("#7d4f2a") if fine else None, right=(0.36, -0.24, 0.98), left=(-0.36, -0.14, 0.86), pads=True)
    k.sheet(4, 4 if fine else 2, lambda u, v: Vector(((u - 0.5) * (0.36 + 0.14 * v), -0.225 - 0.07 * max(0, v - 0.4) * 1.8 + 0.25 * (u - 0.5) ** 2, 1.26 - 0.72 * v)), cloth(0.56), cloth=True)
    if fine:
        for s in (-1, 1): k.rod((s * 0.15, -0.21, 1.26), (s * 0.12, 0.14, 1.42), 0.014, 0.014, LEATHER, 4)
        k.box((0.02, -0.31, 0.7), (0.2, 0.03, 0.14), cloth(0.35), 0.01, cloth=True)
        k.box((0, 0.29, 0.92), (0.34, 0.16, 0.36), WOOD, 0.02); k.rod((-0.1, 0.3, 1.1), (-0.14, 0.3, 1.5), 0.018, 0.018, WOOD_PALE, 5); k.box((0.08, 0.3, 1.25), (0.02, 0.09, 0.28), STEEL, 0)
        k.rod((-0.27, 0.1, 0.92), (-0.3, 0.02, 0.78), 0.07, 0.07, hx("#c9b27c"), 8)
    k.part = 3.0; m = move(0.37, -0.25, 0.98) @ turn("X", 0.55)
    k.lathe([(0.022, -0.2), (0.024, 0.55)], WOOD_PALE, 6 if fine else 4, m=m); k.box((0, 0, 0.5), (0.15, 0.34, 0.16), IRON, 0.03, m=m)
    k.part = 0.0

# --- Horses --------------------------------------------------------------------------------

def horse(k, fine, coat, dress="blanket", mane=None):
    n = 9 if fine else 6; few = 7 if fine else 4; mane = mane or darker(coat, 0.45); low = darker(coat, 0.75)
    k.part = 0.0
    k.loft([(0, 0.93, 1.32, 0.0, 0.0), (0, 0.86, 1.32, 0.2, 0.2), (0, 0.62, 1.3, 0.3, 0.31), (0, 0.2, 1.23, 0.3, 0.29), (0, -0.25, 1.22, 0.29, 0.3), (0, -0.6, 1.3, 0.25, 0.32), (0, -0.84, 1.36, 0.14, 0.2), (0, -0.92, 1.38, 0.0, 0.0)], coat, n)
    k.loft([(0, -0.5, 1.42, 0.18, 0.3), (0, -0.76, 1.72, 0.14, 0.24), (0, -0.95, 2.02, 0.1, 0.17), (0, -1.02, 2.2, 0.08, 0.1)], coat, n)
    k.loft([(0, -0.88, 2.24, 0.0, 0.0), (0, -0.96, 2.2, 0.09, 0.12), (0, -1.12, 2.08, 0.105, 0.14), (0, -1.3, 1.9, 0.075, 0.095), (0, -1.44, 1.77, 0.07, 0.08), (0, -1.5, 1.71, 0.0, 0.0)], lambda p, _: low if p.y < -1.38 else coat, few + 1)
    for s in (-1, 1):
        k.lathe([(0.04, 0.025, 0), (0.035, 0.02, 0.07), (0.0, 0.16)], coat, 5, m=move(s * 0.06, -0.98, 2.27) @ turn("Y", s * 0.2))
        if fine: k.box((s * 0.092, -1.14, 2.09), (0.02, 0.035, 0.035), BLACK, 0.004); k.box((s * 0.05, -1.46, 1.75), (0.02, 0.02, 0.02), BLACK, 0)
        for i, (y, hind) in enumerate(((-0.6, False), (0.62, True))):
            k.part = 5.0 if (s < 0) == hind else 6.0; x = s * 0.18
            if hind: pts = [(x, 0.6, 1.24, 0.14, 0.2), (x, 0.66, 0.9, 0.1, 0.13), (x, 0.76, 0.6, 0.06, 0.08), (x, 0.72, 0.3, 0.045, 0.05), (x, 0.7, 0.13, 0.06, 0.065)]
            else: pts = [(x, -0.6, 1.2, 0.12, 0.17), (x, -0.62, 0.85, 0.085, 0.1), (x, -0.62, 0.58, 0.065, 0.07), (x, -0.62, 0.3, 0.045, 0.05), (x, -0.63, 0.13, 0.06, 0.065)]
            k.loft(pts, lambda p, _: low if p.z < 0.45 else coat, few)
            k.lathe([(0.085, 0.0), (0.065, 0.12)], BLACK, few, m=move(x, pts[-1][1] - 0.03, 0))
    k.part = 0.0
    if not fine: k.loft([(0, -0.3, 1.66, 0.0, 0.0), (0, -0.55, 1.95, 0.04, 0.1), (0, -0.88, 2.3, 0.04, 0.08), (0, -1.05, 2.36, 0.0, 0.0)], mane, 4)
    for i in range(9 if fine else 0):   # mane
        t = i / 8; k.box((0, 0, 0), (0.05, 0.13, 0.16), mane, 0.015, m=move(0.02 * (-1) ** i, -0.32 - 0.6 * t, 1.62 + 0.62 * t) @ turn("X", 0.55), jitter=0.02, vary=0.15)
    if fine: k.box((0, -1.02, 2.2), (0.06, 0.16, 0.12), mane, 0.02, m=turn("X", 0.0))
    k.loft([(0, 0.86, 1.48, 0.04, 0.04), (0, 1.0, 1.4, 0.06, 0.06), (0, 1.08, 1.05, 0.08, 0.08), (0, 1.05, 0.68, 0.045, 0.045), (0, 1.04, 0.55, 0.0, 0.0)], mane, few)
    # What it wears.
    def drape(y0, y1, low_z, c, nu, nv, out=0.085, hem=None):
        def f(u, v):
            y = y0 + (y1 - y0) * u; a = (v - 0.5) * 2; s = 1 if a > 0 else -1; q = abs(a)
            r = 0.31 + out - 0.05 * max(0, abs(y) - 0.45) * 2
            if q < 0.45: g = q / 0.45 * pi / 2; return Vector((s * math.sin(g) * r, y, 1.27 + math.cos(g) * (0.31 + out)))
            t = (q - 0.45) / 0.55
            return Vector((s * (r + 0.05 * t + 0.03 * t * math.sin(y * 13)), y, 1.27 + (low_z - 1.27) * t))
        k.sheet(nu, nv, f, lambda p, _: cloth(c + 0.12 * math.sin(p.y * 13 + 1)), cloth=True)
        if hem and fine:
            for a in (0.0, 1.0): k.sheet(nu, 1, lambda u, v: f(u, 0.05 * v if a == 0 else 1 - 0.05 * v) * 1.0 + Vector((-0.012 if a == 0 else 0.012, 0, 0)), hem)
    if dress == "blanket": drape(-0.42, 0.68, 0.88, 0.5, 8 if fine else 3, 10 if fine else 6, hem=PALE)
    else:
        drape(-0.86, 0.94, 0.42, 0.5, 10 if fine else 4, 10 if fine else 6, hem=GOLD)
        k.loft([(0, -0.5, 1.42, 0.21, 0.34), (0, -0.76, 1.72, 0.17, 0.28), (0, -0.93, 1.98, 0.13, 0.2)], cloth(0.55), n, cloth=True)
        k.sheet(4, 2, lambda u, v: Vector((math.sin((u - 0.5) * pi) * 0.34, -0.78 - 0.14 * math.cos((u - 0.5) * pi), 1.42 - 0.95 * v)), cloth(0.45), cloth=True)
        k.loft([(0, 0.99, 1.3, 0.0, 0.0), (0, 0.93, 1.32, 0.24, 0.23), (0, 0.72, 1.3, 0.34, 0.35)], cloth(0.52), n, cloth=True)
        k.sheet(4, 2, lambda u, v: Vector((math.sin((u - 0.5) * pi) * 0.36, 0.86 + (0.13 + 0.05 * v) * math.cos((u - 0.5) * pi), 1.36 - 0.93 * v)), cloth(0.46), cloth=True)
        if fine: k.loft([(0, -0.99, 2.22, 0.08, 0.05), (0, -1.15, 2.12, 0.1, 0.05), (0, -1.36, 1.92, 0.07, 0.04)], STEEL, 7)
    k.lathe([(0.0, 0), (0.2, 0.26, 0.02), (0.17, 0.24, 0.07), (0.0, 0.05)], LEATHER, 10 if fine else 5, m=move(0, 0.04, 1.58))
    if fine:
        k.box((0, -0.24, 1.58), (0.18, 0.05, 0.14), LEATHER_DARK, 0.02); k.box((0, 0.3, 1.58), (0.28, 0.05, 0.18), LEATHER_DARK, 0.02)
        for s in (-1, 1):
            k.rod((s * 0.08, -1.4, 1.82), (s * 0.1, -0.35, 1.78), 0.011, 0.011, LEATHER_DARK, 3); k.rod((s * 0.108, -1.0, 2.2), (s * 0.075, -1.4, 1.83), 0.013, 0.013, LEATHER_DARK, 3)
        k.lathe([(0.088, 0.105, -0.015), (0.088, 0.105, 0.015)], LEATHER_DARK, 8, m=move(0, -1.33, 1.88) @ turn("X", pi / 4), cap=False)

UP = move(0, 0.02, 0.85)   # a man in the saddle

def mounted(k, make):
    k.m = UP; make(); k.m = Matrix.Identity(4)

def rider(k, fine):
    """A light lancer on a brown horse."""
    horse(k, fine, hx("#7a4e2c"), "blanket")
    mounted(k, lambda: man(k, fine, legs="ride", fore=IRON, head="mail", collar=None, hose=hx("#5a4a3a"), right=(0.4, -0.24, 1.02), left=(-0.12, -0.36, 0.98), skirt=0.6))
    spear(k, fine, move(0.43, -0.3, 1.86) @ turn("X", 1.15), -1.1, 1.75, fine)
    round_shield(k, fine, move(-0.44, -0.12, 1.75) @ turn("Z", -0.9) @ turn("X", pi / 2), 0.92)

def knight(k, fine):
    """Horse and man in the side's colour to the fetlocks; a heavy lance, a plumed helm."""
    horse(k, fine, hx("#3d332f"), "caparison")
    def up():
        man(k, fine, legs="ride", hose=STEEL, boots=IRON, sleeve=IRON, fore=STEEL, glove=IRON, head="great", skirt=0.58, wide=1.1, pads=False, right=(0.42, -0.2, 0.98), left=(-0.3, -0.32, 1.02))
        for s in (-1, 1): k.part = 3.0 if s > 0 else 0.0; k.lathe([(0.15, -0.09), (0.16, -0.02), (0.11, 0.08), (0.0, 0.12)], STEEL, 8 if fine else 5, m=move(s * 0.33, 0, 1.32) @ turn("Y", s * 0.45))
        k.part = 0.0
        for i in range(5 if fine else 2): k.loft([(0, 0.0, 1.85, 0.03, 0.03), (0.03 * (i - 2), 0.02 + 0.05 * i, 2.1 + 0.03 * (i % 2), 0.05, 0.05), (0.05 * (i - 2), 0.16 + 0.08 * i, 2.16 - 0.03 * i, 0.045, 0.045), (0.05 * (i - 2), 0.28 + 0.08 * i, 2.02 - 0.05 * i, 0.0, 0.0)], cloth(0.6 + 0.06 * i), 5, cloth=True)
        heater(k, fine, move(-0.4, -0.32, 1.04) @ turn("Z", -0.45), 0.52, 0.78)
    mounted(k, up)
    k.part = 3.0; m = move(0.45, -0.22, 1.84) @ turn("X", 1.4); n = 8 if fine else 5   # the lance swells before the hand
    k.lathe([(0.035, -0.95), (0.05, -0.12), (0.03, -0.08), (0.03, 0.08), (0.14, 0.12), (0.06, 0.26), (0.03, 2.75)], lambda p, _: PALE if int((p.z + math.atan2(p.y, p.x) * 0.12) * 4) % 2 else cloth(0.4), n, m=m)
    k.lathe([(0.05, 2.7), (0.045, 2.78), (0.0, 2.98)], STEEL, 5, m=m); k.part = 0.0

def flag(k, x, y, z, w, h, pole=0.0, r=0.05):
    """A swallow-tailed banner that streams towards +x; its pole starts at `pole`."""
    k.rod((x, y, pole), (x, y, z + h + 0.1), r, r * 0.75, WOOD_DARK, 7); k.lathe([(0.0, -0.02), (r * 1.7, 0.06), (0.0, 0.16)], GOLD, 7, m=move(x, y, z + h + 0.1))
    k.part = 4.0; tail = 0.22
    for lo, hi in ((0.0, 0.5), (0.5, 1.0)):
        k.sheet(8, 2, lambda u, v: Vector((x + r * 0.5 + w * u * (1 - tail * max(0.0, 1 - abs((lo + (hi - lo) * v) * 2 - 1)) * u), y, z + h * ((lo + (hi - lo) * v) * (1 - 0.12 * u) + 0.06 * u))), lambda p, _: cloth(0.5), cloth=True, sway=lambda p: min(1.0, (p.x - x) / w))
    k.sheet(8, 1, lambda u, v: Vector((x + r * 0.5 + w * u * 0.78, y - 0.012, z + h * (0.46 + 0.1 * v))), GOLD, sway=lambda p: min(1.0, (p.x - x) / w))
    k.sheet(8, 1, lambda u, v: Vector((x + r * 0.5 + w * u * 0.78, y + 0.012, z + h * (0.46 + 0.1 * v))), GOLD, sway=lambda p: min(1.0, (p.x - x) / w)); k.part = 0.0

def lord(k, fine):
    """The player himself: white horse, gilded plate, crown, cloak and his own banner."""
    horse(k, True, hx("#ebe5d9"), "caparison", hx("#cfc4b0"))
    def up():
        man(k, True, legs="ride", hose=STEEL, boots=IRON, sleeve=STEEL, fore=STEEL, glove=IRON, head="crown", beard=hx("#5b3a20"), skirt=0.58, wide=1.12, pads=False, right=(0.45, -0.22, 0.98), left=(-0.12, -0.36, 0.98))
        for s in (-1, 1):
            k.part = 3.0 if s > 0 else 0.0; m = move(s * 0.34, 0, 1.32) @ turn("Y", s * 0.45)
            k.lathe([(0.17, -0.1), (0.18, -0.02), (0.12, 0.09), (0.0, 0.13)], STEEL, 10, m=m); k.lathe([(0.176, -0.11), (0.186, -0.085), (0.18, -0.06)], GOLD, 10, m=m, cap=False)
        k.part = 0.0
        for i in range(16): k.lathe([(0.09, 0.05, 0), (0.0, 0.17)], PALE if i % 3 else BLACK, 4, m=turn("Z", 2 * pi * i / 16) @ move(0, -0.2, 1.46) @ turn("X", pi - 0.8), smooth=False)   # ermine
        k.sheet(1, 1, lambda u, v: Vector(((u - 0.5) * 0.2, -0.238, 1.06 + 0.2 * v)), GOLD)
        cape(k, True, 1.4, -0.1, 0.86, 0.75, 0.5)
    mounted(k, up)
    sword(k, True, move(0.46, -0.25, 1.84) @ turn("X", 0.35), 1.3)
    k.m = Matrix.Identity(4); flag(k, -0.36, 0.55, 3.1, 1.3, 1.05, 0.9, 0.04)

def fallen(k, _):
    k.m = move(0, 0.85, 0.2) @ turn("X", pi / 2) @ turn("Z", pi)
    man(k, False, head="none", collar=IRON, swing=0.0, right=(0.6, 0.0, 1.5), left=(-0.55, -0.05, 0.75)); k.lathe([(0.15, 1.62), (0.17, 1.7), (0.0, 1.86)], HAIR, 6)

def arms(k, _):
    """A dropped shield and blade, lying flat."""
    m = turn("X", -0.2); s = 12
    k.lathe([(0.52, 0.0), (0.54, 0.05), (0.46, 0.075)], IRON, s, m=move(0, 0, 0.04) @ m)
    k.lathe([(0.47, 0.07), (0.28, 0.11), (0.0, 0.125)], lambda p, _: darker(hx("#7d5230"), 0.85 + 0.2 * (int(p.x * 9 + 9) % 2)), s, m=move(0, 0, 0.04) @ m, smooth=False)
    k.lathe([(0.15, 0.11), (0.09, 0.18), (0.0, 0.2)], STEEL, 7, m=move(0, 0, 0.04) @ m)
    m = move(0.5, 0.35, 0.07) @ turn("Z", 0.7) @ turn("X", pi / 2)
    k.lathe([(0.055, 0.02, 0.0), (0.045, 0.016, 0.75), (0.0, 0.92)], STEEL, 4, m=m, smooth=False); k.box((0, 0, -0.03), (0.34, 0.05, 0.06), GOLD, 0.01, m=m); k.lathe([(0.03, -0.24), (0.03, 0)], LEATHER, 5, m=m)

PEOPLE = {"spearman": spearman, "archer": archer, "axeman": axeman, "monk": monk, "man_at_arms": man_at_arms, "crossbow": crossbow, "mason": mason, "rider": rider, "knight": knight}
def person(name, fine):
    k = Kit(4); PEOPLE[name](k, fine); k.write(name + ("" if fine else "_far"), 0.45, 0.85)
def single(name, make, reach=0.45, strength=0.85):
    k = Kit(5); make(k, True); k.write(name, reach, strength)
