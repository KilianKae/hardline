"""Paints the campaign's pictures: the parchment of the three acts, the little hills, woods and ruins that
stand on it, the medallions of its stops, and the scenes of the stops in between (camp, merchant, shrine).
Built with the paint box of the special cards (tools/frontline_paint.py): modelled and lit in Blender,
contoured with ink, then worked over with a brush pass.

  /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/gen_frontline_map.py -- [names] [--draft] [--out=DIR]
  $GODOT --headless --path . --import

Names: stamps, seals, sheets, scenes, or single ones such as pines or camp. None paints all (about ten minutes).
Single stamps land in --tmp=DIR and are put together into stamps.webp by the name `atlas`.
FrontMap.STAMPS must list the stamps in the order of STAMPS below."""
import math, os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy
import numpy as np
import frontline_paint as fp
from frontline_paint import _box
from frontline_paint import *
import gen_frontline_scenes as gs              # stones, boards, cloth, people and the brush of the event pictures

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = next((a[6:] for a in ARGS if a.startswith("--out=")), os.path.join(fp.HERE, "..", "assets", "frontline", "map"))
TMP = next((a[6:] for a in ARGS if a.startswith("--tmp=")), tempfile.gettempdir())
fp.TMP = TMP
DRAFT = "--draft" in ARGS
pi = math.pi
CELL = 320
COLS = 8

def stage(w, samples):
    fp.W = w; fp.SAMPLES = 16 if DRAFT else samples
    reset()

def save(name, a, q=90):
    """RGB or straight RGBA, 0..1, as WebP."""
    h, w = a.shape[:2]
    if a.shape[2] == 3:
        a = np.concatenate([a, np.ones((h, w, 1), np.float32)], -1); mode = "RGB"
    else:
        mode = "RGBA"
    im = bpy.data.images.new("out", w, h, alpha=mode == "RGBA"); im.colorspace_settings.name = "sRGB"
    im.alpha_mode = "STRAIGHT"
    im.pixels.foreach_set(np.clip(a, 0, 1)[::-1].astype(np.float32).ravel()); im.update()
    s = bpy.context.scene.render.image_settings
    s.file_format = "WEBP"; s.color_mode = mode; s.quality = q; s.color_depth = "8"
    bpy.context.scene.view_settings.view_transform = "Standard"
    os.makedirs(OUT, exist_ok=True)
    im.save_render(os.path.join(OUT, name + ".webp")); bpy.data.images.remove(im)

# ---------------------------------------------------------------- shapes of a landscape

def r_(seed): return np.random.default_rng(seed)

def land(w, d, f, m, n=90, cols=None, at=(0, 0)):
    """A height field f(x, y) over an ellipse of w by d; what lies at or below zero is cut away."""
    xs = np.linspace(-w, w, n); ys = np.linspace(-d, d, n)
    X, Y = np.meshgrid(xs, ys); Z = f(X, Y)
    V = np.stack([X + at[0], Y + at[1], np.maximum(Z, -0.05)], -1).reshape(-1, 3)
    F = []
    for j in range(n - 1):
        for i in range(n - 1):
            q = (j * n + i, j * n + i + 1, (j + 1) * n + i + 1, (j + 1) * n + i)
            if max(Z[j, i], Z[j, i + 1], Z[j + 1, i], Z[j + 1, i + 1]) > 0.0:
                F.append(q)
    c = None if cols is None else cols(X, Y, Z).reshape(-1, 4)
    return obj("land", V, F, m, True, c)

def peak(X, Y, cx, cy, h, r, seed, rough=0.55, sharp=1.05):
    """One ridged mountain."""
    X = X + 0.16 * (fbm(X * 3 + 70, Y * 3 + 70, seed + 9, 4) - 0.5); Y = Y + 0.16 * (fbm(X * 3 + 90, Y * 3 + 90, seed + 11, 4) - 0.5)
    d = np.hypot(X - cx, (Y - cy) * 1.25) / r
    a = np.arctan2(Y - cy, X - cx)
    ridge = 1 - np.abs(value_noise(a * 1.9 + 30 + seed, d * 2.4 + 10, seed) * 2 - 1)
    ridge2 = 1 - np.abs(value_noise(X * 5 + 50, Y * 5 + 50, seed + 3) * 2 - 1)
    z = h * np.clip(1 - d, 0, 1) ** sharp * (1 - rough * (1 - ridge) * np.clip(d * 2.2, 0, 1)) + 0.20 * h * (ridge2 - 0.5) * np.clip(1 - d, 0, 1)
    return np.where(d < 1, z, -0.05)

