"""Paints the pictures of the campaign's events: the forge, the village, the drill yard, the auction, the
King's letter, the inn, the ditch and the toll bridge.
Built with the paint box of the special cards (tools/frontline_paint.py), plus what a whole room or street needs:
stones laid one by one, boards, cloth that really hangs, people in cloaks, air that fills with light, and a brush
that follows the forms. tools/gen_frontline_map.py borrows the same things for camp, merchant and shrine.

  /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/gen_frontline_scenes.py -- [names] [--draft] [--out=DIR] [--tmp=DIR]
  $GODOT --headless --path . --import

Names: forge, village, yard, auction, letter, inn, ditch, bridge. None paints all, a few minutes each.
--draft is smaller and quick. --cpu keeps off the graphics card. The default --out is assets/frontline/scenes."""
import math, os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy
import numpy as np
from mathutils import Vector, Matrix, noise as mnoise
import frontline_paint as fp
from frontline_paint import *

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = next((a[6:] for a in ARGS if a.startswith("--out=")), os.path.join(fp.HERE, "..", "assets", "frontline", "scenes"))
fp.TMP = next((a[6:] for a in ARGS if a.startswith("--tmp=")), tempfile.gettempdir())
DRAFT = "--draft" in ARGS
pi = math.pi

def r_(seed): return np.random.default_rng(seed)
def V3(*a): return np.array(a, float)

# ---------------------------------------------------------------- the stage

def stage(w=1536, samples=96, draft=1024):
    fp.W = draft if DRAFT else w; fp.SAMPLES = 20 if DRAFT else samples
    reset()
    sc = bpy.context.scene
    if "--cpu" not in ARGS:
        try:
            p = bpy.context.preferences.addons["cycles"].preferences; p.compute_device_type = "METAL"; p.refresh_devices()
            for d in p.devices: d.use = d.type == "METAL"
            sc.cycles.device = "GPU"
        except Exception as e:
            print("no graphics card:", e)
    sc.cycles.max_bounces = 5; sc.cycles.sample_clamp_indirect = 4.0

def ambient(col, k):
    world(0, k, flat=col)

def take(exposure=1.0, ink=0.55, inkcol="#0b0508"):
    """The shot, and how far away everything in it is (999 where there is nothing)."""
    sub = shoot(exposure, ink, inkcol)
    im = bpy.data.images.load(os.path.join(fp.TMP, "normal.exr"), check_existing=False); im.colorspace_settings.name = "Non-Color"
    W = fp.W; a = np.empty(W * W * 4, np.float32); im.pixels.foreach_get(a); bpy.data.images.remove(im); a = a.reshape(W, W, 4)[::-1]
    d = np.where(a[..., 3] > 0.5, a[..., 2] / np.maximum(a[..., 3], 1e-3), 999.0).astype(np.float32)
    return sub, d

def beyond(depth, d, soft=0.3):
    """1 where the picture is farther away than d: puts fire and light behind what stands in front."""
    return blur(smooth(d - soft, d + soft, depth), 1.0)[..., None]

def air(img, depth, col, near, far, k=1.0, p=1.0):
    """Distance drowns in air. col: a colour or a picture."""
    m = np.clip((depth - near) / (far - near), 0, 1) ** p * k
    c = hexc(col) if isinstance(col, str) else col
    return img * (1 - m[..., None]) + c * m[..., None]

def save(path, a, q=88):
    h, w = a.shape[:2]; a = np.concatenate([a, np.ones((h, w, 1), np.float32)], -1)
    im = bpy.data.images.new("out", w, h); im.colorspace_settings.name = "sRGB"
    im.pixels.foreach_set(np.clip(a, 0, 1)[::-1].astype(np.float32).ravel()); im.update()
    s = bpy.context.scene.render.image_settings
    s.file_format = "WEBP"; s.color_mode = "RGB"; s.quality = q; s.color_depth = "8"
    bpy.context.scene.view_settings.view_transform = "Standard"
    os.makedirs(os.path.dirname(path), exist_ok=True); im.save_render(path); bpy.data.images.remove(im)

# ---------------------------------------------------------------- the brush

def flow(img, s=5.0):
    """The way the forms run at every place: along edges, and in slow swirls where nothing happens."""
    L = blur(img.mean(-1), 1.0); gy, gx = np.gradient(L)
    a, b, c = blur(gx * gx, s), blur(gy * gy, s), blur(gx * gy, s)
    x, y = grid(); f = fbm(x * 1.7, y * 1.7, 77, 2) * 8.0
    w = 1.2e-5; a = a + w * (1 - np.cos(2 * f)) * 0.5 * 2; b = b + w * (1 + np.cos(2 * f)) * 0.5 * 2; c = c - w * np.sin(2 * f)
    t = 0.5 * np.arctan2(2 * c, a - b) + pi / 2; e = np.maximum(a + b - 2 * w, 0)
    return np.cos(t).astype(np.float32), np.sin(t).astype(np.float32), (e / (e + 6 * w)).astype(np.float32)

def drag(a, ux, uy, n, step=1.0):
    """Pulls paint along the flow, n steps to both sides."""
    W = fp.W; Y, X = np.mgrid[0:W, 0:W].astype(np.float32); out = a.astype(np.float32).copy(); tot = 1.0
    for s in (-1, 1):
        px, py = X.copy(), Y.copy(); dx, dy = ux * s, uy * s
        for i in range(n):
            px += dx * step; py += dy * step
            ix = np.clip(px + 0.5, 0, W - 1).astype(np.int32); iy = np.clip(py + 0.5, 0, W - 1).astype(np.int32)
            w = 1 - (i + 1) / (n + 1); out += a[iy, ix] * w; tot += w * 0.5
            nx, ny = ux[iy, ix], uy[iy, ix]; f = np.sign(nx * dx + ny * dy); f[f == 0] = 1; dx, dy = nx * f, ny * f
    return out / (1 + 2 * sum(1 - (i + 1) / (n + 1) for i in range(n)))

def brush(img, size=2.6, bristle=0.115, keep=0.45, bloom=0.3, contrast=1.06, sat=1.1, vig=0.35, vx=1.0, vy=1.0, cy=0.48, seed=3):
    """From render to painting: calm patches, strokes along the forms with the hairs of the brush in them,
    a crisp drawing on top, and light that spills."""
    W = fp.W; q = W / 1024; x, y = grid(); img = np.clip(img, 0, 1).astype(np.float32)
    p = kuwahara(img, size); ux, uy, busy = flow(p)
    p = drag(p, ux, uy, max(2, int(5 * q)))
    img = p * (1 - keep) + drag(img, ux, uy, max(1, int(2 * q))) * keep
    g = np.random.default_rng(seed).random((W, W)).astype(np.float32); g = blur(g, 1.1) if q > 0.9 else g
    h = drag(g, ux, uy, max(5, int(10 * q))); h = (h - blur(h, 7)); h /= h.std() + 1e-6
    h = h * smooth(0.25, 0.75, fbm(x * 9, y * 9, seed + 4, 3)) * (0.18 + 0.82 * busy)          # here a loaded brush, there a dry one
    lum = img.mean(-1); img = img * (1 + bristle * 0.35 * np.clip(h, -2.2, 2.2) * (0.35 + smooth(0.02, 0.35, lum)))[..., None]
    img = np.clip(img + (img - blur(img, 2.0)) * 0.55 + (img - blur(img, 12)) * 0.16, 0, 1)
    b = np.clip(img - 0.62, 0, 1) * 1.6; img = screen(img, (blur(b, 14) * 0.6 + blur(b, 48) * 0.6) * bloom)
    m = img.mean(-1, keepdims=True); img = m + (img - m) * sat; img = np.clip((img - 0.42) * contrast + 0.42, 0, 1)
    img = img * (1 + (fbm(x * 120, y * 120, 9, 2)[..., None] - 0.5) * 0.07)
    d = np.hypot((x - 0.5) * vx, (y - cy) * vy) / 0.72
    return np.clip(img * (1 - vig * smooth(0.5, 1.05, d))[..., None], 0, 1)

def finish_scene(img, name, **k):
    a = brush(img, **k); n = fp.W // 512 if DRAFT else fp.W / 1024
    if a.shape[0] != 1024:
        a = resize(blur(a, 0.75) if fp.W > 1024 else a, 1024, 1024)
        if fp.W > 1024:
            keep = fp.W; fp.W = 1024; a = np.clip(a + (a - blur(a, 1.0)) * 0.6, 0, 1); fp.W = keep
    save(os.path.join(OUT, name + ".webp"), a)

# ---------------------------------------------------------------- fire and light

def blaze(cx, base, w, h, seed=1, k=1.0, lean=0.0, stops=FIRE, detail=1.0, body=1.0):
    """A fire of curling sheets: each one torn out of rising noise, bent more the higher it gets."""
    x, y = grid(); out = np.zeros((fp.W, fp.W), np.float32); g = r_(seed)
    t = (base - y) / h; tt = np.clip(t, 0, 1.3)
    for i in range(4):
        s = seed * 7 + i * 31; f = 1.0 / w * detail
        wx = (fbm(x * f * 1.3 + s, y * f * 0.9 + s, s, 3) - 0.5) * 2; wx2 = (fbm(x * f * 3.4 + s, y * f * 2.2, s + 3, 3) - 0.5) * 2
        c = cx + g.uniform(-0.22, 0.22) * w * (i > 0); tall = 1.0 if i == 0 else g.uniform(0.45, 0.85); u = (x - c) / w + wx * (0.10 + 0.75 * tt) + wx2 * (0.05 + 0.22 * tt) - lean * tt ** 1.5
        q = tt / tall; edge = 0.52 * np.sqrt(np.clip(q * 5 + 0.25, 0, 1)) * np.clip(1 - q, 0, 1) ** 0.75 + 1e-4
        m = 1 - np.clip(np.abs(u) / edge, 0, 1) ** 1.6; m = m * (q < 1)
        rid = 1 - np.abs(fbm(x * f * 3 + wx * 1.6 + s, y * f * 1.3 + wx2 + s, s + 9, 4) - 0.5) * 5.5
        m = m * (0.62 + 0.55 * np.clip(rid, -0.4, 1)) * (1.15 - 0.55 * q) * body
        out = 1 - (1 - out) * (1 - np.clip(m, 0, 1) * 0.92)
    out = out * smooth(-0.06, 0.03, t)
    return ramp(np.clip(blur(out, 0.8) * k, 0, 1), stops)

def shaft(p0, p1, w0, w1, col, k=0.4, seed=1, soft=0.35):
    """A beam of light through dusty air between canvas points."""
    x, y = grid(); d = np.subtract(p1, p0); L = np.hypot(*d); d = d / L
    s = ((x - p0[0]) * d[0] + (y - p0[1]) * d[1]) / L; v = -(x - p0[0]) * d[1] + (y - p0[1]) * d[0]
    w = w0 + (w1 - w0) * np.clip(s, 0, 1.2); u = np.abs(v) / w
    st = 0.65 + 0.7 * (value_noise(v / w * 5 + 20, np.full_like(v, 3.3), seed) - 0.3)
    return tint(blur((1 - smooth(1 - soft, 1, u)) * smooth(-0.02, 0.05, s) * np.clip(1.1 - s, 0, 1) * st * k, 3), col)

# ---------------------------------------------------------------- surfaces

def surf(name, a, b, c=None, scale=3.0, rough=0.75, metal=0.0, bump=0.45, grain=None, edge=None, edgek=0.7, edger=0.02, dirt=0.8,
         vary=0.28, dab=0.22, moss=None, emit=None, emitk=0.0, sheen=0.0, sss=0.0, fine=1.0, bumpd=0.03):
    """A painted surface: dark b to light a over noise, stained with c, dabbed like brushwork, no two objects alike.
    grain: stretches the noise along the object's x. edge: worn or lit rims. moss: grows on what looks up."""
    if name in fp._mats: return fp._mats[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; N = nt.nodes; L = nt.links.new; p = N["Principled BSDF"]
    def nd(t, **k):
        n = N.new("ShaderNode" + t)
        for q, v in k.items(): setattr(n, q, v)
        return n
    def math_(op, x, y=None, z=None):
        n = nd("Math", operation=op)
        for i, v in enumerate((x, y, z)):
            if v is None: continue
            if isinstance(v, (int, float)): n.inputs[i].default_value = v
            else: L(v, n.inputs[i])
        return n.outputs[0]
    def mixc(f, x, y, mode="MIX"):
        n = nd("Mix", data_type="RGBA", blend_type=mode)
        for i, v in ((0, f), (6, x), (7, y)):
            if isinstance(v, (int, float, tuple)): n.inputs[i].default_value = v
            else: L(v, n.inputs[i])
        return n.outputs[2]
    def step(v, lo, hi, k=1.0):
        n = nd("MapRange", interpolation_type="SMOOTHSTEP"); n.inputs[1].default_value = lo; n.inputs[2].default_value = hi; n.inputs[4].default_value = k; L(v, n.inputs[0]); return n.outputs[0]
    tc = nd("TexCoord"); oi = nd("ObjectInfo"); rnd = oi.outputs["Random"]
    add = nd("VectorMath", operation="ADD"); L(tc.outputs["Object"], add.inputs[0]); cb = nd("CombineXYZ")
    for i, k in enumerate((37.0, 61.0, 89.0)): L(math_("MULTIPLY", rnd, k), cb.inputs[i])
    L(cb.outputs[0], add.inputs[1]); mp = nd("Mapping"); mp.inputs["Scale"].default_value = (grain, 1, 1) if grain else (1, 1, 1); L(add.outputs[0], mp.inputs[0]); vec = mp.outputs[0]
    def noise(s, det=7.0, ro=0.6, dis=0.5, v=vec):
        n = nd("TexNoise"); n.inputs["Scale"].default_value = s; n.inputs["Detail"].default_value = det; n.inputs["Roughness"].default_value = ro; n.inputs["Distortion"].default_value = dis; L(v, n.inputs["Vector"]); return n.outputs["Fac"], n.outputs["Color"]
    n1, _ = noise(scale); n2, c2 = noise(scale * 0.45, 4.0, v=add.outputs[0]); n3, _ = noise(scale * 7 * fine, 4.0)
    col = mixc(step(math_("MULTIPLY_ADD", n3, 0.35, math_("MULTIPLY", n1, 0.75)), 0.40, 0.68), lin(b), lin(a))
    if c: col = mixc(step(n2, 0.50, 0.66, 0.75), col, lin(c))
    if dab:
        v = nd("TexVoronoi"); v.inputs["Scale"].default_value = scale * 2.6; ds = nd("VectorMath", operation="MULTIPLY_ADD"); ds.inputs[1].default_value = (0.5 / scale,) * 3; L(c2, ds.inputs[0]); L(vec, ds.inputs[2]); L(ds.outputs[0], v.inputs["Vector"])
        bw = nd("SeparateColor"); L(v.outputs["Color"], bw.inputs[0]); k = math_("MULTIPLY_ADD", bw.outputs[0], dab * 2, 1 - dab)
    else: k = None
    hs = nd("HueSaturation"); L(col, hs.inputs["Color"]); val = math_("MULTIPLY_ADD", rnd, vary * 2, 1 - vary)
    L(math_("MULTIPLY", val, k) if k is not None else val, hs.inputs["Value"]); L(math_("MULTIPLY_ADD", math_("FRACT", math_("MULTIPLY", rnd, 17.0)), 0.03, 0.485), hs.inputs["Hue"]); col = hs.outputs[0]
    geo = nd("NewGeometry")
    if dirt:
        ao = nd("AmbientOcclusion", samples=5); ao.inputs["Distance"].default_value = 0.30
        col = mixc(math_("MULTIPLY", math_("POWER", math_("SUBTRACT", 1.0, ao.outputs["AO"]), 1.3), min(1.0, dirt)), col, tuple(x * 0.10 for x in lin(b)[:3]) + (1.0,))
    if moss:
        sx = nd("SeparateXYZ"); L(geo.outputs["Normal"], sx.inputs[0]); col = mixc(math_("MULTIPLY", step(sx.outputs[2], 0.25, 0.8), step(n2, 0.36, 0.52, 0.9)), col, mixc(n3, lin(moss), tuple(x * 0.35 for x in lin(moss)[:3]) + (1.0,)))
    if edge:
        be = nd("Bevel", samples=4); be.inputs["Radius"].default_value = edger; dt = nd("VectorMath", operation="DOT_PRODUCT"); L(be.outputs[0], dt.inputs[0]); L(geo.outputs["Normal"], dt.inputs[1])
        col = mixc(math_("MULTIPLY", step(math_("SUBTRACT", 1.0, dt.outputs["Value"]), 0.004, 0.10, edgek), step(n1, 0.30, 0.55)), col, lin(edge))
    h = math_("MULTIPLY_ADD", n3, 0.35, n1)
    bp = nd("Bump"); bp.inputs["Strength"].default_value = bump; bp.inputs["Distance"].default_value = bumpd * 3; L(h, bp.inputs["Height"]); L(bp.outputs[0], p.inputs["Normal"])
    L(col, p.inputs["Base Color"]); p.inputs["Metallic"].default_value = metal
    L(math_("MULTIPLY_ADD", n1, 0.5, rough - 0.25), p.inputs["Roughness"])
    if sheen: p.inputs["Sheen Weight"].default_value = sheen
    if sss: p.inputs["Subsurface Weight"].default_value = sss; p.inputs["Subsurface Scale"].default_value = 0.03; p.inputs["Subsurface Radius"].default_value = (1, 0.4, 0.15)
    if emit: p.inputs["Emission Color"].default_value = lin(emit); p.inputs["Emission Strength"].default_value = emitk
    fp._mats[name] = m
    return m

def wood(k="brown"):
    a, b, c, e = dict(brown=("#7a5232", "#2c190e", "#4a3526", "#c08f5c"), dark=("#4e3424", "#170c08", "#2c2220", "#94683f"), grey=("#7a7066", "#2c2624", "#544638", "#b8a890"), pale=("#a27a4c", "#4c2f1a", "#6e5034", "#e0b47c"))[k]
    return surf("wood" + k, a, b, c, scale=9, rough=0.72, grain=0.09, bump=0.55, edge=e, edger=0.012, bumpd=0.012)
def rockm(k="grey"):
    a, b, c, e = dict(grey=("#8a8480", "#3e3a3c", "#6e6050", "#c0b8ac"), warm=("#8e7a64", "#40322a", "#5e5450", "#ccb490"), cold=("#6e7a8c", "#262c3a", "#4a5058", "#a8b8cc"), dark=("#5a5458", "#201c22", "#443a34", "#948a88"))[k]
    return surf("rock" + k, a, b, c, scale=3.4, rough=0.85, bump=0.6, edge=e, edgek=0.55, edger=0.03)
def ironm(): return surf("ironm", "#6a666c", "#1e1b20", "#4a2e20", scale=5, rough=0.45, metal=0.85, bump=0.35, edge="#d4ccd0", edger=0.012, vary=0.12, dab=0.15)
def steelm(): return surf("steelm", "#b4b8c0", "#5c606a", "#6a5a4c", scale=6, rough=0.32, metal=0.95, bump=0.15, edge="#ffffff", edger=0.008, vary=0.08, dab=0.12)
def goldm(): return surf("goldm", "#e8ae48", "#80480f", "#5a3410", scale=5, rough=0.34, metal=0.95, bump=0.16, edge="#fff2c0", edger=0.010, vary=0.08, dab=0.14, dirt=1.0)
def brassm(): return surf("brassm", "#b88a3e", "#4c300e", "#3a3420", scale=5, rough=0.42, metal=0.9, bump=0.2, edge="#ffe6a4", edger=0.008, vary=0.1, dab=0.14, dirt=1.0)
def cloth(name, a, b, c=None, **k):
    k = {**dict(scale=4, rough=0.95, bump=0.35, dab=0.2, vary=0.10, sheen=0.25, bumpd=0.012, fine=2.0), **k}
    return surf(name, a, b, c, **k)
def leather(): return surf("leatherm", "#6e4428", "#26140c", "#40302a", scale=5, rough=0.6, bump=0.4, edge="#b88656", edger=0.01, bumpd=0.01)
def rope_m(): return surf("ropem", "#a88a58", "#4c3820", "#7a6a4c", scale=14, rough=0.95, bump=0.5, vary=0.18, bumpd=0.01)

# ---------------------------------------------------------------- shapes with a hand in them

def block(at, size, m, rot=(0, 0, 0), r=0.03, rough=0.02, seed=0, n=7, rs=2.2):
    """A hewn block: rounded, uneven, no straight edge. rough in units."""
    import bmesh
    sx, sy, sz = (s / 2 for s in size); r = min(r, sx * 0.95, sy * 0.95, sz * 0.95)
    P = []; F = []
    for ax in range(3):
        for s in (-1, 1):
            half = [sx, sy, sz]; u, v = [i for i in range(3) if i != ax]
            nu = int(np.clip(half[u] / min(half) * 2, n * 0.6, n * 3)); nv = int(np.clip(half[v] / min(half) * 2, n * 0.6, n * 3)); k = len(P)
            for i in range(nu + 1):
                for j in range(nv + 1):
                    q = [0.0] * 3; q[ax] = s * half[ax]; q[u] = half[u] * math.sin((i / nu * 2 - 1) * pi / 2 * 0.8) / math.sin(pi / 2 * 0.8); q[v] = half[v] * math.sin((j / nv * 2 - 1) * pi / 2 * 0.8) / math.sin(pi / 2 * 0.8)
                    P.append(q)
            for i in range(nu):
                for j in range(nv):
                    f = (k + i * (nv + 1) + j, k + i * (nv + 1) + j + 1, k + (i + 1) * (nv + 1) + j + 1, k + (i + 1) * (nv + 1) + j)
                    F.append(f if (s > 0) == (ax != 1) else f[::-1])
    P = np.array(P); H = np.array([sx, sy, sz]); c = np.clip(P, -(H - r), H - r); d = P - c; l = np.linalg.norm(d, axis=1, keepdims=True); d = d / np.maximum(l, 1e-9)
    P = c + d * r
    if rough:
        for i, q in enumerate(P):
            v = mnoise.noise_vector(Vector(q * rs / max(0.25, max(size)) * 1.6) + Vector((seed * 3.7, seed * 1.3, seed * 7.1))); w = mnoise.noise(Vector(q * 9) + Vector((seed, 0, 0)))
            P[i] = q + np.array(v) * rough * 2 + d[i] * w * rough
    o = obj("block", P, F, m)
    b = bmesh.new(); b.from_mesh(o.data); bmesh.ops.remove_doubles(b, verts=b.verts, dist=min(size) * 0.004); bmesh.ops.recalc_face_normals(b, faces=b.faces); b.to_mesh(o.data); b.free()
    o.location = at; o.rotation_euler = rot
    return o

def aim(o, a, b, roll=0.0):
    """Lays an object's x axis from a to b."""
    a = Vector(a); b = Vector(b); o.location = (a + b) / 2
    q = (b - a).to_track_quat("X", "Z"); o.rotation_euler = (q.to_matrix() @ Matrix.Rotation(roll, 3, "X")).to_euler()
    return o

def board(a, b, w, t, m, roll=0.0, seed=0, rough=0.006, r=0.012):
    """A plank from a to b, width w (lying flat), thickness t."""
    L = np.linalg.norm(np.subtract(b, a)); return aim(block((0, 0, 0), (L, w, t), m, r=r, rough=rough, seed=seed, n=5), a, b, roll)

def beam(a, b, s, m, seed=0): return board(a, b, s, s, m, seed=seed, rough=s * 0.07, r=s * 0.12)

def boards(p, u, v, L, n, w, t, m, seed=1, gap=0.008, jag=0.0, roll=None):
    """n planks side by side: each runs from p along u for L, the next one lies a width further along v."""
    g = r_(seed); u = np.array(u, float); v = np.array(v, float); nrm = np.cross(u, v); q = np.array(p, float)
    for i in range(n):
        ww = w * g.uniform(0.85, 1.15); c = q + v * ww / 2 + nrm * g.uniform(-0.12, 0.12) * t; e = L + g.uniform(-jag, jag)
        o = block((0, 0, 0), (e, ww - gap, t), m, r=min(0.012, t * 0.3), rough=0.004, seed=seed * 50 + i, n=5)
        M = Matrix((u, v, nrm)).transposed(); o.location = c + u * e / 2; o.rotation_euler = (M @ Matrix.Rotation(g.uniform(-0.015, 0.015), 3, "X")).to_euler(); q = q + v * ww

def masonry(p, u, up, L, H, m, h=0.28, w=0.5, d=0.3, seed=1, gap=0.018, hole=None, jut=0.035, r=0.035, rough=0.014):
    """A wall of single stones from corner p along u, rising along up; thickness goes behind it (u x up points out).
    hole(s, z): True leaves the stone out."""
    g = r_(seed); u = np.array(u, float); up = np.array(up, float); nrm = np.cross(u, up); M = Matrix((u, -nrm, up)).transposed().to_euler(); z = 0; row = 0
    while z < H - 0.02:
        hh = min(h * g.uniform(0.8, 1.2), H - z); x = -g.uniform(0, w * 0.7)
        while x < L:
            ww = w * g.uniform(0.6, 1.45); a = max(0, x); b = min(L, x + ww); x += ww
            if b - a < 0.06 or (hole and hole((a + b) / 2, z + hh / 2)): continue
            j = g.uniform(-jut, jut) - d / 2; c = np.array(p, float) + u * (a + b) / 2 + up * (z + hh / 2) + nrm * j
            block(c, (b - a - gap, d, hh - gap), m, tuple(M), r=r, rough=rough, seed=int(g.integers(900)), n=5)
        z += hh; row += 1

def flags(x0, x1, y0, y1, m, s=0.6, seed=1, z=0.0, t=0.12, tilt=0.02, gap=0.02):
    """A floor of worn flagstones."""
    g = r_(seed); y = y0
    while y < y1:
        d = s * g.uniform(0.75, 1.2); x = x0 - g.uniform(0, s)
        while x < x1:
            w = s * g.uniform(0.7, 1.6); block((x + w / 2, y + d / 2, z - t / 2 + g.uniform(-0.012, 0.012)), (w - gap, d - gap, t), m, (g.uniform(-tilt, tilt), g.uniform(-tilt, tilt), 0), r=0.03, rough=0.010, seed=int(g.integers(900)), n=5); x += w
        y += d

def arch(c, r0, r1, d, m, n=11, a0=0.0, a1=pi, rot=0.0, seed=1):
    """Wedge stones round an opening; c is the middle of the circle, the arch stands in x/z before rot."""
    g = r_(seed); e = []
    for i in range(n):
        a = a0 + (a1 - a0) * (i + 0.5) / n; w = (a1 - a0) / n * (r0 + r1) / 2
        e.append(block((math.cos(a) * (r0 + r1) / 2, g.uniform(-0.02, 0.02), math.sin(a) * (r0 + r1) / 2), (r1 - r0 + g.uniform(-0.02, 0.04), d, w - 0.015), m, (0, -a, 0), r=0.03, rough=0.012, seed=i + seed * 20, n=5))
    return group(e, c, (0, 0, rot))

def sweep(path, r, m, seg=10, wob=0.15, seed=0): return tube(path, r, m, seg, wob, seed)

def rope(pts, r, m=None, lay=3, turns=None, n=None):
    """Laid rope: strands wound round a path."""
    m = m or rope_m(); P = np.asarray(pts, float); S = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]; L = S[-1]
    n = n or int(np.clip(L / r / 0.75, 24, 2600)); s = np.linspace(0, L, n); Q = np.stack([np.interp(s, S, P[:, i]) for i in range(3)], -1); T = np.gradient(Q, axis=0); T /= np.linalg.norm(T, axis=1, keepdims=True) + 1e-9
    up = np.where(np.abs(T[:, 2:3]) < 0.9, [[0, 0, 1.0]], [[1.0, 0, 0]]); u = np.cross(T, up); u /= np.linalg.norm(u, axis=1, keepdims=True) + 1e-9; v = np.cross(T, u); a = s / (r * 7) * 2 * pi if turns is None else s / L * turns * 2 * pi
    return [tube(Q + (u * np.cos(a + k * 2 * pi / lay)[:, None] + v * np.sin(a + k * 2 * pi / lay)[:, None]) * r * 0.52, r * 0.56, m, 6) for k in range(lay)]

