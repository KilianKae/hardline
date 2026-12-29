"""Paint box for tools/gen_frontline_specials.py: modelling helpers, one Cycles shot with drawn
contours, and the 2D work around it (backdrops, glow, fire, haze, brush pass). Runs inside Blender."""
import math, os, struct, sys, zlib
import bpy
import numpy as np
from mathutils import Vector, Matrix, noise as mnoise

HERE = os.path.dirname(os.path.abspath(__file__))
CARDS = os.path.join(HERE, "..", "assets", "frontline", "cards")
W = 768                                         # a multiple of 256
SAMPLES = 40
TMP = "/tmp"
rng = np.random.default_rng(7)

# ---------------------------------------------------------------- 2D

def hexc(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)], np.float32)

def lin(c):
    c = hexc(c) if isinstance(c, str) else np.array(c, np.float32)
    return tuple(float(x) for x in np.where(c < 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)) + (1.0,)

def _box(a, r, ax):
    a = np.moveaxis(a, ax, 0)
    n = a.shape[0]
    p = np.concatenate([np.repeat(a[:1], r + 1, 0), a, np.repeat(a[-1:], r, 0)], 0)
    c = np.cumsum(p, 0, dtype=np.float64)
    out = (c[2 * r + 1:2 * r + 1 + n] - c[:n]) / (2 * r + 1)
    return np.moveaxis(out.astype(np.float32), 0, ax)

def blur(a, s):
    """Gaussian blur by three box passes. s in pixels of the 1024 canvas."""
    r = int(round(s * W / 1024))
    if r < 1:
        return a
    for _ in range(3):
        a = _box(_box(a, r, 0), r, 1)
    return a

def resize(a, h, w):
    y = np.clip((np.arange(h) + 0.5) * a.shape[0] / h - 0.5, 0, a.shape[0] - 1)
    x = np.clip((np.arange(w) + 0.5) * a.shape[1] / w - 0.5, 0, a.shape[1] - 1)
    y0 = np.floor(y).astype(int); x0 = np.floor(x).astype(int)
    y1 = np.minimum(y0 + 1, a.shape[0] - 1); x1 = np.minimum(x0 + 1, a.shape[1] - 1)
    ex = (slice(None),) * 2 + (None,) * (a.ndim - 2)
    fy = (y - y0)[:, None][ex].astype(np.float32); fx = (x - x0)[None, :][ex].astype(np.float32)
    return (a[y0][:, x0] * (1 - fx) + a[y0][:, x1] * fx) * (1 - fy) + (a[y1][:, x0] * (1 - fx) + a[y1][:, x1] * fx) * fy

def grid():
    """Canvas coordinates: x right, y down, both 0..1."""
    v = (np.arange(W, dtype=np.float32) + 0.5) / W
    return np.meshgrid(v, v)

def value_noise(u, v, seed=0):
    r = np.random.default_rng(seed).random((256, 256)).astype(np.float32)
    iu = np.floor(u).astype(int); iv = np.floor(v).astype(int)
    fu = u - iu; fv = v - iv
    fu = fu * fu * (3 - 2 * fu); fv = fv * fv * (3 - 2 * fv)
    g = lambda a, b: r[b & 255, a & 255]
    return (g(iu, iv) * (1 - fu) + g(iu + 1, iv) * fu) * (1 - fv) + (g(iu, iv + 1) * (1 - fu) + g(iu + 1, iv + 1) * fu) * fv

def fbm(u, v, seed=0, oct=5):
    s = 0; a = 0.5; t = 0
    for i in range(oct):
        s = s + a * value_noise(u * 2 ** i, v * 2 ** i, seed + i * 13); t += a; a *= 0.5
    return s / t

def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

def screen(img, add):
    return 1 - (1 - np.clip(img, 0, 1)) * (1 - np.clip(add, 0, 1))

def over(img, rgba, k=1.0):
    a = rgba[..., 3:4] * k
    return img * (1 - a) + rgba[..., :3] * k

def tint(m, col):
    return m[..., None] * hexc(col)

def mix(img, col, m):
    m = np.clip(m, 0, 1)[..., None]
    return img * (1 - m) + (hexc(col) if isinstance(col, str) else col) * m

def ell(cx, cy, rx, ry, soft=1.0):
    """1 in the middle of an ellipse, 0 outside of it."""
    x, y = grid()
    d = np.sqrt(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2)
    return 1 - smooth(1 - soft, 1, d)

def glow(cx, cy, r, col, k=1.0, p=2.0):
    x, y = grid()
    d = np.hypot(x - cx, y - cy) / r
    return tint(k * np.exp(-d ** p * 2.2) , col)

def rays(cx, cy, col, k=0.5, n=26, seed=1, a0=-math.pi, a1=math.pi, reach=0.9, near=0.0):
    """Light shafts from a point. Angle 0 is right, positive is down."""
    x, y = grid()
    a = np.arctan2(y - cy, x - cx); d = np.hypot(x - cx, y - cy)
    s = value_noise(a * n / math.pi + 40, np.full_like(a, 3.5), seed) * 0.65 + value_noise(a * n * 2.7 / math.pi + 90, np.full_like(a, 8.5), seed + 1) * 0.35
    m = smooth(0.45, 0.85, s) * np.exp(-d / reach * 2.0) * smooth(near * 0.5, near + 1e-3, d)
    mid = (a0 + a1) / 2; half = (a1 - a0) / 2
    da = np.abs((a - mid + math.pi) % (2 * math.pi) - math.pi)
    if half < math.pi - 0.01:
        m = m * (1 - smooth(half * 0.6, half, da))
    return tint(blur(m * k, 3), col)

