"""Paints the pictures of Frontline's sixteen special cards (ids 40 to 55).
Each subject is modelled and lit in Blender, contoured, set into the scenery of a painted card of its
faction, then worked over with glow, fire, haze and a brush pass until it sits with the painted cards.

  /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/gen_frontline_specials.py -- [ids] [--draft] [--out=DIR]

No ids paints all, about a minute each. --draft is smaller and quick. The default --out is assets/frontline/cards.
The large versions and render passes land in --tmp=DIR (default: the system's temp folder)."""
import math, os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy
import numpy as np
import frontline_paint as fp
from frontline_paint import *

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = next((a[6:] for a in ARGS if a.startswith("--out=")), CARDS)
fp.TMP = next((a[6:] for a in ARGS if a.startswith("--tmp=")), tempfile.gettempdir())
if "--draft" in ARGS:
    fp.W = 512; fp.SAMPLES = 24
pi = math.pi

def gold(): return mat("gold", "#f0b545", "#a8671c", rough=0.32, metal=1.0, scale=5, bump=0.18, edge="#fff0b8", edgek=0.8, dirt=0.8)
def darkgold(): return mat("darkgold", "#b9822f", "#5a3411", rough=0.42, metal=1.0, scale=4, bump=0.3, edge="#ffdf90", dirt=0.9)
def iron(): return mat("iron", "#6d6a70", "#2b2830", rough=0.42, metal=0.9, scale=5, bump=0.35, edge="#d8d4dc", dirt=0.8)
def steel(): return mat("steel", "#cfd4dc", "#7f8794", rough=0.25, metal=1.0, scale=6, bump=0.12, edge="#ffffff", dirt=0.6)

# ---------------------------------------------------------------- figures and birds

def hand(m, curl=0.4, spread=0.12, scale=1.0, claw=0.0, thumb=1):
    """A right-ish glove: fingers up +z, palm to -y. curl in radians per joint."""
    o = [ball((0, 0, 0), (0.2, 0.1, 0.21), seg=24), cap((0, 0.02, -0.15), (0, 0.04, -0.42), 0.13, 0.15)]
    for i in range(4):
        x = -0.15 + i * 0.1; a = (i - 1.5) * spread; L = (0.17, 0.2, 0.19, 0.15)[i]
        p = np.array((x, 0, 0.14 - 0.02 * abs(i - 1.5))); th = 0.15
        for j in range(3):
            th += curl; l = L * (1.0, 0.8, 0.7 + claw)[j]
            q = p + np.array((math.sin(a) * math.cos(th), -math.sin(th), math.cos(a) * math.cos(th))) * l
            o.append(cap(p, q, 0.058 - 0.008 * j, 0.05 - 0.008 * j if not (claw and j == 2) else 0.008)); p = q
    s = thumb
    p = np.array((s * -0.15, -0.02, -0.06)); q = p + np.array((s * -0.16, -0.08, 0.12)); o.append(cap(p, q, 0.075, 0.055)); o.append(cap(q, q + np.array((s * -0.03, -0.1, 0.15)), 0.055, 0.045 if not claw else 0.008))
    h = join(o, 0.022, 3, m)
    h.scale = (scale,) * 3
    return h

def hooded(cloth, trim, eye=None, eyek=9.0, hem=-2.2, wide=1.5, tatter=0.0, seed=1, mantle=True, void=True):
    """A robed, hooded figure facing -y: head at z 1.75, shoulders at 1.05."""
    r = np.random.default_rng(seed); ph = r.uniform(0, 6.28, 8)
    A = np.linspace(0, 2 * pi, 180, endpoint=False)
    def fold(a, k):
        return k * (np.sin(a * 9 + ph[0] + 0.8 * np.sin(a * 2 + ph[1])) * 0.6 + np.sin(a * 17 + ph[2] + np.sin(a * 3)) * 0.25 + np.sin(a * 5 + ph[3]) * 0.4)
    R = []
    for t in np.linspace(0, 1, 50):
        z = 1.2 + (hem - 1.2) * t; b = np.interp(t, [0, 0.12, 0.35, 0.6, 1], [0.42, 0.72, 0.66, 0.85, wide]); d = b * np.interp(t, [0, 0.15, 1], [0.7, 0.62, 0.8])
        f = 1 + fold(A + 0.25 * t, 0.10 * min(1, t * 1.6 + 0.1))
        zz = z + (tatter * np.abs(np.sin(A * 6.5 + ph[4])) * np.sin(A * 2.5 + 1) if t > 0.9 else 0)
        R.append(np.stack([b * f * np.cos(A), d * f * np.sin(A), np.full_like(A, 1) * zz], -1))
    loft(R, cloth)
    if mantle:
        R = []
        for t in np.linspace(0, 1, 26):
            z = 1.42 - 0.95 * t ** 1.5; b = 0.34 + 0.66 * math.sin(min(1, t * 1.15) * pi / 2); f = 1 + fold(A, 0.07 * t)
            dip = 0.32 * t ** 2 * np.maximum(0, -np.sin(A)) ** 3
            R.append(np.stack([b * f * np.cos(A), b * 0.74 * f * np.sin(A), z - dip - 0.03 * np.sin(A * 9)], -1))
        o = loft(R, cloth); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.04
        tube([p for p in R[-1]] + [R[-1][0]], 0.03, trim, 8)
        tube([p for p in R[-4]] + [R[-4][0]], 0.012, trim, 6)
    # The hood: rings from the mouth of it to the point at the back.
    U = np.linspace(0, 2 * pi, 96, endpoint=False); H = []
    for v in np.linspace(0, 1, 30):
        g = math.sin(min(1.0, 0.42 + v * 0.75) * pi / 2) if v < 0.6 else math.cos((v - 0.6) / 0.4 * pi / 2) ** 0.8
        rx = 0.52 * g + 0.003; rz = 0.70 * g + 0.003
        c = np.cos(U); s_ = np.sin(U)
        up = np.where(s_ > 0, np.abs(s_) ** 1.25 * 1.12, -np.abs(s_) ** 0.9 * 0.92)
        w = 1 - 0.22 * np.clip(s_, 0, 1) ** 2
        x = rx * c * w * (1 + 0.03 * np.sin(U * 7 + v * 5)); z = rz * up * (1 + 0.03 * np.sin(v * 16 + U * 3))
        y = -0.50 + v * 1.15 - 0.16 * np.clip(s_, 0, 1) ** 2 * (1 - v) + 0.12 * np.clip(-s_, 0, 1) * (1 - v)
        H.append(np.stack([x, y, 1.74 + z + 0.16 * v ** 2 - 0.25 * max(0, v - 0.6)], -1))
    o = loft(H, cloth); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.05; q.offset = 1
    tube([p for p in H[0]] + [H[0][0]], 0.036, trim, 8)
    if void:
        ball((0, 0.02, 1.70), (0.40, 0.36, 0.56), mat("void", "#0a0304", "#050102", rough=1.0, bump=0), seg=40)
    if eye:
        for s in (-1, 1):
            ball((s * 0.14, -0.335, 1.72), (0.085, 0.03, 0.036), shine("eye" + eye, eye, eyek), rot=(0, s * -0.3, 0), seg=16)

def sleeve(cloth, trim, a, b, c, flare=0.42, droop=0.35, seed=1):
    """A wide sleeve from shoulder a over elbow b to wrist c, open and drooping at the cuff."""
    P = spline([a, b, c], 30); T = P[-1] - P[-3]; T /= np.linalg.norm(T)
    up = np.array((0, 0, 1.0)); u = np.cross(T, up); u /= np.linalg.norm(u) + 1e-6; w = np.cross(u, T)
    A = np.linspace(0, 2 * pi, 60, endpoint=False); R = []
    for i, p in enumerate(P):
        t = i / (len(P) - 1); r = np.interp(t, [0, 0.4, 0.75, 1], [0.34, 0.27, 0.27, flare])
        f = 1 + 0.10 * np.sin(A * 5 + t * 9 + seed) * (0.4 + t) + 0.05 * np.sin(t * 40 + A * 2)
        d = -droop * t ** 3 * np.clip(-np.sin(A), 0, 1)
        R.append([p + u * r * f[j] * math.cos(A[j]) + w * (r * f[j] * math.sin(A[j]) + d[j]) for j in range(60)])
    o = loft(R, cloth); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.035
    tube(R[-1] + [R[-1][0]], 0.028, trim, 8)
    ball(P[-4], 0.2, mat("void", "#0a0304", "#050102", rough=1.0, bump=0), seg=20)
    return T

def feather(at, ang, L, w, cols, m, y=0.0, bend=0.3, tip=0.5, cup=0.10, seed=0, lift=0.0):
    """One feather in the x/z plane from at, pointing along ang; cols: list of (t, rgb hex, glow)."""
    r = np.random.default_rng(seed); n = 22; ca, sa = math.cos(ang), math.sin(ang)
    ts = np.linspace(0, 1, n); V = []; C = []
    xs = [c[0] for c in cols]; cc = np.array([list(lin(c[1])[:3]) + [c[2]] for c in cols])
    U = (-1, -0.72, -0.35, -0.06, 0.0, 0.06, 0.35, 0.72, 1)
    for t in ts:
        ww = w * min(1, (t + 0.04) * 5) ** 0.6 * (1 - max(0, (t - tip) / (1 - tip)) ** 2.2) ** 0.7 + 0.002
        off = bend * L * t * t
        px, pz = at[0] + ca * L * t - sa * off, at[1] + sa * L * t + ca * off
        ta = ang + math.atan(2 * bend * t); nx, nz = -math.sin(ta), math.cos(ta)
        c = [np.interp(t, xs, cc[:, k]) for k in range(4)]
        for u in U:
            q = ww * u * (1 + 0.06 * math.sin(t * 60 + u * 3 + seed)); back = -abs(u) * 0.12 * L * 0.4
            V.append((px + nx * q + ca * back * 0.6, y - cup * w * (1 - u * u) - lift * t - (0.02 if u == 0 else 0), pz + nz * q + sa * back * 0.6))
            k = 0.72 if abs(u) == 0.72 else (1.35 if u == 0 else (0.88 if abs(u) == 0.35 else 1.08))
            C.append([c[0] * k, c[1] * k, c[2] * k, c[3]])
    m_ = len(U); F = [(i * m_ + j, i * m_ + j + 1, (i + 1) * m_ + j + 1, (i + 1) * m_ + j) for i in range(n - 1) for j in range(m_ - 1)]
    return obj("feather", V, F, m, True, C)

def wing(sh, el, wr, side, m, cols, covert, L=2.2, y=0.0, a0=1.25, a1=-0.5, n1=10, n2=9, w=0.2, seed=1):
    """A raised wing: long flight feathers fan from wrist and arm, two rows of coverts lie over them."""
    r = np.random.default_rng(seed); sh, el, wr = (np.array(q, float) for q in (sh, el, wr)); S = lambda p: (side * p[0], p[1])
    A = lambda a: a if side > 0 else pi - a
    N = n1 + n2
    for i in range(N):
        t = i / (N - 1)                       # 0 outermost
        p = wr + (el - wr) * max(0, (i - n1 * 0.55) / (n1 * 0.45)) if i < n1 else el + (sh - el) * (i - n1) / n2
        a = a0 + (a1 - a0) * t ** 0.85; l = L * np.interp(t, [0, 0.15, 0.5, 1], [0.86, 1.0, 0.82, 0.55]) * r.uniform(0.95, 1.05)
        feather(S(p), A(a), l, w * np.interp(t, [0, 1], [0.95, 1.15]), cols, m, y=y + 0.018 * i, bend=-0.13 * side, seed=i + seed, lift=0.25 * (1 - t))
    for row, (k, dy, wd) in enumerate(((0.52, -0.09, 0.8), (0.30, -0.17, 0.62), (0.17, -0.24, 0.5))):
        M = N + row * 4
        for i in range(M):
            t = i / (M - 1); q = t * 1.9
            p = wr + (el - wr) * min(1, q) if q < 1 else el + (sh - el) * (q - 1)
            a = a0 + (a1 - a0) * t ** 0.85
            feather(S(p), A(a), L * k * np.interp(t, [0, 0.2, 1], [0.8, 1, 0.75]), w * wd, covert, m, y=y + dy + 0.01 * i, bend=-0.12 * side, seed=i * 3 + row, lift=0.06)
    tube([(side * p[0], y - 0.2, p[1]) for p in spline([sh, el, wr, wr + (wr - el) * 0.12], 24)], [0.16, 0.13, 0.10, 0.03], m2col(m, covert), 14)

def m2col(m, cols):
    k = "arm" + cols[0][1]
    return mat(k, cols[0][1], cols[-1][1], rough=0.6, scale=5, bump=0.4, emit=cols[-1][1], emitk=cols[-1][2] * 0.4)

def foliage(centers, n, size, cols, m, seed=1, flat=0.75, light_=(-0.4, -0.5, 0.75)):
    """Clumps of leaves as one mesh. centers: (x, y, z, r). Tones run from dark inside to bright towards the light."""
    r = np.random.default_rng(seed); V = []; F = []; C = []
    cc = np.array([lin(c)[:3] for c in cols]); l = np.array(light_) / np.linalg.norm(light_)
    for x, y, z, R in centers:
        for _ in range(int(n * R * R)):
            d = r.normal(size=3); d /= np.linalg.norm(d); q = np.array((x, y, z)) + d * R * np.array((1, 1, flat)) * r.uniform(0.7, 1.06)
            a = r.normal(size=3) + d * 0.8; a /= np.linalg.norm(a); b = np.cross(a, d + r.normal(size=3) * 0.4); b /= np.linalg.norm(b) + 1e-6
            s = size * r.uniform(0.6, 1.3); k = len(V)
            V += [q - a * s, q + b * s * 0.45, q + a * s, q - b * s * 0.45]; F.append((k, k + 1, k + 2, k + 3))
            t = np.clip(0.5 + 0.5 * np.dot(d, l) + r.uniform(-0.2, 0.2), 0, 1) * (len(cols) - 1); i = min(int(t), len(cols) - 2)
            c = cc[i] * (1 - t + i) + cc[i + 1] * (t - i); C += [[*c, 1]] * 4
    return obj("foliage", V, F, m, False, C)

# ---------------------------------------------------------------- Suns