def coil(at, R, r, layers=3, turns=3, m=None, seed=1, rot=(0, 0, 0)):
    """A coil of rope lying on the ground."""
    g = r_(seed); P = []; n = 46
    for l in range(layers):
        for t in range(turns):
            q = R - (t if l % 2 == 0 else turns - 1 - t) * r * 2.0 + g.uniform(-0.25, 0.25) * r; e = g.uniform(-0.06, 0.06, 3)
            for i in range(n):
                a = i * 2 * pi / n; P.append((math.cos(a) * q * (1 + e[0] * math.cos(a * 2 + e[1] * 50)), math.sin(a) * q * (1 + e[2] * math.sin(a * 2)), r + l * r * 1.75 + r * 0.25 * math.sin(a * 3 + l + t)))
    a = P[-1]; P += [(a[0] + 0.1 * R, a[1] + R * 0.35, a[2] * 0.6), (a[0] + 0.5 * R, a[1] + R * 0.75, r), (a[0] + 1.0 * R, a[1] + R * 0.8, r)]
    P = np.array(P); return group(rope(P, r, m), at, rot)

def turned(prof, m, at=(0, 0, 0), rot=(0, 0, 0), seg=48, wob=0.0, seed=0):
    """Turned on a lathe; wob makes it hand-made."""
    o = lathe(prof, m, seg)
    if wob:
        a = verts(o)
        for i, q in enumerate(a): a[i, :2] *= 1 + wob * mnoise.noise(Vector((q[0] * 6 + seed, q[1] * 6, q[2] * 6)))
        set_verts(o, a)
    o.location = at; o.rotation_euler = rot; return o

def keg(at, r, h, rot=(0, 0, 0), m=None, lid=True, water=None):
    m = m or wood("brown"); n = 15; bulge = lambda t: r * (0.80 + 0.20 * math.sin(pi * t))
    def b():
        for i in range(n):
            A = (np.linspace(0.02, 0.98, 5) + i) * 2 * pi / n; loft([[(math.cos(a) * bulge(t), math.sin(a) * bulge(t), t * h) for a in A] for t in np.linspace(0, 1, 12)] + [[(math.cos(a) * r * 0.70, math.sin(a) * r * 0.70, h) for a in A], [(math.cos(a) * r * 0.70, math.sin(a) * r * 0.70, h * 0.8) for a in A]], m, closed=False)
        if lid: turned([(0, h * 0.95), (r * 0.76, h * 0.95)], m, seg=30)
        turned([(r * 0.79, 0.01), (r * 0.97, h * 0.5), (r * 0.72, h * 0.9)], surf("gapm", "#140c08", "#080404", dirt=0, dab=0), seg=30)
        if water: turned([(0, h * 0.88), (r * 0.74, h * 0.88)], water, seg=30)
        for t in (0.09, 0.28, 0.72, 0.91): q = bulge(t) + 0.004; turned([(q, t * h - 0.03), (q + 0.012, t * h - 0.028), (q + 0.012, t * h + 0.028), (q, t * h + 0.03)], ironm(), seg=44)
    return group(new_objects(b), at, rot)

def chest_box(at, s, rot=(0, 0, 0), m=None, seed=1):
    """A nailed crate, s: width, depth, height."""
    m = m or wood("brown"); w, d, h = s
    def b():
        block((0, 0, h / 2), (w * 0.95, d * 0.95, h * 0.95), surf("gapm", "#140c08", "#080404", dirt=0, dab=0), n=3); n = max(3, int(h / 0.14))
        for sgn in (-1, 1):
            for i in range(n):
                z = h * (i + 0.5) / n; block((0, sgn * d / 2, z), (w, 0.03, h / n - 0.008), m, r=0.008, rough=0.004, seed=seed + i, n=5); block((sgn * w / 2, 0, z), (d, 0.03, h / n - 0.008), m, (0, 0, pi / 2), r=0.008, rough=0.004, seed=seed + i + 9, n=5)
            for q in (-1, 1): block((q * (w / 2 - 0.05), sgn * (d / 2 + 0.02), h / 2), (h, 0.03, 0.09), m, (0, pi / 2, 0) , r=0.008, rough=0.004, n=5)
        k = max(3, int(d / 0.16))
        for i in range(k): block((0, -d / 2 + d * (i + 0.5) / k, h), (w + 0.03, d / k - 0.008, 0.03), m, r=0.008, rough=0.004, seed=seed + i + 30, n=5)
    return group(new_objects(b), at, rot)

def sack(at, s, m, rot=(0, 0, 0), seed=1, tied=True):
    """A full sack that has settled, s: radius."""
    ph = r_(seed).uniform(0, 6.28, 6); A = np.linspace(0, 2 * pi, 72, endpoint=False); R = []
    prof = [(0.02, 0.0), (0.75, 0.0), (1.0, 0.18), (1.04, 0.55), (0.92, 1.0), (0.66, 1.35), (0.30, 1.58), (0.17, 1.66), (0.26, 1.80), (0.36, 1.95), (0.02, 1.90)] if tied else [(0.02, 0), (0.8, 0), (1.05, 0.2), (1.05, 0.45), (0.8, 0.72), (0.3, 0.84), (0.01, 0.86)]
    for t in np.linspace(0, len(prof) - 1, 54):
        r = np.interp(t, range(len(prof)), [q[0] for q in prof]); z = np.interp(t, range(len(prof)), [q[1] for q in prof]); k = smooth(0.8, 1.6, z) if tied else 0.15
        f = 1 + (0.10 * k + 0.012) * np.sin(A * 13 + ph[0] + 0.6 * np.sin(A * 2)) + 0.05 * np.sin(A * 3 + ph[1] + z * 1.5) + 0.035 * np.sin(A * 5 + ph[2] - z * 4) * (1 - k)
        R.append(np.stack([np.cos(A) * r * f * s, np.sin(A) * r * f * s * 0.9, np.full_like(A, z * s) + 0.03 * s * np.sin(A * 2 + ph[3]) * min(1, z)], -1))
    e = [loft(R, m)]
    if tied: e.append(tube([(math.cos(a) * 0.20 * s, math.sin(a) * 0.19 * s, 1.655 * s) for a in np.linspace(0, 2 * pi, 24)], 0.035 * s, rope_m(), 6))
    return group(e, at, rot)

def candle(at, r, h, m=None, lit=True, power=0.0, seed=1, drip=True, flame=0.055):
    """Wax that ran. Returns the place of its flame."""
    m = m or surf("waxm", "#e6d4a8", "#b08c58", "#c8ac78", scale=8, rough=0.55, bump=0.1, sss=0.4, dirt=0.4, vary=0.06, dab=0.08); g = r_(seed); A = np.linspace(0, 2 * pi, 40, endpoint=False); ph = g.uniform(0, 6, 3)
    lip = 0.10 * np.sin(A * 3 + ph[0]) + 0.06 * np.sin(A * 5 + ph[1]); R = [np.stack([np.cos(A) * r * q * (1 + 0.05 * np.sin(A * 4 + ph[2] + z * 9)), np.sin(A) * r * q, np.full_like(A, z * h) + (lip * r * 2 if z > 0.9 else 0)], -1) for q, z in ((1.12, 0), (1.03, 0.1), (1.0, 0.5), (1.0, 0.93), (0.95, 1.0), (0.80, 0.985), (0.4, 0.93), (0.01, 0.92))]
    o = loft(R, m); o.location = at
    if drip:
        for i in range(6):
            a = g.uniform(0, 6.28); l = g.uniform(0.15, 0.7) * h; tube([(at[0] + math.cos(a) * r * 0.97, at[1] + math.sin(a) * r * 0.97, at[2] + h - l * t) for t in np.linspace(0, 1, 8)], [r * 0.10, r * 0.12, r * 0.14, r * 0.22], m, 8)
    top = (at[0], at[1], at[2] + h); tube([(top[0], top[1], top[2] - 0.1 * r), (top[0] + r * 0.1, top[1], top[2] + 0.45 * r)], r * 0.07, surf("wickm", "#1a1210", "#080505", dirt=0), 6)
    p = (top[0] + r * 0.08, top[1], top[2] + r * 0.5 + flame * 0.8)
    if lit and power: light(p, (0, 0, 0), power, "#ffa04a", max(0.02, r * 0.6), "POINT")
    return p

def candle_light(img, p, size, k=1.0, depth=None):
    """The painted flame of a candle at world point p; size on the canvas."""
    u, v = project(p); x, y = grid(); X = (x - u) / size; Y = (v - y) / size + 0.0
    q = np.clip((Y + 1) / 2.4, 0, 1); w = 0.42 * np.clip(np.sin(np.clip(q, 0, 1) ** 0.62 * pi), 0, 1) ** 0.9 * (1 - q) ** 0.35 + 1e-4; X = X - 0.10 * np.sin(Y * 2.0) * q
    m = (1 - smooth(0.55, 1.0, np.abs(X) / w)) * ((Y > -1) & (Y < 1.4)); core = (1 - smooth(0.2, 0.8, np.abs(X) / w)) * smooth(-0.9, -0.2, Y) * (Y < 1.3)
    m = blur(m.astype(np.float32), 0.8); img = mix(img, "#ff9a2e", m * k); img = mix(img, "#fff2c0", blur(core.astype(np.float32), 0.8) * k)
    return screen(img, glow(u, v, size * 7, "#ff9a3c", 0.38 * k) + glow(u, v, size * 2.6, "#ffc070", 0.45 * k))

# ---------------------------------------------------------------- cloth and people

def collide(o, thick=0.012):
    if o.type != "MESH": return o
    c = o.modifiers.new("col", "COLLISION"); o.collision.thickness_outer = thick; o.collision.cloth_friction = 12; return o

def settle(cloths, bodies, frames=50, thick=0.012):
    """Lets cloth fall over bodies until it hangs, then freezes it. cloths: [(object, pinned vertex numbers, stiffness)]."""
    for o in bodies: collide(o, thick)
    sc = bpy.context.scene; sc.frame_start = 1; sc.frame_end = frames
    for o, pins, bend in cloths:
        c = o.modifiers.new("cloth", "CLOTH"); s = c.settings; s.quality = 7; s.mass = 0.25; s.tension_stiffness = 18; s.compression_stiffness = 12; s.shear_stiffness = 6; s.bending_stiffness = bend; s.air_damping = 1.5
        c.collision_settings.distance_min = 0.008; c.collision_settings.use_self_collision = False; c.point_cache.frame_start = 1; c.point_cache.frame_end = frames
        if pins is not None and len(pins):
            g = o.vertex_groups.new(name="pin"); g.add([int(i) for i in pins], 1.0, "REPLACE"); s.vertex_group_mass = "pin"
    for f in range(1, frames + 1): sc.frame_set(f)
    for o, _, _ in cloths: bake(o)
    for o in bodies:
        for md in list(o.modifiers):
            if md.type == "COLLISION": o.modifiers.remove(md)
    sc.frame_set(1)
    for o, _, _ in cloths:
        q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.012; q = o.modifiers.new("ss", "SUBSURF"); q.levels = q.render_levels = 1

def sheet(p, u, v, nu, nv, m, fn=None):
    """A grid of cloth from p along u and v (full lengths). fn moves its points."""
    a, b = np.meshgrid(np.linspace(0, 1, nu), np.linspace(0, 1, nv)); P = np.array(p, float) + a[..., None] * np.array(u, float) + b[..., None] * np.array(v, float)
    if fn is not None: P = fn(P, a, b)
    return loft(P, m, closed=False)

def headshape(m, beard=None, hair=None, old=False):
    """A head round 0,0,0 facing -y, 0.23 high."""
    e = [ball((0, 0.012, 0.035), (0.076, 0.094, 0.090), seg=24), ball((0, -0.030, -0.040), (0.055, 0.056, 0.070), seg=20), cap((0, -0.082, 0.028), (0, -0.112, -0.016), 0.009, 0.016), ball((0, -0.074, 0.042), (0.054, 0.018, 0.012), seg=14), ball((0, -0.074, -0.052), (0.024, 0.016, 0.010), seg=12), ball((0, -0.066, -0.088), (0.024, 0.022, 0.020), seg=12), cap((0, 0.02, -0.06), (0, 0.035, -0.17), 0.050, 0.056)]
    for s in (-1, 1): e += [ball((s * 0.044, -0.058, -0.012), (0.024, 0.024, 0.020), seg=12), ball((s * 0.078, 0.008, 0.0), (0.012, 0.022, 0.030), seg=12)]
    o = [join(e, 0.0065, 3, m)]
    for s in (-1, 1): o.append(ball((s * 0.030, -0.080, 0.018), (0.013, 0.008, 0.007), surf("eyem", "#120c0a", "#080505", rough=0.3, dirt=0, dab=0), seg=12))
    if beard:
        g = r_(5)
        for i in range(70):
            a = g.uniform(-1.25, 1.25); z = -0.062 - 0.035 * g.random() * math.cos(a); q = V3(math.sin(a) * 0.066, -math.cos(a) * 0.082 + 0.008, z); l = (0.05 + 0.07 * math.cos(a)) * g.uniform(0.7, 1.2) * (1.5 if old else 1.0)
            tube([q, q + V3(math.sin(a) * 0.012, -0.012, -l * 0.5), q + V3(math.sin(a) * 0.004, -0.004 + 0.01 * g.random(), -l)], [0.012, 0.011, 0.002], beard, 6)
        for s in (-1, 1): tube([(0, -0.106, -0.034), (s * 0.03, -0.098, -0.042), (s * 0.052, -0.080, -0.075)], [0.010, 0.010, 0.002], beard, 6)
        for s in (-1, 1): tube([(s * 0.012, -0.094, 0.044), (s * 0.05, -0.080, 0.046)], [0.007, 0.003], beard, 6)
    if hair:
        g = r_(8)
        for i in range(90):
            a = g.uniform(0.35, 2 * pi - 0.35); q = V3(-math.sin(a) * 0.078, -math.cos(a) * 0.092 + 0.012, 0.075 - 0.02 * g.random()); d = V3(q[0], q[1], 0); d /= np.linalg.norm(d); l = g.uniform(0.10, 0.17)
            tube([V3(0, 0.01, 0.122), q * 1.06, q * 1.10 + V3(0, 0.01, -l * 0.6), q * 1.02 + V3(0, 0.01, -l)], [0.012, 0.014, 0.012, 0.003], hair, 6)
    return o

def fist(at, m, d=(0, -1, 0), s=1.0):
    """A closed hand at a wrist, knuckles along d."""
    d = V3(*d); d /= np.linalg.norm(d); u = np.cross(d, (0, 0, 1.0)); u /= np.linalg.norm(u) + 1e-6; w = np.cross(u, d); at = V3(*at); e = [ball(at + d * 0.045 * s, 0.040 * s, seg=16), cap(at - d * 0.02 * s, at + d * 0.03 * s, 0.028 * s, 0.036 * s)]
    for i in range(4): q = at + d * 0.07 * s + u * (i - 1.5) * 0.019 * s; e.append(cap(q + w * 0.022 * s, q - w * 0.018 * s, 0.012 * s, 0.011 * s))
    e.append(cap(at + d * 0.03 * s - u * 0.03 * s, at + d * 0.075 * s - u * 0.022 * s + w * 0.02 * s, 0.013 * s, 0.011 * s))
    return join(e, 0.006 * s, 2, m)