def haze(col=None, k=0.5, scale=3.0, seed=3, lo=0.4, hi=0.8, stretch=2.0, mask=None):
    x, y = grid()
    wx = fbm(x * scale, y * scale, seed + 50) * 1.2; wy = fbm(x * scale + 9, y * scale + 4, seed + 70) * 1.2
    m = smooth(lo, hi, fbm(x * scale + wx, y * scale * stretch + wy, seed)) * k
    if mask is not None:
        m = m * mask
    return m

def ring(cx, cy, r, w, ry=None, soft=0.6):
    x, y = grid()
    ry = ry or r
    d = np.sqrt(((x - cx) / r) ** 2 + ((y - cy) / ry) ** 2) - 1
    return np.exp(-(d * r / w) ** 2)

def sparks(n, box, col, size=(1.5, 5), k=1.0, seed=1, streak=0.0, angle=-1.57, spread=0.5, glowk=0.6, around=None):
    """Embers, snow and star dust. box: x0, y0, x1, y1 in canvas units; streak: length in sizes."""
    r = np.random.default_rng(seed)
    m = np.zeros((W, W), np.float32)
    for _ in range(n):
        x = r.uniform(box[0], box[2]) * W; y = r.uniform(box[1], box[3]) * W
        s = (size[0] + (size[1] - size[0]) * r.random() ** 2.5) * W / 1024
        a = angle + r.uniform(-spread, spread)
        if around:
            a = math.atan2(y / W - around[1], x / W - around[0]) + r.uniform(-0.15, 0.15)
        L = s * (1 + streak * r.random())
        R = int(L * 2 + 3); x0 = int(x); y0 = int(y)
        ya, yb, xa, xb = max(0, y0 - R), min(W, y0 + R), max(0, x0 - R), min(W, x0 + R)
        if ya >= yb or xa >= xb:
            continue
        gy, gx = np.mgrid[ya:yb, xa:xb]
        dx = gx - x; dy = gy - y
        u = dx * math.cos(a) + dy * math.sin(a); v = -dx * math.sin(a) + dy * math.cos(a)
        d = np.sqrt((u / L) ** 2 + (v / s) ** 2)
        m[ya:yb, xa:xb] = np.maximum(m[ya:yb, xa:xb], (1 - smooth(0.6, 1.15, d)) * r.uniform(0.45, 1.0))
    m = m * k
    return tint(m, col) * 1.0 + tint(blur(m, 6) * glowk, col)

def wisp(px, py, w, col, k):
    """A soft strand of light through canvas points; w and k may change along it."""
    m = np.zeros((W, W), np.float32); n = len(px); w = np.broadcast_to(w, n); k = np.broadcast_to(k, n)
    T = np.linspace(0, n - 1, n * 6); ii = np.arange(n)
    for x, y, s, q in zip(np.interp(T, ii, px) * W, np.interp(T, ii, py) * W, np.interp(T, ii, w) * W, np.interp(T, ii, k)):
        R = int(s * 2.5 + 2); x0 = int(x); y0 = int(y)
        ya, yb, xa, xb = max(0, y0 - R), min(W, y0 + R), max(0, x0 - R), min(W, x0 + R)
        if ya >= yb or xa >= xb:
            continue
        gy, gx = np.mgrid[ya:yb, xa:xb]
        m[ya:yb, xa:xb] = np.maximum(m[ya:yb, xa:xb], q * np.exp(-((gx - x) ** 2 + (gy - y) ** 2) / (s * s + 0.5)))
    return tint(m, col) + tint(blur(m, 14) * 0.7, col)

def leaves(n, box, cols, size=(9, 26), seed=1, soft=0.0):
    """Drifting leaves or petals as RGBA."""
    r = np.random.default_rng(seed)
    out = np.zeros((W, W, 4), np.float32)
    for _ in range(n):
        x = r.uniform(box[0], box[2]) * W; y = r.uniform(box[1], box[3]) * W
        L = r.uniform(*size) * W / 1024; q = L * r.uniform(0.25, 0.55); a = r.uniform(0, 6.28)
        R = int(L + 3); x0 = int(x); y0 = int(y)
        ya, yb, xa, xb = max(0, y0 - R), min(W, y0 + R), max(0, x0 - R), min(W, x0 + R)
        if ya >= yb or xa >= xb:
            continue
        gy, gx = np.mgrid[ya:yb, xa:xb]
        dx = gx - x; dy = gy - y
        u = (dx * math.cos(a) + dy * math.sin(a)) / L; v = (-dx * math.sin(a) + dy * math.cos(a)) / q
        v = v + 0.35 * u * u
        m = 1 - smooth(0.85, 1.05, np.abs(v) / np.maximum(0.02, (1 - u * u)) )
        m = m * (np.abs(u) < 1)
        c = hexc(cols[int(r.integers(len(cols)))]) * r.uniform(0.7, 1.15)
        sh = np.clip(0.85 + 0.35 * np.sign(v - 0.08) , 0.4, 1.2)[..., None] * c
        o = out[ya:yb, xa:xb]
        o[..., :3] = o[..., :3] * (1 - m[..., None]) + sh * m[..., None]
        o[..., 3] = o[..., 3] * (1 - m) + m
    return blur(out, soft) if soft else out

FIRE = [(0.0, "#000000"), (0.18, "#3a0a02"), (0.38, "#a82606"), (0.58, "#f0690f"), (0.76, "#ffb02e"), (0.92, "#ffe98a"), (1.0, "#fffbe0")]
ICE = [(0.0, "#000000"), (0.2, "#03183a"), (0.42, "#0b4f94"), (0.62, "#2f9fe0"), (0.8, "#8fe0ff"), (1.0, "#f2fdff")]
GREEN = [(0.0, "#000000"), (0.2, "#0c2a05"), (0.42, "#2f7a12"), (0.62, "#7fd22c"), (0.8, "#d2ff7a"), (1.0, "#fbffe0")]
GOLD = [(0.0, "#000000"), (0.2, "#2e1804"), (0.42, "#8f5a12"), (0.62, "#e2a336"), (0.8, "#ffe08a"), (1.0, "#fffbe6")]

