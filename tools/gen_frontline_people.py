"""Paints the portraits of Frontline's campaign: the Hollow King, the four heroes, and the foes on the road.
Same workshop as tools/gen_frontline_specials.py: every figure is modelled and lit in Blender, contoured, set into
painted scenery and worked over with glow, haze and a brush pass. Faces, helms and breastplates are sculpted
as distance fields (class Clay), so they can have sockets, lips, slits and raised emblems.

  /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/gen_frontline_people.py -- [names] [--draft] [--out=DIR]

No names paints all. --draft is smaller and quick. The default --out is assets/frontline/people (768x768 webp).
The render passes land in --tmp=DIR (default: the system's temp folder)."""
import math, os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy
import numpy as np
import openvdb
import frontline_paint as fp
from frontline_paint import *
from mathutils import Euler

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PEOPLE = os.path.join(HERE, "..", "assets", "frontline", "people")
OUT = os.path.abspath(next((a[6:] for a in ARGS if a.startswith("--out=")), PEOPLE))
fp.TMP = next((a[6:] for a in ARGS if a.startswith("--tmp=")), tempfile.gettempdir())
DRAFT = "--draft" in ARGS
fp.W = 1536
fp.SAMPLES = 24 if DRAFT else 128
FINE = 1.5 if DRAFT else 1.0                    # clay grain
pi = math.pi
AT = np.array

def stage(eye=(0, -11, 1.45), look=(0, 0, 1.45), lens=100):
    reset()
    sc = bpy.context.scene
    p = bpy.context.preferences.addons["cycles"].preferences
    try:
        p.compute_device_type = "METAL"; p.get_devices()
        for d in p.devices: d.use = d.type != "CPU"
        sc.cycles.device = "GPU"
    except Exception:
        pass
    camera(eye, look, lens)

# ---------------------------------------------------------------- metals and cloth

def gold(): return mat("gold", "#f0b545", "#a8671c", rough=0.3, metal=1.0, scale=5, bump=0.16, edge="#fff0b8", edgek=0.8, dirt=0.9)
def darkgold(): return mat("darkgold", "#b9822f", "#5a3411", rough=0.42, metal=1.0, scale=4, bump=0.3, edge="#ffdf90", dirt=0.9)
def iron(): return mat("iron", "#6d6a70", "#2b2830", rough=0.42, metal=0.9, scale=5, bump=0.35, edge="#d8d4dc", dirt=0.8)
def steel(): return mat("steel", "#cfd4dc", "#7f8794", rough=0.27, metal=1.0, scale=6, bump=0.12, edge="#ffffff", dirt=0.8)
def leather(): return mat("leather", "#5a2e1a", "#22100a", rough=0.6, scale=6, bump=0.4, edge="#b07848")
def void(): return mat("void", "#0a0304", "#050102", rough=1.0, bump=0)

# ---------------------------------------------------------------- clay: distance fields

class Clay:
    """A block of clay from corner lo to corner hi. Shapes are arrays of distances (inside is negative)."""
    def __init__(s, lo, hi, grain=0.014, exact=False):
        s.lo = AT(lo, float); s.g = grain * (1 if exact else FINE)
        n = np.ceil((AT(hi, float) - s.lo) / s.g).astype(int) + 1
        ax = [np.float32(s.lo[i] + np.arange(n[i]) * s.g) for i in range(3)]
        s.x, s.y, s.z = np.meshgrid(*ax, indexing="ij")
    def _loc(s, c, rot=None):
        p = [s.x - c[0], s.y - c[1], s.z - c[2]]
        if rot is not None:
            m = np.array(Euler(rot).to_matrix().transposed())
            p = [m[i][0] * p[0] + m[i][1] * p[1] + m[i][2] * p[2] for i in range(3)]
        return p
    def ell(s, c, r, rot=None):
        r = (r, r, r) if np.isscalar(r) else r
        x, y, z = s._loc(c, rot)
        k0 = np.sqrt((x / r[0]) ** 2 + (y / r[1]) ** 2 + (z / r[2]) ** 2)
        k1 = np.sqrt((x / r[0] ** 2) ** 2 + (y / r[1] ** 2) ** 2 + (z / r[2] ** 2) ** 2)
        return k0 * (k0 - 1) / np.maximum(k1, 1e-6)
    def cap(s, a, b, ra, rb=None):
        rb = ra if rb is None else rb
        a = AT(a, float); d = AT(b, float) - a; L = float(d @ d)
        px, py, pz = s.x - a[0], s.y - a[1], s.z - a[2]
        t = np.clip((px * d[0] + py * d[1] + pz * d[2]) / L, 0, 1)
        return np.sqrt((px - t * d[0]) ** 2 + (py - t * d[1]) ** 2 + (pz - t * d[2]) ** 2) - (ra + (rb - ra) * t)
    def path(s, pts, rad, k=0.02):
        d = None; r = np.interp(np.linspace(0, 1, len(pts)), np.linspace(0, 1, len(rad)), rad) if not np.isscalar(rad) else [rad] * len(pts)
        for i in range(len(pts) - 1):
            q = s.cap(pts[i], pts[i + 1], r[i], r[i + 1]); d = q if d is None else np.minimum(d, q)
        return d
    def box(s, c, half, rot=None, r=0.02):
        q = [np.abs(p) - h + r for p, h in zip(s._loc(c, rot), half)]
        return np.sqrt(sum(np.maximum(a, 0) ** 2 for a in q)) + np.minimum(np.maximum(q[0], np.maximum(q[1], q[2])), 0) - r
    def shell(s, zs, rx, ry, c=(0, 0), power=2.0, keel=0.0, yc=None):
        """Turned body with an oval section that changes with height. keel pulls the front to a ridge."""
        X = (s.x - c[0]); cy = c[1] if yc is None else np.interp(s.z, zs, yc); Y = s.y - cy
        a = np.interp(s.z, zs, rx); b = np.interp(s.z, zs, ry)
        if keel:
            b = b * (1 + keel * np.exp(-(X / (0.45 * a + 1e-3)) ** 2) * (Y < 0))
        q = (np.abs(X / a) ** power + np.abs(Y / b) ** power) ** (1 / power)
        return ((q - 1) * np.minimum(a, b)).astype(np.float32)
    def mesh(s, d, m=None, smooth_it=1, cols=None):
        w = 4 * s.g; d = np.clip(d, -w, w).astype(np.float32)
        for ax in range(3):                     # closed at the walls of the block
            i = [slice(None)] * 3
            for e in (0, -1): i[ax] = e; d[tuple(i)] = np.maximum(d[tuple(i)], s.g * 0.5)
        g = openvdb.FloatGrid(w); g.copyFromArray(d)
        p, q = g.convertToQuads(0.0)
        if len(p) == 0:
            raise RuntimeError("empty clay")
        P = p * s.g + s.lo
        o = obj("clay", P, [tuple(int(i) for i in f[::-1]) for f in q], m)
        if smooth_it:
            k = o.modifiers.new("s", "SMOOTH"); k.iterations = smooth_it; k.factor = 0.5; bake(o)
        if cols is not None:
            v = verts(o); c = o.data.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
            c.data.foreach_set("color", np.asarray(cols(v), np.float32).ravel())
        return o

def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b * (1 - h) + a * h - k * h * (1 - h)

def smax(a, b, k): return -smin(-a, -b, k)

def poly2(px, pz, P):
    """Distance to a closed outline in x/z, negative inside."""
    P = AT(P, float); d = np.full(px.shape, 1e9, np.float32); ins = np.zeros(px.shape, bool)
    for i in range(len(P)):
        a = P[i]; b = P[i - 1]; e = b - a; wx = px - a[0]; wz = pz - a[1]
        t = np.clip((wx * e[0] + wz * e[1]) / (e @ e + 1e-12), 0, 1)
        d = np.minimum(d, (wx - e[0] * t) ** 2 + (wz - e[1] * t) ** 2)
        c = (a[1] > pz) != (b[1] > pz)
        ins ^= c & (px < (b[0] - a[0]) * (pz - a[1]) / (b[1] - a[1] + 1e-12) + a[0])
    return np.where(ins, -1, 1) * np.sqrt(d)

# ---------------------------------------------------------------- armour, cloth and hair

def sheet(P, m, thick=0.03, closed=False, cut=None):
    """A skin over a grid of points; cut(i, j) drops the holes and tatters."""
    P = np.asarray(P, float); k, n = P.shape[:2]; f = []
    for i in range(k - 1):
        for j in range(n if closed else n - 1):
            q = (j + 1) % n
            if cut is None or not cut[i, j]:
                f.append((i * n + j, i * n + q, (i + 1) * n + q, (i + 1) * n + j))
    o = obj("sheet", P.reshape(-1, 3), f, m)
    if thick:
        q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = thick; q.offset = 0
    return o

def lame(c, r, tilt, a0, a1, m, trim, side=1, span=1.75, point=0.18, ridge=0.07, tw=0.028, turn=0.0, flare=0.05, thick=0.035, bead=True):
    """One plate of a pauldron: a band of an egg between polar angles a0 and a1. Its axis leans tilt outwards."""
    A = np.linspace(-span, span, 60); T = np.linspace(0, 1, 18); P = []
    M = np.array(Euler((0, side * tilt, 0)).to_matrix()); Z = np.array(Euler((0, 0, turn)).to_matrix())
    for t in T:
        row = []
        for a in A:
            e = a0 + (a1 + point * math.exp(-(a / 0.35) ** 2) - a0) * t
            k = 1 + ridge * math.exp(-(a / 0.16) ** 2) + flare * max(0, t - 0.75) ** 2 * 16
            v = AT((math.sin(e) * math.cos(a) * r[0] * side, math.sin(e) * math.sin(a) * r[1], math.cos(e) * r[2])) * k
            row.append(Z @ (M @ v) + c)
        P.append(row)
    sheet(P, m, thick)
    if trim:
        tube(P[-1], tw, trim, 8); tube([r_[0] for r_ in P], tw * 0.8, trim, 8); tube([r_[-1] for r_ in P], tw * 0.8, trim, 8)
        if bead:
            for j in range(6, 60, 9): ball(P[13][j], 0.03, trim, seg=10)
    return AT(P)

def pauldron(side, c, m, trim, r=(0.62, 0.60, 0.56), n=4, tilt=0.55, step=(0.07, -0.17), tw=0.028, point=0.18, ridge=0.07, turn=0.0, span=1.9):
    """Overlapping plates over a shoulder, top plate last."""
    for k in range(n - 1, 0, -1):
        s = 0.97 - 0.05 * k
        lame(AT(c) + (side * step[0] * k, 0, step[1] * k), [q * s for q in r], tilt + 0.16 * k, 0.55, 1.38, m, trim, side, tw=tw * 0.8, point=point, ridge=ridge, turn=turn, bead=False, span=span)
    lame(AT(c), r, tilt, 0.02, 1.30, m, trim, side, tw=tw, point=point, ridge=ridge, turn=turn, span=span)

def folds(a, seed=1, sharp=0.7):
    r = np.random.default_rng(seed); s = 0
    for f, k in ((3, 0.35), (5, 0.45), (8, 0.5), (13, 0.3), (21, 0.14)):
        q = np.sin(a * f + r.uniform(0, 6.28) + 0.7 * np.sin(a * 2 + r.uniform(0, 6.28)))
        s = s + k * (1 - 2 * np.abs(q) ** sharp)
    return s

def cloak(m, top=(0.42, 0.34, 1.32), bottom=(1.7, 1.1, -1.4), shoulders=(1.05, 0.62, 0.95), seed=1, fold=0.10, gap=0.0, thick=0.03, tatter=0.0, trim=None, y=0.1, at=0.3, tw=0.03):
    """Cloth that lies on the shoulders and falls. gap opens it in front (radians each side)."""
    n = 260; A = np.linspace(-pi / 2 + gap, 1.5 * pi - gap, n, endpoint=gap > 0); f = folds(A, seed); R = []; K = 90
    for t in np.linspace(0, 1, K):
        if t < at:
            u = t / at; q = math.sin(u * pi / 2); b = top[0] + (shoulders[0] - top[0]) * q; d = top[1] + (shoulders[1] - top[1]) * q; z = top[2] + (shoulders[2] - top[2]) * (1 - math.cos(u * pi / 2))
            amp = fold * 0.35 * u
        else:
            u = (t - at) / (1 - at); b = shoulders[0] + (bottom[0] - shoulders[0]) * u; d = shoulders[1] + (bottom[1] - shoulders[1]) * u; z = shoulders[2] + (bottom[2] - shoulders[2]) * u ** 1.1
            amp = fold * (0.35 + 0.65 * min(1, u * 2))
        k = 1 + amp * f
        R.append(np.stack([b * k * np.cos(A), y + d * k * np.sin(A), z + 0.03 * np.sin(A * 7 + seed) * t], -1))
    cut = None
    if tatter:
        cut = np.zeros((K - 1, n), bool)
        for i in range(K - 1):
            for j in range(n):
                h = mnoise.noise(Vector((A[j] * 5.0, i * 0.05, seed))) + 0.6 * mnoise.noise(Vector((A[j] * 14.0, i * 0.12, seed + 5)))
                cut[i, j] = h > 1.15 - tatter * (i / K) ** 1.6 * 1.6
    o = sheet(R, m, thick, closed=gap == 0, cut=cut)
    if trim and gap:
        for j in (0, -1): tube([r_[j] for r_ in R], tw, trim, 8)
    return AT(R)

def sleeve(m, trim, pts, rads, seed=1, fold=0.10, droop=0.5, ragged=0.0, tw=0.028, n=110):
    """A cloth sleeve along a curve; folds gather at the elbow and the cuff hangs open."""
    P = spline(pts, 60); r = np.interp(np.linspace(0, 1, 60), np.linspace(0, 1, len(rads)), rads); T = np.gradient(P, axis=0); T /= np.linalg.norm(T, axis=1, keepdims=True)
    A = np.linspace(0, 2 * pi, n, endpoint=False); f = folds(A, seed); R = []
    g = [mnoise.noise(Vector((a * 3.0, seed, 0))) + 0.5 * mnoise.noise(Vector((a * 11.0, seed, 4))) for a in A]
    for i, p in enumerate(P):
        t = i / 59; u = np.cross(T[i], (0, 0, 1.0)); u /= np.linalg.norm(u) + 1e-6; w = np.cross(u, T[i])
        wr = 0.055 * np.sin(t * 34 + 1.6 * np.sin(A * 2 + seed) + seed) * math.exp(-((t - 0.5) / 0.28) ** 2)
        k = r[i] * (1 + fold * f * (0.25 + 0.75 * t) + wr); d = -droop * t ** 4 * np.clip(-np.sin(A), 0, 1) ** 1.5
        e = AT(g) * ragged * t ** 6
        R.append(p + u * (k * np.cos(A))[:, None] + w * (k * np.sin(A) + d)[:, None] + T[i] * e[:, None])
    sheet(R, m, 0.03, closed=True)
    if trim: tube(list(R[-1]) + [R[-1][0]], tw, trim, 8)

def blade(base, tip, w, th, m, bend=(0, 0, 0), face=(0, -1, 0), n=16, notch=0.0, seed=1, tipk=0.75):
    """A flat spike with a ridge from base to tip."""
    base = AT(base, float); tip = AT(tip, float); d = tip - base; d /= np.linalg.norm(d)
    u = np.cross(d, AT(face, float)); u /= np.linalg.norm(u); v = np.cross(u, d); r = np.random.default_rng(seed); R = []
    for i in range(n):
        t = i / (n - 1); p = base + (tip - base) * t + AT(bend, float) * math.sin(t * pi * 0.5) ** 2
        k = w * (1 - t ** (1 / (1.0001 - tipk) * 0.6)) + 0.002 if tipk < 1 else w
        k *= 1 - notch * r.random(); q = th * (k / w) ** 0.7
        R.append([p - u * k, p - u * k * 0.35 + v * q * 0.55, p + v * q, p + u * k * 0.35 + v * q * 0.55, p + u * k, p + u * k * 0.35 - v * q * 0.55, p - v * q, p - u * k * 0.35 - v * q * 0.55])
    return loft(R, m, caps=True, smooth_=False)

def placed(fn, pivot=(0, 0, 0), rot=(0, 0, 0), scale=1.0, move=(0, 0, 0)):
    """Builds fn() and turns and scales it about a pivot."""
    p = Vector(pivot); q = Euler(rot).to_matrix() @ (p * scale)
    return group(new_objects(fn), p - q + Vector(move), rot, scale)

def gauntlet(m, trim, at, shaft, elbow, side=1, grip=0.19, scale=1.0, clawed=0.0):
    """A closed armoured fist round a shaft that runs through at along the vector shaft; the cuff looks to the elbow."""
    z = AT(shaft, float); z /= np.linalg.norm(z); x = (AT(elbow, float) - AT(at, float)) * side; x -= z * (x @ z); x /= np.linalg.norm(x); y = np.cross(z, x)
    rot = tuple(Matrix((x, y, z)).transposed().to_euler())
    def make():
        for i in range(4):
            z = 0.165 - i * 0.11; w = 0.062 - 0.004 * i
            P = [(side * 0.17, 0.03, z), (side * 0.13, -grip * 0.95, z), (side * -0.06, -grip * 1.08, z - 0.01), (side * -0.18, -grip * 0.45, z - 0.015), (side * -0.13, grip * 0.35, z - 0.015)]
            for a, b, q in zip(P, P[1:], (1.12, 1.0, 0.92, 0.8)):
                cap(a, b, w * q, w * q * (0.94 if not (clawed and b is P[-1]) else 0.2), m)
            for p in P[1:3]: ball(p, w * 1.14, trim or m, seg=16)
            blade((side * 0.12, -grip * 1.12, z), (side * -0.05, -grip * 1.28, z), w * 0.75, 0.025, m)
        cap((side * 0.12, 0.05, 0.17), (side * -0.03, -grip * 0.55, 0.30), 0.075, 0.058, m)
        cap((side * -0.03, -grip * 0.55, 0.30), (side * -0.15, -grip * 0.62, 0.27), 0.056, 0.04, m)
        q = join([ball((side * 0.17, 0.03, 0.0), (0.12, 0.17, 0.23), seg=24)], 0.03, 1, m)
        for k in range(3):
            o = lathe([(0.13 + 0.03 * k, 0.0), (0.145 + 0.032 * k, 0.10), (0.165 + 0.036 * k, 0.2)], m, 32)
            o.location = (side * (0.24 + 0.13 * k), 0.03 + 0.02 * k, 0); o.rotation_euler = (0, side * pi / 2, 0); o.scale = (1.15, 1.0, 1)
            s = o.modifiers.new("t", "SOLIDIFY"); s.thickness = 0.025
        if trim:
            tube([(side * 0.70, 0.07 + 0.237 * math.cos(a), 0.273 * math.sin(a)) for a in np.linspace(0, 2 * pi, 40)], 0.026, trim, 8)
    return group(new_objects(make), at, rot, scale)

def strands(guides, m, n=14, spread=0.05, rad=0.012, seed=1, wave=0.02, taper=0.15, seg=5, steps=22, tipk=0.75):
    """Locks of hair: every guide curve becomes a bundle of thin tubes that gather at the tip."""
    r = np.random.default_rng(seed); G = AT([spline(g, steps) for g in guides]); K = len(G) * n
    P = np.repeat(G, n, 0); o = r.normal(size=(K, 1, 3)); o /= np.linalg.norm(o, axis=2, keepdims=True); o *= spread * r.random((K, 1, 1)) ** 0.5
    t = np.linspace(0, 1, steps)[None, :, None]; ph = r.uniform(0, 6.28, (K, 1, 1))
    Q = P + o * (1 - tipk * t ** 1.5) + wave * np.sin(t * 9 + ph) * r.normal(size=(K, 1, 3)) * t
    T = np.gradient(Q, axis=1); T /= np.linalg.norm(T, axis=2, keepdims=True) + 1e-9
    u = np.cross(T, AT((0.31, 0.89, 0.23))); u /= np.linalg.norm(u, axis=2, keepdims=True) + 1e-9; v = np.cross(T, u)
    w = rad * r.uniform(0.7, 1.3, (K, 1, 1)) * np.minimum(1, 0.6 + 2.0 * t) * (1 - (1 - taper) * t ** 2)
    a = np.arange(seg) * 2 * pi / seg
    V = Q[:, :, None] + (u[:, :, None] * np.cos(a)[None, None, :, None] + v[:, :, None] * np.sin(a)[None, None, :, None]) * w[:, :, None]
    c = np.repeat(r.uniform(0.7, 1.25, len(G)), n) * r.uniform(0.7, 1.35, K)
    C = np.ones((K, steps, seg, 4)); C[..., :3] = c[:, None, None, None]; C[..., 3] = t[..., None][..., 0]
    i = np.arange(steps - 1)[:, None] * seg; j = np.arange(seg)[None]; b = (j + 1) % seg
    f = np.stack([i + j, i + b, i + seg + b, i + seg + j], -1).reshape(-1, 4)
    F = (f[None] + (np.arange(K) * steps * seg)[:, None, None]).reshape(-1, 4)
    return obj("hair", V.reshape(-1, 3), F.tolist(), m, True, C.reshape(-1, 4))

SKULL = AT((0, 0.06, 1.91)), AT((0.335, 0.41, 0.355))

def grow(face, mask, comb, count, L, seed=1, lift=0.25, drop=0.6, keep_off=0.02, steps=9, curl=0.0):
    """Guides that start on the skin where mask(x, y, z) holds, follow comb(p) over the skull and then fall."""
    r = np.random.default_rng(seed); v = verts(face); v = v[mask(v[:, 0], v[:, 1], v[:, 2])]; out = []
    if len(v) == 0: raise RuntimeError("no skin to grow on")
    for p in v[r.choice(len(v), count)]:
        l = L * r.uniform(0.75, 1.2) / steps; P = [p.copy()]; q = p.copy(); ph = r.uniform(0, 6.28)
        for k in range(steps):
            nrm = (q - SKULL[0]) / SKULL[1] ** 2; nrm /= np.linalg.norm(nrm); d = AT(comb(p, k / steps), float) + r.normal(size=3) * 0.10
            d /= np.linalg.norm(d); near_ = np.linalg.norm((q - SKULL[0]) / SKULL[1]) < 1.25
            if near_: d = d - nrm * min(0, d @ nrm) + nrm * lift * (1 - k / steps)
            d = d + AT((curl * math.sin(k * 1.9 + ph), curl * math.cos(k * 1.9 + ph), -drop * (k / steps)))
            q = q + d / np.linalg.norm(d) * l; e = np.linalg.norm((q - SKULL[0]) / SKULL[1]); lim = 1 + keep_off / 0.35 + 0.05 * k / steps
            if e < lim: q = SKULL[0] + (q - SKULL[0]) * lim / e
            P.append(q.copy())
        out.append(P)
    return out