def person(at, rot=0.0, h=1.75, cloak=None, tunic=None, skin=None, hood=True, arms=None, lean=0.0, wide=1.0, length=1.0, beard=None, hair=None, bow=0.0, seat=None, seed=1, open_=0.0, extra=None, frames=45, turn=0.0, belt=False, robe=False):
    """Somebody who stands (or sits, seat: height of it) and looks towards -y before the turn, in a cloak that hangs by its own weight.
    arms: for left (-x) and right (+x) the elbow and the hand, in units of a 1.75 body; None hides that arm in the cloak.
    open_: how far the cloak gapes in front, in radians to each side. bow: the head sinks. extra(): more things in body space."""
    k = h / 1.75; skin = skin or surf("skinm", "#a8795a", "#5a3626", "#7c4c38", scale=9, rough=0.6, bump=0.15, vary=0.08, sss=0.1, dab=0.12); tunic = tunic or cloth("tunicm", "#5c4a38", "#201812"); cloak = cloak or cloth("cloakm", "#4a4038", "#171210")
    boots = leather(); sh = 1.42 if seat is None else seat + 0.56; hip = 0.92 if seat is None else seat + 0.06; g = r_(seed); lx = lambda z: -lean * max(0.0, z - hip) ** 1.0
    def b():
        body = []; L = lambda p: (p[0], p[1] + lx(p[2]), p[2])
        T = [cap(L((0, 0.0, hip)), L((0, 0.0, sh - 0.16)), 0.165 * wide, 0.175 * wide), cap(L((-0.16 * wide, 0.0, sh - 0.05)), L((0.16 * wide, 0.0, sh - 0.05)), 0.085, 0.085), cap(L((0, 0, sh - 0.1)), L((0, 0.0, sh + 0.07)), 0.11, 0.055)]
        if seat is None:
            for s in (-1, 1):
                if robe is True or not robe: T.append(cap((s * 0.09, 0, hip), (s * 0.11, -0.02, 0.10), 0.105 * wide, 0.06))
                else:                               # breeches, and boots to the knee
                    k0 = (s * 0.115, -0.03, 0.50); body.append(tube(spline([(s * 0.10, 0, hip - 0.05), (s * 0.115, -0.03, 0.66), k0, (s * 0.125, 0.0, 0.40)], 20), [0.115 * wide, 0.10 * wide, 0.085, 0.07], cloth("breech", "#3c342e", "#110d0b"), 24, 0.25, seed + s)); body.append(tube(spline([(k0[0] + 0.004 * s, 0.0, 0.46), (s * 0.13, 0.01, 0.30), (s * 0.13, 0.02, 0.10), (s * 0.13, 0.0, 0.02)], 20), [0.085, 0.078, 0.062, 0.066], boots, 24, 0.12, seed))
            for s in (-1, 1): body.append(cap((s * 0.11, 0.03, 0.05), (s * 0.13, -0.15, 0.04), 0.055, 0.045, boots))
        else:
            for s in (-1, 1):
                kn = (s * 0.17, -0.44, seat + 0.10 + 0.06 * g.random()); T.append(cap((s * 0.10, 0, hip), kn, 0.10, 0.075)); T.append(cap(kn, (s * 0.15, -0.46, 0.12), 0.07, 0.055)); body.append(cap((s * 0.15, -0.44, 0.05), (s * 0.17, -0.63, 0.04), 0.055, 0.045, boots))
        if robe:
            A = np.linspace(0, 2 * pi, 120, endpoint=False); hem = 0.02 if robe is True else robe; T.append(loft([np.stack([np.cos(A) * q * (1 + 0.10 * t * np.sin(A * 9 + seed) + 0.05 * t * np.sin(A * 15 + seed * 2 + t * 2)) * wide, np.sin(A) * q * 0.85 * (1 + 0.10 * t * np.sin(A * 9 + seed) + 0.05 * t * np.sin(A * 15 + seed * 2 + t * 2)) * wide, np.full_like(A, hip + 0.1 - t * (hip + 0.1 - hem))], -1) for t, q in zip(np.linspace(0, 1, 26), np.interp(np.linspace(0, 1, 26), [0, 0.15, 1], [0.15, 0.19, 0.33 if hem < 0.2 else 0.27]))], caps=True))
        skirt = join(T, 0.014 if robe else 0.018, 2 if robe else 4, tunic); body.append(skirt); hd = (0, lx(sh + 0.22) - 0.02 - 0.10 * bow, sh + 0.225 - 0.05 * bow)
        q = new_objects(lambda: headshape(skin, beard, hair, True)); group(q, hd, (bow, 0, turn), 1.0); body.append(max(q, key=lambda o: len(o.data.vertices)))
        for i, a in enumerate(arms or (None, None)):
            if a is None: continue
            s = -1 if i == 0 else 1; p0 = L((s * 0.20 * wide, 0.0, sh - 0.05)); el, ha = V3(*a[0]), V3(*a[1]); d = (ha - el) / np.linalg.norm(ha - el)
            P = spline([p0, el, ha - d * 0.03], 26); n = len(P); A = np.linspace(0, 2 * pi, 30, endpoint=False); Tn = np.gradient(P, axis=0); Tn /= np.linalg.norm(Tn, axis=1, keepdims=True); R = []
            for j, c in enumerate(P):
                t = j / (n - 1); u = np.cross(Tn[j], (0.05, 0.1, 1.0)); u /= np.linalg.norm(u); w = np.cross(u, Tn[j]); r = np.interp(t, [0, 0.45, 0.8, 1], [0.088, 0.064, 0.058, 0.066]); f = 1 + 0.09 * np.sin(A * 3 + t * 24 + s) * (0.5 + t) + 0.06 * np.sin(A * 2 - t * 37)
                R.append([c + u * r * f[m_] * math.cos(A[m_]) + w * (r * f[m_] * math.sin(A[m_]) - 0.03 * t ** 3 * max(0, -math.sin(A[m_]))) for m_ in range(30)])
            o = loft(R, tunic); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.01; body.append(o); fist(ha, skin, d)
        if belt: tube([(math.cos(a) * 0.185 * wide, math.sin(a) * 0.185 * wide + lx(hip + 0.1), hip + 0.10 + 0.01 * math.sin(a * 2)) for a in np.linspace(0, 2 * pi, 40)], 0.022, boots, 8)
        bpy.context.view_layer.update()
        # The cloak: a wide cone round the shoulders that is let go.
        nA = 132; A = np.linspace(-pi / 2 + open_, 1.5 * pi - open_, nA, endpoint=open_ > 0); rows = 58; R = []; end = max(0.05, sh + 0.06 - (sh + 0.02) * length)
        for t in np.linspace(0, 1, rows):
            s_ = t * (sh + 0.10 - end) * 1.03; r = np.interp(s_, [0, 0.05, 0.14, 0.30, 1.5], [0.075, 0.13, 0.245 * wide, 0.30 * wide, 0.62 * wide]); z = sh + 0.10 - np.interp(s_, [0, 0.05, 0.14, 0.30, 1.7], [0, 0.02, 0.06, 0.20, 1.60])
            f = 1 + 0.045 * min(1, t * 4) * np.sin(A * 11 + seed) + 0.03 * min(1, t * 4) * np.sin(A * 7 + seed * 2.1); y = np.sin(A) * r * f * np.interp(t, [0, 0.2, 1], [1, 0.82, 0.9]) + lx(z)
            if seat is not None: y = y - np.clip(-np.sin(A), 0, 1) * np.interp(z, [seat - 0.3, seat + 0.1, seat + 0.4], [0.42, 0.42, 0.0]); z = max(z, 0.03)
            rag = 0.05 * np.abs(np.sin(A * 9 + seed)) * np.sin(A * 4 + seed) * (t > 0.93); R.append(np.stack([np.cos(A) * r * f, y, np.full_like(A, z) + rag], -1))
        o = loft(R, cloak, closed=open_ == 0); fl = box((0, 0, -0.05), (6, 6, 0.1), None, bevel=0)
        settle([(o, range(nA * 5), 0.6)], [x for x in body if x.type == "MESH"] + [fl], frames); bpy.data.objects.remove(fl)
        if hood:
            U = np.linspace(0, 2 * pi, 90, endpoint=False); H = []; ph = g.uniform(0, 6.28, 4)
            for v in np.linspace(0, 1, 26):
                e = math.sin(min(1.0, 0.50 + v * 0.75) * pi / 2) if v < 0.6 else math.cos((v - 0.6) / 0.4 * pi / 2) ** 0.8; rx = 0.128 * e + 0.001; rz = 0.165 * e + 0.001; c, s = np.cos(U), np.sin(U)
                up = np.where(s > 0, np.abs(s) ** 1.2 * 1.02, -np.abs(s) ** 0.9 * 1.0); wv = 1 + 0.045 * np.sin(U * 6 + v * 7 + ph[0]) + 0.03 * np.sin(v * 21 + U * 2 + ph[1])
                H.append(np.stack([rx * c * (1 - 0.20 * np.clip(s, 0, 1) ** 2) * wv, -0.135 + v * 0.30 - 0.035 * np.clip(s, 0, 1) ** 2 * (1 - v) + 0.05 * np.clip(-s, 0, 1) * (1 - v), rz * up * wv + 0.035 * v ** 2 - 0.06 * max(0, v - 0.6)], -1))
            o = loft(H, cloak); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.014; q.offset = 1; e = [o]
            e.append(tube(list(H[0]) + [H[0][0]], 0.010, cloak, 8)); group(e, (hd[0], hd[1] + 0.005, hd[2]), (bow, 0, turn))
            R = []                                 # the folds where the hood lies on the shoulders
            for t in np.linspace(0, 1, 18):
                r = np.interp(t, [0, 0.3, 1], [0.105, 0.135, 0.235 * wide]); z = sh + 0.13 - 0.17 * t ** 1.4; f = 1 + 0.05 * np.sin(U * 5 + ph[2] + t * 3) + 0.05 * t * np.sin(U * 9 + ph[3]); R.append(np.stack([np.cos(U) * r * f * 1.05, np.sin(U) * r * f * 0.86 + lx(sh) - 0.01, z - 0.06 * t * np.clip(-np.sin(U), 0, 1) ** 2 + 0.018 * np.sin(t * 13 + U * 2 + ph[0])], -1))
            o = loft(R, cloak); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.014
        if extra: extra()
    e = group(new_objects(b), at, (0, 0, rot), k); bpy.context.view_layer.update(); return e

def again(e, at, rot=0.0, scale=1.0):
    """The same thing once more, somewhere else."""
    n = bpy.data.objects.new("grp", None); bpy.context.scene.collection.objects.link(n)
    def copy(o, parent):
        c = o.copy(); bpy.context.scene.collection.objects.link(c); c.parent = parent
        for q in o.children: copy(q, c)
    for o in e.children: copy(o, n)
    n.location = at; n.rotation_euler = (0, 0, rot); n.scale = (scale,) * 3; return n

# ---------------------------------------------------------------- things in the scenes

def anvil(at, rot=0.0, s=1.0):
    def b():
        m = ironm(); sq = lambda w, d, z, x=0.0: [(x + w / 2 * math.copysign(abs(math.cos(a)) ** 0.35, math.cos(a)), d / 2 * math.copysign(abs(math.sin(a)) ** 0.35, math.sin(a)), z) for a in np.linspace(0, 2 * pi, 40, endpoint=False)]
        loft([sq(0.40, 0.26, 0), sq(0.41, 0.27, 0.03), sq(0.36, 0.23, 0.07), sq(0.22, 0.13, 0.12), sq(0.19, 0.11, 0.17), sq(0.28, 0.125, 0.22), sq(0.44, 0.135, 0.25), sq(0.46, 0.14, 0.33), sq(0.45, 0.135, 0.338)], m, caps=True)
        H = []
        for t in np.linspace(0, 1, 16):
            r = 0.062 * (1 - t) ** 0.6 + 0.004; H.append([(-0.20 - 0.31 * t, math.cos(a) * r, 0.275 + 0.03 * t + math.sin(a) * r * 0.85 - (1 - t) ** 2 * 0.0) for a in np.linspace(0, 2 * pi, 24, endpoint=False)])
        loft(H, m, caps=True); block((0.27, 0, 0.305), (0.16, 0.115, 0.05), m, r=0.01, rough=0.002)
        block((0.0, 0, 0.338), (0.45, 0.13, 0.010), steelm(), r=0.004, rough=0.001)
    return group(new_objects(b), at, (0, 0, rot), s)

def hammer(a, d, roll=0.0, L=0.42, s=1.0):
    """A smith's hammer: handle from a along d."""
    def b():
        tube([(0, 0, 0), (L * 0.5, 0, 0.004), (L, 0, 0)], [0.019, 0.015, 0.017, 0.013], wood("pale"), 12); block((L, 0, 0), (0.055, 0.055, 0.17), ironm(), r=0.012, rough=0.002); block((L, 0, 0.088), (0.066, 0.066, 0.03), steelm(), r=0.01, rough=0.001); block((L, 0, -0.10), (0.022, 0.060, 0.05), ironm(), r=0.01, rough=0.001)
    e = group(new_objects(b), (0, 0, 0), (0, 0, 0), s); q = Vector(d).to_track_quat("X", "Z"); e.rotation_euler = (q.to_matrix() @ Matrix.Rotation(roll, 3, "X")).to_euler(); e.location = a; return e

def tongs(at, rot, L=0.6):
    def b():
        for s in (-1, 1): tube(spline([(s * 0.05, 0, 0), (s * 0.028, 0.004 * s, -L * 0.4), (0, 0.006 * s, -L * 0.74), (-s * 0.035, 0, -L * 0.86), (-s * 0.006, 0, -L)], 24), 0.0085, ironm(), 8)
        ball((0, 0, -L * 0.74), (0.016, 0.02, 0.016), ironm(), seg=12)
    return group(new_objects(b), at, rot)

def lantern(at, s=1.0, power=0.0, col="#ffa24a", k=9.0, rot=0.0):
    """An iron lantern hanging from its ring at `at`. Returns its flame."""
    m = ironm()
    def b():
        turned([(0.0, -0.10), (0.03, -0.105), (0.085, -0.16), (0.092, -0.165), (0.092, -0.18), (0.0, -0.18)], m, seg=8); turned([(0.0, -0.40), (0.095, -0.40), (0.095, -0.375), (0.078, -0.37), (0.0, -0.37)], m, seg=8)
        for i in range(8): a = i * pi / 4; tube([(math.cos(a) * 0.080, math.sin(a) * 0.080, -0.38), (math.cos(a) * 0.080, math.sin(a) * 0.080, -0.17)], 0.006, m, 6)
        tube([(math.cos(a) * 0.035, 0, -0.065 + math.sin(a) * 0.045) for a in np.linspace(0, 2 * pi, 20)], 0.006, m, 6)
        turned([(0.028, -0.37), (0.028, -0.31), (0, -0.31)], surf("waxm2", "#e6d4a8", "#b08c58", dirt=0), seg=14); ball((0, 0, -0.275), (0.017, 0.017, 0.036), shine("lampfire%g" % k, "#ffc46a", k * 3), seg=12)
        o = turned([(0.074, -0.37), (0.076, -0.18)], shine("lampglass%g" % k, col, k * 0.10), seg=8); o.visible_shadow = False
    group(new_objects(b), at, (0, 0, rot), s); p = (at[0], at[1], at[2] - 0.27 * s)
    if power: light(p, (0, 0, 0), power, col, 0.05 * s, "POINT")
    return p

# ---------------------------------------------------------------- the scenes

def forge():
    stage(); camera((1.05, -4.35, 1.62), (-0.12, 0.2, 1.02), 34); ambient("#4a5a90", 0.11)
    rk = rockm("warm"); fl = surf("floor", "#7e6e60", "#2c2422", "#4c4442", scale=3, rough=0.6, bump=0.6, edge="#b8a288", edgek=0.4, edger=0.03, vary=0.35)
    flags(-3.6, 3.6, -4.6, 2.2, fl, 0.62, 3); box((0, -1, -0.16), (9, 9, 0.1), surf("gapm", "#140c08", "#080404", dirt=0, dab=0), bevel=0)
    door = lambda s, z: 4.75 < s < 5.95 and z < 2.25
    masonry((-3.4, 2.2, 0), (1, 0, 0), (0, 0, 1), 6.8, 3.6, rk, 0.27, 0.52, 0.3, 4, hole=door); masonry((-3.0, -3.5, 0), (0, 1, 0), (0, 0, 1), 5.7, 3.6, rk, 0.27, 0.52, 0.3, 8); masonry((3.1, 2.2, 0), (0, -1, 0), (0, 0, 1), 4.0, 3.6, rk, 0.27, 0.52, 0.3, 12)
    # The hearth: a stone table under a hood, an arch in front of the fire.
    X = -1.05
    masonry((X - 1.0, 0.95, 0), (1, 0, 0), (0, 0, 1), 2.0, 0.82, rk, 0.25, 0.42, 0.25, 21); masonry((X + 1.0, 0.95, 0), (0, 1, 0), (0, 0, 1), 1.2, 0.82, rk, 0.25, 0.42, 0.25, 22)
    for i in range(4): block((X - 0.78 + 0.52 * i, 1.12, 0.87), (0.50, 0.55, 0.13), rk, r=0.035, rough=0.012, seed=i + 5)
    for s in (-1, 1): masonry((X + s * 0.86 - 0.17, 1.10, 0.92), (1, 0, 0), (0, 0, 1), 0.34, 0.85, rk, 0.22, 0.34, 0.5, 30 + s, jut=0.015)
    for i in range(5): block((X + 0.0 + (i - 2) * 0.42, 1.12, 1.90 + 0.05 * (2 - abs(i - 2))), (0.41, 0.52, 0.30), rk, (0, (i - 2) * 0.09, 0), r=0.04, rough=0.012, seed=i + 40)
    for j in range(7):
        w = 2.0 - j * 0.17; n = 5 - j // 3
        for i in range(n): block((X + (i + 0.5 - n / 2) * w / n, 1.28 + j * 0.07, 2.17 + j * 0.22), (w / n - 0.015, 0.45, 0.205), rk, (-0.28, 0, 0), r=0.035, rough=0.012, seed=i + j * 7 + 60)
    box((X, 2.05, 1.3), (1.6, 0.06, 1.2), surf("soot", "#1a1210", "#080505", "#241612", dirt=0), bevel=0)
    g = r_(3); hot = surf("coal", "#1c1412", "#0a0606", "#2a1612", scale=6, rough=0.9, dirt=0.5, emit="#ff3a08", emitk=0.35); hot2 = shine("coalhot", "#ff5a10", 3.4); hot3 = shine("coalwhite", "#ffa640", 6.0)
    for i in range(210):
        a = g.uniform(0, 6.28); q = g.random() ** 0.6; x = X + math.cos(a) * q * 0.62; y = 1.35 + math.sin(a) * q * 0.34; s = g.uniform(0.05, 0.11); block((x, y, 0.95 + 0.20 * (1 - q ** 1.5) + g.uniform(0, 0.03)), (s, s * 0.8, s * 0.7), hot3 if g.random() > 0.55 + q * 0.6 else (hot2 if g.random() < 0.75 - q * 0.45 else hot), tuple(g.uniform(-1, 1, 3)), r=s * 0.25, rough=s * 0.12, seed=i, n=3)
    # The anvil on its stump, with the blade she did not finish.
    A = (0.42, -1.05); st = surf("stump", "#6e4c30", "#24140c", "#3c2c20", scale=9, rough=0.9, bump=0.8, edge="#b08050", bumpd=0.02)
    T_ = np.linspace(0, 2 * pi, 220, endpoint=False); bark_ = 0.022 * np.abs(np.sin(T_ * 11 + 2.5 * np.sin(T_ * 3))) + 0.016 * np.sin(T_ * 29 + 3 * np.sin(T_ * 5)) + 0.05 * np.sin(T_ * 2 + 1)
    o = loft([np.stack([np.cos(T_) * r * (1 + bark_ * k), np.sin(T_) * r * (1 + bark_ * k), np.full_like(T_, z) + 0.01 * np.sin(T_ * 3)], -1) for r, z, k in ((0.45, 0, 1.6), (0.40, 0.08, 1.2), (0.375, 0.25, 1), (0.37, 0.50, 1), (0.355, 0.54, 0.7), (0.34, 0.545, 0.2), (0.2, 0.545, 0), (0.01, 0.545, 0))], st); o.location = (A[0], A[1], 0)
    tube([(A[0] + math.cos(a) * 0.392, A[1] + math.sin(a) * 0.392, 0.40 + 0.008 * math.sin(a * 2)) for a in np.linspace(0, 2 * pi, 60)], 0.020, ironm(), 8)
    anvil((A[0], A[1], 0.54), 0.12, 1.45)
    R = []
    for t in np.linspace(0, 1, 40):
        w = 0.040 * (1 - max(0, (t - 0.86) / 0.14) ** 1.6) + 0.001; R.append([(-0.62 + 1.05 * t, w * a, 0.007 * b) for a, b in ((-1, 0), (0, 1), (1, 0), (0, -1))])
    T = np.linspace(0, 1, 40)[:, None] * np.ones(4); K = np.exp(-((T - 0.34) / 0.20) ** 2); C = np.asarray(lin("#5a5258")) * (1 - K[..., None]) + np.asarray(lin("#ff5a14")) * K[..., None]; C[..., 3] = K ** 1.5 * 1.0
    o = loft(R, painted("blade", rough=0.4, metal=0.5, emitk=4.0), smooth_=False, cols=C); o.location = (A[0] + 0.06, A[1] - 0.02, 1.052); o.rotation_euler = (0.55, 0.0, -0.42)
    # What she let fall.
    hammer((-0.58, -1.86, 0.06), (0.93, -0.36, 0.03), 1.45, 0.46, 1.5); tongs((-1.25, -0.75, 0.03), (pi / 2, 0.0, 2.2), 0.62)
    ap = cloth("apron", "#7a4a2a", "#2c160c", "#4a3020", scale=6, edge="#b07a48")
    o = sheet((1.35, -1.45, 0.52), (0.62, 0.15, 0), (-0.10, 0.55, 0), 44, 44, ap, lambda P, a, b: P + np.stack([0 * a, 0 * a, 0.10 * np.sin(a * 9) * np.cos(b * 7)], -1))
    seat = [turned([(0, 0), (0.19, 0), (0.20, 0.02), (0.19, 0.045), (0, 0.045)], wood("brown"), seg=30)]      # a stool that went over
    for i in range(3): a = i * 2.1; seat.append(sweep([(math.cos(a) * 0.10, math.sin(a) * 0.10, 0.02), (math.cos(a) * 0.20, math.sin(a) * 0.20, -0.42)], [0.024, 0.018], wood("brown")))
    stool = group(seat, (1.62, -0.85, 0.19), (1.45, 0.25, 0.5)); fp_ = box((0, 0, -0.03), (9, 9, 0.1), None, bevel=0); bpy.context.view_layer.update(); settle([(o, None, 0.4)], [fp_] + [q for q in seat], 40); bpy.data.objects.remove(fp_)
    wat = surf("water", "#28323c", "#10161c", rough=0.08, bump=0.05, dirt=0, dab=0); keg((1.75, 0.95, 0), 0.36, 0.86, lid=False, water=wat); tongs((1.50, 0.80, 1.25), (0.25, -0.2, 0.3), 0.7)
    # Tools on their rail.
    beam((0.25, 1.82, 1.88), (1.32, 1.82, 1.90), 0.07, wood("dark"))
    for i, x in enumerate((0.36, 0.60, 0.83, 1.18)):
        if i == 3: hammer((x, 1.76, 1.36), (0.02, 0, 1), 1.57, 0.42, 1.1)
        else: tongs((x, 1.75, 1.86), (0.03, 0.04 * (i - 1), 0.0), 0.55 + 0.12 * (i % 2))
    boards((-2.75, 1.5, 1.95), (1, 0, 0), (0, 1, 0), 0.62, 2, 0.16, 0.035, wood("brown"), 3)
    for i in range(3): beam((-3.3, -1.7 + 1.5 * i, 3.05), (3.3, -1.7 + 1.5 * i, 3.02), 0.24, wood("dark"), i)
    # Stairs up to the open door.
    for i in range(9): block((1.95 + 0.0, 2.45 + 0.27 * i, 0.10 + 0.2 * i), (1.35, 0.30, 0.2), rockm("cold"), r=0.02, rough=0.012, seed=i + 80)
    masonry((1.27, 2.3, 0), (0, 1, 0), (0, 0, 1), 3, 3.6, rockm("cold"), 0.27, 0.5, 0.2, 51); masonry((2.63, 5.3, 0), (0, -1, 0), (0, 0, 1), 3, 3.6, rockm("cold"), 0.27, 0.5, 0.2, 52)
    for s in (-1, 1): beam((1.95 + s * 0.64, 2.12, 0), (1.95 + s * 0.64, 2.12, 2.3), 0.14, wood("dark"), 7)
    beam((1.2, 2.12, 2.34), (2.7, 2.12, 2.34), 0.18, wood("dark"), 9)
    light((X, 1.0, 1.32), (0, -2, 0.5), 88, "#ff8a3c", 0.22, "POINT"); light((X, 1.4, 1.5), (0, 0, 0), 60, "#ff9a40", 0.2, "POINT"); light((X + 0.1, 0.5, 1.15), (0.5, -2.4, 0.4), 95, "#ff8c40", 0.4)
    light((1.95, 4.4, 3.4), (1.9, 1.2, 0.4), 520, "#8ab0ff", 0.9); light((3.0, -3.2, 2.9), (0, 0, 0.6), 75, "#6c88d8", 1.6); light((2.4, 0.9, 2.6), (A[0], A[1], 0.9), 110, "#8ab0ff", 0.4); light((X + 0.5, 0.3, 1.5), (A[0], A[1], 0.95), 40, "#ff9040", 0.25)
    img, d = take(1.0, 0.6); img = img[..., :3]
    img = air(img, d, "#4a2a24", 3.6, 9.0, 0.32); u, v = project((X, 1.35, 1.0)); bh = beyond(d, 6.25, 0.1)
    img = screen(img, blaze(u, v + 0.012, 0.20, 0.19, 5, 0.86, 0.15, detail=1.5) * np.maximum(bh, 0.0)); img = screen(img, (glow(u, v - 0.05, 0.30, "#ff6a1c", 0.36) + glow(u, v - 0.02, 0.12, "#ffb050", 0.25)) * (0.25 + 0.75 * beyond(d, 4.6, 0.4)))
    a, b = project((1.95, 2.9, 2.3)); c, e = project((1.5, -0.4, 0.0)); img = screen(img, shaft((a, b), (c, e), 0.075, 0.16, "#7ea0e8", 0.40, 4))
    img = screen(img, sparks(90, (u - 0.10, 0.05, u + 0.34, v - 0.02), "#ffa040", (0.7, 2.4), 0.95, 4, streak=1.6, spread=0.9)); a, b = project((A[0] - 0.20, A[1], 1.06)); img = screen(img, glow(a, b, 0.06, "#ff6a1c", 0.5))
    img = screen(img, haze(k=0.16, scale=3, seed=8)[..., None] * hexc("#ff9a5a"))
    finish_scene(img, "forge", vig=0.5)