def war_drummer():
    camera((0, -9.8, 1.0), (0, 0, 1.12), 57)
    world(0, 0.8)
    red = mat("redplate", "#c8201a", "#6e0c0c", rough=0.34, metal=0.65, scale=4, bump=0.2, edge="#ff9a5a", dirt=0.9)
    lac = mat("lacquer", "#a3161a", "#4a070b", rough=0.3, scale=3, bump=0.15, coat=0.6, edge="#e0583a")
    skin = mat("drumskin", "#f3dcaa", "#c99e62", rough=0.6, scale=2.5, bump=0.15, dirt=0.7)
    paint = mat("drumsun", "#c22a12", "#8a1408", rough=0.7, scale=6, bump=0.2)
    leather = mat("leather", "#4a2616", "#1f0d08", rough=0.6, scale=6, bump=0.4, edge="#a06a40")
    # The drum faces us, tipped up a little.
    def drum():
        lathe([(0.0, 0.62), (1.0, 0.62), (1.34, 0.6), (1.40, 0.55)], skin, 96)
        lathe([(1.38, 0.64), (1.47, 0.66), (1.52, 0.58), (1.52, 0.42), (1.47, 0.36), (1.4, 0.36)], gold(), 96)
        lathe([(1.40, 0.40), (1.58, 0.1), (1.62, -0.2), (1.55, -0.6), (1.4, -0.9)], lac, 96)
        for i in range(24):
            a = i * 2 * pi / 24
            ball((1.525 * math.cos(a), 1.525 * math.sin(a), 0.5), 0.05, darkgold(), seg=12)
        st = plate(star_shape(12, 0.92, 0.6), 0.02, paint); st.rotation_euler = (pi / 2, 0, 0); st.location = (0, 0, 0.625)
        lathe([(0.0, 0.645), (0.46, 0.645)], skin, 64)
        lathe([(0.0, 0.655), (0.36, 0.655)], paint, 64)
        lathe([(1.08, 0.632), (1.16, 0.632)], paint, 96)
    group(new_objects(drum), (0, -1.25, -0.55), (pi / 2 - 0.22, 0, 0))
    # The drummer behind it.
    cap((0, 0.2, 0.2), (0, 0.15, 1.55), 0.62, 0.72, red)
    for s in (-1, 1): tube(spline([(s * 0.12, -0.60, 0.9), (s * 0.42, -0.55, 1.35), (s * 0.60, -0.36, 1.9)], 16), 0.035, gold(), 8)
    gem_star(8, 0.27, 0.15, 0.07, gold(), at=(0, -0.62, 1.52))
    lathe([(0.0, 0.0), (0.25, 0.02), (0.36, 0.2), (0.3, 0.42)], leather).location = (0, 0.1, 1.95)
    head = []
    prof = [(0.0, 0.62), (0.12, 0.61), (0.27, 0.52), (0.36, 0.34), (0.385, 0.12), (0.37, -0.12), (0.33, -0.3)]
    h = lathe(prof, red, 48); h.location = (0, 0.0, 2.42); h.scale = (0.95, 1.08, 1.0)
    dark = mat("void", "#0a0304", "#050102", rough=1.0, bump=0)
    face = plate([(-0.27, 0.07), (0.27, 0.07), (0.23, -0.06), (0.07, -0.08), (0.05, -0.36), (-0.05, -0.36), (-0.07, -0.08), (-0.23, -0.06)], 0.1, dark, (0, -0.375, 2.47))
    for s in (-1, 1):
        ball((s * 0.135, -0.43, 2.475), (0.065, 0.03, 0.028), shine("eye", "#ffa21a", 2.2), rot=(0, s * -0.25, 0), seg=16)
        tube(spline([(s * 0.3, 0, 2.62), (s * 0.62, -0.02, 2.72), (s * 0.80, -0.05, 3.02), (s * 0.72, -0.08, 3.36)], 24), [0.13, 0.12, 0.08, 0.012], gold(), 16)
    tube(spline([(0, -0.42, 2.5), (0, -0.40, 2.8), (0, -0.2, 3.04), (0, 0.15, 3.1), (0, 0.4, 2.9)], 24), [0.03, 0.05, 0.05, 0.05, 0.03], gold(), 12)
    lathe([(0.36, -0.1), (0.40, -0.08), (0.40, 0.0), (0.37, 0.02)], gold(), 48).location = (0, 0, 2.58)
    ends = []
    for s in (-1, 1):
        for k in range(3):
            r = 0.52 - k * 0.05
            o = lathe([(0.02, r), (r * 0.55, r * 0.86), (r * 0.9, r * 0.45), (r, 0.0), (r * 1.03, -0.06)], red, 40)
            o.location = (s * (0.88 + k * 0.09), 0.0, 1.78 - k * 0.16); o.rotation_euler = (0, s * (0.55 + 0.2 * k), 0)
            g = lathe([(r * 1.0, -0.08), (r * 1.06, -0.06), (r * 1.06, 0.0), (r * 1.0, 0.02)], gold(), 40); g.location = o.location; g.rotation_euler = o.rotation_euler
        el = (s * 1.72, -0.35, 1.72); ha = (s * 1.42, -0.75, 2.62)
        cap((s * 1.0, 0, 1.7), el, 0.24, 0.2, leather)
        cap(el, ha, 0.24, 0.16, red)
        ball(el, 0.24, gold(), seg=24)
        d = (np.array(ha) - np.array(el)); d /= np.linalg.norm(d)
        cap(np.array(ha) - d * 0.12, np.array(ha) - d * 0.05, 0.215, 0.215, gold())
        ball(np.array(ha) + d * 0.14, (0.19, 0.2, 0.18), leather, seg=24)
        tip = np.array(ha) + np.array((-s * 0.62, -0.55, 0.62)); a = np.array(ha) + np.array((s * 0.28, 0.12, -0.14))
        tube([a, tip], 0.055, leather, 12)
        ball(tip, 0.22, mat("mallet", "#ff9a30", "#c03408", rough=0.9, scale=5, bump=0.8, emit="#ff5a10", emitk=0.9), seg=24)
        ends.append(project(tip))
        light(tip, (0, 0, 0), 60, "#ff7a20", 0.2, "POINT")
    light((-5, -5, 6), (0, 0, 1), 700, "#ffe2b0", 2.5)
    light((4, 3.5, 3), (0, 0, 1.2), 900, "#ff7a1c", 1.5); light((-4, 3.5, 2.5), (0, 0, 1.2), 700, "#ffb040", 1.5)
    sub = shoot(1.0)
    img = backdrop(6, [(0.52, 0.55, 0.36, 0.62)], soft=5, dim=0.9)
    img = screen(img, glow(0.5, 0.34, 0.5, "#ff9a30", 0.75) + rays(0.5, 0.34, "#ffc060", 0.5, 22, 4, near=0.1))
    img = screen(img, flames(0.12, 0.95, 0.4, 0.6, 3) * 0.8 + flames(0.9, 0.95, 0.4, 0.62, 8) * 0.8)
    cx, cy = project((0, -1.9, -0.45))
    for r, k in ((0.40, 0.45), (0.50, 0.32), (0.61, 0.2)):
        img = screen(img, tint(ring(cx, cy, r, 0.008) * k, "#ffd080"))
    img = over(img, sub)
    for i, (x, y) in enumerate(ends):
        img = screen(img, flames(x, y + 0.05, 0.17, 0.30, 21 + i, tongues=2, detail=1.5) + flames(x, y + 0.05, 0.12, 0.2, 31 + i, tongues=1, detail=1.8) + glow(x, y, 0.14, "#ff8a2a", 0.7))
    img = screen(img, flames(0.5, 1.06, 1.1, 0.2, 14, tongues=9) * 0.8)
    img = screen(img, sparks(70, (0, 0, 1, 1), "#ffc060", (1.5, 6), 1.0, 3, 2.0))
    finish(img, 40, OUT)

def phoenix():
    camera((0, -11, 0.9), (0, 0, 1.0), 60)
    world(3, 0.8)
    m = painted("fireplume", rough=0.5, emitk=1.0)
    fl = [(0, "#5a0a06", 0.1), (0.3, "#b81e08", 0.35), (0.6, "#f0600c", 0.9), (0.85, "#ffb428", 1.8), (1, "#ffe890", 2.6)]
    cv = [(0, "#6a0c08", 0.1), (0.5, "#d0300c", 0.3), (1, "#ffa024", 1.0)]
    for s in (-1, 1):
        wing((0.35, 0.75), (1.25, 1.15), (1.75, 2.0), s, m, fl, cv, L=2.05, y=0.25, a0=1.62, a1=-0.95, n1=11, n2=9, w=0.2, seed=3 + s)
    # Tail: long plumes with an eye of light.
    r = np.random.default_rng(2)
    for i in range(11):
        a = -pi / 2 + (i - 5) * 0.135
        feather((0.03 * (i - 5), -0.35), a, 2.3 - 0.07 * abs(i - 5) ** 1.5, 0.15, fl, m, y=0.3 + 0.02 * abs(i - 5), bend=0.03 * (i - 5), seed=i, tip=0.7)
    for s in (-1, 1):                         # two long streamers
        for k, L in ((0, 1.0), (1, 0.7)):
            P = spline([(s * 0.1, 0.35, -0.4), (s * (0.75 + 0.35 * k), 0.4, -1.1), (s * (1.35 + 0.5 * k), 0.4, -1.15 + 0.35 * k), (s * (1.75 + 0.35 * k), 0.4, -0.75 + 0.4 * k)], 26)
            tube(P, [0.05, 0.05, 0.035, 0.02], shine("streamer", "#ff8a1c", 1.6), 8); d = P[-1] - P[-4]
            feather((P[-1][0], P[-1][2]), math.atan2(d[2], d[0]), 0.5, 0.15, fl, m, y=0.38, tip=0.55, bend=0.2 * s)
    join([tube(spline([(0, 0.05, -0.35), (0, 0, 0.05), (0, -0.05, 0.5), (0, -0.05, 0.95), (0.05, -0.1, 1.45), (0.13, -0.18, 1.85), (0.04, -0.3, 2.22)], 36), [0.08, 0.30, 0.52, 0.60, 0.36, 0.24, 0.22], None, 28), ball((-0.05, -0.36, 2.34), (0.31, 0.34, 0.29))], 0.03, 3,
                mat("fbody", "#d8400c", "#7a1006", rough=0.6, scale=5, bump=0.3, emit="#ff5a10", emitk=0.25))
    for row in range(15):                     # breast and neck feathers, upper rows over lower ones
        z = -0.25 + row * 0.145; rad = np.interp(z, [-0.3, 0.05, 0.5, 0.95, 1.4, 1.8], [0.10, 0.31, 0.53, 0.60, 0.38, 0.25]); k = 3 + int(rad * 9)
        cxx = np.interp(z, [1.0, 1.45, 1.85], [0, 0.05, 0.13])
        for i in range(k):
            u = (i + 0.5 * (row % 2) - (k - 1) / 2) / (k / 2) * 1.15; x = math.sin(u) * rad
            feather((cxx + x, z + 0.12), -pi / 2 + u * 0.35, 0.22 + rad * 0.42, 0.05 + rad * 0.13, [(0, "#7a1006", 0.05), (0.5, "#e04a0a", 0.3), (1, "#ffc844", 1.2)], m, y=-math.cos(u) * rad * 0.95 - 0.09 - 0.012 * row, bend=0.05 * u, seed=row * 9 + i)
    b = gold()
    tube(spline([(-0.12, -0.60, 2.40), (-0.32, -0.76, 2.38), (-0.46, -0.84, 2.20)], 14), [0.14, 0.10, 0.008], b, 14)
    tube(spline([(-0.12, -0.58, 2.27), (-0.28, -0.70, 2.20)], 8), [0.09, 0.01], b, 12)
    for s in (-1, 1): ball((-0.10 + s * 0.16, -0.635, 2.43), 0.055, shine("eye", "#fff0a0", 4), seg=14)
    for i in range(7):                        # crest
        feather((0.03, 2.52), pi / 2 - 0.75 + i * 0.18, 0.85 - 0.06 * abs(i - 3), 0.075, fl, m, y=-0.28 + 0.03 * i, bend=-0.25, seed=i)
    light((-4, -6, 5), (0, 0, 1), 500, "#ffe0a0", 2.0); light((0, -3, -3), (0, 0, 1), 250, "#ff7a20", 2.0)
    light((0, 4, 1), (0, 0, 1), 900, "#ff9a30", 2.0)
    sub = shoot(0.95, ink=0.7, inkcol="#2a0402")
    img = backdrop(3, [(0.45, 0.55, 0.42, 0.42), (0.8, 0.2, 0.4, 0.4)], soft=8, dim=0.5)
    img = over(img, np.concatenate([tint(haze(None, 0.55, 2.5, 4), "#1c0604"), haze(None, 0.55, 2.5, 4)[..., None]], -1))
    img = screen(img, glow(0.5, 0.42, 0.5, "#e8500c", 0.5) + glow(0.5, 0.36, 0.2, "#ffc050", 0.55) + rays(0.5, 0.42, "#ffb040", 0.35, 26, 7))
    for x, y, w, h, i in ((0.12, 0.42, 0.24, 0.42, 1), (0.88, 0.42, 0.24, 0.42, 2), (0.27, 0.36, 0.2, 0.34, 3), (0.73, 0.36, 0.2, 0.34, 4)):
        img = screen(img, flames(x, y, w, h, 40 + i, tongues=3, detail=1.4) * 0.6)
    img = screen(img, flames(0.5, 1.03, 1.2, 0.40, 5, tongues=9) * 0.6)
    img = over(img, sub)
    img = screen(img, flames(0.5, 1.06, 0.8, 0.3, 15, tongues=7) * 0.8 + sparks(110, (0, 0, 1, 1), "#ffc860", (1.5, 6), 1.0, 3, 2.5))
    finish(img, 41, OUT)

def ember_priest():
    camera((0, -9, 0.9), (0, 0, 0.95), 72)
    world(7, 0.9)
    cl = mat("priestcloth", "#a8180f", "#4a0708", rough=0.75, scale=3, bump=0.25, edge="#ff7a3a", edgek=0.4, dirt=0.9)
    hooded(cl, gold(), eye="#ff9a1a", eyek=2.4, hem=-2.4, wide=1.4, seed=4)
    # A sun of gold behind the head.
    def halo():
        plate([(0.98 * math.cos(a), 0.98 * math.sin(a)) for a in np.linspace(0, 2 * pi, 64, endpoint=False)], 0.06, mat("disc", "#d86a1a", "#7a2008", rough=0.4, metal=0.8, scale=4, bump=0.3))
        for R in (0.98, 0.74): tube([(R * math.cos(a), -0.05, R * math.sin(a)) for a in np.linspace(0, 2 * pi, 80)], 0.045, gold(), 10)
        for i in range(16):
            a = i * 2 * pi / 16; L = 0.52 if i % 2 == 0 else 0.3
            o = gem_star(2, L, 0.09, 0.06, gold()); o.location = (1.12 * math.cos(a), 0, 1.12 * math.sin(a)); o.rotation_euler = (0, pi / 2 - a, 0)
    group(new_objects(halo), (0, 0.55, 1.85))
    # A gold mask in the shade of the hood.
    glove = mat("glove", "#5a2a18", "#200c08", rough=0.6, scale=6, bump=0.4, edge="#c87a40")
    for s in (-1, 1):
        sleeve(cl, gold(), (s * 0.72, 0, 0.95), (s * 1.05, -0.55, 0.1), (s * 0.62, -1.15, 0.22), flare=0.36, droop=0.75, seed=s + 2)
        h = hand(glove, curl=0.28, scale=0.95, thumb=-s); h.location = (s * 0.40, -1.38, 0.34); h.rotation_euler = (0.55, -s * 0.62, 0)
    gem_star(8, 0.30, 0.17, 0.08, gold(), at=(0, -0.80, 1.02), rot=(-0.35, 0, 0)); ball((0, -0.90, 1.02), 0.085, mat("ruby", "#ff3a1a", "#a00808", rough=0.1, coat=1, emit="#ff2a08", emitk=1.2), seg=16)
    # The bowl of embers between the hands.
    bowl = lathe([(0.0, -0.30), (0.2, -0.29), (0.36, -0.18), (0.45, 0.0), (0.47, 0.1), (0.42, 0.1), (0.36, 0.0), (0.0, -0.06)], darkgold(), 64); bowl.location = (0, -1.5, 0.45)
    o = ball((0, -1.5, 0.52), (0.38, 0.38, 0.13), mat("coal", "#2a0e08", "#0a0404", rough=0.9, scale=6, bump=1.0, cracks=1.0, crack_emit="#ff6a10", crack_scale=5, crack_w=0.12, emitk=14))
    fx, fy = project((0, -1.5, 0.55))
    light((0, -2.0, 1.15), (0, 0, 0), 110, "#ff8a2a", 0.25, "POINT")
    light((-4, -6, 5), (0, 0, 1), 330, "#ffd8b0", 2.0)
    light((3.5, 3.5, 3), (0, 0, 1), 800, "#ff6a18", 1.5); light((-3.5, 3.5, 3), (0, 0, 1), 700, "#ff8a28", 1.5)
    # Horned stole down the front.
    sub = shoot(1.0)
    img = backdrop(8, [(0.5, 0.45, 0.24, 0.62)], soft=7, dim=0.6)
    img = screen(img, glow(0.5, 0.3, 0.5, "#ff6a1a", 0.75) + rays(0.5, 0.28, "#ffb050", 0.6, 30, 4))
    img = screen(img, flames(0.1, 1.0, 0.45, 0.7, 6) * 0.7 + flames(0.92, 1.0, 0.45, 0.66, 7) * 0.7)
    img = over(img, sub)
    img = screen(img, flames(fx, fy + 0.01, 0.19, 0.36, 25, tongues=1, detail=1.3) + flames(fx - 0.03, fy + 0.012, 0.14, 0.2, 27, tongues=1, detail=1.6) + flames(fx + 0.035, fy + 0.012, 0.14, 0.23, 28, tongues=1, detail=1.6) + glow(fx, fy - 0.06, 0.24, "#ff9a30", 0.65))
    img = screen(img, sparks(80, (0, 0, 1, 1), "#ffb850", (1.5, 6), 1.0, 6, 2.0))
    finish(img, 42, OUT)