def ramp(m, stops):
    xs = [s[0] for s in stops]; cs = np.array([hexc(s[1]) for s in stops])
    return np.stack([np.interp(m, xs, cs[:, i]) for i in range(3)], -1).astype(np.float32)

def flames(cx, base, width, height, seed=1, stops=FIRE, k=1.0, lean=0.0, tongues=5, detail=1.0):
    """Painted fire: a few licking tongues bent by rising noise. Screen it on the picture."""
    x, y = grid()
    h = (base - y) / height                       # 0 at the ground, 1 at the tip
    hh = np.clip(h, 0, 1.4)
    f = 5.0 * detail
    n1 = fbm(x * f / 1.0 + seed * 3.1, y * f * 0.75 + seed, seed, 3) - 0.5
    n2 = fbm(x * f * 2.6 + seed, y * f * 1.5 + 7, seed + 5, 3) - 0.5
    xx = x + (n1 * 0.55 + n2 * 0.20) * width * (0.25 + hh) - lean * hh * hh * width
    m = np.ones_like(x)
    r = np.random.default_rng(seed)
    for i in range(tongues):
        t = (i + 0.5) / tongues * 2 - 1 if tongues > 1 else 0.0
        c = cx + (t * 0.42 + r.uniform(-0.2, 0.2) / tongues) * width; tall = (1 - 0.55 * abs(t) ** 1.3) * r.uniform(0.6, 1.08); w = width * r.uniform(0.75, 1.15) / (tongues ** 0.62) * 0.62
        q = hh / tall
        prof = np.sqrt(np.clip(q * 4 + 0.35, 0, 1)) * np.clip(1 - q, 0, 1) ** 0.72
        d = np.abs(xx - c) / (w * prof + 1e-4)
        m = m * (1 - 0.94 * (1 - smooth(0.0, 1.0, d)) ** 0.85 * np.clip(1.12 - 0.5 * q, 0, 1) * (q < 1))
    m = (1 - m) * smooth(-0.10, 0.02, h) * (0.92 + 0.5 * n2)
    m = blur(np.clip(m, 0, 1), 1.5)
    return ramp(np.clip(m * k, 0, 1), stops)

def load_card(i):
    im = bpy.data.images.load(os.path.join(CARDS, "card_%d.png" % i), check_existing=False)
    w, h = im.size
    a = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(a); bpy.data.images.remove(im)
    return a.reshape(h, w, 4)[::-1, :, :3].copy()

def backdrop(card, holes=(), flip=False, soft=6.0, dim=0.8, sat=1.0, zoom=1.0, off=(0, 0), grade=None):
    """The scenery of a painted card. holes: ellipses (cx, cy, rx, ry) to paint out, in canvas units."""
    a = resize(load_card(card), W, W)
    if flip:
        a = a[:, ::-1]
    if holes:
        m = np.ones((W, W), np.float32)
        for e in holes:
            m = m * (1 - ell(*e, soft=0.25))
        fill = np.zeros_like(a); have = np.zeros((W, W), np.float32)
        for s in (12, 30, 70, 150, 300):          # nearest scenery first, then wider and wider
            q = blur(m, s); c = blur(a * m[..., None], s) / np.maximum(q, 1e-4)[..., None]
            t = np.clip(q * 6, 0, 1) * (1 - have)
            fill += c * t[..., None]; have += t
        fill /= np.maximum(have, 1e-4)[..., None]
        a = a * m[..., None] + fill * (1 - m[..., None])
    if zoom != 1.0 or off != (0, 0):
        n = int(W / zoom); x0 = int(np.clip((W - n) / 2 + off[0] * W, 0, W - n)); y0 = int(np.clip((W - n) / 2 + off[1] * W, 0, W - n))
        a = resize(a[y0:y0 + n, x0:x0 + n], W, W)
    a = blur(a, soft)
    g = a.mean(-1, keepdims=True)
    a = np.clip(g + (a - g) * sat, 0, 1) * dim
    if grade is not None:
        a = a * hexc(grade) * 1.6
    return np.clip(a, 0, 1)

def png(path, a):
    a = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)
    h, w = a.shape[:2]
    raw = b"".join(b"\0" + a[i].tobytes() for i in range(h))
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw, 9)) + ch(b"IEND", b""))

def kuwahara(a, r):
    """Brush pass: every pixel takes the calmest of eight overlapping neighbourhoods."""
    r = max(1, int(round(r * W / 1024))); pad = 3 * r
    a = np.pad(a, ((pad, pad), (pad, pad), (0, 0)), "edge")
    L = a.mean(-1, keepdims=True)
    q = np.concatenate([a, L * L, L], -1)
    m = _box(_box(q, r, 0), r, 1)
    num = 0; den = 0
    for i in range(8):
        t = i * math.pi / 4 + 0.35
        dx = int(round(math.cos(t) * r * 1.25)); dy = int(round(math.sin(t) * r * 1.25))
        s = np.roll(m, (dy, dx), (0, 1))
        var = np.maximum(s[..., 3:4] - s[..., 4:5] ** 2, 0)
        w = 1 / (1e-5 + var) ** 2.2
        num = num + s[..., :3] * w; den = den + w
    return (num / den).astype(np.float32)[pad:-pad, pad:-pad]