def hairline(x, y, z, front=2.06, side=0.10):
    """Where hair grows on a head: above the brow in front, down to the nape behind."""
    return z > np.interp(y, [-0.30, -0.16, -0.02, 0.08, 0.2, 0.45], [front, front - 0.05, 1.86, 1.74, 1.58, 1.50]) - side * 0 * x

def scalp(m, front=2.06, thick=0.018):
    c = Clay((-0.46, -0.42, 1.36), (0.46, 0.58, 2.34), 0.013); d = c.ell(SKULL[0], SKULL[1] + thick)
    lim = np.interp(c.y, [-0.30, -0.16, -0.02, 0.08, 0.2, 0.45], [front, front - 0.05, 1.86, 1.74, 1.58, 1.50])
    return c.mesh(np.maximum(d, lim - c.z), m, 1)

def hairmat(name, root, tip, rough=0.42):
    if name in fp._mats:
        return fp._mats[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; p = nt.nodes["Principled BSDF"]
    a = nt.nodes.new("ShaderNodeVertexColor"); a.layer_name = "Col"
    r = nt.nodes.new("ShaderNodeValToRGB"); r.color_ramp.elements[0].color = lin(root); r.color_ramp.elements[1].color = lin(tip)
    x = nt.nodes.new("ShaderNodeMix"); x.data_type = "RGBA"; x.blend_type = "MULTIPLY"; x.inputs[0].default_value = 1
    nt.links.new(a.outputs[1], r.inputs[0]); nt.links.new(r.outputs[0], x.inputs[6]); nt.links.new(a.outputs[0], x.inputs[7]); nt.links.new(x.outputs[2], p.inputs["Base Color"])
    p.inputs["Roughness"].default_value = rough
    fp._mats[name] = m
    return m

def cuirass(m, trim, relief=None, relm=None, waist=0.62, chest=0.92, keel=0.12, band=True, grain=0.012, neck=0.44, line=0.06, deep=0.045, scales=0.0):
    """A breastplate with rolled edges; relief(x, z) is the outline of a raised emblem on the chest."""
    c = Clay((-1.05, -0.95, -1.15), (1.05, 0.55, 1.04), grain); ax = np.abs(c.x)
    b = c.shell([-1.15, -0.7, -0.35, 0.15, 0.50, 0.80, 1.0], [waist + 0.10, waist, waist + 0.03, chest - 0.08, chest, 0.78, 0.5], [0.46, 0.42, 0.46, 0.60, 0.62, 0.50, 0.38], keel=keel, power=2.2)
    m_ = Clay.__new__(Clay); m_.__dict__.update(c.__dict__); m_.x = ax
    b = smin(b, m_.ell((0.34, -0.40, 0.42), (0.36, 0.26, 0.30)), 0.10)
    if scales:                                  # rows of round scales, like a fish
        row = c.z / (scales * 0.62); iv = np.floor(row); fu = np.arctan2(c.x, -(c.y - 0.02)) * 0.72 / scales + 0.5 * (iv % 2); fu = (fu - np.floor(fu) - 0.5) * 2; fv = row - iv
        e_ = fv - 0.55 * fu ** 2; b = b - 0.030 * np.where(e_ > 0, 1 - 0.75 * e_, 0.12)
    nk = c.ell((0, -0.16, 1.06), (neck, 0.62, 0.30)); arm = m_.cap((1.02, 0.6, 0.62), (1.02, -0.9, 0.62), 0.30)
    o = np.maximum(smax(smax(b, -nk, 0.01), -arm, 0.01), -(b + 0.06))
    cr = c.z - (-0.10 + 0.55 * np.clip(ax - 0.0, 0, 1) ** 1.6)          # where belly plates begin
    g = np.minimum(np.abs(cr), np.minimum(np.abs(cr + 0.30), np.abs(cr + 0.58)))
    o = np.maximum(o, -np.maximum(g - 0.010, -(b + 0.028)))
    c.mesh(o, m, 1)
    lines = np.minimum(np.abs(nk) - line * 0.55, np.abs(arm) - line * 0.55)
    if band: lines = np.minimum(lines, np.abs(cr) - line * 0.5)
    t = smax(np.maximum(lines, b - 0.030), -(b + 0.04), 0.01); t = np.maximum(t, np.maximum(-nk - line * 0.5, -arm - line * 0.5))
    c.mesh(t, trim, 1)
    if relief is not None:
        e = np.maximum(relief(c.x, c.z), np.maximum(b - deep, c.y)); e = np.maximum(e, -(b + 0.03)); c.mesh(smax(e, relief(c.x, c.z) + b * 0.8 - 0.02, 0.01), relm or trim, 1)

def hood(m, trim=None, hem=0.98, open_=(0.30, 0.50), peak=0.45, z=1.74, width=0.47, seed=1, depth=-0.50, wrinkle=0.028, tw=0.018, low=0.0):
    """A cloth hood with a deep mouth, falling on the shoulders. open_ is half the width and height of the mouth."""
    c = Clay((-0.95, -0.80, 0.78), (0.95, 0.95, 2.62), 0.0125)
    d = c.ell((0, 0.08, 1.86), (width, 0.54, 0.54)); d = smin(d, c.cap((0, 0.30, 2.05), (0, 0.42 + peak * 0.5, 2.10 + peak * 0.3), 0.30, 0.05), 0.22)
    d = smin(d, c.cap((0, -0.16, 1.80), (0, -0.20, 1.60), width * 0.86, width * 0.80), 0.18)
    d = smin(d, c.shell([0.78, 0.95, 1.15, 1.35, 1.5], [0.98, 0.86, 0.60, 0.46, 0.42], [0.66, 0.60, 0.50, 0.44, 0.40], c=(0, 0.04)) + 4 * np.maximum(0, c.z - 1.52), 0.16)
    a = np.arctan2(c.x, c.z - 1.55); q = fbm(a * 3.2 + 9 + c.y * 1.5, c.y * 2.6 + 5 + 0.6 * np.abs(a), seed, 2) - 0.5; q2 = fbm(c.x * 4 + 7, c.z * 9 + 30 + np.abs(c.x) * 6, seed + 3, 2) - 0.5
    lo_ = smooth(1.45, 1.20, c.z); d = d + (q * (1 - lo_) + q2 * lo_ * 1.5) * wrinkle * 3.0
    zz = c.z - z; top_ = np.where(zz > 0, open_[1] * 0.92, open_[1] * 1.05); xx = np.abs(c.x) * (1 + 0.35 * np.clip(zz / open_[1], 0, 1) ** 2)
    o = (np.sqrt((xx / open_[0]) ** 2 + (zz / top_) ** 2) - 1) * open_[0]
    front = np.maximum(o, c.y + 0.02)
    s = smax(np.maximum(d, -(d + 0.045)), -front, 0.02); s = np.maximum(s, np.where((c.z < 1.3 - low) & (c.y < 0), -(d + 0.045), -9.0))
    hm = hem - 0.24 * np.exp(-(c.x / 0.40) ** 2) * (c.y < 0.1) + 0.035 * np.sin(np.arctan2(c.x, c.y) * 9 + seed) - c.z; s = np.maximum(s, hm)
    c.mesh(s, m, 1)
    if trim:
        c.mesh(smax(np.maximum(np.abs(hm + tw) - tw * 1.1, np.abs(d + 0.01) - 0.034), c.y - 0.5, 0.01), trim, 1)
        c.mesh(smax(np.maximum(np.abs(o - tw * 0.6) - tw, np.abs(d + 0.01) - 0.032), c.y + 0.02, 0.01), trim, 1)

def furband(path, m, count=500, L=0.22, seed=1, out=(0, 0, 0.4), width=0.08, down=0.3, n=9, rad=0.006):
    """A band of fur along a path; hairs stand away from its middle and fall."""
    P = spline(path, 200); r = np.random.default_rng(seed); mid = P.mean(0); g = []
    for i in r.integers(0, 200, count):
        a = r.normal(size=3); a /= np.linalg.norm(a); u = P[i] - mid; u /= np.linalg.norm(u) + 1e-6; d = a * 0.8 + u * 0.7 + AT(out); d /= np.linalg.norm(d)
        p = P[i] + a * width * 0.6; l = L * r.uniform(0.6, 1.2); g.append([p, p + d * l * 0.45 + (0, 0, 0.02), p + d * l * 0.9 - AT((0, 0, down * l))])
    strands(g, m, n=n, spread=0.035, rad=rad, seed=seed, wave=0.01, steps=8, seg=4)

def shingles(P, m, cols, rows, count, L=0.30, w=0.10, seed=1, lift=0.35, half=None, tilt=0.25):
    """Leaves or feathers laid in rows down a grid of points (as cloak returns it), lower rows first."""
    r = np.random.default_rng(seed); V = []; F = []; C = []; cc = AT([lin(q)[:3] for q in cols]); K, N = P.shape[:2]
    for i in sorted(rows, reverse=True):
        for q in range(count):
            j = int((q + 0.5 * (i % 2) + r.uniform(-0.2, 0.2)) * N / count) % N; p = P[i, j]; dn = P[min(K - 1, i + 3), j] - P[max(0, i - 1), j]; dn /= np.linalg.norm(dn) + 1e-9
            ac = P[i, (j + 2) % N] - P[i, j - 2]; ac /= np.linalg.norm(ac) + 1e-9; nr = np.cross(ac, dn); nr /= np.linalg.norm(nr) + 1e-9
            if nr @ (p - AT((0, 0.1, p[2]))) < 0: nr = -nr
            e = dn + ac * r.uniform(-tilt, tilt); e /= np.linalg.norm(e); l = L * r.uniform(0.75, 1.25); ww = w * r.uniform(0.8, 1.2); k0 = len(V); base = cc[r.integers(len(cc))] * r.uniform(0.7, 1.25)
            for a in range(8):
                t = a / 7; k = ww * math.sin(min(1, t * 1.02) ** 0.62 * pi) ** 0.8 + 0.002
                for b, u in enumerate((-1, -0.5, 0, 0.5, 1)):
                    V.append(p + e * l * t + ac * k * u + nr * (0.03 + lift * l * t * (1 - 0.45 * t) - 0.10 * ww * u * u * 3 - (0.012 if u == 0 else 0)))
                    C.append([*(base * (0.55 + 0.75 * t) * (0.7 if u == 0 else 1.0 if abs(u) == 1 else 1.12)), 1])
            F += [(k0 + a * 5 + b, k0 + a * 5 + b + 1, k0 + a * 5 + b + 6, k0 + a * 5 + b + 5) for a in range(7) for b in range(4)]
    o = obj("leaves", V, F, m, True, C); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.008
    return o

def antler(m, side, at, size=1.0, seed=1, spread=1.0):
    at = AT(at, float); S = lambda p: at + AT((side * p[0] * spread, p[1], p[2])) * size
    main = spline([S(q) for q in ((0, 0, 0), (0.22, 0.06, 0.22), (0.48, 0.05, 0.42), (0.58, 0.0, 0.78), (0.44, -0.06, 1.14))], 40); tube(main, [0.062 * size, 0.055 * size, 0.045 * size, 0.012 * size], m, 14, wob=0.5, seed=seed)
    for i, tip in ((8, (0.12, -0.22, 0.50)), (17, (0.86, -0.05, 0.62)), (25, (0.30, -0.06, 0.92)), (30, (0.92, 0.0, 1.08))):
        b = main[i]; t = S(tip); tube(spline([b, (b + t) / 2 + AT((side * 0.05, 0, -0.05)) * size, t], 16), [0.042 * size, 0.032 * size, 0.006 * size], m, 10, wob=0.4, seed=seed + i)

def openhand(m, at, fingers, palm, side=1, curl=0.35, spread=0.14, scale=1.0, nails=0.0, nailm=None, thin=1.0, wrist=0.5):
    """An open hand. fingers: where they point; palm: where the palm looks. side 1 is the figure's left hand."""
    z = AT(fingers, float); z /= np.linalg.norm(z); y = -AT(palm, float); y -= z * (y @ z); y /= np.linalg.norm(y); x = np.cross(y, z)
    def make():
        o = [ball((0, 0.01, 0), (0.17, 0.07, 0.19), seg=24), cap((0, 0.02, -0.12), (0, 0.03, -0.12 - wrist), 0.095, 0.105)]; tips = []
        for i in range(4):
            a = (i - 1.5) * spread; L = (0.16, 0.19, 0.185, 0.145)[i if side > 0 else i]; p = AT((-0.125 + i * 0.083, 0, 0.13 - 0.02 * abs(i - 1.5))); th = 0.05
            for j in range(3):
                th += curl * (0.7, 1.1, 0.9)[j]; l = L * (1.05, 0.82, 0.66)[j]; q = p + AT((math.sin(a) * math.cos(th), -math.sin(th), math.cos(a) * math.cos(th))) * l
                o.append(cap(p, q, (0.047 - 0.006 * j) * thin, (0.041 - 0.006 * j) * thin)); d = (q - p) / l; p = q
            tips.append((p, d))
        s = -side; p = AT((s * 0.12, -0.02, -0.07)); q = p + AT((s * 0.13, -0.06, 0.11)); o.append(cap(p, q, 0.062, 0.044 * thin)); e = q + AT((s * 0.05, -0.06, 0.14)); o.append(cap(q, e, 0.043 * thin, 0.034 * thin)); tips.append((e, (e - q) / np.linalg.norm(e - q)))
        join(o, 0.014, 2, m)
        if nails:
            for p, d in tips: blade(p - d * 0.05, p + d * nails, 0.030 * thin, 0.016, nailm or m, tipk=0.6)
    return group(new_objects(make), at, tuple(Matrix((x, y, z)).transposed().to_euler()), scale)

def shield(face_m, trim, core, size=1.0, star=True):
    def outline(k):
        P = spline([(0, 1.22), (0.45, 1.12), (0.98, 1.22), (1.02, 0.5), (0.92, -0.25), (0.6, -1.05), (0.0, -1.75)], 40); P = [(x * k, z * k) for x, z in P]
        return P + [(-x, z) for x, z in P[-2:0:-1]]
    O = outline(1.0); D = 0.24; o = loft([[(x * q, -D * (1 - q * q), z * q) for x, z in O] for q in np.linspace(1, 0.02, 24)], face_m); recalc(o)
    tube([(x, 0, z) for x, z in O] + [(O[0][0], 0, O[0][1])], 0.075, trim, 12)
    for k, w in ((0.86, 0.030), (0.80, 0.014)): tube([(x * k, -D * (1 - k * k) - 0.005, z * k) for x, z in O] + [(O[0][0] * k, -D * (1 - k * k) - 0.005, O[0][1] * k)], w, trim, 8)
    for i in range(0, len(O), 6): ball((O[i][0] * 0.93, -D * (1 - 0.865) - 0.02, O[i][1] * 0.93), 0.035, trim, seg=10)
    if star:
        gem_star(4, 0.92, 0.20, 0.17, trim, long=0.66, at=(0, -0.25, 0.05)); gem_star(4, 0.46, 0.17, 0.14, trim, at=(0, -0.22, 0.05), rot=(0, pi / 4, 0)); ball((0, -0.38, 0.05), (0.11, 0.07, 0.11), core, seg=24)

def beard(f, m, L=0.45, count=150, seed=1, top=1.50, wide=0.24, rad=0.008, n=12, tache=True, wave=0.02, drop=0.8, side=True):
    g = grow(f, lambda x, y, z: (y < -0.02) & (z > 1.26) & (z < top - 0.9 * np.maximum(0, 0.10 - np.abs(x)) + (0.9 * np.maximum(0, np.abs(x) - 0.16) if side else 0)) & (np.abs(x) < wide + 0.06), lambda p, t: (p[0] * 1.2 * (1 - t), -0.55 + 0.5 * t, -1.0), count, L, seed=seed, drop=drop)
    strands(g, m, n=n, spread=0.04, rad=rad, seed=seed, wave=wave)
    if tache:
        g = grow(f, lambda x, y, z: (y < -0.33) & (z > 1.503) & (z < 1.545) & (np.abs(x) < 0.085), lambda p, t: (math.copysign(0.9, p[0]) * (1 - 0.5 * t), -0.35 + 0.4 * t, -0.35 - 0.6 * t), 60, min(0.24, 0.12 + L * 0.25), seed=seed + 1, drop=0.6)
        strands(g, m, n=8, spread=0.018, rad=rad * 0.85, seed=seed + 1, wave=wave * 0.4)

def collar(m, trim, n=2, r0=0.285, top=1.21, step=0.12):
    for k in range(n):
        a = np.linspace(0, 2 * pi, 80); z = top - step * k; e = r0 + 0.10 * k; R = []
        for r_, dz in ((e, 0), (e - 0.012, -0.05), (e + 0.02, -0.11), (e + 0.11, -0.20)):
            R.append(np.stack([r_ * 1.12 * np.cos(a[:-1]), 0.04 + r_ * np.sin(a[:-1]), z + dz + 0.06 * np.clip(np.sin(a[:-1]), -0.6, 1)], -1))
        sheet(R, m, 0.03, closed=True)
        tube(np.stack([e * 1.12 * np.cos(a), 0.04 + e * np.sin(a), z + 0.06 * np.clip(np.sin(a), -0.6, 1)], -1), 0.022, trim, 8)

def arm(m, trim, a, b, c, r=(0.25, 0.21, 0.15), elbow=True):
    """Upper arm a-b and forearm b-c in plate."""
    a, b, c = AT(a, float), AT(b, float), AT(c, float)
    cap(a, b, r[0], r[1], m); d = (c - b) / np.linalg.norm(c - b); L = np.linalg.norm(c - b)
    tube([b + d * L * t for t in np.linspace(0.05, 1, 14)], [r[1] * 1.0, r[1] * 1.12, r[2] * 1.15, r[2]], m, 28)
    if elbow:
        ball(b, r[1] * 1.22, trim, seg=28); u = b - (a + c) / 2; u /= np.linalg.norm(u) + 1e-6; blade(b, b + u * r[1] * 2.0, r[1] * 0.55, r[1] * 0.4, trim, tipk=0.5)
    for t in (0.30, 0.92):
        p = b + d * L * t; q = np.interp(t, [0, 0.33, 0.66, 1], [r[1], r[1] * 1.12, r[2] * 1.15, r[2]]) + 0.018; tube([p - d * 0.03, p + d * 0.03], q, trim, 28)

def longsword(bl, hilt, L=2.6, w=0.13, gem=None, guard=0.46):
    """Point up along z, the hand at the origin."""
    n = 40; R = []
    for i in range(n):
        t = i / (n - 1); z = 0.24 + t * L; k = w * (1 - 0.30 * t) * (1 if t < 0.88 else max(0.01, 1 - ((t - 0.88) / 0.12) ** 1.5)); d = 0.035 * (k / w) ** 0.5; f = 0.35 if t < 0.7 else 0.35 * max(0, 1 - (t - 0.7) / 0.1)
        R.append([(-k, 0, z), (-k * 0.40, -d, z), (-k * 0.22, -d * (1 - f), z), (k * 0.22, -d * (1 - f), z), (k * 0.40, -d, z), (k, 0, z), (k * 0.40, d, z), (-k * 0.40, d, z)])
    loft(R, bl, smooth_=False)
    for s in (-1, 1):
        tube(spline([(0, 0, 0.23), (s * guard * 0.5, 0, 0.22), (s * guard * 0.85, 0, 0.27), (s * guard, 0, 0.38)], 20), [0.075, 0.055, 0.055, 0.02], hilt, 14); ball((s * guard, 0, 0.37), 0.045, hilt, seg=14)
    ball((0, 0, 0.23), (0.12, 0.09, 0.11), hilt, seg=24)
    if gem: ball((0, -0.08, 0.23), (0.055, 0.035, 0.055), gem, seg=18)
    tube([(0, 0, z) for z in np.linspace(-0.46, 0.16, 18)], [0.050 + 0.010 * (i % 2) for i in range(18)], leather(), 16); ball((0, 0, -0.52), 0.095, hilt, seg=24)

def sun2(px, pz, c, r, n=12, long=1.0):
    P = []
    for i in range(2 * n):
        a = pi / 2 + i * pi / n; q = r * (1.0 if i % 4 == 0 else 0.80) * long if i % 2 == 0 else r * 0.52; P.append((c[0] + q * math.cos(a), c[1] + q * math.sin(a)))
    d = poly2(px, pz, P); R = np.hypot(px - c[0], pz - c[1])
    return np.maximum(d, -(np.abs(R - r * 0.40) - r * 0.035))

def star2(px, pz, c, r, r1=0.24, down=1.35, n=4):
    P = []
    for i in range(2 * n):
        a = pi / 2 + i * pi / n; q = r if i % 2 == 0 else r * r1
        if i == n: q = r * down
        P.append((c[0] + q * math.cos(a), c[1] + q * math.sin(a)))
    return poly2(px, pz, P)

# ---------------------------------------------------------------- faces

def skinmat():
    if "skin" in fp._mats: return fp._mats["skin"]
    m = painted("skin", rough=0.52, bump=0.10); p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Subsurface Weight"].default_value = 0.22; p.inputs["Subsurface Radius"].default_value = (0.10, 0.035, 0.02); p.inputs["Subsurface Scale"].default_value = 0.4
    p.inputs["Specular IOR Level"].default_value = 0.35
    return m

def head(skin="#e6b592", lip="#b0604c", iris="#5a3a1c", browcol="#5a3418", male=1.0, age=0.0, look=(0, 0), smile=0.0, frown=0.3, stubble=0.0, lash=0.5, glow_eyes=0.0, wide=1.0, neck=1.0, ears=True):
    """A face, eyes at z 1.76, chin at 1.27, looking to -y. male 0..1 shapes brow, jaw, nose and lips; age hollows it."""
    c = Clay((-0.50, -0.62, 0.86), (0.50, 0.56, 2.32), 0.0072, True); f = 1 - male; ax = np.abs(c.x)
    both = lambda q: q                          # everything on ax is mirrored
    m = Clay.__new__(Clay); m.__dict__.update(c.__dict__); m.x = ax
    d = c.ell((0, 0.06, 1.91), (0.335, 0.41, 0.355))
    d = smin(d, c.ell((0, -0.10, 1.63), (0.262, 0.285, 0.37)), 0.10)
    jw = 0.205 + 0.022 * male; jz = 1.485 + 0.02 * f
    d = smin(d, m.cap((jw, 0.0, jz + 0.12), (jw - 0.02, -0.03, jz), 0.062), 0.09)
    d = smin(d, m.cap((jw - 0.02, -0.03, jz), (0.060 * (0.7 + 0.4 * male), -0.285, 1.330), 0.066, 0.058), 0.07)
    d = smin(d, m.ell((0.0, -0.318, 1.330 + 0.008 * f), (0.075 + 0.022 * male, 0.062, 0.060)), 0.05)
    d = smin(d, m.ell((0.195, -0.200, 1.655 + 0.01 * f), (0.080, 0.085, 0.060), (0, 0.35, 0)), 0.11)          # cheekbones
    d = smax(d, -m.ell((0.215, -0.33, 1.50), (0.075, 0.085, 0.11 + 0.02 * age)), 0.09 - 0.02 * age) if male + age > 0.3 else d
    bz = 1.853 + 0.018 * f; bk = 0.030 + 0.014 * male
    d = smin(d, m.path([(0.045, -0.352, bz - 0.020 - 0.02 * frown), (0.13, -0.350, bz + 0.006), (0.235, -0.255, bz - 0.012)], [bk, bk, bk * 0.8]), 0.05)
    d = smax(d, -m.ell((0.142, -0.405, 1.762), (0.088, 0.075, 0.052 + 0.006 * f)), 0.055)                       # sockets
    nw = 1.0 + 0.18 * male
    n = c.path([(0, -0.345, 1.835), (0, -0.392, 1.745), (0, -0.452, 1.635), (0, -0.478, 1.598)], [0.026 * nw, 0.027 * nw, 0.034 * nw, 0.040 * nw])
    n = smin(n, m.ell((0.046 * nw, -0.418, 1.585), (0.030 * nw, 0.044, 0.030)), 0.022)
    d = smin(d, n, 0.040)
    d = smax(d, -m.ell((0.024 * nw, -0.440, 1.560), (0.013, 0.022, 0.012)), 0.010)
    d = smin(d, c.ell((0, -0.335, 1.468), (0.105, 0.062, 0.075)), 0.06)                                         # mouth
    mz = 1.472; up = 0.018 * smile; full = 0.8 + 0.5 * f
    d = smin(d, m.path([(0.0, -0.399, mz + 0.013), (0.022, -0.401, mz + 0.018), (0.060, -0.378, mz + 0.007 + up * 0.4), (0.096, -0.340, mz + up)], [0.013 * full, 0.0135 * full, 0.010 * full, 0.004]), 0.014)
    d = smin(d, m.path([(0.0, -0.396, mz - 0.021), (0.035, -0.388, mz - 0.018), (0.080, -0.352, mz - 0.003 + up * 0.7)], [0.0165 * full, 0.014 * full, 0.005]), 0.016)
    d = smax(d, -m.path([(0.0, -0.418, mz - 0.003), (0.045, -0.402, mz - 0.001), (0.104, -0.350, mz + 0.001 + up)], [0.0045, 0.0045, 0.005]), 0.008)
    d = smax(d, -c.ell((0, -0.395, 1.405), (0.055, 0.022, 0.016)), 0.03)
    if age:
        d = smax(d, -m.path([(0.072, -0.405, 1.60), (0.105, -0.372, 1.54), (0.118, -0.345, 1.475)], 0.006 + 0.005 * age), 0.022)
        d = smax(d, -m.path([(0.09, -0.352, 1.700), (0.15, -0.345, 1.685), (0.20, -0.30, 1.70)], 0.005 * age), 0.022)
        for q in range(3): d = smax(d, -c.path([(-0.14, -0.33, 1.95 + 0.045 * q), (0, -0.365, 1.94 + 0.045 * q), (0.14, -0.33, 1.95 + 0.045 * q)], 0.004 * age), 0.02)
    er = 0.080; ec = AT((0.142, -0.268, 1.760)); hw = 0.076
    d = smin(d, m.ell(ec, er + 0.013), 0.022)
    # The opening of the eye is cut through the lid.
    up_ = (0.030 + 0.005 * f - 0.007 * frown) * wide; lo_ = 0.022 * wide; tl = 0.05 + 0.05 * f
    ez = lambda x, z: (z - ec[2]) - tl * (x - ec[0])
    zu = lambda x: up_ * np.clip(1 - np.abs((x - ec[0] + 0.010) / hw) ** 2.2, -1, 1); zl = lambda x: -lo_ * np.clip(1 - np.abs((x - ec[0] - 0.008) / hw) ** 2.0, -1, 1)
    o_ = np.maximum(ez(ax, c.z) - zu(ax), zl(ax) - ez(ax, c.z))
    crease = np.abs(ez(ax, c.z) - zu(ax) - 0.020 - 0.004 * f) - 0.0025
    d = smax(d, -np.maximum(np.maximum(crease, np.abs(ax - ec[0]) - 0.066), np.maximum(-d - 0.008, c.y + 0.2)), 0.008)
    d = smax(d, -np.maximum(o_, c.y + 0.22), 0.005); d = smax(d, -m.ell(ec, er + 0.0005), 0.002)
    if ears:
        d = smin(d, m.ell((0.345, 0.045, 1.69), (0.030, 0.062, 0.105), (0.15, 0, 0.45)), 0.03)
        d = smax(d, -m.ell((0.372, 0.020, 1.70), (0.018, 0.034, 0.068), (0.15, 0, 0.45)), 0.02)
    nk = 0.165 + 0.04 * male
    d = smin(d, c.cap((0, 0.10, 0.80), (0, 0.06, 1.46), nk * 1.06 * neck, nk * neck), 0.05)
    S, L_, B = (AT(lin(q)[:3]) for q in (skin, lip, browcol)); red = AT(lin("#b8402c")[:3])
    def paint(v):
        x, y, z = np.abs(v[:, 0]), v[:, 1], v[:, 2]; fr = smooth(-0.05, -0.2, y); C = np.tile(S, (len(v), 1))
        g = lambda cx, cz, rx, rz: np.exp(-((x - cx) / rx) ** 2 - ((z - cz) / rz) ** 2) * fr
        def lay(col, k):
            nonlocal C
            k = np.clip(k, 0, 1)[:, None]; C = C * (1 - k) + col * k
        lay(red, 0.16 * g(0.20, 1.61, 0.10, 0.07) + 0.22 * g(0, 1.59, 0.06, 0.05) + 0.12 * g(0, 1.33, 0.1, 0.05) + 0.35 * (y > 0) * smooth(0.33, 0.37, x))
        lay(S * 0.42, 0.55 * g(0.142, 1.80, 0.085, 0.034) + 0.30 * g(0.142, 1.705, 0.08, 0.018) + 0.22 * g(0.21, 1.47, 0.07, 0.10) * male + 0.25 * age * g(0.142, 1.69, 0.09, 0.03))
        lay(S * 0.42, 0.55 * smooth(0.265, 0.32, x) * smooth(1.60, 1.80, z))
        if age:                                   # lines that the years drew
            seg = lambda a, b, c_, d_: np.hypot(x - a - (c_ - a) * (q_ := np.clip(((x - a) * (c_ - a) + (z - b) * (d_ - b)) / ((c_ - a) ** 2 + (d_ - b) ** 2), 0, 1)), z - b - (d_ - b) * q_)
            for a_, w_ in (((0.062, 1.590, 0.108, 1.520), 1.0), ((0.108, 1.520, 0.124, 1.455), 0.9), ((0.118, 1.445, 0.112, 1.375), 0.6), ((0.222, 1.765, 0.275, 1.800), 0.7), ((0.225, 1.752, 0.280, 1.752), 0.7), ((0.220, 1.738, 0.268, 1.705), 0.6), ((0.085, 1.715, 0.125, 1.692), 0.8), ((0.125, 1.692, 0.190, 1.702), 0.8), ((0.030, 1.850, 0.024, 1.900), 0.7 * frown)):
                lay(S * 0.30, 0.75 * min(1, age) * w_ * smooth(0.0125, 0.002, seg(*a_)) * fr)
            for q in range(3): lay(S * 0.34, 0.55 * min(1, age) * smooth(0.009, 0.002, np.abs(z - 1.945 - 0.045 * q - 0.010 * np.sin(v[:, 0] * 26 + q) + 0.3 * x * x)) * smooth(0.20, 0.12, x) * fr)
        if stubble: lay(B * 0.8 + S * 0.15, stubble * np.clip(smooth(1.56, 1.44, z + 0.9 * np.maximum(0, 0.17 - x) * 0.25 - 0.55 * np.maximum(0, x - 0.2)) * smooth(1.10, 1.28, z) + g(0, 1.525, 0.10, 0.018), 0, 1))
        lz = mz + up * (x / 0.09) ** 2; lp = smooth(1.25, 0.85, np.sqrt((x / 0.092) ** 2 + ((z - lz + 0.002) / (0.036 * full * (1 - 0.35 * (x / 0.09) ** 2).clip(0.2))) ** 2)) * fr
        lay(L_ * (0.55 + 0.45 * smooth(0.0, -0.012, z - lz))[:, None], 0.9 * lp); lay(L_ * 0.12, 0.9 * np.exp(-((z - lz + 0.003) / 0.005) ** 2) * smooth(0.105, 0.085, x) * fr)
        bzz = bz + 0.012 - 0.014 * male - 0.030 * frown * smooth(0.15, 0.03, x) + 0.020 * f + 0.20 * np.minimum(x - 0.05, 0.13) * 0.6 - 0.55 * np.maximum(0, x - 0.17)
        th = np.interp(x, [0.03, 0.06, 0.12, 0.18, 0.255], [0.010, 0.020, 0.021, 0.015, 0.003]) * (1.20 + 0.12 * male)
        hatch = AT([mnoise.noise(Vector((a * 60 - b * 45, b * 25, 1))) for a, b in zip(x, z)])
        lay(B, 0.95 * smooth(1.25, 0.55, np.abs(z - bzz) / th + 0.22 * hatch) * smooth(0.030, 0.060, x + 0.02 * hatch) * smooth(0.265, 0.235, x) * fr)
        q = ez(x, z) - zu(x); near_ = smooth(0.098, 0.080, np.abs(x - ec[0])) * (y < -0.2)
        lay(B * 0.06, (0.5 + 0.5 * lash) * smooth(0.014 + 0.005 * f, 0.007, np.abs(q - 0.002)) * near_)
        q = zl(x) - ez(x, z); lay(red * 0.35 + S * 0.15, 0.55 * smooth(0.008, 0.002, np.abs(q - 0.002)) * near_)
        r2 = (x - ec[0]) ** 2 + (y - ec[1]) ** 2 + (z - ec[2]) ** 2
        lay(red * 0.25, 0.9 * smooth(er + 0.005, er + 0.002, np.sqrt(r2)))
        return np.concatenate([C, np.ones((len(v), 1))], 1)
    obs = [c.mesh(d, skinmat(), 1, paint)]
    I = AT(lin(iris)[:3])
    for s in (-1, 1):
        e = ball((0, 0, 0), er - 0.001, painted("eyeball", rough=0.08, coat=1.0, emitk=1.0), seg=96); v = verts(e)
        gx, gz = look[0], look[1]; r_ = np.sqrt((v[:, 0] - gx) ** 2 + (v[:, 2] - gz) ** 2) / 1.0; r_ = np.where(v[:, 1] < 0, r_, 9) * 1.08 * (er if np.abs(v).max() > 0.5 else 1)
        w = AT(lin("#c4b4a6")[:3]); C = np.tile(w, (len(v), 1)); k = smooth(0.045, 0.041, r_)[:, None]; C = C * (1 - k) + (I * (0.45 + 1.2 * smooth(0.016, 0.036, r_) * (v[:, 2] < 0.3 * np.abs(v).max()))[:, None]) * k
        k = smooth(0.038, 0.044, r_) * smooth(0.050, 0.045, r_); C = C * (1 - 0.8 * k[:, None]); k = smooth(0.023, 0.018, r_)[:, None]; C = C * (1 - k) + 0.002 * k; C = C * (1 - 0.72 * smooth(0.10, 0.36, v[:, 2] / np.abs(v).max()))[:, None]
        ca = e.data.color_attributes.new("Col", "FLOAT_COLOR", "POINT"); ca.data.foreach_set("color", np.concatenate([C, (glow_eyes * smooth(0.040, 0.034, r_))[:, None]], 1).astype(np.float32).ravel())
        e.location = (s * ec[0], ec[1], ec[2]); obs.append(e)
        obs.append(ball((s * ec[0] + gx * er - 0.013, ec[1] - er + 0.0005, ec[2] + gz * er + 0.014), (0.0075, 0.004, 0.0075), shine("glint", "#ffffff", 2.5), seg=10))
    return obs

# ---------------------------------------------------------------- the last coat of paint

def finish(img, slug, brush=3.2, keep=0.42, bloom=0.3, contrast=1.08, sat=1.1, vignette=0.35, focus=(0.5, 0.42)):
    x, y = grid(); W = fp.W
    img = np.clip(img, 0, 1).astype(np.float32)
    n = fbm(x * 40, y * 40, 5, 3) * 12.56; amp = 1.6 * W / 1024
    img = img[np.clip((y * W + np.sin(n) * amp).astype(int), 0, W - 1), np.clip((x * W + np.cos(n) * amp).astype(int), 0, W - 1)]
    # Broad strokes away from the face, fine ones on it.
    f = ell(focus[0], focus[1], 0.36, 0.34, soft=0.8)[..., None]
    p = kuwahara(img, brush); q = kuwahara(img, brush * 2.0)
    img = (p * f + q * (1 - f)) * (1 - keep) + img * keep
    b = np.clip(img - 0.62, 0, 1) * 1.6
    img = screen(img, (blur(b, 14) * 0.6 + blur(b, 45) * 0.6) * bloom)
    g = img.mean(-1, keepdims=True); img = g + (img - g) * sat
    img = np.clip((img - 0.45) * contrast + 0.45, 0, 1)
    img = img * (1 + (fbm(x * 90, y * 90, 9, 3)[..., None] - 0.5) * 0.12)
    d = np.hypot(x - 0.5, y - 0.47) / 0.72
    img = img * (1 - vignette * smooth(0.55, 1.05, d))[..., None]
    k = W // 768
    s = np.clip(img, 0, 1).reshape(768, k, 768, k, 3).mean((1, 3))
    fp.W = 1024; s = np.clip(s + (s - _soft(s)) * 0.6, 0, 1); fp.W = W
    os.makedirs(OUT, exist_ok=True)
    im = bpy.data.images.new("out", 768, 768); a = np.ones((768, 768, 4), np.float32); a[..., :3] = s[::-1]
    im.pixels.foreach_set(a.ravel()); im.file_format = "WEBP"; im.filepath_raw = os.path.join(OUT, slug + ".webp"); im.save(quality=88)
    bpy.data.images.remove(im)

def _soft(s): return fp._box(fp._box(s, 1, 0), 1, 1)

def put(img, sub, k=1.0): return over(img, sub, k)

# ---------------------------------------------------------------- the Hollow King

def king():
    stage((0, -13, 1.25), (0, 0, 1.60), 94)
    world(16, 0.55, "#8a90c8")
    blk = mat("blackiron", "#403f4a", "#121117", rough=0.46, metal=0.9, scale=3.5, bump=0.35, edge="#c8d0ec", edgek=0.75, dirt=1.0)
    robe = mat("deadrobe", "#3e2c4c", "#120a18", rough=0.85, scale=3.0, bump=0.35, edge="#9a7cc0", edgek=0.45, dirt=1.0, weave=5)
    thorn = mat("thorniron", "#2e2d36", "#0c0b10", rough=0.55, metal=0.85, scale=4, bump=0.5, edge="#a8b4d8", edgek=0.6, dirt=1.0)
    old = mat("deadgold", "#b89a62", "#4a3820", rough=0.4, metal=1.0, scale=4, bump=0.35, edge="#f0e2b8", dirt=1.0)
    before = set(bpy.context.scene.objects)
    # The helm: a hollow shell with a long face opening. Nobody is inside.
    c = Clay((-0.62, -0.72, 0.98), (0.62, 0.62, 2.62), 0.009)
    zs = [1.02, 1.15, 1.35, 1.6, 1.85, 2.1, 2.3, 2.42, 2.5]
    rx = [0.24, 0.285, 0.345, 0.40, 0.425, 0.40, 0.32, 0.20, 0.03]; ry = [0.30, 0.34, 0.40, 0.45, 0.48, 0.45, 0.36, 0.22, 0.03]
    body = c.shell(zs, rx, ry, keel=0.20); inner = body + 0.05
    ax = np.abs(c.x)
    ex = (ax - 0.185) * math.cos(0.36) + (c.z - 1.79) * math.sin(0.36); ez = -(ax - 0.185) * math.sin(0.36) + (c.z - 1.79) * math.cos(0.36)
    eye = np.maximum((np.sqrt((ex / 0.165) ** 2 + (ez / 0.095) ** 2) - 1) * 0.095, ez - 0.022)
    nose = np.maximum(ax - np.interp(c.z, [1.50, 1.60, 1.85], [0.0, 0.040, 0.075]), 1.50 - c.z)
    slit = np.maximum(ax - np.interp(c.z, [1.0, 1.25, 1.5, 1.72, 1.80], [0.125, 0.085, 0.062, 0.115, 0.13]), c.z - 1.78)
    eye = smax(smin(eye, slit, 0.03), -nose, 0.012)
    gap = eye; front = np.maximum(gap, c.y + 0.02)
    helm = smax(np.maximum(body, -inner), -front, 0.012)
    rim = np.maximum(np.maximum(np.abs(eye - 0.022) - 0.020, body - 0.030), np.maximum(-body - 0.03, c.y + 0.02))
    helm = smin(helm, rim, 0.012)
    # A brow that scowls, and a ridge up the skull.
    brow = np.maximum(np.maximum(np.abs(ez - 0.075) - 0.034, body - 0.085), np.maximum(c.y + 0.05, np.maximum(-body - 0.02, np.abs(ex) - 0.21)))
    helm = smin(helm, brow, 0.03)
    helm = smin(helm, np.maximum(np.maximum(ax - 0.022, body - 0.055), np.maximum(1.52 - c.z, -body - 0.02)), 0.015)
    seam = np.maximum(np.abs(np.abs(c.z - 1.55 - 0.35 * ax) - 0.0) - 0.007, -body - 0.012); helm = np.maximum(helm, -np.where((c.y < 0) & (ax > 0.12), seam, 1.0))
    c.mesh(helm, blk, 1)
    for s in (-1, 1):
        for q in range(5):
            z = 1.24 + q * 0.13; a = 0.86; k = np.interp(z, zs, rx), np.interp(z, zs, ry)
            ball((s * k[0] * math.sin(a), -k[1] * math.cos(a) * 1.0, z), 0.021, old, seg=12)
    # The crown is grown into it: tall iron thorns, some broken.
    for j, z in enumerate((2.02, 2.16)):
        a = np.linspace(0, 2 * pi, 90); k = np.interp(z, zs, rx) + 0.045, np.interp(z, zs, ry) + 0.055
        tube(np.stack([k[0] * np.cos(a), k[1] * np.sin(a) * (1 + 0.10 * (np.sin(a) < 0) * np.exp(-(np.cos(a) / 0.4) ** 2)), z + 0.09 * np.clip(-np.sin(a), 0, 1) ** 6], -1), 0.030, old, 8)
    H = {0: 1.20, 1: 0.78, 2: 1.08, 3: 0.62, 4: 0.92, 5: 0.5, 6: 0.8, 7: 0.5}
    for i in range(16):
        a = -pi / 2 + i * pi / 8; k = min(i, 16 - i); h = H.get(k, 0.6); s = math.copysign(1, math.cos(a)) if k not in (0, 8) else 0
        b = AT((0.44 * math.cos(a), 0.50 * math.sin(a) * (1.1 if k == 0 else 1), 2.08 + (0.10 if k == 0 else 0)))
        lean = 0.42 + 0.10 * k; t = b + AT((lean * math.cos(a) * h, lean * 0.8 * math.sin(a) * h * (0.35 if k == 0 else 1), h))
        broken = i in (13, 6)
        blade(b - AT((0, 0, 0.12)), b + (t - b) * (0.45 if broken else 1), 0.105 if k % 2 == 0 else 0.075, 0.055, thorn, bend=(-0.16 * math.cos(a) * h, 0, 0), face=(math.cos(a), math.sin(a), 0), tipk=0.2 if broken else 0.62, seed=i)
    ball((0, -0.625, 2.18), (0.062, 0.04, 0.085), mat("coldgem", "#6a7ae0", "#2a2a80", rough=0.12, coat=1, scale=4, bump=0.05, emit="#4a60e0", emitk=0.5), seg=20)
    tube([(0.085 * math.cos(a), -0.61, 2.18 + 0.112 * math.sin(a)) for a in np.linspace(0, 2 * pi, 30)], 0.022, old, 8)
    # Light that is nobody.
    o = ball((0, 0.10, 1.62), (0.30, 0.10, 0.56), painted("coldcore", rough=1, emitk=1.0), seg=96); v = verts(o)
    q = AT([mnoise.noise(Vector((a * 7, 0, b * 2.0 + 0.8 * math.sin(a * 9)))) for a, _, b in v]); h = np.exp(-((v[:, 2] - 0.30) / 0.42) ** 2)
    k = np.clip(0.18 + 0.95 * h + 0.55 * q, 0.05, 1.5)[:, None]; cc = AT(lin("#1c4aa0")[:3]) * (1 - np.clip(k, 0, 1)) + AT(lin("#c8ecff")[:3]) * np.clip(k, 0, 1)
    ca = o.data.color_attributes.new("Col", "FLOAT_COLOR", "POINT"); ca.data.foreach_set("color", np.concatenate([cc, k * 1.5], 1).astype(np.float32).ravel())
    light((0, -0.08, 1.72), (0, 0, 0), 14, "#a8dcff", 0.10, "POINT")
    group([o for o in bpy.context.scene.objects if o not in before], (0, 0, 1.05 * -0.16), scale=1.16)
    # Gorget and a torn high collar.
    for k in range(3):
        o = lathe([(0.36 + 0.10 * k, 1.17 - 0.13 * k), (0.345 + 0.10 * k, 1.08 - 0.13 * k), (0.42 + 0.11 * k, 0.94 - 0.13 * k)], blk, 64); o.scale = (1.15, 1.0, 1)
        q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.035
        e = 0.36 + 0.10 * k; tube([(e * 1.15 * math.cos(a), e * math.sin(a), 1.17 - 0.13 * k) for a in np.linspace(0, 2 * pi, 60)], 0.018, old, 8)
    r = np.random.default_rng(3)
    for i in range(26):                        # collar of ragged black plumes behind the helm
        a = -0.22 + (pi + 0.44) * i / 25; L = 1.0 + 0.42 * math.sin(3 * i) * 0.4 + 0.30 * abs(math.cos(a)); b = AT((0.62 * math.cos(a), 0.30 + 0.2 * math.sin(a), 0.98))
        blade(b, b + AT((0.72 * math.cos(a) * L, 0.35, (0.55 + 0.30 * math.sin(a)) * L)), 0.13, 0.03, robe, bend=(0, 0, 0.18), n=14, notch=0.35, seed=i, tipk=0.6)
    # Shoulders: iron over iron, with thorns.
    for s in (-1, 1):
        pauldron(s, (s * 0.98, 0.0, 0.70), blk, old, r=(0.74, 0.66, 0.60), n=4, tilt=0.42, step=(0.10, -0.20), tw=0.024, point=0.24, ridge=0.10, span=2.3)
        for i, (x, z, L, a) in enumerate(((0.92, 1.22, 0.80, 0.30), (1.22, 1.13, 0.98, 0.62), (1.50, 0.92, 0.70, 0.98))):
            b = AT((s * x, -0.04, z)); blade(b, b + AT((s * math.sin(a) * L, 0, math.cos(a) * L)), 0.105, 0.075, thorn, bend=(-s * 0.13, 0, 0.05), tipk=0.55, seed=i)
            ball(b, (0.15, 0.13, 0.09), old, rot=(0, s * a, 0), seg=20)
    # Breastplate: ribs of iron, and the same light behind them.
    c = Clay((-1.0, -0.85, -1.1), (1.0, 0.5, 1.02), 0.012)
    zs2 = [-1.1, -0.6, 0.0, 0.5, 0.85, 1.0]; b1 = c.shell(zs2, [0.62, 0.60, 0.80, 0.92, 0.72, 0.5], [0.42, 0.42, 0.56, 0.60, 0.48, 0.36], keel=0.14)
    ax = np.abs(c.x); ribs = 1.0
    for q in range(5):
        zc = 0.55 - q * 0.20; ribs = np.minimum(ribs, np.maximum(np.abs(c.z - zc + 0.34 * (ax - 0.05) ** 1.0 * 0.6) - 0.052 * np.clip(1.15 - ax / (0.62 - 0.05 * q), 0.05, 1), np.maximum(0.055 - ax, ax - (0.56 - 0.05 * q))))
    ribs = np.where(c.y < 0, ribs, 1.0)
    c.mesh(smax(np.maximum(b1, -(b1 + 0.06)), -ribs, 0.015), blk, 1)
    ball((0, -0.12, 0.0), (0.42, 0.10, 0.62), shine("coldrib", "#5c9adf", 0.9), seg=24)
    tube([(0.0, -0.70, z) for z in np.linspace(-1.0, 0.62, 12)], 0.03, old, 8)
    # Chain and the seal of a dead house.
    P = spline([(-0.78, -0.42, 0.92), (-0.42, -0.70, 0.52), (0, -0.80, 0.34), (0.42, -0.70, 0.52), (0.78, -0.42, 0.92)], 23)
    for i in range(22):
        m_ = (P[i] + P[i + 1]) / 2; d = P[i + 1] - P[i]; a = math.atan2(d[2], d[0])
        o = tube([(0.066 * math.cos(q), 0, 0.036 * math.sin(q)) for q in np.linspace(0, 2 * pi, 18)], 0.014, old, 6); o.location = m_; o.rotation_euler = ((i % 2) * pi / 2 * 0.8, -a, 0)
    # Robes: a long tattered mantle, thrown open.
    cloak(robe, top=(0.60, 0.46, 1.02), shoulders=(1.42, 0.72, 0.52), bottom=(2.2, 1.3, -2.4), seed=5, fold=0.16, gap=0.62, tatter=0.75, y=0.22, at=0.22)
    # Two iron hands on the pommel of a sword that stands before him.
    for s, z in ((1, -0.22), (-1, -0.50)):
        gauntlet(blk, old, (0, -1.35, z), (0, -0.1, 1), (s * 1.5, -0.55, z - 0.12), side=s, scale=1.12)
        sleeve(robe, None, [(s * 1.30, 0.0, 0.62), (s * 1.55, -0.45, -0.42), (s * 0.62, -1.18, z - 0.02)], [0.40, 0.36, 0.34, 0.40], seed=s + 4, fold=0.2, droop=0.75, ragged=0.35)
    tube([(0, -1.35, z) for z in np.linspace(-1.4, 0.1, 8)], 0.075, old, 14)
    ball((0, -1.35, 0.12), (0.17, 0.15, 0.17), blk, seg=30); ball((0, -1.50, 0.12), (0.08, 0.05, 0.08), mat("coldgem", "#6a7ae0", "#2a2a80", rough=0.12, coat=1, scale=4, bump=0.05, emit="#4a60e0", emitk=0.5), seg=18)
    for q in range(6):
        a = q * pi / 3; blade((0.1 * math.cos(a), -1.35, 0.12 + 0.1 * math.sin(a)), (0.29 * math.cos(a), -1.35, 0.12 + 0.29 * math.sin(a)), 0.06, 0.05, old)
    light((-4.5, -6.5, 4.5), (0, 0, 1), 1050, "#d6d4e2", 3.0); light((4, -7, 1.5), (0, 0, 0.6), 200, "#8a80c8", 5.0)
    light((3.6, 3.6, 3.4), (0, 0, 1), 1900, "#8cc0ff", 3.5); light((-3.6, 3.6, 3.2), (0, 0, 1), 1700, "#b48cff", 3.5)
    light((0, 3.2, 5.5), (0, 0, 1.5), 700, "#d8ecff", 3.5); light((2.5, -5, -2), (0, 0, 0.5), 160, "#7a50c0", 2.5)
    sub = shoot(0.86, ink=0.6, inkcol="#04030a")
    x, y = grid()
    fx, fy = project((0, -0.4, 1.86))
    img = backdrop(16, [(0.45, 0.55, 0.5, 0.55), (0.8, 0.25, 0.25, 0.3)], soft=14, dim=0.34, grade="#a8a0d8")
    img = np.clip(img * 0.75 + tint(np.full_like(x, 0.10), "#5a4a90"), 0, 1)
    # A dead sun stands behind the crown.
    d = np.hypot(x - 0.5, y - 0.36); n = fbm(x * 6, y * 6, 21)
    disc = smooth(0.352, 0.338, d); ringk = np.exp(-(np.maximum(d - 0.345, 0) / 0.075)) * (d > 0.34)
    img = mix(img, tint(0.60 + 0.42 * n, "#cfcada") * (1 - 0.35 * smooth(0.4, 0.7, y))[..., None], disc)
    img = screen(img, tint(ringk * 0.7, "#a8b0f0") + glow(0.5, 0.36, 0.72, "#54469c", 0.48) + rays(0.5, 0.36, "#b0b8ff", 0.45, 30, 4, near=0.5, reach=0.8))
    img = mix(img, "#4a4878", haze(None, 0.75, 2.2, 63, lo=0.42, hi=0.72, stretch=3.5) * smooth(0.10, 0.55, y) * disc)
    # Spires of the empty hall.
    r = np.random.default_rng(8)
    for q, (tone_, dy) in enumerate((("#262446", 0.12), ("#121022", 0.24))):
        m_ = np.zeros_like(x)
        for i in range(13):
            cx = (i + 0.5) / 13 + r.uniform(-0.03, 0.03); top_ = 0.30 + dy + 0.42 * (1 - abs(cx - 0.5) * 2) + r.uniform(-0.1, 0.1); w = r.uniform(0.014, 0.034)
            m_ = np.maximum(m_, smooth(0.003, -0.003, np.abs(x - cx) - np.minimum(w, (y - top_) * 0.18)) * (y > top_))
        img = mix(img, tone_, m_ * 0.85)
        img = mix(img, "#6a70b0", haze(None, 0.45, 2.5, 30 + q, stretch=3) * smooth(0.35, 0.8, y))
    img = put(img, sub)
    for q, (n_, sz, sd) in enumerate(((150, (3, 9), 5), (40, (8, 20), 6))):           # ash, black against the dead sun
        img = over(img, leaves(n_, (0.02, 0.0, 0.98, 0.62), ["#14121e", "#262238", "#0c0a12"], sz, sd, soft=1.0 + q) * (1 - ell(fx, fy, 0.10, 0.12, 0.2))[..., None] * 0.9)
    # The light leaks out of him and rises.
    img = screen(img, glow(fx, fy, 0.15, "#78b8ff", 0.30) + glow(fx, fy, 0.36, "#4a70e0", 0.20))
    for s in (-1, 1):
        ex_, ey_ = project((s * 0.215, -0.5, 1.93))
        img = screen(img, glow(ex_, ey_, 0.028, "#f0fbff", 0.7))
        for i in range(4):
            t = np.linspace(0, 1, 80); img = screen(img, wisp(ex_ + s * (0.02 * i + 0.14 * t ** 1.2) + 0.016 * np.sin(t * 8 + i * 2 + s), ey_ - t * (0.16 + 0.05 * i), 0.0075 * (1 - t) + 0.001, "#a8dcff", 0.42 * (1 - t) ** 1.2))
    cx, cy = project((0, -0.6, 0.0)); img = screen(img, glow(cx, cy, 0.14, "#5a90f0", 0.28))
    img = mix(img, "#3a3468", haze(None, 0.6, 2.6, 41, stretch=3) * smooth(0.72, 1.0, y))
    ash = sparks(150, (0, 0, 1, 1), "#c8c8e8", (1.2, 5), 0.8, 4, 1.2, glowk=0.2); img = screen(img, ash)
    img = screen(img, sparks(40, (0.2, 0.1, 0.8, 0.9), "#a8dcff", (1.5, 4), 0.9, 14, 2.0))
    finish(img, "king", sat=1.0, contrast=1.18, vignette=0.52)

# ---------------------------------------------------------------- the heroes

def turned(fn, z=0.0, at=(0, 0, 0), x=0.0): return group(new_objects(fn), at, (x, 0, z))

def lit_blade(img, a, b, w, seed=1, n=12, stops=FIRE, k=0.8, h=1.0):
    """Fire that runs along a line from a to b (canvas points)."""
    for i in range(n):
        t = (i + 0.3) / n; px = a[0] + (b[0] - a[0]) * t; py = a[1] + (b[1] - a[1]) * t
        img = screen(img, flames(px, py + 0.03, w * (1.1 - 0.4 * t), h * (0.13 + 0.05 * math.sin(i * 2.3)), seed + i, tongues=2, detail=2.0, stops=stops) * k)
    return img

def hero_suns():
    stage((0, -13, 1.35), (0, 0, 1.45), 118)
    world(0, 0.7)
    red = mat("sunred", "#bc2018", "#861210", rough=0.30, metal=0.7, scale=4, bump=0.15, edge="#ffa060", edgek=0.6, dirt=1.0, coat=0.3)
    cape = mat("suncape", "#b01c12", "#4a0608", rough=0.8, scale=3, bump=0.25, edge="#ff7a40", edgek=0.35, dirt=1.0)
    dark = mat("sunmail", "#4a3430", "#1c1210", rough=0.5, metal=0.7, scale=16, bump=0.8, edge="#c09070")
    hot = mat("hotsteel", "#ffd9a0", "#e08a40", rough=0.22, metal=1.0, scale=5, bump=0.1, edge="#fff4d0", emit="#ff7a18", emitk=0.7)
    ruby = mat("ruby", "#ff3a1a", "#a00808", rough=0.1, coat=1, emit="#ff2a08", emitk=1.0)
    def face():
        f = head(male=0.12, skin="#9c6240", lip="#8a3a30", iris="#c87818", browcol="#1a0c08", smile=0.40, frown=0.95, lash=0.9, wide=1.0, neck=1.2)
        dk = hairmat("suntress", "#1c0c08", "#c03c10"); scalp(mat("sunscalp", "#1c0c08", "#0c0504", rough=0.7, scale=20, bump=0.4), 2.09)
        g = grow(f[0], lambda x, y, z: hairline(x, y, z, 2.09), lambda p, t: (p[0] * 1.2, 1.0, 0.75 - 0.9 * t), 230, 0.62, seed=3, lift=0.35, drop=0.7, curl=0.35)
        strands(g, dk, n=12, spread=0.045, rad=0.0085, seed=4, wave=0.03)
        tube(spline([(0.345 * math.cos(a), 0.05 + 0.425 * math.sin(a), 2.03 + 0.05 * max(0, -math.sin(a)) ** 3) for a in np.linspace(pi, 2 * pi, 12)], 50), 0.024, gold(), 10)
        gem_star(8, 0.115, 0.055, 0.035, gold(), at=(0, -0.40, 2.10)); ball((0, -0.435, 2.10), 0.030, ruby, seg=14)
    placed(face, (0, 0.05, 1.12), (0, 0.03, -0.10), 1.24, (0, 0, -0.07))
    def body():
        cuirass(red, gold(), lambda x, z: sun2(x, z, (0, 0.40), 0.36), gold())
        collar(red, gold(), 2)
        for s in (-1, 1): pauldron(s, (s * 0.96, 0, 0.70), red, gold(), r=(0.62, 0.60, 0.54), n=4, tilt=0.45, point=0.20, ridge=0.08, span=2.2)
        cloak(cape, top=(0.55, 0.40, 1.02), shoulders=(1.20, 0.60, 0.78), bottom=(2.3, 1.2, -2.4), seed=3, fold=0.14, gap=1.05, y=0.30)
        for s in (-1, 1): ball((s * 0.66, -0.42, 0.90), (0.13, 0.07, 0.13), gold(), seg=24); ball((s * 0.66, -0.48, 0.90), 0.05, ruby, seg=16)
        arm(dark, gold(), (-1.10, 0, 0.55), (-1.34, -0.30, -0.42), (-0.86, -1.0, -0.62))
        arm(dark, gold(), (1.10, 0, 0.55), (1.50, -0.40, -0.40), (1.12, -1.10, 0.10))
    turned(body, 0.14)
    H = AT((0.98, -1.22, 0.22)); rot = (0.10, 0.20, 0); up = AT(Euler(rot).to_matrix() @ Vector((0, 0, 1)))
    group(new_objects(lambda: longsword(hot, gold(), L=2.55, w=0.135, gem=ruby)), H, rot); gauntlet(red, gold(), H, up, (1.55, -0.55, -0.30), side=1, scale=0.95)
    light((-4.5, -6.0, 4.6), (0, 0, 1.4), 820, "#ffe4c0", 3.2); light((3.2, 7.0, 3.6), (0, 0, 1), 2100, "#ff8a30", 3.0); light((-3.2, 7.4, 3.4), (0, 0, 1), 1900, "#ffb050", 3.0)
    light((1.3, -1.9, 1.8), (0, 0, 1.6), 38, "#ff8a30", 0.4, "POINT")
    sub = shoot(1.0, ink=0.5, inkcol="#1a0604")
    img = backdrop(0, [(0.5, 0.55, 0.36, 0.62), (0.72, 0.28, 0.2, 0.32)], soft=9, dim=0.82, sat=1.15)
    img = screen(img, glow(0.5, 0.34, 0.6, "#ff9a30", 0.55) + rays(0.5, 0.30, "#ffc868", 0.45, 24, 4, near=0.1))
    img = screen(img, flames(0.08, 1.02, 0.45, 0.60, 3) * 0.75 + flames(0.93, 1.02, 0.45, 0.55, 8) * 0.75)
    img = put(img, sub)
    a = project(H + up * 0.45); b = project(H + up * 2.75)
    img = lit_blade(img, a, b, 0.15, 20, 12, k=0.8, h=1.5); img = screen(img, glow((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, 0.30, "#ff8020", 0.30))
    img = screen(img, sparks(90, (0, 0, 1, 1), "#ffc060", (1.5, 6), 1.0, 3, 2.0))
    finish(img, "hero_suns", focus=(0.5, 0.36))

def hero_tides():
    stage((0, -13, 1.35), (0, 0, 1.45), 118)
    world(14, 0.75)
    blue = mat("seasteel", "#2f6cb0", "#12305e", rough=0.30, metal=0.75, scale=4, bump=0.15, edge="#c0ecff", edgek=0.7, dirt=1.0, coat=0.3)
    sil = mat("seasilver", "#cfe0ea", "#6a8498", rough=0.26, metal=1.0, scale=5, bump=0.15, edge="#ffffff", dirt=0.9)
    cape = mat("seacape", "#1c3f78", "#0a1834", rough=0.8, scale=3, bump=0.25, edge="#6ab0e8", edgek=0.35, dirt=1.0)
    ice = mat("ice", "#c8f2ff", "#4aa8e0", rough=0.12, scale=3, bump=0.3, edge="#ffffff", edgek=0.9, dirt=0.3, emit="#4ac0ff", emitk=0.8, coat=0.8)
    pearl = mat("pearl", "#e8fbff", "#9ad8f0", rough=0.1, coat=1, bump=0, emit="#7ad8ff", emitk=0.6)
    def face():
        f = head(male=1.0, age=0.9, skin="#d8b09a", lip="#a0685c", iris="#3a9ad0", browcol="#b8c4cc", smile=0.0, frown=0.75, lash=0.4)
        w = hairmat("seahair", "#7c94a8", "#e8f6ff"); scalp(mat("seascalp", "#8a9aa8", "#4a5a6a", rough=0.7, scale=20, bump=0.4), 2.10)
        g = grow(f[0], lambda x, y, z: hairline(x, y, z, 2.10), lambda p, t: (p[0] * 2.4 + 0.12, 0.9 - 1.0 * t, 0.35 - 1.3 * t), 260, 1.05, seed=3, lift=0.22, drop=1.3)
        strands(g, w, n=12, spread=0.05, rad=0.0085, seed=4, wave=0.035); beard(f[0], w, 0.62, 190, seed=5, wave=0.035)
    placed(face, (0, 0.05, 1.12), (0, 0, 0.14), 1.2)
    def body():
        cuirass(blue, sil, None, scales=0.17, chest=0.96)
        gem_star(6, 0.22, 0.10, 0.07, sil, at=(0, -0.70, 0.40)); ball((0, -0.76, 0.40), (0.085, 0.05, 0.085), pearl, seg=20)
        for s in (-1, 1): pauldron(s, (s * 1.0, 0, 0.68), blue, sil, r=(0.64, 0.60, 0.54), n=4, tilt=0.45, point=0.10, ridge=0.12, span=2.2)
        cloak(cape, top=(0.55, 0.40, 1.02), shoulders=(1.20, 0.60, 0.80), bottom=(2.3, 1.2, -2.4), seed=7, fold=0.14, gap=1.05, y=0.30)
        furband([(-0.92, -0.30, 0.90), (-0.98, 0.15, 1.12), (-0.55, 0.45, 1.25), (0, 0.55, 1.28), (0.55, 0.45, 1.25), (0.98, 0.15, 1.12), (0.92, -0.30, 0.90)], hairmat("whitefur", "#8aa4b8", "#f4fcff"), 620, 0.34, seed=2, width=0.16)
        arm(blue, sil, (-1.10, 0, 0.55), (-1.52, -0.40, -0.30), (-1.16, -1.10, 0.10)); arm(blue, sil, (1.10, 0, 0.55), (1.36, -0.30, -0.42), (0.86, -1.0, -0.62))
    turned(body, -0.14)
    H = AT((-1.12, -1.24, 0.10)); up = AT((-0.04, -0.02, 1.0)); up /= np.linalg.norm(up)
    tube([H + up * t for t in np.linspace(-2.0, 2.02, 20)], 0.052, sil, 14); T = H + up * 2.0
    for t in (0.36, 1.94): ball(H + up * t, (0.09, 0.09, 0.07), sil, seg=18)
    for s in (-1, 1): tube(spline([T, T + (s * 0.20, 0, 0.06), T + (s * 0.30, 0, 0.26), T + (s * 0.27, 0, 0.40)], 18), [0.06, 0.055, 0.045], sil, 12); blade(T + (s * 0.28, 0, 0.34), T + (s * 0.23, 0, 1.00), 0.085, 0.055, ice, tipk=0.6)
    blade(T, T + up * 1.22, 0.10, 0.06, ice, tipk=0.6); ball(T + (0, -0.06, 0.02), 0.085, pearl, seg=18)
    gauntlet(blue, sil, H, up, (-1.6, -0.5, -0.30), side=-1, scale=0.95)
    light((-4.5, -6.0, 4.6), (0, 0, 1.4), 780, "#eef4ff", 3.2); light((3.2, 7.0, 3.6), (0, 0, 1), 2400, "#50b8ff", 3.0); light((-3.2, 7.4, 3.4), (0, 0, 1), 2100, "#90dcff", 3.0)
    light(T + (0.1, -0.7, 0.5), (0, 0, 1.6), 30, "#60d0ff", 0.4, "POINT")
    sub = shoot(1.05, ink=0.5, inkcol="#040c1c")
    img = backdrop(14, [(0.42, 0.45, 0.30, 0.30)], soft=6, dim=0.85, sat=1.1)
    img = screen(img, glow(0.5, 0.30, 0.45, "#5aa8e0", 0.45) + tint(haze(None, 0.4, 3, 5), "#6ab0e0") * 0.6)
    # The sea stands up behind him.
    x, y = grid()
    for q, (cx, h, w, tone_, k) in enumerate(((0.92, 0.44, 0.40, "#1a5a9a", 0.8), (0.04, 0.60, 0.34, "#0f3f7a", 0.85))):
        e = h + 0.9 * np.abs(x - cx) ** 1.35 + 0.035 * (fbm(x * 9, y * 3, 60 + q) - 0.5) * 2; m_ = smooth(e - 0.004, e + 0.02, y)
        streak = fbm(x * 5 + 8 * (y - e), (y - e) * 26 + x * 6, 70 + q, 4); img = mix(img, tint(0.6 + 0.9 * streak, tone_), m_ * k)
        img = screen(img, tint(np.exp(-((y - e - 0.012) / 0.020) ** 2) * (0.35 + 0.9 * fbm(x * 40, y * 40, 80 + q, 3)), "#e8faff") + tint(np.exp(-((y - e - 0.07) / 0.05) ** 2) * smooth(0.5, 0.75, fbm(x * 30, y * 14, 90 + q)) * 0.6, "#c0ecff"))
    img = put(img, sub)
    a = project(T + up * 0.6); img = screen(img, glow(a[0], a[1], 0.18, "#50c0ff", 0.55) + glow(a[0], a[1], 0.07, "#d0f4ff", 0.35))
    img = screen(img, sparks(120, (0, 0, 1, 1), "#e8f8ff", (1.5, 6), 0.9, 3, 0.6) + sparks(70, (0, 0.4, 1, 1), "#b8ecff", (1.5, 5), 0.8, 9, 2.0))
    finish(img, "hero_tides", focus=(0.5, 0.36))

def hero_leaves():
    stage((0, -13, 1.35), (0, 0, 1.55), 112)
    world(26, 0.8)
    cl = mat("wood_cloth", "#3f6a2c", "#16300f", rough=0.85, scale=3, bump=0.3, edge="#a8d070", edgek=0.35, dirt=1.0, weave=6)
    lea = mat("wood_leather", "#7a4e2a", "#35200f", rough=0.55, scale=5, bump=0.35, edge="#d8a868", dirt=1.0)
    brz = mat("wood_bronze", "#c89a48", "#6a4a1c", rough=0.36, metal=1.0, scale=5, bump=0.2, edge="#ffe8a0", dirt=0.9)
    bone = mat("antler", "#d8c4a0", "#7a5c3c", rough=0.7, scale=4, bump=0.5, edge="#fff4d8", dirt=1.0)
    bark = mat("bowwood", "#8a5a2e", "#3a2210", rough=0.6, scale=4, bump=0.5, stretch=(4, 4, 0.6), edge="#e8b870")
    lf = painted("leaf", rough=0.55)
    def face():
        f = head(male=0.05, skin="#e8bc9c", lip="#b05c4c", iris="#4a9a3a", browcol="#6a2c10", smile=0.35, frown=0.35, lash=0.9, wide=1.05)
        w = hairmat("foxhair", "#6a2408", "#e8803a"); scalp(mat("foxscalp", "#6a2408", "#3a1204", rough=0.7, scale=20, bump=0.4), 2.08)
        g = []; r = np.random.default_rng(6)
        for i in range(64):
            q = math.copysign(1, i % 2 - 0.5); a = r.uniform(0, 1); g.append([(q * (0.02 + 0.05 * a), -0.30 - 0.02 * a, 2.10 + 0.02 * a), (q * (0.20 + 0.06 * a), -0.34 + 0.03 * a, 1.99 + 0.05 * a), (q * (0.275 + 0.05 * a), -0.32 + 0.05 * a, 1.72), (q * (0.255 + 0.06 * a), -0.40, 1.42), (q * (0.30 + 0.10 * a), -0.60 - 0.05 * a, 1.08), (q * (0.26 + 0.16 * a) + r.uniform(-0.05, 0.05), -0.70, r.uniform(0.25, 0.95))])
        strands(g, w, n=12, spread=0.045, rad=0.0085, seed=4, wave=0.05, tipk=0.9)
        hood(cl, brz, open_=(0.345, 0.50), z=1.77, peak=0.35, hem=1.06, width=0.49, seed=4)
        for s in (-1, 1): antler(bone, s, (s * 0.30, -0.10, 2.22), 0.88, seed=s + 2); ball((s * 0.30, -0.12, 2.23), (0.085, 0.085, 0.06), brz, rot=(0, s * 0.5, 0), seg=18)
        tube(spline([(-0.42, -0.10, 2.10), (-0.28, -0.40, 2.22), (0, -0.50, 2.26), (0.28, -0.40, 2.22), (0.42, -0.10, 2.10)], 30), 0.022, brz, 10); gem_star(2, 0.12, 0.05, 0.04, mat("leafgem", "#8aff5a", "#2a9a1a", rough=0.1, coat=1, emit="#6aff30", emitk=0.6), at=(0, -0.53, 2.24))
    placed(face, (0, 0.05, 1.12), (0, 0, -0.16), 1.14)
    def body():
        cuirass(lea, brz, None, chest=0.86, waist=0.56, line=0.045)
        P = cloak(cl, top=(0.44, 0.36, 1.08), shoulders=(1.18, 0.62, 0.62), bottom=(1.9, 1.1, -2.4), seed=3, fold=0.13, gap=0.55, y=0.10, trim=brz)
        shingles(P, lf, ["#5a8a2c", "#3f7024", "#86a838", "#2f5a1e", "#a8a040"], range(6, 42, 5), 38, L=0.34, w=0.095, seed=2)
        ball((0, -0.52, 0.86), (0.11, 0.06, 0.11), brz, seg=24); gem_star(2, 0.16, 0.06, 0.05, brz, at=(0, -0.58, 0.86))
        tube(spline([(-0.80, -0.40, 0.80), (-0.1, -0.76, 0.25), (0.62, -0.50, -0.62)], 24), 0.05, lea, 8)
        arm(lea, brz, (1.08, 0, 0.50), (1.46, -0.42, -0.36), (1.10, -1.10, 0.0), r=(0.20, 0.17, 0.12)); arm(lea, brz, (-1.05, 0, 0.5), (-1.3, -0.3, -0.45), (-0.8, -1.0, -0.62), r=(0.20, 0.17, 0.12))
    turned(body, 0.12)
    H = AT((1.10, -1.22, 0.02)); up = AT((0.06, 0, 1.0)); up /= np.linalg.norm(up); sd = AT((1.0, 0, -0.06))
    B = spline([H + up * z + sd * x for x, z in ((-0.50, -2.35), (-0.06, -1.85), (0.22, -1.1), (0.10, -0.4), (0, 0), (0.10, 0.4), (0.22, 1.1), (-0.06, 1.85), (-0.42, 2.25), (-0.36, 2.48))], 80)
    tube(B, [0.02, 0.045, 0.062, 0.07, 0.075, 0.07, 0.062, 0.045, 0.02], bark, 14, wob=0.5, seed=3)
    for i in (12, 18, 30, 50, 62, 68): tube([B[i], B[i + 1]], 0.082 if 20 < i < 60 else 0.062, brz, 14)
    tube([B[3], B[75]], 0.007, shine("string", "#d8ffb0", 1.2), 6)
    gauntlet(lea, brz, H, up, (1.6, -0.45, -0.40), side=1, scale=0.85, grip=0.17)
    light((-4.5, -6.5, 4.0), (0, 0, 1.4), 900, "#fff4d0", 3.2); light((4, 5.0, 4.2), (0, 0, 1), 1900, "#c8f070", 3.0); light((-4, 5.4, 4.0), (0, 0, 1), 1500, "#e8ff9a", 3.0)
    light((0.3, -3.0, 1.3), (0, 0, 1.75), 40, "#ffe8c0", 0.5, "POINT")
    sub = shoot(1.05, ink=0.5, inkcol="#081004")
    img = backdrop(20, [(0.45, 0.60, 0.42, 0.40)], soft=8, dim=0.85, sat=1.05)
    img = screen(img, glow(0.5, 0.28, 0.5, "#c8e870", 0.45) + rays(0.42, -0.15, "#f0ffb0", 0.6, 26, 5, 0.3, 2.6, 1.3))
    img = put(img, sub)
    img = over(img, leaves(30, (0, 0, 1, 1), ["#8ac040", "#c8d050", "#4a8a2a", "#e0b040"], (9, 22), 5, soft=1.5) * (1 - ell(0.49, 0.45, 0.14, 0.24, 0.1))[..., None])
    img = screen(img, sparks(70, (0, 0, 1, 1), "#e8ffa0", (1.5, 6), 0.9, 3))
    finish(img, "hero_leaves", focus=(0.5, 0.38))

def hero_stars():
    stage((0, -13, 1.35), (0, 0, 1.45), 118)
    world(35, 0.8)
    wh = mat("starplate", "#f4eee0", "#b8ac98", rough=0.28, metal=0.45, scale=4, bump=0.10, edge="#ffffff", edgek=0.7, dirt=1.0, coat=0.4)
    cape = mat("starcape", "#2c3f86", "#101838", rough=0.8, scale=3, bump=0.25, edge="#8aa8f0", edgek=0.35, dirt=1.0)
    core = mat("starcore", "#fff0b8", "#ffd060", rough=0.15, coat=1, emit="#ffd878", emitk=0.7); mail = mat("starmail", "#8a8478", "#3a362e", rough=0.4, metal=0.9, scale=16, bump=0.8, edge="#fff0d0")
    def face():
        f = head(male=1.0, skin="#7a4a30", lip="#6a3428", iris="#4a2c14", browcol="#0e0806", smile=0.2, frown=0.4, lash=0.5, stubble=0.5)
        w = hairmat("starhair", "#0c0806", "#2c2018"); scalp(mat("starscalp", "#120c08", "#060403", rough=0.8, scale=26, bump=0.7), 2.08, thick=0.028)
        g = grow(f[0], lambda x, y, z: hairline(x, y, z, 2.08), lambda p, t: (p[0] * 0.8, 0.7, 0.6), 420, 0.13, seed=3, lift=0.7, drop=0.0, curl=0.9)
        strands(g, w, n=10, spread=0.04, rad=0.008, seed=4, wave=0.02); beard(f[0], w, 0.10, 260, seed=5, wave=0.02, drop=0.2)
    placed(face, (0, 0.05, 1.12), (0, 0, -0.10), 1.2)
    # A ring of stars behind his head.
    def halo():
        tube([(0.86 * math.cos(a), 0, 0.86 * math.sin(a)) for a in np.linspace(0, 2 * pi, 100)], 0.022, gold(), 8)
        for i in range(12): a = i * pi / 6 + pi / 2; gem_star(4, 0.17 if i % 3 else 0.27, 0.05, 0.045, gold(), at=(0.86 * math.cos(a), -0.02, 0.86 * math.sin(a)))
    group(new_objects(halo), (0, 0.75, 1.95))
    def body():
        cuirass(wh, gold(), lambda x, z: star2(x, z, (0, 0.44), 0.36, 0.22), gold())
        collar(wh, gold(), 2)
        for s in (-1, 1): pauldron(s, (s * 0.98, 0, 0.70), wh, gold(), r=(0.64, 0.60, 0.56), n=4, tilt=0.42, point=0.26, ridge=0.10, span=2.2)
        cloak(cape, top=(0.55, 0.40, 1.02), shoulders=(1.24, 0.60, 0.80), bottom=(2.3, 1.2, -2.4), seed=9, fold=0.14, gap=1.05, y=0.30)
        arm(mail, gold(), (-1.10, 0, 0.55), (-1.46, -0.40, -0.36), (-1.04, -1.05, -0.30))
    turned(body, 0.16)
    H = AT((-1.0, -1.22, -0.28)); up = AT((-0.16, -0.05, 1.0)); up /= np.linalg.norm(up)
    group(new_objects(lambda: longsword(steel(), gold(), L=2.5, w=0.12, gem=core)), H, (0.05, -0.16, 0)); gauntlet(wh, gold(), H, up, (-1.55, -0.5, -0.45), side=-1, scale=0.95)
    group(new_objects(lambda: shield(mat("starshield", "#2f52b0", "#162458", rough=0.35, metal=0.4, scale=2.5, bump=0.25, edge="#a0c0ff", dirt=0.9), gold(), core)), (0.98, -1.25, -0.10), (-0.04, 0.10, -0.22), 0.80)
    light((-4.5, -6.0, 4.6), (0, 0, 1.4), 820, "#fff6e4", 3.2); light((3.2, 7.0, 3.6), (0, 0, 1), 2400, "#ffd070", 3.0); light((-3.2, 7.4, 3.4), (0, 0, 1), 2100, "#ffe8b0", 3.0)
    light((0.98, -2.2, 0.1), (0, 0, 0), 12, "#ffe090", 0.2, "POINT")
    sub = shoot(0.95, ink=0.5, inkcol="#120c10")
    img = backdrop(31, [(0.62, 0.45, 0.32, 0.45)], soft=6, dim=0.66, grade="#a8a4b8")
    img = screen(img, glow(0.5, 0.28, 0.42, "#ffe6a0", 0.55) + rays(0.5, 0.26, "#fff0c0", 0.6, 24, 6))
    img = put(img, sub)
    a = project((0.98, -1.6, -0.14)); img = screen(img, glow(a[0], a[1], 0.09, "#ffe090", 0.35))
    img = screen(img, sparks(70, (0, 0, 1, 1), "#ffe9a0", (1.5, 5), 0.9, 4))
    finish(img, "hero_stars", focus=(0.5, 0.36))

# ---------------------------------------------------------------- the foes

def corvane():
    stage((0, -13, 1.45), (0, 0, 1.55), 116)
    world(36, 0.85, "#c0ccec")
    wh = mat("abbesswhite", "#f2f2f6", "#b4b8c8", rough=0.75, scale=3, bump=0.2, edge="#ffffff", edgek=0.4, dirt=1.0)
    gr = mat("abbessgrey", "#8890a8", "#3c4258", rough=0.8, scale=3, bump=0.25, edge="#d8e0f4", edgek=0.4, dirt=1.0)
    sil = mat("abbesssilver", "#eef3fa", "#aab4c6", rough=0.36, metal=0.75, scale=5, bump=0.12, edge="#ffffff", dirt=0.9)
    veil = mat("abbessveil", "#eef0fa", "#c4cadc", rough=0.8, scale=5, bump=0.12, dirt=0.4); veil.node_tree.nodes["Principled BSDF"].inputs["Alpha"].default_value = 0.80
    gem = mat("abbessgem", "#a8d0ff", "#4a70c0", rough=0.08, coat=1, emit="#80b8ff", emitk=0.8)
    def face():
        head(male=0.0, skin="#dcc4bc", lip="#8c4650", iris="#506078", browcol="#4a4048", smile=-0.35, frown=0.2, lash=1.0, ears=False)
        hood(wh, sil, open_=(0.30, 0.46), z=1.74, peak=0.05, width=0.44, hem=1.0, seed=6, wrinkle=0.02, tw=0.014)
        A = np.linspace(-1.42, 1.42, 150); R = []
        for t in np.linspace(0, 1, 40):
            f = folds(A * 1.4, 4, 0.9) * 0.022 * (0.3 + t); hem = 0.035 * np.abs(np.sin(A * 7)) * t ** 6
            R.append(np.stack([(0.37 + 0.05 * t + f) * np.sin(A), 0.02 - (0.48 + 0.075 * t + f) * np.cos(A), 2.12 - 0.545 * t - hem + 0.05 * np.cos(A)], -1))
        sheet(R, veil, 0.008); tube(R[-1], 0.011, sil, 8)
        for i in range(-3, 4): ball(AT(R[33][75 + i * 17]) + (0, -0.01, 0), (0.017, 0.010, 0.017), sil, seg=10)
        # Diadem and a thin crown of rays.
        a = np.linspace(pi, 2 * pi, 60); tube(np.stack([0.42 * np.cos(a), 0.03 + 0.53 * np.sin(a), 2.05 + 0.07 * np.clip(-np.sin(a), 0, 1) ** 4], -1), 0.030, sil, 10)
        gem_star(4, 0.17, 0.055, 0.05, sil, long=0.24, at=(0, -0.53, 2.14)); ball((0, -0.58, 2.14), (0.034, 0.025, 0.046), gem, seg=16)
    placed(face, (0, 0.05, 1.12), (0.10, 0, 0.10), 1.14)
    def halo():
        for R, w in ((0.84, 0.026), (0.74, 0.012)): tube([(R * math.cos(a), 0, R * math.sin(a)) for a in np.linspace(0, 2 * pi, 100)], w, sil, 8)
        for i in range(-7, 8):
            a = pi / 2 + i * 0.215; L = 0.44 if i % 2 == 0 else 0.24; L *= 1.35 if i == 0 else 1
            blade((0.86 * math.cos(a), 0, 0.86 * math.sin(a)), ((0.86 + L) * math.cos(a), 0, (0.86 + L) * math.sin(a)), 0.050, 0.03, sil, tipk=0.5)
    group(new_objects(halo), (0, 0.65, 1.95))
    P = cloak(wh, top=(0.42, 0.36, 1.12), shoulders=(1.10, 0.62, 0.68), bottom=(1.7, 1.1, -2.4), seed=12, fold=0.15, gap=0.35, y=0.08, trim=sil, tw=0.032)
    cloak(gr, top=(0.36, 0.30, 1.05), shoulders=(0.90, 0.55, 0.60), bottom=(1.2, 0.9, -2.4), seed=13, fold=0.12, y=0.04)
    # Hands folded in the sleeves; a silver star hangs before them.
    for s in (-1, 1): sleeve(wh, sil, [(s * 0.74, 0.05, 0.42), (s * 1.12, -0.48, -0.46), (s * 0.66, -1.02, -0.42), (s * 0.03, -1.16, -0.30)], [0.24, 0.34, 0.28, 0.30], seed=s + 7, fold=0.17, droop=0.9)
    C_ = spline([(-0.44, -0.44, 0.92), (-0.20, -0.72, 0.45), (0, -0.80, 0.26), (0.20, -0.72, 0.45), (0.44, -0.44, 0.92)], 40)
    for p in C_[1:-1]: ball(p, 0.022, sil, seg=10)
    gem_star(4, 0.24, 0.07, 0.06, sil, long=0.34, at=(0, -0.90, 0.10)); ball((0, -0.965, 0.10), (0.045, 0.03, 0.045), gem, seg=16)
    light((-4.0, -6.0, 5.2), (0, 0, 1.4), 720, "#f4f4ff", 3.2); light((4, 5.0, 4.2), (0, 0, 1), 1700, "#a0c0ff", 3.0); light((-4, 5.4, 4.0), (0, 0, 1), 1500, "#e4ecff", 3.0)
    sub = shoot(0.92, ink=0.5, inkcol="#10121e")
    img = backdrop(36, [(0.5, 0.7, 0.2, 0.2)], soft=7, dim=0.42, sat=0.35, grade="#8c98c8")
    img = screen(img, glow(0.5, 0.26, 0.45, "#a8c0f0", 0.5) + rays(0.62, -0.2, "#e0eaff", 0.65, 24, 6, 0.6, 2.4, 1.4))
    img = put(img, sub)
    img = screen(img, glow(0.5, 0.18, 0.2, "#d0e0ff", 0.12) + sparks(80, (0, 0, 1, 1), "#e4eeff", (1.5, 5), 0.8, 4))
    finish(img, "corvane", sat=1.0, focus=(0.5, 0.36))

def thorns(m, P, rad, seed=1, every=3, size=0.13):
    """A bramble along a curve."""
    tube(P, rad, m, 10, wob=0.6, seed=seed); r = np.random.default_rng(seed); P = AT(P); rr = np.interp(np.linspace(0, 1, len(P)), np.linspace(0, 1, len(np.atleast_1d(rad))), np.atleast_1d(rad))
    for i in range(2, len(P) - 2, every):
        T = P[i + 1] - P[i - 1]; T /= np.linalg.norm(T); d = r.normal(size=3); d -= T * (d @ T); d /= np.linalg.norm(d); d = d + T * 0.4
        s = size * r.uniform(0.6, 1.2); tube([P[i], P[i] + d * s * 0.5, P[i] + d * s + T * s * 0.25], [rr[i] * 0.8, rr[i] * 0.4, 0.003], m, 6)

def weaver():
    stage((0, -13, 1.45), (0, 0, 1.50), 108)
    world(25, 0.6)
    bark = mat("thornwood", "#5a4238", "#1c120e", rough=0.75, scale=5, bump=0.6, edge="#c09a78", dirt=1.0)
    gown = mat("weavergown", "#2c4a34", "#0c1c12", rough=0.8, scale=3, bump=0.35, edge="#7ab080", edgek=0.4, dirt=1.0, weave=7)
    dk = mat("weaverdark", "#3a2440", "#140a1a", rough=0.8, scale=3, bump=0.3, edge="#9a70b0", edgek=0.4, dirt=1.0)
    silk = shine("silk", "#c8ff70", 1.5); silk2 = shine("silkfaint", "#6ad040", 0.7)
    pale = mat("weaverskin", "#c4bea8", "#948e7c", rough=0.5, scale=4, bump=0.1, sss=0.2, dirt=0.6); nail = mat("weavernail", "#2a1a1c", "#0c0608", rough=0.3, coat=0.5)
    def face():
        f = head(male=0.0, age=0.35, skin="#c8c2ac", lip="#6c2438", iris="#a8ff3a", browcol="#141410", smile=0.55, frown=1.0, lash=1.0, wide=1.0, glow_eyes=0.9)
        w = hairmat("weaverhair", "#0e1410", "#2c4430"); scalp(mat("weaverscalp", "#0e1410", "#060806", rough=0.7, scale=20, bump=0.4), 2.12)
        g = grow(f[0], lambda x, y, z: hairline(x, y, z, 2.12), lambda p, t: ((p[0] * 2.2 + math.copysign(0.15, p[0])) * (1 - t) ** 2, 0.30 - 0.7 * t, 0.05 - 1.6 * t), 280, 1.75, seed=3, lift=0.10, drop=2.2)
        strands(g, w, n=12, spread=0.05, rad=0.0085, seed=4, wave=0.03)
        for k in range(3):                    # a crown of thorn
            a = np.linspace(0, 2 * pi, 46); thorns(bark, np.stack([(0.40 + 0.02 * np.sin(a * 5 + k * 2)) * np.cos(a), 0.05 + (0.47 + 0.02 * np.cos(a * 4 + k)) * np.sin(a), 2.12 + 0.045 * np.sin(a * 3 + k * 2.1) + 0.03 * k], -1), 0.024, seed=k + 3, every=4, size=0.13)
        r = np.random.default_rng(5)
        for i in range(9):
            a = pi + pi * (i + 0.5) / 9; b = AT((0.42 * math.cos(a), 0.05 + 0.46 * math.sin(a) * 0.5, 2.14)); L = 0.95 - 0.10 * abs(i - 4) + 0.16 * (i % 2)
            thorns(bark, spline([b, b + (0.30 * math.cos(a) * L, 0, 0.45 * L), b + (0.62 * math.cos(a) * L + r.uniform(-0.1, 0.1), 0, 0.95 * L)], 16), [0.036, 0.024, 0.005], seed=20 + i, every=3, size=0.12)
    placed(face, (0, 0.05, 1.12), (0.08, 0, -0.14), 1.16)
    P = cloak(gown, top=(0.36, 0.30, 1.08), shoulders=(0.94, 0.52, 0.66), bottom=(1.4, 1.0, -2.4), seed=22, fold=0.12, y=0.04)
    cloak(dk, top=(0.62, 0.42, 1.10), shoulders=(1.12, 0.62, 0.74), bottom=(2.0, 1.2, -2.4), seed=23, fold=0.16, gap=0.95, y=0.18)
    r = np.random.default_rng(9)
    for i in range(5): a = -pi / 2 + (i - 2) * 0.5; thorns(bark, spline([(0.95 * math.cos(a) * 1.1, 0.05 + 0.62 * math.sin(a), 0.72 - 0.05 * abs(i - 2)), (0.55 * math.cos(a) * 0.9, -0.72, 0.30), (0.25 * math.cos(a), -0.86, -0.3), (0.5 * math.cos(a) + 0.1, -0.85, -1.2)], 26), [0.03, 0.04, 0.03], seed=30 + i, every=4, size=0.12)
    # The loom: an arch of bramble with a web in it.
    X = lambda a, k=1.0: AT((1.95 * k * math.cos(a), 0.95, 1.15 + 1.92 * k * math.sin(a)))
    for k in range(4):
        Q = [X(a) + AT((0.10 * math.sin(a * 7 + k * 1.7), 0.12 * math.cos(a * 6 + k * 1.6), 0.10 * math.cos(a * 8 + k * 2.3))) for a in np.linspace(-0.75, pi + 0.75, 90)]; thorns(bark, Q, [0.09, 0.075, 0.09], seed=50 + k, every=3, size=0.24)
    N = 22; hub = AT((0, 0.9, 1.85)); A_ = np.linspace(-0.5, pi + 0.5, N); ends = [X(a, 0.97) for a in A_]
    for e in ends: tube([hub + (e - hub) * 0.15, e], 0.008, silk2, 5)
    for q in (0.34, 0.46, 0.58, 0.70, 0.82, 0.92):
        L_ = []
        for i in range(N - 1):
            a, b = hub + (ends[i] - hub) * q, hub + (ends[i + 1] - hub) * q; mid = (a + b) / 2 + (hub - (a + b) / 2) * 0.06; L_ += [a, mid]
        tube(L_ + [hub + (ends[-1] - hub) * q], 0.006, silk2, 5)
    # Her hands draw the threads.
    for s in (-1, 1):
        H = AT((s * 1.02, -1.10, 0.52)); w_ = H + AT((s * 0.08, 0.08, -0.36))
        sleeve(gown, None, [(s * 0.88, 0, 0.62), (s * 1.42, -0.55, -0.45), w_ + AT((s * 0.03, 0.02, -0.02))], [0.27, 0.26, 0.24, 0.32], seed=s + 9, fold=0.16, droop=0.8, ragged=0.3)
        openhand(pale, H, (-s * 0.22, -0.18, 1.0), (-s * 0.75, -0.65, 0.05), side=s, curl=0.30, spread=0.17, scale=0.90, wrist=0.95, nails=0.15, nailm=nail, thin=0.80)
    for i in range(6):
        a = AT((-0.86 + 0.02 * i, -1.36 - 0.02 * i, 1.02 - 0.10 * i)); b = a * AT((-1, 1, 1)); m_ = (a + b) / 2 - (0, 0.05, 0.10 + 0.03 * i); tube(spline([a, m_, b], 24), 0.009, silk, 6)
    light((0, -2.2, 0.75), (0, 0, 1.6), 9, "#a8ff60", 0.5, "POINT")
    light((-4.0, -6.0, 5.6), (0, 0, 1.4), 760, "#fff2e0", 3.2); light((4, 5.0, 4.0), (0, 0, 1), 1500, "#90f070", 3.0); light((-4, 5.4, 4.0), (0, 0, 1), 1300, "#b088e0", 3.0)
    sub = shoot(1.1, ink=0.5, inkcol="#060a06")
    img = backdrop(25, [(0.5, 0.55, 0.45, 0.50)], soft=8, dim=0.34, sat=0.8)
    img = screen(img, glow(0.5, 0.30, 0.42, "#7ac048", 0.42) + tint(haze(None, 0.4, 3, 8), "#4a7a50") * 0.5)
    img = put(img, sub)
    img = screen(img, glow(0.5, 0.56, 0.24, "#90e050", 0.10))
    for i in range(3):
        t = np.linspace(0, 1, 70); img = screen(img, wisp(0.25 + 0.5 * t, 0.60 + 0.06 * i + 0.05 * np.sin(t * 6 + i * 2), 0.0035, "#c8ff80", 0.4 * np.sin(pi * t)))
    img = screen(img, sparks(70, (0, 0, 1, 1), "#d0ff90", (1.5, 5), 0.9, 4))
    finish(img, "weaver", focus=(0.5, 0.36))

def crane():
    stage((0, -13, 1.35), (0, 0, 1.55), 104)
    world(5, 0.7)
    blk = mat("pyreiron", "#5c4a44", "#1c1210", rough=0.42, metal=0.9, scale=3.5, bump=0.35, edge="#ffb070", edgek=0.7, dirt=1.0)
    ember = mat("pyreember", "#3a2420", "#140a08", rough=0.6, metal=0.5, scale=3, bump=0.5, cracks=1.0, crack_emit="#ff6a10", crack_scale=2.6, crack_w=0.045, emitk=4.0, edge="#c07050")
    cop = mat("pyrecopper", "#d87a38", "#7a3010", rough=0.32, metal=1.0, scale=5, bump=0.2, edge="#ffd8a0", dirt=0.9)
    cape = mat("pyrecape", "#7a1810", "#280606", rough=0.85, scale=3, bump=0.35, edge="#ff6a30", edgek=0.4, dirt=1.0)
    hot = mat("hotsteel", "#ffd9a0", "#e08a40", rough=0.22, metal=1.0, scale=5, bump=0.1, edge="#fff4d0", emit="#ff7a18", emitk=0.7)
    def helm():
        c = Clay((-0.60, -1.05, 0.98), (0.60, 0.75, 2.62), 0.0105); ax = np.abs(c.x)
        b = c.shell([1.02, 1.2, 1.45, 1.7, 1.95, 2.15, 2.30, 2.36], [0.27, 0.31, 0.36, 0.40, 0.39, 0.31, 0.17, 0.03], [0.32, 0.37, 0.43, 0.47, 0.46, 0.37, 0.20, 0.03], keel=0.12)
        vis = c.path([(0, -0.30, 1.68), (0, -0.66, 1.62), (0, -1.00, 1.46)], [0.26, 0.12, 0.012]); d = smin(b, vis, 0.12)       # the crane's beak
        sl = np.maximum(np.abs(c.z - 1.80 - 0.30 * (ax - 0.05)) - 0.028, np.maximum(ax - 0.33, 0.035 - ax)); br = np.minimum(np.abs(((c.y + 0.55) % 0.10) - 0.05) - 0.016, 9); br = np.maximum(br, np.maximum(np.abs(c.z - 1.50) - 0.06, np.maximum(c.y + 0.36, -(c.y + 0.70))))
        o = np.maximum(np.maximum(d, -(d + 0.05)), -np.maximum(sl, c.y + 0.05)); o = np.maximum(o, -br)
        for e in (np.maximum(np.abs(sl - 0.02) - 0.016, np.maximum(d - 0.028, c.y + 0.05)), np.maximum(np.abs(c.z - 1.93 + 0.12 * c.y) - 0.022, d - 0.03)): o = smin(o, np.maximum(e, -(d + 0.03)), 0.012)
        c.mesh(o, blk, 1); ball((0, -0.02, 1.68), (0.31, 0.36, 0.44), shine("pyre", "#ff8a20", 3.2), seg=30)
        for s in (-1, 1):                     # iron feathers sweep back from the brow
            ball((s * 0.40, -0.02, 1.86), (0.07, 0.13, 0.13), cop, seg=20)
            for i in range(5): a = 0.35 + 0.22 * i; blade((s * 0.41, 0.0, 1.88), (s * (0.42 + 0.35 * math.sin(a) + 0.05 * i), 0.30 + 0.10 * i, 1.90 + (0.98 - 0.12 * i) * math.cos(a)), 0.085, 0.03, cop, bend=(s * 0.08, 0, 0), tipk=0.6, face=(0.6 * s, -1, 0))
    placed(helm, (0, 0.05, 1.12), (0.05, 0, 0.66), 1.14)
    def body():
        cuirass(ember, cop, None, keel=0.18, chest=0.96); collar(blk, cop, 2, r0=0.33)
        gem_star(8, 0.26, 0.12, 0.08, cop, at=(0, -0.76, 0.42)); ball((0, -0.83, 0.42), (0.085, 0.05, 0.085), shine("pyre", "#ff8a20", 3.2), seg=18)
        for s in (-1, 1): pauldron(s, (s * 1.0, 0, 0.70), blk, cop, r=(0.68, 0.62, 0.56), n=4, tilt=0.42, point=0.30, ridge=0.12, span=2.2)
        cloak(cape, top=(0.55, 0.40, 1.02), shoulders=(1.24, 0.60, 0.80), bottom=(2.4, 1.2, -2.4), seed=15, fold=0.15, gap=1.0, y=0.30, tatter=0.5)
        for s in (-1, 1): arm(blk, cop, (s * 1.10, 0, 0.55), (s * 1.48, -0.40, -0.42), (s * 0.82, -1.10, -0.30))
    turned(body, 0.10)
    tips = []
    for s in (-1, 1):
        H = AT((s * 0.72, -1.25, -0.22)); rot = (0.06, s * 0.36, 0); up = AT(Euler(rot).to_matrix() @ Vector((0, 0, 1)))
        group(new_objects(lambda: longsword(hot if s > 0 else mat("coldsteel", "#a8a0a4", "#4a4448", rough=0.24, metal=1.0, scale=5, bump=0.2, edge="#fff0e0", edgek=0.8), cop, L=2.75, w=0.13)), H, rot)
        gauntlet(blk, cop, H, up, (s * 1.5, -0.5, -0.5), side=s, scale=1.0); tips.append((project(H + up * 0.45), project(H + up * 2.95)))
    light((-4.0, -6.0, 4.6), (0, 0, 1.4), 900, "#ffe4cc", 3.2); light((4, 5.0, 3.6), (0, 0, 1), 2000, "#ff7a28", 3.0); light((-4, 5.4, 3.4), (0, 0, 1), 1700, "#ff9a40", 3.0)
    T_ = AT((0, 0.05, 2.42)); light(T_ + (0, -0.6, 0.5), (0, 0, 2), 60, "#ff9a30", 0.3, "POINT")
    sub = shoot(1.05, ink=0.5, inkcol="#140604")
    img = backdrop(6, [], soft=9, dim=0.42, sat=1.0)
    img = mix(img, "#1c0c0c", haze(None, 0.75, 2.4, 6, lo=0.35, hi=0.7) * 0.8); img = screen(img, glow(0.5, 0.36, 0.55, "#d8581c", 0.62))
    img = screen(img, flames(0.5, 1.02, 1.25, 0.66, 5, tongues=9) * 0.45)
    hx, hy = project(T_)
    img = screen(img, flames(hx, hy + 0.10, 0.40, 0.42, 12, tongues=4, detail=1.2) * 0.95)
    img = put(img, sub)
    img = screen(img, flames(hx, hy + 0.075, 0.30, 0.34, 33, tongues=3, detail=1.4) + flames(hx - 0.01, hy + 0.055, 0.18, 0.24, 35, tongues=2, detail=1.7) + glow(hx, hy - 0.05, 0.22, "#ff8a20", 0.35))
    img = lit_blade(img, *tips[1], 0.14, 60, 12, k=0.8, h=1.4)
    img = screen(img, flames(0.5, 1.06, 1.2, 0.22, 17, tongues=10) * 0.7 + sparks(120, (0, 0, 1, 1), "#ffb850", (1.5, 6), 1.0, 8, 2.5))
    finish(img, "crane", focus=(0.5, 0.38), contrast=1.12)

def lights(key, keycol, rim_r, rim_l, k=2200, at=(-4.3, -6.0, 4.8)):
    light(at, (0, 0, 1.4), key, keycol, 3.0); light((3.2, 7.0, 3.6), (0, 0, 1), k, rim_r, 3.0); light((-3.2, 7.4, 3.4), (0, 0, 1), k * 0.88, rim_l, 3.0)

def finch():
    stage((0, -13, 1.35), (0, 0, 1.42), 116)
    world(5, 0.75)
    red = mat("tollcloth", "#a8281c", "#5c100c", rough=0.85, scale=4, bump=0.35, edge="#f08050", edgek=0.35, dirt=1.0, weave=9)
    st = mat("tollsteel", "#b4aca4", "#58504c", rough=0.36, metal=1.0, scale=5, bump=0.25, edge="#fff0e0", dirt=1.0)
    mail = mat("tollmail", "#7c7470", "#2c2826", rough=0.4, metal=0.9, scale=22, bump=1.0, edge="#e0d0c0", dirt=1.0)
    wood = mat("tollbar", "#7a4a26", "#331a0c", rough=0.7, scale=3, bump=0.6, stretch=(0.5, 4, 4), edge="#c89058"); white = mat("tollwhite", "#e8d8b8", "#a08a68", rough=0.7, scale=5, bump=0.4, edge="#fff4d8")
    def face():
        f = head(male=0.0, skin="#e4ac88", lip="#a8523e", iris="#6a4420", browcol="#4a2410", smile=0.75, frown=0.35, lash=0.8)
        w = hairmat("finchhair", "#3a1c0c", "#a0602c"); g = []; r = np.random.default_rng(6)
        for i in range(90):
            q = math.copysign(1, i % 2 - 0.5); a = r.uniform(0, 1); g.append([(q * (0.05 + 0.22 * a), -0.30 + 0.12 * a, 2.14 - 0.05 * a), (q * (0.25 + 0.08 * a), -0.30 + 0.20 * a, 1.98), (q * (0.335 + 0.05 * a), -0.20 + 0.28 * a, 1.72), (q * (0.34 + 0.05 * a) + r.uniform(-0.03, 0.03), -0.20 + 0.3 * a, r.uniform(1.34, 1.50))])
        strands(g, w, n=12, spread=0.045, rad=0.0085, seed=4, wave=0.03, tipk=0.8)
        # Kettle hat, pushed back.
        def hat():
            lathe([(0.0, 0.40), (0.10, 0.39), (0.24, 0.33), (0.35, 0.20), (0.395, 0.04), (0.40, -0.02), (0.50, -0.07), (0.62, -0.13), (0.63, -0.15), (0.50, -0.10), (0.38, -0.06)], st, 80).scale = (1, 1.12, 1)
            for R, z, w_ in ((0.63, -0.14, 0.018), (0.402, 0.0, 0.026)): tube([(R * math.cos(a), 1.12 * R * math.sin(a), z) for a in np.linspace(0, 2 * pi, 80)], w_, gold(), 8)
            tube(spline([(0, -0.45, 0.02), (0, -0.40, 0.22), (0, -0.2, 0.37), (0, 0.1, 0.42), (0, 0.4, 0.2)], 24), 0.024, gold(), 8)
        group(new_objects(hat), (0, 0.03, 2.10), (-0.16, 0.06, 0))
    placed(face, (0, 0.05, 1.12), (0, 0.03, -0.16), 1.2)
    def body():
        cuirass(red, gold(), lambda x, z: sun2(x, z, (0, 0.30), 0.36), mat("tollsun", "#e8a83c", "#a86a1c", rough=0.6, metal=0.4, scale=8, bump=0.3, edge="#ffe0a0"), chest=0.84, waist=0.58, keel=0.05, line=0.035)
        cloak(mail, top=(0.24, 0.25, 1.28), shoulders=(0.84, 0.50, 0.80), bottom=(1.02, 0.60, 0.48), seed=33, fold=0.03, y=0.03, at=0.7)
        for s in (-1, 1): pauldron(s, (s * 0.92, 0, 0.62), st, gold(), r=(0.44, 0.46, 0.40), n=3, tilt=0.55, point=0.05, ridge=0.05, span=2.2)
        arm(red, st, (-1.00, 0, 0.50), (-1.36, -0.50, -0.10), (-0.88, -1.12, 0.14), r=(0.22, 0.19, 0.14)); arm(red, st, (1.00, 0, 0.50), (1.40, -0.45, -0.32), (0.96, -1.15, 0.34), r=(0.22, 0.19, 0.14))
    turned(body, 0.10)
    # The bar, and what it costs to pass.
    for i in range(12):
        box((-3.0 + 0.55 * i, -1.42, -0.16), (0.552, 0.26, 0.30), white if i % 2 else mat("tollred", "#b02a1a", "#5a100a", rough=0.7, scale=5, bump=0.5, edge="#ff9068"), bevel=0.02)
    for x in (-2.2, 2.2): box((x, -1.42, -0.8), (0.34, 0.36, 2.0), wood, bevel=0.05)
    r = np.random.default_rng(4); coin = gold()
    for k, (x, n) in enumerate(((0.00, 6), (0.23, 3), (-0.22, 8), (-0.42, 2), (0.42, 1))):
        for i in range(n):
            o = lathe([(0.0, 0.0), (0.075, 0.0), (0.10, -0.006), (0.105, 0.012), (0.10, 0.032), (0.075, 0.026), (0.0, 0.026)], coin, 28); o.location = (x + r.uniform(-0.015, 0.015), -1.42 + r.uniform(-0.02, 0.02), 0.0 + 0.036 * i)
    H = AT((0.92, -1.28, 0.50)); glove = leather()
    openhand(glove, H, (-0.30, -0.45, 0.80), (-0.35, -0.80, 0.45), side=1, curl=0.62, spread=0.08, scale=0.92, thin=1.05)
    o = lathe([(0.0, 0.0), (0.10, 0.0), (0.13, -0.008), (0.14, 0.014), (0.13, 0.036), (0.10, 0.028), (0.0, 0.028)], coin, 36); o.location = H + (-0.17, -0.34, 0.32); o.rotation_euler = (1.35, 0.25, 0.2)
    gauntlet(glove, None, (-0.86, -1.42, -0.12), (1, 0, 0), (-0.95, -0.5, 0.75), side=-1, scale=0.92, grip=0.21)
    lights(740, "#ffe8cc", "#ff9a48", "#ffc070")
    sub = shoot(1.05, ink=0.5, inkcol="#180a06")
    img = backdrop(4, [], soft=4, dim=0.80, zoom=1.12, off=(0.18, 0.0))
    img = screen(img, glow(0.5, 0.36, 0.5, "#ff9a48", 0.4)); img = put(img, sub)
    a = project(tuple(H + (-0.17, -0.40, 0.32))); img = screen(img, glow(a[0], a[1], 0.05, "#fff0b0", 0.5) + rays(a[0], a[1], "#fff0c0", 0.6, 12, 3, reach=0.10))
    img = screen(img, sparks(50, (0, 0, 1, 1), "#ffc070", (1.5, 5), 0.9, 4, 1.5)); finish(img, "finch", focus=(0.5, 0.36))

def bird(m, eye, at, size=1.0, side=1):
    """A crow, looking to side."""
    def make():
        join([ball((0, 0, 0), (0.20, 0.17, 0.30), rot=(0, -0.5 * side, 0), seg=28), ball((0.16 * side, -0.02, 0.32), (0.13, 0.12, 0.13), seg=24), cap((0.05 * side, 0, 0.12), (0.15 * side, -0.02, 0.30), 0.15, 0.11)], 0.02, 3, m)
        tube(spline([(0.25 * side, -0.03, 0.34), (0.40 * side, -0.04, 0.33), (0.50 * side, -0.05, 0.26)], 12), [0.065, 0.045, 0.004], mat("crowbeak", "#5a5a64", "#1c1c22", rough=0.3, scale=5, bump=0.2, edge="#d0d0dc"), 12)
        ball((0.21 * side, -0.125, 0.37), 0.022, eye, seg=12)
        for i in range(7): t = i / 6; blade((-0.02 * side, -0.15 - 0.01 * i, 0.16 - 0.10 * t), (-(0.30 + 0.10 * t) * side, -0.06, -0.42 - 0.10 * t + 0.10), 0.065, 0.018, m, tipk=0.6)
        for i in range(4): blade((-0.12 * side, 0, -0.18), (-(0.42 - 0.05 * i) * side, 0.05 * i - 0.08, -0.66 - 0.03 * i), 0.055, 0.015, m, tipk=0.4)
        for y in (-0.07, 0.07): tube([(0.04 * side, y, -0.20), (0.05 * side, y, -0.40)], 0.018, mat("crowbeak", "#5a5a64"), 8)
    return group(new_objects(make), at, scale=size)

def rook():
    stage((0, -13, 1.35), (0, 0, 1.50), 112)
    world(1, 0.6)
    grey = mat("rookcloak", "#5c5048", "#241c1a", rough=0.9, scale=3, bump=0.4, edge="#c0a890", edgek=0.35, dirt=1.0, weave=8)
    tab = mat("rooktabard", "#a02c1e", "#4a100c", rough=0.85, scale=3.5, bump=0.35, edge="#e87850", edgek=0.35, dirt=1.0, weave=9)
    mail = mat("rookmail", "#6c6866", "#242222", rough=0.42, metal=0.9, scale=22, bump=1.0, edge="#d0c4b8", dirt=1.0); lea = leather()
    def face():
        f = head(male=0.95, age=0.35, skin="#c8987a", lip="#8a5444", iris="#7a6a3a", browcol="#2a1a12", smile=-0.25, frown=0.75, lash=0.5, stubble=0.75)
        w = hairmat("rookhair", "#1c120e", "#5a4030"); g = []; r = np.random.default_rng(6)
        for i in range(40):
            q = math.copysign(1, i % 2 - 0.6); a = r.uniform(0, 1); g.append([(q * 0.06, -0.32, 2.12), (q * (0.12 + 0.10 * a), -0.42, 2.02), (q * (0.20 + 0.08 * a), -0.40, 1.86), (q * (0.25 + 0.06 * a), -0.36, r.uniform(1.62, 1.80))])
        strands(g, w, n=9, spread=0.035, rad=0.008, seed=4, wave=0.03, tipk=0.9)
        hood(grey, None, open_=(0.315, 0.50), z=1.77, peak=0.65, width=0.49, seed=9, wrinkle=0.045, hem=0.92)
    placed(face, (0, 0.05, 1.12), (0.10, 0, 0.22), 1.16)
    def body():
        cuirass(mail, lea, None, chest=0.86, waist=0.60, band=False, line=0.03, keel=0.05)
        # The tabard: a sun, ripped through.
        A = np.linspace(-1.02, 1.02, 120); R = []; Z = np.linspace(0.92, -1.3, 110); f = folds(A * 1.6, 8) * 0.018
        for z in Z:
            b = np.interp(z, [-1.3, -0.6, 0.0, 0.5, 0.92], [0.78, 0.68, 0.84, 0.90, 0.62]); d = np.interp(z, [-1.3, -0.6, 0.0, 0.5, 0.92], [0.56, 0.52, 0.64, 0.70, 0.52]); R.append(np.stack([(b + f) * np.sin(A) * 0.92, -(d + f) * np.cos(A) - 0.02, np.full_like(A, z)], -1))
        R = AT(R); X = R[..., 0]; Zz = R[..., 2]; n = AT([[mnoise.noise(Vector((x * 5, z * 5, 2))) for x, z in zip(a, b)] for a, b in zip(X, Zz)])
        rip = np.abs(X - 0.10 - 0.42 * (Zz - 0.1) + 0.16 * n) < 0.055 * smooth(0.62, 0.2, Zz) + 0.03 * n
        rip2 = np.abs(X + 0.42 + 0.25 * (Zz + 0.2) + 0.12 * n) < 0.05 * smooth(0.0, -0.5, Zz); sidecut = np.abs(X) > 0.60 + 0.14 * n; low = Zz < -0.75 + 0.7 * n; neck_ = Zz > 0.60 + 0.9 * np.abs(X) ** 1.2
        hole = rip | rip2 | sidecut | low | neck_; sheet(R, tab, 0.02, cut=hole[:-1, :-1])
        S = R.copy(); S[..., 1] -= 0.022; e = sun2(X, Zz, (0, 0.12), 0.42) > 0.0; sheet(S, mat("rooksun", "#d8a040", "#8a5a1c", rough=0.7, scale=9, bump=0.4, edge="#ffe0a0"), 0.012, cut=(e | hole)[:-1, :-1])
        cloak(grey, top=(0.55, 0.42, 0.98), shoulders=(1.12, 0.62, 0.66), bottom=(1.9, 1.2, -2.4), seed=41, fold=0.16, gap=0.62, y=0.12, tatter=0.55)
        tube(spline([(-0.66, -0.55, 0.72), (-0.25, -0.86, 0.32), (0.10, -0.90, -0.08), (0.62, -0.72, -0.65)], 24), 0.045, lea, 8)
        arm(mail, lea, (-1.02, 0, 0.45), (-1.40, -0.45, -0.42), (-0.92, -1.10, -0.32), r=(0.22, 0.19, 0.14)); arm(mail, lea, (1.02, 0, 0.45), (1.3, -0.35, -0.5), (0.8, -1.0, -0.7), r=(0.22, 0.19, 0.14))
    turned(body, -0.12)
    # A sword that is only half a sword.
    H = AT((-0.86, -1.26, -0.24)); rot = (0.05, -0.22, 0); up = AT(Euler(rot).to_matrix() @ Vector((0, 0, 1))); br = mat("brokensteel", "#c0b8b0", "#5a5450", rough=0.3, metal=1.0, scale=5, bump=0.25, edge="#ffffff", dirt=0.9)
    def broken():
        k = 0.13; loft([[(-k, 0, z + dz * a), (-k * 0.4, -0.035, z + dz * b), (k * 0.4, -0.035, z + dz * c_), (k, 0, z + dz * d_), (k * 0.4, 0.035, z + dz * c_), (-k * 0.4, 0.035, z + dz * b)] for z, dz, a, b, c_, d_ in ((0.24, 0, 0, 0, 0, 0), (0.7, 0, 0, 0, 0, 0), (1.18, 1, 0.26, -0.05, 0.10, -0.16))], br, caps=True, smooth_=False)
        for s in (-1, 1): tube(spline([(0, 0, 0.23), (s * 0.24, 0, 0.22), (s * 0.44, 0, 0.27)], 14), [0.07, 0.05, 0.045], darkgold(), 12); ball((s * 0.44, 0, 0.27), 0.055, darkgold(), seg=14)
        tube([(0, 0, z) for z in np.linspace(-0.46, 0.2, 18)], [0.050 + 0.010 * (i % 2) for i in range(18)], lea, 16); ball((0, 0, -0.52), 0.095, darkgold(), seg=24)
    group(new_objects(broken), H, rot); gauntlet(lea, None, H, up, (-1.5, -0.5, -0.48), side=-1, scale=0.90)
    bird(mat("crow", "#2c2c3a", "#0a0a10", rough=0.4, scale=5, bump=0.4, edge="#8890b8"), shine("crowbead", "#ffb040", 1.6), (1.02, -0.10, 1.17), 1.0, side=-1)
    lights(760, "#ffe6cc", "#ff8a48", "#ffb070"); light((0, -4, 1.0), (0, 0, 1.75), 45, "#ffc890", 1.0)
    sub = shoot(1.05, ink=0.5, inkcol="#120806")
    img = backdrop(5, [], soft=8, dim=0.55, sat=0.55)
    img = screen(img, glow(0.5, 0.30, 0.45, "#e08850", 0.35) + tint(haze(None, 0.35, 3, 5), "#b08060")); img = put(img, sub)
    img = screen(img, sparks(60, (0, 0, 1, 1), "#ffb060", (1.5, 5), 0.9, 4, 1.5)); finish(img, "rook", focus=(0.5, 0.36), sat=1.05)

def hob():
    stage((0, -13, 1.35), (0, 0, 1.45), 114)
    world(5, 0.7)
    lea = mat("hobapron", "#6e4426", "#2c180c", rough=0.6, scale=4, bump=0.45, edge="#c88e54", dirt=1.0, cracks=0.35, crack_scale=3.0, crack_w=0.02); shirt = mat("hobshirt", "#8a3a24", "#40140c", rough=0.85, scale=4, bump=0.35, edge="#d88858", edgek=0.35, dirt=1.0, weave=9)
    ir = mat("hobiron", "#7c7470", "#302a28", rough=0.42, metal=0.95, scale=5, bump=0.35, edge="#f0dcc8", dirt=1.0); cind = mat("cinderhand", "#2c1a16", "#0c0606", rough=0.8, scale=5, bump=0.8, cracks=1.0, crack_emit="#ff7a18", crack_scale=3.4, crack_w=0.05, emitk=5.0)
    def face():
        f = head(male=1.0, age=0.85, skin="#c98a68", lip="#8a4a3a", iris="#5a3a1a", browcol="#a84a1c", smile=0.4, frown=0.55, lash=0.4, neck=1.25)
        w = hairmat("hobbeard", "#7a2c0c", "#f09038"); beard(f[0], w, 0.40, 230, seed=5, wave=0.05, drop=0.5)
        g = grow(f[0], lambda x, y, z: (np.abs(x) > 0.27) & (z > 1.60) & (z < 1.92) & (y > -0.12), lambda p, t: (p[0] * 2.0, 0.4, -0.3 - 0.4 * t), 110, 0.24, seed=7, lift=0.5, drop=0.6); strands(g, w, n=11, spread=0.04, rad=0.009, seed=8, wave=0.03)
        # Goggles, pushed up on a bald brow.
        tube([(0.348 * math.cos(a), 0.06 + 0.430 * math.sin(a), 2.03 - 0.10 * math.sin(a)) for a in np.linspace(0, 2 * pi, 60)], 0.030, lea, 8)
        for s in (-1, 1):
            o = lathe([(0.115, 0.0), (0.125, 0.06), (0.115, 0.12), (0.090, 0.12), (0.085, 0.06)], darkgold(), 32); o.location = (s * 0.135, -0.30, 2.08); o.rotation_euler = (pi / 2 + 0.35, 0, s * 0.30)
            ball((s * 0.152, -0.385, 2.115), (0.092, 0.035, 0.092), mat("goggle", "#ff9a40", "#7a2a08", rough=0.05, coat=1, scale=3, bump=0.02, emit="#ff7a20", emitk=0.35), rot=(-0.35, 0, s * 0.30), seg=24)
    placed(face, (0, 0.05, 1.12), (0, 0, -0.10), 1.26)
    def body():
        cuirass(shirt, lea, None, chest=1.00, waist=0.80, keel=0.0, band=False, line=0.03)
        A = np.linspace(-0.95, 0.95, 90); R = []; f = folds(A * 1.4, 5) * 0.012
        for z in np.linspace(0.52, -1.3, 60):
            b = np.interp(z, [-1.3, -0.6, 0.0, 0.52], [0.90, 0.86, 0.94, 0.98]); d = np.interp(z, [-1.3, -0.6, 0.0, 0.52], [0.62, 0.58, 0.72, 0.76]); wv = np.interp(z, [-0.2, 0.0, 0.52], [1.0, 0.78, 0.50]); R.append(np.stack([(b + f) * np.sin(A * wv), -(d + f) * np.cos(A * wv) - 0.02, np.full_like(A, z)], -1))
        sheet(R, lea, 0.045); tube(R[0], 0.03, ir, 8); tube([q[0] for q in R], 0.022, ir, 8); tube([q[-1] for q in R], 0.022, ir, 8)
        for s in (-1, 1): tube(spline([(s * 0.42, -0.72, 0.52), (s * 0.50, -0.55, 0.86), (s * 0.45, -0.1, 1.08)], 16), 0.05, lea, 8); ball((s * 0.42, -0.76, 0.50), 0.06, darkgold(), seg=14)
        pauldron(-1, (-1.02, 0, 0.62), ir, darkgold(), r=(0.54, 0.54, 0.48), n=3, tilt=0.5, point=0.05, ridge=0.05, span=2.2)
        cap((1.0, 0, 0.62), (1.40, -0.45, -0.30), 0.34, 0.25, shirt)
        arm(shirt, lea, (-1.10, 0, 0.45), (-1.50, -0.42, -0.42), (-1.10, -1.10, -0.18), r=(0.30, 0.24, 0.17))
    turned(body, 0.0)
    # The hand that gave him his name.
    H = AT((1.14, -1.18, 0.60)); tube(spline([(1.40, -0.45, -0.32), (1.32, -0.85, 0.0), H + (0.02, 0.03, -0.30)], 16), [0.24, 0.23, 0.17], cind, 24, wob=0.4)
    openhand(cind, H, (0.05, -0.10, 1.0), (-0.45, -0.85, 0.1), side=1, curl=0.42, spread=0.20, scale=1.28, thin=1.25)
    light(H + (-0.2, -0.6, 0.35), (0, 0, 0), 48, "#ff8a28", 0.25, "POINT")
    # A mason's hammer.
    K = AT((-1.10, -1.25, 0.02)); up = AT((-0.12, -0.03, 1.0)); up /= np.linalg.norm(up); tube([K + up * t for t in np.linspace(-0.9, 1.45, 14)], 0.060, mat("haft", "#8a5a30", "#3a2010", rough=0.6, scale=4, bump=0.5, stretch=(4, 4, 0.6), edge="#e0a868"), 14)
    o = box(tuple(K + up * 1.35), (0.86, 0.36, 0.38), ir, (0, -0.12, 0), 0.06)
    for s in (-1, 1): box(tuple(K + up * 1.35 + AT((s * 0.36, 0, 0.043 * s))), (0.10, 0.42, 0.44), darkgold(), (0, -0.12, 0), 0.03)
    gauntlet(lea, None, K, up, (-1.55, -0.5, -0.45), side=-1, scale=1.02)
    lights(850, "#ffe4c4", "#ff8a38", "#ffb060")
    sub = shoot(1.02, ink=0.5, inkcol="#160804")
    img = backdrop(4, [], soft=3.5, dim=0.85, zoom=1.3, off=(-0.14, -0.12)); img = screen(img, glow(0.5, 0.25, 0.45, "#ff8a38", 0.35)); img = put(img, sub)
    a = project(tuple(H + (0, -0.2, 0.45)))
    img = screen(img, flames(a[0], a[1] + 0.06, 0.22, 0.24, 25, tongues=3, detail=1.5) * 0.75 + glow(a[0], a[1] + 0.03, 0.18, "#ff8020", 0.45))
    img = screen(img, sparks(60, (a[0] - .15, 0, a[0] + .15, a[1] + .1), "#ffd080", (1.5, 5), 1.0, 6, 3.0) + sparks(60, (0, 0, 1, 1), "#ffb050", (1.5, 5), 0.9, 4, 2.0)); finish(img, "hob", focus=(0.5, 0.36))

def wick():
    stage((0, -13, 1.35), (0, 0, 1.45), 114)
    world(14, 0.6)
    cl = mat("wickcloak", "#c4d6e6", "#6a86a4", rough=0.85, scale=3, bump=0.3, edge="#ffffff", edgek=0.4, dirt=1.0, weave=7); inn = mat("wickrobe", "#4a6480", "#1a2a40", rough=0.85, scale=3, bump=0.3, edge="#a0c8e8", edgek=0.35, dirt=1.0)
    wax = mat("wax", "#fff0d0", "#e8c890", rough=0.45, scale=4, bump=0.25, sss=0.5, emit="#ffb050", emitk=0.25, dirt=0.3); pew = mat("pewter", "#9aa4b0", "#4a5462", rough=0.4, metal=0.9, scale=5, bump=0.3, edge="#ffffff", dirt=1.0)
    def face():
        f = head(male=0.35, age=0.45, skin="#d4dce4", lip="#8098b0", iris="#a8dcf4", browcol="#c8d4e0", smile=-0.15, frown=0.0, lash=0.5, wide=1.08)
        w = hairmat("wickhair", "#a8bccc", "#f8fcff"); g = []; r = np.random.default_rng(6)
        for i in range(56):
            q = math.copysign(1, i % 2 - 0.5); a = r.uniform(0, 1); g.append([(q * 0.03, -0.32, 2.12), (q * (0.18 + 0.06 * a), -0.35 + 0.03 * a, 1.99 + 0.05 * a), (q * (0.265 + 0.05 * a), -0.32 + 0.05 * a, 1.72), (q * (0.27 + 0.06 * a), -0.42, 1.40), (q * (0.30 + 0.08 * a), -0.60, 1.06), (q * (0.28 + 0.12 * a), -0.70, r.uniform(0.35, 0.8))])
        strands(g, w, n=11, spread=0.04, rad=0.0075, seed=4, wave=0.03, tipk=0.9)
        hood(cl, None, open_=(0.335, 0.52), z=1.77, peak=0.30, width=0.50, seed=14, wrinkle=0.035, hem=1.0)
        P = [(0.36 * math.sin(a) * (1 - 0.18 * max(0, math.cos(a)) ** 2), -0.40 - 0.05 * math.cos(a), 1.75 + 0.54 * math.cos(a)) for a in np.linspace(0, 2 * pi, 30)]
        furband(P, hairmat("wickfur", "#8aa0b4", "#ffffff"), 520, 0.17, seed=3, out=(0, -0.5, 0), width=0.035, down=0.2)
    placed(face, (0, 0.05, 1.12), (0.12, 0, 0.0), 1.16)
    cuirass(inn, pew, None, chest=0.80, waist=0.58, keel=0.0, band=False, line=0.02)
    cloak(cl, top=(0.46, 0.38, 1.06), shoulders=(1.10, 0.62, 0.60), bottom=(1.7, 1.1, -2.4), seed=51, fold=0.15, gap=0.55, y=0.10)
    for s in (-1, 1): sleeve(cl, None, [(s * 0.76, 0.05, 0.40), (s * 1.14, -0.48, -0.40), (s * 0.70, -1.0, -0.30), (s * 0.24, -1.20, -0.02)], [0.24, 0.32, 0.27, 0.27], seed=s + 17, fold=0.17, droop=0.8)
    C_ = AT((0, -1.32, 0.05)); lathe([(0.0, 0.06), (0.20, 0.06), (0.27, 0.12), (0.29, 0.12), (0.22, 0.02), (0.08, -0.03), (0.07, -0.30), (0.12, -0.36), (0.0, -0.36)], pew, 48).location = C_
    c = Clay((-0.26, -0.26, 0.0), (0.26, 0.26, 0.72), 0.010); d = c.cap((0, 0, 0.0), (0, 0, 0.56), 0.105, 0.098); r = np.random.default_rng(2)
    for i in range(9): a = r.uniform(0, 6.28); z = r.uniform(0.12, 0.45); d = smin(d, c.cap((0.10 * math.cos(a), 0.10 * math.sin(a), 0.58), (0.112 * math.cos(a), 0.112 * math.sin(a), z), 0.018, 0.030), 0.02)
    d = np.maximum(d, -c.ell((0, 0, 0.68), (0.08, 0.08, 0.06))); c.mesh(d, wax, 1).location = C_ + (0, 0, 0.08); tube([C_ + (0, 0, 0.66), C_ + (0.01, 0, 0.80)], 0.010, void(), 6)
    for s in (-1, 1): gauntlet(mat("wickglove", "#5c6c80", "#28323f", rough=0.8, scale=6, bump=0.4, edge="#c0d4e8"), None, C_ + (0, 0, -0.16 - 0.10 * s), (0, 0, 1), (s * 0.75, -1.0, -0.35), side=s, scale=0.82, grip=0.13)
    F = C_ + AT((0.01, -0.02, 0.92)); light(F + (0, -0.12, 0.05), (0, 0, 0), 42, "#ffb050", 0.12, "POINT"); light((0, -3.0, 0.9), (0, 0, 1.8), 20, "#ffc880", 0.5, "POINT")
    lights(520, "#d0e4ff", "#80c0ff", "#b0dcff")
    sub = shoot(1.05, ink=0.5, inkcol="#0a1220")
    img = backdrop(14, [(0.42, 0.45, 0.30, 0.30)], soft=7, dim=0.60, sat=0.9); img = screen(img, tint(haze(None, 0.45, 3, 5), "#7aa0c8")); img = put(img, sub); a = project(F)
    img = screen(img, flames(a[0], a[1] + 0.035, 0.075, 0.13, 25, tongues=1, detail=1.2) + flames(a[0], a[1] + 0.03, 0.05, 0.10, 26, tongues=1, detail=1.0) + glow(a[0], a[1], 0.05, "#fff0c0", 0.7) + glow(a[0], a[1], 0.22, "#ff9a38", 0.50) + glow(a[0], a[1], 0.45, "#c06020", 0.22))
    img = screen(img, sparks(190, (0, 0, 1, 1), "#f0f8ff", (1.5, 7), 0.95, 3, 0.4)); finish(img, "wick", focus=(0.5, 0.38))

def brannoc():
    stage((0, -13, 1.35), (0, 0, 1.50), 106)
    world(25, 0.75)
    lea = mat("branleather", "#6e4628", "#2c190c", rough=0.6, scale=4, bump=0.45, edge="#d0985c", dirt=1.0); brz = mat("branbronze", "#c08a40", "#5c3c18", rough=0.38, metal=1.0, scale=5, bump=0.25, edge="#ffe0a0", dirt=1.0)
    grn = mat("brancloth", "#3c6234", "#152a14", rough=0.85, scale=3, bump=0.35, edge="#98c078", edgek=0.35, dirt=1.0, weave=8); st = mat("bransteel", "#b0b4b0", "#50564e", rough=0.34, metal=1.0, scale=5, bump=0.3, edge="#ffffff", dirt=1.0)
    def face():
        f = head(male=1.0, age=0.4, skin="#d09c78", lip="#94564a", iris="#6aa04a", browcol="#6a3414", smile=-0.1, frown=0.8, lash=0.5)
        v = verts(f[0]); ca = f[0].data.color_attributes["Col"]; q = np.empty(len(v) * 4, np.float32); ca.data.foreach_get("color", q); q = q.reshape(-1, 4)
        for z0, sl in ((1.66, 0.20), (1.60, 0.28)):                    # war paint
            k = smooth(0.016, 0.008, np.abs(v[:, 2] - z0 - sl * (np.abs(v[:, 0]) - 0.18))) * smooth(0.10, 0.13, np.abs(v[:, 0])) * smooth(0.29, 0.25, np.abs(v[:, 0])) * (v[:, 1] < -0.1); q[:, :3] = q[:, :3] * (1 - 0.9 * k[:, None]) + AT(lin("#2c6a30")[:3]) * 0.9 * k[:, None]
        ca.data.foreach_set("color", q.astype(np.float32).ravel())
        w = hairmat("branhair", "#4a200c", "#b8642c"); scalp(mat("branscalp", "#4a200c", "#240e04", rough=0.7, scale=20, bump=0.4), 2.09)
        g = grow(f[0], lambda x, y, z: hairline(x, y, z, 2.09), lambda p, t: ((p[0] * 2.0) * (1 - t), 0.9 - 1.3 * t, 0.25 - 1.3 * t), 250, 1.0, seed=3, lift=0.16, drop=1.6); strands(g, w, n=12, spread=0.045, rad=0.0085, seed=4, wave=0.04); beard(f[0], w, 0.42, 190, seed=5, wave=0.04)
        tube([(0.352 * math.cos(a), 0.06 + 0.432 * math.sin(a), 2.05 + 0.02 * math.sin(a * 2)) for a in np.linspace(0, 2 * pi, 60)], 0.026, brz, 8)
    placed(face, (0, 0.05, 1.12), (0, 0, 0.12), 1.2)
    def body():
        cuirass(lea, brz, lambda x, z: np.abs(np.hypot(x, z - 0.32) - 0.20 - 0.05 * np.sin(np.arctan2(z - 0.32, x) * 3)) - 0.025, brz, chest=0.92, scales=0.20)
        cloak(grn, top=(0.52, 0.40, 1.02), shoulders=(1.18, 0.60, 0.76), bottom=(2.0, 1.2, -2.4), seed=61, fold=0.15, gap=1.0, y=0.24, tatter=0.35)
        furband([(-0.70, -0.52, 0.72), (-1.05, -0.10, 0.86), (-0.85, 0.35, 1.08), (0, 0.50, 1.22), (0.85, 0.35, 1.08), (1.05, -0.10, 0.86), (0.70, -0.52, 0.72)], hairmat("wolffur", "#4a4038", "#c8b8a0"), 1100, 0.40, seed=2, width=0.24, out=(0, -0.3, 0.1), down=0.6)
        arm(lea, brz, (-1.06, 0, 0.45), (-1.46, -0.42, -0.40), (-1.02, -1.10, -0.10), r=(0.25, 0.21, 0.15)); arm(lea, brz, (1.06, 0, 0.45), (1.36, -0.35, -0.48), (0.8, -1.0, -0.62), r=(0.25, 0.21, 0.15))
    turned(body, -0.12)
    H = AT((-1.00, -1.25, 0.0)); up = AT((-0.16, -0.02, 1.0)); up /= np.linalg.norm(up); tube([H + up * t for t in np.linspace(-1.2, 2.25, 14)], 0.050, mat("haft", "#8a5a30", "#3a2010", rough=0.6, scale=4, bump=0.5, stretch=(4, 4, 0.6), edge="#e0a868"), 14)
    def axe():
        for s, k in ((-1, 1.0), (1, 0.62)):
            E_ = spline([(0.03, 0.12), (0.30, 0.20), (0.50, 0.44), (0.60, 0.10), (0.56, -0.28), (0.40, -0.52), (0.26, -0.22), (0.03, -0.12)], 40); E_ = [(s * x * k, z * k) for x, z in E_]
            C2 = [(s * 0.02, 0)] * len(E_); loft([[(x, y * 0.10, z) for x, z in [(px * q, pz * q) for px, pz in E_]] for q, y in ((0.12, -0.9), (0.55, -0.6), (0.85, -0.35), (1.0, 0), (0.85, 0.35), (0.55, 0.6), (0.12, 0.9))], st, smooth_=False)
        ball((0, 0, 0), (0.09, 0.09, 0.17), brz, seg=20); blade((0, 0, 0.12), (0, 0, 0.50), 0.06, 0.05, st, tipk=0.5)
    group(new_objects(axe), H + up * 1.95, (0, -0.16, 0), 1.12)
    gauntlet(lea, brz, H, up, (-1.5, -0.5, -0.45), side=-1, scale=0.95)
    lights(880, "#fff0d4", "#b8f078", "#d8ff98")
    sub = shoot(1.05, ink=0.5, inkcol="#0c1006")
    img = backdrop(23, [(0.5, 0.50, 0.42, 0.48)], soft=8, dim=0.55, sat=0.9); img = screen(img, glow(0.55, 0.30, 0.5, "#90d050", 0.35) + rays(0.42, -0.15, "#e0ffb0", 0.4, 26, 5, 0.3, 2.6, 1.3))
    # The second calling: the same man in green light, half a step behind.
    W = fp.W; G = sub[:, ::-1]; k = 1.10; n = int(W / k); y0 = int(W * 0.02); x0 = int((W - n) / 2); G = resize(np.ascontiguousarray(G)[y0:y0 + n, x0:x0 + n], W, W); dx = int(0.245 * W); G = np.roll(G, dx, 1); G[:, :dx] = 0; mv = int(0.05 * W); sub = np.roll(sub, -mv, 1); sub[:, -mv:] = sub[:, -mv - 1:-mv]
    al = G[..., 3]; lum = smooth(0.03, 0.95, (G[..., :3] / np.maximum(al, 1e-3)[..., None]).mean(-1)); x, y = grid(); wv = 0.72 + 0.5 * (fbm(x * 5, y * 3 + 3, 77) - 0.4); e = np.clip(al - blur(al, 10), 0, 1)
    img = img * (1 - 0.35 * al[..., None]); img = screen(img, ramp(np.clip(0.14 + lum * 0.80, 0, 0.80) * al * wv, [(0.0, "#000000"), (0.2, "#0a2a1c"), (0.42, "#256a48"), (0.62, "#6cc48c"), (0.8, "#bff2c4"), (1.0, "#f4fff0")]) * 0.85 + tint(e * 0.7 + blur(al, 26) * 0.12, "#90f0a0"))
    img = put(img, sub); img = over(img, leaves(16, (0, 0, 1, 1), ["#8ac040", "#4a8a2a", "#c0e060"], (9, 20), 5, soft=1.5) * (1 - ell(0.49, 0.42, 0.16, 0.26, 0.1))[..., None])
    img = screen(img, sparks(90, (0.3, 0, 1, 1), "#c0ff80", (1.5, 6), 0.9, 3, 1.0)); finish(img, "brannoc", focus=(0.48, 0.36))

def toll():
    stage((0, -13, 1.35), (0, 0, 1.40), 112)
    world(36, 0.85)
    cl = mat("tollrobe", "#d8c49c", "#7e6846", rough=0.85, scale=3, bump=0.3, edge="#fff4d8", edgek=0.35, dirt=1.0, weave=8); br = mat("tollscap", "#5c3a2a", "#24140e", rough=0.85, scale=3, bump=0.3, edge="#c09070", edgek=0.35, dirt=1.0)
    bronze = mat("bronze", "#d99a3c", "#6b3f18", rough=0.34, metal=1.0, scale=2.6, bump=0.3, edge="#ffe6a0", edgek=0.9, dirt=0.9); iron_ = iron()
    def face():
        f = head(male=0.9, age=1.0, skin="#d4a486", lip="#96604e", iris="#6a5a48", browcol="#d8d0c0", smile=0.15, frown=0.1, lash=0.3, wide=0.75)
        w = hairmat("tollhair", "#a89c88", "#fffaf0"); g = grow(f[0], lambda x, y, z: (y < -0.20) & (z > 1.28) & (z < 1.44) & (np.abs(x) < 0.17), lambda p, t: (p[0] * 0.6 * (1 - t), -1.6 + 1.7 * t, -1.0), 200, 0.72, seed=5, drop=0.6); strands(g, w, n=12, spread=0.045, rad=0.008, seed=5, wave=0.03, tipk=0.85); beard(f[0], w, 0.16, 150, seed=6, wave=0.02, drop=0.5)
        hood(br, None, open_=(0.335, 0.52), z=1.76, peak=0.40, width=0.49, seed=19, wrinkle=0.035, hem=1.0)
    placed(face, (0, 0.05, 1.12), (0.12, 0, 0.0), 1.2)
    cloak(cl, top=(0.42, 0.36, 1.08), shoulders=(1.06, 0.60, 0.62), bottom=(1.6, 1.05, -2.4), seed=71, fold=0.14, y=0.06)
    for s in (-1, 1): sleeve(cl, darkgold(), [(s * 0.76, 0.05, 0.42), (s * 1.20, -0.48, -0.30), (s * 0.84, -1.04, 0.32), (s * 0.28, -1.22, 0.60)], [0.24, 0.32, 0.27, 0.29], seed=s + 27, fold=0.17, droop=0.9)
    def bell():
        lathe([(0.0, 1.62), (0.28, 1.62), (0.5, 1.55), (0.66, 1.36), (0.72, 1.1), (0.76, 0.6), (0.84, 0.1), (0.98, -0.4), (1.2, -0.85), (1.42, -1.12), (1.46, -1.22), (1.40, -1.3), (1.28, -1.27), (1.1, -0.9)], bronze, 128)
        for z, r, w in ((1.18, 0.735, 0.035), (1.04, 0.745, 0.02), (-0.36, 0.975, 0.03), (-0.5, 1.03, 0.045), (-0.98, 1.30, 0.045)): tube([(r * math.cos(t), r * math.sin(t), z) for t in np.linspace(0, 2 * pi, 97)], w, gold(), 10)
        for i in range(8): a = -pi / 2 + i * pi / 4; gem_star(4, 0.36, 0.11, 0.09, gold(), at=(0.80 * math.cos(a), 0.80 * math.sin(a), 0.36), rot=(-0.12, 0, a + pi / 2), long=0.26)
        tube([(0, 0, z) for z in np.linspace(1.5, 3.3, 12)], [0.16, 0.12, 0.12, 0.16], mat("bellgrip", "#6a4424", "#2a180c", rough=0.6, scale=4, bump=0.4, edge="#c89058"), 18); ball((0, 0, 3.35), 0.20, gold(), seg=24); ball((0.1, 0, -1.40), (0.26, 0.26, 0.29), iron_, seg=32)
    B = AT((0, -1.46, -0.16)); group(new_objects(bell), B, (0, 0.06, 0), 0.36)
    for s in (-1, 1): gauntlet(mat("tollskin", "#c89878", "#a87858", rough=0.55, scale=5, bump=0.15, sss=0.2, dirt=0.8), None, B + (0.05, 0, 0.78 + 0.12 * s), (0.06, 0, 1), (s * 0.8, -1.0, 0.0), side=s, scale=0.80, grip=0.13)
    lights(880, "#fff0d4", "#ffc868", "#ffe4b0"); light((0, -4, 1.2), (0, 0, 1.75), 45, "#ffe0b0", 1.0)
    sub = shoot(1.0, ink=0.5, inkcol="#140c08")
    img = backdrop(36, [], soft=6, dim=0.62); img = screen(img, glow(0.5, 0.28, 0.45, "#ffd890", 0.35) + rays(0.62, -0.2, "#fff0c8", 0.6, 24, 6, 0.6, 2.4, 1.4)); a = project(tuple(B))
    img = put(img, sub)
    for r_, k in ((0.24, 0.45), (0.34, 0.34), (0.45, 0.24), (0.57, 0.15)): img = screen(img, tint(ring(a[0], a[1], r_, 0.005) * k, "#ffe9a8"))
    img = screen(img, sparks(60, (0, 0, 1, 1), "#ffe9a0", (1.5, 5), 0.9, 4)); finish(img, "toll", focus=(0.5, 0.36))

def orrin():
    stage((0, -13, 1.35), (0, 0, 1.45), 114)
    world(31, 0.8)
    st = mat("watchsteel", "#c4c4c8", "#646a74", rough=0.32, metal=1.0, scale=5, bump=0.25, edge="#ffffff", dirt=1.0); cape = mat("watchcape", "#4c5a72", "#1a2230", rough=0.85, scale=3, bump=0.35, edge="#a8b8d0", edgek=0.35, dirt=1.0, weave=8)
    stone = mat("watchstone", "#b8a88c", "#6a5c48", rough=0.9, scale=2.5, bump=0.7, edge="#fff0cc", dirt=1.0, cracks=0.7, crack_scale=0.8, crack_w=0.02)
    def face():
        f = head(male=0.25, age=1.0, skin="#d8ac90", lip="#9c5c50", iris="#5a7a94", browcol="#c8c4c0", smile=-0.1, frown=0.8, lash=0.35, wide=0.9)
        w = hairmat("watchhair", "#8c8c90", "#fafaff"); scalp(mat("watchscalp", "#94949a", "#5a5a60", rough=0.7, scale=20, bump=0.4), 2.10)
        g = grow(f[0], lambda x, y, z: hairline(x, y, z, 2.10), lambda p, t: (p[0] * 2.0 + 0.5, 0.35 - 0.3 * t, 0.10 - 0.9 * t), 300, 0.55, seed=3, lift=0.16, drop=0.9); strands(g, w, n=12, spread=0.045, rad=0.0085, seed=4, wave=0.03)
    placed(face, (0, 0.05, 1.12), (0, 0, 0.16), 1.22, (0, 0, -0.05))
    def body():
        cuirass(st, darkgold(), lambda x, z: star2(x, z, (0, 0.42), 0.32, 0.24), gold(), chest=0.90); collar(st, darkgold(), 2)
        for s in (-1, 1): pauldron(s, (s * 0.96, 0, 0.68), st, darkgold(), r=(0.58, 0.56, 0.52), n=4, tilt=0.45, point=0.12, ridge=0.08, span=2.2)
        cloak(cape, top=(0.55, 0.42, 1.02), shoulders=(1.22, 0.62, 0.80), bottom=(2.1, 1.2, -2.4), seed=81, fold=0.15, gap=0.95, y=0.26)
        furband([(-0.88, -0.34, 0.90), (-0.96, 0.12, 1.06), (-0.55, 0.45, 1.18), (0, 0.55, 1.22), (0.55, 0.45, 1.18), (0.96, 0.12, 1.06), (0.88, -0.34, 0.90)], hairmat("watchfur", "#5c5248", "#d8ccb8"), 560, 0.28, seed=2, width=0.14)
        arm(st, darkgold(), (-1.08, 0, 0.5), (-1.48, -0.40, -0.36), (-1.10, -1.10, 0.02)); arm(st, darkgold(), (1.08, 0, 0.5), (1.50, -0.35, -0.20), (1.18, -1.10, 0.34))
    turned(body, -0.14)
    H = AT((-1.08, -1.25, 0.05)); up = AT((-0.05, 0, 1.0)); up /= np.linalg.norm(up); tube([H + up * t for t in np.linspace(-2, 2.35, 14)], 0.048, mat("haft", "#8a5a30", "#3a2010", rough=0.6, scale=4, bump=0.5, stretch=(4, 4, 0.6), edge="#e0a868"), 14)
    blade(H + up * 2.25, H + up * 3.15, 0.14, 0.06, st, tipk=0.62); ball(H + up * 2.25, (0.09, 0.09, 0.08), gold(), seg=18); gauntlet(st, darkgold(), H, up, (-1.55, -0.5, -0.35), side=-1, scale=0.95)
    # The lantern of the watch.
    L_ = AT((1.04, -1.36, 0.14)); K = L_ + AT((0, 0, 0.36)); gauntlet(st, darkgold(), K, (1, 0, 0.0), (1.12, -0.4, -0.45), side=1, scale=0.90, grip=0.14)
    tube([L_ + (0.17 * math.cos(a), 0, 0.10 + 0.27 * math.sin(a)) for a in np.linspace(0, pi, 20)], 0.016, iron(), 8); lathe([(0.0, 0.18), (0.05, 0.16), (0.17, 0.06), (0.21, 0.02), (0.20, 0.0)], iron(), 6, False).location = L_; lathe([(0.0, -0.46), (0.19, -0.46), (0.20, -0.42), (0.18, -0.40)], iron(), 6, False).location = L_
    for i in range(6): a = i * pi / 3; tube([L_ + (0.18 * math.cos(a), 0.18 * math.sin(a), 0.01), L_ + (0.18 * math.cos(a), 0.18 * math.sin(a), -0.43)], 0.014, iron(), 6)
    ball(L_ + (0, 0, -0.21), (0.11, 0.11, 0.16), shine("lamp", "#ffb850", 2.4), seg=20); light(L_ + (-0.1, -0.35, -0.1), (0, 0, 0), 32, "#ffb050", 0.15, "POINT")
    r = np.random.default_rng(3)
    for i in range(-3, 4):                    # the wall behind her
        x = i * 1.55 + 0.35
        for k in range(3): box((x + r.uniform(-0.02, 0.02), 2.6, -0.1 + 0.42 * k), (0.95, 0.8, 0.40), stone, bevel=0.05)
    for k in range(5): box((-3.2 + 1.6 * k, 2.6, -0.62), (1.57, 0.9, 0.55), stone, bevel=0.05)
    lights(880, "#fff0dc", "#ffc070", "#b8d0ff")
    sub = shoot(1.0, ink=0.5, inkcol="#10100f")
    img = backdrop(31, [(0.62, 0.45, 0.34, 0.45)], soft=6, dim=0.72, grade="#a49cb0"); img = screen(img, glow(0.75, 0.42, 0.5, "#ffb868", 0.45) + rays(0.95, 0.4, "#ffe0a8", 0.4, 24, 6)); img = put(img, sub); a = project(tuple(L_ + (0, 0, -0.2)))
    img = screen(img, glow(a[0], a[1], 0.06, "#fff0c0", 0.7) + glow(a[0], a[1], 0.18, "#ffa040", 0.45)); img = screen(img, sparks(50, (0, 0, 1, 1), "#ffe9c0", (1.5, 4), 0.8, 4)); finish(img, "orrin", focus=(0.5, 0.36))

def vane():
    stage((0, -13, 1.35), (0, 0, 1.45), 116)
    world(36, 0.7, "#c8c4e0")
    st = mat("hallsteel", "#9c9aa8", "#403e4c", rough=0.36, metal=1.0, scale=4, bump=0.4, edge="#f4f0ff", dirt=1.0); cape = mat("hallcape", "#4a3060", "#180c24", rough=0.85, scale=3, bump=0.35, edge="#a888c8", edgek=0.4, dirt=1.0, weave=8); trim = mat("hallbrass", "#a88850", "#4c3818", rough=0.42, metal=1.0, scale=5, bump=0.3, edge="#f8e0a8", dirt=1.0); lea = leather()
    def face():
        f = head(male=1.0, age=0.75, skin="#c49a80", lip="#86564a", iris="#8a9ab0", browcol="#4a4440", smile=-0.35, frown=0.9, lash=0.45, stubble=0.55)
        v = verts(f[0]); ca = f[0].data.color_attributes["Col"]; q = np.empty(len(v) * 4, np.float32); ca.data.foreach_get("color", q); q = q.reshape(-1, 4)      # an old scar
        k = smooth(0.014, 0.005, np.abs(v[:, 0] + 0.155 + 0.22 * (v[:, 2] - 1.72) + 0.008 * np.sin(v[:, 2] * 60))) * smooth(1.46, 1.50, v[:, 2]) * smooth(2.03, 1.98, v[:, 2]) * (v[:, 1] < -0.1); q[:, :3] = q[:, :3] * (1 - 0.8 * k[:, None]) + AT(lin("#f0c0b0")[:3]) * 0.8 * k[:, None]; ca.data.foreach_set("color", q.astype(np.float32).ravel())
        w = hairmat("hallhair", "#3c3836", "#b0a8a4"); scalp(mat("hallscalp", "#4a4644", "#242220", rough=0.8, scale=24, bump=0.5), 2.10)
        g = grow(f[0], lambda x, y, z: hairline(x, y, z, 2.10), lambda p, t: (p[0] * 0.8, 1.0, 0.30), 380, 0.20, seed=3, lift=0.30, drop=0.2); strands(g, w, n=10, spread=0.04, rad=0.008, seed=4, wave=0.015)
        g = grow(f[0], lambda x, y, z: (y < -0.33) & (z > 1.500) & (z < 1.550) & (np.abs(x) < 0.09), lambda p, t: (math.copysign(1.0, p[0]), -0.30 + 0.5 * t, -0.35 - 0.9 * t), 90, 0.30, seed=8, drop=0.8); strands(g, w, n=9, spread=0.018, rad=0.0075, seed=9, wave=0.01)
        patch = Clay((-0.32, -0.55, 1.60), (0.0, -0.10, 1.95), 0.008); d = np.maximum(np.maximum(patch.ell((-0.142, -0.262, 1.768), (0.128, 0.130, 0.108)), patch.y + 0.24), 0.0 - 9.0); patch.mesh(d, mat("patch", "#241c1e", "#0c080a", rough=0.5, scale=8, bump=0.3, edge="#8a7470"), 1)
        tube(spline([(-0.215, -0.330, 1.83), (-0.05, -0.405, 1.93), (0.16, -0.365, 2.03), (0.33, -0.12, 2.10)], 24), 0.012, lea, 6); tube(spline([(-0.24, -0.30, 1.76), (-0.33, -0.12, 1.77), (-0.36, 0.1, 1.80)], 14), 0.012, lea, 6)
    placed(face, (0, 0.05, 1.12), (0.04, 0, -0.20), 1.2)
    def body():
        cuirass(st, trim, None, chest=0.94); collar(st, trim, 2)
        gem_star(4, 0.20, 0.06, 0.05, trim, at=(-0.36, -0.66, 0.52)); 
        for i in range(3): tube([(-0.50 + 0.14 * i, -0.68 + 0.015 * i, 0.26), (-0.50 + 0.14 * i, -0.70 + 0.015 * i, 0.10)], 0.028, trim, 8)
        for s in (-1, 1): pauldron(s, (s * 0.98, 0, 0.68), st, trim, r=(0.60, 0.58, 0.52), n=4, tilt=0.45, point=0.10, ridge=0.10, span=2.2)
        cloak(cape, top=(0.55, 0.42, 1.02), shoulders=(1.22, 0.62, 0.80), bottom=(2.1, 1.2, -2.4), seed=91, fold=0.15, gap=0.95, y=0.26, tatter=0.35)
        tube(spline([(0.80, -0.40, 0.84), (0.1, -0.78, 0.22), (-0.62, -0.55, -0.62)], 24), 0.05, lea, 8)
        for s in (-1, 1): arm(st, trim, (s * 1.08, 0, 0.5), (s * 1.46, -0.42, -0.52), (s * 0.72, -1.08, -0.42))
    turned(body, 0.14)
    # Both hands on the pommel of a planted sword.
    H = AT((0.0, -1.32, -0.42)); tube([(0, -1.32, z) for z in np.linspace(-1.4, -0.08, 14)], [0.052 + 0.010 * (i % 2) for i in range(14)], lea, 16); ball((0, -1.32, 0.02), 0.12, trim, seg=24)
    for s, z in ((-1, -0.22), (1, -0.46)): gauntlet(st, trim, (0, -1.32, z), (0, 0, 1), (s * 1.45, -0.5, z - 0.08), side=s, scale=0.92)
    lights(820, "#f0ecff", "#a8a0ff", "#ffd8a0")
    sub = shoot(1.0, ink=0.5, inkcol="#0c0a12")
    img = backdrop(36, [], soft=6, dim=0.40, sat=0.5, grade="#9088c0"); img = screen(img, glow(0.5, 0.30, 0.42, "#8078c0", 0.45) + rays(0.62, -0.2, "#d8d4ff", 0.5, 24, 6, 0.6, 2.4, 1.4)); img = put(img, sub)
    img = screen(img, sparks(80, (0, 0, 1, 1), "#d8d8f0", (1.5, 5), 0.8, 4)); finish(img, "vane", focus=(0.5, 0.36))

PICTURES = [king, hero_suns, hero_tides, hero_leaves, hero_stars, corvane, weaver, crane, finch, rook, hob, wick, brannoc, toll, orrin, vane]
if __name__ == "__main__":
    want = [a for a in ARGS if not a.startswith("--")]
    for f in PICTURES:
        if not want or f.__name__ in want:
            f(); print("painted", f.__name__, flush=True)