def sword(blade, hilt, L=3.5, w=0.3, gem=None):
    """Point up, the hand at the origin."""
    n = 30; R = []
    for i in range(n):
        t = i / (n - 1); z = 0.32 + t * L
        k = w * (1 - 0.25 * t) if t < 0.86 else w * (1 - 0.25 * t) * (1 - (t - 0.86) / 0.14) ** 0.8 + 0.002
        d = 0.06 * k / w
        R.append([(-k, 0, z), (-k * 0.3, -d, z), (-k * 0.12, -d * 0.4, z), (k * 0.12, -d * 0.4, z), (k * 0.3, -d, z), (k, 0, z), (k * 0.3, d, z), (-k * 0.3, d, z)])
    loft(R, blade, smooth_=False)
    for s in (-1, 1):
        tube(spline([(0, 0, 0.28), (s * 0.35, 0, 0.27), (s * 0.62, 0, 0.36), (s * 0.78, 0, 0.55)], 20), [0.11, 0.085, 0.075, 0.03], hilt, 14)
        ball((s * 0.78, 0, 0.55), 0.07, hilt, seg=16)
    ball((0, 0, 0.3), (0.19, 0.14, 0.17), hilt, seg=24)
    if gem: ball((0, -0.13, 0.3), (0.085, 0.05, 0.085), gem, seg=20)
    grip = mat("grip", "#4a2215", "#1a0a07", rough=0.6, scale=8, bump=0.4)
    tube([(0, 0, z) for z in np.linspace(-0.52, 0.2, 16)], [0.075 + 0.014 * (i % 2) for i in range(16)], grip, 16)
    ball((0, 0, -0.62), 0.13, hilt, seg=24)

def trial_by_fire():
    camera((0, -10, 0.0), (0, 0, 0.05), 74)
    world(3, 1.1)
    a = mat("burnsteel", "#ffd9a0", "#e08a40", rough=0.22, metal=1.0, scale=5, bump=0.12, edge="#fff4d0", edgek=0.9, emit="#ff7a18", emitk=0.55)
    b = mat("coldsteel", "#7d8698", "#2e3340", rough=0.24, metal=1.0, scale=5, bump=0.2, edge="#f0f4ff", edgek=0.8)
    blackh = mat("blackhilt", "#5b5560", "#201c24", rough=0.35, metal=1.0, scale=4, bump=0.25, edge="#d0c4c0")
    ruby = mat("ruby", "#ff3a1a", "#a00808", rough=0.1, coat=1, emit="#ff2a08", emitk=1.2)
    A = group(new_objects(lambda: sword(a, gold(), gem=ruby)), (1.25, -0.12, -1.5), (0, -0.62, 0), 1.0)
    B = group(new_objects(lambda: sword(b, blackh, w=0.33, gem=ruby)), (-1.25, 0.1, -1.5), (0, 0.62, 0), 1.0)
    light((-5, -5, 5), (0, 0, 0), 600, "#fff0d8", 2.0)
    light((0, -1.2, 0.35), (0, 0, 0), 90, "#ffae40", 0.2, "POINT")
    light((4, 3, 0), (0, 0, 0), 700, "#ff6a18", 1.5); light((-4, 3, -1), (0, 0, 0), 700, "#ff4a10", 1.5); light((0, -3, -4), (0, 0, 0), 300, "#ff7a20", 2)
    sub = shoot(1.05)
    x0, y0 = project((0, 0, 0.27))
    img = backdrop(3, [(0.48, 0.55, 0.42, 0.42), (0.8, 0.2, 0.4, 0.4)], soft=8, dim=0.42)
    img = screen(img, haze(None, 0.5, 2.5, 4)[..., None] * hexc("#5a1c0c"))
    img = screen(img, glow(x0, y0, 0.42, "#e8500c", 0.6) + rays(x0, y0, "#ffa040", 0.45, 30, 5))
    img = screen(img, flames(0.5, 1.02, 1.25, 0.72, 2, tongues=9) * 0.55)
    img = over(img, sub)
    # The burning blade and the clash.
    tip = project((1.25 - math.sin(0.62) * 3.9, 0, -1.5 + math.cos(0.62) * 3.9)); hilt_ = project((1.25 - math.sin(0.62) * 0.6, 0, -1.5 + math.cos(0.62) * 0.6))
    for i in range(9):
        t = i / 8; px = hilt_[0] + (tip[0] - hilt_[0]) * t; py = hilt_[1] + (tip[1] - hilt_[1]) * t
        img = screen(img, flames(px, py + 0.02, 0.10, 0.17 + 0.06 * math.sin(i * 2.1), 30 + i, tongues=2, detail=2.0, k=0.9) * 0.75)
    img = screen(img, glow(x0, y0, 0.10, "#fff2c8", 1.0) + glow(x0, y0, 0.24, "#ffb040", 0.7) + rays(x0, y0, "#fff0c0", 1.0, 40, 9, reach=0.35))
    img = screen(img, sparks(60, (x0 - .3, y0 - .3, x0 + .3, y0 + .3), "#fff0b0", (1.5, 4), 1.0, 5, 7, around=(x0, y0)))
    img = screen(img, flames(0.5, 1.05, 1.2, 0.22, 17, tongues=10) * 0.7 + sparks(60, (0, 0, 1, 1), "#ffb050", (1.5, 5), 1.0, 8, 2))
    finish(img, 43, OUT)

# ---------------------------------------------------------------- Tides

def riptide():
    camera((0.0, -10, 1.7), (-0.25, 0, 0.62), 57)
    world(17, 1.2)
    prof = spline([(7, -1.1), (4.6, -0.85), (3.0, -0.1), (1.9, 1.3), (0.9, 2.45), (-0.35, 2.95), (-1.5, 2.65), (-2.15, 1.85), (-2.2, 1.15), (-1.95, 1.65), (-1.2, 2.15), (-0.35, 1.9), (0.3, 1.0), (0.35, 0.0), (-0.3, -0.75), (-1.6, -1.15), (-4, -1.25), (-8, -1.25)], 260)
    ts = np.linspace(0, 1, 260); lip = int(np.argmin(np.abs(ts - 8 / 17)))
    Y = np.linspace(-2.6, 9, 150); V = []; C = []
    deep, mid, teal, foam = (np.array(lin(c)[:3]) for c in ("#06193c", "#0f4a86", "#2fb4d8", "#eefcff"))
    rn = np.random.default_rng(3)
    for j, y in enumerate(Y):
        amp = 1 - 0.55 * smooth(1.0, 9, y) - 0.10 * smooth(-0.8, -2.6, y); sh = -0.28 * (y - 0) + 0.25 * math.sin(y * 1.3)
        for i, (x, z) in enumerate(prof):
            t = ts[i]; d = abs(i - lip)
            n = mnoise.fractal(Vector((x * 0.9, y * 0.9, z * 0.9)), 1.0, 2.0, 4)
            st = mnoise.noise(Vector((t * 7.0 + 0.4 * n, y * 5.5, 1.7))) + 0.5 * mnoise.noise(Vector((t * 16, y * 13, 5)))
            fing = 0.22 * mnoise.noise(Vector((y * 3.2, 2, 0))) + 0.12 * mnoise.noise(Vector((y * 9, 7, 0)))
            k = math.exp(-(d / 9) ** 2)
            xx = x + n * 0.13 - k * 0.3 * fing; zz = z + 1.2 + n * 0.13 - k * 1.3 * abs(fing)
            zz = zz * amp - 1.2; xx = xx + sh
            V.append((xx, y, zz))
            h = np.clip((z + 1.2) / 4.0, 0, 1); inner = t > ts[lip]
            c = deep * (1 - h) + mid * h if not inner else (deep * (1 - smooth(0, 0.35, h)) + teal * smooth(0, 0.35, h) * (1 - 0.35 * h))
            f = smooth(0.12, 0.42, st) * (0.9 if inner else 0.55) * smooth(0.02, 0.3, h) + smooth(16, 5, d + 10 * abs(st)) + 0.6 * smooth(0.25, 0.5, n) * smooth(0.1, 0.0, h)
            f = min(1.0, max(0.0, float(f)))
            c = c * (1 - f) + foam * f
            C.append([*c, (0.22 if inner else 0.05) * smooth(0.1, 0.7, h) + 0.25 * f])
    n = len(prof); F = [(j * n + i, j * n + i + 1, (j + 1) * n + i + 1, (j + 1) * n + i) for j in range(len(Y) - 1) for i in range(n - 1)]
    o = obj("wave", V, F, painted("water", rough=0.16, emitk=1.0, coat=0.6), True, C)
    # Foam: balls of spray along the lip, thrown forward.
    fm = mat("foam", "#f4fdff", "#a8dcf0", rough=0.9, scale=5, bump=0.6, emit="#9fe0ff", emitk=0.45, dirt=0)
    # A longship, already lost.
    def ship():
        hull = mat("hull", "#5a3c2a", "#1c120e", rough=0.8, scale=4, bump=0.5, stretch=(1, 4, 6), edge="#a8c8e0"); R = []
        for t in np.linspace(0, 1, 24):
            x = -1.2 + 2.4 * t; w = 0.34 * math.sin(pi * t) ** 0.6 + 0.01; k = 0.75 * abs(2 * t - 1) ** 3.2
            R.append([(x, w * math.sin(a), k - 0.36 * math.cos(a) * (0.4 + 0.6 * math.sin(pi * t))) for a in np.linspace(-1.45, 1.45, 14)])
        o = loft(R, hull, closed=False); o.modifiers.new("t", "SOLIDIFY").thickness = 0.06
        tube([(0, 0, -0.2), (0.05, 0, 1.75)], 0.045, hull, 8); tube([(-0.62, 0, 1.55), (0.66, 0, 1.62)], 0.035, hull, 8)
        sail = mat("sail", "#d8443a", "#7a1c20", rough=0.8, scale=3, bump=0.3, emit="#a02a20", emitk=0.15)
        S = [[(-0.6 + 1.22 * u + 0.05 * v, -0.10 - 0.28 * math.sin(pi * u) * math.sin(pi * v), 1.55 - 1.05 * v) for u in np.linspace(0, 1, 12)] for v in np.linspace(0, 1, 10)]
        loft(S, sail, closed=False)
        for s in (-1, 1): tube(spline([(s * 1.18, 0, 0.7), (s * 1.3, 0, 1.0), (s * 1.2, 0, 1.2), (s * 1.05, 0, 1.12)], 14), [0.06, 0.05, 0.04, 0.015], hull, 8)
    group(new_objects(ship), (-0.42, -2.85, -0.55), (0.05, -0.22, 0.3), 0.50)
    base = obj("foamball", *(lambda q: ([v.co[:] for v in q.data.vertices], [tuple(p.vertices) for p in q.data.polygons]))(ball((0, 0, 0), 1, seg=12)), fm)
    A = np.array(V).reshape(len(Y), n, 3); vv = []; ff = []; bv = verts(base); bf = [tuple(p.vertices) for p in base.data.polygons]
    for q in range(5200):
        j = int(rn.integers(0, 125)); i = int(np.clip(lip + rn.normal(-4, 9), 0, n - 1)); p = A[j, i]
        far = rn.exponential(0.16); s = rn.uniform(0.012, 0.055) * math.exp(-far * 1.2)
        p = p + np.array((-far * rn.uniform(0.2, 1.4), rn.normal(0, 0.05), rn.normal(0.02, 0.10) - far * rn.uniform(-0.6, 0.7)))
        k = len(vv); vv += [tuple(p + b * s) for b in bv]; ff += [tuple(a + k for a in f_) for f_ in bf]
    spray = obj("spray", vv, ff, fm); bpy.data.objects.remove(base)
    light((-5, -5, 7), (0, 0, 1), 1000, "#e8f6ff", 2.0)
    light((-1.0, 3.5, 0.8), (0, 1, 1), 350, "#40d8ff", 1.0); light((5, 5, 5), (0, 0, 1), 1200, "#7ab8ff", 2)
    sub = shoot(1.05, ink=0.45, inkcol="#04122c", hide=[spray]); foam = shoot(1.0, ink=0, only=[spray])
    img = backdrop(17, [(0.5, 0.4, 0.4, 0.42)], soft=4, dim=0.9)
    img = screen(img, glow(0.36, 0.34, 0.45, "#3a9aff", 0.6) + glow(0.36, 0.34, 0.2, "#c8f0ff", 0.5) + rays(0.36, 0.34, "#90d0ff", 0.4, 24, 3))
    x, y = grid(); hor = project((0, 40, -1.2))[1]
    bx, by = project((0.0, 0, 0.35))              # the low moon seen through the barrel
    img = mix(img, "#06183a", ell(bx, by, 0.24, 0.26, 0.6))
    img = screen(img, glow(bx, by, 0.17, "#58c8ff", 0.9) + glow(bx, by, 0.07, "#f4fdff", 1.0) + rays(bx, by, "#a8e8ff", 0.7, 20, 7, reach=0.3))
    img = mix(img, "#0c3a70", smooth(hor - 0.004, hor + 0.004, y) * ell(bx, hor + 0.1, 0.24, 0.2, 0.6))
    img = screen(img, tint(smooth(0.5, 0.75, value_noise(x * 14, y * 110, 6)) * smooth(hor, hor + 0.01, y) * smooth(0.09, 0.0, np.abs(x - bx)), "#c8f4ff"))
    img = over(over(img, sub), foam)
    img = screen(img, tint(haze(None, 0.6, 7, 28, 0.4, 0.8, 1.0, ell(0.22, 0.42, 0.24, 0.3)), "#cfefff"))
    img = screen(img, np.repeat(haze(None, 0.5, 4, 8, 0.45, 0.85, 1.0, smooth(0.72, 1.0, grid()[1]))[..., None], 3, 2) * hexc("#c8ecff"))
    img = screen(img, sparks(150, (0, 0.05, 0.75, 0.8), "#eafaff", (1.5, 6), 0.9, 3, 1.5, angle=2.4))
    finish(img, 44, OUT, sat=1.15)