def finish(img, cid, out, brush=5.0, bloom=0.35, contrast=1.08, sat=1.12, vignette=0.35, warm=None, keep=0.35):
    x, y = grid()
    img = np.clip(img, 0, 1).astype(np.float32)
    # The brush drags the paint a little before it dabs it on.
    n = fbm(x * 34, y * 34, 5, 3) * 6.28 * 2
    amp = 1.3 * W / 1024
    ix = np.clip((x * W + np.cos(n) * amp).astype(int), 0, W - 1); iy = np.clip((y * W + np.sin(n) * amp).astype(int), 0, W - 1)
    img = img[iy, ix]
    p = kuwahara(img, brush)
    img = p * (1 - keep) + img * keep
    b = np.clip(img - 0.62, 0, 1) * 1.6
    img = screen(img, (blur(b, 14) * 0.6 + blur(b, 45) * 0.6) * bloom)
    g = img.mean(-1, keepdims=True)
    img = g + (img - g) * sat
    img = np.clip((img - 0.45) * contrast + 0.45, 0, 1)
    # Canvas grain and dark corners.
    img = img * (1 + (fbm(x * 90, y * 90, 9, 2)[..., None] - 0.5) * 0.10)
    d = np.hypot(x - 0.5, y - 0.47) / 0.72
    img = img * (1 - vignette * smooth(0.55, 1.05, d))[..., None]
    if warm is not None:
        img = img * (hexc(warm) * 0.4 + 0.6 + 0.12)
    k = W // 256
    s = np.clip(img, 0, 1).reshape(256, k, 256, k, 3).mean((1, 3))
    old = W
    globals()["W"] = 1024
    f = _box(_box(s, 1, 0), 1, 1)
    globals()["W"] = old
    s = np.clip(s + (s - f) * 0.55, 0, 1)
    os.makedirs(out, exist_ok=True)
    png(os.path.join(out, "card_%d.png" % cid), s)
    if TMP:
        png(os.path.join(TMP, "big_%d.png" % cid), img)

# ---------------------------------------------------------------- 3D: stage

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.render.resolution_x = sc.render.resolution_y = W   # project() needs the square picture from the start
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 6
    sc.cycles.transparent_max_bounces = 16
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    _mats.clear()

def camera(eye, look, lens=60, roll=0.0):
    sc = bpy.context.scene
    c = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(c); sc.camera = c
    c.location = eye; c.data.lens = lens
    q = (Vector(look) - Vector(eye)).to_track_quat("-Z", "Y")
    c.rotation_euler = (q.to_matrix() @ Matrix.Rotation(roll, 3, "Z")).to_euler()
    return c

def project(p):
    """World point to canvas units."""
    from bpy_extras.object_utils import world_to_camera_view
    bpy.context.view_layer.update()
    v = world_to_camera_view(bpy.context.scene, bpy.context.scene.camera, Vector(p))
    return v.x, 1 - v.y

def world(card, k=0.6, col=None, flat=None):
    """Light from all around: a painted card wrapped round the stage, so metal mirrors its colours."""
    w = bpy.data.worlds.new("w"); bpy.context.scene.world = w
    w.use_nodes = True
    nt = w.node_tree; bg = nt.nodes["Background"]
    bg.inputs[1].default_value = k
    if flat:
        bg.inputs[0].default_value = lin(flat)
        return
    e = nt.nodes.new("ShaderNodeTexEnvironment")
    e.image = bpy.data.images.load(os.path.join(CARDS, "card_%d.png" % card))
    if col:
        m = nt.nodes.new("ShaderNodeMix"); m.data_type = "RGBA"; m.blend_type = "MULTIPLY"
        m.inputs[0].default_value = 1; m.inputs[7].default_value = lin(col)
        nt.links.new(e.outputs[0], m.inputs[6]); nt.links.new(m.outputs[2], bg.inputs[0])
    else:
        nt.links.new(e.outputs[0], bg.inputs[0])