def parchment(at, w, h, rot=0.0, curl=0.05, seed=1, lines=(), ink="#2a1a18", col="#d6c698", dark="#80622e"):
    """A written sheet; lines: (v, u0, u1, height) of written lines in 0..1, painted as a quick hand."""
    n = 420; U, V = np.meshgrid(np.linspace(0, 1, n), np.linspace(0, 1, int(n * h / w))); g = r_(seed)
    P = lambda a, b, s: fbm(a * s + seed, b * s * h / w + 3, seed, 5)
    m = P(U, V, 3.0); e = np.minimum(np.minimum(U, 1 - U) * w, np.minimum(V, 1 - V) * h) / min(w, h)
    c = hexc(col) * (0.80 + 0.40 * m)[..., None]; k = np.clip(smooth(0.10, 0.0, e + (P(U, V, 9) - 0.5) * 0.10) + smooth(0.60, 0.78, P(U, V, 5)) * 0.35, 0, 1)[..., None]; c = c * (1 - k) + hexc(dark) * k
    pen = np.zeros_like(U)
    for (v, u0, u1, hh) in lines:
        x = u0; ph = g.uniform(0, 9, 4)
        while x < u1:
            wl = min(g.uniform(0.035, 0.12), u1 - x); m_ = (U > x) & (U < x + wl); t = (U - x) * w / (hh * h) * 1.5
            y = 0.30 * np.sin(t * 5.2 + ph[0]) + 0.18 * np.sin(t * 8.7 + ph[1]) + 0.45 * np.maximum(0, np.sin(t * 1.9 + ph[2])) ** 6 - 0.5 * np.maximum(0, np.sin(t * 1.5 + ph[3])) ** 8
            sl = 0.09 * np.hypot(1.0, 2.0 * np.cos(t * 5.2 + ph[0])); d = np.abs((V - v) / hh - y); pen = np.maximum(pen, m_ * np.clip(1.6 - d / sl, 0, 1)); x += wl + 0.014; ph = g.uniform(0, 9, 4)
    c = c * (1 - pen[..., None] * 0.88) + hexc(ink) * pen[..., None] * 0.88
    rag = (value_noise(V * 26, V * 0 + 3.3, seed) - 0.5) * 0.012 * w; rag2 = (value_noise(U * 26, U * 0 + 7.3, seed + 1) - 0.5) * 0.012 * w
    X = (U - 0.5) * w + rag * np.abs(2 * U - 1) ** 8; Y = (0.5 - V) * h + rag2 * np.abs(2 * V - 1) ** 8
    Z = 0.004 + curl * w * (np.abs(2 * U - 1) ** 5 * (0.5 + 0.5 * np.sin(V * 2.4 + seed)) + 1.2 * np.clip(V - 0.86, 0, 1) ** 2 * 20 * (0.6 + 0.4 * U) + 0.6 * np.clip(0.12 - V, 0, 1) ** 2 * 30) + 0.006 * w * np.sin(U * 9 + V * 4) + 0.010 * w * np.exp(-((V - 0.36) / 0.012) ** 2) + 0.010 * w * np.exp(-((V - 0.68) / 0.012) ** 2)
    C = np.concatenate([np.where(c < 0.04045, c / 12.92, ((np.clip(c, 0, 1) + 0.055) / 1.055) ** 2.4), np.ones(U.shape + (1,))], -1)
    o = loft(np.stack([X, Y, Z], -1), painted("parch", rough=0.85, bump=0.12), closed=False, cols=C); o.location = at; o.rotation_euler = (0, 0, rot); return o

def crown(at, s=1.0, rot=0.0, gems=("#8a1020", "#1a3a8a"), tilt=(0, 0)):
    """The King's crown: a chased band, fleurs on spikes, stones; about 0.2 wide."""
    def b():
        m = goldm(); A = np.linspace(0, 2 * pi, 241); n = 8
        R = []
        for t in np.linspace(0, 1, 26):
            k = np.abs(np.cos(A * n / 2)); tall = 0.042 + 0.085 * k ** 5 + 0.028 * np.abs(np.sin(A * n / 2)) ** 7; r = 0.098 + 0.020 * t ** 1.5; R.append(np.stack([np.cos(A) * r, np.sin(A) * r, tall * t], -1))
        o = loft(R, m, closed=False); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.006
        for z, r in ((0.004, 0.0065), (0.036, 0.005)): tube([(math.cos(a) * 0.100, math.sin(a) * 0.100, z) for a in np.linspace(0, 2 * pi, 80)], r, m, 8)
        for i in range(n):
            a = i * 2 * pi / n; c, s_ = math.cos(a), math.sin(a); r = 0.119
            for q, z, e in ((0, 0.136, 0.0125), (-0.016, 0.121, 0.0085), (0.016, 0.121, 0.0085)): ball((c * r - s_ * q, s_ * r + c * q, z), e, m, seg=14)
            ball((c * 0.112, s_ * 0.112, 0.082), (0.007, 0.007, 0.011), surf("gemw", "#e8e4f0", "#8a86a0", rough=0.1, dirt=0, dab=0), seg=12)
            j = gems[i % len(gems)]; o = ball((c * 0.103, s_ * 0.103, 0.020), (0.010, 0.014, 0.011), surf("gem" + j, j, "#100408", rough=0.05, dirt=0.3, dab=0, bump=0.0), rot=(0, 0, a), seg=18); tube([(c * 0.108 - s_ * 0.0165 * math.cos(q), s_ * 0.108 + c * 0.0165 * math.cos(q), 0.020 + 0.0135 * math.sin(q)) for q in np.linspace(0, 2 * pi, 22)], 0.0026, m, 6)
            a += pi / n
            for q in range(3): ball((math.cos(a) * 0.105, math.sin(a) * 0.105, 0.012 + 0.009 * q), 0.0035, m, seg=8)
        for i in range(48): a = i * 2 * pi / 48; ball((math.cos(a) * 0.105, math.sin(a) * 0.105, 0.043), 0.0032, m, seg=8)
    return group(new_objects(b), at, (tilt[0], tilt[1], rot), s)

def goblet(at, s=1.0, m=None, rot=(0, 0, 0)):
    return turned([(r * s, z * s) for r, z in ((0, 0), (0.038, 0), (0.040, 0.005), (0.022, 0.012), (0.008, 0.024), (0.007, 0.045), (0.013, 0.052), (0.007, 0.060), (0.009, 0.070), (0.030, 0.082), (0.040, 0.105), (0.042, 0.145), (0.044, 0.150), (0.040, 0.148), (0.036, 0.105), (0.0, 0.088))], m or goldm(), at, rot, 40)

def candelabra(at, s=1.0, arms=2, h=0.55, power=0.0, m=None, rot=0.0):
    """A branched candlestick; gives back the flames of its candles."""
    m = m or brassm(); F = []; c, q = math.cos(rot), math.sin(rot)
    turned([(r * s, z * s) for r, z in ((0, 0), (0.10, 0), (0.105, 0.012), (0.085, 0.022), (0.045, 0.040), (0.018, 0.065), (0.014, 0.11), (0.026, 0.125), (0.014, 0.14), (0.011, h * 0.5), (0.022, h * 0.52), (0.012, h * 0.55), (0.011, h * 0.86), (0.024, h * 0.90), (0.010, h * 0.93), (0.010, h))], m, at, seg=36)
    ends = [(0.0, h)] + [(sg * (0.115 + 0.10 * i), h - 0.03 - 0.05 * i) for i in range(arms) for sg in (-1, 1)]
    for x, z in ends:
        if x: tube([(at[0] + X * c * s, at[1] + X * q * s, at[2] + Z * s) for X, Z in spline([(0.0, h * 0.56, 0), (x * 0.45, h * 0.50, 0), (x * 0.95, h * 0.58, 0), (x, z, 0)], 26)[:, :2]], 0.0085 * s, m, 8)
        p = (at[0] + x * c * s, at[1] + x * q * s, at[2] + z * s); turned([(r * s, e * s) for r, e in ((0.006, -0.01), (0.034, 0.0), (0.038, 0.008), (0.018, 0.010), (0.018, 0.028), (0.0, 0.028))], m, p, seg=26)
        F.append(candle((p[0], p[1], p[2] + 0.012 * s), 0.0125 * s, (0.13 + 0.03 * math.sin(x * 40 + h * 9)) * s, power=power, seed=int(abs(x) * 100) + 3, flame=0.028 * s))
    return F

def letter():
    # A table by night, seen from the chair. One unit is ten centimetres.
    stage(); camera((0.30, -4.38, 4.9), (0.06, 0.02, 0.05), 43); ambient("#3a4a80", 0.10)
    boards((-7, -4.2, -0.12), (1, 0, 0), (0, 1, 0), 14, 13, 1.05, 0.24, surf("tablem", "#5a3822", "#1c0e08", "#33221a", scale=1.6, rough=0.5, grain=0.10, bump=0.5, edge="#a87444", edger=0.03, bumpd=0.03, vary=0.18), 5, gap=0.03)
    L = [(0.13, 0.10, 0.44, 0.030)] + [(0.215 + 0.050 * i, 0.10 + 0.0 * i, 0.90 - (0.35 if i == 8 else 0.02 * (i % 3)), 0.021) for i in range(9)] + [(0.755, 0.52, 0.86, 0.034)]
    parchment((-0.05, 0.05, 0.125), 3.0, 3.9, 0.14, 0.035, 4, L); parchment((-1.55, 1.25, 0.045), 2.6, 3.4, 0.62, 0.008, 9, [(0.15 + 0.06 * i, 0.1, 0.9, 0.022) for i in range(12)], col="#a88c60", dark="#5a4024")
    # The seal: violet-black wax, still soft, the King's crown pressed into it.
    n = 220; A, R = np.meshgrid(np.linspace(0, 2 * pi, n), np.linspace(0.001, 1, 110)); ed = 0.50 + 0.035 * np.sin(A * 3 + 1) + 0.028 * np.sin(A * 5 + 2) + 0.020 * np.sin(A * 8) + 0.10 * np.exp(-((A - 5.2) / 0.16) ** 2) + 0.06 * np.exp(-((A - 3.6) / 0.2) ** 2)
    X = np.cos(A) * R * ed; Y = np.sin(A) * R * ed; q = np.hypot(X, Y)
    Z = 0.10 * np.clip(1 - R ** 7, 0, 1) ** 0.5 + 0.035 * np.exp(-((q - 0.40) / 0.045) ** 2) - 0.035 * smooth(0.36, 0.33, q)
    u, v = X / 0.23, Y / 0.23; cr = (np.abs(u) < 1) & (v > -0.72) & (v < -0.42); t = np.interp(u, [-1, -0.92, -0.5, 0, 0.5, 0.92, 1], [0.55, 0.62, -0.05, 0.85, -0.05, 0.62, 0.55]); cr = cr | ((np.abs(u) < 0.98) & (v >= -0.32) & (v < t))
    for a, b in ((-0.95, 0.80), (0, 1.02), (0.95, 0.80)): cr = cr | (np.hypot(u - a, v - b) < 0.15)
    Z = Z + 0.040 * _soft(cr.astype(np.float32)); wax = surf("sealwax", "#3c1c58", "#140820", "#241038", scale=3, rough=0.24, bump=0.10, dirt=0.7, edge="#a878d8", edgek=0.55, edger=0.02, vary=0, dab=0.08, bumpd=0.01)
    sp = (0.72, -1.22); o = loft(np.stack([X, Y, Z], -1), wax, closed=False); o.location = (sp[0], sp[1], 0.165); o.scale = (1.12, 1.12, 1.25)
    for x, y, r in ((1.62, -1.62, 0.07), (1.74, -1.45, 0.04), (0.0, -1.55, 0.05)): ball((x, y, 0.05 if x > 1 else 0.155), (r, r * 1.2, r * 0.6), wax, seg=20)
    # Wax stick, signet, quill, ink, knife.
    aim(block((0, 0, 0), (1.5, 0.16, 0.16), wax, r=0.05, rough=0.01), (1.75, -1.75, 0.10), (2.75, -0.75, 0.10)); 
    g = goldm(); e = [tube([(math.cos(a) * 0.17, 0, 0.17 + math.sin(a) * 0.17) for a in np.linspace(0, 2 * pi, 50)], 0.035, g, 12), turned([(0, 0.0), (0.15, 0.0), (0.155, 0.03), (0.13, 0.07), (0.06, 0.11), (0, 0.11)], g, (0, -0.02, 0.33), seg=32)]; group(e, (1.72, -0.55, 0.02), (0.35, 0.95, 0.6))
    ik = surf("inkpot", "#3a4250", "#10141c", "#20303a", rough=0.18, scale=2, bump=0.12, edge="#b8c8e0", dab=0.05); turned([(0, 0), (0.40, 0), (0.46, 0.06), (0.46, 0.34), (0.36, 0.46), (0.20, 0.50), (0.19, 0.60), (0.25, 0.64), (0.25, 0.68), (0.16, 0.68), (0.15, 0.55), (0, 0.55)], ik, (1.95, 1.05, 0), seg=60)
    P = spline([(1.92, 1.02, 0.55), (2.15, 1.2, 1.25), (2.62, 1.5, 2.2), (3.25, 1.75, 2.95)], 40); tube(P, [0.030, 0.026, 0.012], surf("quillshaft", "#e8dcc0", "#a89470", rough=0.5, dirt=0, dab=0), 8)
    fm = surf("quillv", "#b8b4b4", "#4a4650", "#e4dccc", scale=5, rough=0.9, dirt=0.3, dab=0.1); T = np.gradient(P, axis=0); T /= np.linalg.norm(T, axis=1)[:, None]; gq = r_(3)
    for i in range(12, 40):
        for s_ in (-1, 1):
            t = (i - 12) / 27; w = 0.42 * math.sin(min(1, t * 2.6 + 0.12) * pi / 2) * (1 - t ** 3 * 0.75) * (1 if s_ > 0 else 0.62); side = np.cross(T[i], (0.45, -0.8, 0.45)); side /= np.linalg.norm(side); q0 = P[i]; q1 = q0 + side * s_ * w * gq.uniform(0.9, 1.08) + T[i] * 0.40; mid = q0 + side * s_ * w * 0.55 + T[i] * 0.14
            c = spline([q0, mid, q1], 8); wd = np.interp(np.linspace(0, 1, 8), [0, 0.6, 1], [0.050, 0.055, 0.004]); loft([np.stack([p_ - T[i] * w_, p_ + T[i] * w_]) for p_, w_ in zip(c, wd)], fm, closed=False)
    # The candle, burnt well down, in a pan of old brass.
    turned([(0, 0), (0.62, 0), (0.74, 0.12), (0.78, 0.13), (0.76, 0.17), (0.60, 0.06), (0.30, 0.05), (0.24, 0.24), (0.20, 0.24), (0.2, 0.05), (0, 0.05)], brassm(), (-2.05, 1.05, 0), seg=60); tube([(-2.05 - 0.72 - 0.20 * (1 - math.cos(a)), 1.05 - 0.10, 0.14 + 0.18 * math.sin(a)) for a in np.linspace(-0.4, 2 * pi - 0.4, 30)], 0.035, brassm(), 8)
    c1 = candle((-2.05, 1.05, 0.06), 0.21, 1.15, power=0, seed=3, flame=0.16)
    kn = [loft([[(x, y * (1 - max(0, (x - 1.3) / 0.6) ** 2), z) for y, z in ((-0.10, 0.0), (0, 0.022), (0.10, 0), (0, -0.022))] for x in np.linspace(0, 1.89, 30)], steelm(), smooth_=False), tube([(-0.75, 0, 0), (-0.4, 0, 0.01), (0, 0, 0)], [0.10, 0.075, 0.085], leather(), 14), tube([(0, -0.26, 0), (0, 0.26, 0)], [0.05, 0.04, 0.05], brassm(), 10), ball((-0.80, 0, 0), 0.12, brassm(), seg=20)]; group(kn, (-2.95, -1.45, 0.16), (0.2, 0, 0.30))
    light((c1[0] + 0.1, c1[1] - 0.05, c1[2] + 0.25), (0, 0, 0), 270, "#ffb870", 0.14, "POINT"); light((-3.4, 2.4, 3.2), (0, -0.6, 0), 190, "#ffb070", 0.8); light((4.6, 2.5, 3.6), (0.6, -0.8, 0), 330, "#8088f0", 1.4)
    img, d = take(1.0, 0.45); img = img[..., :3]; u, v = project(c1)
    a, b = project((sp[0], sp[1], 0.12)); img = screen(img, wisp(a + 0.012 * np.sin(np.linspace(0, 7, 26)) * np.linspace(0.3, 2.2, 26), b - np.linspace(0.01, 0.20, 26), np.linspace(0.003, 0.016, 26), "#b8a0e8", np.linspace(0.34, 0.0, 26)))
    img = candle_light(img, c1, 0.026); img = screen(img, glow(u, v, 0.5, "#ff8a34", 0.16)); img = screen(img, sparks(40, (0.05, 0.05, 0.9, 0.6), "#ffc880", (0.6, 1.6), 0.35, 6))
    finish_scene(img, "letter", vig=0.62)

def _soft(m, n=2):
    for _ in range(n): m = (m + np.roll(m, 1, 0) + np.roll(m, -1, 0) + np.roll(m, 1, 1) + np.roll(m, -1, 1)) / 5
    return m

def cushion(at, w, m, trim, rot=0.0):
    def b():
        n = 90; U, V = np.meshgrid(np.linspace(-1, 1, n), np.linspace(-1, 1, n)); e = (1 - np.abs(U) ** 3.2) * (1 - np.abs(V) ** 3.2); pin = 1 - 0.10 * (1 - np.abs(U) ** 2) * np.abs(V) ** 4 - 0.10 * (1 - np.abs(V) ** 2) * np.abs(U) ** 4
        fold = 0.05 * np.sin(np.arctan2(V, U) * 14 + 2) * np.clip(np.hypot(U, V) - 0.45, 0, 1) * e ** 0.3; dent = 0.42 * np.exp(-(np.hypot(U, V) / 0.55) ** 4)
        X, Y = U * w / 2 * pin, V * w / 2 * pin; Z = np.clip(e, 0, 1) ** 0.42 * 0.17 * w
        loft(np.stack([X, Y, 0.17 * w + Z * (1 - dent) + fold * w * 0.3], -1), m, closed=False); loft(np.stack([X, Y, 0.17 * w - Z * 0.9], -1), m, closed=False)
        r = [(X[0, i], Y[0, i]) for i in range(n)] + [(X[i, -1], Y[i, -1]) for i in range(n)] + [(X[-1, -1 - i], Y[-1, -1 - i]) for i in range(n)] + [(X[-1 - i, 0], Y[-1 - i, 0]) for i in range(n)]
        rope([(x, y, 0.17 * w) for x, y in r], 0.016 * w / 0.5, trim)
        for sx in (-1, 1):
            for sy in (-1, 1):
                c = V3(sx * w / 2 * 1.02, sy * w / 2 * 1.02, 0.17 * w); ball(c, 0.030 * w / 0.5, trim, seg=16)
                for i in range(9): a = i * 0.7; tube([c, c + V3(sx * 0.03 + 0.012 * math.cos(a), sy * 0.03 + 0.012 * math.sin(a), -0.03) * w / 0.5, c + V3(sx * 0.035 + 0.02 * math.cos(a), sy * 0.035 + 0.02 * math.sin(a), -0.10) * w / 0.5], 0.006 * w / 0.5, trim, 5)
    return group(new_objects(b), at, (0, 0, rot))