def mirror_shade():
    camera((0, -10, 1.2), (0, 0, 1.12), 78)
    world(12, 0.9)
    silver = mat("silver", "#c8dcf0", "#5a7898", rough=0.28, metal=1.0, scale=5, bump=0.25, edge="#ffffff", edgek=0.9, dirt=0.9)
    ice = mat("icegem", "#7fdcff", "#1a78c0", rough=0.1, coat=1, emit="#38b8ff", emitk=1.2)
    cx, cz, rx, rz = 0, 1.05, 1.12, 1.62
    glass = plate([(rx * math.cos(a), cz + rz * math.sin(a)) for a in np.linspace(0, 2 * pi, 96, endpoint=False)], 0.04, mat("glass", "#1b4a78", "#0a2140", rough=0.08, scale=1, bump=0.03, coat=1, dirt=0), (0, 0.12, 0))
    def frame():
        for R, w, y in ((1.0, 0.13, 0), (1.10, 0.075, -0.05), (0.915, 0.05, -0.08)):
            tube([(rx * R * math.cos(a), y, cz + (rz * R + (R - 1) * 0.3) * math.sin(a)) for a in np.linspace(0, 2 * pi, 120)], w, silver, 14)
        for i in range(24):                    # leaf scrolls all round
            a = i * 2 * pi / 24 + pi / 24; p = (rx * 1.12 * math.cos(a), cz + rz * 1.10 * math.sin(a)); q = math.atan2(math.sin(a) / rz, math.cos(a) / rx)
            for s in (-1, 1):
                b = q + s * 0.5
                tube(spline([(p[0], -0.03, p[1]), (p[0] + 0.16 * math.cos(b), -0.06, p[1] + 0.16 * math.sin(b)), (p[0] + 0.26 * math.cos(q + s * 1.0), -0.05, p[1] + 0.26 * math.sin(q + s * 1.0)), (p[0] + 0.2 * math.cos(q + s * 1.5), -0.03, p[1] + 0.2 * math.sin(q + s * 1.5))], 14), [0.055, 0.05, 0.035, 0.015], silver, 8)
        # Crown of ice and the feet.
        for i, (x, L) in enumerate(((0, 1.0), (-0.27, 0.72), (0.27, 0.72), (-0.52, 0.5), (0.52, 0.5))):
            o = gem_star(2, L * 0.62, 0.12, 0.1, ice, at=(x, -0.05, cz + rz * 1.1 + 0.16 - abs(x) * 0.35), rot=(0, x * 0.9, 0))
        ball((0, -0.16, cz + rz * 1.06), (0.17, 0.1, 0.17), ice, seg=24)
        for s in (-1, 1):
            tube(spline([(s * 0.75, 0, -0.35), (s * 1.0, -0.05, -0.75), (s * 1.35, -0.1, -0.95), (s * 1.5, -0.1, -0.8)], 20), [0.16, 0.14, 0.1, 0.05], silver, 14)
            ball((s * 1.24, -0.1, cz), (0.13, 0.1, 0.2), ice, seg=20)
    fr = new_objects(frame)
    # Claws come over the rim from inside.
    cla = mat("ghosthand", "#58b8d8", "#184868", rough=0.5, scale=5, bump=0.3, edge="#d8fbff", emit="#2aa0d0", emitk=0.35)
    hs = []
    for s in (-1, 1):
        h = hand(cla, curl=0.10, spread=0.24, scale=1.25, claw=0.7, thumb=-s); h.location = (s * 0.62, -0.12, 0.42 + 0.10 * s); h.rotation_euler = (-0.1, s * 0.22, 0); hs.append(h)
    fig = new_objects(lambda: hooded(mat("shadecloth", "#2f7f9c", "#0c2c48", rough=0.8, scale=3, bump=0.3, edge="#a8f0ff", edgek=0.6, emit="#0c5a88", emitk=0.25), silver, eye="#58f0ff", eyek=3, hem=-2.4, wide=1.3, seed=7))
    g = group(fig, (0, -0.0, -0.42), (0, 0, 0), 1.06)
    light((-4, -6, 5), (0, 0, 1), 600, "#e8f4ff", 2.0); light((0, -3, -1.5), (0, 0, 1), 130, "#38c8ff", 1.0)
    light((3.5, 3.5, 3), (0, 0, 1), 900, "#58b0ff", 1.5); light((-3.5, 3.5, 3), (0, 0, 1), 800, "#48e0ff", 1.5)
    a = shoot(1.0, only=[glass] + fr); c = shoot(1.0, only=hs); b = shoot(1.0, only=fig)
    mask = shoot(1.0, ink=0, only=[glass])[..., 3]
    front = shoot(1.0, only=fr)
    ex, ey = project((0, -0.3, 1.27))
    img = backdrop(14, soft=7, dim=0.62)
    img = screen(img, glow(0.5, 0.42, 0.5, "#2a90e0", 0.7) + rays(0.5, 0.42, "#80d0ff", 0.4, 26, 5))
    img = over(img, a)
    x, y = grid()
    # Behind the glass: cold light, mist and the shade.
    ins = np.broadcast_to(hexc("#061c38"), (fp.W, fp.W, 3)) + glow(0.5, 0.36, 0.34, "#2fb0e8", 0.95) + rays(0.5, 0.36, "#a0ecff", 0.4, 20, 2)
    ins = over(ins, b)
    ins = screen(ins, tint(haze(None, 0.8, 4, 11, 0.42, 0.8, 1.0, smooth(0.42, 0.8, y)), "#7fe4ff"))
    ins = screen(ins, tint(smooth(0.02, 0.0, np.abs((x + y * 0.55) - 0.64)) * 0.18 + smooth(0.05, 0.0, np.abs((x + y * 0.55) - 0.74)) * 0.10, "#d8f8ff"))
    ins = screen(over(ins, c), glow(0.5, 0.36, 0.3, "#2fb0e8", 0.12))
    img = img * (1 - mask[..., None]) + ins * mask[..., None]
    img = over(img, front)
    img = screen(img, glow(ex, ey, 0.15, "#4ae0ff", 0.4))
    img = screen(img, tint(haze(None, 0.75, 3, 21, 0.42, 0.8, 2.0, smooth(0.7, 1.0, y)), "#9fdcff") + sparks(90, (0, 0, 1, 1), "#e0f6ff", (1.5, 6), 0.9, 7, 0.5))
    finish(img, 45, OUT)

def thought_thief():
    camera((-0.5, -10, 0.6), (-0.5, 0, 0.62), 64)
    world(10, 1.0)
    m = painted("ravenplume", rough=0.38, emitk=1.0, coat=0.3)
    dk = [(0, "#0a0f22", 0.0), (0.5, "#1b2f5c", 0.0), (0.85, "#3f74b8", 0.02), (1, "#8fc8f0", 0.06)]
    cv = [(0, "#0c1228", 0.0), (0.6, "#22407a", 0.0), (1, "#6aa8e0", 0.04)]
    # The bird stands in profile, looking left, a stolen card in its beak.
    bodym = mat("ravenbody", "#1c2c54", "#080c1c", rough=0.45, scale=5, bump=0.4, edge="#5a90d0", edgek=0.5)
    join([tube(spline([(1.35, 0, -0.35), (0.7, 0, 0.05), (0.05, 0, 0.5), (-0.45, 0, 1.15), (-0.72, 0, 1.75)], 30), [0.22, 0.55, 0.68, 0.52, 0.34], None, 24), ball((-0.86, 0, 1.98), (0.44, 0.36, 0.38))], 0.035, 4, bodym)
    beak = mat("beak", "#4a5a78", "#141a2a", rough=0.25, scale=4, bump=0.15, coat=0.6, edge="#c0dcff")
    tube(spline([(-1.08, 0, 2.08), (-1.5, 0, 2.12), (-1.88, 0, 1.98), (-2.02, 0, 1.78)], 24), [0.21, 0.17, 0.10, 0.01], beak, 20)
    tube(spline([(-1.08, 0, 1.86), (-1.45, 0, 1.80), (-1.78, 0, 1.76)], 18), [0.14, 0.10, 0.012], beak, 16)
    ball((-1.02, -0.29, 2.10), 0.085, shine("eye", "#8ff0ff", 7), seg=20); ball((-1.035, -0.36, 2.10), 0.035, mat("pupil", "#02040a", rough=0.1, bump=0), seg=14)
    tube([(-1.02 + 0.115 * math.cos(a), -0.30, 2.10 + 0.105 * math.sin(a)) for a in np.linspace(0, 2 * pi, 30)], 0.028, bodym, 8)
    r = np.random.default_rng(4)
    for i in range(8):                         # tail
        feather((1.1, -0.15 - 0.03 * i), -0.42 - 0.05 * i, 1.7, 0.19, dk, m, y=0.1 - 0.05 * i, bend=0.02, seed=i, tip=0.75)
    for i in range(10):                        # flight feathers of the folded wing
        feather((0.10 + 0.05 * i, 0.72 - 0.085 * i), -0.60 + 0.012 * i, 2.35 - 0.12 * i, 0.19, dk, m, y=-0.42 - 0.022 * i, bend=0.05, seed=20 + i, tip=0.7)
    for row, (n, L, dy) in enumerate(((8, 1.05, -0.68), (8, 0.68, -0.76), (7, 0.48, -0.82))):
        for i in range(n):
            t = i / (n - 1); feather((-0.42 + 0.75 * t - 0.03 * row, 1.10 - 0.95 * t - 0.02 * row), -0.75 + 0.25 * t, L, 0.17 - 0.02 * row, cv, m, y=dy + 0.0 - 0.015 * i + 0.2 * abs(t - 0.4), bend=0.04, seed=40 + i + row * 9)
    for row in range(8):                       # throat hackles
        for i in range(5):
            t = row / 7; c = np.array((-0.86 + 0.42 * t, 1.78 - 0.9 * t)); feather((c[0] + (i - 2) * 0.15, c[1] + (i - 2) * 0.05), -1.95 + 0.35 * t + r.uniform(-0.1, 0.1), 0.42, 0.075, cv, m, y=-0.30 - 0.22 * t - 0.02 * (5 - abs(i - 2)) + 0.012 * row, bend=0.05, seed=80 + row * 5 + i)
    leg = mat("leg", "#2a3040", "#0c0e16", rough=0.5, scale=8, bump=0.6, edge="#7a90b0")
    for s, y in ((-1, -0.25), (1, 0.2)):
        x = 0.15 + 0.2 * s; tube(spline([(x + 0.1, y, 0.0), (x, y, -0.5), (x - 0.05, y, -0.98)], 14), [0.14, 0.065, 0.06], leg, 10)
        for a in (-0.5, 0, 0.5): tube(spline([(x - 0.05, y, -0.98), (x - 0.3, y - 0.05 + a * 0.35, -0.98), (x - 0.5, y + a * 0.6, -1.15)], 10), [0.055, 0.05, 0.012], leg, 8)
    # Perch: a snowy gargoyle ledge.
    st = mat("coldstone", "#6a7a94", "#28324a", rough=0.9, scale=2.5, bump=0.7, edge="#c8dcf4", cracks=0.6, crack_scale=1.0, crack_w=0.02)
    join([box((0.8, 0.1, -1.55), (6, 1.8, 0.9), bevel=0.1)], 0.06, 2, st, disp=0.25, dscale=0.6)
    snow = mat("snow", "#f0f8ff", "#a8c8e8", rough=0.9, scale=5, bump=0.4, sss=0.3)
    join([ball((x, -0.1 + r.uniform(-0.3, 0.3), -1.1), (r.uniform(0.35, 0.8), 0.7, r.uniform(0.07, 0.16)), seg=24) for x in np.linspace(-2.3, 3.4, 13)], 0.05, 3, snow, disp=0.08, dscale=0.3)
    # The card, with a mind's light on it.
    cg = new_objects(lambda: (box((0, 0, 0), (0.92, 0.05, 1.32), mat("cardrim", "#d8f0ff", "#6aa0d0", rough=0.3, metal=0.8, scale=5, bump=0.2, edge="#ffffff"), bevel=0.04),
        box((0, -0.03, 0), (0.78, 0.03, 1.18), mat("cardface", "#1e7fd0", "#0c3a80", rough=0.4, scale=2, bump=0.1, emit="#1c8cf0", emitk=0.9), bevel=0.02),
        *[tube(spline([(-0.31, -0.055, 0), (0, -0.055, q * 0.20), (0.31, -0.055, 0)], 24), [0.008, 0.028, 0.008], shine("cardeye", "#d8fbff", 3.0), 6) for q in (-1, 1)],
        ball((0, -0.05, 0), (0.11, 0.03, 0.11), shine("cardeye", "#d8fbff", 3.0), seg=20),
        *[tube([(0.30 * math.sin(q), -0.055, 0.30 * math.cos(q)), (0.42 * math.sin(q), -0.055, 0.42 * math.cos(q))], [0.02, 0.006], shine("cardeye", "#d8fbff", 3.0), 6) for q in (-0.6, 0, 0.6)]))
    g = group(cg, (-1.93, -0.22, 1.28), (0.05, 0.22, -0.12), 0.92)
    light((-2.0, -1.2, 1.3), (0, 0, 0), 45, "#50c8ff", 0.4, "POINT")
    light((-4, -6, 6), (0, 0, 1), 800, "#dcecff", 2.0); light((3, 3.5, 4), (0, 0, 1), 1500, "#5aa8ff", 1.5); light((-3.5, 3.5, 2), (0, 0, 1), 900, "#60e0ff", 1.5)
    sub = shoot(1.25)
    cx, cy = project((-1.93, -0.22, 1.28))
    img = backdrop(10, [(0.42, 0.5, 0.42, 0.55)], soft=8, dim=0.75, flip=True)
    # A cold moon behind.
    x, y = grid(); d = np.hypot(x - 0.60, y - 0.36)
    moon = smooth(0.305, 0.295, d) * (0.62 + 0.38 * fbm(x * 7, y * 7, 31))
    img = screen(img, tint(moon * 0.85, "#a8d4f8") + glow(0.60, 0.36, 0.55, "#3a80d0", 0.7))
    img = screen(img, tint(haze(None, 0.4, 3, 5), "#4a80b8"))
    img = over(img, sub)
    img = screen(img, glow(cx, cy, 0.20, "#58d0ff", 0.55))
    # Thoughts trail from the card.
    for i in range(4):
        t = np.linspace(0, 1, 90); px = cx - 0.02 + 0.05 * i + 0.10 * np.sin(t * 7 + i * 1.4) * (0.3 + t); py = cy - 0.02 - t * 0.55 + 0.03 * i
        img = screen(img, wisp(px, py, 0.012 * (1 - t) + 0.002, "#7fe8ff", 0.55 * (1 - t) ** 0.7))
    img = screen(img, sparks(110, (0, 0, 1, 1), "#e8f6ff", (1.5, 6), 0.9, 9, 0.6))
    finish(img, 46, OUT)