def rock_cols(low, mid, top, snow=None, h=1.6, line=0.62, seed=1):
    def f(X, Y, Z):
        k = np.clip(Z / h + (fbm(X * 3 + 20, Y * 3 + 20, seed, 3) - 0.5) * 0.35, 0, 1)[..., None]
        c = np.where(k < 0.4, hexc(low) + (hexc(mid) - hexc(low)) * (k / 0.4), hexc(mid) + (hexc(top) - hexc(mid)) * ((k - 0.4) / 0.6))
        if snow:
            s = smooth(line - 0.04, line + 0.05, k)
            c = c * (1 - s) + hexc(snow) * s
        c = np.where(c < 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
        return np.concatenate([c, np.ones_like(k)], -1)
    return f

def crown(x, y, z, r, m, seed):
    """The leaves of one broad tree."""
    g = r_(seed); parts = [ball((x, y, z), (r, r, r * 0.92), seg=16)]
    for i in range(6):
        a = i * pi / 3 + g.uniform(-0.4, 0.4)
        parts.append(ball((x + math.cos(a) * r * 0.62, y + math.sin(a) * r * 0.62, z + g.uniform(-0.35, 0.35) * r), r * g.uniform(0.45, 0.62), seg=14))
    parts.append(ball((x + g.uniform(-0.2, 0.2) * r, y, z + r * 0.6), r * 0.6, seg=14))
    return join(parts, r * 0.09, 1, m, disp=r * 0.55, dscale=r * 0.34)

def broad(x, y, h, m, bark, seed=1):
    tube([(x, y, 0), (x + 0.02, y, h * 0.5)], [h * 0.07, h * 0.05], bark, 8)
    crown(x, y, h * 0.66, h * 0.33, m, seed)

def pine(x, y, h, m, bark, seed=1):
    g = r_(seed)
    tube([(x, y, 0), (x, y, h * 0.4)], [h * 0.05, h * 0.04], bark, 8)
    n = 4
    for i in range(n):
        z0 = h * (0.16 + 0.19 * i); r = h * (0.27 - 0.052 * i); z1 = z0 + h * (0.34 - 0.015 * i)
        k = 22; ph = g.uniform(0, 6)
        rings = []
        for t in (0.0, 0.10, 0.5, 1.0):
            rr = {0.0: 0.55, 0.10: 1.0, 0.5: 0.5, 1.0: 0.03}[t]
            zz = {0.0: 0.03, 0.10: 0.0, 0.5: 0.42, 1.0: 1.0}[t]
            rings.append([(x + math.cos(a) * r * rr * (1 + 0.20 * math.sin(a * 7 + ph) * (1 - t)), y + math.sin(a) * r * rr * (1 + 0.20 * math.sin(a * 7 + ph) * (1 - t)),
                z0 + (z1 - z0) * zz - 0.05 * h * math.cos(a * 7 + ph) * (1 - t) * 0.4) for a in np.linspace(0, 2 * pi, k, endpoint=False)])
        loft(rings, m)

def bare(x, y, h, m, seed=1, lean=0.0, depth=4):
    """A dead tree."""
    g = r_(seed)
    def limb(p, d, L, r, k):
        q = [np.array(p, float)]
        for _ in range(4):
            d = d + g.normal(0, 0.20, 3) * (1.0, 0.6, 0.5); d = d / np.linalg.norm(d); q.append(q[-1] + d * L / 4)
        tube(spline(q, 10), [r, r * 0.55], m, 7)
        if k > 0:
            for _ in range(int(g.integers(2, 4))):
                i = int(g.integers(2, 5)); e = d + g.normal(0, 0.75, 3) * (1.0, 0.5, 0.55); e[2] = abs(e[2]) * 0.7 + 0.12
                limb(q[i], e / np.linalg.norm(e), L * g.uniform(0.5, 0.72), r * 0.55, k - 1)
    limb((x, y, 0), np.array([lean, 0, 1.0]), h * 0.55, h * 0.055, depth - 1)

def house(x, y, w, d, h, wall, roof, rot=0.0, chim=None, burnt=False):
    def b():
        box((0, 0, h * 0.5), (w, d, h), wall, bevel=0.015)
        t = h * 0.95; e = 0.09
        for s in (-1, 1):
            if burnt and s > 0:
                for i in range(4):
                    k = (i + 0.5) / 4 - 0.5
                    box((k * w * 0.95, s * d * 0.26, h + t * 0.42), (0.045, d * 0.62, 0.045), roof, rot=(-s * math.atan2(t, d * 0.5 + e), 0, 0), bevel=0.0)
                continue
            box((0, s * (d * 0.25 + e * 0.4), h + t * 0.42), (w * 1.14, math.hypot(d * 0.5 + e, t) * 1.02, 0.07), roof, rot=(-s * math.atan2(t, d * 0.5 + e), 0, 0), bevel=0.02)
        for s in (-1, 1):
            plate([(-d * 0.5, 0), (d * 0.5, 0), (0, t * 0.92)], 0.03, wall, at=(s * w * 0.485, 0, h), rot=(0, 0, pi / 2))
        box((-w * 0.18, -d * 0.505, h * 0.36), (w * 0.17, 0.03, h * 0.72), mat("door", "#3a2212", "#1c0f08"), bevel=0.01)
        box((w * 0.24, -d * 0.505, h * 0.55), (w * 0.14, 0.03, h * 0.3), mat("pane", "#20160f", "#0c0806") if burnt else shine("pane_lit", "#ffb347", 1.1), bevel=0.0)
        if chim:
            box((w * 0.3, d * 0.12, h + t * 0.75), (0.12, 0.12, t * 0.7), chim, bevel=0.01)
    return group(new_objects(b), (x, y, 0), (0, 0, rot))

def tower(x, y, r, h, m, roof=None, seed=1, broken=0.0, teeth=8, flag=None, slits=True):
    g = r_(seed); seg = 40
    A = np.linspace(0, 2 * pi, seg, endpoint=False)
    cut = h * (1 - broken * (0.55 + 0.45 * np.sin(A + 0.6 + seed)) * (0.75 + 0.5 * np.interp(A, np.linspace(0, 2 * pi, 14), g.random(14)))) if broken else np.full(seg, h)
    prof = [(1.18, 0.0), (1.06, 0.08), (1.0, 0.2), (0.94, 0.85), (0.94, 0.88), (1.12, 0.93), (1.12, 1.0), (0.86, 1.0), (0.84, 0.86), (0.0, 0.86)]
    if broken:
        prof = [(1.18, 0.0), (1.06, 0.08), (1.0, 0.2), (0.96, 0.6), (0.94, 1.0), (0.70, 1.0), (0.70, 0.3), (0.0, 0.3)]
    rings = [[(x + math.cos(a) * r * k, y + math.sin(a) * r * k, z * cut[i]) for i, a in enumerate(A)] for k, z in prof]
    loft(rings, m, smooth_=False)
    if not broken and not roof:
        for i in range(teeth):
            a = (i + 0.5) * 2 * pi / teeth
            box((x + math.cos(a) * r * 1.0, y + math.sin(a) * r * 1.0, h + r * 0.14), (r * 0.24, r * 0.40, r * 0.32), m, rot=(0, 0, a), bevel=0.01)
    if roof:
        t = lathe([(r * 1.32, 0), (r * 1.26, 0.04), (r * 0.55, r * 1.25), (0.01, r * 2.3)], roof, 32); t.location = (x, y, h)
    if slits:
        for z in (0.42, 0.68):
            if z < 1 - broken:
                box((x - r * 0.25, y - r * 0.93, h * z), (r * 0.16, r * 0.2, h * 0.1), mat("slit", "#0c0806", "#050302"), bevel=0.0)
    if flag:
        top = h + (r * 2.3 if roof else 0.0)
        banner(x, y, top, r * 2.2, flag)

def banner(x, y, z, h, col, wave=0.06, w=0.7):
    tube([(x, y, z - 0.05), (x, y, z + h)], h * 0.018 + 0.008, mat("pole", "#5a3a1e", "#2c1a0c"), 8)
    n = 14; P = []
    for i in range(n + 1):
        u = i / n; dy = math.sin(u * 6.5) * wave * u * 2
        P.append([(x + u * h * w, y + dy, z + h * 0.98 - 0.05 * u * h), (x + u * h * w, y + dy, z + h * (0.56 + 0.147 * u))])
    loft(P, mat("flag" + col, col, col, rough=0.8, bump=0.1, dirt=0.4), closed=False)

def wall(a, b, h, m, thick=0.16, teeth=True, broken=0.0, seed=1):
    a = np.array(a, float); b = np.array(b, float); L = np.linalg.norm(b - a); rot = math.atan2(b[1] - a[1], b[0] - a[0]); g = r_(seed)
    n = max(3, int(L / 0.17))
    for i in range(n):
        c = a + (b - a) * (i + 0.5) / n
        hh = h * (1 - broken * g.random() * (0.6 + 0.8 * abs(math.sin(i * 0.8 + seed))))
        if hh < 0.08: continue
        box((c[0], c[1], hh / 2), (L / n * 1.01, thick, hh), m, rot=(0, 0, rot), bevel=0.008)
        if teeth and i % 2 == 0 and not broken:
            box((c[0], c[1], h + 0.045), (L / n * 0.9, thick, 0.10), m, rot=(0, 0, rot), bevel=0.008)

def rubble(n, w, m, seed=1, size=0.10, y0=-0.5, y1=0.5):
    g = r_(seed)
    for _ in range(n):
        s = size * g.uniform(0.4, 1.2)
        box((g.uniform(-w, w), g.uniform(y0, y1), s * 0.35), (s * g.uniform(0.8, 1.5), s, s * 0.8), m, rot=tuple(g.uniform(-0.5, 0.5, 3)), bevel=s * 0.12, seg=2)

# ---------------------------------------------------------------- materials

def leaf(k="green"):
    c = {"green": ("#6f8a3a", "#34491d", "#b9c46a"), "gold": ("#a87a30", "#5c3a16", "#e0b860"), "pine": ("#4a6640", "#1f3324", "#8ba070"),
        "rust": ("#8d5a30", "#442414", "#cf9450")}[k]
    return mat("leaf" + k, c[0], c[1], rough=0.9, scale=5, bump=0.5, edge=c[2], edgek=0.55, dirt=1.0)

def bark(): return mat("bark", "#6b4a2c", "#2e1c10", rough=0.9, scale=6, bump=0.5)
def stone(k="pale"):
    c = {"pale": ("#c2b08c", "#7d6b4e", "#efe0b8"), "grey": ("#94877a", "#524840", "#cabda8"), "black": ("#4a434c", "#1c181f", "#8f8494")}[k]
    return mat("stone" + k, c[0], c[1], rough=0.85, scale=5, bump=0.5, edge=c[2], edgek=0.6, dirt=0.9, cracks=0.5, crack_scale=4.5, crack_w=0.03)
def thatch(k="#b08a48"): return mat("thatch" + k, k, "#5f4420", rough=0.95, scale=7, bump=0.6, stretch=(6, 1, 1), edge="#e6c888", dirt=0.8)
def plaster(): return mat("plaster", "#dcc8a0", "#a08a62", rough=0.9, scale=4, bump=0.2, dirt=0.9)
def slate(): return mat("slate", "#7a4032", "#3c1c16", rough=0.8, scale=6, bump=0.4, edge="#c07a5c", dirt=0.9)
def brass(): return mat("brass", "#d9a045", "#7a4a16", rough=0.35, metal=1.0, scale=5, bump=0.2, edge="#fff0b8", edgek=0.8, dirt=0.9)
def iron(): return mat("iron", "#8a8488", "#3a353a", rough=0.42, metal=0.9, scale=5, bump=0.35, edge="#e6dfe0", dirt=0.8)
def black_iron(): return mat("blackiron", "#4c464c", "#1a161a", rough=0.40, metal=0.9, scale=5, bump=0.4, edge="#a89ca0", dirt=0.9)

# ---------------------------------------------------------------- stamps

GRASS = dict(low="#7f8a48", mid="#93984f", top="#b5aa62")
def grass_cols(seed): return rock_cols(h=0.7, seed=seed, **GRASS)

def hill(seed, n=2):
    g = r_(seed); c = [(g.uniform(-0.6, 0.6), g.uniform(-0.25, 0.25), g.uniform(0.35, 0.62), g.uniform(0.65, 0.95)) for _ in range(n)]
    def f(X, Y):
        z = np.full_like(X, -0.05)
        for cx, cy, h, r in c:
            d = np.hypot(X - cx, (Y - cy) * 1.3) / r
            z = np.maximum(z, np.where(d < 1, h * (0.5 + 0.5 * np.cos(d * pi)) + 0.05 * (fbm(X * 3 + 9, Y * 3 + 9, seed, 3) - 0.5), -0.05))
        return z
    land(1.6, 1.0, f, painted("grass", rough=0.95, bump=0.35), cols=grass_cols(seed))
    return c

def hills_a():
    hill(3, 3); broad(-0.95, -0.35, 0.55, leaf(), bark(), 3); broad(1.0, -0.2, 0.46, leaf(), bark(), 5)
def hills_b():
    hill(8, 2); pine(0.85, -0.3, 0.7, leaf("pine"), bark(), 3); pine(1.1, -0.15, 0.55, leaf("pine"), bark(), 4)
def woods_a():
    for i, (x, y, h) in enumerate([(-0.75, 0.3, 0.95), (0.05, 0.45, 1.1), (0.8, 0.3, 0.9), (-0.4, -0.1, 1.0), (0.45, -0.1, 0.92), (-1.05, -0.2, 0.7), (0.0, -0.45, 0.8), (1.1, -0.3, 0.62)]):
        broad(x, y, h, leaf(), bark(), i + 1)
def woods_b():
    for i, (x, y, h) in enumerate([(-0.5, 0.2, 0.95), (0.4, 0.25, 1.05), (0.0, -0.25, 0.82), (0.85, -0.2, 0.6)]):
        broad(x, y, h, leaf("gold") if i == 1 else leaf(), bark(), i + 21)
def pines():
    for i, (x, y, h) in enumerate([(-0.95, 0.25, 1.1), (-0.35, 0.4, 1.35), (0.35, 0.35, 1.2), (0.95, 0.2, 1.05), (-0.65, -0.15, 1.05), (0.05, -0.1, 1.2), (0.65, -0.2, 0.95), (-0.25, -0.5, 0.8)]):
        pine(x, y, h, leaf("pine"), bark(), i + 1)
def village():
    house(-0.75, 0.25, 0.85, 0.55, 0.36, plaster(), thatch(), 0.25, stone()); house(0.45, 0.4, 0.75, 0.5, 0.36, plaster(), slate(), -0.35, stone())
    house(0.1, -0.35, 0.7, 0.48, 0.32, plaster(), thatch("#a27c3e"), 0.1, None); broad(1.15, -0.05, 0.62, leaf(), bark(), 4); broad(-1.25, -0.25, 0.5, leaf(), bark(), 7)
def mill():
    hill(12, 1)
    t = lathe([(0.34, 0), (0.30, 0.3), (0.22, 1.0), (0.25, 1.02), (0.24, 1.06)], plaster(), 32); t.location = (0, 0, 0.25)
    r = lathe([(0.29, 0), (0.18, 0.2), (0.01, 0.34)], slate(), 24); r.location = (0, 0, 1.3)
    w = mat("mw", "#7a5630", "#3c2614"); sail = mat("sail", "#eadcb8", "#b8a47a", rough=0.9)
    c = np.array((0, -0.36, 1.32)); tube([c + (0, 0.35, 0), c], 0.03, w, 8)
    for i in range(4):
        a = 0.45 + i * pi / 2; d = np.array((math.cos(a), 0, math.sin(a))); p = np.array((-math.sin(a), 0, math.cos(a)))
        tube([c, c + d * 0.78], 0.018, w, 6)
        v = [c + d * 0.2 + p * 0.02, c + d * 0.78 + p * 0.02, c + d * 0.78 + p * 0.2, c + d * 0.2 + p * 0.2]
        obj("s", v, [(0, 1, 2, 3)], sail, False)
    broad(0.85, -0.2, 0.5, leaf(), bark(), 9)
def watch():
    hill(15, 1)
    tower(0.05, 0.0, 0.26, 1.25, stone(), slate(), flag="#a03028"); wall((-0.9, 0.1), (-0.2, 0.0), 0.34, stone()); wall((0.3, 0.0), (0.95, 0.15), 0.34, stone())
def fields():
    c1 = mat("wheat", "#c9a24e", "#8f6a28", rough=0.95, scale=5, bump=0.6, weave=5, edge="#f0d890"); c2 = mat("crop", "#8a9450", "#56622c", rough=0.95, scale=5, bump=0.6, weave=5); c3 = mat("soil", "#8a6844", "#5a4028", rough=0.95, scale=5, bump=0.6, weave=5)
    for i, (x, y, w, d, m) in enumerate([(-0.7, 0.3, 0.9, 0.6, c1), (0.35, 0.35, 0.95, 0.55, c2), (-0.35, -0.4, 1.0, 0.6, c3), (0.75, -0.3, 0.85, 0.55, c1)]):
        box((x, y, 0.04), (w, d, 0.10), m, rot=(0, 0, 0.12), bevel=0.03)
    broad(1.25, 0.1, 0.45, leaf(), bark(), 2); broad(0.02, 0.0, 0.42, leaf(), bark(), 3)

def range_(seed, cols, m, n=3, h=1.5):
    g = r_(seed); P = [(-0.62 + 0.62 * i + g.uniform(-0.1, 0.1), g.uniform(-0.1, 0.35), h * g.uniform(0.75, 1.0) * (1.15 if i == 1 else 0.78), g.uniform(0.72, 0.9), seed + i * 7) for i in range(n)]
    def f(X, Y):
        z = np.full_like(X, -0.05)
        for cx, cy, hh, r, s in P: z = np.maximum(z, peak(X, Y, cx, cy, hh, r, s))
        return z
    land(1.6, 1.2, f, m, 170, cols)
def mounts_a(): range_(4, rock_cols("#8b7a55", "#94866e", "#b3a68e", "#f4eedd", 1.5, 0.66), painted("rock", rough=0.9, bump=0.4))
def mounts_b(): range_(11, rock_cols("#8b7a55", "#8f7f66", "#a8977c", "#efe6d2", 1.5, 0.78), painted("rock", rough=0.9, bump=0.4), 2, 1.25)
def ruin_tower():
    tower(-0.15, 0.0, 0.34, 1.25, stone("grey"), seed=3, broken=0.62, slits=False); wall((0.25, 0.05), (1.1, 0.25), 0.5, stone("grey"), broken=0.7, seed=3); rubble(16, 1.0, stone("grey"), 2, 0.15, -0.55, -0.15)
def ruin_arch():
    s = stone("grey")
    for x, h in ((-0.95, 0.9), (-0.35, 1.05), (0.25, 1.05), (0.85, 0.5)):
        tube([(x, 0, 0), (x, 0, h)], 0.095, s, 14); box((x, 0, 0.05), (0.3, 0.3, 0.1), s); box((x, 0, h), (0.28, 0.28, 0.09), s)
    for x0 in (-0.95, -0.35):
        P = [(x0 + 0.3 - math.cos(a) * 0.3, 0, 1.08 + math.sin(a) * 0.26) for a in np.linspace(0, pi, 14)]
        tube(P, 0.075, s, 10)
    rubble(18, 1.1, s, 5, 0.14, -0.5, -0.1); bare(1.15, 0.2, 0.9, bark(), 4, 0.15)
def burnt():
    c = mat("char", "#4a3a30", "#1a1210", rough=0.95, scale=5, bump=0.5, edge="#8a7460"); w = mat("ash", "#a08c70", "#54443a", rough=0.95, scale=4, bump=0.3, dirt=1.0)
    house(-0.6, 0.2, 0.85, 0.55, 0.38, w, c, 0.2, stone("grey"), True); house(0.55, 0.1, 0.75, 0.5, 0.34, w, c, -0.3, None, True); bare(1.2, -0.1, 0.8, bark(), 8); rubble(10, 0.9, c, 4, 0.12, -0.6, -0.3)
def bare_wood():
    for i, (x, y, h) in enumerate([(-0.8, 0.2, 1.25), (0.0, 0.3, 1.5), (0.75, 0.2, 1.2), (-0.35, -0.2, 1.05), (0.5, -0.25, 0.95)]): bare(x, y, h, bark(), i + 2, 0.1 * (i - 2))
def rust_wood():
    for i, (x, y, h) in enumerate([(-0.75, 0.2, 0.95), (0.0, 0.35, 1.1), (0.75, 0.2, 0.9), (-0.3, -0.2, 0.85)]): broad(x, y, h, leaf("rust") if i % 2 else leaf("gold"), bark(), i + 31)
    bare(0.55, -0.25, 1.0, bark(), 5)
def stones():
    s = stone("grey")
    for i in range(7):
        a = pi * (0.05 + 0.9 * i / 6); h = 0.55 + 0.25 * math.sin(i * 2.1)
        box((math.cos(a) * 0.95, math.sin(a) * 0.45 - 0.15, h / 2), (0.22, 0.16, h), s, rot=(0.05 * math.sin(i), 0.12 * math.cos(i * 3), a), bevel=0.05)
    box((0, -0.15, 0.1), (0.6, 0.34, 0.16), s, bevel=0.04)

def ash_cols(seed): return rock_cols("#4c4450", "#3c353f", "#2c2630", None, 1.7, seed=seed)
def spikes_a(): range_(21, ash_cols(1), painted("ashrock", rough=0.7, bump=0.5), 3, 1.75)
def spikes_b(): range_(27, ash_cols(2), painted("ashrock", rough=0.7, bump=0.5), 2, 1.55)
def thorns():
    m = mat("thorn", "#4a3c40", "#181114", rough=0.8, scale=6, bump=0.5, edge="#8a7478")
    for i, (x, y, h) in enumerate([(-0.75, 0.15, 1.2), (0.05, 0.25, 1.55), (0.8, 0.1, 1.1), (0.4, -0.25, 0.8)]): bare(x, y, h, m, i + 12, 0.25 * (-1) ** i)
def graves():
    s = stone("black"); g = r_(3)
    for i in range(9):
        x = -0.95 + (i % 5) * 0.46 + g.uniform(-0.08, 0.08) + 0.2 * (i // 5); y = 0.25 - 0.55 * (i // 5); h = g.uniform(0.34, 0.5); t = g.uniform(-0.18, 0.18)
        if i % 3 == 1:
            box((x, y, h * 0.6), (0.07, 0.07, h * 1.2), s, rot=(0, t, 0), bevel=0.01); box((x + t * 0.3, y, h * 0.85), (0.27, 0.07, 0.07), s, rot=(0, t, 0), bevel=0.01)
        else:
            plate([(-0.13, 0)] + [(-math.cos(a) * 0.13, h - 0.13 + math.sin(a) * 0.13) for a in np.linspace(0, pi, 10)] + [(0.13, 0)], 0.08, s, at=(x, y, 0), rot=(0, t, 0), bevel=0.015)
    m = mat("thorn", "#4a3c40", "#181114", rough=0.8, scale=6, bump=0.5, edge="#8a7478"); bare(1.2, 0.3, 1.1, m, 17, -0.3)
def crystals():
    c = mat("soulglass", "#a99ad0", "#4a3f78", rough=0.2, scale=3, bump=0.1, edge="#f0e8ff", emit="#8a78d8", emitk=0.35); g = r_(6)
    for i in range(9):
        a = g.uniform(-0.55, 0.55); h = g.uniform(0.5, 1.15) * (1 - 0.45 * abs(i - 4) / 4); x = (i - 4) * 0.2; r = 0.10 + 0.05 * g.random()
        o = lathe([(r * 0.8, 0), (r, h * 0.65), (0.01, h)], c, 6, False); o.location = (x, g.uniform(-0.2, 0.25), 0); o.rotation_euler = (g.uniform(-0.2, 0.2), a * 0.9 + (i - 4) * 0.10, g.uniform(0, 3))
    rubble(14, 0.95, stone("black"), 8, 0.15, -0.4, 0.1)
def bones():
    b = mat("bone", "#d8caa8", "#8d7a58", rough=0.8, scale=4, bump=0.3, edge="#fff4d8", dirt=1.0)
    for i in range(6):          # ribs of something that was very large
        x = -0.75 + i * 0.3; h = 0.95 * math.sin(0.55 + i * 0.36)
        for s in (-1, 1):
            tube(spline([(x, 0.0, 0.02), (x + 0.02, s * 0.42, h * 0.45), (x + 0.05, s * 0.30, h * 0.9), (x + 0.07, s * 0.05, h)], 14), [0.06, 0.02], b, 8)
    tube(spline([(-1.1, 0, 0.03), (-0.3, 0, 0.10), (0.6, 0, 0.08), (1.15, 0.05, 0.05)], 14), 0.055, b, 8)

def bridge():
    s = stone("pale"); n = 9
    for i in range(n):
        x = -0.8 + 1.6 * (i + 0.5) / n; z = 0.30 * (1 - (x / 0.85) ** 2)
        box((x, 0, z + 0.05), (1.6 / n * 1.02, 0.5, 0.14), s, rot=(0, 0.6 * x * 0.8, 0), bevel=0.012)
        for y in (-0.25, 0.25): box((x, y, z + 0.17), (1.6 / n * 1.02, 0.08, 0.16), s, rot=(0, 0.6 * x * 0.8, 0), bevel=0.012)
def tents():
    c = mat("canvas", "#e4d2a6", "#a88c5a", rough=0.9, scale=4, bump=0.3, edge="#fff6d8", dirt=0.9); r = mat("canvasred", "#b04a30", "#6a2216", rough=0.9, scale=4, bump=0.3, edge="#f0a080", dirt=0.9)
    for x, y, h, m in ((-0.7, 0.2, 0.75, c), (0.65, 0.25, 0.8, c), (0.0, 0.35, 1.05, r)):
        n = 24; rings = [[(x + math.cos(a) * h * k * (1 + 0.06 * math.cos(a * 8)), y + math.sin(a) * h * k * 0.9 * (1 + 0.06 * math.cos(a * 8)), z * h) for a in np.linspace(0, 2 * pi, n, endpoint=False)] for k, z in ((0.62, 0), (0.55, 0.32), (0.22, 0.72), (0.02, 1.0))]
        loft(rings, m); plate([(-0.10 * h, 0), (0.10 * h, 0), (0, 0.42 * h)], 0.04, mat("slit", "#0c0806", "#050302"), at=(x, y - 0.56 * h, 0.0), rot=(-0.28, 0, 0))
    banner(0.0, 0.35, 1.0, 0.55, "#d8a030")
def compass():
    b = brass()
    g1 = new_objects(lambda: (gem_star(4, 1.12, 0.20, 0.16, b), gem_star(4, 0.66, 0.16, 0.10, iron(), rot=(0, pi / 4, 0)), tube([(0.78 * math.cos(a), 0.02, 0.78 * math.sin(a)) for a in np.linspace(0, 2 * pi, 60)], 0.035, b, 8), tube([(0.9 * math.cos(a), 0.02, 0.9 * math.sin(a)) for a in np.linspace(0, 2 * pi, 60)], 0.015, b, 8)))
    group(g1, (0, 0, 0.62), (0.0, 0, 0))

def mound(m, cols, h=0.32):
    land(1.75, 1.15, lambda X, Y: np.where(np.hypot(X / 1.7, Y / 1.1) < 1, h * 0.5 * np.clip(1 - np.hypot(X / 1.7, Y / 1.1), 0, 1) + 0.05 * fbm(X * 3 + 9, Y * 3 + 9, 4, 4) - 0.02, -0.05), m, 110, cols)
def fort():
    mound(painted("grass", rough=0.95, bump=0.35), grass_cols(3)); s = stone()
    tower(-0.75, 0.1, 0.22, 0.95, s, slate()); tower(0.75, 0.1, 0.22, 0.95, s, slate()); tower(0.05, 0.45, 0.34, 1.45, s, flag="#a03028"); wall((-0.75, 0.0), (0.75, 0.0), 0.62, s, 0.2)
    box((0, -0.12, 0.22), (0.26, 0.06, 0.42), mat("slit", "#0c0806", "#050302"), bevel=0.05)
def palace():
    mound(painted("dry", rough=0.95, bump=0.4), rock_cols("#8a7348", "#94794c", "#a08558", h=0.7, seed=6)); s = stone("grey")
    tower(-0.85, 0.15, 0.26, 1.2, s, seed=5, broken=0.4, slits=False); tower(0.8, 0.1, 0.24, 1.35, s, slate()); tower(0.0, 0.5, 0.40, 1.75, s, slate()); tower(0.42, 0.35, 0.2, 1.1, s, slate())
    wall((-0.8, 0.0), (0.0, -0.05), 0.65, s, 0.2, broken=0.25, seed=2); wall((0.0, -0.05), (0.8, 0.0), 0.7, s, 0.2); rubble(14, 1.0, s, 9, 0.14, -0.5, -0.2)
def throne():
    s = stone("black"); r = mat("blackroof", "#3a3040", "#120e16", rough=0.6, scale=5, bump=0.4, edge="#8a7c98", dirt=0.9)
    mound(painted("ashrock", rough=0.7, bump=0.5), ash_cols(4))
    for x, y, rr, h in ((0.0, 0.35, 0.27, 2.0), (-0.42, 0.2, 0.17, 1.45), (0.42, 0.2, 0.17, 1.55), (-0.8, 0.0, 0.14, 1.0), (0.8, 0.0, 0.14, 1.05)): tower(x, y, rr, h, s, r)
    wall((-0.8, -0.05), (0.8, -0.05), 0.72, s, 0.2)
    for x in (-0.42, 0.0, 0.42): box((x, -0.02 - 0.18 * (x != 0), 1.0 if x else 1.25), (0.07, 0.3, 0.17), shine("soul", "#8a5cff", 0.95), bevel=0.0)
    box((0, -0.17, 0.35), (0.24, 0.06, 0.4), shine("soul", "#8a5cff", 0.95), bevel=0.05)

STAMPS = [hills_a, hills_b, woods_a, woods_b, pines, village, mill, watch,
    fields, mounts_a, mounts_b, ruin_tower, ruin_arch, burnt, bare_wood, rust_wood,
    stones, spikes_a, spikes_b, thorns, graves, crystals, bones, bridge,
    tents, compass]
KEEPS = [fort, palace, throne]     # where the Warlords sit, twice as large

# Land has no edge: its foot runs out into the paper.
SOFT = {hills_a: 0.10, hills_b: 0.10, mill: 0.08, watch: 0.08, mounts_a: 0.13, mounts_b: 0.13, spikes_a: 0.13, spikes_b: 0.13, fort: 0.09, palace: 0.09, throne: 0.09}

def stamp(fn, cell):
    stage(cell * 2, 24)
    el = math.radians(32); R = 12
    up = 0.62 if fn not in KEEPS else 0.95
    c = camera((0, -R * math.cos(el), up + R * math.sin(el)), (0, 0, up), 60)
    c.data.type = "ORTHO"; c.data.ortho_scale = 3.3 if fn not in KEEPS else 4.2
    if fn is compass: c.location = (0, -R, 0.62); c.rotation_euler = (pi / 2, 0, 0)
    world(31, 0.75)
    light((-5, -4, 6.5), (0, 0, 0.4), 900, "#fff0cc", 1.2); light((4, 3, 4), (0, 0, 0.6), 160, "#c8b8ff", 2.0)
    fn()
    a = shoot(1.05, ink=0.85, inkcol="#2a170c")
    if fn in SOFT:
        n = fp.W; rows = np.arange(n)[:, None]; low = np.where(a[..., 3] > 0.5, rows, -1).max(0).astype(np.float32); low = np.where(low < 0, np.median(low[low >= 0]), low)
        low = _box(low[None], n // 24, 1)[0]
        x, y = grid(); f = smooth(0.0, SOFT[fn], (low - rows) / n + 0.03 * (fbm(x * 14, y * 14, 6, 4) - 0.5))
        if fn in KEEPS: f = f * smooth(0.03, 0.17, np.minimum(x, 1 - x) + 0.03 * (fbm(x * 14, y * 14, 8, 4) - 0.5))
        a = a * f[..., None]
    al = a[..., 3]
    # The brush pass works on whole pictures: give it parchment behind the shape.
    bg = hexc("#c9ac78")
    rgb = a[..., :3] + bg * (1 - al[..., None])
    rgb = kuwahara(rgb, 5) * 0.65 + rgb * 0.35
    g = rgb.mean(-1, keepdims=True); rgb = (g + (rgb - g) * 0.80) * (0.80 + 0.20 * bg / bg.max()) * 1.10
    if fn not in (compass,):
        # A shadow washed onto the paper, falling away from the light.
        n = fp.W; sh = np.roll(np.roll(blur(al, 16), int(n * 0.030), 1), int(n * 0.012), 0)
        x, y = grid(); sh = np.clip(sh * 1.1, 0, 1) * smooth(0.36, 0.60, y) * (0.75 + 0.5 * (fbm(x * 9, y * 9, 4) - 0.5)) * 0.55
        for q in (0, 1): sh = sh * np.moveaxis(smooth(0, 0.06, x) * smooth(0, 0.06, 1 - x), 0, q) if q == 0 else sh * smooth(0, 0.06, 1 - y)
    else:
        sh = np.zeros_like(al)
    out = al + sh * (1 - al)
    col = (rgb * al[..., None] + hexc("#3a2414") * (sh * (1 - al))[..., None]) / np.maximum(out, 1e-4)[..., None]
    z = np.concatenate([col * out[..., None], out[..., None]], -1)
    z = z.reshape(cell, 2, cell, 2, 4).mean((1, 3))
    np.save(os.path.join(TMP, "stamp_%s.npy" % fn.__name__), z)

def atlas():
    rows = math.ceil(len(STAMPS) / COLS)
    a = np.zeros((rows * CELL, COLS * CELL, 4), np.float32)
    for i, fn in enumerate(STAMPS):
        p = os.path.join(TMP, "stamp_%s.npy" % fn.__name__)
        if os.path.exists(p): a[i // COLS * CELL:(i // COLS + 1) * CELL, i % COLS * CELL:(i % COLS + 1) * CELL] = np.load(p)
    k = np.zeros((CELL * 2, CELL * 6, 4), np.float32)
    for i, fn in enumerate(KEEPS):
        p = os.path.join(TMP, "stamp_%s.npy" % fn.__name__)
        if os.path.exists(p): k[:, i * CELL * 2:(i + 1) * CELL * 2] = np.load(p)
    for n, z in (("stamps", a), ("keeps", k)):
        z[..., :3] = z[..., :3] / np.maximum(z[..., 3:4], 1e-3); save(n, z, 92)

# ---------------------------------------------------------------- medallions

def torus(r, t, m, n=160, seg=16, wave=None, y=0.0):
    P = []
    for i in range(n):
        a = i * 2 * pi / n; q = t * (wave(a) if wave else 1)
        P.append([((r + q * math.cos(b)) * math.cos(a), y - q * math.sin(b) * 0.8, (r + q * math.cos(b)) * math.sin(a)) for b in np.linspace(0, 2 * pi, seg, endpoint=False)])
    P.append(P[0]); return loft(P, m)

def studs(n, r, s, m, y=-0.10, a0=0.0):
    for i in range(n): ball((r * math.cos(a0 + i * 2 * pi / n), y, r * math.sin(a0 + i * 2 * pi / n)), (s, s * 0.8, s), m, seg=18)

def spike(a, r0, r1, w, m, y=0.0, d=0.09):
    c, s = math.cos(a), math.sin(a); e = np.array((c, 0, s)); p = np.array((-s, 0, c)); o_ = np.array((0, y, 0))
    v = [e * r0 + p * w + o_, e * r0 - p * w + o_, e * r1 + o_, e * r0 * 1.02 + o_ + (0, -d, 0), e * r0 * 1.02 + o_ + (0, d, 0)]
    q = obj("spike", v, [(0, 3, 2), (3, 1, 2), (1, 4, 2), (4, 0, 2), (0, 1, 3), (0, 4, 1)], m, False); recalc(q); return q

def ring_stop():
    b = brass(); torus(1.0, 0.13, b); torus(0.85, 0.045, black_iron(), y=-0.06); studs(8, 1.0, 0.075, b, -0.11, pi / 8)
def ring_foe():
    m = iron(); torus(1.0, 0.14, m); torus(0.84, 0.045, brass(), y=-0.06)
    for i in range(4):
        a = pi / 4 + i * pi / 2; spike(a, 1.02, 1.36, 0.16, m); studs(1, 1.0, 0.10, brass(), -0.12, a)
def ring_elite():
    m = black_iron(); g = brass(); torus(1.0, 0.16, m, wave=lambda a: 1 + 0.12 * math.cos(a * 12)); torus(0.83, 0.05, g, y=-0.08); torus(1.13, 0.035, g, y=-0.08)
    for i in range(12): spike(i * pi / 6 + pi / 2, 1.1, 1.52 if i % 3 == 0 else 1.30, 0.13 if i % 3 == 0 else 0.09, m if i % 3 else g)
    studs(4, 1.0, 0.115, g, -0.14, pi / 2)
def ring_boss():
    m = black_iron(); g = brass(); torus(1.0, 0.13, g, 220); torus(1.16, 0.06, m, 220, y=0.02); torus(0.87, 0.04, m, 220, y=-0.06)
    for k in range(2):                       # two thorn stems wound around the frame
        P = [((1.10 + 0.09 * math.cos(a * 9 + k * pi)) * math.cos(a), -0.10 - 0.09 * math.sin(a * 9 + k * pi), (1.10 + 0.09 * math.cos(a * 9 + k * pi)) * math.sin(a)) for a in np.linspace(0, 2 * pi, 260)]
        tube(P, 0.034, m, 8)
    for i in range(24):
        a = i * pi / 12 + 0.06; spike(a, 1.17, 1.32 + 0.05 * (i % 2), 0.05, m, -0.05)
    for i in range(5):                       # the crown on top
        a = pi / 2 + (i - 2) * 0.20; spike(a, 1.12, 1.62 - 0.09 * abs(i - 2), 0.11, g, -0.05, 0.12); ball(((1.62 - 0.09 * abs(i - 2)) * math.cos(a), -0.05, (1.62 - 0.09 * abs(i - 2)) * math.sin(a)), 0.055, g, seg=18)
    ruby = mat("ruby", "#c02020", "#5a0808", rough=0.12, coat=1.0, bump=0.02, edge="#ff9a80")
    ball((0, -0.17, 1.10), (0.10, 0.08, 0.10), ruby, seg=24)
    for a in (pi * 1.5, 0.0, pi): ball((1.02 * math.cos(a), -0.14, 1.02 * math.sin(a)), (0.085, 0.07, 0.085), ruby, seg=24); torus(0.0001, 0.0001, g, 4, 4)
def dish():
    m = mat("enamel", "#ffffff", "#c4c4c4", rough=0.35, coat=0.6, scale=4, bump=0.35, dirt=0.3)
    lathe_ = lathe([(0.0, 0.0), (0.45, 0.03), (0.80, 0.12), (0.95, 0.2)], m, 96); lathe_.rotation_euler = (pi / 2, 0, 0)
    torus(0.62, 0.012, m, y=-0.03)
def wax():
    m = mat("wax", "#b02a1c", "#7a140e", rough=0.32, coat=0.7, scale=2.5, bump=0.12, sss=0.15, edge="#ff9a7a", edgek=0.35, dirt=0.8); g = r_(5)
    ph = g.uniform(0, 6, 5); f = lambda a: 1.04 + 0.05 * math.sin(3 * a + ph[0]) + 0.05 * math.sin(5 * a + ph[1]) + 0.03 * math.sin(9 * a + ph[2])
    prof = [(1.0, 0.12), (1.03, 0.02), (0.98, -0.10), (0.88, -0.15), (0.80, -0.13), (0.755, -0.045), (0.70, -0.03), (0.0, -0.03)]
    loft([[(math.cos(a) * r * (f(a) if r > 0.79 else 1.0), y, math.sin(a) * r * (f(a) if r > 0.79 else 1.0)) for a in np.linspace(0, 2 * pi, 120, endpoint=False)] for r, y in prof], m)
def coin():
    g = brass(); o = lathe([(0.0, 0.0), (0.72, 0.0), (0.80, -0.09), (0.95, -0.09), (1.0, 0.0), (0.98, 0.12)], g, 90); o.rotation_euler = (pi / 2, 0, 0); o.scale = (1.3, 1.3, 1.3)
    gem_star(4, 0.72, 0.22, 0.14, g)
def standard():
    """The warband's banner on the map: pale cloth, coloured and marked by the game."""
    p = mat("polewood", "#8a6034", "#4a2c14"); g = brass()
    tube([(0, 0.05, -1.5), (0, 0.05, 1.42)], 0.05, p, 12); spike(pi / 2, 1.38, 1.78, 0.10, g, 0.05); ball((0, 0.05, 1.40), 0.09, g, seg=20)
    tube([(-0.72, 0, 1.12), (0.72, 0, 1.12)], 0.045, p, 12)
    for s in (-1, 1): ball((s * 0.74, 0, 1.12), 0.075, g, seg=20)
def standard_cloth():
    m = mat("cloth", "#ffffff", "#d0d0d0", rough=0.85, scale=4, bump=0.25, dirt=0.6); n = 30; R = []
    for j in range(16):
        v = j / 15; row = []
        for i in range(n + 1):
            u = i / n * 2 - 1; tail = 0.34 * (1 - abs(u)) if v > 0.999 else 0.0
            row.append((u * 0.62 * (1 - 0.05 * v), -0.05 - 0.07 * math.sin(u * 5 + v * 2.4) * (0.3 + v), 1.12 - v * (1.35 + 0.30 * (1 - abs(u)))))
        R.append(row)
    loft(R, m, closed=False)

SEALS = {ring_stop: (256, 2.9), ring_foe: (256, 2.9), ring_elite: (320, 3.2), ring_boss: (640, 3.5), dish: (256, 2.9), wax: (256, 2.9), coin: (96, 2.9), standard: (320, 3.7), standard_cloth: (320, 3.7)}

def seal(fn):
    n, scale = SEALS[fn]
    stage(n * 2, 48)
    c = camera((0, -12, 0.1 if fn in (ring_boss, standard, standard_cloth) else 0), (0, 0, 0.1 if fn in (ring_boss, standard, standard_cloth) else 0), 60); c.data.type = "ORTHO"; c.data.ortho_scale = scale
    world(38 if fn not in (dish, standard_cloth) else 38, 0.8 if fn not in (dish, standard_cloth) else 0.6, flat="#9a9a9a" if fn in (dish, standard_cloth) else None)
    white = fn in (dish, standard_cloth)
    light((-3.5, -5, 5), (0, 0, 0), 420, "#ffffff" if white else "#fff0d0", 1.4); light((4, -3, -3), (0, 0, 0), 60, "#ffffff" if white else "#ffb060", 2.0); light((2, 3, 4), (0, 0, 0), 260, "#ffffff" if white else "#d0d8ff", 1.0)
    fn()
    a = shoot(1.0, ink=0.0 if fn is dish else 0.7, inkcol="#120806")
    a = a.reshape(n, 2, n, 2, 4).mean((1, 3)); a[..., :3] = a[..., :3] / np.maximum(a[..., 3:4], 1e-3)
    save(fn.__name__, a, 95)

# ---------------------------------------------------------------- the parchment

SW, SH = 2048, 1280

def sheet(act):
    """The paper of one act: a relief under washes of colour, stained, creased and foxed."""
    y, x = np.mgrid[0:SH, 0:SW].astype(np.float32); x = x / SH; y = y / SH        # in heights, so noise stays round
    fp.W = 1024
    pal = [("#d9bf8a", "#8c9a55", "#a98f4e", "#7fa0a0", 0.34), ("#cfae7c", "#a0703c", "#8a5a3a", "#8a8a80", 0.40), ("#a79a92", "#6a5f70", "#4c4356", "#8d84b4", 0.50)][act]
    paper, wash1, wash2, cool, k = pal
    s = 40 * act
    wx = fbm(x * 2 + 5, y * 2 + 5, 60 + s) * 0.8; wy = fbm(x * 2 + 15, y * 2 + 9, 61 + s) * 0.8
    h = fbm(x * 2.6 + wx, y * 2.6 + wy, 3 + s, 7)
    if act: h = h * 0.55 + (1 - np.abs(fbm(x * 3.0 + wx, y * 3.0 + wy, 9 + s, 7) * 2 - 1)) * 0.45
    hb = blur(h, 2.0)
    gy, gx = np.gradient(hb); shade = np.clip((-gx * 0.75 - gy * 0.65) * 240, -1, 1) * -1
    img = np.ones((SH, SW, 3), np.float32) * hexc(paper)
    # Washes of water colour gather a darker edge where they dried.
    for col, sd, lo, amt, f in ((wash1, 21, 0.50, k, 1.7), (wash2, 33, 0.55, k * 0.9, 2.3), (cool, 47, 0.60, k * 0.55, 1.9)):
        n = fbm(x * f + wx * 0.7 + 3, y * f + wy * 0.7 + 8, sd + s, 6)
        m = smooth(lo - 0.05, lo + 0.05, n); edge = np.exp(-((n - lo) / 0.013) ** 2)
        img = mix(img, col, m * amt * (0.65 + 0.7 * fbm(x * 9, y * 9, sd + 5, 4))); img = mix(img, "#5a4028", edge * 0.16)
    img = img * (1 + shade * (0.13 + 0.06 * act))[..., None]
    # Contour lines in thin ink where the land rises.
    lv = h * 26; d = np.abs(lv - np.round(lv)) / np.maximum(np.hypot(*np.gradient(lv)), 1e-3)
    img = mix(img, "#4a3018", (1 - smooth(0.5, 1.5, d)) * 0.13 * smooth(0.45, 0.62, h))
    # Fibres, foxing, stains, creases.
    img = img * (1 + 0.11 * (fbm(x * 220, y * 90, 71, 2) - 0.5) + 0.12 * (fbm(x * 38, y * 38, 72, 4) - 0.5) + 0.16 * (fbm(x * 5, y * 5, 73, 4) - 0.5))[..., None]
    for q, r, k_ in ((60, 0.84, 0.28), (26, 0.86, 0.18)):       # foxing: rusty freckles, large and small
        n = fbm(x * q + wx * 2, y * q + wy * 2, 77 + s + q, 2); img = mix(img, "#6b4520", smooth(r, r + 0.10, n) * k_)
    for p, v in ((SW / SH / 3, 1), (2 * SW / SH / 3, 1), (0.5, 0)):
        q = (x if v else y) - p + 0.003 * (fbm(x * 9, y * 9, 82, 3) - 0.5)
        img = img * (1 - 0.20 * np.exp(-(q / 0.0016) ** 2) + 0.13 * np.exp(-((q - 0.004) / 0.003) ** 2) - 0.05 * np.exp(-np.abs(q) / 0.02))[..., None]
    if act == 2:                             # burnt through in places, with an ember's last glow gone violet
        n = fbm(x * 2.1 + wx, y * 2.1 + wy, 95, 6); img = mix(img, "#1c1418", smooth(0.62, 0.70, n) * 0.55)
    save("sheet_%d" % act, np.clip(img, 0, 1), 86)

# ---------------------------------------------------------------- the scenes between battles

def crop(img):
    n = img.shape[0]; h = n * 9 // 16; t = (n - h) // 2
    return img[t:t + h]

def scene_finish(img, name, brush=1.8, vign=0.45, q=86, sat=1.05):
    x, y = grid(); img = np.clip(img, 0, 1).astype(np.float32)
    n = fbm(x * 40, y * 40, 5, 3) * 12.5; W = fp.W; amp = 0.35 * W / 1024
    img = img[np.clip((y * W + np.sin(n) * amp).astype(int), 0, W - 1), np.clip((x * W + np.cos(n) * amp).astype(int), 0, W - 1)]
    img = kuwahara(img, brush) * 0.45 + img * 0.55; img = np.clip(img + (img - blur(img, 2.2)) * 0.45, 0, 1)
    b = np.clip(img - 0.6, 0, 1) * 1.6; img = screen(img, (blur(b, 14) + blur(b, 50)) * 0.25)
    g = img.mean(-1, keepdims=True); img = np.clip(g + (img - g) * sat, 0, 1)
    img = img * (1 + (fbm(x * 130, y * 130, 9, 2)[..., None] - 0.5) * 0.05)
    d = np.hypot((x - 0.5) * 1.0, (y - 0.48) * 1.5) / 0.72; img = img * (1 - vign * smooth(0.45, 1.05, d))[..., None]
    save(name, crop(img), q)

def night(top, low, glow_, gx=0.5, gy=0.5, stars=1.0, seed=1):
    x, y = grid(); t = smooth(0.2, 0.62, y)[..., None]
    img = hexc(top) * (1 - t) + hexc(low) * t
    c = haze(k=0.6, scale=2.6, seed=seed, lo=0.42, hi=0.75, stretch=2.6); img = mix(img, glow_, c * 0.35 * smooth(0.65, 0.3, y))
    if stars:
        img = screen(img, sparks(140, (0, 0.2, 1, 0.5), "#e8e0ff", (0.8, 2.6), 0.55 * stars, seed + 3, glowk=0.3))
    return img.astype(np.float32)

def ground(col1, col2, h=0.12, w=15, d=13, y0=-10, scale=0.8, seed=3):
    land(w, d, lambda X, Y: 0.06 + h * fbm(X * scale + 30, Y * scale + 30, seed, 5) + 0.02, mat("ground", col1, col2, rough=0.95, scale=1.6, bump=0.7, dirt=0.8, edge=None), 160, at=(0, y0 + d))

EMBLEMS = 56 * 2                             # FrontArt.PARTS follow its 56 ICONS, two cells each, 12 to a row
_icons = {}
def emblem(f, u, v):
    """How much of faction f's crest covers u, v (both 0..1)."""
    if not _icons:
        im = bpy.data.images.load(os.path.join(fp.HERE, "..", "assets", "frontline", "icons", "fine_192.png")); w, h = im.size
        q = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(q); _icons[0] = q.reshape(h, w, 4)[::-1].copy()
    c = EMBLEMS + f * 2 + 1; A = _icons[0][c // 12 * 192:c // 12 * 192 + 192, c % 12 * 192:c % 12 * 192 + 192, 3]
    u = np.asarray(u); v = np.asarray(v); inside = (u > 0) & (u < 1) & (v > 0) & (v < 1)
    return np.where(inside, A[np.clip((v * 192).astype(int), 0, 191), np.clip((u * 192).astype(int), 0, 191)], 0.0)

CLOTH = ["#8e2a1c", "#1f4a7c", "#2c6138", "#a07a22"]
def dyed(field, trim, k_trim, k_mark):
    f, t = np.asarray(lin(field)), np.asarray(lin(trim)); k = np.clip(np.maximum(k_trim, k_mark), 0, 1)[..., None]
    return f * (1 - k) + t * k

def hung(x, y, top, w, h, f, rot=0.0):
    """A banner on its pole: a swallow-tailed cloth with a gold hem and the faction's crest."""
    def b():
        m = mat("pole2", "#6a4524", "#2c1a0c"); tube([(0, 0.05, 0), (0, 0.05, top + 0.12)], 0.04, m, 12); tube([(-w * 0.62, 0, top), (w * 0.62, 0, top)], 0.028, m, 10)
        for q in (-0.62, 0.62): ball((q * w, 0, top), 0.05, brass(), seg=16)
        spike(pi / 2, top + 0.1, top + 0.42, 0.07, brass(), 0.05)
        U, V = np.meshgrid(np.linspace(-1, 1, 110), np.linspace(0, 1, 170)); L = 1 - 0.20 * (1 - np.abs(U))
        Z = top - 0.02 - V * h * L; Y = -0.05 - (0.012 + 0.045 * V) * np.cos(U * 8.5 + V * 0.9) * (0.35 + 0.65 * np.abs(U)) - 0.06 * V * np.sin(U * 1.8 + 0.6)
        hem = np.maximum(smooth(0.80, 0.83, np.abs(U)) * (1 - smooth(0.91, 0.94, np.abs(U))), smooth(0.900, 0.915, V) * (1 - smooth(0.955, 0.970, V)))
        r = 0.62 * w; mark = emblem(f, 0.5 + U * w * 0.5 / r, 0.5 + (V * L - 0.42) * h / r)
        loft(np.stack([U * w * 0.5 * (1 - 0.05 * V), Y, Z], -1), painted("dyed", rough=0.85), closed=False, cols=dyed(CLOTH[f], "#e0b45a", hem, smooth(0.35, 0.65, mark)))
    return group(new_objects(b), (x, y, 0), (0, 0, rot))

def shield(x, y, z, r, f, tilt=-0.28, rot=0.0):
    def b():
        A, R = np.meshgrid(np.linspace(0, 2 * pi, 150), np.linspace(0.001, 1, 80)); X = R * np.cos(A); Z = R * np.sin(A)
        k = emblem(f, 0.5 + X / 1.35, 0.5 - Z / 1.35); quarter = 0.75 + 0.25 * (np.sign(X * Z) > 0)
        c = dyed(CLOTH[f], "#e8c878", smooth(0.80, 0.82, R) * (1 - smooth(0.86, 0.88, R)), smooth(0.35, 0.65, k)); c[..., :3] *= quarter[..., None]
        loft(np.stack([X * r, -0.16 * r * (1 - R ** 2), Z * r], -1), painted("dyed2", rough=0.5, bump=0.15), closed=False, cols=c)
        torus(r, r * 0.075, iron(), 70, 10)
        for i in range(8): ball((math.cos(i * pi / 4) * r, -0.07 * r, math.sin(i * pi / 4) * r), r * 0.05, brass(), seg=10)
    return group(new_objects(b), (x, y, z), (tilt, 0, rot))

def pavilion(x, y, r, h, f, rot=0.0, lit=1.0):
    """A round tent: striped panels, a scalloped valance, curtains drawn back from a lamplit inside."""
    stripe = mat("ts%d" % f, CLOTH[f], "#2a1410", rough=0.95, scale=3, bump=0.12, dirt=0.35); pale = mat("canvas", "#c9b68e", "#7a6442", rough=0.95, scale=3, bump=0.12, dirt=0.45)
    def b():
        n = 18; wall_ = 0.42 * h
        def P(a, q, z): return (math.cos(a) * q, math.sin(a) * q, z)
        for i in range(n):
            m = stripe if i % 2 else pale; As = -pi / 2 + (np.linspace(0, 1, 9) + i - n / 2) * 2 * pi / n; sag = np.sin(np.linspace(0, pi, 9))
            R = []
            for t in np.linspace(0, 1, 16):
                q = r * (1.06 * (1 - t) ** 1.5 + 0.035); R.append([P(a, q * (1 - 0.035 * g * (1 - t)), wall_ + (h - wall_) * t - 0.03 * g * r * (1 - t)) for a, g in zip(As, sag)])
            loft(R, m, closed=False)
            loft([[P(a, r * 1.075, wall_ + 0.02 - k * (0.05 + 0.075 * g) * h) for a, g in zip(As, sag)] for k in (0, 0.5, 1)], stripe if i % 2 == 0 else pale, closed=False)
            if abs(i + 0.5 - n / 2) > 1.1: loft([[P(a, r * (1 + 0.022 * math.cos(j * pi / 2) * (1.6 - z)), z * wall_) for j, a in enumerate(As)] for z in (0, 0.5, 1)], m, closed=False)
        w = r * 0.36
        U, V = np.meshgrid(np.linspace(-1, 1, 40), np.linspace(0, 1, 40)); k = np.exp(-(U / 0.62) ** 2 - ((V - 0.38) / 0.40) ** 2) * lit      # a lamp somewhere inside
        c = np.asarray(lin("#38140a")) * (1 - k[..., None]) + np.asarray(lin("#ffa43c")) * k[..., None]; c[..., 3] = 0.12 + k * 0.75
        loft(np.stack([U * w, np.full_like(U, -r * 0.90), V * wall_], -1), painted("inside", rough=1.0, emitk=0.75), closed=False, cols=c)
        for s in (-1, 1): loft([[(s * w * (1.05 - 0.75 * u * (0.30 + 0.70 * abs(z - 0.40) / 0.6)), -r * 0.97 - 0.05 * math.sin(u * 14), z * wall_) for u in np.linspace(0, 1, 24)] for z in np.linspace(0, 1, 14)], pale, closed=False)
        tube([P(a, r * 1.08, wall_ + 0.02) for a in np.linspace(0, 2 * pi, 90)], 0.022, brass(), 8)
        ball((0, 0, h + 0.05), 0.08, brass(), seg=18); tube([(0, 0, h), (0, 0, h + 0.55)], 0.018, brass(), 8)
        loft([[(u * 0.55, 0.04 * math.sin(u * 7), h + 0.52 - v * 0.24 * (1 - u) - u * 0.12) for u in np.linspace(0, 1, 14)] for v in (0, 0.5, 1)], stripe, closed=False)
        for i in range(8):
            a = i * pi / 4 + 0.2; tube([P(a, r * 1.07, wall_), P(a, r * 1.55, 0.0)], 0.012, mat("rope", "#a88c5c", "#5a4428"), 5)
    return group(new_objects(b), (x, y, 0), (0, 0, rot))

def traveller(x, y, rot, col, standing=False, seed=1):
    """Somebody in a hooded cloak; looks towards -y before the turn."""
    m = mat("cloak" + col, col, "#120c10", rough=0.95, scale=3, bump=0.2, dirt=0.4); skin = mat("skin", "#7c5038", "#442418", rough=0.6, bump=0.05); boot = mat("boot", "#4a3020", "#1a0e08", rough=0.7)
    k = 1.42 if standing else 1.0
    def b():
        prof = [(0.0, 0.40), (0.12, 0.40), (0.35, 0.36), (0.6, 0.30), (0.8, 0.27), (0.92, 0.21), (1.0, 0.13)]
        zs = np.linspace(0, 1, 26); rr = np.interp(zs, *zip(*prof)); A = np.linspace(0, 2 * pi, 90, endpoint=False)
        R = [[(math.cos(a) * q * 1.08 * (1 + 0.085 * (1 - z) ** 0.7 * math.cos(a * 11 + seed + 2 * z)), math.sin(a) * q * (0.85 if standing else 1.0) * (1 + 0.085 * (1 - z) ** 0.7 * math.cos(a * 11 + seed + 2 * z)) - (0.0 if standing else 0.10 * z + 0.46 * max(0.0, -math.sin(a)) ** 0.6 * float(smooth(0.66, 0.50, z))), max(z * k * 0.98, 0.0 if standing else 0.13)) for a in A] for z, q in zip(zs, rr)]
        loft(R, m); t = k * 0.98; f = 0.0 if standing else -0.12
        o = ball((0, f + 0.03, t + 0.14), (0.175, 0.20, 0.215), m, seg=36); cap((0, f + 0.10, t + 0.26), (0, f + 0.27, t + 0.17), 0.11, 0.03, m)
        ball((0, f - 0.035, t + 0.115), (0.10, 0.11, 0.13), skin, seg=24); cap((0, f - 0.135, t + 0.135), (0, f - 0.155, t + 0.095), 0.014, 0.022, skin)
        ball((0, f - 0.085, t + 0.035), (0.085, 0.075, 0.085), mat("beard%d" % (seed % 3), ("#3a2416", "#6a5a4a", "#7a4018")[seed % 3], "#140c08", rough=1.0, scale=9, bump=0.6), seg=20)
        for s in (-1, 1): ball((s * 0.042, f - 0.128, t + 0.150), (0.018, 0.012, 0.010), mat("eye", "#0c0806", "#0c0806", rough=0.3), seg=10)
        q = new_objects(lambda: torus(0.135, 0.032, m, 50, 10)); group(q, (0, f - 0.135, t + 0.13), (-0.12, 0, 0))
        for s in (-1, 1):
            if standing: cap((s * 0.24, -0.02, t * 0.82), (s * 0.34, -0.12, t * 0.52), 0.09, 0.07, m); cap((s * 0.12, -0.10, 0.10), (s * 0.12, -0.34, 0.05), 0.09, 0.075, boot)
            else:
                cap((s * 0.22, -0.12, 0.78), (s * 0.25, -0.38, 0.56), 0.095, 0.075, m); cap((s * 0.25, -0.38, 0.56), (s * 0.13, -0.60, 0.66), 0.075, 0.055, m); ball((s * 0.12, -0.66, 0.68), 0.052, skin, seg=16)
                cap((s * 0.16, -0.20, 0.44), (s * 0.18, -0.56, 0.44), 0.12, 0.10, boot); cap((s * 0.18, -0.56, 0.42), (s * 0.18, -0.60, 0.10), 0.09, 0.07, boot); cap((s * 0.18, -0.58, 0.06), (s * 0.18, -0.80, 0.05), 0.075, 0.06, boot)
        if standing: tube([(0.38, -0.20, 0), (0.38, -0.20, 2.35)], 0.022, mat("pole2", "#6a4524", "#2c1a0c"), 8); lathe([(0.0, 0.34), (0.055, 0.10), (0.02, 0.0)], iron(), 4).location = (0.38, -0.20, 2.33)
    return group(new_objects(b), (x, y, 0), (0, 0, rot))

def timber(): return mat("timber", "#7c5632", "#2e1c0e", rough=0.85, scale=3, bump=0.5, stretch=(1, 4, 4), edge="#c89a62")
def crate(x, y, s, rot=0.0, z=0.0):
    w = timber(); d = mat("dark", "#1c120a", "#0c0806", rough=1.0)
    def b():
        box((0, 0, s / 2), (s * 0.9, s * 0.9, s * 0.92), d, bevel=0.0)
        for a in range(4):
            def side():
                for i in range(4): box((0, -s * 0.47, s * (0.14 + 0.24 * i)), (s * 0.94, s * 0.05, s * 0.215), w, bevel=0.012)
                for q in (-1, 1): box((q * s * 0.43, -s * 0.51, s / 2), (s * 0.13, s * 0.05, s), w, bevel=0.012)
                box((0, -s * 0.505, s / 2), (s * 1.08, s * 0.035, s * 0.12), w, rot=(0, 0.80, 0), bevel=0.01)
                for q in (-1, 1):
                    for u in (0.1, 0.9): ball((q * s * 0.43, -s * 0.54, s * u), s * 0.018, iron(), seg=8)
            group(new_objects(side), (0, 0, 0), (0, 0, a * pi / 2))
        for i in range(4): box((0, s * (-0.36 + 0.24 * i), s), (s * 0.98, s * 0.21, s * 0.05), w, bevel=0.01)
    return group(new_objects(b), (x, y, z), (0, 0, rot))

def barrel(x, y, r, h):
    w = timber(); n = 16
    def b():
        for i in range(n):
            A = (np.linspace(0.03, 0.97, 5) + i) * 2 * pi / n
            loft([[(math.cos(a) * r * (0.80 + 0.20 * math.sin(pi * t)), math.sin(a) * r * (0.80 + 0.20 * math.sin(pi * t)), t * h) for a in A] for t in np.linspace(0, 1, 12)], w, closed=False)
        lathe([(r * 0.78, 0), (r * 0.95, h * 0.5), (r * 0.78, h * 0.93), (0, h * 0.93)], mat("dark", "#1c120a", "#0c0806", rough=1.0), 40)
        for t in (0.10, 0.30, 0.70, 0.90):
            q = r * (0.80 + 0.20 * math.sin(pi * t)) + 0.012; lathe([(q, t * h - 0.035), (q + 0.018, t * h - 0.03), (q + 0.018, t * h + 0.03), (q, t * h + 0.035)], black_iron(), 60)
    return group(new_objects(b), (x, y, 0))

def moon(img, cx, cy, r):
    """A round moon with soft seas, a halo, and thin cloud drawn across it."""
    x, y = grid(); X = (x - cx) / r; Y = (y - cy) / r; d = np.hypot(X, Y)
    disc = 1 - smooth(1 - 1.6 / (r * fp.W), 1 + 1.6 / (r * fp.W), d); seas = smooth(0.46, 0.66, fbm(X * 1.3 + 5, Y * 1.3 + 5, 21, 4)); lim = np.sqrt(np.clip(1 - np.clip(d, 0, 1) ** 2, 0, 1))
    side = np.clip(0.92 + 0.12 * (-X * 0.6 - Y * 0.5), 0, 1.05); face = hexc("#f6eed8") * ((0.78 + 0.22 * lim) * side * (1 - 0.13 * seas))[..., None]
    img = screen(img, glow(cx, cy, r * 5.0, "#8a98d8", 0.40) + glow(cx, cy, r * 2.1, "#d8dcf8", 0.42)); img = img * (1 - disc[..., None]) + face * disc[..., None]
    c = smooth(0.50, 0.72, fbm(x * 5 + 3, y * 26 + 9, 33, 5)) * np.exp(-((y - cy - r * 0.45) / (r * 0.9)) ** 2) * np.exp(-((x - cx) / (r * 5)) ** 2)
    return mix(img, "#4a4a74", c * 0.75).astype(np.float32)

def forest(y, n, seed, m, w=11, h=(2.4, 4.2)):
    g = r_(seed)
    for i in range(n): pine(-w + 2 * w * (i + g.uniform(0.2, 0.8)) / n, y + g.uniform(-0.8, 0.8), g.uniform(*h), m, bark(), seed + i)

def wide():
    """Only the strip that crop() keeps is rendered."""
    r = bpy.context.scene.render; r.use_border = True; r.use_crop_to_border = False; r.border_min_x = 0; r.border_max_x = 1; r.border_min_y = 0.20; r.border_max_y = 0.80

def scene_save(img, name, vig=0.5):
    save(name, crop(gs.brush(img, size=2.0, vig=vig, vx=0.92, vy=1.45, cy=0.48, bristle=0.10, keep=0.55)), 88)

def gap_tent(x, y, w, d, h, rot, m, patch, seed=1, lit=0.0):
    """A soldier's tent: canvas over a ridge pole, mended often, one flap thrown back."""
    g = r_(seed); wd = gs.wood("grey")
    def b():
        U, V = np.meshgrid(np.linspace(-1, 1, 150), np.linspace(0, 1, 90)); A = np.abs(U); sag = 0.10 * np.sin(V * pi) * (0.4 + 0.6 * (1 - A)) + 0.12 * np.sin(A * pi) * (0.55 + 0.45 * np.sin(V * 5 + seed)); wr = 0.016 * np.sin(V * 42 + 6 * A + 3 * np.sin(A * 5)) * A * (1 - A) * 3
        P = lambda U, V, off=0.0: np.stack([U * w / 2 * (1 - 0.12 * np.sin(np.abs(U) * pi)) + np.sign(U) * off, (V - 0.5) * d * (1 + 0.06 * np.abs(U)) - 0.10 * (1 - np.abs(U)) * np.sign(0.5 - V), h * (1 - np.abs(U) ** 0.94) + 0.02 + off], -1)
        Q = P(U, V); Q[..., 2] = np.maximum(0.02, Q[..., 2] - sag * h * 0.55 + wr); n = 0.05 * (value_noise(V * 14, V * 0 + 2.2, seed) - 0.5); Q[..., 2] += np.where(A > 0.97, n + 0.03, 0); o = loft(Q, m, closed=False); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.02
        for i in range(5):                          # patches, sewn on with big stitches
            u0 = g.choice([-1, 1]) * g.uniform(0.25, 0.75); v0 = g.uniform(0.15, 0.85); su, sv = g.uniform(0.10, 0.17), g.uniform(0.07, 0.12); a, c = np.meshgrid(np.linspace(-1, 1, 24), np.linspace(-1, 1, 24)); uu, vv = np.clip(u0 + a * su, -1, 1), np.clip(v0 + c * sv, 0, 1); iu = ((uu + 1) / 2 * 149).astype(int); iv = (vv * 89).astype(int); R = Q[iv, iu].copy(); R += np.stack([np.sign(uu) * 0.022, 0 * uu, 0 * uu + 0.022], -1); loft(R, patch[i % len(patch)], closed=False)
            for t in np.linspace(-0.9, 0.9, 8):
                for e in (0, -1): j = int((t + 1) / 2 * 23); p = R[e, j]; tube([p + V3_(0, -0.03, 0.012), p + V3_(0, 0.03, 0.012)], 0.006, gs.rope_m(), 4)
        for s_ in (-1, 1): gs.beam((0, s_ * d * 0.49, 0), (0.02, s_ * d * 0.50, h + 0.22), 0.075, wd, 3)
        gs.beam((0, -d * 0.56, h + 0.03), (0, d * 0.54, h + 0.03), 0.06, wd, 5)
        box((0, d * 0.40, h * 0.42), (w * 0.62, 0.04, h * 0.8), mat("tentdark", "#1a120e", "#080506", rough=1.0), bevel=0)
        for s_ in (-1, 1):                          # the flaps
            U2, V2 = np.meshgrid(np.linspace(0, 1, 40), np.linspace(0, 1, 60)); open__ = 0.42 if s_ < 0 else 0.80; x_ = s_ * (w * 0.5 * V2 * (1 - open__ * U2 * np.sin(np.clip(V2, 0, 1) * pi * 0.62))); y_ = -d * 0.5 - 0.05 - 0.05 * np.sin(U2 * 13 + V2 * 3) * V2 - 0.16 * U2 * V2 * open__; o = loft(np.stack([x_, y_, h * (1 - V2) + 0.02], -1), m, closed=False); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.015
        for s_ in (-1, 1):
            for v_ in (-0.5, 0.0, 0.5): p = (s_ * w * 0.47, v_ * d, 0.12); q = (s_ * (w * 0.5 + 0.55), v_ * d * 1.15, 0.0); tube([p, q], 0.012, gs.rope_m(), 5); gs.beam((q[0] - s_ * 0.04, q[1], -0.05), (q[0] + s_ * 0.05, q[1], 0.18), 0.045, wd, 4)
        tube([(0, -d * 0.5, h + 0.1), (0.15, -d * 0.5 - 1.1, 0)], 0.012, gs.rope_m(), 5)
    e = group(new_objects(b), (x, y, 0), (0, 0, rot))
    if lit: light((x + 0.0, y, 0.7), (x, y, 0), lit, "#ff9a48", 0.2, "POINT")
    return e

def V3_(*a): return np.array(a, float)

def bedroll(at, rot, m, m2, L=1.75):
    def b():
        U, V = np.meshgrid(np.linspace(-1, 1, 60), np.linspace(0, 1, 90)); body_ = 0.17 * np.clip(1 - np.abs(U) ** 3, 0, 1) ** 0.6 * (0.6 + 0.25 * np.sin(V * 5 + 1)); Z = 0.03 + body_ + 0.018 * np.sin(V * 26 + U * 4) * (1 - np.abs(U)) + 0.015 * np.sin(U * 11 + V * 9); loft(np.stack([U * 0.40 * (1 + 0.06 * np.sin(V * 9)), V * L, Z], -1), m, closed=False)
        o = gs.block((0, L + 0.08, 0.14), (0.62, 0.32, 0.20), m2, r=0.09, rough=0.03, n=8); U, V = np.meshgrid(np.linspace(-1, 1, 40), np.linspace(0, 1, 20)); loft(np.stack([U * 0.42, L * 0.72 + V * 0.30 + 0.03 * np.sin(U * 5), 0.05 + 0.19 * np.clip(1 - np.abs(U) ** 3, 0, 1) ** 0.6 + 0.02 * np.sin(V * 6)], -1), m2, closed=False)
    return group(new_objects(b), at, (0, 0, rot))

def rolled(at, rot, m, L=0.75, r=0.15):
    def b():
        S = np.linspace(0.15, 1, 140); A = S * 2 * pi * 4.2; loft([[(x, math.cos(a) * r * s, r + math.sin(a) * r * s) for a, s in zip(A, S)] for x in np.linspace(-L / 2, L / 2, 14)], m, closed=False)
        for x in (-0.24, 0.24): gs.rope([(x, math.cos(a) * (r + 0.012), r + math.sin(a) * (r + 0.012)) for a in np.linspace(0, 2 * pi, 30)], 0.012)
    return group(new_objects(b), at, (0, 0, rot))

def spear(a, b, s=1.0):
    a, b = np.array(a, float), np.array(b, float); d = (b - a) / np.linalg.norm(b - a); gs.sweep([a, (a + b) / 2, b], 0.020 * s, gs.wood("brown"), 10, 0.06); e = plate([(0, 0), (0.022, 0.03), (0.050, 0.10), (0.030, 0.22), (0, 0.36), (-0.030, 0.22), (-0.050, 0.10), (-0.022, 0.03)], 0.016, gs.steelm(), bevel=0.006); e.location = b; e.rotation_euler = Vector(d).to_track_quat("Z", "Y").to_euler()

def camp():
    stage(1152 if DRAFT else 2304, 80); wide()
    camera((0, -10.5, 2.3), (0, 0, 0.62), 34); gs.ambient("#5a74a8", 0.16)
    f = lambda X, Y: 0.12 * (fbm(X * 0.7 + 30, Y * 0.7 + 30, 5, 5) - 0.5) * smooth(0.9, 2.2, np.hypot(X, Y)) + 0.05 * (fbm(X * 5 + 30, Y * 5 + 30, 6, 3) - 0.5) + 0.02
    gs.terrain(-13, 13, -9, 18, f, gs.surf("campsoil", "#6c5640", "#241a12", "#3e3626", scale=1.8, rough=0.95, bump=0.8, vary=0, dab=0.3), 340); gs.stones_on(80, (-7, 7, -6, 5), f, gs.rockm("grey"), (0.05, 0.17), 3); gs.grass(1300, (-9, 9, -7, 8), f, gs.surf("campgrass", "#5c6440", "#1c2014", scale=3, vary=0, dirt=0.3), (0.10, 0.34), 4, 0.2, lambda x, y: math.hypot(x, y) > 2.3)
    fm = gs.surf("firs", "#3a4c40", "#0c1412", "#26342e", scale=3, rough=1.0, vary=0.3, dab=0.2, dirt=0.4); g = r_(4)
    for i in range(15): x = -10.5 + 21 * (i + g.uniform(0.15, 0.85)) / 15; gs.fir((x, g.uniform(6.6, 8.5), 0), g.uniform(4.6, 7.0), fm, i)
    for i in range(20): x = -16 + 32 * (i + g.uniform(0.1, 0.9)) / 20; gs.fir((x, g.uniform(10.5, 14), 0), g.uniform(6.5, 9.5), fm, i + 30)
    for x, y, h, r in ((-6.3, 1.2, 9, 0.30), (6.5, 1.6, 9, 0.34), (-7.6, 4.0, 9, 0.28), (7.9, 4.6, 9, 0.3)): tube([(x, y, -0.1), (x + 0.05, y, 0.5), (x + 0.12, y, 4), (x + 0.1, y, h)], [r * 1.5, r, r * 0.9, r * 0.8], gs.surf("trunk", "#5a4636", "#16100c", "#3a3c30", scale=5, rough=0.95, bump=1.0, bumpd=0.03), 24, 0.35, int(x))
    can = gs.cloth("canvas1", "#8c7e64", "#3a3024", "#5e5644", scale=2.6, dab=0.25); can2 = gs.cloth("canvas2", "#6e7060", "#2a2a22", "#4c4a3c", scale=2.6, dab=0.25); pt = [gs.cloth("patch%d" % i, *c) for i, c in enumerate((("#6a4632", "#24150d"), ("#5a5c48", "#1e1e16"), ("#a08c68", "#4a3c28")))]
    gap_tent(-3.95, 2.3, 2.7, 3.0, 2.05, 0.62, can, pt, 3, 26); gap_tent(4.05, 2.4, 2.7, 3.0, 2.05, -0.62, can2, pt[::-1], 8, 0); gap_tent(-1.2, 5.2, 2.3, 2.6, 1.75, 0.15, can2, pt, 12, 0)
    gs.wagon((2.0, 5.3, 0), 0.22, 2)
    # The fire, its stones, its wood.
    w = gs.surf("logm", "#6a482e", "#1c100a", "#3a2a20", scale=6, rough=0.95, bump=0.9, edge="#b08458", bumpd=0.02)
    for i in range(8): a = i * 2 * pi / 8 + 0.2; tube([(math.cos(a) * 0.62, math.sin(a) * 0.62, 0.07), (math.cos(a + 0.25) * 0.06, math.sin(a + 0.25) * 0.06, 0.52 + 0.05 * (i % 3))], [0.085, 0.07, 0.06], w, 14, 0.3, i)
    for i in range(13): a = i * 2 * pi / 13; gs.block((math.cos(a) * 0.88, math.sin(a) * 0.88, 0.11), (0.34 + 0.06 * math.sin(i * 5), 0.27, 0.25 + 0.05 * math.cos(i * 3)), gs.rockm("grey"), (0, 0, a + 1.5), r=0.09, rough=0.03, seed=i)
    hot = shine("ember1", "#ff5a10", 3.5); hot2 = shine("ember2", "#ffa640", 6)
    for i in range(70): a = g.uniform(0, 6.28); q = 0.55 * g.random() ** 0.6; s = g.uniform(0.04, 0.09); gs.block((math.cos(a) * q, math.sin(a) * q, 0.07 + 0.05 * g.random()), (s, s * 0.8, s * 0.7), hot2 if g.random() < 0.35 else hot, tuple(g.uniform(-1, 1, 3)), r=s * 0.3, rough=s * 0.1, seed=i, n=3)
    for x, rz, L in ((-2.05, 1.15, 0.95), (2.10, -1.2, 0.95)): q = (math.cos(rz) * L, math.sin(rz) * L); tube([(x - q[0], 0.35 - q[1], 0.22), (x, 0.35, 0.23), (x + q[0], 0.35 + q[1], 0.21)], [0.23, 0.22, 0.20], w, 30, 0.25, 3)
    wo = [gs.cloth("bw%d" % i, *c, scale=7, bump=0.5) for i, c in enumerate((("#6a3228", "#200c09"), ("#4a5444", "#151a12"), ("#8a7a5c", "#33291a"), ("#46506a", "#12151e")))]
    bedroll((-3.15, -1.25, 0.03), -0.95 + pi / 2 * 0, wo[0], wo[2]); bedroll((3.0, -1.35, 0.03), 0.95, wo[3], wo[2]); rolled((-2.55, 0.72, 0.42), 1.15, wo[1], 0.7, 0.14); rolled((3.55, 0.75, 0.02), 0.5, wo[0]); gs.sack((2.75, 1.1, 0.02), 0.27, gs.cloth("burlap", "#a88c60", "#4a3820", "#7a6444", scale=7), (0, 0, 1), 3); gs.sack((-3.3, 0.85, 0.02), 0.25, gs.cloth("burlap", "#a88c60", "#4a3820"), (0, 0, 2), 5)
    # A pot over the edge of it.
    T = V3_(1.02, -0.18, 1.45); [gs.sweep([T + V3_(math.cos(a) * 0.62, math.sin(a) * 0.62, -1.45), T + V3_(-math.cos(a) * 0.06, -math.sin(a) * 0.06, 0.12)], 0.026, gs.wood("grey"), 8, 0.2, i) for i, a in enumerate((0.3, 2.4, 4.5))]; tube([T, T + V3_(0, 0, -0.62)], 0.010, gs.ironm(), 6); gs.turned([(0, 0), (0.13, 0.02), (0.20, 0.12), (0.19, 0.24), (0.15, 0.30), (0.18, 0.33), (0.165, 0.335), (0.13, 0.30), (0, 0.27)], gs.ironm(), tuple(T + V3_(0, 0, -0.98))); tube([T + V3_(math.cos(a) * 0.17, 0, -0.66 + math.sin(a) * 0.17) for a in np.linspace(0, pi, 16)], 0.009, gs.ironm(), 6)
    # Arms, laid by for the night.
    for i in range(5): spear((-5.55 + 0.20 * i, 0.55, 0), (-5.05 + 0.04 * i, 1.05, 2.25 + 0.08 * (i % 2)))
    gs.beam((-5.7, 1.0, 0), (-5.6, 1.0, 1.5), 0.09, gs.wood("grey"), 2); gs.beam((-4.5, 1.0, 0), (-4.6, 1.0, 1.5), 0.09, gs.wood("grey"), 3); gs.beam((-5.8, 1.0, 1.38), (-4.4, 1.0, 1.40), 0.07, gs.wood("grey"), 4)
    shield(-2.62, -0.42, 0.44, 0.42, 3, -0.42, 0.55); shield(4.75, 0.45, 0.46, 0.46, 2, -0.35, -0.30); gs.sword((2.55, -0.62, 0.86), (-0.12, 0.35, -0.92), 0.3, 0.85, s=1.0); gs.sword((-1.72, -0.72, 0.84), (0.10, 0.38, -0.92), 0.2, 0.85); gs.chest_box((5.1, 0.95, 0), (0.8, 0.6, 0.55), (0, 0, -0.3), gs.wood("brown"), 3); gs.keg((4.35, -0.35, 0), 0.30, 0.75)
    light((0, -0.15, 0.95), (0, 0, 0), 520, "#ff9040", 0.35, "POINT"); light((0, -0.6, 1.5), (0, 0, 0), 170, "#ffa860", 0.5, "POINT"); light((-7, 9, 12), (0, 0, 0), 3000, "#8fb0ff", 2.0); light((5, -9, 7), (0, 0, 1), 260, "#7088d0", 4.0)
    sub, d = gs.take(1.0, 0.6); img = moon(gs.heavens("#0c1636", "#22305a", "#4a5478", None, 5, "#1a2446", 0.7, 0.2, 0.5), 0.285, 0.285, 0.020)
    img = screen(img, sparks(120, (0, 0.2, 1, 0.42), "#e8e8ff", (0.5, 1.6), 0.5, 3, glowk=0.3)); img = over(img, sub); img = gs.air(img, np.minimum(d, 60), "#2c3c64", 13.5, 32.0, 0.80, 0.8); x, y = grid()
    img = screen(img, haze(k=0.40, scale=3, seed=9, stretch=4)[..., None] * hexc("#5470a8") * gs.beyond(d, 15.0, 1.5) * (smooth(0.36, 0.52, y))[..., None]); fx_, fy_ = project((0, 0, 0.12))
    img = screen(img, glow(fx_, fy_ - 0.03, 0.24, "#ff6a18", 0.36)); fire_ = np.maximum(gs.blaze(fx_, fy_ + 0.004, 0.085, 0.155, 11, 1.0, 0.05, detail=1.3), gs.blaze(fx_ + 0.004, fy_ + 0.006, 0.105, 0.085, 5, 0.95, detail=1.5)); img = screen(img, fire_ * np.maximum(gs.beyond(d, 9.9, 0.2), 0.25)); img = screen(img, sparks(80, (fx_ - 0.06, 0.24, fx_ + 0.07, fy_ - 0.12), "#ffb050", (0.5, 1.4), 0.9, 4, streak=1.4))
    scene_save(img, "camp")

def merchant():
    stage(1152 if DRAFT else 2304, 80); wide()
    camera((0, -5.3, 1.52), (0, 0, 1.02), 35); gs.ambient("#5a6c9c", 0.15); g = r_(4); wd = gs.wood("brown"); dk = gs.wood("dark")
    f = lambda X, Y: 0.08 * (fbm(X * 0.9 + 30, Y * 0.9 + 30, 5, 5) - 0.5); gs.terrain(-12, 12, -5, 16, f, gs.surf("campsoil", "#6c5640", "#241a12", "#3e3626", scale=1.8, rough=0.95, bump=0.8, vary=0), 220)
    fm = gs.surf("firs", "#3a4c40", "#0c1412", "#26342e", scale=3, rough=1.0, vary=0.3, dab=0.2, dirt=0.4)
    for i in range(16): x = -12 + 24 * (i + g.uniform(0.15, 0.85)) / 16; gs.fir((x, g.uniform(6.0, 9.5), 0), g.uniform(4.5, 7.5), fm, i)
    # The stall: poles, a mended roof of old cloth, sides hung with more of it.
    for x in (-2.55, 2.55): gs.beam((x, -0.55, 0), (x, -0.55, 2.42), 0.12, dk, 3); gs.beam((x, 1.75, 0), (x, 1.75, 2.9), 0.12, dk, 4); gs.beam((x, -0.7, 2.36), (x, 1.85, 2.84), 0.09, dk, 5)
    gs.beam((-2.9, -0.55, 2.38), (2.9, -0.55, 2.38), 0.11, dk, 6); aw = gs.cloth("awn", "#6a4a38", "#22140e", "#4a3a2c", scale=2.4, dab=0.28); aw2 = gs.cloth("awn2", "#5a5a46", "#1c1c14", "#3e3a2a", scale=2.4, dab=0.28); aw3 = gs.cloth("awn3", "#8a7450", "#36291a", "#5e4c34", scale=3)
    U, V = np.meshgrid(np.linspace(-1, 1, 260), np.linspace(0, 1, 70)); sg = 0.10 * np.abs(np.sin(U * pi * 1.5)) ** 0.8 * np.sin(V * pi * 0.9 + 0.2); rag = 0.09 * value_noise(U * 7 + 20, U * 0 + 3.3, 5) + 0.05 * value_noise(U * 34 + 60, U * 0 + 7.3, 6)
    fall = np.clip((V - 0.80) / 0.20, 0, 1); q = np.clip(V / 0.80, 0, 1); loft(np.stack([U * 2.95, 1.95 - 2.62 * q - 0.05 * fall - 0.03 * np.sin(U * 21) * fall, 2.92 - 0.46 * q - sg * (1 - fall) - fall * (0.17 + rag) + 0.02 * np.sin(U * 30 + V * 4)], -1), aw, closed=False)
    for i, (u0, v0, su, sv, m) in enumerate(((-0.62, 0.90, 0.09, 0.055, aw3), (0.38, 0.91, 0.07, 0.05, aw2), (0.80, 0.90, 0.06, 0.06, aw3))):
        a, c = np.meshgrid(np.linspace(-1, 1, 20), np.linspace(-1, 1, 12)); uu, vv = u0 + a * su, v0 + c * sv; loft(np.stack([uu * 2.95, 0 * uu - 0.745 - 0.03 * np.sin(uu * 21), 2.46 - np.clip((vv - 0.80) / 0.20, 0, 1) * 0.20 + 0.02 * np.sin(uu * 30)], -1), m, closed=False)
    gs.drape((-2.22, 0.1, 2.42), 1.0, 2.3, aw2, 5, 0.09, 0.10, 4, 0.25, 0.35); gs.drape((2.22, 0.1, 2.42), 1.0, 2.3, aw2, 5, 0.09, 0.10, 9, -0.25, 0.35); gs.drape((0, 1.95, 2.95), 5.4, 3.0, gs.cloth("backc", "#4a3428", "#160d0a", "#30241c", scale=3), 17, 0.08, 0.02, 6)
    # Shelves with everything on them.
    for z in (1.08, 1.56, 2.04): gs.board((-2.4, 1.55, z), (2.4, 1.55, z), 0.36, 0.045, wd, 0, int(z * 9))
    for x in (-2.4, -0.85, 0.85, 2.4): gs.beam((x, 1.72, 0), (x, 1.72, 2.4), 0.07, dk, 3)
    cols = [("#3e6a58", "#10201a"), ("#6e2e40", "#1e0a10"), ("#a8762c", "#38220a"), ("#34507e", "#0c1426"), ("#7a4a2c", "#24120a")]
    def ware(x, y, z, s=1.0):
        k = int(g.integers(5)); c = cols[int(g.integers(5))]; h = g.uniform(0.20, 0.34) * s
        if k in (0, 1): m = gs.surf("glass" + c[0], *c, rough=0.16, bump=0.05, dirt=0.4, edge="#e8dcc0", edger=0.006, dab=0.1); r = g.uniform(0.055, 0.085) * s; gs.turned([(0, 0), (r, 0), (r * 1.12, h * 0.15), (r * 1.08, h * 0.45), (r * 0.40, h * 0.70), (r * 0.36, h * 0.92), (r * 0.52, h * 0.95), (r * 0.50, h), (0, h)], m, (x, y, z), seg=26); gs.turned([(0, h), (r * 0.36, h), (r * 0.32, h * 1.10), (0, h * 1.10)], gs.wood("pale"), (x, y, z), seg=14); return 0.21 * s
        if k == 2:
            t = 0
            for j in range(4): b = g.uniform(0.045, 0.075) * s; c = cols[int(g.integers(5))]; gs.block((x - 0.08 + t + b / 2, y, z + h * 0.45), (b - 0.006, 0.20 * s, h * g.uniform(0.8, 0.95)), gs.surf("book" + c[0], *c, scale=6, rough=0.7, edge="#c8a870", edger=0.006), (0, 0.05 * (j == 3), 0), r=0.010, rough=0.002, seed=j, n=4); t += b
            return t + 0.10
        if k == 3: r = g.uniform(0.09, 0.12) * s; gs.turned([(0, 0), (r * 0.6, 0), (r, r * 0.6), (r * 1.05, r), (r * 0.7, r * 1.6), (r * 0.55, r * 1.75), (r * 0.7, r * 1.95), (r * 0.6, r * 1.95), (0, r * 1.5)], gs.surf("potm", "#8a6242", "#2c1a10", "#5a4632", scale=5, rough=0.7, edge="#c89a6c", edger=0.006), (x, y, z), seg=30, wob=0.04, seed=int(x * 9)); return 0.27 * s
        gs.goblet((x, y, z), 1.35 * s, gs.brassm() if g.random() < 0.6 else gs.steelm()); return 0.16 * s
    for z in (1.10, 1.585, 2.065):
        x = -2.28
        while x < 2.25: x += ware(x, 1.50, z)
    # The trader.
    ck = gs.cloth("trader", "#3e4a44", "#0e1412", "#2c3430", scale=5, sheen=0.1); tu = gs.cloth("tradert", "#5a3a28", "#1a0e08", "#3e2a1e")
    def trinkets():
        gs.tube([(0.20 * math.sin(a), -0.20 - 0.03 * math.cos(a), 1.30 - 0.17 * math.cos(a)) for a in np.linspace(-1.9, 1.9, 40)], 0.008, gs.goldm(), 6); gs.turned([(0, 0), (0.035, 0), (0.038, 0.006), (0, 0.010)], gs.goldm(), (0, -0.235, 1.13), (pi / 2, 0, 0), 24)
    gs.person((0.0, 0.10, 0.02), 0.06, 1.90, ck, tu, arms=(((-0.44, -0.16, 1.02), (-0.46, -0.52, 0.97)), ((0.42, -0.18, 1.10), (0.24, -0.50, 1.14))), seed=6, wide=1.16, open_=0.42, bow=0.10, turn=-0.05, extra=trinkets, beard=gs.surf("beardt", "#8a7c6a", "#3a3028", dab=0, scale=20), robe=True)
    gs.turned([(0, 0), (0.028, 0), (0.030, 0.003), (0.028, 0.006), (0, 0.006)], gs.goldm(), (0.27, -0.50, 1.31), (0.9, 0.4, 0), 24)
    # The counter, a worn carpet on it, and the good things.
    cz = 1.0; gs.boards((-2.45, -1.12, cz - 0.04), (1, 0, 0), (0, 1, 0), 4.9, 4, 0.18, 0.07, wd, 5); gs.boards((-2.35, -1.02, 0.02), (0, 0, 1), (1, 0, 0), 0.92, 17, 0.275, 0.05, wd, 9); gs.beam((-2.45, -1.10, 0.10), (2.45, -1.10, 0.10), 0.11, dk, 2); gs.beam((-2.45, -1.10, 0.88), (2.45, -1.10, 0.88), 0.09, dk, 3)
    U, V = np.meshgrid(np.linspace(-1, 1, 300), np.linspace(0, 1, 180)); L = V * 1.25; over_ = np.clip(L - 0.66, 0, 9); X = U * 1.02; bd = np.minimum(1 - np.abs(U), np.minimum(V, 1 - V) * 1.25); fig = (np.abs(((U * 4) % 1) - 0.5) + np.abs(((V * 5) % 1) - 0.5)); c = np.where((bd < 0.10)[..., None], hexc("#3a2a44"), hexc("#6e2a24")); c = np.where(((bd > 0.10) & (bd < 0.125))[..., None], hexc("#b08c4c"), c); c = np.where(((bd > 0.16) & (np.abs(fig - 0.36) < 0.05))[..., None], hexc("#b08c4c"), c); c = np.where(((bd > 0.16) & (fig < 0.18))[..., None], hexc("#2e4a50"), c); c = c * (0.55 + 0.8 * fbm(U * 6 + 9, V * 6 + 9, 7, 5))[..., None]
    gs.painted_loft(np.stack([X + 0.02 * np.sin(V * 9), np.where(L < 0.66, -0.50 - L, -1.175 - 0.035 * np.sin(U * 13 + 1) * np.clip(over_ * 3, 0, 1)), cz + 0.012 + 0.006 * np.sin(U * 9 + V * 8) - over_], -1), c, painted("rug", rough=0.95, bump=0.5))
    B = (-0.86, -0.82); br = gs.brassm(); gs.turned([(0, 0), (0.10, 0), (0.11, 0.015), (0.03, 0.03), (0.014, 0.06), (0.012, 0.44), (0.022, 0.46), (0, 0.49)], br, (B[0], B[1], cz + 0.01), seg=30); gs.sweep([(B[0] - 0.24, B[1], cz + 0.42), (B[0], B[1], cz + 0.47), (B[0] + 0.24, B[1], cz + 0.45)], [0.006, 0.011, 0.006], br, 8, 0)
    for s, zz in ((-1, 0.13), (1, 0.16)):
        c = (B[0] + s * 0.24, B[1], cz + zz); gs.turned([(0, 0), (0.06, 0.008), (0.10, 0.035), (0.095, 0.036), (0.055, 0.014), (0, 0.006)], br, c, seg=36); [tube([(c[0] + math.cos(a) * 0.095, c[1] + math.sin(a) * 0.095, c[2] + 0.034), (c[0], c[1], cz + (0.42 if s < 0 else 0.45))], 0.0025, br, 4) for a in (0.4, 2.5, 4.6)]
    for i in range(26): gs.turned([(0, 0), (0.024, 0), (0.026, 0.003), (0.024, 0.006), (0, 0.006)], gs.goldm(), (0.12 + g.normal(0, 0.15), -0.86 + g.normal(0, 0.07), cz + 0.018 + 0.006 * (i % 4)), (g.uniform(-0.2, 0.2), g.uniform(-0.2, 0.2), 0), seg=16)
    gs.coffer((0.98, -0.80, cz + 0.01), (0.48, 0.30, 0.20), -0.22, 1.8, 90, seed=3); gs.sword((0.42, -1.0, cz + 0.035), (1, 0.06, 0), 0, 0.62); gs.crown((-1.42, -0.80, cz + 0.02), 1.15, 0.3, ("#1a6a50", "#7a1a30"), (0.08, 0.10)); gs.goblet((1.45, -0.85, cz), 1.25); gs.goblet((1.62, -0.72, cz), 1.1, gs.steelm()); ware(1.86, -0.80, cz, 0.95); ware(2.12, -0.75, cz, 1.0); ware(-1.82, -0.76, cz, 1.0); ware(-2.10, -0.80, cz, 0.9)
    c1 = gs.candle((-0.42, -0.95, cz + 0.012), 0.034, 0.13, power=5, seed=4, flame=0.045)
    for i, x in enumerate((-1.55, -1.38, -0.62, 0.70, 1.50, 1.66)):                       # what hangs from the beam
        if i % 3 == 0: [tube([(x, -0.52, 2.34), (x + 0.02 * math.sin(k), -0.54, 2.2), (x + 0.07 * math.sin(k * 2.3), -0.54 + 0.05 * math.cos(k * 2), 2.0 - 0.015 * k)], [0.004, 0.006, 0.013], gs.surf("herb", "#6a6e44", "#20220f", scale=9), 5) for k in range(14)]
        else: tube([(x, -0.52, 2.34), (x, -0.52, 2.16)], 0.004, gs.rope_m(), 5); gs.turned([(0, 0), (0.03, 0.02), (0.045, 0.06), (0.02, 0.13), (0, 0.14)], gs.brassm(), (x, -0.52, 2.03), seg=20)
    F = [gs.lantern((x, -0.62, 2.31), 0.95, 34, k=11) for x in (-1.02, 1.06)]; F += [gs.lantern((x, -0.62, 2.31), 0.85, 14, k=9) for x in (-2.30, 2.32)]
    gs.keg((-3.05, -1.0, 0), 0.34, 0.9); gs.chest_box((3.15, -0.95, 0), (0.8, 0.6, 0.72), (0, 0, -0.2), wd, 4); gs.sack((3.1, -0.95, 0.74), 0.24, gs.cloth("burlap", "#a88c60", "#4a3820", "#7a6444", scale=7), (0, 0, 1), 3); gs.wheel((-3.75, 0.2, 0.52), 0.55, 0.3, -0.25)
    light((0.0, -1.5, 2.05), (0, 0.05, 1.6), 9, "#ffb46c", 0.3); light((-1.0, 0.6, 2.35), (0, 1.5, 1.4), 26, "#ffb060", 0.3, "POINT"); light((1.0, 0.6, 2.35), (0, 1.5, 1.4), 26, "#ffb060", 0.3, "POINT"); light((-6, 5, 8), (0, 0, 1), 900, "#8aa8ff", 2.0); light((4.5, -5, 4), (0, 0, 1), 70, "#7888d8", 2.5); light((0, 0.95, 2.3), (0, 0.1, 1.75), 24, "#ffc890", 0.3)
    sub, d = gs.take(1.0, 0.6); img = gs.heavens("#0c1636", "#22305a", "#4a5478", None, 7, "#1a2446", 0.7, 0.2, 0.55); img = screen(img, sparks(80, (0, 0.2, 1, 0.45), "#e8e8ff", (0.5, 1.6), 0.5, 3, glowk=0.3)); img = over(img, sub); img = gs.air(img, np.minimum(d, 60), "#2c3c64", 8.5, 24.0, 0.80, 0.8); img = gs.air(img, np.where(d < 8, d, 0), "#6a3c20", 5.4, 7.6, 0.20)
    for i, p in enumerate(F): u, v = project(p); img = screen(img, glow(u, v, 0.13 if i < 2 else 0.09, "#ff9a38", 0.42) + glow(u, v, 0.032, "#ffd080", 0.6))
    img = gs.candle_light(img, c1, 0.0085); img = screen(img, sparks(70, (0.15, 0.25, 0.85, 0.6), "#ffd8a0", (0.5, 1.4), 0.32, 8)); scene_save(img, "merchant")

def monolith(at, w, h, t, seed=1, lean=(0.0, 0.0), carve=None, n=300, chip=0.0):
    """A standing stone, weathered and cracked; carve(x, z) says how deep and bright it is cut."""
    A, T = np.meshgrid(np.linspace(0, 2 * pi, n + 1), np.linspace(0, 1, n)); ce = np.sign(np.cos(A)) * np.abs(np.cos(A)) ** 0.55; se = np.sign(np.sin(A)) * np.abs(np.sin(A)) ** 0.55
    prof = (1.08 - 0.30 * T ** 1.4) * np.clip((1 - T) * 9, 0, 1) ** 0.35; n1 = fbm(ce * 1.3 + 9, T * h * 0.9 + se + 5, seed, 6) - 0.5; n2 = fbm(ce * 4 + 9, T * h * 3 + se * 2 + 5, seed + 3, 5) - 0.5
    X = ce * w / 2 * prof * (1 + 0.28 * n1); Y = se * t / 2 * prof * (1 + 0.35 * n1) + 0.12 * n2 * np.sign(se); Z = T * h * (1 - chip * smooth(-0.1, 0.9, ce + n1)) + 0.10 * n2
    q = fbm(X * 0.9 + 7, Z * 0.7 + 3, seed + 9, 4); q2 = fbm(X * 1.9 + 3, Z * 1.5 + 8, seed + 17, 4); ck = np.maximum(np.exp(-((q - 0.5) / 0.0085) ** 2), 0.7 * np.exp(-((q2 - 0.47) / 0.0085) ** 2)); front = smooth(0.2, 0.7, -se)
    c = hexc("#74788a") * (0.55 + 0.95 * fbm(X * 2 + 5, Z * 2 + 5, seed + 30, 6))[..., None]; c = c * (1 + 1.1 * n2[..., None]); li = smooth(0.56, 0.66, fbm(X * 3 + 1, Z * 3 + 4, seed + 41, 5))[..., None]; c = c * (1 - 0.55 * li) + hexc("#8a9078") * 0.55 * li; mo = (smooth(0.50, 0.62, fbm(X * 1.6 + 8, Z * 1.6 + 1, seed + 51, 5)) * smooth(0.55, 0.05, T))[..., None]; c = c * (1 - 0.8 * mo) + hexc("#3c4a30") * 0.8 * mo; c = c * (1 - 0.88 * (ck * 1.0)[..., None]); Y = Y + front * ck * 0.07; al = np.zeros_like(X)
    if carve: k = carve(X, Z) * front; Y = Y + k * 0.055; wear = smooth(0.30, 0.52, fbm(X * 2.3 + 2, Z * 2.3 + 6, seed + 61, 4)); al = k * (0.25 + 0.75 * wear); c = c * (1 - k[..., None]) + hexc("#a898ff") * k[..., None]
    c = np.clip(c, 0, 1); c = np.where(c < 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4); o = loft(np.stack([X, Y, Z], -1), painted("mono", rough=0.85, bump=0.35, emitk=2.6), closed=False, cols=np.concatenate([c, al[..., None]], -1)); o.location = at; o.rotation_euler = (lean[0], lean[1], 0); return o

def eye_carving(cz):
    """A ringed spiral with rays over a stem of marks: old, and nobody's alphabet."""
    ln = lambda d, w: np.clip(1.5 - np.abs(d) / w, 0, 1)
    def f(x, z):
        z = z - cz; r = np.hypot(x, z); a = np.arctan2(z, x); m = np.maximum(ln(r - 0.50, 0.020), ln(r - 0.415, 0.011)); sp = (r / 0.062 - a / (2 * pi) * 1.0) % 1.0; m = np.maximum(m, ln((np.minimum(sp, 1 - sp)) * 0.062, 0.0135) * (r < 0.33) * (r > 0.03)); ra = (a / (2 * pi) * 12) % 1.0; m = np.maximum(m, ln((np.minimum(ra, 1 - ra)) / 12 * 2 * pi * r, 0.013) * (r > 0.54) * (r < 0.62 + 0.06 * (np.round(a / (2 * pi) * 12) % 3 == 0)))
        m = np.maximum(m, ln(x, 0.013) * (z < -0.56) * (z > -1.72))
        for i in range(5): zz = -0.76 - i * 0.21; w = 0.24 - 0.02 * i; arc = z - zz - (0.10 * (x / w) ** 2 if i % 2 == 0 else -0.10 * (x / w) ** 2 + 0.10); m = np.maximum(m, ln(arc, 0.014) * (np.abs(x) < w)); m = np.maximum(m, ln(np.hypot(np.abs(x) - w - 0.06, z - zz - 0.10 * (i % 2 == 0)) - 0.022, 0.010))
        return m
    return f

def shrine():
    stage(1152 if DRAFT else 2304, 80); wide()
    camera((0, -9.2, 1.75), (0, 0, 1.78), 35); gs.ambient("#5668a8", 0.16); g = r_(7)
    f = lambda X, Y: 0.16 * (fbm(X * 0.7 + 30, Y * 0.7 + 30, 5, 5) - 0.5) + 0.05 * (fbm(X * 5 + 30, Y * 5 + 30, 6, 3) - 0.5) + 0.30 * smooth(2.8, 7, np.abs(X)); gs.terrain(-13, 13, -8, 17, f, gs.surf("shsoil", "#4c5444", "#161a18", "#30382c", scale=2.0, rough=0.95, bump=0.8, vary=0, dab=0.3), 300)
    gs.grass(1500, (-8, 8, -5.5, 6), f, gs.surf("shgrass", "#5c6e58", "#182018", scale=3, vary=0, dirt=0.3), (0.12, 0.42), 4, 0.15, lambda x, y: abs(x) > 1.9 or y > 1.6 or y < -3.0); gs.stones_on(70, (-6, 6, -4.5, 4), f, gs.rockm("cold"), (0.06, 0.26), 3)
    fm = gs.surf("firs", "#34484c", "#0a1216", "#223036", scale=3, rough=1.0, vary=0.3, dab=0.2, dirt=0.4)
    for i in range(14): x = -10.5 + 21 * (i + g.uniform(0.15, 0.85)) / 14; gs.fir((x, g.uniform(6.0, 8.0), 0), g.uniform(4.5, 7.5), fm, i) if abs(x) > 1.4 else None
    for i in range(18): x = -16 + 32 * (i + g.uniform(0.1, 0.9)) / 18; gs.fir((x, g.uniform(10.5, 14), 0), g.uniform(6.5, 9.0), fm, i + 30)
    # The stone, two that still stand by it, and one that does not.
    monolith((0.0, 0.75, -0.12), 1.95, 4.15, 0.85, 5, (0.0, 0.035), eye_carving(2.62), 640, 0.10); monolith((-3.05, 1.6, -0.15), 1.15, 2.75, 0.7, 11, (0.03, -0.10), None, 260, 0.22); monolith((3.15, 1.8, -0.15), 1.10, 2.25, 0.7, 17, (-0.04, 0.16), None, 260, 0.35); monolith((-5.2, 3.4, -0.15), 1.2, 3.1, 0.7, 23, (0.0, 0.08), None, 220, 0.1); monolith((5.5, 3.6, -0.15), 1.2, 3.3, 0.7, 29, (0.0, -0.06), None, 220, 0.15)
    o = monolith((2.35, -0.55, 0.22), 0.95, 2.1, 0.55, 37, (0, 0), None, 220, 0.2); o.rotation_euler = (0.12, 1.42, 0.35)
    # The altar before it, on worn steps.
    rk = gs.surf("altar", "#7a7e8c", "#282a34", "#5a5e54", scale=2.6, rough=0.85, bump=0.8, edge="#b4bccc", edgek=0.5, edger=0.03, moss="#38462e", bumpd=0.03)
    for j, (r, z, y) in enumerate(((1.95, 0.10, -0.55), (1.50, 0.27, -0.45))):
        n = 7 - j
        for i in range(n): gs.block((-r + (i + 0.5) * 2 * r / n, y - 0.42 + 0.08 * j, z - 0.04), (2 * r / n - 0.03, 0.95, 0.20), rk, (g.uniform(-0.03, 0.03), g.uniform(-0.03, 0.03), g.uniform(-0.03, 0.03)), r=0.05, rough=0.022, seed=i + j * 9, n=8)
    for s in (-1, 1): gs.block((s * 0.62, -0.42, 0.58), (0.36, 0.42, 0.46), rk, (0, 0, s * 0.08), r=0.05, rough=0.025, seed=s + 40, n=8)
    gs.block((-0.42, -0.46, 0.90), (1.12, 0.66, 0.20), rk, (0, 0.02, 0.02), r=0.05, rough=0.022, seed=51, n=10); gs.block((0.62, -0.44, 0.885), (0.84, 0.66, 0.20), rk, (0.0, -0.05, -0.03), r=0.05, rough=0.022, seed=57, n=10); gs.turned([(0, 0), (0.10, 0), (0.13, 0.03), (0.20, 0.10), (0.21, 0.13), (0.19, 0.125), (0.12, 0.05), (0, 0.04)], gs.ironm(), (0.05, -0.52, 1.0), seg=44, wob=0.03)
    C = []
    for x, y, z, h in ((-0.80, -0.55, 1.0, 0.24), (-0.62, -0.64, 1.0, 0.14), (-0.48, -0.42, 1.0, 0.30), (0.46, -0.60, 0.99, 0.20), (0.62, -0.42, 0.98, 0.32), (0.86, -0.56, 0.97, 0.13), (-1.22, -0.80, 0.33, 0.22), (-1.05, -0.92, 0.33, 0.12), (1.18, -0.80, 0.33, 0.26), (1.34, -0.92, 0.33, 0.13), (-1.72, -1.05, 0.16, 0.16), (1.72, -1.12, 0.16, 0.20), (-0.34, -1.08, 0.16, 0.12), (0.52, -1.14, 0.16, 0.15)): C.append(gs.candle((x, y, z), 0.045, h, power=7, seed=int(x * 100) + 200, flame=0.05))
    light((-8, 6.5, 11), (0, 0.6, 1.6), 3600, "#a8c0ff", 0.8); light((-6.5, -5.5, 7.5), (0, 0.6, 2.0), 620, "#8ea8f4", 0.8); light((0, -0.7, 2.6), (0, 0.6, 2.6), 9, "#9080ff", 0.7); light((0, -1.1, 1.5), (0, 0.6, 1.6), 22, "#ffb066", 0.6)
    sub, d = gs.take(1.0, 0.6); img = moon(gs.heavens("#0a1030", "#24306a", "#56609a", None, 13, "#1c2550", 0.7, 0.2, 0.55), 0.225, 0.300, 0.026); img = screen(img, sparks(120, (0, 0.2, 1, 0.45), "#e8e8ff", (0.5, 1.7), 0.5, 5, glowk=0.3)); img = over(img, sub); img = gs.air(img, np.minimum(d, 60), "#34447e", 11.0, 28.0, 0.85, 0.75); x, y = grid()
    img = screen(img, haze(k=0.50, scale=3, seed=9, stretch=4)[..., None] * hexc("#6078c0") * gs.beyond(d, 11.3, 1.2) * smooth(0.34, 0.52, y)[..., None]); img = screen(img, haze(k=0.16, scale=3.4, seed=19, stretch=5)[..., None] * hexc("#7088d0") * smooth(0.52, 0.64, y)[..., None])
    a, b = project((-8, 6.5, 11)); img = screen(img, gs.shaft((0.225, 0.24), (0.52, 0.66), 0.03, 0.15, "#98b0ff", 0.24, 6)); u, v = project((0.09, 0.3, 2.55)); img = screen(img, glow(u, v, 0.16, "#7a68ff", 0.26))
    for c in C: img = gs.candle_light(img, c, 0.0062)
    img = screen(img, sparks(60, (0.25, 0.3, 0.75, 0.7), "#c8c0ff", (0.6, 1.9), 0.55, 9)); scene_save(img, "shrine")

SCENES = [camp, merchant, shrine]

want = [a for a in ARGS if not a.startswith("--")]
on = lambda *n: not want or any(x in want for x in n)
if on("sheets"):
    for i in range(3): sheet(i); print("painted sheet", i, flush=True)
for f in SEALS:
    if on("seals", f.__name__): seal(f); print("painted", f.__name__, flush=True)
made = False
for f in STAMPS + KEEPS:
    if on("stamps", f.__name__): stamp(f, CELL * (2 if f in KEEPS else 1)); made = True; print("painted", f.__name__, flush=True)
if made or on("atlas"): atlas()
for f in SCENES:
    if on("scenes", f.__name__): f(); print("painted", f.__name__, flush=True)
