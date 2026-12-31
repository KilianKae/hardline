"""Paints the ground of Feudline: seven square textures of 8 m that repeat without a seam, each with its relief.

  /Applications/Blender.app/Contents/MacOS/Blender -b --python-exit-code 1 --python tools/gen_feud_ground.py
  $GODOT --headless --path . --import

(Blender only for its numpy and its picture files.) Writes assets/feud/ground_colour.webp and ground_relief.webp, the
seven below each other in the order of LAYERS; Godot imports each as a Texture2DArray, which is what the .import files say.
What assets/shaders/feud_ground.gdshader expects:
  colour   how much brighter than the average each spot is, as sqrt(ratio / 9): the shader brings the colour itself
  relief   red and green: the slope to the right and downwards (0.5 is flat), blue: the height"""
import os
import bpy
import numpy as np

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "feud")
S, OUT_S = 2048, 1024     # painted at twice the size; 256 pixels are a metre
rng = np.random.default_rng(12)

def cloud(rough, low=1):
    """Soft noise that repeats, 0 to 1. rough: the higher the smoother."""
    f = np.hypot(np.fft.fftfreq(S)[:, None], np.fft.fftfreq(S)[None, :]) * S
    amp = np.where(f >= low, 1 / np.maximum(f, 1) ** rough, 0)
    n = np.fft.ifft2(np.fft.fft2(rng.standard_normal((S, S))) * amp).real
    n = (n - n.mean()) / n.std()
    return np.clip(n * 0.2 + 0.5, 0, 1)

def blur(a, r):
    f = np.fft.fftfreq(S)
    g = np.exp(-2 * (np.pi * r) ** 2 * (f[:, None] ** 2 + f[None, :] ** 2))
    return np.fft.ifft2(np.fft.fft2(a) * g).real

class Sheet:
    def __init__(s, colour, height=0.0):
        s.c = np.empty((S, S, 3)); s.c[:] = colour; s.h = np.zeros((S, S)) + height

    def strokes(s, n, length, width, colours, lift, where=None, curve=0.5, spread=0.12):
        """Blades and needles: from the root upwards, the higher over the lower. colours: rows of rgb to choose from."""
        colours = np.asarray(colours, float); steps = int(length[1]); q = int(width[1] + 1)
        x, y = rng.uniform(0, S, n), rng.uniform(0, S, n)
        if where is not None:
            keep = rng.uniform(0, 1, n) < where[y.astype(int), x.astype(int)]; x, y = x[keep], y[keep]; n = len(x)
        a = rng.uniform(0, 2 * np.pi, n); bend = rng.uniform(-curve, curve, n); l = rng.uniform(*length, n); w = rng.uniform(*width, n)
        base = rng.uniform(0, 1, n); c = colours[rng.integers(0, len(colours), n)] * rng.uniform(1 - spread, 1 + spread, (n, 1))
        t = np.linspace(0, 1, steps)[None, :]; ang = a[:, None] + bend[:, None] * t * 2
        px = x[:, None] + np.cumsum(np.cos(ang), 1) * (l[:, None] / steps); py = y[:, None] + np.cumsum(np.sin(ang), 1) * (l[:, None] / steps)
        idx, hh, cc = [], [], []
        for o in np.linspace(-0.5, 0.5, q):
            half = w[:, None] * (1 - t ** 2 * 0.85) * o
            ix = np.round(px - np.sin(ang) * half).astype(int) % S; iy = np.round(py + np.cos(ang) * half).astype(int) % S
            h = lift[0] + (lift[1] - lift[0]) * (0.55 * base[:, None] + 0.45 * np.sin(t * 2.2)) - abs(o) * 0.05
            idx.append((iy * S + ix).ravel()); hh.append(h.ravel())
            shade = np.repeat((0.62 + 0.55 * t) * (1 + 0.28 * o), n, 0)      # dark at the root, one side in the light
            cc.append((np.repeat(np.arange(n), steps), shade.ravel()))
        idx, hh = np.concatenate(idx), np.concatenate(hh); who = np.concatenate([k[0] for k in cc]); shade = np.concatenate([k[1] for k in cc])
        order = np.argsort(hh); idx, hh, who, shade = idx[order], hh[order], who[order], shade[order]
        ok = hh > s.h.ravel()[idx]; idx, hh, who, shade = idx[ok], hh[ok], who[ok], shade[ok]
        s.h.reshape(-1)[idx] = hh; s.c.reshape(-1, 3)[idx] = c[who] * shade[:, None]

    def stones(s, n, size, colours, lift, where=None, flat=0.5, facet=0.0, spread=0.15):
        """Pebbles and slabs, each with its own tone; the higher hides the lower."""
        colours = np.asarray(colours, float); r = np.sort(size[0] * (size[1] / size[0]) ** (rng.uniform(0, 1, n) ** 2.2))
        for k in r:
            x, y = rng.integers(0, S, 2)
            if where is not None and rng.uniform() > where[y, x]: continue
            q = int(k * 1.3) + 2; g = np.arange(-q, q + 1); gx, gy = np.meshgrid(g, g); a = rng.uniform(0, np.pi)
            u = (gx * np.cos(a) + gy * np.sin(a)) / k; v = (gy * np.cos(a) - gx * np.sin(a)) / (k * rng.uniform(0.6, 0.95))
            d = np.hypot(u, v)
            if facet:    # broken, not washed: straight edges
                for b in rng.uniform(0, 2 * np.pi, 6): d = np.maximum(d, (u * np.cos(b) + v * np.sin(b)) * rng.uniform(1.05, 1.5))
            tilt = (u * rng.uniform(-1, 1) + v * rng.uniform(-1, 1)) * facet
            h = lift[0] + (lift[1] - lift[0]) * rng.uniform(0.7, 1.0) * np.clip(1 - d ** 2, 0, 1) ** flat + tilt * 0.12
            iy, ix = (y + g) % S, (x + g) % S; m = np.ix_(iy, ix); on = (d < 1) & (h > s.h[m])
            c = colours[rng.integers(0, len(colours))] * rng.uniform(1 - spread, 1 + spread)
            tone = (0.72 + 0.4 * np.clip(1 - d, 0, 1) ** 0.5 + tilt * 0.5)[..., None]
            hh, cc = s.h[m], s.c[m]; hh[on] = h[on]; cc[on] = (c * tone)[on]; s.h[m] = hh; s.c[m] = cc

    def flowers(s, n, r, petal, heart, where=None):
        for i in range(n):
            x, y = rng.integers(0, S, 2)
            if where is not None and rng.uniform() > where[y, x]: continue
            q = r + 2; g = np.arange(-q, q + 1); gx, gy = np.meshgrid(g, g); d = np.hypot(gx, gy) / (r * rng.uniform(0.75, 1.1)); a = np.arctan2(gy, gx)
            on = d < 0.72 + 0.28 * np.cos(a * 6 + rng.uniform(0, 6)); m = np.ix_((y + g) % S, (x + g) % S)
            hh, cc = s.h[m], s.c[m]; hh[on] = 1.05 - d[on] * 0.1; cc[on] = np.asarray(petal) * (0.8 + 0.25 * d[on])[:, None]; cc[d < 0.3] = heart; s.h[m] = hh; s.c[m] = cc

    def done(s, slope, cavity=0.7):
        """Hollows darken; then half the size, the slopes, and the colour as a share of its average."""
        h = np.clip(s.h, 0, 1.1); hollow = np.clip((h - blur(h, 9)) * 2.2, -0.75, 0.35)
        c = np.clip(s.c * (1 + cavity * hollow)[..., None], 0.002, None)
        half = lambda a: a.reshape(OUT_S, 2, OUT_S, 2, -1).mean((1, 3))
        c = half(c); h = half(h)[..., 0]
        c = np.sqrt(np.clip(c / c.mean((0, 1)), 0, 9) / 9)
        dx = (np.roll(h, 1, 1) - np.roll(h, -1, 1)) * slope; dy = (np.roll(h, 1, 0) - np.roll(h, -1, 0)) * slope
        z = np.sqrt(dx ** 2 + dy ** 2 + 1); h = (h - h.min()) / (h.max() - h.min())
        return c, np.stack([dx / z * 0.5 + 0.5, dy / z * 0.5 + 0.5, h], -1)