def ice_fisher():
    camera((-0.5, -10, 1.3), (-0.42, 0, 0.62), 66)
    world(14, 0.9)
    hide_ = mat("hide", "#5a4636", "#241a16", rough=0.8, scale=4, bump=0.5, edge="#b89a7a")
    cl = mat("fishcloth", "#2c5a94", "#0f2444", rough=0.75, scale=3, bump=0.3, edge="#8ac0f0", edgek=0.4)
    fr = hair_mat("whitefur", "#6a7a90", "#f4faff")
    # A hunched figure in furs, sitting side-on and looking down to the left.
    def fig():
        A = np.linspace(0, 2 * pi, 120, endpoint=False); R = []
        for t in np.linspace(0, 1, 40):
            z = 1.35 - 2.2 * t; b = np.interp(t, [0, 0.15, 0.5, 1], [0.3, 0.62, 0.95, 1.18]); x = np.interp(t, [0, 0.3, 1], [-0.32, 0.0, 0.05])
            f = 1 + 0.06 * np.sin(A * 9 + t * 2) * t + 0.03 * np.sin(A * 17) * t
            R.append(np.stack([x + b * f * np.cos(A), b * 0.85 * f * np.sin(A), np.full_like(A, z)], -1))
        o = loft(R, cl, caps=True)
        return o
    fig()
    def mantle():
        A = np.linspace(0, 2 * pi, 120, endpoint=False); R = []
        for t in np.linspace(0, 1, 24):
            z = 1.62 - 1.05 * t ** 1.3; b = 0.30 + 0.70 * math.sin(t * pi / 2); f = 1 + 0.05 * np.sin(A * 7 + 1) * t
            R.append(np.stack([-0.30 + 0.28 * t + b * f * np.cos(A), b * 0.92 * f * np.sin(A), np.full_like(A, z) - 0.06 * np.sin(A * 7)], -1))
        o = loft(R, hide_); recalc(o); return o
    fur(mantle(), fr, 5000, 0.30, 24, (0.02, 0, -0.12), 0.03, 0.012, 0.3)
    hd = group(new_objects(lambda: hooded(cl, hide_, eye="#6ae8ff", eyek=2.5, mantle=False, hem=0.9, wide=0.5, seed=3)), (-0.55, 0, 0.05), (0, 0, 0))
    hd.rotation_euler = (0.30, 0, -0.62); hd.location = (-0.50, 0.42, -0.06)
    U = np.linspace(0, 2 * pi, 60); tr = tube([(0.47 * math.cos(u) * (1 - 0.22 * max(0, math.sin(u)) ** 2), -0.50 - 0.16 * max(0, math.sin(u)) ** 2, 1.74 + (0.62 * 1.12 * abs(math.sin(u)) ** 1.25 if math.sin(u) > 0 else -0.6 * abs(math.sin(u)) ** 0.9)) for u in U], 0.07, hide_, 10)
    tr.parent = hd; recalc(tr); fur(tr, fr, 1500, 0.17, 24, (0, -0.02, 0), 0.03, 0.010, 0.2, lift=0.06)
    glove = mat("glove", "#6a4a32", "#2a1a12", rough=0.6, scale=6, bump=0.4, edge="#d0a878")
    sleeve(cl, hide_, (-0.25, -0.75, 0.75), (-0.75, -1.05, 0.15), (-1.35, -0.75, 0.32), flare=0.27, droop=0.12)
    hh = hand(glove, curl=0.75, scale=0.95, thumb=1); hh.location = (-1.52, -0.75, 0.38); hh.rotation_euler = (0, -1.3, -0.4)
    rod = mat("rod", "#a87a48", "#4a2c16", rough=0.6, scale=4, bump=0.3, edge="#f0d0a0")
    P = spline([(-0.85, -0.76, 0.02), (-1.55, -0.76, 0.46), (-2.05, -0.76, 1.12), (-2.32, -0.76, 1.75), (-2.40, -0.76, 1.88)], 40)
    tube(P, [0.085, 0.07, 0.05, 0.022], rod, 10)
    hole = (-2.42, -0.76)
    tube([(hole[0], hole[1], 1.88), (hole[0], hole[1], -0.92)], 0.016, shine("line", "#d8fbff", 3), 6)
    # The ice, its hole and the light under it.
    icem = mat("lakeice", "#a8d8f0", "#3a78a8", rough=0.18, scale=1.2, bump=0.12, coat=0.6, cracks=0.8, crack_emit="#5ad8ff", crack_scale=0.8, crack_w=0.02, emitk=1.2, dirt=0.2)
    box((0, 0, -1.02), (22, 20, 0.2), icem, bevel=0)
    w = plate([(0.58 * math.cos(a), 0.58 * math.sin(a)) for a in np.linspace(0, 2 * pi, 40, endpoint=False)], 0.02, shine("water", "#38c8f0", 2.4), (hole[0], hole[1], -0.90), (pi / 2, 0, 0))
    rr = np.random.default_rng(6); sn = mat("snow", "#f0f8ff", "#a8c8e8", rough=0.9, scale=5, bump=0.4, sss=0.3)
    for i in range(16):
        a = i * 2 * pi / 16; box((hole[0] + 0.66 * math.cos(a), hole[1] + 0.66 * math.sin(a), -0.86), (0.26, 0.24, rr.uniform(0.12, 0.3)), mat("iceblock", "#d0f0ff", "#58a8d8", rough=0.2, scale=2, bump=0.2, coat=0.5, edge="#ffffff", emit="#38b0e8", emitk=0.3), (rr.uniform(-.3, .3), rr.uniform(-.3, .3), a), 0.03)
    join([ball((x, rr.uniform(-1.4, 0.6), -0.95), (rr.uniform(0.4, 0.9), rr.uniform(0.3, 0.6), rr.uniform(0.08, 0.2)), seg=20) for x in (0.0, 0.7, 1.4, 2.0, 2.7, 3.4, -3.8, -3.4)], 0.05, 3, sn, disp=0.08, dscale=0.3)
    # Today's catch, frozen stiff, and a lantern.
    light((hole[0], hole[1] - 0.1, -0.5), (0, 0, 0), 60, "#48d8ff", 0.4, "POINT")
    light((-4, -6, 5), (0, 0, 1), 560, "#d8e8ff", 2.0); light((4, 3.5, 4), (0, 0, 1), 1300, "#78b8ff", 1.5); light((-3.5, 4, 3), (0, 0, 1), 900, "#60ffd8", 1.5)
    for o in bpy.context.scene.objects:
        if o.type == "LIGHT": o.visible_glossy = False
    sub = shoot(1.1)
    hx, hy = project((hole[0], hole[1], -0.9))
    img = backdrop(14, soft=3, dim=0.85)
    x, y = grid()
    a = smooth(0.42, 0.0, np.abs(y - 0.28 - 0.10 * np.sin(x * 5 + 1) - 0.05 * np.sin(x * 11)) * 2.4) * (0.55 + 0.45 * value_noise(x * 40, y * 1.5, 5))
    img = screen(img, tint(a * 0.42, "#38e8b0") + tint(np.roll(a, int(-0.10 * fp.W), 0) * 0.30, "#7a58e8"))
    img = screen(img, glow(0.55, 0.36, 0.42, "#58a8f0", 0.55))
    img = over(img, sub)
    img = screen(img, glow(hx, hy, 0.24, "#40d8ff", 0.7) + rays(hx, hy, "#a0f0ff", 0.6, 26, 5, -2.3, -0.8, 0.55))
    img = screen(img, sparks(120, (0, 0, 1, 1), "#f0faff", (1.5, 7), 0.9, 8, 0.4))
    finish(img, 47, OUT)

# ---------------------------------------------------------------- Leaves

def elder_seed():
    camera((0, -9.4, 1.9), (0, 0, 1.12), 58)
    world(25, 0.7)
    shell = mat("seedshell", "#c98a3a", "#6b3a14", rough=0.42, scale=2.5, bump=0.45, edge="#ffd98a", dirt=0.7, stretch=(3, 3, 0.7), coat=0.3,
                cracks=1.0, crack_emit="#c8ff4a", crack_scale=1.25, crack_w=0.035, emitk=7)
    capm = mat("seedcap", "#7a5a2e", "#33220f", rough=0.8, scale=4, bump=0.6, edge="#d0b070")
    bark = mat("root", "#7a5230", "#2c1a0d", rough=0.85, scale=2.2, bump=0.9, edge="#c89a5c", weave=1.2)
    moss = mat("moss", "#7fae2e", "#2c4a10", rough=1.0, scale=7, bump=1.0, edge="#c8e860")
    leafm = mat("leaf", "#8fe03a", "#3a8a18", rough=0.45, scale=3, bump=0.3, edge="#e8ff9a", sss=0.3, emit="#5ac020", emitk=0.25)
    def seed():
        lathe([(0.0, -1.42), (0.05, -1.38), (0.14, -1.24), (0.42, -1.08), (0.78, -0.72), (0.98, -0.2), (1.0, 0.25), (0.93, 0.62)], shell, 96)
        # Scaly cup with a lip.
        lathe([(0.96, 0.42), (1.06, 0.46), (1.09, 0.58), (1.0, 0.9), (0.74, 1.24), (0.38, 1.44), (0.0, 1.5)], capm, 96)
        for row in range(6):
            t = row / 6; r = 1.08 * math.cos(t * 1.35); z = 0.58 + 0.92 * math.sin(t * 1.35); n = int(26 * math.cos(t * 1.3)) + 3
            for i in range(n):
                a = (i + 0.5 * (row % 2)) * 2 * pi / n
                ball((r * math.cos(a), r * math.sin(a), z), (0.13, 0.13, 0.10), capm, seg=12)
    group(new_objects(seed), (0, 0, 1.05), (0.12, 0.16, 0.5), 1.0)
    # The sprout.
    st = spline([(0.2, 0, 2.3), (0.12, -0.05, 2.65), (0.22, -0.1, 2.98)], 16)
    tube(st, [0.09, 0.06, 0.05], leafm, 12)
    for s, L in ((-1, 0.95), (1, 0.85)):
        R = []
        for t in np.linspace(0, 1, 18):
            w = 0.30 * math.sin(pi * t ** 0.75) ** 0.9 + 0.004; x = 0.22 + s * L * t; z = 2.96 + 0.42 * math.sin(t * 2.0) - 0.1 * t
            R.append([(x, -0.1 + w * u, z + 0.18 * abs(u) + 0.0) for u in np.linspace(-1, 1, 9)])
        o = loft(R, leafm, closed=False); o.rotation_euler = (0.55, 0, 0); o.location = (0, 1.65, 0.05 + 0.32)
        q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.02
    # Roots that cradle it.
    r = np.random.default_rng(5)
    limbs = []
    for i in range(11):
        a = -pi / 2 + (i - 5) * 0.52 + r.uniform(-0.1, 0.1)
        front = -math.sin(a)
        R0 = r.uniform(2.4, 3.2)
        top = 0.95 if front < 0.5 else 0.15
        p = [(math.cos(a + 0.5) * 0.7, math.sin(a + 0.5) * 0.7, -0.5), (math.cos(a + 0.2) * 1.12, math.sin(a + 0.2) * 1.12, -0.05 + top * 0.3),
             (math.cos(a) * 1.55, math.sin(a) * 1.4, top), (math.cos(a - 0.15) * 2.0, math.sin(a - 0.15) * 1.7, 0.15), (math.cos(a - 0.1) * R0, math.sin(a - 0.1) * R0 * 0.8, -0.35), (math.cos(a) * R0 * 1.4, math.sin(a) * R0, -0.55)]
        limbs.append(tube(spline(p, 60), [0.34, 0.3, 0.27, 0.24, 0.2, 0.08], None, 14))
    join(limbs, 0.035, 2, bark, disp=0.12, dscale=0.35, disp2=0.05, dscale2=0.1)
    g = ball((0, 0.4, -1.35), (5, 3.4, 1.05), None, seg=96); join([g], 0.06, 0, moss, disp=0.35, dscale=0.6, disp2=0.12, dscale2=0.12)
    light((-4, -5, 6), (0, 0, 1), 520, "#fff2c0", 2.0)
    light((3.5, 3.5, 4.5), (0, 0, 1), 900, "#c8ff70", 1.5); light((-3.5, 3.5, 3), (0, 0, 1), 700, "#a0ff50", 1.5)
    light((0, -2.0, 0.6), (0, 0, 1), 60, "#d8ff70", 0.5, "POINT")
    sub = shoot(1.0)
    img = backdrop(25, [(0.52, 0.48, 0.36, 0.42)], soft=5, dim=0.72)
    img = screen(img, glow(0.5, 0.42, 0.5, "#c8ff60", 0.7) + rays(0.5, -0.1, "#f4ffb0", 0.8, 26, 3, 0.6, 2.5, 1.4))
    img = over(img, sub)
    img = screen(img, glow(0.5, 0.52, 0.34, "#a8ff3a", 0.32) + rays(0.5, 0.45, "#e0ff90", 0.25, 24, 8, near=0.2, reach=0.5))
    img = over(img, leaves(16, (0, 0, 1, 1), ["#6fae28", "#a8d83c", "#3f7a1a"], (10, 24), 4, 1.2))
    img = screen(img, sparks(80, (0, 0, 1, 0.95), "#dcff70", (1.5, 6), 0.9, 5))
    finish(img, 48, OUT)