def light(at, to, power, col, size=1.0, kind="AREA"):
    d = bpy.data.lights.new("l", kind); d.energy = power; d.color = lin(col)[:3]
    if kind == "AREA":
        d.size = size; d.shape = "DISK"
    elif kind == "POINT":
        d.shadow_soft_size = size
    o = bpy.data.objects.new("l", d); bpy.context.scene.collection.objects.link(o)
    o.location = at
    o.rotation_euler = (Vector(to) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    o.visible_camera = False
    return o

# ---------------------------------------------------------------- 3D: materials

_mats = {}

def mat(name, a, b=None, rough=0.6, metal=0.0, scale=3.0, bump=0.25, edge=None, edgek=0.6, emit=None, emitk=0.0,
        stretch=(1, 1, 1), dirt=0.5, sss=0.0, coat=0.0, detail=6.0, cracks=0.0, crack_emit=None, crack_scale=2.0, crack_w=0.03, weave=0.0, glowlow=None):
    """A worn, mottled surface: two tones by noise, dark hollows, bright worn edges, bump."""
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; N = nt.nodes; Lk = nt.links.new
    p = N["Principled BSDF"]
    tc = N.new("ShaderNodeTexCoord"); mp = N.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = stretch
    Lk(tc.outputs["Object"], mp.inputs[0])
    n = N.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = detail; n.inputs["Roughness"].default_value = 0.62; n.inputs["Distortion"].default_value = 0.6
    Lk(mp.outputs[0], n.inputs["Vector"])
    r = N.new("ShaderNodeValToRGB")
    r.color_ramp.elements[0].position = 0.35; r.color_ramp.elements[1].position = 0.68
    r.color_ramp.elements[0].color = lin(b or a); r.color_ramp.elements[1].color = lin(a)
    Lk(n.outputs["Fac"], r.inputs[0])
    col = r.outputs[0]
    def mixc(fac, c0, c1, mode="MIX", amt=1.0):
        x = N.new("ShaderNodeMix"); x.data_type = "RGBA"; x.blend_type = mode
        if fac is None: x.inputs[0].default_value = amt
        else: Lk(fac, x.inputs[0])
        for s, c in ((6, c0), (7, c1)):
            if isinstance(c, (tuple, list)): x.inputs[s].default_value = c
            else: Lk(c, x.inputs[s])
        return x.outputs[2]
    geo = N.new("ShaderNodeNewGeometry")
    def rng_(src, lo, hi, k=1.0):
        x = N.new("ShaderNodeMapRange"); x.inputs[1].default_value = lo; x.inputs[2].default_value = hi; x.inputs[3].default_value = 0; x.inputs[4].default_value = k
        x.interpolation_type = "SMOOTHSTEP"
        Lk(src, x.inputs[0]); return x.outputs[0]
    if dirt:
        ao = N.new("ShaderNodeAmbientOcclusion"); ao.inputs["Distance"].default_value = 0.25; ao.samples = 6
        inv = N.new("ShaderNodeMath"); inv.operation = "SUBTRACT"; inv.inputs[0].default_value = 1; Lk(ao.outputs["AO"], inv.inputs[1])
        ml = N.new("ShaderNodeMath"); ml.operation = "MULTIPLY"; ml.inputs[1].default_value = dirt * 1.4; Lk(inv.outputs[0], ml.inputs[0])
        cl = N.new("ShaderNodeClamp"); Lk(ml.outputs[0], cl.inputs[0])
        col = mixc(cl.outputs[0], col, tuple(x * 0.12 for x in lin(b or a)[:3]) + (1,))
    if edge:
        col = mixc(rng_(geo.outputs["Pointiness"], 0.51, 0.60, edgek), col, lin(edge))
    h = n.outputs["Fac"]
    if cracks:
        v = N.new("ShaderNodeTexVoronoi"); v.feature = "DISTANCE_TO_EDGE"; v.inputs["Scale"].default_value = crack_scale
        nn = N.new("ShaderNodeTexNoise"); nn.inputs["Scale"].default_value = crack_scale * 1.7
        ad = N.new("ShaderNodeVectorMath"); ad.operation = "MULTIPLY_ADD"; ad.inputs[1].default_value = (0.35,) * 3
        Lk(tc.outputs["Object"], nn.inputs["Vector"]); Lk(nn.outputs["Color"], ad.inputs[0]); Lk(tc.outputs["Object"], ad.inputs[2]); Lk(ad.outputs[0], v.inputs["Vector"])
        cr = rng_(v.outputs["Distance"], crack_w, 0.0, cracks)
        col = mixc(cr, col, tuple(x * 0.1 for x in lin(b or a)[:3]) + (1,))
        if crack_emit:
            Lk(mixc(cr, (0, 0, 0, 1), lin(crack_emit)), p.inputs["Emission Color"]); p.inputs["Emission Strength"].default_value = emitk
        sb = N.new("ShaderNodeMath"); sb.operation = "SUBTRACT"; Lk(h, sb.inputs[0]); Lk(cr, sb.inputs[1]); h = sb.outputs[0]
    if weave:
        wv = N.new("ShaderNodeTexWave"); wv.inputs["Scale"].default_value = weave; wv.inputs["Distortion"].default_value = 9; wv.inputs["Detail"].default_value = 4; wv.inputs["Detail Scale"].default_value = 1.6
        Lk(mp.outputs[0], wv.inputs["Vector"])
        sb = N.new("ShaderNodeMath"); sb.operation = "MULTIPLY_ADD"; sb.inputs[1].default_value = 0.8; Lk(wv.outputs["Fac"], sb.inputs[0]); Lk(h, sb.inputs[2]); h = sb.outputs[0]
        col = mixc(rng_(wv.outputs["Fac"], 0.35, 0.0, 0.5), col, tuple(x * 0.25 for x in lin(b or a)[:3]) + (1,))
    bp = N.new("ShaderNodeBump"); bp.inputs["Strength"].default_value = bump; bp.inputs["Distance"].default_value = 0.08
    Lk(h, bp.inputs["Height"]); Lk(bp.outputs[0], p.inputs["Normal"])
    Lk(col, p.inputs["Base Color"])
    p.inputs["Roughness"].default_value = rough; p.inputs["Metallic"].default_value = metal
    p.inputs["Coat Weight"].default_value = coat
    if sss:
        p.inputs["Subsurface Weight"].default_value = sss; p.inputs["Subsurface Scale"].default_value = 0.3
    if emit and not crack_emit:
        p.inputs["Emission Color"].default_value = lin(emit); p.inputs["Emission Strength"].default_value = emitk
    _mats[name] = m
    return m

def shine(name, col, k=5.0):
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    e = nt.nodes.new("ShaderNodeEmission"); e.inputs[0].default_value = lin(col); e.inputs[1].default_value = k
    o = nt.nodes.new("ShaderNodeOutputMaterial"); nt.links.new(e.outputs[0], o.inputs[0])
    _mats[name] = m
    return m

def painted(name, rough=0.6, metal=0.0, emitk=0.0, bump=0.0, coat=0.0, trans=0.0):
    """Takes its colour from the mesh's own 'Col' vertex colours; emitk makes the paint glow by its alpha."""
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; p = nt.nodes["Principled BSDF"]
    a = nt.nodes.new("ShaderNodeVertexColor"); a.layer_name = "Col"
    nt.links.new(a.outputs[0], p.inputs["Base Color"])
    p.inputs["Roughness"].default_value = rough; p.inputs["Metallic"].default_value = metal; p.inputs["Coat Weight"].default_value = coat
    if emitk:
        nt.links.new(a.outputs[0], p.inputs["Emission Color"])
        q = nt.nodes.new("ShaderNodeMath"); q.operation = "MULTIPLY"; q.inputs[1].default_value = emitk
        nt.links.new(a.outputs[1], q.inputs[0]); nt.links.new(q.outputs[0], p.inputs["Emission Strength"])
    if bump:
        n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 6; n.inputs["Detail"].default_value = 6
        b = nt.nodes.new("ShaderNodeBump"); b.inputs["Strength"].default_value = bump; b.inputs["Distance"].default_value = 0.08
        nt.links.new(n.outputs[0], b.inputs["Height"]); nt.links.new(b.outputs[0], p.inputs["Normal"])
    _mats[name] = m
    return m

# ---------------------------------------------------------------- 3D: shapes

def obj(name, verts, faces, m=None, smooth_=True, cols=None):
    me = bpy.data.meshes.new(name); me.from_pydata([tuple(map(float, v)) for v in verts], [], faces); me.validate(); me.update()
    if smooth_:
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    if cols is not None:
        c = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        c.data.foreach_set("color", np.asarray(cols, np.float32).ravel())
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    if m:
        me.materials.append(m)
    return o

def loft(rings, m=None, closed=True, caps=False, smooth_=True, cols=None):
    """Skin over rings of points; every ring has the same number of points."""
    R = np.asarray(rings, float); k, n = R.shape[:2]
    f = []
    for i in range(k - 1):
        for j in range(n if closed else n - 1):
            q = (j + 1) % n
            f.append((i * n + j, i * n + q, (i + 1) * n + q, (i + 1) * n + j))
    if caps:
        f.append(tuple(range(n))[::-1]); f.append(tuple((k - 1) * n + j for j in range(n)))
    return obj("loft", R.reshape(-1, 3), f, m, smooth_, None if cols is None else np.asarray(cols).reshape(-1, 4))

def lathe(prof, m=None, seg=64, smooth_=True):
    a = np.linspace(0, 2 * math.pi, seg, endpoint=False)
    return loft([[(r * math.cos(t), r * math.sin(t), z) for t in a] for r, z in prof], m, smooth_=smooth_)

def tube(pts, rad, m=None, seg=10, wob=0.0, seed=0):
    """A round limb through points. rad: one radius or one per point."""
    P = np.asarray(pts, float)
    r = np.full(len(P), rad, float) if np.isscalar(rad) else np.interp(np.linspace(0, 1, len(P)), np.linspace(0, 1, len(rad)), rad)
    T = np.gradient(P, axis=0); T /= np.linalg.norm(T, axis=1, keepdims=True) + 1e-9
    up = np.array([0, 0, 1.0]) if abs(T[0][2]) < 0.9 else np.array([1.0, 0, 0])
    rings = []
    u = np.cross(T[0], up); u /= np.linalg.norm(u)
    for i in range(len(P)):
        u = u - T[i] * np.dot(u, T[i]); u /= np.linalg.norm(u) + 1e-9
        v = np.cross(T[i], u)
        ring_ = []
        for j in range(seg):
            a = j * 2 * math.pi / seg
            q = r[i]
            if wob:
                d = P[i] + (u * math.cos(a) + v * math.sin(a)) * r[i]
                q *= 1 + wob * mnoise.noise(Vector(d * 2.2 / max(0.15, r.max()) * 0.25 + seed))
            ring_.append(P[i] + (u * math.cos(a) + v * math.sin(a)) * q)
        rings.append(ring_)
    return loft(rings, m, caps=True)

def spline(ctrl, n=40):
    """Smooth curve through control points (Catmull-Rom)."""
    C = np.asarray(ctrl, float); C = np.vstack([2 * C[0] - C[1], C, 2 * C[-1] - C[-2]])
    out = []
    k = len(C) - 3
    for t in np.linspace(0, k - 1e-6, n):
        i = int(t); u = t - i; a, b, c, d = C[i:i + 4]
        out.append(0.5 * (2 * b + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (3 * b - a - 3 * c + d) * u ** 3))
    return np.array(out)

def ball(at, r, m=None, rot=(0, 0, 0), seg=48):
    r = (r, r, r) if np.isscalar(r) else r
    prof = [(math.sin(t), -math.cos(t)) for t in np.linspace(0.001, math.pi - 0.001, seg // 2)]
    o = lathe(prof, m, seg)
    o.location = at; o.scale = r; o.rotation_euler = rot
    return o

def cap(a, b, ra, rb, m=None):
    """A limb with round ends."""
    a = np.array(a, float); b = np.array(b, float); L = np.linalg.norm(b - a); d = (b - a) / L
    P = []; R = []
    for t in np.linspace(math.pi / 2 - 0.05, 0, 7):
        P.append(a - d * ra * math.sin(t)); R.append(ra * math.cos(t))
    for t in np.linspace(0, math.pi / 2 - 0.05, 7):
        P.append(b + d * rb * math.sin(t)); R.append(rb * math.cos(t))
    return tube(P, R, m, 20)

def box(at, size, m=None, rot=(0, 0, 0), bevel=0.03, seg=3):
    x, y, z = (s / 2 for s in size)
    v = [(i * x, j * y, k * z) for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)]
    f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    o = obj("box", v, f, m, False); o.location = at; o.rotation_euler = rot
    if bevel:
        b = o.modifiers.new("b", "BEVEL"); b.width = bevel; b.segments = seg
        o.data.polygons.foreach_set("use_smooth", [True] * 6)
    return o

def plate(outline, thick, m=None, at=(0, 0, 0), rot=(0, 0, 0), bevel=0.0, dome=0.0):
    """A flat shape drawn in x/z, given thickness in y."""
    n = len(outline)
    v = [(x, -thick / 2, z) for x, z in outline] + [(x, thick / 2, z) for x, z in outline]
    f = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))] + [(i, i + n, (i + 1) % n + n, (i + 1) % n) for i in range(n)]
    o = obj("plate", v, f, m, False); o.location = at; o.rotation_euler = rot
    recalc(o)
    if bevel:
        b = o.modifiers.new("b", "BEVEL"); b.width = bevel; b.segments = 3; b.limit_method = "ANGLE"
    return o