GREEN = [(0.17, 0.25, 0.06), (0.22, 0.31, 0.08), (0.27, 0.34, 0.10), (0.13, 0.21, 0.05)]
STRAW = [(0.46, 0.39, 0.19), (0.38, 0.31, 0.15), (0.52, 0.46, 0.26)]

def grass():
    s = Sheet((0.075, 0.085, 0.03)); thin = cloud(1.6)
    s.strokes(26000, (34, 70), (3, 6), GREEN, (0.05, 0.6)); s.strokes(15000, (45, 95), (4, 8), GREEN, (0.3, 0.95), np.clip(thin * 2.4 - 0.5, 0.1, 1))
    s.strokes(1700, (40, 85), (3, 5), STRAW, (0.4, 0.95)); return s.done(2.6)

def meadow():
    s = Sheet((0.03, 0.07, 0.015)); lots = np.clip(cloud(1.8) * 3 - 1.2, 0, 1)
    dark = [(0.06, 0.19, 0.04), (0.09, 0.25, 0.05), (0.13, 0.30, 0.07)]
    s.strokes(24000, (45, 90), (5, 9), dark, (0.05, 0.6)); s.strokes(15000, (60, 120), (6, 10), dark, (0.35, 1.0))
    s.stones(3200, (7, 13), [(0.10, 0.27, 0.07), (0.13, 0.32, 0.09)], (0.5, 0.95), lots, 0.4)       # clover
    s.flowers(230, 10, (0.75, 0.75, 0.66), (0.75, 0.5, 0.05), lots); s.flowers(260, 7, (0.8, 0.6, 0.06), (0.6, 0.35, 0.03), 1 - lots); return s.done(2.6)