def coffer(at, s, rot=0.0, open_=1.9, fill=0, m=None, seed=1):
    """An iron-bound chest with a round lid thrown open."""
    m = m or wood("dark"); w, d, h = s; fe = brassm()
    def b():
        g = r_(seed)
        for sgn in (-1, 1):
            for i in range(3): z = h * (i + 0.5) / 3; block((0, sgn * d / 2, z), (w, 0.035, h / 3 - 0.006), m, r=0.008, rough=0.003, seed=i, n=5); block((sgn * w / 2, 0, z), (d, 0.035, h / 3 - 0.006), m, (0, 0, pi / 2), r=0.008, rough=0.003, seed=i + 5, n=5)
        box((0, 0, 0.03), (w, d, 0.04), m, bevel=0)
        for x in (-0.36, 0.0, 0.36): box((x * w, -d / 2 - 0.022, h / 2), (0.055, 0.012, h), fe, bevel=0.003); [ball((x * w, -d / 2 - 0.03, h * q), 0.011, fe, seg=10) for q in (0.12, 0.5, 0.88)]
        box((0, -d / 2 - 0.035, h * 0.82), (0.10, 0.02, 0.12), fe, bevel=0.006)
        def lid():
            for i in range(7):
                a0 = pi * i / 7; a1 = pi * (i + 1) / 7 - 0.02; A = np.linspace(a0, a1, 5); o = loft([[(x, -d / 2 - math.cos(a) * d / 2 , math.sin(a) * d * 0.42) for a in A] for x in np.linspace(-w / 2, w / 2, 12)], m, closed=False); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.03
            for x in (-0.36, 0, 0.36): o = loft([[(x * w + e, -d / 2 - math.cos(a) * (d / 2 + 0.012), math.sin(a) * (d * 0.42 + 0.012)) for a in np.linspace(0, pi, 24)] for e in (-0.028, 0.028)], fe, closed=False); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.012
        group(new_objects(lid), (0, d / 2, h), (-open_, 0, 0))
        if fill:
            go = goldm()
            for i in range(fill): x, y = g.uniform(-0.46, 0.46) * w, g.uniform(-0.44, 0.44) * d; turned([(0, 0), (0.026, 0), (0.028, 0.003), (0.026, 0.006), (0, 0.006)], go, (x, y, h * 0.80 + 0.12 * h * (1 - (2 * x / w) ** 2) + g.uniform(0, 0.03)), (g.uniform(-0.7, 0.7), g.uniform(-0.7, 0.7), 0), seg=14)
            box((0, 0, h * 0.72), (w * 0.94, d * 0.94, 0.1), go, bevel=0.02)
    return group(new_objects(b), at, (0, 0, rot))

def pillar(x, y, r, h, m, seed=1):
    turned([(r * 1.5, 0), (r * 1.5, 0.16), (r * 1.35, 0.20), (r * 1.3, 0.30), (r * 1.1, 0.36), (r, 0.40), (r, h)], m, (x, y, 0), seg=36, wob=0.03, seed=seed)
    for i in range(8): a = i * pi / 4 + 0.2; tube([(x + math.cos(a) * r * 0.98, y + math.sin(a) * r * 0.98, z) for z in (0.4, h)], r * 0.16, m, 8)

def drape(p, w, h, m, folds=7, depth=0.09, rag=0.0, seed=1, rot=0.0, gather=0.0):
    """A hanging curtain or banner from p (middle of its top)."""
    U, V = np.meshgrid(np.linspace(-1, 1, 200), np.linspace(0, 1, 90)); ph = r_(seed).uniform(0, 6, 4); k = 0.35 + 0.65 * V
    Y = depth * k * (np.sin(U * folds * pi / 2 + ph[0] + 0.7 * np.sin(U * 3 + V * 1.5 + ph[1])) + 0.35 * np.sin(U * folds * 3.1 + ph[2] + V * 2)); X = U * w / 2 * (1 - gather * np.exp(-((V - 0.62) / 0.22) ** 2)); Z = -V * h * (1 - rag * np.clip(value_noise(U * 9 + 20, U * 0 + 3.1, seed) - 0.35, 0, 1) - rag * 0.3 * value_noise(U * 40 + 60, U * 0 + 7.1, seed))
    o = loft(np.stack([X, Y, Z], -1), m, closed=False); o.location = p; o.rotation_euler = (0, 0, rot); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.01; return o

def auction():
    stage(); camera((0.10, -4.3, 1.52), (0.0, 0.0, 1.16), 37); ambient("#46507c", 0.10)
    st = rockm("cold"); flags(-4, 4, -3.4, 5.5, surf("hallfloor", "#6c6a78", "#24222c", "#46424a", scale=3, rough=0.45, bump=0.4, edge="#a8a8b8", edgek=0.4, vary=0.3), 0.8, 5); box((0, 1, -0.16), (12, 14, 0.1), surf("gapm", "#140c08", "#080404", dirt=0, dab=0), bevel=0)
    for x in (-2.35, 2.35):
        for y in (1.7, 4.0): pillar(x, y, 0.26, 5.2, st, int(x * 3 + y))
    win = lambda s, z: abs(s - 5) < 0.72 and 1.5 < z < 3.7 + math.sqrt(max(0, 0.72 ** 2 - (s - 5) ** 2))
    masonry((-6, 5.6, 0), (1, 0, 0), (0, 0, 1), 12, 8.0, st, 0.36, 0.7, 0.3, 4, hole=lambda s, z: win(s - 1, z)); arch((0, 5.5, 3.6), 0.52, 0.86, 0.45, st, 9)
    for s in (-1, 1): masonry((s * 0.78 - 0.26, 5.28, 1.45), (1, 0, 0), (0, 0, 1), 0.52, 2.3, st, 0.34, 0.45, 0.4, 60 + s, jut=0.01)
    block((0, 5.4, 1.42), (1.9, 0.5, 0.18), st, seed=3)
    for x in (-0.26, 0, 0.26): tube([(x, 5.6, 1.5), (x, 5.6, 4.3)], 0.022, ironm(), 6)
    for z in (2.0, 2.5, 3.0, 3.5): tube([(-0.6, 5.6, z), (0.6, 5.6, z)], 0.016, ironm(), 6)
    red = cloth("hang", "#4e2040", "#180a1c", "#3a1a2c", scale=5)
    for x, sd in ((-1.45, 3), (1.45, 8)): drape((x, 4.9, 4.4), 1.1, 3.5, red, 5, 0.09, 0.30, sd)
    # The block under its cloth, the cushion, and on it what it is all about.
    B = (0.02, -1.15); blk = block((B[0], B[1], 0.40), (0.92, 0.72, 0.80), wood("dark"), r=0.02, rough=0.004); blk.name = "blk"
    ve = cloth("velvet", "#5a1c2c", "#16060c", "#3c1220", scale=6, sheen=0.35, rough=0.8); o = sheet((B[0] - 1.02, B[1] - 0.86, 0.83), (2.04, 0, 0), (0, 1.72, 0), 120, 104, ve, lambda P, a, b: P + np.stack([0.0 * a, 0.0 * a, 0.01 * np.sin(a * 14) * np.sin(b * 11)], -1)); fl = box((0, 0, -0.05), (9, 9, 0.1), None, bevel=0)
    settle([(o, None, 0.5)], [blk, fl], 45); bpy.data.objects.remove(fl)
    cushion((B[0], B[1] - 0.02, 0.825), 0.56, cloth("cush", "#3c2a6c", "#120a28", "#2a1c50", scale=6, sheen=0.25, rough=0.7), goldm(), 0.12)
    crown((B[0], B[1] - 0.02, 0.985), 2.25, 0.32, ("#a01028", "#2040a0"), (-0.10, 0.05))
    # Those who served him.
    ck = cloth("hood1", "#2c2838", "#0c0a12", "#201c2a", scale=5, sheen=0.1); ck2 = cloth("hood2", "#34262a", "#0e080a", "#241c22", scale=5, sheen=0.1); tu = cloth("robe", "#241e2c", "#09070c", sheen=0.1)
    person((0.03, 0.42, 0.14), 0.0, 1.86, ck, tu, arms=(((-0.36, -0.10, 1.10), (-0.24, -0.36, 1.02)), ((0.40, -0.06, 1.16), (0.44, -0.34, 1.42))), bow=0.32, seed=3, open_=0.35, wide=1.05, robe=True)
    person((-1.02, 0.28, 0), 0.38, 1.72, ck2, tu, arms=(((-0.30, -0.12, 1.08), (-0.04, -0.34, 1.12)), ((0.30, -0.12, 1.08), (0.06, -0.34, 1.10))), bow=0.38, seed=5, open_=0.4, robe=True)
    person((1.12, 0.36, 0), -0.42, 1.70, ck2, tu, arms=(((-0.30, -0.12, 1.06), (-0.06, -0.33, 1.02)), ((0.30, -0.12, 1.06), (0.08, -0.33, 1.02))), bow=0.42, seed=8, open_=0.4, robe=True)
    hammer((0.53, 0.02, 1.62), (-0.35, -0.10, 1.0), 0.2, 0.22, 1.0) if False else group([tube([(0, 0, -0.10), (0, 0, 0.24)], [0.013, 0.015, 0.011], wood("pale"), 10), aim(turned([(0, -0.085), (0.045, -0.085), (0.052, -0.07), (0.040, -0.04), (0.046, 0), (0.040, 0.04), (0.052, 0.07), (0.045, 0.085), (0, 0.085)], wood("brown"), seg=30), (0, 0, 0.24), (0.01, 0, 0.24))], (0.50, 0.01, 1.63), (0.25, 0.35, 0.3))
    F = []
    q = V3(-1.02, 0.28, 0); R_ = Matrix.Rotation(0.38, 3, "Z") @ Vector((0.0, -0.44, 1.10 * 0.983)); hold = (q[0] + R_[0], q[1] + R_[1], R_[2] - 0.02); turned([(0, -0.10), (0.014, -0.10), (0.012, -0.02), (0.06, 0.0), (0.066, 0.012), (0.03, 0.012), (0.03, 0.03), (0, 0.03)], brassm(), hold, seg=28); F.append(candle((hold[0], hold[1], hold[2] + 0.02), 0.024, 0.17, power=9, flame=0.045))
    F += candelabra((-0.92, -1.35, 0.60), 1.05, 2, 0.58, 4.5, goldm(), 0.25); chest_box((-0.95, -1.32, 0), (0.62, 0.55, 0.60), (0, 0, 0.15), wood("brown"), 4)
    # The rest of the house, piled up.
    coffer((0.98, -1.32, 0.0), (0.78, 0.50, 0.44), -0.30, 1.75, 170, seed=2); chest_box((1.62, -0.65, 0), (0.6, 0.6, 0.74), (0, 0, 0.3), wood("brown"), 7); goblet((1.50, -0.80, 0.755), 1.7); goblet((1.72, -0.62, 0.755), 1.5, brassm()); goblet((-0.52, -1.58, 0.01), 1.6, None, (pi / 2 - 0.15, 0, 0.9)); goblet((0.72, -1.05, 0.40), 1.5, None, (0.5, 0.4, 0))
    ca = surf("plate", "#c8c4c8", "#5c5864", "#8a7a60", rough=0.3, metal=0.9, scale=5, bump=0.1, edge="#ffffff"); turned([(0, 0), (0.12, 0.0), (0.16, 0.02), (0.20, 0.022), (0.20, 0.028), (0.0, 0.01)], ca, (1.30, -1.62, 0.20), (1.15, 0.0, -0.3), seg=50)
    fr = [board((-0.36, 0, z), (0.36, 0, z), 0.09, 0.05, wood("pale"), pi / 2) for z in (0, 0.92)] + [board((x, 0, -0.04), (x, 0, 0.96), 0.09, 0.05, wood("pale"), pi / 2) for x in (-0.36, 0.36)] + [box((0, 0.01, 0.46), (0.70, 0.02, 0.90), surf("oldpaint", "#4a3a2c", "#140e0c", "#5c4a30", scale=5, rough=0.4, vary=0), bevel=0)]; group(fr, (-1.78, -0.35, 0.05), (-0.24, 0, 0.30))
    sw = [loft([[(x, y * (1 - max(0, (x - 0.9) / 0.14) ** 2), z) for y, z in ((-0.026, 0), (0, 0.007), (0.026, 0), (0, -0.007))] for x in np.linspace(0, 1.03, 30)], steelm(), smooth_=False), tube([(-0.17, 0, 0), (0, 0, 0)], 0.015, leather(), 10), tube([(0, -0.12, 0), (0, 0.12, 0)], [0.014, 0.010, 0.014], goldm(), 10), ball((-0.19, 0, 0), 0.028, goldm(), seg=18)]; group(sw, (1.30, -1.0, 1.06), (0.0, 1.32, 0.5))
    light((-1.6, 3.6, 4.6), (B[0], B[1], 1.0), 420, "#a8b4ff", 0.35); light((-0.55, -2.1, 2.5), (B[0], B[1], 1.12), 85, "#ffdca8", 0.12); light((2.6, -2.6, 2.6), (0.4, -0.6, 0.9), 40, "#8078d0", 1.2); light((0, 5.0, 3.6), (0, 0, 1), 260, "#8090e0", 1.2); light((-0.5, -1.9, 1.9), (0, 0.4, 1.4), 10, "#ffa860", 0.4)
    img, d = take(1.0, 0.6); sky_ = np.ones((fp.W, fp.W, 3), np.float32) * hexc("#8fa0d8"); img = over(sky_, img); img = air(img, d, "#2c3054", 4.6, 13.0, 0.72, 0.9)
    a, b = project((-1.75, 3.6, 4.4)); u, v = project((B[0], B[1], 1.0)); img = screen(img, shaft((a, b - 0.05), (u + 0.03, v + 0.12), 0.05, 0.17, "#98a4ec", 0.40, 6) * (0.35 + 0.65 * beyond(d, 3.2)))
    img = screen(img, glow(u, v - 0.06, 0.20, "#ffc870", 0.34) * (0.35 + 0.65 * beyond(d, 3.45, 0.15)))
    for f in F: img = candle_light(img, f, 0.0085 if f is not F[0] else 0.011, 1.0)
    img = screen(img, sparks(60, (0.2, 0.15, 0.75, 0.7), "#e8d8ff", (0.6, 1.8), 0.4, 5)); img = screen(img, haze(k=0.12, seed=4)[..., None] * hexc("#8088d8"))
    finish_scene(img, "auction", vig=0.5)

# ---------------------------------------------------------------- outdoors

def heavens(top, mid, low, sun=None, seed=1, cloud="#00000000", k=0.6, y0=0.05, y1=0.6):
    """A painted sky; sun: (x, y, r, colour, strength)."""
    x, y = grid(); t = np.clip((y - y0) / (y1 - y0), 0, 1); img = np.where((t < 0.5)[..., None], hexc(top) * (1 - 2 * t[..., None]) + hexc(mid) * 2 * t[..., None], hexc(mid) * (2 - 2 * t[..., None]) + hexc(low) * (2 * t[..., None] - 1))
    wx = fbm(x * 2 + 5, y * 3, seed + 5, 4) - 0.5; c = fbm(x * 2.2 + wx * 1.6, y * 5.5 + wx * 2, seed, 6); c2 = fbm(x * 2.2 + wx * 1.6 + 0.04, y * 5.5 + wx * 2 + 0.12, seed, 6); m = smooth(0.44, 0.66, c); lit = np.clip((c - c2) * 7 + 0.35, 0, 1)
    if sun: img = screen(img, glow(sun[0], sun[1], sun[2], sun[3], sun[4]) + glow(sun[0], sun[1], sun[2] * 0.35, sun[3], sun[4] * 0.8))
    d = hexc(cloud[:7]); col = d * (1 - lit[..., None] * 0.75) + (hexc(low) * 0.9) * lit[..., None] * 0.75; return (img * (1 - (m * k)[..., None]) + col * (m * k)[..., None]).astype(np.float32)

def terrain(x0, x1, y0, y1, f, m, n=220, cols=None):
    X, Y = np.meshgrid(np.linspace(x0, x1, n), np.linspace(y0, y1, n)); return loft(np.stack([X, Y, f(X, Y)], -1), m, closed=False)

def stones_on(n, box_, f, m, size=(0.04, 0.16), seed=1):
    g = r_(seed)
    for i in range(n):
        x, y = g.uniform(box_[0], box_[1]), g.uniform(box_[2], box_[3]); s = g.uniform(*size) * (0.5 + g.random() ** 3); block((x, y, float(f(np.array(x), np.array(y))) + s * 0.15), (s * 1.4, s, s * 0.8), m, (0, 0, g.uniform(0, 3)), r=s * 0.35, rough=s * 0.12, seed=i, n=4)

def grass(n, box_, f, m, h=(0.08, 0.28), seed=1, lean=0.3, keep=None):
    """Tufts of dry blades, all in one mesh."""
    g = r_(seed); V = []; F = []
    for i in range(n):
        x, y = g.uniform(box_[0], box_[1]), g.uniform(box_[2], box_[3])
        if keep and not keep(x, y): continue
        z = float(f(np.array(x), np.array(y)))
        for j in range(int(g.integers(5, 12))):
            a = g.uniform(0, 6.28); L = g.uniform(*h); w = 0.006 + 0.004 * g.random(); dx, dy = math.cos(a) * L * g.uniform(0.1, 0.6) + lean * L, math.sin(a) * L * g.uniform(0.1, 0.6); bx, by = x + g.uniform(-0.05, 0.05), y + g.uniform(-0.05, 0.05); k = len(V)
            for t in (0, 0.45, 0.8): V += [(bx + dx * t ** 1.8 - w * (1 - t), by + dy * t ** 1.8, z + L * t), (bx + dx * t ** 1.8 + w * (1 - t), by + dy * t ** 1.8, z + L * t)]
            V.append((bx + dx, by + dy, z + L * 0.95)); F += [(k, k + 1, k + 3, k + 2), (k + 2, k + 3, k + 5, k + 4), (k + 4, k + 5, k + 6)]
    return obj("grass", V, F, m)

def straw(k="old"): return surf("thatch" + k, *dict(old=("#7e6c50", "#2a2018", "#50483a"), gold=("#c09a54", "#5a3c1c", "#8a7040"))[k], scale=16, grain=0.10, rough=0.95, bump=0.9, bumpd=0.02, vary=0.22, dab=0.25)

def hut(at, rot, w=3.0, d=2.6, h=1.5, roof=1.5, seed=1, sag=0.10, door=True, lit=False):
    """A poor house: daub between crooked posts, a roof of old straw."""
    g = r_(seed); da = surf("daub", "#8a7a64", "#3c3028", "#5e5244", scale=2.6, rough=0.95, bump=0.6, vary=0.15, dab=0.3); wd = wood("grey"); th = straw()
    def b():
        for (x0, y0, x1, y1) in ((-w / 2, -d / 2, w / 2, -d / 2), (w / 2, -d / 2, w / 2, d / 2), (-w / 2, d / 2, -w / 2, -d / 2)):
            u = V3(x1 - x0, y1 - y0, 0); L = np.linalg.norm(u); u /= L; c = V3((x0 + x1) / 2, (y0 + y1) / 2, h / 2); block(c, (L, 0.14, h), da, (0, 0, math.atan2(u[1], u[0])), r=0.03, rough=0.03, seed=seed, n=9); n = max(2, int(L / 0.8))
            for i in range(n + 1): p = V3(x0, y0, 0) + u * L * i / n; beam(p + V3(g.uniform(-0.04, 0.04), 0, -0.1), p + V3(g.uniform(-0.05, 0.05), 0, h + 0.05), 0.13, wd, i)
            for z in (0.08, h * 0.55, h): beam(V3(x0, y0, z) - u * 0.1, V3(x1, y1, z + g.uniform(-0.05, 0.05)) + u * 0.1, 0.12, wd, int(z * 9))
            if L > 2: beam(V3(x0, y0, 0.1) + u * L / n, V3(x0, y0, h * 0.55), 0.09, wd, 5)
        dk = surf("darkin", "#120d0c", "#060404", dirt=0, dab=0); gl = shine("winlit", "#ff9a3c", 2.2)
        for s in (-1, 1):                                  # gables
            n = 9
            for i in range(n):
                x = -w / 2 + w * (i + 0.5) / n; hh = roof * (1 - abs(2 * x / w)) + 0.02; block((x, s * d / 2, h + hh / 2), (hh, w / n - 0.01, 0.06), wd, (pi / 2, pi / 2, 0), r=0.01, rough=0.006, seed=i, n=4)
        if door: box((w * 0.12, -d / 2 - 0.05, 0.62), (0.72, 0.10, 1.24), dk, bevel=0); [beam((w * 0.12 + q * 0.40, -d / 2 - 0.08, 0), (w * 0.12 + q * 0.40, -d / 2 - 0.08, 1.30), 0.10, wd, 3) for q in (-1, 1)]; beam((w * 0.12 - 0.5, -d / 2 - 0.09, 1.32), (w * 0.12 + 0.5, -d / 2 - 0.09, 1.29), 0.12, wd, 4)
        box((-w * 0.27, -d / 2 - 0.06, 0.95), (0.36, 0.08, 0.32), gl if lit else dk, bevel=0); [beam((-w * 0.27 + e[0], -d / 2 - 0.10, 0.95 + e[1]), (-w * 0.27 + e[2], -d / 2 - 0.10, 0.95 + e[3]), 0.05, wd, 2) for e in ((-0.22, 0.18, 0.22, 0.18), (-0.22, -0.18, 0.22, -0.18), (0, -0.18, 0, 0.18))]
        S = math.hypot(w / 2 + 0.35, roof * (1 + 0.7 / w)); ang = math.atan2(roof, w / 2); n = 8; Ln = d + 0.7
        for s in (-1, 1):
            for i in range(n):
                u0 = S * i / n - 0.05; u1 = S * (i + 1) / n + 0.13; Y, T = np.meshgrid(np.linspace(-Ln / 2, Ln / 2, 90), np.linspace(0, 1, 9)); rag = (value_noise(Y * 9 + 40 + i * 7, Y * 0 + i, seed + i) - 0.5) * 0.20 + (value_noise(Y * 34 + 90, Y * 0 + i, seed) - 0.5) * 0.12
                X = u0 + (u1 - u0 + rag) * T; Z = 0.06 + 0.10 * T + 0.03 * np.sin(Y * 7 + i) * T - sag * np.sin(X / S * pi) * np.cos(Y / Ln * pi) ; o = loft(np.stack([X, Y, Z], -1), th, closed=False); q = o.modifiers.new("t", "SOLIDIFY"); q.thickness = 0.05
                M = Matrix(((s * math.cos(ang), 0, s * math.sin(ang)), (0, 1, 0), (-math.sin(ang), 0, math.cos(ang)))).to_4x4(); M.translation = (0, 0, h + roof); o.matrix_world = M
        tube([(0, y, h + roof + 0.10 - sag * 0.5 * math.cos(y / Ln * pi) + 0.02 * math.sin(y * 9)) for y in np.linspace(-Ln / 2, Ln / 2, 24)], 0.13, th, 10, 0.4, seed)
    return group(new_objects(b), at, (0, 0, rot))