def old_bear():
    camera((0, -9, 1.0), (0, 0, 0.72), 66)
    world(24, 0.8)
    skin = mat("bearskin", "#4a382a", "#1c130d", rough=0.8, scale=5, bump=0.4)
    f1 = hair_mat("bearfur", "#2a1a10", "#a8845a"); f2 = hair_mat("greyfur", "#5a4a3c", "#e0d4c0")
    b = [ball((0, 0.9, -1.2), (1.8, 1.2, 1.35)), ball((-1.05, 0.7, -0.45), (0.85, 0.85, 0.85)), ball((1.05, 0.7, -0.45), (0.85, 0.85, 0.85)), ball((0, 1.0, 0.35), (1.25, 0.9, 0.85)), ball((0, 0.35, 0.1), (0.85, 0.7, 0.9)),
         ball((0, 0, 1.0), (0.86, 0.85, 0.80)), ball((-0.48, -0.12, 0.72), (0.45, 0.5, 0.48)), ball((0.48, -0.12, 0.72), (0.45, 0.5, 0.48)),
         ball((0, -0.45, 0.72), (0.46, 0.55, 0.38)), cap((0, -0.6, 0.76), (0, -1.12, 0.66), 0.36, 0.27), ball((0, -0.75, 0.46), (0.30, 0.45, 0.17)), ball((0, -0.42, 1.18), (0.42, 0.35, 0.3))]
    for s in (-1, 1): b += [ball((s * 0.68, 0.12, 1.62), (0.29, 0.14, 0.29), rot=(0, s * 0.4, 0)), cap((s * 0.12, -0.62, 1.25), (s * 0.44, -0.55, 1.33), 0.12, 0.10)]
    o = join(b, 0.045, 5, skin)
    v = verts(o)
    # Eye sockets pressed in under the brow, hollows in the ears.
    for s in (-1, 1):
        for c, r, k in (((s * 0.33, -0.78, 1.08), 0.17, 0.14), ((s * 0.70, -0.06, 1.64), 0.20, 0.15)):
            d = np.linalg.norm(v - np.array(c), axis=1); v[:, 1] += k * np.exp(-(d / r) ** 2)
    set_verts(o, v)
    # Where fur is long, short or absent.
    snout = np.exp(-(np.linalg.norm((v - np.array((0, -1.05, 0.68))) / np.array((0.42, 0.55, 0.42)), axis=1)) ** 2)
    eye = sum(np.exp(-(np.linalg.norm(v - np.array((s * 0.33, -0.76, 1.08)), axis=1) / 0.12) ** 2) for s in (-1, 1))
    ln = np.clip(0.32 + 0.68 * smooth(-0.5, 0.35, v[:, 1]) + 0.5 * smooth(0.7, 0.2, v[:, 2]) * smooth(-0.9, -0.2, v[:, 1]) - 0.30 * snout - 0.4 * eye, 0.03, 1)
    ln[(v[:, 1] < -1.28)] = 0
    g = o.vertex_groups.new(name="len")
    for i, q in enumerate(ln): g.add([i], float(q), "REPLACE")
    gr = o.vertex_groups.new(name="grey"); gw = smooth(0.25, 0.7, snout + 0.55 * np.exp(-(np.abs(v[:, 0]) / 0.5) ** 2) * smooth(1.0, 1.2, v[:, 2]) * smooth(0.2, -0.3, v[:, 1]))
    for i, q in enumerate(gw): gr.add([i], float(q), "REPLACE")
    p1 = fur(o, f1, 9000, 0.42, 34, (0, 0.05, -0.08), 0.03, 0.010, 0.35, None, 1, 0.10); p1.vertex_group_length = "len"
    p2 = fur(o, f2, 5000, 0.33, 30, (0, 0.05, -0.06), 0.025, 0.009, 0.35, None, 2, 0.09); p2.vertex_group_length = "len"; p2.vertex_group_density = "grey"
    nose = mat("nose", "#2a2224", "#0a0708", rough=0.25, scale=12, bump=0.4, coat=0.5, dirt=0.4)
    join([ball((0, -1.40, 0.80), (0.20, 0.12, 0.13)), ball((-0.1, -1.40, 0.75), (0.10, 0.1, 0.09)), ball((0.1, -1.40, 0.75), (0.10, 0.1, 0.09))], 0.02, 2, nose)
    for s in (-1, 1):
        ball((s * 0.075, -1.505, 0.755), (0.045, 0.03, 0.035), mat("void", "#0a0304", "#050102", rough=1, bump=0), seg=14)
        ball((s * 0.30, -0.80, 1.085), 0.085, mat("eyeball", "#c8741a", "#5a2a08", rough=0.05, coat=1, bump=0, dirt=0.2, emit="#ff8a18", emitk=0.35), seg=24); ball((s * 0.30, -0.785, 1.125), (0.115, 0.105, 0.075), skin, rot=(0.25, s * 0.35, 0), seg=20)
        ball((s * 0.292, -0.875, 1.065), 0.040, mat("pupil", "#050302", rough=0.05, bump=0, coat=1), seg=14)
        ball((s * 0.292 - 0.022, -0.910, 1.085), 0.012, shine("glint", "#ffffff", 6), seg=8)
    tube(spline([(-0.24, -1.33, 0.55), (-0.1, -1.44, 0.56), (0, -1.46, 0.63), (0.1, -1.44, 0.56), (0.24, -1.33, 0.55)], 20), 0.018, mat("void", "#0a0304", "#050102", rough=1, bump=0), 6)
    # Old scars across one eye; moss and small flowers live on his shoulders.
    sc = mat("scar", "#d89a8a", "#8a4a40", rough=0.5, scale=8, bump=0.2)
    for k, dx in enumerate((0.0, 0.10, 0.2)):
        tube(spline([(0.26 + dx, -0.70 - 0.02 * (2 - k), 1.50 - 0.05 * k), (0.34 + dx, -0.86 + 0.10 * k, 1.2 - 0.03 * k), (0.42 + dx, -0.80 + 0.12 * k, 0.86)], 20), [0.006, 0.026, 0.006], sc, 6)
    lm = painted("leafage", rough=0.6, emitk=0.0)
    r = np.random.default_rng(3); cl = []
    for s in (-1, 1):
        for i in range(9): cl.append((s * r.uniform(0.75, 1.75), r.uniform(-0.2, 0.6), 0.42 - abs(i % 3) * 0.10 - 0.2 * r.random(), r.uniform(0.16, 0.34)))
    foliage(cl, 2600, 0.05, ["#0c1c06", "#27500f", "#5a8a22", "#a8c84a"], lm, 2, 0.5)
    light((-4, -5, 6), (0, 0, 0.8), 900, "#fff0c8", 1.8); light((3.5, 3.5, 3.5), (0, 0, 0.8), 1500, "#d0ff90", 1.5); light((-3.5, 3.5, 3), (0, 0, 0.8), 1200, "#e8ffa8", 1.5)
    light((2, -6, 0), (0, 0, 0.8), 130, "#8ac070", 2)
    sub = shoot(1.15, ink=0.0)
    img = backdrop(20, [(0.5, 0.55, 0.42, 0.42)], soft=5, dim=0.72, flip=True)
    img = screen(img, glow(0.5, 0.3, 0.48, "#d8ff80", 0.65) + rays(0.55, -0.15, "#f8ffc0", 0.8, 26, 4, 0.6, 2.5, 1.4))
    img = over(img, sub)
    img = screen(img, rays(0.05, -0.2, "#f4ffc0", 0.35, 26, 9, 0.2, 1.4, 1.3))
    img = over(img, leaves(14, (0, 0, 1, 1), ["#6fae28", "#a8d83c", "#c87a28"], (10, 26), 8, 1.2))
    img = screen(img, sparks(50, (0, 0, 1, 0.95), "#eaff90", (1.5, 5), 0.8, 5))
    finish(img, 49, OUT, brush=4.0)

def echo_grove():
    camera((0, -10, 0.6), (0, 0, 0.55), 50)
    world(25, 0.5)
    bark = mat("root", "#7a5230", "#26160b", rough=0.85, scale=2.2, bump=0.9, edge="#c89a5c", weave=1.2)
    lm = painted("leafage", rough=0.6, emitk=0.0)
    r = np.random.default_rng(8); layers = []
    # The same ring of woven boughs, again and again, each one smaller and nearer the light.
    for k in range(5):
        R = 2.35; y = k * 3.6 - 1.0
        def ring_():
            for q in range(5):
                P = []
                for a in np.linspace(0, 2 * pi, 90):
                    rr = R + 0.20 * math.sin(a * 4 + q * 2 * pi / 5 + 0.3) + 0.08 * math.sin(a * 9 + q); P.append((rr * math.cos(a), 0.22 * math.cos(a * 4 + q * 2 * pi / 5), 0.55 + rr * math.sin(a)))
                tube(P, 0.115 + 0.03 * (q % 2), bark, 10, wob=0.6, seed=q)
            for i in range(16):                # twigs that break away
                a = r.uniform(0, 2 * pi); L = r.uniform(0.35, 0.8); b = a + r.choice((-1, 1)) * r.uniform(0.7, 1.2)
                p = np.array((R * math.cos(a), -0.1, 0.55 + R * math.sin(a)))
                tube(spline([p, p + np.array((math.cos(b), -0.2, math.sin(b))) * L * 0.5, p + np.array((math.cos(b + 0.6), -0.1, math.sin(b + 0.6))) * L], 12), [0.07, 0.045, 0.01], bark, 7)
            cl = [((R + r.uniform(-0.05, 0.4)) * math.cos(a), r.uniform(-0.25, 0.2), 0.55 + (R + r.uniform(-0.05, 0.4)) * math.sin(a), r.uniform(0.2, 0.42)) for a in r.uniform(0, 2 * pi, 22)]
            foliage(cl, 900, 0.085, ["#12300a", "#3f8a1c", "#96d838", "#eaff90"], lm, 3 + k, 0.9)
        o = new_objects(ring_); layers.append((group(o, (0, y, 0), (0, 0.5 * k, 0)), o, project((0, y, 0.55)), abs(project((R, y, 0.55))[0] - project((0, y, 0.55))[0])))
    # The grove's heart: a young tree with a harp-curved trunk.
    def heart():
        tube(spline([(0, 0, -1.9), (0.12, 0, -1.0), (-0.12, 0, -0.1), (0.05, 0, 0.7)], 30), [0.42, 0.24, 0.2, 0.12], bark, 12)
        for a, L in ((2.4, 1.0), (0.7, 1.0), (1.9, 1.2), (1.2, 1.15), (2.9, 0.8), (0.2, 0.8)):
            tube(spline([(0, 0, 0.3), (0.5 * L * math.cos(a), 0, 0.4 + 0.5 * L * math.sin(a)), (L * math.cos(a), 0, 0.5 + L * math.sin(a) * 0.9)], 14), [0.11, 0.07, 0.02], bark, 8)
        foliage([(1.1 * math.cos(a) * q, 0, 1.15 + 0.75 * math.sin(a) * q, 0.55) for a, q in zip(np.linspace(0, 6.28, 12), [1, 0.6] * 6)], 700, 0.10, ["#3a8a1c", "#96e038", "#f0ff9a"], lm, 9, 0.9)
    h = new_objects(heart); group(h, (0, 12.5, 0.25), (0, 0, 0), 1.25)
    light((-3, -5, 5), (0, 0, 0.5), 420, "#fff2c0", 2.0)
    light((0, 16, 1.5), (0, 0, 0.5), 3500, "#d8ff70", 2.5); light((0, 1.2, 0.6), (0, 0, 0), 120, "#b0ff50", 0.8, "POINT"); light((0, 5, 0.6), (0, 0, 0), 200, "#c8ff60", 0.8, "POINT")
    img = backdrop(25, [(0.5, 0.48, 0.4, 0.45)], soft=6, dim=0.6); x, y = grid()
    cx, cy = project((0, 12, 0.55))
    img = screen(img, glow(cx, cy, 0.42, "#b0f040", 0.8) + glow(cx, cy, 0.22, "#f8ffc8", 0.9) + rays(cx, cy, "#e8ffa0", 0.6, 26, 4))
    img = over(img, shoot(1.0, ink=0.4, only=h))
    img = screen(img, glow(cx, cy, 0.20, "#c8ff60", 0.45))
    for k in range(4, -1, -1):
        g, o, (x0, y0), rad = layers[k]
        img = over(img, shoot(1.0 + 0.18 * k, ink=0.6, only=o))
        # Distance swallows the farther rings in light, and each one hums.
        img = screen(img, glow(cx, cy, rad * 1.1, "#b8f050", 0.16) + tint((ring(x0, y0, rad * 0.84, 0.005) * 0.5 + ring(x0, y0, rad * 0.84, 0.026) * 0.28) * smooth(0.35, 0.65, value_noise(x * 14, y * 14, k)), "#d8ff70"))
    img = over(img, leaves(12, (0, 0, 1, 1), ["#6fae28", "#a8d83c"], (10, 24), 14, 1.0))
    img = screen(img, sparks(70, (0, 0, 1, 1), "#eaff90", (1.5, 6), 0.9, 6))
    finish(img, 50, OUT)