def earth():
    broad, fine = cloud(1.5), cloud(0.9, 12)
    s = Sheet((0.33, 0.245, 0.145)); s.h = broad * 0.35 + fine * 0.3; s.c = s.c * (0.55 + 0.55 * broad + 0.45 * fine)[..., None]
    s.stones(2600, (3, 9), [(0.24, 0.18, 0.11), (0.40, 0.32, 0.21)], (0.3, 0.62), None, 0.6); s.stones(420, (8, 26), [(0.42, 0.38, 0.32), (0.33, 0.30, 0.26), (0.46, 0.38, 0.27)], (0.35, 0.95))
    s.strokes(900, (25, 60), (2, 4), STRAW, (0.4, 0.7)); return s.done(3.0)

def floor():
    broad = cloud(1.6); s = Sheet((0.075, 0.055, 0.03)); s.c = s.c * (0.6 + 0.8 * broad)[..., None]; moss = np.clip(broad * 3.4 - 1.7, 0, 1)
    s.strokes(26000, (18, 40), (2, 3), [(0.20, 0.12, 0.05), (0.13, 0.085, 0.04), (0.26, 0.17, 0.07)], (0.05, 0.5), None, 0.15)      # needles
    s.strokes(5200, (18, 34), (9, 15), [(0.27, 0.13, 0.04), (0.20, 0.11, 0.045), (0.33, 0.22, 0.07), (0.15, 0.10, 0.05)], (0.35, 0.8), 1 - moss * 0.8, 0.5, 0.3)   # leaves
    s.strokes(9000, (10, 24), (3, 5), [(0.10, 0.16, 0.035), (0.14, 0.21, 0.05)], (0.45, 0.85), moss, 1.0)
    s.strokes(170, (90, 230), (6, 11), [(0.14, 0.10, 0.065), (0.09, 0.065, 0.045)], (0.75, 1.0), None, 0.2); return s.done(3.0)

def crag():
    fine = cloud(0.9, 10); s = Sheet((0.10, 0.10, 0.055)); s.h = fine * 0.15
    s.stones(1500, (9, 34), [(0.25, 0.235, 0.21), (0.33, 0.31, 0.275)], (0.1, 0.5), None, 0.4, 1.0); s.stones(430, (45, 150), [(0.33, 0.31, 0.275), (0.27, 0.255, 0.235), (0.37, 0.34, 0.29)], (0.2, 0.95), None, 0.28, 1.0)
    s.c = s.c * (0.72 + 0.56 * fine)[..., None]; s.h += fine * 0.08
    s.strokes(5000, (12, 30), (3, 5), GREEN, (0.15, 0.45)); return s.done(3.4)

def shingle():
    s = Sheet((0.17, 0.14, 0.095)); s.h = cloud(0.9, 10) * 0.12; tones = [(0.34, 0.31, 0.26), (0.27, 0.265, 0.25), (0.42, 0.37, 0.29), (0.22, 0.235, 0.24), (0.36, 0.27, 0.20)]
    s.stones(17000, (6, 15), tones, (0.08, 0.45), None, 0.5); s.stones(2600, (14, 40), tones, (0.2, 0.95), None, 0.5); return s.done(3.2, 0.9)

def straw():
    broad, fine = cloud(1.5), cloud(0.9, 12); s = Sheet((0.40, 0.33, 0.20)); s.h = broad * 0.2 + fine * 0.2; s.c = s.c * (0.6 + 0.5 * broad + 0.4 * fine)[..., None]
    for i in range(2):   # cracks where clouds cross their middle
        crack = np.clip(1 - np.abs(cloud(1.35, 6) - 0.5) * 46, 0, 1); s.h -= crack * 0.2; s.c *= (1 - 0.55 * crack)[..., None]
    s.h = np.clip(s.h, 0, 1); s.stones(700, (4, 13), [(0.45, 0.39, 0.29), (0.34, 0.29, 0.21)], (0.3, 0.7)); s.strokes(11000, (30, 75), (3, 5), STRAW + [(0.34, 0.32, 0.14)], (0.2, 0.9), np.clip(cloud(1.6) * 3 - 1, 0.05, 1)); return s.done(2.8)

LAYERS = [grass, meadow, earth, floor, crag, shingle, straw]

IMPORT = '''[remap]

importer="2d_array_texture"
type="CompressedTexture2DArray"

[params]

compress/mode=2
compress/high_quality=true
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/channel_pack=1
mipmaps/generate=true
mipmaps/limit=-1
slices/horizontal=1
slices/vertical=%d
''' % len(LAYERS)

def save(name, a):
    h, w = a.shape[:2]; img = bpy.data.images.new(name, w, h, alpha=False); px = np.ones((h, w, 4), np.float32); px[..., :3] = a[::-1]
    img.pixels.foreach_set(px.ravel()); path = os.path.join(OUT, name + ".webp"); img.filepath_raw = path; img.file_format = "WEBP"; img.save(quality=93)
    if not os.path.exists(path + ".import"):
        with open(path + ".import", "w") as f: f.write(IMPORT)
    print("GROUND", name, w, h, os.path.getsize(path) // 1024, "KB")

made = [f() for f in LAYERS]
save("ground_colour", np.concatenate([m[0] for m in made])); save("ground_relief", np.concatenate([m[1] for m in made]))