def wheel(at, r, rot=0.0, tilt=0.0, m=None):
    m = m or wood("brown")
    def b():
        n = 6
        for i in range(n): o = loft([[(math.cos(a) * q, y, math.sin(a) * q) for q, y in ((r * 0.84, -0.035), (r * 0.84, 0.035), (r * 0.97, 0.035), (r * 0.97, -0.035))] for a in np.linspace(i * 2 * pi / n + 0.01, (i + 1) * 2 * pi / n - 0.01, 12)], m, caps=True, smooth_=False)
        loft([[(math.cos(a) * q, y, math.sin(a) * q) for q, y in ((r * 0.97, -0.03), (r * 0.97, 0.03), (r, 0.03), (r, -0.03))] for a in np.linspace(0, 2 * pi, 60)], ironm(), smooth_=False)
        for i in range(10): a = i * 2 * pi / 10; sweep([(math.cos(a) * 0.08, 0, math.sin(a) * 0.08), (math.cos(a) * r * 0.86, 0, math.sin(a) * r * 0.86)], [0.026, 0.020, 0.024], m, 8, 0.1, i)
        turned([(0, -0.13), (0.05, -0.13), (0.07, -0.08), (0.10, -0.03), (0.10, 0.03), (0.07, 0.08), (0.05, 0.13), (0, 0.13)], m, (0, 0, 0), (pi / 2, 0, 0), seg=24); tube([(0, -0.16, 0), (0, 0.16, 0)], 0.03, ironm(), 10)
    return group(new_objects(b), at, (tilt, 0, rot))

def wagon(at, rot, seed=1):
    """A loaded supply wagon; it runs along x, its tail at +x. Gives back where its lantern hangs."""
    burl = cloth("burlap", "#a88c60", "#4a3820", "#7a6444", scale=7, sheen=0.1); burl2 = cloth("burlap2", "#8a7a68", "#38302a", "#645648", scale=7, sheen=0.1); wd = wood("brown"); out = {}
    def b():
        L, w, z = 2.5, 1.15, 0.80
        boards((-L / 2, -w / 2, z), (1, 0, 0), (0, 1, 0), L, 6, w / 6, 0.05, wd, 3)
        for s in (-1, 1):
            for i in range(2): board((-L / 2, s * (w / 2 + 0.04 * i), z + 0.13 + 0.19 * i), (L / 2, s * (w / 2 + 0.04 * i), z + 0.13 + 0.19 * i), 0.17, 0.035, wd, pi / 2 - s * 0.2, i + 3)
            for x in (-1.1, -0.35, 0.4, 1.12): beam((x, s * (w / 2 + 0.03), z - 0.12), (x, s * (w / 2 + 0.13), z + 0.52), 0.07, wd, 4)
        for i in range(2): board((L / 2 + 0.02, -w / 2, z + 0.13 + 0.19 * i), (L / 2 + 0.02, w / 2, z + 0.13 + 0.19 * i), 0.17, 0.035, wd, pi / 2, i + 13)
        for x in (-0.78, 0.80): beam((x, -w / 2 - 0.2, 0.52), (x, w / 2 + 0.2, 0.52), 0.11, wd, 5); [wheel((x, s * (w / 2 + 0.22), 0.52), 0.52, 0, s * 0.05) for s in (-1, 1)]; beam((x, -w / 2 + 0.1, 0.70), (x, w / 2 - 0.1, 0.70), 0.14, wd, 6)
        for s in (-1, 1): beam((-L / 2, s * 0.34, 0.72), (-L / 2 - 1.7, s * 0.30, 0.42), 0.08, wd, 8)
        B = [sack((0.85, -0.26, z + 0.02), 0.27, burl, (0, 0, 0.4), 1), sack((0.86, 0.28, z + 0.02), 0.27, burl2, (0, 0, 1.4), 2), sack((0.34, -0.28, z + 0.02), 0.27, burl2, (0, 0, 2.4), 3), sack((0.35, 0.26, z + 0.02), 0.28, burl, (0, 0, 3.4), 4), sack((0.60, 0.05, z + 0.38), 0.27, burl, (0.10, 0.15, 0.2), 5), keg((-0.28, 0.24, z + 0.02), 0.25, 0.68), keg((-0.28, -0.29, z + 0.02), 0.24, 0.66), chest_box((-0.86, 0, z + 0.02), (0.60, 0.95, 0.55), (0, 0, 0.04), wood("pale"), 3)]
        br = surf("crust", "#c08444", "#5c2e10", "#e0b070", scale=6, rough=0.8, bump=0.3)
        for i in range(5): ball((-0.9 + 0.11 * i, -0.28 + 0.13 * (i % 3), z + 0.64 + 0.02 * i), (0.12, 0.09, 0.07), br, (0, 0, i), 20)
        ch = surf("cheese", "#d8a848", "#a86c20", "#c89038", scale=5, rough=0.6, bump=0.1); turned([(0, 0), (0.15, 0), (0.165, 0.03), (0.165, 0.09), (0.15, 0.12), (0, 0.12)], ch, (-0.80, 0.26, z + 0.60), seg=30)
        beam((1.22, -w / 2 - 0.10, z), (1.24, -w / 2 - 0.12, 2.05), 0.06, wd, 9); beam((1.24, -w / 2 - 0.12, 2.02), (1.52, -w / 2 - 0.20, 2.05), 0.05, wd, 9)
        rope(spline([(1.1, -0.62, z + 0.55), (0.6, -0.42, z + 0.62), (0.58, 0, z + 0.92), (0.6, 0.42, z + 0.60), (1.1, 0.62, z + 0.55)], 40), 0.014)
    e = group(new_objects(b), at, (0, 0, rot)); bpy.context.view_layer.update(); return e, tuple(e.matrix_world @ Vector((1.50, -1.15 / 2 - 0.19, 2.02)))

def dead_tree(at, h, m, seed=1, r=None, lean=0.0):
    g = r_(seed)
    def limb(p, d, L, r, k):
        P = [np.array(p, float)]; d = np.array(d, float)
        for i in range(7): d = d + g.normal(0, 0.20, 3) + V3(0, 0, 0.03); d /= np.linalg.norm(d); P.append(P[-1] + d * L / 7)
        tube(P, [r, r * 0.75, r * 0.45 if k else r * 0.05], m, 10 if k > 1 else 6, 0.35, seed)
        if k:
            for i in range(3 if k > 1 else 4): q = P[int(g.integers(3, 8))]; a = g.uniform(0, 6.28); limb(q, d * 0.7 + V3(math.cos(a), math.sin(a) * 0.6, g.uniform(-0.1, 0.6)) * 0.8, L * g.uniform(0.45, 0.7), r * 0.42, k - 1)
    a = set(bpy.context.scene.objects); limb((0, 0, 0), (lean, 0, 1), h * 0.62, r or h * 0.045, 3); return group([o for o in bpy.context.scene.objects if o not in a], at)

def village():
    stage(); camera((0.25, -6.3, 1.95), (0.05, 0.6, 1.40), 35); ambient("#8a90a0", 0.32)
    rut = lambda X, Y: X - 0.35 * np.sin(Y * 0.35) - 0.25
    f = lambda X, Y: 0.16 * (fbm(X * 0.9 + 30, Y * 0.9 + 30, 5, 5) - 0.5) + 0.05 * (fbm(X * 5 + 30, Y * 5 + 30, 6, 3) - 0.5) - 0.10 * np.exp(-((np.abs(rut(X, Y)) - 0.72) / 0.13) ** 2) + 0.05 * np.exp(-((np.abs(rut(X, Y)) - 0.98) / 0.12) ** 2) + 0.10 * smooth(1.6, 3.4, np.abs(X))
    terrain(-9, 9, -6, 16, f, surf("mud", "#6a5a4a", "#241c18", "#3c342e", scale=2.2, rough=0.62, bump=0.8, vary=0, dab=0.25), 300)
    o = box((0, 4, -0.115), (18, 20, 0.05), surf("puddle", "#5a5c60", "#3a3c42", rough=0.27, bump=0.02, dirt=0, dab=0), bevel=0)
    stones_on(70, (-4, 4, -5, 5), f, rockm("grey"), (0.05, 0.16), 3); grass(420, (-6, 6, -5, 8), f, surf("drygrass", "#8a7c56", "#3a3222", scale=3, vary=0, dirt=0.3), (0.08, 0.30), 4, 0.25, lambda x, y: abs(x) > 1.5)
    hut((-3.55, 2.3, 0), 0.62, 3.2, 2.8, 1.55, 1.75, 3); hut((3.9, 4.6, 0), -0.55, 3.0, 2.8, 1.5, 1.7, 7, lit=False); hut((-1.4, 9.2, 0), 0.15, 3.4, 2.8, 1.6, 1.9, 9); hut((-7.2, 7.0, 0), 0.4, 3.4, 3, 1.6, 1.9, 12); hut((5.6, 11, 0), -0.2, 3.4, 3, 1.6, 1.9, 14)
    dead_tree((1.55, 7.2, 0), 5.4, surf("deadbark", "#4a423e", "#1a1614", scale=6, rough=0.95, bump=0.7), 5, lean=0.15)
    for i in range(6): beam((-5.2 + i * 0.62, -0.7 + 0.10 * i, -0.1), (-5.2 + i * 0.62 + 0.04 * (-1) ** i, -0.7 + 0.10 * i, 0.85 + 0.12 * (i % 3)), 0.08, wood("grey"), i)
    beam((-5.4, -0.75, 0.62), (-2.0, -0.2, 0.52), 0.07, wood("grey"), 3)
    e, lp = wagon((1.62, -1.35, 0.0), pi + 0.55, 2); fl = lantern(lp, 1.25, 85, k=12)
    gr = [cloth("rag%d" % i, *c, scale=6) for i, c in enumerate((("#4a443e", "#14110f", "#342c28"), ("#4c3c34", "#160f0c", "#382a24"), ("#3e424a", "#101216", "#2c2e34")))]
    P = [person((-1.55, -1.25, 0), 0.95, 1.74, gr[0], arms=(((-0.24, -0.16, 1.12), (0.02, -0.24, 1.16)), ((0.24, -0.16, 1.12), (0.02, -0.25, 1.12))), bow=0.12, seed=2, wide=0.80, length=0.80, robe=0.42, open_=0.2, turn=0.15)]
    P.append(person((-0.95, -0.55, 0), 0.75, 1.20, gr[1], bow=-0.10, seed=4, wide=0.95, robe=0.35, length=0.78, open_=0.35, arms=(((-0.22, -0.02, 1.10), (-0.20, -0.14, 0.88)), None)))
    def stick(): sweep([(0.30, -0.42, 0.0), (0.33, -0.40, 0.7), (0.30, -0.38, 1.32)], [0.018, 0.015, 0.02], wood("grey"), 8, 0.4, 3)
    P.append(person((-2.35, -0.25, 0), 1.0, 1.58, gr[2], arms=(None, ((0.32, -0.20, 1.10), (0.30, -0.38, 1.20))), lean=0.22, bow=0.30, seed=6, wide=0.85, length=0.86, extra=stick))
    P.append(person((-0.66, 0.75, 0), 0.45, 1.72, gr[1], bow=0.10, seed=9, wide=0.78, length=0.88)); P.append(person((-1.80, 1.55, 0), 0.65, 1.80, gr[0], hood=False, hair=surf("hairm2", "#3a3634", "#121010", scale=10, dab=0), bow=0.15, seed=12, wide=0.76, length=0.76, open_=0.25))
    again(P[3], (0.78, 3.1, 0), 0.15, 0.95); again(P[0], (-0.62, 3.6, 0), 0.4, 1.0); again(P[1], (0.10, 2.7, 0), 0.3, 0.95); again(P[2], (-1.95, 3.9, 0), 0.6, 1.02); again(P[4], (1.25, 4.6, 0), -0.2, 0.98)
    light((-1.5, 9, 5.5), (0, -1, 0.6), 1500, "#e8d8b0", 3.0); light((-6, -5, 6), (0, 0, 0.8), 160, "#8898c0", 4.0); light((fl[0] - 0.6, fl[1] - 0.8, fl[2] - 0.1), (1.6, -1.4, 1.0), 30, "#ffac58", 0.4)
    img, d = take(1.0, 0.62); sky = heavens("#3a4256", "#7c7a78", "#d8c090", (0.42, 0.46, 0.34, "#ffe0a0", 0.55), 11, "#3e4250", 0.7, 0.0, 0.55)
    img = over(sky, img); fogc = blur(sky, 40) * 0.92; x, y = grid(); img = air(img, np.minimum(d, 60), fogc, 6.0, 21.0, 0.93, 0.72)
    img = screen(img, haze(k=0.35, scale=2.4, seed=9, stretch=3.4)[..., None] * hexc("#c8b48c") * beyond(d, 6.4, 1.2) * smooth(0.30, 0.55, y)[..., None] * (1 - smooth(0.62, 0.8, y))[..., None])
    u, v = project(fl); img = screen(img, glow(u, v, 0.26, "#ff9a38", 0.42) + glow(u, v, 0.075, "#ffd080", 0.7))
    r = sparks(260, (0, 0, 1, 1), "#c8ccd4", (0.7, 1.6), 0.30, 7, streak=5, angle=1.75, spread=0.06, glowk=0.2); img = screen(img, r)
    finish_scene(img, "village", vig=0.5)

def painted_loft(R, cols, m):
    c = np.asarray(cols, float); c = np.where(c < 0.04045, c / 12.92, ((np.clip(c, 0, 1) + 0.055) / 1.055) ** 2.4)
    return loft(R, m, closed=False, cols=np.concatenate([c, np.ones(c.shape[:2] + (1,))], -1))

def loaf(at, L=0.36, w=0.17, h=0.12, rot=0.0, cut=1.0, seed=1):
    """A slashed loaf; cut < 1 leaves its cut face open at that length."""
    U, A = np.meshgrid(np.linspace(0, cut, 150), np.linspace(-0.15 * pi, 1.15 * pi, 90)); e = np.clip(1 - np.abs(2 * U - 1) ** 2.6, 0, 1) ** 0.5; n = fbm(U * 9 + seed, A * 3 + 5, seed, 5); s = np.zeros_like(U)
    for q in (0.2, 0.36, 0.52, 0.68, 0.84): s = np.maximum(s, np.exp(-((U - q - 0.05 * (A - pi / 2)) / 0.022) ** 2) * np.exp(-((A - pi / 2) / 0.8) ** 4))
    r = 1 + 0.05 * (n - 0.5) - 0.07 * s + 0.05 * np.exp(-((((U * 6.2 + 0.25) % 1) - 0.72) / 0.12) ** 2) * np.exp(-((A - pi / 2) / 0.8) ** 4)
    c = hexc("#b8702c") * (0.65 + 0.7 * n)[..., None]; k = np.clip(np.sin(A), 0, 1)[..., None]; c = c * (0.45 + 0.62 * k); c = c * (1 - s[..., None]) + hexc("#ecc888") * s[..., None]; fl = smooth(0.58, 0.72, fbm(U * 14, A * 6, seed + 3, 4))[..., None] * k * 0.45; c = c * (1 - fl) + hexc("#e8d4ac") * fl
    e_ = [painted_loft(np.stack([(U - 0.5) * L, np.cos(A) * e * r * w / 2, np.maximum(0.002, 0.25 * h + np.sin(A) * e * r * h * 0.75)], -1), c, painted("crumb", rough=0.75, bump=0.25))]
    if cut < 1: q = float((1 - abs(2 * cut - 1) ** 2.6) ** 0.5); o = ball(((cut - 0.5) * L, 0, 0.42 * h), (0.006, w * 0.47 * q, h * 0.52 * q), surf("bread", "#ecd8a8", "#c89c5c", scale=30, rough=0.95, bump=0.5, dab=0), seg=30); e_.append(o)
    return group(e_, at, (0, 0, rot))

def boot(at, rot=0.0, m=None, s=1.0):
    m = m or leather()
    def b():
        A = np.linspace(0, 2 * pi, 30, endpoint=False); R = []
        for z, y, rx, ry in ((0.30, 0.02, 0.058, 0.065), (0.295, 0.02, 0.066, 0.074), (0.24, 0.02, 0.062, 0.070), (0.17, 0.02, 0.054, 0.062), (0.11, 0.012, 0.050, 0.066), (0.075, -0.03, 0.050, 0.105), (0.045, -0.055, 0.052, 0.135), (0.018, -0.06, 0.054, 0.142), (0.0, -0.06, 0.050, 0.138)): R.append([(math.cos(a) * rx * (1 + 0.04 * math.sin(a * 3 + z * 60)), y + math.sin(a) * ry, z + 0.012 * math.sin(a * 2 + 1) * (z > 0.2)) for a in A])
        loft(R, m); turned([(0, 0.27), (0.056, 0.27)], surf("gapm", "#140c08", "#080404", dirt=0, dab=0), (0, 0.02, 0), seg=20)
    return group(new_objects(b), at, (0, 0, rot), s)

def bed(at, rot, blanket, seed=1):
    """A bed that is made. Gives back the blanket, which still has to fall, and what it falls on."""
    wd = wood("brown"); W_, L = 1.0, 1.95; T = []
    def b():
        for x in (-W_ / 2, W_ / 2): beam((x, 0, 0), (x, 0, 0.62), 0.09, wd, 3); beam((x, L, 0), (x, L, 1.12), 0.09, wd, 5); board((x, 0, 0.34), (x, L, 0.34), 0.20, 0.04, wd, pi / 2, 3); ball((x, 0, 0.65), 0.06, wd, seg=16); ball((x, L, 1.15), 0.06, wd, seg=16)
        for z in (0.36, 0.50): board((-W_ / 2, 0, z), (W_ / 2, 0, z), 0.13, 0.035, wd, pi / 2, 4)
        for z in (0.5, 0.68, 0.86, 1.02): board((-W_ / 2, L, z), (W_ / 2, L, z), 0.15, 0.035, wd, pi / 2, 6)
        li = cloth("linen", "#ece4d4", "#aca294", "#ccc4b8", scale=5, bump=0.25, vary=0.04, dab=0.10, dirt=0.6)
        T.append(block((0, L / 2, 0.48), (W_ - 0.06, L - 0.10, 0.22), li, r=0.08, rough=0.012, seed=seed, n=9)); p = cushion((0, L - 0.30, 0.55), 0.66, li, li); p.scale = (1.0, 0.62, 0.62)
        for o in p.children:
            if len(o.data.vertices) < 6000: o.hide_render = True
    e = group(new_objects(b), at, (0, 0, rot)); bpy.context.view_layer.update(); M = e.matrix_world
    q = sheet((-0.74, 0.10, 0.64), (1.48, 0, 0), (0, 1.22, 0), 84, 74, blanket, lambda P, a, b: P + np.stack([0 * a, 0 * a, 0.012 * np.sin(a * 17 + seed) * np.sin(b * 9)], -1)); a = verts(q); set_verts(q, a @ np.array(M.to_3x3()).T + np.array(M.translation))
    def fold():                                             # the linen turned down over it
        U, V = np.meshgrid(np.linspace(-1, 1, 60), np.linspace(0, 1, 20)); x = U * 0.60; z = 0.635 + 0.022 * np.sin(V * pi) - np.clip(np.abs(x) - 0.46, 0, 1) * 1.9 + 0.006 * np.sin(U * 9 + V * 4); o = loft(np.stack([np.clip(x, -0.505, 0.505), 1.14 + 0.24 * V + 0.01 * np.sin(U * 6), z], -1), cloth("linen", "#d8d0c0", "#8c8478"), closed=False); w = o.modifiers.new("t", "SOLIDIFY"); w.thickness = 0.02
    group(new_objects(fold), at, (0, 0, rot)); return q, T[0]