def grove_colossus():
    camera((0, -11, -0.3), (0, 0, 1.0), 66)
    world(26, 0.7)
    bark = mat("colbark", "#8a6238", "#2c1a0d", rough=0.85, scale=1.6, bump=1.0, edge="#e0b070", weave=0.9, dirt=1.0)
    rock = mat("colrock", "#8a8a78", "#3c4034", rough=0.9, scale=2.0, bump=0.8, edge="#dcdcc0", cracks=0.7, crack_scale=1.0)
    lm = painted("leafage", rough=0.6)
    r = np.random.default_rng(6)
    # A hill of a giant: heavy shoulders, long arms, a small head sunk between them.
    b = [ball((0, 0, 1.0), (1.05, 0.75, 1.0)), ball((0, 0.05, 1.75), (1.35, 0.8, 0.62)), cap((0, 0, 0.9), (0, 0, -0.1), 0.72, 0.68), ball((0, -0.45, 2.22), (0.48, 0.45, 0.55)), cap((0, -0.65, 2.0), (0, -0.85, 1.52), 0.32, 0.12)]
    for s in (-1, 1):
        b += [ball((s * 1.35, 0, 1.75), (0.66, 0.62, 0.60)), cap((s * 1.5, 0, 1.6), (s * 1.95, -0.1, 0.55), 0.42, 0.36), cap((s * 1.95, -0.1, 0.55), (s * 1.75, -0.6, -0.7), 0.42, 0.55), ball((s * 1.7, -0.65, -0.85), (0.55, 0.5, 0.5)),
              cap((s * 0.5, 0, -0.1), (s * 0.72, -0.15, -1.1), 0.50, 0.46), cap((s * 0.72, -0.15, -1.1), (s * 0.78, 0, -2.3), 0.46, 0.62)]
        for i in range(4): b.append(cap((s * (1.45 + 0.17 * i), -0.95, -0.95), (s * (1.42 + 0.18 * i), -1.12, -1.35), 0.15, 0.09))
        b.append(cap((s * 0.08, -0.90, 2.34), (s * 0.44, -0.78, 2.50), 0.10, 0.09))
        # Grown-together trunks wind over the limbs.
        for i in range(4):
            q = r.uniform(-0.2, 0.2, 3)
            b.append(tube(spline([(s * 0.2, -0.75, 0.2 + 0.3 * i), (s * 0.8, -0.80, 1.0 + 0.2 * i), (s * 1.5, -0.5 + q[0], 1.7), (s * 2.1, -0.35, 1.0 - 0.2 * i), (s * (1.9 + q[1]), -0.7, -0.2)], 40), [0.13, 0.15, 0.14, 0.12, 0.07], None, 10))
            b.append(tube(spline([(s * (0.2 + 0.2 * i), -0.6, 0.1), (s * (0.4 + 0.15 * i), -0.62, -0.8), (s * (0.5 + 0.2 * i), -0.62, -2.4)], 30), [0.10, 0.13, 0.16], None, 10))
    join(b, 0.045, 2, bark, disp=0.16, dscale=0.45, disp2=0.05, dscale2=0.1)
    # Antler boughs and the crown of trees on his back.
    for s in (-1, 1):
        for P, w in (([(s * 0.22, -0.3, 2.45), (s * 0.55, -0.3, 2.95), (s * 0.95, -0.25, 3.15), (s * 1.15, -0.25, 3.6)], 0.13), ([(s * 0.55, -0.3, 2.95), (s * 0.5, -0.3, 3.35), (s * 0.7, -0.3, 3.75)], 0.08), ([(s * 0.95, -0.25, 3.15), (s * 1.4, -0.2, 3.2), (s * 1.65, -0.2, 3.45)], 0.07)):
            tube(spline(P, 24), [w, w * 0.8, w * 0.5, 0.012], bark, 10, wob=0.5)
        for (x, y, z, h) in ((1.5, 0.3, 2.2, 1.0), (1.05, 0.5, 2.2, 1.25)): tube([(s * x, y, z - 0.3), (s * x * 1.03, y, z + h * 0.6)], [0.13, 0.06], bark, 8)
    cl = []
    for s in (-1, 1):
        cl += [(s * 1.5, 0.3, 2.95, 0.48), (s * 1.8, 0.2, 2.65, 0.40), (s * 1.2, 0.5, 3.15, 0.50), (s * 1.55, -0.15, 2.35, 0.36), (s * 1.95, -0.1, 2.15, 0.34), (s * 1.0, -0.35, 2.28, 0.26), (s * 0.7, 0.4, 2.9, 0.42), (s * 2.2, -0.2, 0.75, 0.24), (s * 1.95, -0.55, 0.15, 0.18), (s * 1.2, -0.25, 3.7, 0.17), (s * 0.7, -0.3, 3.8, 0.17), (s * 1.7, -0.2, 3.5, 0.17)]
    foliage(cl, 1900, 0.075, ["#102808", "#2f6a18", "#86c030", "#f0f890"], lm, 3, 0.8)
    for s in (-1, 1): ball((s * 0.19, -0.905, 2.24), (0.11, 0.06, 0.06), shine("coleye", "#a8ff3a", 3), rot=(0, s * -0.3, 0), seg=16)
    # The three he swallowed glow in his chest.
    for i, (x, z, q) in enumerate(((0, 1.25, 0.2), (-0.30, 0.82, 0.14), (0.30, 0.82, 0.14))):
        ball((x, -0.80, z), (q, 0.10, q), shine("heart", "#b8ff48", 2.6), seg=24); tube([((x + q * 1.15 * math.cos(a)), -0.84, z + q * 1.15 * math.sin(a)) for a in np.linspace(0, 2 * pi, 30)], 0.05, bark, 8)
        light((x, -1.15, z), (0, 0, 0), 14, "#b0ff40", 0.15, "POINT")
    light((-6, -3.5, 7), (0, 0, 1), 900, "#fff0c0", 1.6); light((4, 4, 4), (0, 0, 1), 1900, "#ffe890", 1.5); light((-4, 4, 3), (0, 0, 1), 1500, "#d8ff80", 1.5)
    # Small firs far below him give the size.
    def firs():
        fm = painted("leafage", rough=0.6); V = []; F = []; C = []; q = np.random.default_rng(4)
        d0, d1, d2 = (np.array(lin(c)[:3]) for c in ("#0c2410", "#2c5a24", "#9ac04a"))
        for i in range(46):
            fx = q.uniform(-3.4, 3.4); fy = q.uniform(-2.4, -1.3); h = q.uniform(0.7, 1.25) * (1 + 0.25 * abs(fx) / 3.4); z0 = -2.55
            for t in range(9):
                zt = z0 + h * (0.12 + 0.88 * t / 9); r0 = h * 0.27 * (1 - t / 9.5); n_ = 15; k = len(V); V.append((fx, fy, zt + h * 0.20)); C.append([*d1, 1])
                for j in range(n_):
                    a = j * 2 * pi / n_ + q.uniform(-0.1, 0.1); r1 = r0 * (1.15 if j % 2 else 0.72) * q.uniform(0.85, 1.1); V.append((fx + r1 * math.cos(a), fy + r1 * math.sin(a), zt - (0.05 if j % 2 else 0) * h))
                    l = np.clip(0.5 - 0.5 * math.cos(a) + 0.1, 0, 1); C.append([*(d0 * (1 - l) + d2 * l), 1])
                F += [(k, k + 1 + j, k + 1 + (j + 1) % n_) for j in range(n_)]
        obj("firs", V, F, fm, False, C)
    fo = new_objects(firs)
    sub = shoot(1.05, hide=fo); near = shoot(0.75, only=fo, ink=0.5)
    img = backdrop(20, [(0.45, 0.55, 0.45, 0.42)], soft=6, dim=0.72, zoom=1.15, off=(0, -0.06))
    img = screen(img, glow(0.5, 0.26, 0.46, "#fff0a0", 0.85) + rays(0.5, 0.24, "#fff8c0", 0.6, 26, 4))
    x, y = grid()
    img = over(img, sub)
    img = screen(img, tint(smooth(0.5, 0.9, y) * 0.35 + haze(None, 0.4, 3, 6, mask=smooth(0.45, 0.8, y)), "#cfe890"))
    img = over(img, near)
    ex, ey = project((0, -0.8, 1.05))
    img = screen(img, glow(ex, ey, 0.13, "#a0ff30", 0.35))
    img = over(img, leaves(14, (0, 0, 1, 1), ["#6fae28", "#a8d83c"], (8, 20), 5, 1.0))
    img = screen(img, sparks(60, (0, 0, 1, 1), "#f4ffa0", (1.5, 5), 0.8, 7))
    finish(img, 51, OUT)

# ---------------------------------------------------------------- Stars

def last_bell():
    camera((0, -10, -0.3), (0, 0, 0.42), 62)
    world(32, 0.9)
    bronze = mat("bronze", "#d99a3c", "#6b3f18", rough=0.34, metal=1.0, scale=2.6, bump=0.3, edge="#ffe6a0", edgek=0.9, dirt=0.9)
    pat = mat("patina", "#8f7440", "#3f5a48", rough=0.6, metal=0.7, scale=3, bump=0.4, edge="#e8c878")
    stone = mat("stone", "#d8c8a4", "#8c7a5c", rough=0.9, scale=2.5, bump=0.6, edge="#fff0cc", dirt=0.9, cracks=0.7, crack_scale=0.7, crack_w=0.02)
    wood = mat("beam", "#6a4424", "#2a180c", rough=0.8, scale=2, bump=0.7, stretch=(0.5, 4, 4), edge="#b98a50")
    def bell():
        lathe([(0.0, 1.62), (0.28, 1.62), (0.5, 1.55), (0.66, 1.36), (0.72, 1.1), (0.76, 0.6), (0.84, 0.1), (0.98, -0.4), (1.2, -0.85), (1.42, -1.12), (1.46, -1.22), (1.40, -1.3), (1.28, -1.27), (1.1, -0.9), (0.85, -0.3), (0.7, 0.4), (0.6, 1.2)], bronze, 128)
        for z, r, w in ((1.18, 0.735, 0.035), (1.04, 0.745, 0.02), (-0.36, 0.975, 0.03), (-0.5, 1.03, 0.045), (-0.98, 1.30, 0.045)):
            a = np.linspace(0, 2 * pi, 97)
            tube([(r * math.cos(t), r * math.sin(t), z) for t in a], w, gold(), 10)
        for i in range(8):
            a = -pi / 2 + i * pi / 4 + 0.0
            gem_star(4, 0.34, 0.11, 0.09, gold(), at=(0.80 * math.cos(a), 0.80 * math.sin(a), 0.40), rot=(-0.12, 0, a + pi / 2), long=0.24)
        for s in (-1, 1):
            tube(spline([(s * 0.12, 0, 1.58), (s * 0.4, 0, 1.8), (s * 0.3, 0, 2.08), (0, 0, 2.15)], 20), 0.085, gold(), 12)
        tube([(0, 0, 0.9), (0.18, 0, -1.2)], 0.06, iron(), 12)
        ball((0.2, 0, -1.42), (0.26, 0.26, 0.29), iron(), seg=32)
        # The crack.
        p = [(-0.30, -1.32), (-0.24, -0.95), (-0.36, -0.7), (-0.2, -0.45), (-0.3, -0.15), (-0.16, 0.06)]
        q = []
        for x, z in p:
            r = np.interp(z, [-1.3, -1.12, -0.85, -0.4, 0.1], [1.43, 1.42, 1.2, 0.98, 0.84]) + 0.012
            q.append((x, -math.sqrt(r * r - x * x), z))
        tube(q, [0.05, 0.035, 0.045, 0.03, 0.03, 0.004], shine("crack", "#ffdf7a", 5), 6)
    group(new_objects(bell), (0, 0, 0.35), (0, -0.2, 0), 1.06)
    bm = box((0, 0, 2.72), (6.5, 0.45, 0.42), wood, bevel=0.06)
    # The broken arch around it.
    n = 13
    for ring_, (r0, r1, y) in enumerate(((2.45, 3.3, 0.7),)):
        for i in range(n):
            a = pi * (i + 0.5) / n
            if i in (8,): continue
            w = (r0 + r1) / 2 * pi / n * 0.96
            box(((r0 + r1) / 2 * math.cos(a), y, 0.7 + (r0 + r1) / 2 * math.sin(a)), (r1 - r0, 1.2, w), stone, (0, -a, 0), 0.06)
        for s in (-1, 1):
            for k in range(5):
                box((s * (2.87 + 0.03 * (k % 2)), y, 0.36 - k * 0.72), (0.86 + 0.1 * (k % 2), 1.2, 0.69), stone, bevel=0.06)
    light((-4, -6, 5), (0, 0, 0.5), 750, "#fff0cc", 2.0)
    light((3.5, 4, 3), (0, 0, 0.5), 1200, "#ffc860", 1.5); light((-3, 4, 1), (0, 0, 0.5), 900, "#ffd890", 1.5)
    light((0, -2, -4), (0, 0, 0), 200, "#ff9a50", 2.0)
    sub = shoot(1.0)
    img = backdrop(35, [(0.45, 0.6, 0.4, 0.6)], soft=7, dim=0.95, flip=True)
    img = screen(img, glow(0.5, 0.45, 0.42, "#ffe6a0", 0.8) + rays(0.5, 0.42, "#fff0c0", 0.7, 24, 6))
    img = over(img, sub)
    bx, by = project((0.25, 0, -0.8))
    for r, k in ((0.34, 0.42), (0.43, 0.3), (0.53, 0.18)):
        img = screen(img, tint(ring(bx, by - 0.1, r, 0.006) * k, "#ffe9a8"))
    img = screen(img, rays(0.12, -0.15, "#fff2c8", 0.55, 26, 12, 0.3, 1.5, 1.3))
    img = screen(img, sparks(60, (0, 0, 1, 1), "#ffe9a0", (1.5, 5), 0.9, 4))
    finish(img, 52, OUT)

def oath_sentinel():
    camera((0, -10, 0.55), (0, 0, 0.85), 64)
    world(31, 0.9)
    st = mat("statue", "#e0d0ac", "#8a7858", rough=0.8, scale=2.2, bump=0.5, edge="#fff6d8", edgek=0.8, dirt=1.0, cracks=0.8, crack_emit="#ffc040", crack_scale=0.9, crack_w=0.018, emitk=5)
    dk = mat("statdark", "#8a7a5e", "#463a2a", rough=0.85, scale=3, bump=0.5, edge="#e8d8b0", dirt=1.0)
    void = mat("void", "#0a0304", "#050102", rough=1.0, bump=0)
    # Cape and body behind the shield.
    A = np.linspace(0, 2 * pi, 120, endpoint=False); R = []
    for t in np.linspace(0, 1, 40):
        z = 1.6 - 4.0 * t; b = np.interp(t, [0, 0.12, 0.4, 1], [0.5, 1.0, 1.05, 1.45]); f = 1 + 0.05 * np.sin(A * 13 + np.sin(A * 3)) * min(1, t * 3)
        R.append(np.stack([b * f * np.cos(A), 0.5 + 0.55 * b * f * np.sin(A), np.full_like(A, z)], -1))
    loft(R, dk)
    cap((0, 0.1, -0.4), (0, 0.1, 1.1), 0.7, 0.85, st)
    # Helm with a cross slit and two swept wings.
    h = lathe([(0.0, 0.72), (0.10, 0.70), (0.26, 0.58), (0.37, 0.36), (0.40, 0.1), (0.385, -0.2), (0.33, -0.44), (0.36, -0.5)], st, 48); h.location = (0, -0.05, 2.12); h.scale = (0.98, 1.1, 1.0)
    plate([(-0.29, 0.05), (0.29, 0.05), (0.27, -0.05), (0.05, -0.06), (0.04, -0.42), (-0.04, -0.42), (-0.05, -0.06), (-0.27, -0.05)], 0.14, void, (0, -0.43, 2.18))
    for s in (-1, 1): ball((s * 0.14, -0.50, 2.18), (0.075, 0.03, 0.03), shine("stareye", "#ffc848", 3), seg=16)
    tube(spline([(0, -0.47, 2.26), (0, -0.44, 2.55), (0, -0.2, 2.86), (0, 0.15, 2.9), (0, 0.4, 2.7)], 24), [0.035, 0.05, 0.06, 0.05, 0.03], gold(), 12)
    m = painted("stonefeather", rough=0.6, metal=0.0)
    fc = [(0, "#8f7a55", 0), (0.5, "#d8c69c", 0), (1, "#fff2cc", 0.0)]
    for s in (-1, 1):
        for i in range(6):
            a = 1.45 - i * 0.17; feather((s * 0.36, 2.34 - 0.055 * i), a if s > 0 else pi - a, 1.05 - 0.11 * i, 0.10, fc, m, y=-0.10 - 0.03 * i, bend=0.10 * s, seed=i, tip=0.6)
        ball((s * 0.40, -0.12, 2.24), (0.09, 0.13, 0.13), gold(), seg=20)
        for k in range(3):
            r_ = 0.56 - k * 0.05; o = lathe([(0.02, r_), (r_ * 0.55, r_ * 0.86), (r_ * 0.9, r_ * 0.45), (r_, 0.0), (r_ * 1.03, -0.08)], st, 40)
            o.location = (s * (0.98 + k * 0.10), 0.0, 1.32 - k * 0.2); o.rotation_euler = (0, s * (0.5 + 0.2 * k), 0)
            g = lathe([(r_, -0.10), (r_ * 1.06, -0.08), (r_ * 1.06, 0.0), (r_, 0.02)], gold(), 40); g.location = o.location; g.rotation_euler = o.rotation_euler
        cap((s * 1.25, 0, 1.0), (s * 1.42, -0.3, 0.25), 0.25, 0.22, dk); cap((s * 1.42, -0.3, 0.25), (s * 1.12, -0.75, 0.1), 0.27, 0.2, st)
    # The great shield.
    def outline(k):
        P = spline([(0, 1.22), (0.45, 1.12), (0.98, 1.22), (1.02, 0.5), (0.92, -0.25), (0.6, -1.05), (0.0, -1.75)], 40); P = [(x * k, z * k) for x, z in P]
        return P + [(-x, z) for x, z in P[-2:0:-1]]
    def domed(k, y, mt, d=0.22):
        O = outline(k); rings = []
        for q in np.linspace(1, 0.02, 18): rings.append([(x * q, y - d * (1 - q * q), z * q) for x, z in O])
        o = loft(rings, mt); recalc(o); return o
    def shield():
        domed(1.0, 0, mat("shieldface", "#7a2030", "#3a0c18", rough=0.45, metal=0.5, scale=2.5, bump=0.35, edge="#e08a70", dirt=0.9))
        O = outline(1.0); tube([(x, -0.0, z) for x, z in O] + [(O[0][0], 0, O[0][1])], 0.075, gold(), 12)
        O = outline(0.84); tube([(x, -0.085, z) for x, z in O] + [(O[0][0], -0.085, O[0][1])], 0.028, gold(), 8)
        gem_star(4, 1.0, 0.24, 0.20, gold(), long=0.72, at=(0, -0.22, 0.08)); gem_star(4, 0.55, 0.20, 0.16, gold(), at=(0, -0.19, 0.08), rot=(0, pi / 4, 0))
        ball((0, -0.36, 0.08), (0.12, 0.08, 0.12), shine("oath", "#ffe08a", 2.5), seg=24)
    group(new_objects(shield), (0, -1.15, 0.12), (-0.06, 0, 0), 1.0)
    # A planted spear beside him.
    tube([(1.62, -0.55, -2.4), (1.62, -0.55, 2.35)], 0.05, dk, 12)
    gem_star(2, 0.62, 0.17, 0.09, gold(), at=(1.62, -0.55, 2.75)); ball((1.62, -0.55, 2.28), (0.11, 0.11, 0.08), gold(), seg=16)
    ball((1.62, -0.56, 0.62), (0.2, 0.2, 0.22), st, seg=20)
    light((-5, -6, 6), (0, 0, 1), 850, "#fff2d0", 2.0); light((4, 3.5, 4), (0, 0, 1), 1500, "#ffd070", 1.5); light((-4, 3.5, 2.5), (0, 0, 1), 1200, "#ffe8b0", 1.5)
    light((0, -2.2, 0.3), (0, 0, 0), 16, "#ffc850", 0.2, "POINT")
    sub = shoot(1.0)
    img = backdrop(31, [(0.62, 0.55, 0.45, 0.5)], soft=6, dim=0.85)
    img = screen(img, glow(0.5, 0.28, 0.42, "#ffe6a0", 0.6) + rays(0.5, 0.24, "#fff0c0", 0.7, 24, 6))
    img = over(img, sub)
    ex, ey = project((0, -1.5, 0.2))
    img = screen(img, glow(ex, ey, 0.13, "#ffcf60", 0.35) + rays(0.05, -0.2, "#fff2c8", 0.4, 26, 12, 0.3, 1.5, 1.3))
    img = screen(img, sparks(60, (0, 0, 1, 1), "#ffe9a0", (1.5, 5), 0.9, 4))
    finish(img, 53, OUT)