def recalc(o):
    import bmesh
    b = bmesh.new(); b.from_mesh(o.data); bmesh.ops.recalc_face_normals(b, faces=b.faces); b.to_mesh(o.data); b.free()

def star_shape(n, r0, r1, a0=math.pi / 2, long=None):
    out = []
    for i in range(2 * n):
        r = r0 if i % 2 == 0 else r1
        if long and i % 4 == 2:
            r = long
        a = a0 + i * math.pi / n
        out.append((r * math.cos(a), r * math.sin(a)))
    return out

def gem_star(n, r0, r1, depth, m, long=None, at=(0, 0, 0), rot=(0, 0, 0)):
    """A star with ridges, like a cut jewel."""
    s = star_shape(n, r0, r1, long=long)
    v = [(x, 0, z) for x, z in s] + [(0, -depth, 0), (0, depth, 0)]
    k = len(s)
    f = [(i, (i + 1) % k, k) for i in range(k)] + [((i + 1) % k, i, k + 1) for i in range(k)]
    o = obj("star", v, f, m, False); o.location = at; o.rotation_euler = rot; recalc(o)
    return o

def join(obs, voxel=0.04, smooth_it=4, m=None, disp=0.0, dscale=0.6, disp2=0.0, dscale2=0.15):
    """Melts shapes into one clay body, smooths it and roughens its skin."""
    dg = bpy.context.evaluated_depsgraph_get()
    V = []; F = []; k = 0
    for o in obs:
        bpy.context.view_layer.update(); e = o.evaluated_get(bpy.context.evaluated_depsgraph_get()); me = e.to_mesh()
        mw = o.matrix_world
        V += [tuple(mw @ v.co) for v in me.vertices]; F += [tuple(i + k for i in p.vertices) for p in me.polygons]; k += len(me.vertices)
        e.to_mesh_clear(); bpy.data.objects.remove(o)
    o = obj("clay", V, F, m)
    recalc(o)
    r = o.modifiers.new("r", "REMESH"); r.mode = "VOXEL"; r.voxel_size = voxel; r.use_smooth_shade = True
    if smooth_it:
        s = o.modifiers.new("s", "SMOOTH"); s.iterations = smooth_it; s.factor = 0.5
    for d, sc in ((disp, dscale), (disp2, dscale2)):
        if d:
            t = bpy.data.textures.new("n", "CLOUDS"); t.noise_scale = sc; t.noise_depth = 4
            q = o.modifiers.new("d", "DISPLACE"); q.texture = t; q.strength = d; q.mid_level = 0.5
    return bake(o)