def inn():
    stage(); camera((0.42, -4.20, 1.80), (-0.08, 0.6, 0.86), 34); ambient("#6a6490", 0.20)
    wd = wood("brown"); pl = surf("limewash", "#a08a6c", "#584434", "#7c6850", scale=1.6, rough=0.95, bump=0.45, vary=0.05, dab=0.35, bumpd=0.02)
    boards((-3.4, -4.0, -0.03), (0, 1, 0), (-1, 0, 0), 7.4, 1, 0.1, 0.06, wd); boards((3.6, -4.0, -0.03), (0, 1, 0), (-1, 0, 0), 7.2, 28, 0.25, 0.06, surf("floorb", "#7a5636", "#2c1a10", "#503624", scale=7, rough=0.5, grain=0.10, bump=0.45, edge="#b88a58", edgek=0.4, edger=0.01, vary=0.25, bumpd=0.012), 5, gap=0.012)
    D = (0.95, 0.82, 2.05)                                  # the door: x, width, height
    for a, b, z0, z1 in ((-3.2, D[0] - D[1] / 2, 0, 3.2), (D[0] + D[1] / 2, 3.4, 0, 3.2), (D[0] - D[1] / 2, D[0] + D[1] / 2, D[2], 3.2)): box(((a + b) / 2, 3.0, (z0 + z1) / 2), (b - a, 0.16, z1 - z0), pl, bevel=0)
    for y0, y1, z0, z1 in ((-4, 1.35, 0, 3.2), (2.05, 3, 0, 3.2), (1.35, 2.05, 0, 1.05), (1.35, 2.05, 1.95, 3.2)): box((-3.2, (y0 + y1) / 2, (z0 + z1) / 2), (0.16, y1 - y0, z1 - z0), pl, bevel=0)
    box((3.2, -0.5, 1.6), (0.16, 7, 3.2), pl, bevel=0)
    for x in (-3.1, -1.75, -0.45, 0.42, 1.48, 2.6): beam((x, 2.90, 0), (x + 0.03, 2.90, 3.2), 0.16, wood("dark"), int(x * 7))
    beam((-3.2, 2.88, 2.15), (3.2, 2.88, 2.17), 0.15, wood("dark"), 4)
    for y in (-0.9, 0.5, 1.9): beam((-3.3, y, 2.78), (3.3, y, 2.76), 0.22, wood("dark"), int(y * 5)); beam((-3.09, y + 0.3, 0), (-3.09, y + 0.3, 2.9), 0.15, wood("dark"), int(y * 9))
    boards((-3.4, -4, 2.95), (1, 0, 0), (0, 1, 0), 6.8, 24, 0.3, 0.04, wood("dark"), 9)
    # The window, small panes, moon outside.
    for q in (1.35, 1.70, 2.05): beam((-3.1, q, 1.02), (-3.1, q, 1.98), 0.05, wood("dark"), 2)
    for z in (1.05, 1.35, 1.65, 1.95): beam((-3.1, 1.32, z), (-3.1, 2.08, z), 0.045, wood("dark"), 3)
    box((-3.3, 1.7, 1.5), (0.02, 1.2, 1.4), shine("moonpane", "#5a78c0", 0.9), bevel=0)
    # The door stands ajar; behind it there is only dark.
    box((D[0], 8.5, 1.6), (6, 0.1, 5), surf("darkin", "#120d0c", "#060404", dirt=0, dab=0), bevel=0)
    def leaf_():
        boards((0, 0, 0.02), (0, 0, 1), (1, 0, 0), D[2] - 0.05, 5, D[1] / 5, 0.045, wood("brown"), 6)
        for z in (0.35, 1.65): board((0.02, -0.035, z), (D[1] - 0.05, -0.035, z), 0.11, 0.03, wood("brown"), pi / 2)
        tube([(D[1] - 0.12 + 0.045 * math.cos(a), -0.05, 1.0 + 0.045 * math.sin(a)) for a in np.linspace(0, 2 * pi, 20)], 0.009, ironm(), 6)
    group(new_objects(leaf_), (D[0] - D[1] / 2, 2.95, 0), (0, 0, 0.95))
    # Beds, made alike. Boots stand before two of them.
    bl = [cloth("wool%d" % i, *c, scale=7, bump=0.5) for i, c in enumerate((("#7a3428", "#2a0e0a", "#5a241c"), ("#4a5a48", "#161e16", "#364434"), ("#7a3428", "#2a0e0a", "#5a241c")))]
    B = [bed((-2.30, 0.80, 0), 0.0, bl[0], 1), bed((-0.98, 0.85, 0), 0.0, bl[1], 2)]; settle([(q, None, 1.2) for q, _ in B], [t for _, t in B], 36)
    for x, y in ((-2.42, 0.50), (-1.12, 0.52)): boot((x, y, 0), 0.12); boot((x + 0.17, y + 0.02, 0), -0.10)
    # Travelling cloaks on their pegs, more than there are guests.
    board((1.62, 2.84, 1.78), (3.0, 2.84, 1.78), 0.13, 0.04, wd, pi / 2)
    for i, x in enumerate((1.80, 2.14, 2.48, 2.82)):
        sweep([(x, 2.82, 1.76), (x, 2.68, 1.80)], 0.014, wd); m = cloth("cl%d" % i, *(("#3e4a5c", "#10141c"), ("#5c4632", "#1c120a"), ("#4a3440", "#160c14"), ("#4c5040", "#14160e"))[i], scale=6)
        U = np.linspace(0, 2 * pi, 60, endpoint=False); loft([np.stack([x + np.cos(U) * w * (1 + 0.16 * np.sin(U * 7 + i) * t), 2.72 + np.sin(U) * w * 0.55 * (1 + 0.16 * np.sin(U * 7 + i) * t), np.full_like(U, 1.80 - 1.25 * t - 0.03 * np.sin(U * 3 + i) * t)], -1) for t, w in zip(np.linspace(0, 1, 24), np.interp(np.linspace(0, 1, 24), [0, 0.06, 0.25, 1], [0.015, 0.06, 0.125, 0.19]))], m)
    # The table is laid for one.
    tz = 0.80; T = (0.28, -1.72); boards((T[0] - 1.15, T[1] - 0.48, tz - 0.03), (1, 0, 0), (0, 1, 0), 2.3, 5, 0.195, 0.06, surf("tablet", "#8a6240", "#38200f", "#5c4028", scale=8, rough=0.45, grain=0.09, bump=0.4, edge="#d0a068", edgek=0.6, edger=0.012, vary=0.15, bumpd=0.01), 7)
    for x in (-0.95, 0.95): [beam((T[0] + x, T[1] + y, 0), (T[0] + x, T[1] + y, tz - 0.05), 0.10, wd, 3) for y in (-0.33, 0.33)]
    loaf((T[0] - 0.02, T[1] + 0.02, tz), 0.50, 0.25, 0.17, 0.22, 0.80, 3); sl = surf("bread", "#ecd8a8", "#c89c5c", scale=30, rough=0.95, bump=0.5, dab=0); cr = surf("crust2", "#a8662a", "#5c300e", scale=12, rough=0.8)
    for i in range(2):
        o = turned([(0, 0), (0.098, 0), (0.108, 0.006), (0.108, 0.020), (0.098, 0.026), (0, 0.026)], cr, (T[0] + 0.30 + 0.10 * i, T[1] - 0.07 - 0.04 * i, tz + 0.012 + 0.02 * i), (0.05 + 0.22 * i, -0.10 - 0.25 * i, 0), 40, 0.03, i); o.scale = (1, 0.72, 1); o = turned([(0, 0.0275), (0.094, 0.0275)], sl, o.location, tuple(o.rotation_euler), 40); o.scale = (1, 0.72, 1)
    ce = surf("glaze", "#7c8a86", "#2c3634", "#5a5040", scale=5, rough=0.25, bump=0.1, edge="#dce8e4", edger=0.005); turned([(0, 0), (0.05, 0), (0.055, 0.012), (0.10, 0.035), (0.125, 0.075), (0.128, 0.080), (0.118, 0.076), (0.09, 0.038), (0.0, 0.030)], ce, (T[0] - 0.58, T[1] - 0.10, tz), seg=50); turned([(0, 0.060), (0.112, 0.060)], surf("broth", "#a8622a", "#5a2c10", "#c88a3c", scale=9, rough=0.15, bump=0.05), (T[0] - 0.58, T[1] - 0.10, tz), seg=40)
    turned([(0, 0), (0.055, 0), (0.075, 0.05), (0.08, 0.10), (0.06, 0.16), (0.045, 0.19), (0.052, 0.23), (0.046, 0.23), (0, 0.18)], ce, (T[0] + 0.72, T[1] + 0.14, tz), seg=40); goblet((T[0] + 0.52, T[1] + 0.22, tz), 1.0, surf("pewter", "#a8a8ac", "#48484e", rough=0.4, metal=0.85, edge="#ffffff", edger=0.005))
    c1 = candle((T[0] - 0.33, T[1] + 0.22, tz + 0.03), 0.030, 0.20, power=0, seed=6, flame=0.045); turned([(0, 0), (0.09, 0), (0.105, 0.02), (0.10, 0.025), (0.04, 0.012), (0.036, 0.05), (0, 0.05)], brassm(), (T[0] - 0.33, T[1] + 0.22, tz), seg=40)
    aim(loft([[(x, y * (1 - max(0, (x - 0.13) / 0.05) ** 2), z) for y, z in ((-0.012, 0), (0, 0.002), (0.012, 0), (0, -0.002))] for x in np.linspace(0, 0.18, 14)], steelm(), smooth_=False), (T[0] + 0.02, T[1] - 0.30, tz + 0.006), (T[0] + 0.22, T[1] - 0.26, tz + 0.006)); tube([(T[0] - 0.17, T[1] - 0.335, tz + 0.01), (T[0] - 0.07, T[1] - 0.318, tz + 0.01)], 0.010, wood("dark"), 8)
    # Somebody has already drawn up the stool.
    st = [turned([(0, 0.44), (0.17, 0.44), (0.18, 0.455), (0.17, 0.485), (0, 0.485)], wd, seg=36)] + [sweep([(math.cos(a) * 0.10, math.sin(a) * 0.10, 0.45), (math.cos(a) * 0.18, math.sin(a) * 0.18, 0)], [0.022, 0.017], wd) for a in (0.4, 2.5, 4.6)]; group(st, (-0.55, -0.82, 0))
    light((c1[0], c1[1], c1[2] + 0.05), (0, 0, 0), 20, "#ffac58", 0.04, "POINT"); light((2.95, 0.2, 1.0), (-1.2, 0.6, 0.6), 230, "#ffa058", 0.7); light((T[0] - 0.7, T[1] + 0.5, 2.1), (T[0], T[1], tz), 16, "#ffb870", 0.3)
    light((-3.05, 1.7, 1.55), (-0.6, 1.2, 0.3), 42, "#7c9cff", 0.6); light((D[0] + 0.30, 5.6, 3.5), (D[0] - 0.1, 2.0, 0), 330, "#a8b8c0", 0.10); light((0.2, -4.4, 1.9), (0, -1.6, 0.9), 14, "#ffb47a", 0.8)
    # Whoever stands in the doorway is not seen, only the shadow.
    gh = [cap((0, 0, 0.0), (0, 0, 1.35), 0.10, 0.13), ball((0, 0, 1.62), (0.085, 0.09, 0.13)), cap((-0.17, 0, 1.36), (-0.25, 0, 0.45), 0.045, 0.028), cap((0.17, 0, 1.36), (0.27, 0, 0.45), 0.045, 0.028), cap((-0.15, 0, 1.38), (0.15, 0, 1.38), 0.06, 0.06)]
    for o in gh: o.visible_camera = False
    group(gh, (D[0] + 0.10, 3.35, 0), (0, 0, 0.0), 1.08)
    img, d = take(1.0, 0.55); img = img[..., :3]; img = air(img, d, "#4a3040", 4.0, 9.0, 0.30)
    img = candle_light(img, c1, 0.0125); a, b = project((T[0] - 0.02, T[1], tz + 0.16)); n = 30; t = np.linspace(0, 1, n)
    for i, (dx, ph) in enumerate(((-0.02, 0.0), (0.03, 2.0), (0.07, 4.0))): img = screen(img, wisp(a + dx + 0.014 * np.sin(t * 6 + ph) * (0.4 + t), b - 0.02 - t * 0.17, 0.003 + 0.012 * t, "#f0dcc0", 0.26 * np.sin(np.clip(t, 0.02, 0.98) * pi) ** 0.8))
    a, b = project((-0.58 + T[0], T[1] - 0.10, tz + 0.08)); img = screen(img, wisp(a + 0.010 * np.sin(t * 7 + 1), b - t * 0.12, 0.003 + 0.010 * t, "#f0dcc0", 0.22 * np.sin(np.clip(t, 0.02, 0.98) * pi)))
    a, b = project((-3.1, 1.7, 1.7)); u, v = project((-1.4, 0.9, 0.0)); img = screen(img, shaft((a, b), (u, v), 0.05, 0.12, "#88a0f0", 0.25, 4)); img = screen(img, sparks(50, (0.05, 0.2, 0.95, 0.7), "#ffd8a0", (0.6, 1.5), 0.32, 8))
    finish_scene(img, "inn", vig=0.5)

def dummy(at, rot=0.0, seed=1):
    """A straw man on a post, much hit."""
    th = straw("gold"); bu = cloth("burlap3", "#9a8460", "#41331f", "#6e5c40", scale=7); g = r_(seed)
    def b():
        beam((0, 0.03, -0.1), (0.02, 0.03, 1.9), 0.09, wood("grey"), seed); beam((-0.68, 0, 1.40), (0.68, 0, 1.38), 0.07, wood("grey"), seed + 1); join([ball((0, 0, 1.12), (0.21, 0.17, 0.30)), ball((0, 0, 1.32), (0.25, 0.16, 0.14)), cap((-0.2, 0, 1.38), (-0.48, 0, 1.38), 0.09, 0.075), cap((0.2, 0, 1.38), (0.48, 0, 1.38), 0.09, 0.075)], 0.02, 3, bu, disp=0.05, dscale=0.12); ball((0.01, -0.02, 1.72), (0.125, 0.125, 0.155), bu, seg=30)
        for z, r in ((0.93, 0.20), (1.16, 0.225), (1.56, 0.075)): rope([(math.cos(a) * r, math.sin(a) * r * 0.84, z + 0.02 * math.sin(a)) for a in np.linspace(0, 2 * pi, 40)], 0.016)
        for c, n, l, d in (((0, 0, 0.88), 60, 0.32, (0, 0, -1)), ((-0.50, 0, 1.38), 26, 0.20, (-1, 0, -0.3)), ((0.50, 0, 1.38), 26, 0.20, (1, 0, -0.3)), ((0.10, -0.14, 1.2), 22, 0.16, (0.4, -1, -0.8))):
            for i in range(n): q = V3(*c) + g.normal(0, 0.05, 3); e = V3(*d) + g.normal(0, 0.28, 3); tube([q, q + e * l * 0.5, q + e * l * g.uniform(0.8, 1.2) + V3(0, 0, -0.03)], [0.008, 0.007, 0.004], th, 4)
    return group(new_objects(b), at, (g.uniform(-0.08, 0.08), g.uniform(-0.12, 0.12), rot))

def palisade(a, b, h, m, seed=1, gap=None, r=0.13):
    g = r_(seed); a = V3(*a); b = V3(*b); L = np.linalg.norm(b - a); n = int(L / (r * 1.95))
    for i in range(n):
        p = a + (b - a) * (i + 0.5) / n; hh = h * g.uniform(0.93, 1.06); q = r * g.uniform(0.85, 1.1)
        if gap and gap[0] < p[0] < gap[1]: continue
        tube([p, p + V3(g.uniform(-0.04, 0.04), 0, hh * 0.5), p + V3(g.uniform(-0.05, 0.05), 0, hh), p + V3(0, 0, hh + 0.30)], [q, q, q * 0.96, 0.01], m, 12, 0.25, seed + i)

def yard():
    stage(); camera((0.45, -5.9, 1.42), (0.10, 1.0, 1.50), 35); ambient("#8c80a0", 0.22)
    f = lambda X, Y: 0.10 * (fbm(X * 0.8 + 30, Y * 0.8 + 30, 5, 5) - 0.5) + 0.04 * (fbm(X * 6 + 30, Y * 6 + 30, 6, 3) - 0.5)
    terrain(-12, 12, -6, 18, f, surf("yardsoil", "#8c7050", "#3c2a1e", "#5e4a38", scale=1.8, rough=0.9, bump=0.8, vary=0, dab=0.25), 300); stones_on(60, (-5, 5, -5, 6), f, rockm("warm"), (0.04, 0.12), 3); grass(200, (-7, 7, -5, 8), f, surf("drygrass", "#9a8252", "#40321c", scale=3, vary=0, dirt=0.3), (0.06, 0.22), 4, 0.25, lambda x, y: fbm(np.array([[x * 0.8 + 9]]), np.array([[y * 0.8 + 9]]), 3, 3)[0, 0] > 0.55)
    wd = wood("grey"); palisade((-11, 9.5, 0), (11, 9.5, 0), 2.7, wood("dark"), 3, gap=(0.7, 3.1), r=0.16); palisade((-6.2, -1, 0), (-7.4, 9.5, 0), 2.7, wood("dark"), 5, r=0.16)
    for x in (0.6, 3.2): beam((x, 9.4, 0), (x, 9.4, 4.1), 0.30, wood("dark"), 3)
    beam((0.1, 9.4, 3.75), (3.7, 9.4, 3.75), 0.28, wood("dark"), 5)
    for x, y in ((-4.6, 7.6), (-2.9, 7.6)):                    # the watch tower
        for z in (0,): beam((x, y, 0), (x + (0.2 if x < -4 else -0.2), y, 3.9), 0.18, wood("dark"), 4); beam((x, y + 1.5, 0), (x + (0.2 if x < -4 else -0.2), y + 1.5, 3.9), 0.18, wood("dark"), 6)
    boards((-4.9, 7.3, 3.9), (1, 0, 0), (0, 1, 0), 2.3, 8, 0.26, 0.08, wood("dark"), 3); palisade((-4.9, 7.35, 3.9), (-2.6, 7.35, 3.9), 0.55, wood("dark"), 9, r=0.09)
    for x in (-4.7, -2.8): beam((x, 7.5, 3.9), (x, 7.5, 5.5), 0.12, wood("dark"), 3)
    for s in (-1, 1): boards((-3.75, 7.1, 6.35), (s * 0.80, 0, -0.60), (0, 1, 0), 1.6, 7, 0.28, 0.05, wood("dark"), 5)
    D = [dummy((1.15, 3.6, 0), -0.25, 2), dummy((3.0, 5.2, 0), -0.4, 6), dummy((-3.0, 4.6, 0), 0.4, 9)]; again(D[1], (-0.4, 6.6, 0), 0.1)
    # A frame with far too many ropes over it.
    for x in (-3.9, -1.75): beam((x, 0.75, 0), (x, 0.75, 2.75), 0.17, wd, 3); beam((x, 0.75, 1.0), (x, 1.45, 0), 0.10, wd, 2)
    beam((-4.2, 0.75, 2.70), (-1.45, 0.75, 2.72), 0.18, wd, 5); g = r_(6)
    for i in range(9):
        x = -3.7 + i * 0.225; l = g.uniform(0.7, 2.1); r = 0.022; q = 0.75 - 0.12; P = [(x, 0.75 + 0.13, 2.72 - l * 0.7), (x, 0.75 + 0.13, 2.65), (x, 0.75, 2.84), (x, q, 2.65)]
        if i % 3 == 1: w = 0.16; P = [(x, 0.87, 2.4), (x, 0.88, 2.7), (x, 0.75, 2.84), (x, q, 2.65)] + [(x + w * math.sin(t), q - 0.03, 2.65 - l * 0.32 * (1 - math.cos(t))) for t in np.linspace(0.2, 2 * pi * 3 - 0.2, 40)]
        else: P += [(x + 0.02 * math.sin(k), q, 2.65 - l * k / 6) for k in range(1, 7)]
        rope(spline(P, 90), r)
    # And the heap of it.
    C = [coil((1.75, -2.05, 0.02), 0.52, 0.034, 5, 4, seed=1), coil((0, 0, -9), 0.44, 0.032, 4, 3, seed=5, rot=(0, 0, 2))]
    for x, y, z, r, s, k in ((2.55, -1.35, 0.02, 1.0, 1.1, 0), (1.95, -1.95, 0.32, 2.2, 0.92, 1), (2.45, -1.45, 0.38, 4.2, 0.95, 1), (2.15, -1.65, 0.62, 5.0, 0.9, 1), (1.25, -1.15, 0.02, 3.0, 1.0, 1), (3.2, -0.6, 0.02, 0.6, 1.1, 0), (3.1, -0.7, 0.38, 1.6, 1.0, 1), (-2.9, -0.35, 0.02, 1.2, 1.0, 0), (-2.85, -0.30, 0.34, 3.2, 0.9, 1)): again(C[k], (x, y, z), r, s)
    rope([(x, -2.75 + 0.22 * math.sin(x * 2.3) + 0.10 * math.sin(x * 5), float(f(np.array(x), np.array(-2.75))) + 0.035) for x in np.linspace(-3.4, 1.9, 120)], 0.034)
    # The sergeant.
    gam = cloth("gambeson", "#7a5a3c", "#2a1a10", "#543c2a", scale=5); skn = surf("skinm", "#a8745a", "#5a3226", "#8c4c3c", scale=9, rough=0.6, bump=0.25, vary=0.05, dab=0.15); red = cloth("scloak", "#6a241c", "#200a08", "#461814", scale=5); gb = surf("greyb", "#b8b0a4", "#6a625a", scale=20, dirt=0.5, dab=0.1)
    def kit():
        h_ = 1.42 + 0.225; turned([(0.0, 0.205), (0.04, 0.200), (0.085, 0.165), (0.108, 0.10), (0.112, 0.070), (0.150, 0.045), (0.195, 0.022), (0.198, 0.016), (0.150, 0.036), (0.108, 0.058)], ironm(), (0, -0.01, h_ - 0.015), (0.06, 0, 0), 60); sweep([(0.38, -0.30, 0.0), (0.38, -0.29, 0.9), (0.37, -0.28, 1.36)], [0.016, 0.015, 0.018], wood("pale"), 10, 0.05)
        for z in (0.98, 1.08, 1.18, 1.28): tube([(math.cos(a) * 0.196, math.sin(a) * 0.194, z) for a in np.linspace(pi, 2 * pi, 30)], 0.006, gam, 5)
        rope(spline([(math.cos(a) * 0.235 + 0.02, math.sin(a) * 0.215 - 0.01, 1.20 + 0.32 * math.cos(a - 2.5)) for a in np.linspace(0, 2 * pi, 40)], 90), 0.022); rope(spline([(math.cos(a) * 0.245 + 0.02, math.sin(a) * 0.222 - 0.01, 1.16 + 0.32 * math.cos(a - 2.45)) for a in np.linspace(0, 2 * pi, 40)], 90), 0.022)
        tube([(0.16, 0.02, 0.98), (0.24, 0.10, 0.55), (0.27, 0.16, 0.28)], [0.022, 0.024, 0.012], leather(), 10); tube([(0.10, -0.06, 1.06), (0.21, 0.03, 1.02)], 0.012, brassm(), 8)
    person((-0.62, -1.25, 0), 0.42, 1.86, red, gam, skn, hood=False, beard=gb, hair=gb, arms=(((-0.42, 0.06, 1.12), (-0.20, -0.14, 0.99)), ((0.33, -0.06, 1.12), (0.38, -0.27, 1.26))), seed=4, wide=1.18, length=0.80, open_=0.95, extra=kit, belt=True, bow=0.02, turn=0.10, robe=0.55)
    light((5.5, 11, 4.2), (-0.6, -1, 0.8), 3600, "#ffb466", 1.2); light((-6, -6, 5), (0, 0, 1), 420, "#8c94d0", 4.0); light((2.6, -4.6, 2.2), (-0.6, -1.2, 1.3), 120, "#ffc09a", 1.0)
    img, d = take(1.0, 0.62); sky = heavens("#4a4668", "#a87868", "#f4b468", (0.70, 0.47, 0.42, "#ffc878", 0.65), 23, "#4c3e54", 0.8, 0.0, 0.54); img = over(sky, img); img = air(img, np.minimum(d, 60), blur(sky, 40), 5.2, 24.0, 0.85, 0.75); x, y = grid()
    img = screen(img, haze(k=0.40, scale=2.4, seed=12, stretch=3.2)[..., None] * hexc("#e8a868") * beyond(d, 6.8, 1.4) * (smooth(0.34, 0.55, y) * (1 - smooth(0.62, 0.8, y)))[..., None])
    img = screen(img, rays(0.70, 0.47, "#ffc070", 0.30, 22, 4, reach=0.9, near=0.05) * (0.3 + 0.7 * beyond(d, 6.5, 1.0))); img = screen(img, glow(0.70, 0.47, 0.30, "#ffb050", 0.25)); img = screen(img, sparks(110, (0.1, 0.35, 1, 0.9), "#ffd890", (0.6, 2.0), 0.45, 5))
    finish_scene(img, "yard", vig=0.5)