def star_blessing():
    camera((0, -10, 0.4), (0, 0, 0.55), 62)
    world(33, 1.0)
    g = mat("stargold", "#ffd66a", "#d8932a", rough=0.22, metal=1.0, scale=4, bump=0.08, edge="#fffbe0", edgek=1.0, dirt=0.2, emit="#ffb83a", emitk=0.45)
    # The star.
    gem_star(4, 1.42, 0.40, 0.42, g, long=1.12, at=(0, 0, 1.35)); gem_star(4, 0.92, 0.32, 0.28, darkgold(), at=(0, 0.06, 1.35), rot=(0, pi / 4, 0))
    ball((0, -0.36, 1.35), (0.17, 0.1, 0.17), shine("core", "#fff6d0", 2.5), seg=24)
    # A ring of the heavens behind it.
    for R, w in ((1.36, 0.06), (1.16, 0.025)):
        tube([(R * math.cos(t), 0.35, 1.35 + R * math.sin(t)) for t in np.linspace(0, 2 * pi, 140)], w, gold(), 12)
    for i in range(16):
        q = i * pi / 8; o = gem_star(2, 0.26 if i % 2 else 0.15, 0.07, 0.05, gold(), at=(1.5 * math.cos(q), 0.33, 1.35 + 1.5 * math.sin(q)), rot=(0, pi / 2 - q, 0))
        ball((1.26 * math.cos(q + pi / 16), 0.33, 1.35 + 1.26 * math.sin(q + pi / 16)), 0.04, gold(), seg=12)
    # Below it a knight's helm on an altar takes the light.
    marble = mat("marble", "#e8dcc0", "#a8946c", rough=0.6, scale=2, bump=0.3, edge="#fffbe8", dirt=1.0, cracks=0.5, crack_scale=0.8, crack_w=0.015)
    box((0, 0.2, -1.95), (2.7, 1.3, 0.3), marble, bevel=0.06); box((0, 0.2, -2.6), (2.2, 1.0, 1.2), marble, bevel=0.05)
    red = mat("cushion", "#a01c1c", "#4a0808", rough=0.7, scale=5, bump=0.3, edge="#ff8a60")
    join([ball((0, 0.1, -1.72), (0.85, 0.6, 0.17))], 0.04, 2, red, disp=0.06, dscale=0.4)
    sl = mat("steelhelm", "#dfe4ea", "#8d95a4", rough=0.22, metal=1.0, scale=5, bump=0.15, edge="#ffffff", dirt=0.9)
    def helm():
        h = lathe([(0.0, 0.72), (0.10, 0.70), (0.26, 0.58), (0.37, 0.36), (0.40, 0.1), (0.385, -0.2), (0.35, -0.42), (0.40, -0.5)], sl, 48); h.scale = (1, 1.12, 1)
        plate([(-0.29, 0.05), (0.29, 0.05), (0.27, -0.05), (0.05, -0.06), (0.04, -0.42), (-0.04, -0.42), (-0.05, -0.06), (-0.27, -0.05)], 0.14, mat("void", "#0a0304", "#050102", rough=1.0, bump=0), (0, -0.39, 0.06))
        tube(spline([(0, -0.45, 0.14), (0, -0.42, 0.45), (0, -0.2, 0.75), (0, 0.15, 0.78), (0, 0.4, 0.55)], 24), [0.035, 0.05, 0.06, 0.05, 0.03], gold(), 12)
        o = lathe([(0.385, -0.42), (0.44, -0.4), (0.45, -0.5), (0.40, -0.52)], gold(), 48); o.scale = (1, 1.12, 1)
    group(new_objects(helm), (0, 0, -1.08), (0.06, 0, 0.35), 1.12)
    light((0, -1.0, 0.9), (0, 0, 0), 120, "#ffe090", 0.3, "POINT")
    light((-4, -6, 5), (0, 0, 0.5), 600, "#fff2d0", 2.0); light((3.5, 3.5, 3), (0, 0, 0.5), 1200, "#ffc860", 1.5); light((-3.5, 3.5, 2.5), (0, 0, 0.5), 1000, "#ffe0a0", 1.5)
    sub = shoot(1.0)
    sx, sy = project((0, 0, 1.35)); hx, hy = project((0, 0, -1.0))
    img = backdrop(34, [(0.5, 0.55, 0.3, 0.62)], soft=7, dim=0.7)
    x, y = grid()
    beam = smooth(1.0, 0.0, np.abs(x - sx) / (0.06 + 0.24 * np.clip((y - sy) / 0.5, 0, 1.3))) * smooth(sy, sy + 0.1, y) * smooth(1.05, 0.7, y)
    img = screen(img, glow(sx, sy, 0.5, "#ffc850", 0.7) + rays(sx, sy, "#fff0c0", 0.7, 28, 4, reach=0.8) + tint(beam * 0.5, "#ffe6a0"))
    img = over(img, sub)
    img = screen(img, tint(beam * 0.30, "#fff0c0") + glow(sx, sy, 0.07, "#fffbe8", 0.75) + glow(sx, sy, 0.3, "#ffcf60", 0.22))
    for i in range(3):                         # light winds down to the helm
        t = np.linspace(0, 1, 120); a = t * 9 + i * 2.1; rad = 0.05 + 0.13 * t
        img = screen(img, wisp(sx + rad * np.cos(a), sy + 0.12 + t * (hy - sy) + 0.03 * np.sin(a), 0.003 + 0.003 * np.sin(a), "#fff2b8", 0.75 * np.sin(pi * t) * (0.6 + 0.4 * np.sin(a))))
    img = screen(img, sparks(90, (0.1, 0.05, 0.9, 1), "#fff0b0", (1.5, 6), 1.0, 11))
    finish(img, 54, OUT)

def fate_keeper():
    camera((0, -9.5, 1.0), (0, 0, 1.0), 74)
    world(38, 0.9)
    cl = mat("keepercloth", "#efe4cc", "#a08a68", rough=0.75, scale=3, bump=0.25, edge="#fffbea", edgek=0.5, dirt=1.0)
    inner = mat("keeperstole", "#5a2a7a", "#2a1040", rough=0.7, scale=4, bump=0.25, edge="#c090e0")
    hooded(cl, gold(), hem=-2.4, wide=1.4, seed=11, void=True)
    # A calm mask of gold in the hood.
    mk = ball((0, -0.12, 1.68), (0.34, 0.38, 0.50), mat("maskgold", "#ffd880", "#d8983c", rough=0.38, metal=0.75, scale=4, bump=0.08, edge="#fffbe0", dirt=0.7), seg=96); v = verts(mk)
    vx, vy, vz = v[:, 0], v[:, 1], v[:, 2]; f = smooth(0.0, -0.5, vy)
    n = np.exp(-(vx / 0.16) ** 2) * (np.exp(-((vz + 0.05) / 0.26) ** 2) * 0.16 + np.exp(-((vz + 0.22) / 0.10) ** 2) * 0.12)          # nose
    e = sum(np.exp(-((vx - s * 0.38) / 0.20) ** 2 - ((vz - 0.10) / 0.12) ** 2) for s in (-1, 1)) * -0.17                            # sockets
    l = np.exp(-(vx / 0.24) ** 2) * (np.exp(-((vz + 0.44) / 0.06) ** 2) + np.exp(-((vz + 0.56) / 0.06) ** 2)) * 0.07                 # lips
    br = sum(np.exp(-((vx - s * 0.36) / 0.26) ** 2 - ((vz - 0.27 + 0.2 * (np.abs(vx) - 0.36) ** 2) / 0.07) ** 2) for s in (-1, 1)) * 0.06
    v[:, 1] -= f * (n + e + l + br); set_verts(mk, v)
    for s in (-1, 1):
        ball((s * 0.130, -0.405, 1.725), (0.075, 0.03, 0.022), mat("void", "#0a0304", "#050102", rough=1.0, bump=0), rot=(0, s * 0.12, 0), seg=14)
    # A band of stars round the hood.
    for i in range(7):
        a = pi / 2 + (i - 3) * 0.42; gem_star(4, 0.17 if i != 3 else 0.27, 0.05, 0.05, gold(), at=(1.02 * math.cos(a), 0.1, 1.72 + 1.02 * math.sin(a)))
    tube([(1.02 * math.cos(a), 0.14, 1.72 + 1.02 * math.sin(a)) for a in np.linspace(-0.5, pi + 0.5, 60)], 0.045, gold(), 10)
    light((0, -2.4, 1.6), (0, 0, 1.7), 26, "#fff0d0", 0.3, "POINT")
    # One hand holds the scales out in front.
    glove = mat("keeperglove", "#d8a850", "#7a4a18", rough=0.4, metal=0.8, scale=6, bump=0.2, edge="#fff0b0")
    sleeve(cl, gold(), (0.75, 0, 0.95), (1.05, -0.6, 0.15), (0.42, -1.15, 0.36), flare=0.33, droop=0.65, seed=2)
    sleeve(cl, gold(), (-0.75, 0, 0.95), (-1.05, -0.6, 0.15), (-0.42, -1.15, 0.36), flare=0.33, droop=0.65, seed=5)
    for s in (-1, 1):
        h = hand(glove, curl=0.62, scale=0.85, thumb=-s); h.location = (s * 0.15, -1.42, 0.42); h.rotation_euler = (0.3, -s * 1.2, 0)
    def scales():
        tube([(0, 0, -0.75), (0, 0, 0.62)], [0.05, 0.04], gold(), 12); ball((0, 0, 0.45), 0.09, gold(), seg=20)
        ball((0, 0, -0.78), 0.09, gold(), seg=20)
        t = 0.13
        E_ = {}
        for s in (-1, 1):
            e = np.array((s * 1.28, 0, 0.45 - s * t)); E_[s] = e
            tube(spline([(0, 0, 0.45), (s * 0.45, 0, 0.53 - s * t * 0.35), (s * 0.95, 0, 0.42 - s * t * 0.75), e, e + np.array((s * 0.10, 0, 0.12))], 24), [0.07, 0.05, 0.045, 0.035, 0.012], gold(), 12)
            p = e + np.array((0, 0, -1.12))
            for a in (0.5, 0.5 + 2 * pi / 3, 0.5 + 4 * pi / 3): tube([e, p + np.array((0.46 * math.cos(a), 0.46 * math.sin(a), 0.02))], 0.014, darkgold(), 6)
            o = lathe([(0.0, -0.22), (0.15, -0.21), (0.36, -0.11), (0.48, 0.02), (0.50, 0.04), (0.47, 0.05), (0.34, -0.06), (0.0, -0.15)], gold(), 48); o.location = p
            if s > 0:
                join([ball(tuple(p + np.array((0, 0, 0.09))), (0.27, 0.27, 0.25), seg=20)], 0.05, 0, mat("weight", "#4a3a5a", "#16101e", rough=0.5, scale=4, bump=0.7, edge="#b090d0", cracks=1.0, crack_emit="#a050ff", crack_scale=2.6, crack_w=0.05, emitk=4), disp=0.14, dscale=0.25)
            else:
                gem_star(4, 0.36, 0.12, 0.13, shine("soul", "#ffe48a", 2.6), at=tuple(p + np.array((0, 0, 0.26))))
                light(p + np.array((0, -0.4, 0.3)), (0, 0, 0), 25, "#ffd060", 0.15, "POINT")
    group(new_objects(scales), (0, -1.62, 0.42))
    light((-4, -6, 5.5), (0, 0, 1), 520, "#fff2d8", 2.0); light((3.5, 3.5, 3.5), (0, 0, 1), 1100, "#ffc860", 1.5); light((-3.5, 3.5, 3), (0, 0, 1), 900, "#c8a0ff", 1.5)
    sub = shoot(0.95)
    img = backdrop(38, [(0.5, 0.45, 0.32, 0.3), (0.5, 0.85, 0.5, 0.25)], soft=5, dim=0.62)
    img = screen(img, glow(0.5, 0.26, 0.42, "#ffd880", 0.6) + rays(0.5, 0.2, "#fff0c0", 0.55, 26, 6))
    img = over(img, sub)
    lx, ly = project((-1.28, -1.62, 0.14)); rx, ry = project((1.28, -1.62, -0.26))
    img = screen(img, glow(lx, ly, 0.15, "#ffd870", 0.6) + rays(lx, ly, "#fff0b0", 0.7, 20, 3, reach=0.2) + glow(rx, ry, 0.14, "#9050ff", 0.45))
    img = screen(img, sparks(60, (0, 0, 1, 1), "#ffe9a0", (1.5, 5), 0.9, 12))
    finish(img, 55, OUT)

PICTURES = {40: war_drummer, 41: phoenix, 42: ember_priest, 43: trial_by_fire, 44: riptide, 45: mirror_shade, 46: thought_thief, 47: ice_fisher, 48: elder_seed, 49: old_bear,
    50: echo_grove, 51: grove_colossus, 52: last_bell, 53: oath_sentinel, 54: star_blessing, 55: fate_keeper}

for cid in [int(a) for a in ARGS if a.isdigit()] or sorted(PICTURES):
    reset()
    PICTURES[cid]()
    print("painted", cid, flush=True)