def bake(o):
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); o.modifiers.clear(); o.data = me
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    return o

def verts(o):
    a = np.empty(len(o.data.vertices) * 3); o.data.vertices.foreach_get("co", a); return a.reshape(-1, 3)

def set_verts(o, a):
    o.data.vertices.foreach_set("co", np.asarray(a, np.float32).ravel()); o.data.update()

def group(obs, at=(0, 0, 0), rot=(0, 0, 0), scale=1.0):
    e = bpy.data.objects.new("grp", None); bpy.context.scene.collection.objects.link(e)
    for o in obs:
        if o.parent is None:
            o.parent = e
    e.location = at; e.rotation_euler = rot; e.scale = (scale,) * 3 if np.isscalar(scale) else scale
    return e

def new_objects(fn):
    """Everything fn() builds, as a list."""
    a = set(bpy.context.scene.objects); fn()
    return [o for o in bpy.context.scene.objects if o not in a]

def fur(o, m, n=6000, length=0.25, kids=30, comb=(0, 0, -0.3), rough=0.03, root=0.012, clump=0.4, group_=None, seed=1, lift=0.12):
    ps = o.modifiers.new("fur", "PARTICLE_SYSTEM").particle_system; s = ps.settings
    ps.seed = seed
    s.type = "HAIR"; s.count = n; s.hair_length = length; s.hair_step = 4
    s.child_type = "INTERPOLATED"; s.rendered_child_count = kids; s.child_percent = 2
    s.normal_factor = lift; s.object_align_factor = comb
    s.roughness_1 = rough; s.roughness_2 = rough; s.roughness_endpoint = rough * 0.5
    s.clump_factor = clump; s.root_radius = root / 0.01; s.tip_radius = 0.05; s.radius_scale = 0.01
    s.use_advanced_hair = True; s.brownian_factor = 0.03
    if m.name not in [x.name for x in o.data.materials]:
        o.data.materials.append(m)
    s.material = [x.name for x in o.data.materials].index(m.name) + 1
    if group_:
        ps.vertex_group_density = group_; ps.vertex_group_length = group_
    return ps