def crag(x0, x1, y0, y1, top, depth, m, seed=1, face=0.0, n=150, rough=0.9, ends=(0, 0)):
    """A cliff: flat above, its edge broken, falling away in columns and ledges."""
    U, V = np.meshgrid(np.linspace(0, 1, n), np.linspace(0, 1, n)); X = x0 + (x1 - x0) * U; g = fbm(X * 0.7 + seed, V * 9 + seed, seed, 5) - 0.5; col = np.abs(np.sin(X * 2.6 + 4 * (fbm(X * 0.5, X * 0 + seed, seed, 3) - 0.5) * 4)) ** 0.5
    lip = 0.35; t = np.clip((V - lip) / (1 - lip), 0, 1); s = np.clip(V / lip, 0, 1); led = np.floor(t * 9 + g * 3) / 9
    Y = y1 + (y0 - y1) * s; Y = np.where(V > lip, y0 + (face * (0.6 * t + 0.4 * led)) + np.sign(y0 - y1) * (rough * (col - 0.5) * 0.8 * np.clip(t * 8, 0, 1) + g * rough * 2.0 * np.clip(t * 5, 0, 1)), Y + np.sign(y0 - y1) * (s ** 6) * g * 0.8)
    Z = np.where(V > lip, top - t * depth + 0.15 * g, top + 0.25 * (fbm(X * 0.9 + 9, Y * 0.9 + 40, seed, 4) - 0.5))
    e = np.maximum(ends[0] * smooth(0.45, 0.0, U + g * 0.3), ends[1] * smooth(0.55, 1.0, U + g * 0.3)); Z = Z - (e > 0.02) * (np.floor(e * 5 + g * 2) / 5 * 0.6 + e * 0.4) * (depth + top) * 0.7; o = loft(np.stack([X, Y, Z], -1), m, closed=False); return o

def fir(at, h, m, seed=1):
    """A fir with hanging, ragged boughs."""
    g = r_(seed); tube([at, (at[0], at[1], at[2] + h)], [h * 0.022, h * 0.004], surf("firbark", "#4a3a30", "#1a1210", dirt=0.3), 7); V = []; F = []; n = 15
    for i in range(n):
        t = i / n; z = h * (0.12 + 0.86 * t); r = h * 0.21 * (1 - t) ** 0.85 + 0.02 * h; k = int(9 + 7 * (1 - t))
        for j in range(k):
            a = j * 2 * pi / k + g.uniform(-0.3, 0.3); L = r * g.uniform(0.65, 1.15); w = 0.34 * L + 0.015 * h; c, s = math.cos(a), math.sin(a); b = len(V); m_ = 5
            for q in range(m_ + 1):
                u = q / m_; ww = w * (math.sin(min(1, u * 1.6 + 0.15) * pi / 2)) * (1 - u ** 2) * g.uniform(0.7, 1.25); x, y, zz = c * L * u, s * L * u, z - L * 0.55 * u ** 1.4 + 0.05 * L * u
                V += [(at[0] + x - s * ww, at[1] + y + c * ww, at[2] + zz - ww * 0.55), (at[0] + x, at[1] + y, at[2] + zz), (at[0] + x + s * ww, at[1] + y - c * ww, at[2] + zz - ww * 0.55)]
            for q in range(m_): F += [(b + q * 3, b + q * 3 + 1, b + q * 3 + 4, b + q * 3 + 3), (b + q * 3 + 1, b + q * 3 + 2, b + q * 3 + 5, b + q * 3 + 4)]
    return obj("fir", V, F, m, False)

def bridge():
    stage(); camera((0.95, -6.0, 2.15), (-0.05, 1.6, 1.12), 34); ambient("#7c90a8", 0.26)
    rk = surf("cliff", "#7a7c84", "#2a2c34", "#54504c", scale=1.3, rough=0.9, bump=0.9, edge="#b8bcc4", edgek=0.4, edger=0.05, vary=0, dab=0.35, moss="#4a5438", bumpd=0.05); far = surf("cliff2", "#74787f", "#30343c", scale=1.0, rough=0.95, bump=0.9, vary=0, dab=0.35, moss="#3e4a38", bumpd=0.06)
    crag(-9, 9, -2.9, -9, 0.0, 9, rk, 3, 0.4); crag(-16, 14, 9.5, 24, 0.7, 16, far, 8, -1.2, rough=1.5); crag(-22, -5.0, 5.5, 13, 3.0, 18, far, 14, -1.0, rough=1.6, ends=(0, 1)); crag(5.5, 24, 7.0, 15, 4.2, 18, far, 19, -1.0, rough=1.6, ends=(1, 0)); crag(-26, 26, 23, 40, 5.5, 24, far, 25, -2, rough=2.4)
    fm = surf("firs", "#3c4c40", "#0e1614", "#283430", scale=3, rough=1.0, vary=0.3, dab=0.2, dirt=0.4); g = r_(4)
    for i in range(16): x = -14 + 27 * (i + g.uniform(0.1, 0.9)) / 16; fir((x, g.uniform(11, 17), 0.6), g.uniform(4.0, 7.0), fm, i) if abs(x + 1.3) > 1.0 else None
    for i, (x, y, z, h) in enumerate(((-7.5, 7.5, 3.0, 5.0), (-6.2, 8.4, 3.0, 4.0), (-9.5, 8.0, 3.0, 6.0), (8.2, 9.0, 4.2, 5.0), (9.8, 9.8, 4.2, 6.0), (7.4, 10.2, 4.2, 3.8))): fir((x, y, z), h, fm, i + 40)
    # The bridge: two cables, boards on them, hand ropes, and what holds them together.
    A, B = V3(0.10, -3.0, 0.10), V3(-1.0, 9.6, 0.85); w = 0.62; n = 58; gg = r_(7); wd = wood("grey"); U = lambda t: A + (B - A) * t + V3(0, 0, -1.35 * 4 * t * (1 - t) * 0.62); side = V3(1, 0.09, 0); H = lambda t: 1.02 - 0.22 * 4 * t * (1 - t) * 0.6
    ts = np.linspace(0, 1, 90)
    for s in (-1, 1):
        rope([U(t) + side * s * w * 0.86 + V3(0, 0, -0.05) for t in ts], 0.042); rope([U(t) + side * s * (w + 0.10) + V3(0, 0, H(t)) for t in ts], 0.040); rope([U(t) + side * s * (w + 0.05) + V3(0, 0, H(t) * 0.52 + 0.02 * math.sin(t * 60)) for t in ts], 0.020)
        for i in range(28): t = (i + 0.5) / 28; p = U(t) + side * s * w * 0.86; q = U(t) + side * s * (w + 0.10) + V3(0, 0, H(t)); rope([p + V3(0, 0, -0.08), (p + q) / 2 + V3(0.02 * s, gg.uniform(-0.03, 0.03), 0), q + V3(0, 0, 0.03)], 0.014, n=60)
    for i in range(n):
        if i in (9, 10, 23, 31, 32): continue
        t = (i + 0.5) / n; c = U(t); k = gg.uniform(-0.05, 0.05); o = board(c - side * (w + gg.uniform(-0.05, 0.05)) + V3(0, k, gg.uniform(-0.015, 0.02)), c + side * (w + gg.uniform(-0.05, 0.05)) + V3(0, -k, gg.uniform(-0.015, 0.02)), 0.17, 0.045, wd, gg.uniform(-0.10, 0.10), i, rough=0.010)
    for s in (-1, 1):
        for e, m_ in ((A, 1.0), (B, 1.15)): p = e + side * s * (w + 0.16); tube([p + V3(0, 0, -0.6), p + V3(s * 0.03, 0, 0.7), p + V3(s * 0.05, 0, 1.55 * m_)], [0.13, 0.115, 0.10], wood("dark"), 14, 0.35, s + 3); [rope([p + V3(math.cos(a) * 0.135, math.sin(a) * 0.135, 1.02 + a * 0.0085) for a in np.linspace(0, 2 * pi * 4, 90)], 0.030)]
    p = A + side * (w + 0.16); q = A - side * (w + 0.16)
    # His sign and his box.
    group([board((-0.32, 0, 0), (0.32, 0.0, 0.03), 0.30, 0.035, wood("pale"), pi / 2, 3)] + [turned([(0, 0), (0.055, 0), (0.06, 0.008), (0.055, 0.016), (0, 0.016)], goldm(), (0.13 * i, -0.02, 0.015), (pi / 2, 0, 0), 24) for i in (-1, 0, 1)], tuple(p + V3(0.12, -0.17, 1.28)), (0.05, 0.08, 0.10)); coffer(tuple(p + V3(0.62, -0.42, 0.02)), (0.46, 0.32, 0.24), -0.35, 1.7, 60, seed=4)
    fl = lantern(tuple(q + V3(-0.10, -0.32, 1.50)), 1.25, 46, k=12); beam(tuple(q + V3(-0.05, 0.05, 1.42)), tuple(q + V3(-0.10, -0.42, 1.52)), 0.06, wood("dark"), 2)
    # The man.
    T_ = 0.225; c = U(T_); ck = cloth("bcloak", "#4a4a44", "#141412", "#34302a", scale=5); tu = cloth("btunic", "#5c4430", "#1c120a")
    def pole():
        sweep([(0.42, -0.24, 0.0), (0.42, -0.24, 1.2), (0.42, -0.24, 2.25)], 0.017, wood("brown"), 10, 0.05); o = plate([(0, 0.0), (0.035, 0.05), (0.16, 0.02), (0.20, 0.13), (0.17, 0.26), (0.05, 0.21), (0.022, 0.30), (0.0, 0.62), (-0.022, 0.30), (-0.05, 0.22), (-0.15, 0.17), (-0.04, 0.09)], 0.014, steelm(), (0.42, -0.24, 2.18), (0, 0, 0.2), bevel=0.006)
        for i in range(60): a = i * 2 * pi / 60 + gg.uniform(-0.1, 0.1); q = V3(math.cos(a) * 0.20, math.sin(a) * 0.165 - 0.01, 1.47 + 0.02 * gg.random()); e = V3(math.cos(a), math.sin(a), 0); tube([q - e * 0.08 + V3(0, 0, 0.05), q + e * 0.03 + V3(0, 0, 0.03), q + e * 0.08 + V3(0, 0, -0.07 - 0.05 * gg.random())], [0.022, 0.024, 0.004], surf("pelt", "#7a6a58", "#2a211a", scale=12, rough=1.0), 6)
    person(tuple(c + V3(0, 0, 0.03)), 0.12, 1.88, ck, tu, arms=(((-0.36, -0.14, 1.10), (-0.34, -0.42, 1.24)), ((0.36, -0.06, 1.12), (0.42, -0.23, 1.22))), seed=6, wide=1.12, length=0.84, open_=0.22, robe=0.45, extra=pole, bow=0.05, beard=surf("beardb", "#4a3828", "#1a100a", dab=0, scale=20), belt=True)
    light((-5, 13, 8), (0, 0, 0.5), 3000, "#c8e0f0", 3.0); light((-7, -5, 6), (0, 0, 1), 300, "#8098c0", 4.0); light((3, -5, 3.4), (0, -1, 1.2), 60, "#b8c0d8", 2.0)
    img, d = take(1.0, 0.62); sky = heavens("#46586c", "#8ea2ac", "#d8dccc", (0.40, 0.30, 0.42, "#f4ecd0", 0.55), 31, "#4c5c6e", 0.75, 0.0, 0.5); img = over(sky, img); x, y = grid(); fogc = blur(sky, 50) * 0.55 + hexc("#a8bcc0") * 0.42
    img = air(img, np.minimum(d, 70), fogc, 6.0, 34.0, 0.95, 0.62); low = smooth(0.52, 0.80, y)[..., None] * beyond(d, 6.5, 1.5); img = img * (1 - low * 0.62) + hexc("#8ea6ae") * low * 0.62
    img = screen(img, haze(k=0.55, scale=2.6, seed=15, stretch=2.8)[..., None] * hexc("#b8ccd0") * beyond(d, 7.5, 2.0) * smooth(0.36, 0.62, y)[..., None])
    u, v = project(fl); img = screen(img, glow(u, v, 0.20, "#ff9a38", 0.42) + glow(u, v, 0.06, "#ffd080", 0.6)); img = screen(img, rays(0.40, 0.28, "#e8f0e0", 0.22, 20, 7, a0=0.1, a1=3.0, reach=0.8, near=0.05) * beyond(d, 7, 1.5))
    finish_scene(img, "bridge", vig=0.5)

def sword(at, d, roll=0.0, L=0.92, m=None, s=1.0):
    """A plain soldier's sword: the hand at `at`, the blade along d."""
    m = m or steelm()
    def b():
        loft([[(0.02 + x, y * (1 - max(0, (x - L * 0.86) / (L * 0.14)) ** 2 * 0.98), z * (1 - 0.6 * x / L)) for y, z in ((-0.027, 0), (-0.010, 0.0055), (0.010, 0.0055), (0.027, 0), (0.010, -0.0055), (-0.010, -0.0055))] for x in np.linspace(0, L, 40)], m, smooth_=False)
        tube([(-0.17, 0, 0), (-0.08, 0, 0), (0, 0, 0)], [0.013, 0.016, 0.013], leather(), 12); beam((0.0, -0.11, 0), (0.0, 0.11, 0), 0.026, ironm(), 2); ball((-0.195, 0, 0), (0.026, 0.026, 0.016), ironm(), seg=18)
    e = group(new_objects(b), (0, 0, 0), (0, 0, 0), s); q = Vector(d).to_track_quat("X", "Z"); e.rotation_euler = (q.to_matrix() @ Matrix.Rotation(roll, 3, "X")).to_euler(); e.location = at; return e

def ditch():
    stage(); camera((0.15, -4.55, 2.02), (0.0, 0.5, 0.78), 36); ambient("#76849c", 0.26)
    f = lambda X, Y: 1.45 * smooth(0.95, 2.3, Y + 0.35 * (fbm(X * 0.9 + 20, Y * 0 + 3.3, 8, 4) - 0.5)) + 0.55 * smooth(-2.2, -3.6, Y) + 0.16 * (fbm(X * 1.1 + 30, Y * 1.1 + 30, 5, 5) - 0.5) + 0.10 * (fbm(X * 4 + 30, Y * 4 + 30, 6, 4) - 0.5)
    terrain(-8, 8, -4.5, 12, f, surf("clayey", "#6c5846", "#221a16", "#443a34", scale=2.2, rough=0.7, bump=0.9, vary=0, dab=0.3), 340); stones_on(80, (-4, 4, -3, 2.2), f, rockm("grey"), (0.04, 0.17), 3); grass(620, (-5, 5, 1.6, 4.0), f, surf("drygrass", "#8a8058", "#363020", scale=3, vary=0, dirt=0.3), (0.12, 0.42), 4, 0.25); grass(90, (-4, 4, -3.4, 1.0), f, surf("drygrass", "#8a8058", "#363020"), (0.08, 0.22), 7, 0.2)
    box((0, -0.8, -0.055), (9, 2.6, 0.02), surf("puddle", "#5a5c60", "#3a3c42", rough=0.24, bump=0.02, dirt=0, dab=0), bevel=0)
    g = r_(9); rt = surf("deadbark", "#4a423e", "#1a1614", scale=6, rough=0.95, bump=0.7)
    for i in range(16): x = g.uniform(-3.4, 3.4); tube(spline([(x, 2.05, 1.32), (x + g.uniform(-0.1, 0.1), 1.55, 1.20), (x + g.uniform(-0.2, 0.2), 1.35, 0.95), (x + g.uniform(-0.3, 0.3), 1.25, 0.62)], 24), [0.030, 0.022, 0.006], rt, 7, 0.4, i)
    dead_tree((2.7, 3.7, 1.25), 4.2, rt, 11, lean=-0.35); dead_tree((-4.3, 6.4, 1.3), 4.6, rt, 4, lean=0.2)
    ck = [cloth("dcl%d" % i, *c, scale=6) for i, c in enumerate((("#4c4a44", "#141311", "#343028"), ("#5a3028", "#180b09", "#3c241e"), ("#3e4654", "#0f1218", "#2a303a")))]; tu = cloth("dtu", "#5a4836", "#1a130d"); bd = surf("beardb", "#4a3828", "#1a100a", dab=0, scale=20); hr = surf("hairm3", "#5a4632", "#1a120c", scale=12, dab=0)
    hold = (((-0.24, -0.34, 0.74), (-0.03, -0.56, 0.80)), ((0.24, -0.34, 0.74), (0.03, -0.57, 0.88))); lap = (((-0.28, -0.22, 0.66), (-0.20, -0.50, 0.58)), ((0.28, -0.22, 0.66), (0.20, -0.50, 0.58))); planted = lambda: sword((0.0, -0.61, 0.80), (0.02, 0.03, -1), 1.3, 0.78); across = lambda: sword((-0.24, -0.56, 0.60), (1, 0.06, 0.02), 1.2)
    P = ((-2.15, 0.55, 0.55, 0, True, None, 0.55, hold, planted, 0.0), (-1.28, 0.72, 0.30, 1, False, None, 0.40, None, None, 0.0), (-0.42, 0.62, 0.12, 2, True, bd, 0.20, hold, planted, 0.0), (0.44, 0.55, -0.05, 1, True, bd, -0.08, lap, across, 0.05), (1.28, 0.75, -0.30, 0, True, None, 0.65, None, None, 0.0), (2.12, 0.50, -0.55, 2, False, bd, 0.22, hold, planted, 0.0))
    for i, (x, y, r, c, hood, beard, bow, arms, ex, turn) in enumerate(P): person((x, y, float(f(np.array(x), np.array(y))) - 0.02), r, 1.72 + 0.05 * (i % 3), ck[c], tu, hood=hood, beard=beard, hair=None if hood else hr, bow=bow, seat=0.34, arms=arms, extra=ex, seed=i * 3 + 2, wide=0.92, open_=0.0 if arms is None else 0.50, lean=-0.18 - 0.10 * (i % 2), turn=turn, frames=40)
    for x, y, r in ((-1.28, -0.05, 0.5), (1.02, 0.02, -0.4)): sword((x - 0.3, y - 0.2, 0.09), (math.cos(r), math.sin(r), -0.03), 0.1)
    turned([(0, 0.185), (0.05, 0.178), (0.09, 0.14), (0.112, 0.08), (0.115, 0.0), (0.122, 0.0), (0.118, 0.085), (0.095, 0.15), (0.05, 0.19), (0, 0.197)], ironm(), (-0.62, -1.15, 0.08), (2.0, 0.3, 0.5), 50)
    sh = []; A, R = np.meshgrid(np.linspace(0, 2 * pi, 90), np.linspace(0.001, 1, 40)); X = R * np.cos(A); Z = R * np.sin(A); n = fbm(X * 3 + 5, Z * 3 + 5, 4, 5); c = np.where((np.floor(X * 3.01) % 2)[..., None] == 0, hexc("#5c2a22"), hexc("#7a6a50")) * (0.5 + 0.9 * n)[..., None]; scr = np.clip(1.4 - np.abs(X * 0.8 + Z * 0.5 + 0.10 * np.sin(Z * 9)) / 0.05, 0, 1)[..., None]; c = c * (1 - scr) + hexc("#a89878") * scr
    sh.append(painted_loft(np.stack([X * 0.40, -0.07 * (1 - R ** 2), Z * 0.40], -1), c, painted("shieldp", rough=0.7, bump=0.4))); sh.append(tube([(math.cos(a) * 0.40, 0, math.sin(a) * 0.40) for a in np.linspace(0, 2 * pi, 60)], 0.022, ironm(), 10)); sh.append(ball((0, -0.07, 0), (0.085, 0.06, 0.085), ironm(), seg=24)); group(sh, (1.75, -0.62, 0.30), (-0.75, 0, -0.35))
    fl = lantern((-2.35, -1.75, 0.98), 1.3, 55, k=11); beam((-2.62, -1.72, -0.1), (-2.55, -1.72, 1.10), 0.07, wood("grey"), 2); beam((-2.60, -1.72, 1.02), (-2.28, -1.76, 1.05), 0.05, wood("grey"), 3)
    light((-1.0, -3.6, 1.9), (0.2, 0.4, 0.8), 75, "#ffb878", 0.5); light((3, 9, 6), (0, 0, 0.8), 1100, "#b8ccec", 3.0); light((5, -3, 5), (0, 0, 0.6), 90, "#7c90c8", 2.5)
    img, d = take(1.0, 0.62); sky = heavens("#303a50", "#66707e", "#b4b8b0", (0.62, 0.26, 0.34, "#dce0d8", 0.42), 19, "#343c4c", 0.75, 0.0, 0.42); img = over(sky, img); img = air(img, np.minimum(d, 60), blur(sky, 40), 6.2, 17.0, 0.85, 0.8)
    img = screen(img, haze(k=0.35, scale=2.6, seed=6, stretch=3)[..., None] * hexc("#a0b0b8") * beyond(d, 6.0, 0.8)); u, v = project(fl); img = screen(img, glow(u, v, 0.26, "#ff9a38", 0.40) + glow(u, v, 0.07, "#ffd080", 0.6)); img = screen(img, sparks(320, (0, 0, 1, 1), "#c8d0dc", (0.7, 1.6), 0.36, 7, streak=6, angle=1.75, spread=0.06, glowk=0.2))
    finish_scene(img, "ditch", vig=0.5)

SCENES = [forge, village, yard, auction, letter, inn, ditch, bridge]

if __name__ == "__main__":
    want = [a for a in ARGS if not a.startswith("--")]
    for f in SCENES:
        if not want or f.__name__ in want: f(); print("painted", f.__name__, flush=True)