def hair_mat(name, root, tip, mel=None):
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; p = nt.nodes["Principled BSDF"]
    h = nt.nodes.new("ShaderNodeHairInfo"); r = nt.nodes.new("ShaderNodeValToRGB")
    r.color_ramp.elements[0].color = lin(root); r.color_ramp.elements[1].color = lin(tip); r.color_ramp.elements[0].position = 0.15
    nt.links.new(h.outputs["Intercept"], r.inputs[0])
    x = nt.nodes.new("ShaderNodeHueSaturation"); q = nt.nodes.new("ShaderNodeMapRange"); q.inputs[3].default_value = 0.65; q.inputs[4].default_value = 1.35
    nt.links.new(h.outputs["Random"], q.inputs[0]); nt.links.new(q.outputs[0], x.inputs["Value"]); nt.links.new(r.outputs[0], x.inputs["Color"])
    nt.links.new(x.outputs[0], p.inputs["Base Color"]); p.inputs["Roughness"].default_value = 0.55
    _mats[name] = m
    return m

# ---------------------------------------------------------------- the shot

def _render(path):
    sc = bpy.context.scene
    sc.render.resolution_x = sc.render.resolution_y = W; sc.render.resolution_percentage = 100
    sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_mode = "RGBA"; sc.render.image_settings.color_depth = "16"
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(path, check_existing=False)
    im.colorspace_settings.name = "Non-Color"
    a = np.empty(W * W * 4, np.float32); im.pixels.foreach_get(a); bpy.data.images.remove(im)
    return a.reshape(W, W, 4)[::-1].copy()

def tone(a, exposure=1.0):
    """Linear light to paint: soft shoulder, colours stay rich in the highlights."""
    c = np.maximum(a[..., :3], 0) * exposure
    c = np.where(c > 0.6, 0.6 + 0.4 * (1 - np.exp(-(c - 0.6) / 0.55)), c)
    over_ = np.maximum(a[..., :3] * exposure - 1.5, 0).mean(-1, keepdims=True)
    c = c + (1 - c) * (1 - np.exp(-over_ * 0.12))
    c = np.where(c < 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-6) ** (1 / 2.4) - 0.055)
    return np.concatenate([c, np.clip(a[..., 3:4], 0, 1)], -1).astype(np.float32)

def shoot(exposure=1.0, ink=0.75, inkcol="#0b0508", only=None, hide=()):
    """Renders the stage and draws dark contours where the form turns or breaks. Returns premultiplied RGBA."""
    sc = bpy.context.scene
    hidden = []
    for o in sc.objects:
        if (only is not None and o.type not in ("LIGHT", "CAMERA", "EMPTY") and o not in only) or o in hide:
            o.hide_render = True; hidden.append(o)
    a = _render(os.path.join(TMP, "beauty.exr"))
    alpha = np.clip(a[..., 3:4], 0, 1)
    t = tone(np.concatenate([a[..., :3] / np.maximum(alpha, 1e-3), alpha], -1), exposure)
    if ink > 0:
        m = bpy.data.materials.get("_nrm")
        if not m:
            m = bpy.data.materials.new("_nrm"); m.use_nodes = True
            nt = m.node_tree; nt.nodes.clear(); L = nt.links.new
            g = nt.nodes.new("ShaderNodeNewGeometry"); cd = nt.nodes.new("ShaderNodeCameraData")
            e = nt.nodes.new("ShaderNodeEmission"); o = nt.nodes.new("ShaderNodeOutputMaterial")
            s = nt.nodes.new("ShaderNodeSeparateXYZ"); c = nt.nodes.new("ShaderNodeCombineColor")
            vt = nt.nodes.new("ShaderNodeVectorTransform"); vt.vector_type = "NORMAL"; vt.convert_to = "CAMERA"
            L(g.outputs["Normal"], vt.inputs[0]); L(vt.outputs[0], s.inputs[0])
            for i in range(2):
                ad = nt.nodes.new("ShaderNodeMath"); ad.inputs[1].default_value = 1.0; L(s.outputs[i], ad.inputs[0]); L(ad.outputs[0], c.inputs[i])
            L(cd.outputs["View Distance"], c.inputs[2]); L(c.outputs[0], e.inputs[0]); L(e.outputs[0], o.inputs[0])
        vl = bpy.context.view_layer
        keep = (sc.cycles.samples, sc.cycles.use_denoising)
        vl.material_override = m; sc.cycles.samples = 6; sc.cycles.use_denoising = False
        ps = [(o, md) for o in sc.objects for md in o.modifiers if md.type == "PARTICLE_SYSTEM"]
        for _, md in ps: md.show_render = False
        n = _render(os.path.join(TMP, "normal.exr"))
        for _, md in ps: md.show_render = True
        vl.material_override = None; sc.cycles.samples, sc.cycles.use_denoising = keep
        g = 0
        for ax in (0, 1):
            for st in (1, 3):
                s1 = max(1, round(st * W / 1024))
                d = np.abs(np.roll(n, -s1, ax) - np.roll(n, s1, ax))
                g = g + (d[..., 0] + d[..., 1]) * 0.5 + np.clip(d[..., 2] - 0.05, 0, 0.3) * 3.0 + d[..., 3] * 0.9
        line = blur(smooth(0.55, 2.2, g), 1.2)
        k = (line * ink)[..., None]
        t[..., :3] = t[..., :3] * (1 - k) + hexc(inkcol) * k
        # The outer contour also grows a little outwards, so the figure stands off the backdrop.
        halo = np.clip(blur(t[..., 3], 2.0) * 1.5, 0, 1)
        t = np.concatenate([t[..., :3], t[..., 3:4]], -1)
        prem = t[..., :3] * t[..., 3:4]
        ha = np.maximum(halo * ink, t[..., 3])[..., None]
        out = np.concatenate([prem + hexc(inkcol) * (ha - t[..., 3:4]), ha], -1)
    else:
        out = np.concatenate([t[..., :3] * t[..., 3:4], t[..., 3:4]], -1)
    for o in hidden:
        o.hide_render = False
    return out.astype(np.float32)
