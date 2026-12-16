#!/usr/bin/env python3
"""Synthesizes every sound effect (44.1 kHz) and the music loops (32 kHz,
with a RIFF 'smpl' loop chunk) as 16-bit mono WAV.

Run from the project root:  python3 tools/gen_audio.py
Then check levels / loops:  python3 tools/check_audio.py
Pure standard library (no numpy), deterministic seeds.
"""
import math
import os
import random
import struct
import wave

RATE = 44100  # effects; music renders at MUSIC_RATE
ROOT = os.path.join(os.path.dirname(__file__), "..", "assets")
TAU = math.tau


def write(path, samples, rate=RATE):
    peak = max(1e-9, max(abs(s) for s in samples))
    gain = min(1.0, 0.89 / peak)  # -1 dBFS ceiling
    frames = bytearray()
    for s in samples:
        v = int(max(-1.0, min(1.0, s * gain)) * 32767)
        frames += struct.pack("<h", v)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(bytes(frames))


def n(seconds):
    return int(seconds * RATE)


def env(i, total, attack=0.002, decay_pow=1.0):
    t = i / RATE
    a = min(1.0, t / attack) if attack > 0 else 1.0
    d = max(0.0, 1.0 - i / total) ** decay_pow
    return a * d


class LowPass:
    """One-pole low pass; cutoff in Hz, may change per sample."""

    def __init__(self):
        self.y = 0.0

    def __call__(self, x, cutoff):
        k = 1.0 - math.exp(-TAU * cutoff / RATE)
        self.y += (x - self.y) * k
        return self.y


class HighPass:
    def __init__(self):
        self.lp = LowPass()

    def __call__(self, x, cutoff):
        return x - self.lp(x, cutoff)


def noise_burst(seconds, cut_start, cut_end, decay_pow=2.0, seed=1, attack=0.001):
    rng = random.Random(seed)
    lp = LowPass()
    total = n(seconds)
    out = []
    for i in range(total):
        f = i / total
        cutoff = cut_start + (cut_end - cut_start) * f
        out.append(lp(rng.uniform(-1, 1), cutoff) * env(i, total, attack, decay_pow))
    return out


def tone(seconds, f_start, f_end, decay_pow=1.5, shape="sine", attack=0.002):
    total = n(seconds)
    out = []
    phase = 0.0
    for i in range(total):
        f = f_start + (f_end - f_start) * (i / total)
        phase += f / RATE
        p = phase % 1.0
        if shape == "sine":
            v = math.sin(TAU * p)
        elif shape == "square":
            v = 1.0 if p < 0.5 else -1.0
        elif shape == "saw":
            v = 2.0 * p - 1.0
        else:  # triangle
            v = 4.0 * abs(p - 0.5) - 1.0
        out.append(v * env(i, total, attack, decay_pow))
    return out


def mix(*tracks, gains=None):
    length = max(len(t) for t in tracks)
    gains = gains or [1.0] * len(tracks)
    out = [0.0] * length
    for t, g in zip(tracks, gains):
        for i, v in enumerate(t):
            out[i] += v * g
    return out


def delay(samples, offset_s):
    return [0.0] * n(offset_s) + samples


def saturate(samples, drive=2.0):
    return [math.tanh(s * drive) for s in samples]


# ============================================================================
# == v2 DSP toolkit (audio pass) =============================================
# Band-limited oscillators, biquads, reverb/echo, FM, formant voice, K-weighted
# loudness (ITU BS.1770) and the mastering helpers used by the v2 sections.
# ============================================================================

SFX_CEIL_DB = -1.0      # sample-peak ceiling of every v2 effect (QOA/intersample headroom)
MUSIC_RATE = 32000      # music is mono 32 kHz to keep the repo small
MUSIC_CEIL_DB = -1.0
MUSIC_LUFS = -14.0      # integrated loudness of every music track


def db2lin(d):
    return 10.0 ** (d / 20.0)


def lin2db(x):
    return 20.0 * math.log10(max(1e-12, x))


def zeros(seconds):
    return [0.0] * n(seconds)


def fit(samples, seconds):
    """Pads with silence or trims to an exact length."""
    k = n(seconds)
    return samples[:k] + [0.0] * (k - len(samples))


def mul(a, b):
    """Element-wise product, as long as the shorter input."""
    return [x * y for x, y in zip(a, b)]


def place(dst, src, at_s=0.0, g=1.0):
    """Mixes src into dst at at_s seconds (dst grows as needed). Returns dst."""
    o = n(at_s)
    end = o + len(src)
    if end > len(dst):
        dst.extend([0.0] * (end - len(dst)))
    dst[o:end] = [a + b * g for a, b in zip(dst[o:end], src)]
    return dst


def layer(*parts):
    """layer((samples, gain, offset_s), ...) -> one mixed buffer."""
    out = []
    for p in parts:
        samples, g = p[0], p[1]
        place(out, samples, p[2] if len(p) > 2 else 0.0, g)
    return out


def curve(seconds, points, kind="exp"):
    """Per-sample control curve through (t, value) breakpoints.
    kind 'exp' interpolates geometrically (frequencies), 'lin' linearly."""
    total = n(seconds)
    pts = sorted(points)
    out = [pts[0][1]] * total
    for (t0, v0), (t1, v1) in zip(pts, pts[1:]):
        i0, i1 = min(total, n(t0)), min(total, n(t1))
        k = i1 - i0
        if k <= 0:
            continue
        if kind == "exp" and v0 > 0 and v1 > 0:
            r = (v1 / v0) ** (1.0 / k)
            v = v0
            for i in range(i0, i1):
                out[i] = v
                v *= r
        else:
            dv = (v1 - v0) / k
            for j in range(k):
                out[i0 + j] = v0 + dv * j
    last_i = min(total, n(pts[-1][0]))
    for i in range(last_i, total):
        out[i] = pts[-1][1]
    return out


def env_ad(seconds, attack=0.002, tau=0.1, hold=0.0, tail_fade=0.004):
    """Linear attack, optional hold, exponential decay (time constant tau),
    then a short fade to exact zero at the end."""
    total = n(seconds)
    a = max(1, n(attack))
    h = n(hold)
    k = math.exp(-1.0 / (tau * RATE))
    out = [0.0] * total
    g = 1.0
    for i in range(total):
        if i < a:
            out[i] = i / a
        elif i < a + h:
            out[i] = 1.0
        else:
            out[i] = g
            g *= k
    f = min(total, max(1, n(tail_fade)))
    for j in range(f):
        out[total - 1 - j] *= j / f
    return out


def env_pts(seconds, points):
    """Linear breakpoint envelope [(t, level), ...]."""
    return curve(seconds, points, "lin")


def white(seconds, seed):
    r = random.Random(seed).random
    return [r() * 2.0 - 1.0 for _ in range(n(seconds))]


def _freqs(freq, seconds):
    if isinstance(freq, (int, float)):
        return [float(freq)] * n(seconds)
    return freq


def osc(freq, seconds=None, shape="sine", duty=0.5, phase=0.0):
    """Oscillator; freq is a number (needs seconds) or a per-sample list.
    saw/square/pulse are band-limited (PolyBLEP)."""
    fr = _freqs(freq, seconds)
    total = len(fr)
    out = [0.0] * total
    inv = 1.0 / RATE
    p = phase % 1.0
    if shape == "sine":
        sin = math.sin
        for i in range(total):
            out[i] = sin(TAU * p)
            p += fr[i] * inv
            p -= int(p)
    elif shape == "triangle":
        for i in range(total):
            out[i] = 4.0 * abs(p - 0.5) - 1.0
            p += fr[i] * inv
            p -= int(p)
    elif shape == "saw":
        for i in range(total):
            dt = fr[i] * inv
            v = 2.0 * p - 1.0
            if p < dt:
                x = p / dt
                v -= x + x - x * x - 1.0
            elif p > 1.0 - dt:
                x = (p - 1.0) / dt
                v -= x * x + x + x + 1.0
            out[i] = v
            p += dt
            p -= int(p)
    else:  # square / pulse
        d = 0.5 if shape == "square" else duty
        for i in range(total):
            dt = fr[i] * inv
            v = 1.0 if p < d else -1.0
            if p < dt:
                x = p / dt
                v += x + x - x * x - 1.0
            elif p > 1.0 - dt:
                x = (p - 1.0) / dt
                v += x * x + x + x + 1.0
            q = p - d
            if q < 0.0:
                q += 1.0
            if q < dt:
                x = q / dt
                v -= x + x - x * x - 1.0
            elif q > 1.0 - dt:
                x = (q - 1.0) / dt
                v -= x * x + x + x + 1.0
            out[i] = v
            p += dt
            p -= int(p)
    return out


def _biquad(kind, f, q, gain_db=0.0):
    f = min(max(f, 10.0), RATE * 0.45)
    w = TAU * f / RATE
    c = math.cos(w)
    alpha = math.sin(w) / (2.0 * q)
    if kind == "lp":
        b0, b1, b2 = (1 - c) / 2, 1 - c, (1 - c) / 2
        a0, a1, a2 = 1 + alpha, -2 * c, 1 - alpha
    elif kind == "hp":
        b0, b1, b2 = (1 + c) / 2, -(1 + c), (1 + c) / 2
        a0, a1, a2 = 1 + alpha, -2 * c, 1 - alpha
    elif kind == "bp":  # 0 dB peak
        b0, b1, b2 = alpha, 0.0, -alpha
        a0, a1, a2 = 1 + alpha, -2 * c, 1 - alpha
    elif kind == "notch":
        b0, b1, b2 = 1.0, -2 * c, 1.0
        a0, a1, a2 = 1 + alpha, -2 * c, 1 - alpha
    else:  # peak
        A = 10 ** (gain_db / 40.0)
        b0, b1, b2 = 1 + alpha * A, -2 * c, 1 - alpha * A
        a0, a1, a2 = 1 + alpha / A, -2 * c, 1 - alpha / A
    return b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0


def filt(samples, kind, f, q=0.7071, gain_db=0.0, block=16):
    """RBJ biquad: lp, hp, bp, notch, peak. f is a number or a per-sample
    list (coefficients are refreshed every `block` samples)."""
    total = len(samples)
    out = [0.0] * total
    z1 = z2 = 0.0
    if isinstance(f, (int, float)):
        b0, b1, b2, a1, a2 = _biquad(kind, f, q, gain_db)
        for i in range(total):
            x = samples[i]
            y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            out[i] = y
        return out
    for s in range(0, total, block):
        b0, b1, b2, a1, a2 = _biquad(kind, f[min(s, len(f) - 1)], q, gain_db)
        for i in range(s, min(total, s + block)):
            x = samples[i]
            y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            out[i] = y
    return out


def lp4(samples, f, q=0.7071):
    return filt(filt(samples, "lp", f, q), "lp", f, q)


def drive(samples, amount=2.0):
    """tanh saturation normalized so full scale stays full scale."""
    k = 1.0 / math.tanh(amount)
    th = math.tanh
    return [th(v * amount) * k for v in samples]


def fm(freq, seconds, ratio, index, amp=None, fb=0.0):
    """Two-operator FM. index/amp: numbers or per-sample lists."""
    fr = _freqs(freq, seconds)
    total = len(fr)
    idx = index if isinstance(index, list) else [float(index)] * total
    am = amp if isinstance(amp, list) else [1.0] * total
    out = [0.0] * total
    inv = 1.0 / RATE
    pc = pm = 0.0
    prev = 0.0
    sin = math.sin
    for i in range(total):
        m = sin(TAU * pm + fb * prev)
        prev = m
        out[i] = sin(TAU * pc + idx[i] * m) * am[i]
        pc += fr[i] * inv
        pm += fr[i] * ratio * inv
        pc -= int(pc)
        pm -= int(pm)
    return out


def reverb(samples, size=0.6, damp=0.35, wet=0.3, tail=1.0, predelay=0.0, dry=1.0):
    """Small Freeverb-style room (6 damped combs + 2 allpasses)."""
    x = [0.0] * n(predelay) + samples + [0.0] * n(tail)
    total = len(x)
    sr = RATE / 44100.0
    fb = 0.70 + 0.27 * size
    wet_buf = [0.0] * total
    for length in (1116, 1188, 1277, 1356, 1422, 1557):
        d = max(1, int(length * sr * (0.6 + 0.6 * size)))
        line = [0.0] * d
        idx = 0
        store = 0.0
        for i in range(total):
            o = line[idx]
            store = o * (1.0 - damp) + store * damp
            line[idx] = x[i] + store * fb
            wet_buf[i] += o
            idx += 1
            if idx >= d:
                idx = 0
    for length in (556, 341):
        d = max(1, int(length * sr))
        line = [0.0] * d
        idx = 0
        for i in range(total):
            bo = line[idx]
            inp = wet_buf[i]
            wet_buf[i] = bo - inp
            line[idx] = inp + bo * 0.5
            idx += 1
            if idx >= d:
                idx = 0
    src = samples + [0.0] * (total - len(samples))
    g = wet / 6.0
    return [a * dry + b * g for a, b in zip(src, wet_buf)]


def echo(samples, delay_s, feedback=0.35, wet=0.3, tail=None, tone_hz=3500.0, dry=1.0):
    """Feedback delay with a darkening low pass in the loop."""
    d = max(1, n(delay_s))
    if tail is None:
        tail = delay_s * 6
    x = samples + zeros(tail)
    total = len(x)
    line = [0.0] * total
    out = [0.0] * total
    k = 1.0 - math.exp(-TAU * tone_hz / RATE)
    lp = 0.0
    for i in range(total):
        fbv = line[i - d] if i >= d else 0.0
        lp += (fbv - lp) * k
        line[i] = x[i] + lp * feedback
        out[i] = x[i] * dry + lp * wet
    return out


VOWELS = {  # formant centre frequencies (Hz) and relative gains
    "a": ((730, 1090, 2440), (1.0, 0.5, 0.25)),
    "e": ((530, 1840, 2480), (1.0, 0.45, 0.3)),
    "i": ((300, 2290, 3010), (1.0, 0.35, 0.3)),
    "o": ((570, 840, 2410), (1.0, 0.6, 0.15)),
    "u": ((320, 870, 2240), (1.0, 0.35, 0.1)),
    "n": ((280, 1700, 2600), (1.0, 0.15, 0.08)),
}


def voice(pitch, seconds, vowels, scale_f=1.0, breath=0.06, bw=(90.0, 110.0, 160.0), seed=0, src="saw"):
    """Source-filter vocal: band-limited buzz + breath through three formant
    band passes. pitch: per-sample list; vowels: [(t, 'a'), ...]."""
    total = n(seconds)
    pitch = fit(pitch, seconds)
    buzz = osc(pitch, shape=src, duty=0.35)
    hiss = white(seconds, seed)
    source = [b + h * breath for b, h in zip(buzz, hiss)]
    out = [0.0] * total
    for k in range(3):
        pts = [(t, VOWELS[v][0][k] * scale_f) for t, v in vowels]
        gains = [(t, VOWELS[v][1][k]) for t, v in vowels]
        fc = curve(seconds, pts, "exp")
        gc = curve(seconds, gains, "lin")
        q = (sum(p[1] for p in pts) / len(pts)) / (bw[k] * scale_f)
        band = filt(source, "bp", fc, q, block=32)
        out = [o + b * g for o, b, g in zip(out, band, gc)]
    return out


# --- Loudness (ITU-R BS.1770 K-weighting) ---------------------------------

def kweight(samples, rate=None):
    rate = rate or RATE
    # Stage 1: high shelf (+4 dB above ~1.7 kHz).
    G, Q, fc = 3.99984385397, 0.7071752369554193, 1681.9744509555319
    A = 10 ** (G / 40.0)
    w = TAU * fc / rate
    c, s = math.cos(w), math.sin(w)
    al = s / (2 * Q)
    sa = 2 * math.sqrt(A) * al
    b0 = A * ((A + 1) + (A - 1) * c + sa)
    b1 = -2 * A * ((A - 1) + (A + 1) * c)
    b2 = A * ((A + 1) + (A - 1) * c - sa)
    a0 = (A + 1) - (A - 1) * c + sa
    a1 = 2 * ((A - 1) - (A + 1) * c)
    a2 = (A + 1) - (A - 1) * c - sa
    st1 = (b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
    # Stage 2: high pass (~38 Hz).
    Q, fc = 0.5003270373253953, 38.13547087613982
    w = TAU * fc / rate
    c, s = math.cos(w), math.sin(w)
    al = s / (2 * Q)
    a0 = 1 + al
    st2 = ((1 + c) / 2 / a0, -(1 + c) / a0, (1 + c) / 2 / a0, -2 * c / a0, (1 - al) / a0)
    x = samples
    for b0, b1, b2, a1, a2 in (st1, st2):
        y = [0.0] * len(x)
        z1 = z2 = 0.0
        for i, v in enumerate(x):
            o = b0 * v + z1
            z1 = b1 * v - a1 * o + z2
            z2 = b2 * v - a2 * o
            y[i] = o
        x = y
    return x


def _window_powers(samples, window, hop, rate):
    k = kweight(samples, rate)
    w = max(1, int(window * rate))
    if len(k) < w:
        k = k + [0.0] * (w - len(k))
    acc = [0.0]
    s = 0.0
    for v in k:
        s += v * v
        acc.append(s)
    h = max(1, int(hop * rate))
    return [(acc[i + w] - acc[i]) / w for i in range(0, len(k) - w + 1, h)]


def loud_max(samples, window=0.4, rate=None):
    """Max windowed loudness in LUFS (window 0.4 s = BS.1770 momentary)."""
    rate = rate or RATE
    p = max(_window_powers(samples, window, 0.01, rate))
    return -0.691 + 10 * math.log10(max(p, 1e-12))


def loud_integrated(samples, rate=None):
    """Gated integrated loudness (BS.1770-4: 400 ms blocks, 75 % overlap)."""
    rate = rate or RATE
    pw = _window_powers(samples, 0.4, 0.1, rate)
    lk = [-0.691 + 10 * math.log10(max(p, 1e-12)) for p in pw]
    g1 = [p for p, l in zip(pw, lk) if l > -70.0]
    if not g1:
        return -70.0
    rel = -0.691 + 10 * math.log10(sum(g1) / len(g1)) - 10.0
    g2 = [p for p, l in zip(pw, lk) if l > -70.0 and l > rel]
    return -0.691 + 10 * math.log10(sum(g2) / len(g2))


# --- Finishing ------------------------------------------------------------

def soft_limit(samples, ceil=1.0, knee=0.7):
    """Sample-wise soft clipper: linear below knee*ceil, tanh into ceil."""
    t = ceil * knee
    r = ceil - t
    th = math.tanh
    out = []
    for v in samples:
        a = abs(v)
        if a > t:
            a = t + r * th((a - t) / r)
            v = a if v > 0 else -a
        out.append(v)
    return out


def finish(samples, peak_db=SFX_CEIL_DB, hp=22.0, fade_in=0.0004, fade_out=0.006):
    """DC/rumble high pass, click-free edges, sample peak normalized to peak_db."""
    x = filt(samples, "hp", hp, 0.7071) if hp else list(samples)
    fi, fo = min(len(x), n(fade_in)), min(len(x), n(fade_out))
    for i in range(fi):
        x[i] *= i / fi
    for j in range(fo):
        x[-1 - j] *= j / fo
    while len(x) > 1 and x[-1] == 0.0 and x[-2] == 0.0:
        x.pop()
    pk = max(1e-9, max(abs(v) for v in x))
    g = db2lin(peak_db) / pk
    return [v * g for v in x]


def master_to(samples, target_lufs, window=0.2, peak_db=SFX_CEIL_DB, max_boost_db=10.0):
    """Hits a windowed loudness target (LUFS, max over `window`) without going
    over the peak ceiling: gain + soft limiting, refined over a few passes."""
    x = finish(samples, 0.0)
    ceil = db2lin(peak_db)
    goal = target_lufs
    y = x
    for _ in range(6):
        g = min(db2lin(max_boost_db), db2lin(goal - loud_max(x, window)))
        y = soft_limit([v * g for v in x], ceil, 0.6)
        err = target_lufs - loud_max(y, window)
        if abs(err) < 0.1:
            break
        goal += err
    pk = max(abs(v) for v in y)
    if pk > ceil:
        y = [v * ceil / pk for v in y]
    return y


def write_wav(path, samples, rate=None, loop=False):
    """16-bit mono WAV. loop=True adds a RIFF 'smpl' chunk with a forward loop
    over the whole file, which Godot's importer picks up ('Detect From WAV')."""
    import array
    import sys
    rate = rate or RATE
    data = array.array("h", [int(round(max(-1.0, min(1.0, v)) * 32767)) for v in samples])
    if sys.byteorder == "big":
        data.byteswap()
    pcm = data.tobytes()
    fmt = struct.pack("<HHIIHH", 1, 1, rate, rate * 2, 2, 16)
    chunks = b"fmt " + struct.pack("<I", len(fmt)) + fmt
    if loop:
        smpl = struct.pack("<9I", 0, 0, int(1e9 / rate), 60, 0, 0, 0, 1, 0)
        smpl += struct.pack("<6I", 0, 0, 0, len(samples), 0, 0)
        chunks += b"smpl" + struct.pack("<I", len(smpl)) + smpl
    chunks += b"data" + struct.pack("<I", len(pcm)) + pcm
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks)


# --- v2 building blocks -----------------------------------------------------

def norm(samples, peak=1.0):
    pk = max(1e-9, max(abs(v) for v in samples))
    return [v * peak / pk for v in samples]


def nz(seconds, seed, kind=None, f=1000.0, q=0.7071, attack=0.0005, tau=0.05, hold=0.0, order=1):
    """Enveloped noise layer, optionally filtered (f may be a per-sample curve)."""
    x = white(seconds, seed)
    for _ in range(order if kind else 0):
        x = filt(x, kind, f, q)
    return mul(x, env_ad(seconds, attack, tau, hold))


def thump(seconds, f0, f1, pitch_tau, tau, attack=0.0008, phase=0.25):
    """Kick-style sine with an exponential pitch drop: the low-end punch."""
    k = 1.0 / (pitch_tau * RATE)
    fr = [f1 + (f0 - f1) * math.exp(-i * k) for i in range(n(seconds))]
    return mul(osc(fr, shape="sine", phase=phase), env_ad(seconds, attack, tau))


def tone2(f, seconds, shape="sine", attack=0.002, tau=0.1, hold=0.0, duty=0.5):
    return mul(osc(f, seconds, shape, duty), env_ad(seconds, attack, tau, hold))


def bell(f, seconds, tau=0.4, bright=1.0, attack=0.0015):
    """Glockenspiel-like additive bell (inharmonic partials)."""
    out = zeros(seconds)
    for ratio, g, tk in ((1.0, 1.0, 1.0), (2.76, 0.42 * bright, 0.45), (5.40, 0.22 * bright, 0.25), (8.93, 0.1 * bright, 0.15)):
        if f * ratio < RATE * 0.45:
            place(out, tone2(f * ratio, seconds, "sine", attack, tau * tk), 0.0, g)
    return out


def chip(f, seconds, duty=0.25, tau=0.08, attack=0.001, hold=0.0, cutoff=6000.0):
    """Arcade pulse blip."""
    return lp4(tone2(f, seconds, "pulse", attack, tau, hold, duty), cutoff)


def brass(freqs, seconds, attack=0.03, tau=0.5, hold=0.1, bright=2600.0, detune=0.006):
    """Synth brass stack: detuned saws with a 'bwah' filter envelope."""
    out = zeros(seconds)
    for f in freqs:
        for d in (1.0 - detune, 1.0 + detune):
            place(out, osc(f * d, seconds, "saw"), 0.0, 1.0 / len(freqs))
    cut = curve(seconds, [(0.0, 300.0), (attack * 1.5, bright), (attack * 1.5 + hold + tau, bright * 0.35), (seconds, 400.0)])
    return mul(filt(out, "lp", cut, 1.2), env_ad(seconds, attack, tau, hold))


def crackle(seconds, seed, count, t0, t1, f_lo, f_hi, dur=0.012, decay=1.0):
    """Sparse random micro-bursts (debris, sputter), denser early."""
    rng = random.Random(seed)
    out = zeros(seconds)
    for k in range(count):
        t = t0 + (t1 - t0) * (rng.random() ** 1.7)
        g = max(0.0, 1.0 - (t - t0) / (t1 - t0)) ** decay * rng.uniform(0.35, 1.0)
        d = dur * rng.uniform(0.6, 1.5)
        place(out, nz(d, seed * 97 + k, "bp", rng.uniform(f_lo, f_hi), 1.3, tau=d / 3.0), t, g)
    return fit(out, seconds)


def loopable(render, seconds, xfade=0.2):
    """Renders seconds + xfade and folds the overhang into the start with an
    equal-power crossfade: the end flows into sample 0 without a seam."""
    x = render(seconds + xfade)
    N, F = n(seconds), n(xfade)
    y = x[:N]
    for i in range(F):
        a = i / F
        y[i] = x[i] * math.sqrt(a) + x[N + i] * math.sqrt(1.0 - a)
    return y


# Loudness targets: max K-weighted loudness over a 200 ms window (LUFS).
# Shots are matched to each other; everything else sits relative to them.
SHOT_LUFS = -8.0
LOUD = {
    "shot_pistol": 0.0, "shot_smg": -1.0, "shot_burst": -0.5, "shot_shotgun": 0.5, "shot_rifle": 1.0,
    "shot_launcher": -1.0, "shot_rocket": 0.0, "explosion_big": 2.5, "sniper_charge": -6.0,
    "bullet_whiz": -6.0, "rocket_fly": -9.0,
    "powerup_spawn": -6.0, "powerup_warning": -7.0, "pu_damage": -4.0, "pu_speed": -5.0, "pu_shield": -5.0,
    "powerup_expire": -6.0, "power_weapon_spawn": -5.0, "teleport": -5.0, "jump_pad": -5.0, "land": -9.0,
    "hill_capture": -11.0, "hill_contested": -7.0, "hill_moved": -6.0, "levelup": -5.0, "demoted": -6.0,
    "final_tier": -5.0, "bounty_on": -5.0, "shutdown": -4.0, "revenge": -5.0, "team_point": -6.0,
    "countdown": -7.0, "go": -5.0, "vote_tick": -13.0, "results": -6.0, "award": -6.0,
    "final_minute": -4.0, "sudden_death": -4.0,
    "emote_1": -6.0, "emote_2": -6.0, "emote_3": -6.0, "emote_4": -6.0, "ui_back": -12.0, "ui_toggle": -12.0,
}


def done(name, samples):
    """Masters a v2 effect to its loudness slot (see LOUD)."""
    return master_to(samples, SHOT_LUFS + LOUD[name])


# ============================================================================
# == v2 weapons ===============================================================
# Every shot = transient click + band-passed crack + mid body + pitch-dropping
# low thump + short room tail, saturated together, loudness-matched.
# ============================================================================

def enorm(samples, share=1.0):
    """Scales to a given energy (sum of squares): layers mix by energy share."""
    e = math.sqrt(sum(v * v for v in samples)) or 1e-9
    g = math.sqrt(share) / e
    return [v * g for v in samples]


def gun_v2(seed, seconds, crack_hz, crack_q, crack_tau, body_hz, body_tau, thump_f0, thump_f1, thump_tau,
           tail_hz, tail_tau, shares, pitch_tau=0.02, drive_amt=1.6, room=0.3, wet=0.18, extra=()):
    """Layered gunshot; shares = energy shares of (click, crack, sizzle, body, thump, tail)."""
    L = seconds
    layers = [
        nz(0.006, seed, "hp", 2500.0, tau=0.0012),
        nz(L, seed + 1, "bp", crack_hz, crack_q, tau=crack_tau),
        nz(L, seed + 2, "hp", 5200.0, tau=crack_tau * 0.5),
        nz(L, seed + 3, "bp", body_hz, 1.1, attack=0.0008, tau=body_tau),
        thump(L, thump_f0, thump_f1, pitch_tau, thump_tau),
        nz(L, seed + 4, "lp", curve(L, [(0.0, tail_hz), (L, tail_hz * 0.2)]), attack=0.003, tau=tail_tau),
    ]
    parts = [(enorm(x, sh), 1.0) for x, sh in zip(layers, shares)]
    parts += [(enorm(x, sh), 1.0) for x, sh in extra]
    dry = drive(norm(layer(*parts)), drive_amt)
    wetted = reverb(dry, size=room, damp=0.45, wet=wet, tail=0.0)
    return fade_tail(fit(wetted, L), 0.06)


def fade_tail(samples, seconds):
    k = min(len(samples), n(seconds))
    out = list(samples)
    for j in range(k):
        out[-1 - j] *= (j / k) ** 1.5
    return out


def weapon_sfx():
    s = {}
    #                            seed  len  crack Hz/q/tau      body Hz/tau   thump f0/f1/tau      tail Hz/tau
    s["shot_pistol"] = gun_v2(100, 0.36, 2300.0, 0.9, 0.03, 480.0, 0.04, 175.0, 55.0, 0.05,
                              2600.0, 0.08, (0.03, 0.32, 0.05, 0.22, 0.28, 0.10), pitch_tau=0.016)
    s["shot_smg"] = gun_v2(110, 0.22, 3100.0, 1.0, 0.02, 620.0, 0.026, 195.0, 72.0, 0.03,
                           3200.0, 0.05, (0.04, 0.36, 0.06, 0.22, 0.22, 0.08), pitch_tau=0.011,
                           room=0.2, wet=0.12, extra=[(delay(tone2(2500.0, 0.012, "triangle", 0.0005, 0.003), 0.035), 0.01)])
    zap = curve(0.05, [(0.0, 2600.0), (0.05, 700.0)])
    s["shot_burst"] = gun_v2(120, 0.3, 2700.0, 1.4, 0.024, 540.0, 0.034, 165.0, 62.0, 0.045,
                             3000.0, 0.065, (0.04, 0.3, 0.05, 0.22, 0.24, 0.08), pitch_tau=0.014,
                             room=0.25, wet=0.15,
                             extra=[(mul(fm(1850.0, 0.05, 1.41, 2.2), env_ad(0.05, 0.0005, 0.012)), 0.04),
                                    (mul(osc(zap, shape="sine"), env_ad(0.05, 0.001, 0.015)), 0.03)])
    s["shot_shotgun"] = gun_v2(130, 0.56, 1500.0, 0.5, 0.055, 300.0, 0.075, 135.0, 42.0, 0.09,
                               3200.0, 0.15, (0.03, 0.25, 0.06, 0.25, 0.30, 0.11), pitch_tau=0.026, drive_amt=1.9,
                               room=0.45, wet=0.22,
                               extra=[(crackle(0.06, 131, 9, 0.002, 0.03, 2500.0, 6000.0, 0.006), 0.03)])
    # Sniper: supersonic snap, huge pitch-dropping boom, slap-back echo off the walls.
    snap = nz(0.02, 141, "hp", 3000.0, tau=0.004)
    sub = thump(0.58, 60.0, 38.0, 0.1, 0.18)
    rifle = gun_v2(140, 0.58, 3600.0, 1.8, 0.02, 250.0, 0.09, 125.0, 34.0, 0.12,
                   1900.0, 0.19, (0.03, 0.2, 0.04, 0.2, 0.33, 0.12), pitch_tau=0.032, drive_amt=2.0,
                   room=0.7, wet=0.2, extra=[(snap, 0.03), (sub, 0.08)])
    slap = filt(filt(rifle, "lp", 1400.0), "hp", 120.0)
    s["shot_rifle"] = fade_tail(fit(place(list(rifle), slap, 0.105, 0.28), 0.58), 0.08)
    # Grenade launcher: hollow tube "thoomp" (odd-harmonic pipe resonance + air pop).
    L = 0.45
    pipe_f = curve(L, [(0.0, 260.0), (0.12, 120.0), (L, 105.0)])
    pipe = layer((mul(osc(pipe_f, shape="sine"), env_ad(L, 0.002, 0.09)), 1.0),
                 (mul(osc([f * 3.0 for f in pipe_f], shape="sine"), env_ad(L, 0.002, 0.045)), 0.35),
                 (mul(osc([f * 5.0 for f in pipe_f], shape="sine"), env_ad(L, 0.001, 0.025)), 0.12))
    s["shot_launcher"] = layer(
        (norm(pipe), 1.0),
        (norm(nz(L, 151, "lp", 1100.0, tau=0.014)), 0.7),
        (norm(nz(L, 152, "bp", 420.0, 1.6, attack=0.002, tau=0.05)), 0.5),
        (norm(thump(L, 95.0, 44.0, 0.03, 0.08)), 0.9),
        (norm(mul(fm(640.0, L, 2.76, 1.6), env_ad(L, 0.0008, 0.04))), 0.14),
        (norm(nz(0.005, 153, "hp", 2000.0, tau=0.001)), 0.35),
    )
    s["shot_launcher"] = fade_tail(fit(reverb(drive(norm(s["shot_launcher"]), 1.6), 0.35, 0.5, 0.18, 0.0), L), 0.05)
    # Rocket: ignition pop + launch whoosh (band sweep) + exhaust rumble + sputter.
    L = 0.78
    sweep = curve(L, [(0.0, 450.0), (0.28, 2900.0), (L, 1100.0)])
    s["shot_rocket"] = layer(
        (norm(nz(0.006, 161, "hp", 2500.0, tau=0.0015)), 0.7),
        (norm(nz(L, 162, "bp", 1700.0, 0.8, tau=0.02)), 0.75),
        (norm(thump(L, 115.0, 44.0, 0.025, 0.08)), 1.0),
        (norm(nz(L, 163, "bp", sweep, 1.3, attack=0.03, tau=0.22, hold=0.08)), 0.85),
        (norm(nz(L, 164, "lp", 190.0, attack=0.01, tau=0.28, order=2)), 0.75),
        (norm(nz(L, 165, "hp", 5200.0, attack=0.02, tau=0.14)), 0.18),
        (norm(crackle(L, 166, 22, 0.03, 0.45, 900.0, 3800.0, 0.01)), 0.3),
    )
    s["shot_rocket"] = fade_tail(fit(reverb(drive(norm(s["shot_rocket"]), 1.8), 0.4, 0.5, 0.15, 0.0), L), 0.12)
    # Sniper laser charge: rising whine with accelerating wobble, ends hot.
    L = 0.35
    f = curve(L, [(0.0, 480.0), (L, 2500.0)])
    wob = curve(L, [(0.0, 9.0), (L, 34.0)])
    ph = 0.0
    lfo = []
    for w in wob:
        ph += w / RATE
        lfo.append(1.0 + 0.012 * math.sin(TAU * ph))
    whine = osc([a * b for a, b in zip(f, lfo)], shape="saw")
    whine = filt(whine, "lp", curve(L, [(0.0, 1500.0), (L, 7000.0)]), 1.4)
    rise = env_pts(L, [(0.0, 0.0), (0.03, 0.35), (0.33, 1.0), (L, 0.0)])
    s["sniper_charge"] = mul(layer((whine, 0.7), (osc([x * 0.5 for x in f], shape="sine"), 0.5),
                                   (nz(L, 171, "bp", curve(L, [(0.0, 1200.0), (L, 7000.0)]), 2.0, attack=0.3, tau=1.0), 0.25)), rise)
    # Rocket blast: heavier, longer and lower than the grenade explosion.
    L = 2.3
    s["explosion_big"] = layer(
        (enorm(nz(0.012, 181, "hp", 1800.0, tau=0.003), 0.004), 1.0),
        (enorm(nz(L, 182, "hp", 2000.0, tau=0.03), 0.012), 1.0),
        (enorm(thump(L, 92.0, 26.0, 0.12, 0.4, attack=0.002), 0.45), 1.0),
        (enorm(thump(L, 50.0, 28.0, 0.3, 0.6, attack=0.006), 0.2), 1.0),
        (enorm(nz(L, 183, "lp", curve(L, [(0.0, 1800.0), (0.3, 500.0), (1.6, 60.0)]), 0.9, attack=0.003, tau=0.4), 0.13), 1.0),
        (enorm(nz(L, 184, "bp", 600.0, 0.7, attack=0.002, tau=0.14), 0.04), 1.0),
        (enorm(nz(L, 185, "lp", 140.0, attack=0.01, tau=0.8, order=2), 0.15), 1.0),
        (enorm(crackle(L, 186, 46, 0.08, 1.5, 1800.0, 6500.0, 0.016, 1.4), 0.015), 1.0),
    )
    s["explosion_big"] = fade_tail(fit(reverb(drive(norm(s["explosion_big"]), 1.8), 0.85, 0.5, 0.22, 0.0), L), 0.3)
    # Near miss: Doppler-swept whistle of air.
    L = 0.3
    dop = curve(L, [(0.0, 5200.0), (0.1, 3000.0), (L, 1300.0)])
    shape = env_pts(L, [(0.0, 0.0), (0.085, 1.0), (0.13, 0.7), (L, 0.0)])
    s["bullet_whiz"] = mul(layer((filt(white(L, 191), "bp", dop, 3.5), 1.0),
                                 (filt(white(L, 192), "bp", [d * 0.55 for d in dop], 1.5), 0.5),
                                 (osc([d * 0.5 for d in dop], shape="sine"), 0.12)), shape)
    for k in list(s):
        s[k] = done(k, s[k])
    return s


def rocket_fly_loop():
    """1 s seamless exhaust loop (all modulation periodic in 1 s)."""
    def render(sec):
        total = n(sec)
        t = [i / RATE for i in range(total)]
        centre = [950.0 * (1.0 + 0.12 * math.sin(TAU * 3.0 * x) + 0.05 * math.sin(TAU * 7.0 * x + 1.0)) for x in t]
        amp = [1.0 + 0.16 * math.sin(TAU * 6.0 * x) + 0.08 * math.sin(TAU * 13.0 * x + 2.0) for x in t]
        roar = filt(white(sec, 201), "bp", centre, 0.9)
        rumble = filt(filt(white(sec, 202), "lp", 180.0), "lp", 180.0)
        hiss = filt(white(sec, 203), "hp", 4500.0)
        mixd = layer((norm(roar), 1.0), (norm(rumble), 0.7), (norm(hiss), 0.12))
        return mul(drive(norm(mixd), 1.5), amp)
    x = loopable(render, 1.0, 0.25)
    x = filt(x + x, "hp", 25.0)[n(1.0):]  # circular DC block (second pass is periodic)
    g = db2lin(SHOT_LUFS + LOUD["rocket_fly"] - loud_max(x, 0.2))
    x = [v * g for v in x]
    pk = max(abs(v) for v in x)
    if pk > db2lin(SFX_CEIL_DB):
        x = [v * db2lin(SFX_CEIL_DB) / pk for v in x]
    return x


# ============================================================================
# == v2 power-ups and pads ====================================================
# ============================================================================

def tremolo(seconds, rate, depth, phase=0.0):
    """Amplitude LFO; rate may be a per-sample list (accelerating wobble)."""
    rates = _freqs(rate, seconds)
    out = []
    ph = phase
    sin = math.sin
    for r in rates:
        out.append(1.0 - depth * 0.5 * (1.0 - sin(TAU * ph)))
        ph += r / RATE
    return out


def powerup_sfx():
    s = {}
    # Power-up appears: bright rising bell arpeggio over a shimmering chord.
    L = 1.1
    arp = zeros(L)
    for k, f in enumerate((1046.5, 1318.5, 1568.0, 2093.0)):
        place(arp, bell(f, L - k * 0.07, 0.45), k * 0.07, 0.8 if k < 3 else 1.0)
    shimmer = zeros(L)
    for f in (2093.0, 2637.0, 3136.0):
        for d in (0.997, 1.003):
            place(shimmer, osc(f * d, L), 0.0, 0.15)
    shimmer = mul(shimmer, env_pts(L, [(0.0, 0.0), (0.25, 1.0), (0.7, 0.6), (L, 0.0)]))
    air = nz(L, 211, "bp", curve(L, [(0.0, 900.0), (0.4, 6000.0)]), 1.0, attack=0.25, tau=0.2)
    s["powerup_spawn"] = echo(layer((arp, 1.0), (shimmer, 0.5), (air, 0.25)), 0.13, 0.3, 0.25, tail=0.35)
    # 10 s warning: two sonar pings.
    def ping(f):
        return layer((tone2(f, 0.45, "sine", 0.002, 0.12), 1.0), (tone2(f * 2.0, 0.45, "sine", 0.002, 0.05), 0.3),
                     (tone2(f * 3.01, 0.45, "sine", 0.001, 0.03), 0.15))
    low = tone2(329.63, 0.35, "triangle", 0.005, 0.1)
    s["powerup_warning"] = echo(layer((ping(1318.5), 1.0), (ping(1318.5), 0.85, 0.2), (low, 0.3), (low, 0.25, 0.2)),
                                0.09, 0.25, 0.2, tail=0.25)
    # Double damage: impact + distorted power chord with a resonant wah + metal clang.
    L = 0.85
    impact = layer((enorm(thump(L, 120.0, 40.0, 0.03, 0.12), 0.8), 1.0),
                   (enorm(nz(L, 221, "bp", 900.0, 0.8, tau=0.04), 0.18), 1.0),
                   (enorm(nz(0.006, 222, "hp", 2500.0, tau=0.0015), 0.02), 1.0))
    rise = curve(L, [(0.0, 0.94), (0.08, 1.0), (L, 1.0)], "lin")
    chord = zeros(L)
    for f in (82.41, 123.47, 164.81, 246.94):
        for d in (0.994, 1.006):
            place(chord, osc([f * d * r for r in rise], shape="saw"), 0.0, 0.25)
    growl = drive(norm(filt(chord, "lp", curve(L, [(0.0, 250.0), (0.12, 2600.0), (0.45, 900.0), (L, 300.0)]), 3.0)), 2.5)
    growl = mul(growl, env_ad(L, 0.012, 0.32, 0.05))
    clang = mul(fm(330.0, L, 3.5, curve(L, [(0.0, 3.0), (0.4, 0.2)], "lin")), env_ad(L, 0.001, 0.22))
    s["pu_damage"] = reverb(layer((enorm(impact, 0.35), 1.0), (enorm(growl, 0.5), 1.0), (enorm(clang, 0.15), 1.0)),
                            0.5, 0.4, 0.2, 0.2)
    # Haste: zippy upward zip, quick chip triplet, rising whoosh.
    L = 0.55
    zp = mul(osc(curve(0.2, [(0.0, 380.0), (0.2, 2400.0)]), shape="square"),
             env_pts(0.2, [(0.0, 0.0), (0.01, 1.0), (0.18, 0.8), (0.2, 0.0)]))
    zp = lp4(mul(zp, tremolo(0.2, 32.0, 0.6)), 5000.0)
    arp = zeros(L)
    for k, f in enumerate((1318.5, 1760.0, 2637.0)):
        place(arp, chip(f, 0.16, 0.25, 0.05), 0.19 + k * 0.055)
    whoosh = nz(L, 231, "bp", curve(L, [(0.0, 700.0), (0.3, 7000.0)]), 1.2, attack=0.12, tau=0.12)
    s["pu_speed"] = echo(layer((zp, 0.8), (arp, 0.7), (whoosh, 0.5)), 0.075, 0.3, 0.2, tail=0.15)
    # Overshield: beating high chord (shimmer), energy-field swell, sparkles.
    L = 0.95
    sh = zeros(L)
    for f in (1046.5, 1318.5, 1568.0, 1975.5):
        for d in (-3.0, 3.0):
            place(sh, osc(f + d, L), 0.0, 0.2)
    sh = mul(mul(sh, tremolo(L, 16.0, 0.35)), env_pts(L, [(0.0, 0.0), (0.08, 1.0), (0.45, 0.6), (L, 0.0)]))
    woom = mul(osc(curve(L, [(0.0, 130.0), (0.3, 260.0)]), shape="triangle"),
               env_pts(L, [(0.0, 0.0), (0.05, 1.0), (0.35, 0.3), (0.6, 0.0)]))
    sparkle = zeros(L)
    rng = random.Random(241)
    for k in range(9):
        place(sparkle, bell(rng.uniform(2800.0, 5200.0), 0.25, 0.06), 0.05 + k * 0.06 + rng.uniform(0.0, 0.03),
              rng.uniform(0.4, 1.0))
    s["pu_shield"] = reverb(layer((sh, 1.0), (woom, 0.6), (fit(sparkle, L), 0.35)), 0.6, 0.3, 0.3, 0.3)
    # Power-up runs out: falling saw with a slowing wobble and a closing filter.
    L = 0.75
    f = curve(L, [(0.0, 900.0), (0.65, 110.0)])
    tn = filt(layer((osc(f, shape="saw"), 0.6), (osc([x * 0.5 for x in f], shape="square"), 0.4)),
              "lp", curve(L, [(0.0, 4500.0), (L, 300.0)]), 1.5)
    tn = mul(mul(tn, tremolo(L, curve(L, [(0.0, 22.0), (L, 4.0)]), 0.8)),
             env_pts(L, [(0.0, 0.0), (0.01, 1.0), (0.5, 0.7), (L, 0.0)]))
    s["powerup_expire"] = place(tn, thump(0.15, 110.0, 50.0, 0.03, 0.05), 0.6, 0.5)
    # Power weapon incoming: boom + gong + low tritone brass swell + eerie high tritone.
    L = 1.9
    boom = layer((enorm(thump(L, 85.0, 30.0, 0.08, 0.35), 0.75), 1.0), (enorm(nz(L, 251, "lp", 400.0, tau=0.25), 0.25), 1.0))
    gong = mul(fm(98.0, L, 1.4, curve(L, [(0.0, 4.5), (L, 0.4)], "lin")), env_ad(L, 0.002, 0.7))
    horn = brass((65.41, 130.81, 155.56, 185.0), L, attack=0.25, tau=0.9, hold=0.3, bright=1400.0)
    eerie = mul(layer((osc(1480.0, L), 1.0), (osc(1046.5, L), 1.0)),
                env_pts(L, [(0.0, 0.0), (0.4, 0.3), (1.2, 0.15), (L, 0.0)]))
    pws = layer((enorm(boom, 0.35), 1.0), (enorm(gong, 0.25), 1.0), (enorm(horn, 0.35), 1.0), (enorm(eerie, 0.02), 1.0))
    s["power_weapon_spawn"] = fade_tail(reverb(drive(norm(pws), 1.4), 0.8, 0.4, 0.3, 0.6), 0.3)
    # Teleport: FM "vwoop" up, ring-modulated, phaser noise, bright zap on arrival.
    L = 0.6
    vw = mul(fm(curve(L, [(0.0, 180.0), (0.22, 1700.0), (0.3, 900.0), (L, 1400.0)]), None, 2.01,
                curve(L, [(0.0, 3.0), (L, 0.5)], "lin")),
             env_pts(L, [(0.0, 0.0), (0.02, 1.0), (0.25, 0.8), (0.32, 0.3), (L, 0.0)]))
    vw = mul(vw, tremolo(L, 37.0, 0.5))
    phaser = nz(L, 261, "bp", curve(L, [(0.0, 6000.0), (0.25, 700.0), (L, 3000.0)]), 4.0, attack=0.01, tau=0.3)
    zap = layer((tone2(2637.0, 0.2, "sine", 0.001, 0.05), 1.0), (nz(0.2, 262, "hp", 4000.0, tau=0.03), 0.6))
    s["teleport"] = reverb(layer((vw, 1.0), (phaser, 0.4), (zap, 0.5, 0.24)), 0.5, 0.3, 0.25, 0.2)
    # Jump pad: spring "boing" that rises as you launch + pad thunk + whoosh.
    L = 0.55
    fr = [170.0 * (1.0 + 2.2 * x / L) * (1.0 + 0.22 * math.sin(TAU * 17.0 * x) * math.exp(-x / 0.18))
          for x in (i / RATE for i in range(n(L)))]
    boing = mul(layer((osc(fr), 1.0), (osc([2.0 * v for v in fr], shape="triangle"), 0.25)),
                env_pts(L, [(0.0, 0.0), (0.005, 1.0), (0.3, 0.6), (L, 0.0)]))
    whoosh = nz(L, 271, "bp", curve(L, [(0.0, 500.0), (0.35, 4000.0)]), 1.0, attack=0.08, tau=0.15)
    s["jump_pad"] = layer((boing, 1.0), (whoosh, 0.45), (thump(L, 140.0, 60.0, 0.02, 0.04), 0.8))
    # Landing: soft thud + dust scuff.
    L = 0.25
    s["land"] = layer((enorm(thump(L, 100.0, 45.0, 0.025, 0.05), 0.6), 1.0),
                      (enorm(nz(L, 281, "lp", 700.0, tau=0.045), 0.3), 1.0),
                      (enorm(nz(L, 282, "bp", 2500.0, 1.0, tau=0.015), 0.1), 1.0))
    for k in list(s):
        s[k] = done(k, s[k])
    return s


# ============================================================================
# == v2 modes and meta ========================================================
# ============================================================================

def wah_note(f, seconds, open_hz=1700.0, vib=0.0, sag=1.0):
    """Muted-trombone note: saw through a 'wah' low pass, optional sag/vibrato."""
    fr = curve(seconds, [(0.0, f), (seconds * 0.4, f), (seconds, f * sag)])
    if vib:
        fr = [v * (1.0 + vib * math.sin(TAU * 6.0 * i / RATE)) for i, v in enumerate(fr)]
    tone_ = layer((osc(fr, shape="saw"), 0.7), (osc(fr, shape="square"), 0.3))
    cut = curve(seconds, [(0.0, 400.0), (min(0.06, seconds * 0.4), open_hz), (seconds, 500.0)])
    return mul(filt(tone_, "lp", cut, 2.5), env_pts(seconds, [(0.0, 0.0), (0.012, 1.0), (seconds * 0.8, 0.8), (seconds, 0.0)]))


def snare_hit(seconds, seed):
    return layer((nz(seconds, seed, "bp", 3000.0, 0.6, tau=0.06), 1.0), (tone2(190.0, seconds, "triangle", 0.001, 0.04), 0.7))


def mode_sfx():
    s = {}
    # King of the Hill: soft tick while holding (repeats every second; keep gentle).
    L = 0.14
    s["hill_capture"] = layer((tone2(880.0, L, "sine", 0.002, 0.035), 1.0), (tone2(1318.5, L, "sine", 0.002, 0.03), 0.6),
                              (tone2(2637.0, L, "sine", 0.001, 0.012), 0.15))
    buzz = lp4(mul(layer((osc(466.16, 0.13, "square"), 1.0), (osc(493.88, 0.13, "square"), 1.0)),
                   env_ad(0.13, 0.004, 0.03, 0.07)), 2500.0)
    s["hill_contested"] = layer((buzz, 1.0), (buzz, 1.0, 0.19))
    L = 0.95
    hm = layer((nz(L, 301, "bp", curve(L, [(0.0, 400.0), (0.3, 3000.0), (L, 700.0)]), 1.2, attack=0.1, tau=0.25), 0.4),
               (thump(0.3, 120.0, 55.0, 0.03, 0.06), 0.6))
    for k, f in enumerate((659.25, 880.0, 1318.5)):
        place(hm, layer((bell(f, 0.6, 0.3), 0.8), (chip(f, 0.2, 0.5, 0.06), 0.3)), 0.12 + k * 0.11)
    s["hill_moved"] = echo(hm, 0.11, 0.25, 0.2, tail=0.2)
    # Gun Game.
    L = 0.75
    lu = zeros(L)
    for k, f in enumerate((523.25, 659.25, 783.99, 1046.5)):
        place(lu, chip(f, 0.12, 0.25, 0.05), k * 0.055)
    last = mul(osc([1318.5 * (1.0 + 0.012 * math.sin(TAU * 7.0 * i / RATE)) for i in range(n(0.4))], shape="pulse", duty=0.25),
               env_ad(0.4, 0.002, 0.12, 0.08))
    place(lu, lp4(last, 6000.0), 0.22)
    for k in range(5):
        place(lu, bell(2093.0 * (1.0 + 0.25 * k), 0.2, 0.05), 0.3 + k * 0.04, 0.25)
    s["levelup"] = echo(lu, 0.09, 0.25, 0.18, tail=0.15)
    dm = zeros(0.9)
    place(dm, wah_note(392.0, 0.16), 0.0)
    place(dm, wah_note(369.99, 0.16), 0.18)
    place(dm, wah_note(349.23, 0.5, 1500.0, vib=0.02, sag=0.9), 0.36)
    s["demoted"] = dm
    L = 1.25
    ft = layer((enorm(brass((220.0, 261.63, 329.63, 440.0), L, attack=0.01, tau=0.5, hold=0.12, bright=3200.0), 0.45), 1.0),
               (enorm(mul(fm(110.0, L, 1.4, curve(L, [(0.0, 4.0), (L, 0.3)], "lin")), env_ad(L, 0.002, 0.5)), 0.15), 1.0),
               (enorm(bell(1760.0, L, 0.5), 0.06), 1.0),
               (enorm(thump(L, 110.0, 40.0, 0.04, 0.15), 0.3), 1.0),
               (enorm(nz(L, 311, "hp", 5000.0, attack=0.002, tau=0.35), 0.04), 1.0))
    s["final_tier"] = fade_tail(reverb(drive(norm(ft), 1.3), 0.7, 0.4, 0.25, 0.3), 0.2)
    # Streaks / bounty / revenge.
    L = 0.95
    bo = zeros(L)
    for k, f in enumerate((2637.0, 3520.0)):
        place(bo, bell(f, 0.5, 0.2), k * 0.07, 0.6)
    place(bo, layer((thump(0.3, 150.0, 70.0, 0.02, 0.08), 1.0), (snare_hit(0.3, 321), 0.4)), 0.13, 0.9)
    place(bo, brass((110.0, 164.81), 0.22, attack=0.01, tau=0.1, hold=0.05, bright=2000.0), 0.13, 0.7)
    place(bo, brass((116.54, 174.61), 0.55, attack=0.01, tau=0.25, hold=0.1, bright=2200.0), 0.36, 0.8)
    place(bo, thump(0.3, 130.0, 60.0, 0.02, 0.08), 0.36, 0.9)
    s["bounty_on"] = reverb(bo, 0.5, 0.4, 0.2, 0.2)
    L = 1.0
    sd = layer((enorm(thump(L, 95.0, 30.0, 0.05, 0.2), 0.45), 1.0),
               (enorm(nz(L, 331, "lp", 2000.0, tau=0.06), 0.15), 1.0),
               (enorm(nz(0.006, 332, "hp", 2500.0, tau=0.0015), 0.01), 1.0),
               (enorm(crackle(L, 333, 20, 0.02, 0.4, 3000.0, 8000.0, 0.01), 0.04), 1.0))
    down = curve(0.75, [(0.0, 1.0), (0.75, 0.25)])
    chord = zeros(0.75)
    for f in (440.0, 554.37, 659.25):
        place(chord, osc([f * d for d in down], shape="saw"), 0.0, 0.33)
    chord = mul(filt(chord, "lp", curve(0.75, [(0.0, 5000.0), (0.75, 300.0)]), 1.2), env_ad(0.75, 0.005, 0.3))
    place(sd, enorm(chord, 0.35), 0.06)
    s["shutdown"] = fade_tail(reverb(drive(norm(sd), 1.5), 0.6, 0.4, 0.2, 0.2), 0.15)
    L = 0.85
    rv = zeros(L)
    for k, (f1, f2) in enumerate(((164.81, 246.94), (196.0, 293.66), (246.94, 369.99))):
        place(rv, brass((f1, f2), 0.09, attack=0.004, tau=0.04, hold=0.03, bright=3500.0), k * 0.1)
        place(rv, thump(0.12, 160.0, 70.0, 0.015, 0.04), k * 0.1, 0.8)
    place(rv, brass((329.63, 493.88, 659.25), 0.5, attack=0.005, tau=0.25, hold=0.06, bright=4000.0), 0.32, 1.2)
    place(rv, layer((thump(0.4, 120.0, 45.0, 0.03, 0.12), 1.0), (snare_hit(0.3, 341), 0.6)), 0.32)
    s["revenge"] = fade_tail(fit(reverb(drive(norm(rv), 1.8), 0.5, 0.4, 0.18, 0.1), L), 0.1)
    # Team scores.
    L = 0.65
    tp = layer((bell(1046.5, L, 0.35), 0.8), (bell(1568.0, L - 0.1, 0.4), 1.0, 0.1))
    pad = zeros(L)
    for f in (523.25, 659.25, 783.99):
        place(pad, osc(f, L, "triangle"), 0.0, 0.3)
    s["team_point"] = place(tp, mul(pad, env_pts(L, [(0.0, 0.0), (0.05, 1.0), (0.3, 0.5), (L, 0.0)])), 0.0, 0.25)
    # Countdown beep (3-2-1) and GO.
    L = 0.2
    s["countdown"] = mul(layer((osc(880.0, L), 1.0), (lp4(osc(880.0, L, "square"), 3000.0), 0.3)), env_ad(L, 0.003, 0.03, 0.11))
    L = 0.65
    go = mul(layer((osc(1760.0, L), 1.0), (lp4(osc(1760.0, L, "square"), 4000.0), 0.25)), env_ad(L, 0.003, 0.12, 0.25))
    chord = zeros(L)
    for f in (880.0, 1108.73, 1318.5):
        place(chord, tone2(f, L, "triangle", 0.004, 0.2, 0.15), 0.0, 0.35)
    s["go"] = layer((go, 0.9), (chord, 0.7), (nz(L, 351, "bp", curve(L, [(0.0, 600.0), (0.3, 5000.0)]), 1.0, attack=0.05, tau=0.15), 0.3),
                    (thump(0.3, 130.0, 55.0, 0.02, 0.07), 0.6))
    # Map vote tick (woodblock).
    L = 0.06
    s["vote_tick"] = layer((tone2(1900.0, L, "sine", 0.0005, 0.01), 1.0), (nz(L, 361, "bp", 2500.0, 3.0, tau=0.006), 0.5))
    # Results fanfare: da-da-da DAA, da DAAAA over timpani and a cymbal swell.
    L = 2.3
    fan = zeros(L)
    for t, f, d in ((0.0, 392.0, 0.12), (0.13, 523.25, 0.12), (0.26, 659.25, 0.12), (0.39, 783.99, 0.35),
                    (0.75, 659.25, 0.12), (0.88, 783.99, 1.3)):
        place(fan, brass((f, f * 2.0), d + 0.05, attack=0.012, tau=d * 0.8, hold=d * 0.5, bright=3400.0, detune=0.004), t)
    place(fan, brass((261.63, 329.63, 392.0), 1.4, attack=0.03, tau=0.6, hold=0.3, bright=2200.0), 0.88, 0.7)
    for t in (0.0, 0.39, 0.88):
        place(fan, thump(0.5, 110.0, 60.0, 0.05, 0.15), t, 0.6)
    place(fan, nz(1.4, 371, "hp", 5000.0, attack=0.02, tau=0.5), 0.88, 0.12)
    s["results"] = fade_tail(fit(reverb(fan, 0.7, 0.4, 0.25, 0.4), L), 0.3)
    # Award card reveal: reverse swell into a sparkly major chord.
    L = 1.0
    aw = nz(L, 381, "bp", curve(L, [(0.0, 300.0), (0.28, 5000.0)]), 1.0, attack=0.26, tau=0.03)
    for f in (1318.5, 1661.2, 1975.5):
        place(aw, bell(f, 0.7, 0.35), 0.28, 0.5)
    place(aw, thump(0.3, 140.0, 60.0, 0.02, 0.06), 0.28, 0.7)
    rng = random.Random(382)
    for k in range(6):
        place(aw, bell(rng.uniform(3000.0, 5500.0), 0.2, 0.05), 0.32 + k * 0.05, 0.25)
    s["award"] = fade_tail(fit(reverb(aw, 0.6, 0.3, 0.25, 0.3), L), 0.2)
    # Final minute: three brass stabs with hits, then a rising two-tone alarm.
    L = 1.6
    fm_ = zeros(L)
    for k in range(3):
        place(fm_, brass((220.0, 261.63, 329.63, 440.0), 0.15, attack=0.004, tau=0.06, hold=0.05, bright=3800.0), k * 0.2)
        place(fm_, layer((thump(0.25, 130.0, 50.0, 0.02, 0.08), 1.0), (snare_hit(0.25, 391 + k), 0.5)), k * 0.2)
    al = layer((osc(880.0, 1.0, "square"), 1.0), (osc(932.33, 1.0, "square"), 1.0))
    al = mul(mul(lp4(al, 3000.0), tremolo(1.0, curve(1.0, [(0.0, 6.0), (1.0, 16.0)]), 0.9)),
             env_pts(1.0, [(0.0, 0.0), (0.7, 0.8), (0.95, 1.0), (1.0, 0.0)]))
    place(fm_, al, 0.6, 0.35)
    s["final_minute"] = fade_tail(fit(reverb(drive(norm(fm_), 1.3), 0.5, 0.4, 0.15, 0.1), L), 0.05)
    # Sudden death: boom + gong + low tritone swell + two slow thumps + eerie glide.
    L = 2.1
    sdx = layer((enorm(thump(L, 80.0, 28.0, 0.1, 0.4), 0.3), 1.0),
                (enorm(mul(fm(73.4, L, 1.4, curve(L, [(0.0, 5.0), (L, 0.5)], "lin")), env_ad(L, 0.002, 0.8)), 0.2), 1.0),
                (enorm(brass((65.41, 92.5, 130.81), L, attack=0.35, tau=0.8, hold=0.4, bright=1200.0), 0.3), 1.0),
                (enorm(mul(osc(curve(L, [(0.0, 2000.0), (L, 1500.0)])), env_pts(L, [(0.0, 0.0), (0.5, 0.2), (L, 0.0)])), 0.02), 1.0))
    for t in (0.95, 1.2):
        place(sdx, enorm(thump(0.3, 70.0, 40.0, 0.03, 0.08), 0.07), t)
    s["sudden_death"] = fade_tail(fit(reverb(drive(norm(sdx), 1.4), 0.85, 0.4, 0.3, 0.4), L), 0.3)
    for k in list(s):
        s[k] = done(k, s[k])
    return s


# ============================================================================
# == v2 fun (emotes) and UI ===================================================
# ============================================================================

def syllable(seconds, pitch_pts, vowels, scale_f=1.2, breath=0.05, h=0.0, seed=0, src="saw"):
    """One cartoon-voice syllable with an optional breathy 'h' onset."""
    v = voice(curve(seconds, pitch_pts), seconds, vowels, scale_f, breath, seed=seed, src=src)
    v = mul(norm(v), env_pts(seconds, [(0.0, 0.0), (0.012, 1.0), (seconds * 0.6, 0.8), (seconds, 0.0)]))
    if h:
        hh = nz(h + 0.02, seed + 1, "bp", 1600.0 * scale_f, 0.8, attack=h * 0.6, tau=0.02)
        return place(place([], norm(hh), 0.0, 0.35), v, h)
    return v


def fun_sfx():
    s = {}
    # Honk (goose / clown horn).
    L = 0.42
    honk = voice(curve(L, [(0.0, 300.0), (0.04, 370.0), (0.3, 350.0), (L, 290.0)]), L,
                 [(0.0, "a"), (0.2, "o"), (L, "o")], 1.15, 0.03, seed=401, src="pulse")
    s["emote_1"] = drive(norm(mul(honk, env_pts(L, [(0.0, 0.0), (0.015, 1.0), (0.3, 0.9), (L, 0.0)]))), 2.0)
    # Squeak (rubber duck).
    L = 0.35
    sq = voice(curve(L, [(0.0, 900.0), (0.08, 1700.0), (0.2, 1500.0), (0.28, 1900.0), (L, 1600.0)]), L,
               [(0.0, "i"), (0.15, "u"), (L, "i")], 1.6, 0.12, seed=411, src="triangle")
    s["emote_2"] = mul(layer((norm(sq), 1.0), (osc(curve(L, [(0.0, 900.0), (0.08, 1700.0), (0.2, 1500.0), (0.28, 1900.0), (L, 1600.0)])), 0.3)),
                       env_pts(L, [(0.0, 0.0), (0.02, 1.0), (0.25, 0.8), (L, 0.0)]))
    # Laugh: ha-ha-ha-ha.
    la = []
    for k in range(4):
        p0 = 320.0 - 16.0 * k
        place(la, syllable(0.1, [(0.0, p0), (0.1, p0 * 0.85)], [(0.0, "a"), (0.1, "a")], 1.25, 0.08, 0.025, 421 + k * 3),
              k * 0.11, 1.0 - 0.1 * k)
    s["emote_3"] = la
    # Yahoo!
    ya = syllable(0.17, [(0.0, 240.0), (0.17, 290.0)], [(0.0, "i"), (0.06, "a"), (0.17, "a")], 1.2, 0.05, 0.0, 431)
    hoo = syllable(0.3, [(0.0, 330.0), (0.15, 540.0), (0.3, 500.0)], [(0.0, "u"), (0.3, "o")], 1.2, 0.06, 0.03, 434)
    s["emote_4"] = place(ya, hoo, 0.16)
    # UI: back (falling blip, mirror of ui_click) and toggle (switch click + blip).
    L = 0.08
    s["ui_back"] = layer((mul(osc(curve(L, [(0.0, 1150.0), (L, 760.0)]), shape="triangle"), env_ad(L, 0.001, 0.025)), 1.0),
                         (nz(0.008, 441, "hp", 5000.0, tau=0.002), 0.3))
    L = 0.07
    s["ui_toggle"] = layer((nz(0.005, 451, "hp", 3000.0, tau=0.0012), 0.6),
                           (lp4(tone2(1400.0, 0.035, "square", 0.001, 0.012), 4000.0), 0.4, 0.004),
                           (nz(0.005, 452, "hp", 3000.0, tau=0.0012), 0.35, 0.03))
    for k in list(s):
        s[k] = done(k, s[k])
    return s


# ============================================================================
# == v2 music engine ==========================================================
# Loop-safe renderer: notes that run past the end wrap into the start, every
# bus effect runs circularly (pre-rolled with the loop's own tail), so the last
# sample flows straight into the first. Buses are balanced by gated loudness,
# the master is limited to MUSIC_CEIL_DB and normalized to MUSIC_LUFS.
# ============================================================================

_PC = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6,
       "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}


def midi(name):
    """'A4' -> 69, 'C#5' -> 73."""
    return 12 * (int(name[-1]) + 1) + _PC[name[:-1]]


def hz(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def melody(text):
    """'A4:2 C5:2 r:4 | ...' (lengths in 16ths; '|' is ignored) -> [(step, length, midi)]."""
    out = []
    step = 0.0
    for tok in text.split():
        if tok == "|":
            continue
        name, ln = tok.split(":")
        if name != "r":
            out.append((step, float(ln), midi(name)))
        step += float(ln)
    return out


_ICACHE = {}


def cached(fn):
    """Memoizes instrument renders (same note + length -> same samples)."""
    def wrapper(*args, **kw):
        key = (fn.__name__, RATE) + args + tuple(sorted(kw.items()))
        if key not in _ICACHE:
            _ICACHE[key] = fn(*args, **kw)
        return _ICACHE[key]
    wrapper.__name__ = fn.__name__
    return wrapper


def _t(seconds):
    return [i / RATE for i in range(n(seconds))]


# --- Drum kit ---------------------------------------------------------------

@cached
def dr_kick(tone=1.0, decay=0.3):
    L = decay + 0.05
    body = thump(L, 155.0 * tone, 47.0 * tone, 0.028, decay * 0.42, attack=0.0008)
    click = nz(0.006, 7001, "hp", 3000.0, tau=0.0015)
    return drive(norm(layer((body, 1.0), (click, 0.22))), 1.8)


@cached
def dr_snare(tone=1.0, decay=0.18, seed=7011):
    L = decay + 0.05
    noise = filt(nz(L, seed, "hp", 1200.0, tau=decay * 0.35), "lp", 9000.0)
    body = layer((tone2(185.0 * tone, L, "sine", 0.001, 0.05), 1.0), (tone2(330.0 * tone, L, "sine", 0.001, 0.03), 0.5))
    return drive(norm(layer((enorm(noise, 0.6), 1.0), (enorm(body, 0.4), 1.0))), 1.8)


@cached
def dr_clap(seed=7021):
    out = []
    for k, t in enumerate((0.0, 0.011, 0.022)):
        place(out, nz(0.02, seed + k, "bp", 1400.0, 0.9, tau=0.004), t)
    place(out, nz(0.2, seed + 9, "bp", 1300.0, 0.7, tau=0.06), 0.03, 0.8)
    return drive(norm(fit(out, 0.25)), 1.6)


@cached
def dr_hat(open_=False, seed=7031):
    L = 0.26 if open_ else 0.06
    metal = zeros(L)
    for f in (205.3, 304.4, 369.6, 522.7, 540.0, 800.0):
        place(metal, osc(f * 1.9, L, "square"), 0.0, 1.0)
    src = filt(filt(layer((metal, 0.08), (white(L, seed), 1.0)), "hp", 7000.0), "bp", 10000.0, 0.7)
    return norm(mul(src, env_ad(L, 0.0005, 0.08 if open_ else 0.016)))


@cached
def dr_shaker(seed=7041):
    L = 0.08
    return norm(mul(filt(white(L, seed), "bp", 6500.0, 1.2), env_pts(L, [(0.0, 0.0), (0.015, 1.0), (0.03, 0.5), (L, 0.0)])))


@cached
def dr_crash(seed=7051):
    L = 2.4
    metal = zeros(L)
    for f in (340.0, 492.0, 587.0, 735.0, 913.0, 1182.0):
        place(metal, osc(f * 2.3, L, "square"), 0.0, 1.0)
    src = filt(layer((metal, 0.05), (white(L, seed), 1.0)), "hp", 4500.0)
    return norm(mul(src, env_ad(L, 0.002, 0.6)))


@cached
def dr_tom(f=110.0):
    L = 0.4
    return norm(layer((thump(L, f * 1.6, f, 0.04, 0.13), 1.0), (nz(L, 7061, "bp", f * 4.0, 1.0, tau=0.03), 0.15)))


@cached
def fx_riser(seconds, seed=7071):
    """Noise swell rising in pitch, peaking at the end (into a downbeat)."""
    x = nz(seconds, seed, "bp", curve(seconds, [(0.0, 400.0), (seconds, 9000.0)]), 1.4, attack=seconds * 0.98, tau=1.0)
    return norm(fade_tail(x, 0.01))


@cached
def fx_impact(seed=7081):
    L = 1.6
    return norm(layer((thump(L, 90.0, 32.0, 0.08, 0.35), 1.0), (nz(L, seed, "lp", 900.0, tau=0.25), 0.25)))


# --- Synths -----------------------------------------------------------------

@cached
def sy_bass(f, dur, kind="saw", cut=700.0, env_amt=3.0, q=1.1, decay=0.09, sub=0.6, drive_amt=1.2):
    L = dur + 0.012
    if kind == "reese":
        src = layer((osc(f * 0.993, L, "saw"), 0.5), (osc(f * 1.007, L, "saw", phase=0.37), 0.5))
    elif kind == "square":
        src = osc(f, L, "pulse", duty=0.4)
    elif kind == "round":
        src = layer((osc(f, L, "triangle"), 0.7), (osc(f, L, "saw"), 0.3))
    else:
        src = osc(f, L, "saw")
    k = 1.0 / (decay * RATE)
    cutoff = [cut * (1.0 + env_amt * math.exp(-i * k)) for i in range(len(src))]
    tone_ = filt(src, "lp", cutoff, q, block=32)
    tone_ = layer((tone_, 1.0), (osc(f, L), sub))
    env = env_pts(L, [(0.0, 0.0), (0.003, 1.0), (max(0.004, dur - 0.004), 0.85), (L, 0.0)])
    return drive(mul(tone_, env), drive_amt)


@cached
def sy_pad(freqs, dur, cut=2000.0, attack=0.25, release=0.5, detune=0.007, shape="saw"):
    L = dur + release
    out = zeros(L)
    for f in freqs:
        for k, d in enumerate((1.0 - detune, 1.0 + detune)):
            place(out, osc(f * d, L, shape, phase=(f * 0.731 + k * 0.5) % 1.0), 0.0, 1.0 / len(freqs))
    out = lp4(out, cut)
    return mul(out, env_pts(L, [(0.0, 0.0), (attack, 1.0), (dur, 0.8), (L, 0.0)]))


@cached
def sy_pluck(f, dur, bright=3500.0, decay=0.16, shape="saw", q=1.0):
    L = dur + decay * 1.5
    k = 1.0 / (decay * 0.5 * RATE)
    cutoff = [250.0 + bright * math.exp(-i * k) for i in range(n(L))]
    tone_ = filt(osc(f, L, shape, duty=0.3), "lp", cutoff, q, block=32)
    return mul(tone_, env_ad(L, 0.002, decay))


@cached
def sy_lead(f, dur, shape="square", vib=0.006, cut=4200.0, attack=0.012, release=0.07, layer2=0.4):
    L = dur + release
    t = _t(L)
    fr = [f * (1.0 + vib * math.sin(TAU * 5.5 * x) * min(1.0, max(0.0, (x - 0.14) / 0.2))) for x in t]
    src = layer((osc(fr, shape=shape, duty=0.3), 1.0), (osc([v * 1.004 for v in fr], shape="saw"), layer2))
    tone_ = filt(src, "lp", cut, 0.8)
    return mul(tone_, env_pts(L, [(0.0, 0.0), (attack, 1.0), (max(attack, dur), 0.8), (L, 0.0)]))


@cached
def sy_soft(f, dur, attack=0.04, release=0.25, vib=0.005):
    """Mellow triangle/sine lead (menu)."""
    L = dur + release
    t = _t(L)
    fr = [f * (1.0 + vib * math.sin(TAU * 5.0 * x) * min(1.0, x / 0.3)) for x in t]
    src = layer((osc(fr, shape="triangle"), 1.0), (osc(fr), 0.6), (osc([2.0 * v for v in fr]), 0.08),
                (filt(osc(fr, shape="saw"), "lp", 2800.0), 0.3))
    return mul(src, env_pts(L, [(0.0, 0.0), (attack, 1.0), (max(attack, dur), 0.75), (L, 0.0)]))


@cached
def sy_ep(f, dur):
    """FM electric piano (DX-style tine)."""
    L = dur + 0.35
    t = _t(L)
    idx = [0.3 + 2.0 * math.exp(-x / 0.22) for x in t]
    body = fm(f, L, 1.0, idx)
    tine = fm(f, L, 14.0, 0.5)
    rel = env_pts(L, [(0.0, 1.0), (dur, 1.0), (L, 0.0)])
    return mul(layer((mul(body, env_ad(L, 0.002, 0.9)), 1.0), (mul(tine, env_ad(L, 0.001, 0.05)), 0.4)), rel)


@cached
def sy_chip(f, dur, duty=0.25):
    L = dur + 0.01
    return lp4(mul(osc(f, L, "pulse", duty=duty), env_pts(L, [(0.0, 0.0), (0.002, 1.0), (min(0.1, dur), 0.7), (dur, 0.65), (L, 0.0)])), 7000.0)


@cached
def sy_stab(freqs, dur, bright=3200.0):
    L = dur + 0.05
    out = zeros(L)
    for f in freqs:
        for d in (0.995, 1.005):
            place(out, osc(f * d, L, "saw"), 0.0, 1.0 / len(freqs))
    k = 1.0 / (0.05 * RATE)
    cutoff = [400.0 + bright * math.exp(-i * k) for i in range(len(out))]
    return mul(filt(out, "lp", cutoff, 1.3, block=32), env_pts(L, [(0.0, 0.0), (0.003, 1.0), (dur, 0.6), (L, 0.0)]))


# --- Song -------------------------------------------------------------------

class Song:
    def __init__(self, name, bpm, bars, key):
        self.name, self.bpm, self.bars, self.key = name, bpm, bars, key
        self.step = 60.0 / bpm / 4.0
        self.N = int(round(bars * 16 * self.step * RATE))
        self.buses = {}
        self.kicks = []

    def pos(self, bar, step=0.0):
        return int(round((bar * 16 + step) * self.step * RATE))

    def dur(self, steps):
        return round(steps * self.step, 5)

    def add(self, bus, p, samples, g=1.0):
        buf = self.buses.setdefault(bus, [0.0] * self.N)
        N = self.N
        i = 0
        total = len(samples)
        while i < total:
            start = (p + i) % N
            k = min(total - i, N - start)
            buf[start:start + k] = [a + b * g for a, b in zip(buf[start:start + k], samples[i:i + k])]
            i += k

    def hit(self, bus, inst, bar, steps, g=1.0, vel=None, swing=0.0):
        for k, st in enumerate(steps):
            v = vel[k % len(vel)] if vel else 1.0
            off = swing if int(st) % 2 == 1 else 0.0
            p = self.pos(bar, st + off)
            self.add(bus, p, inst, g * v)
            if bus == "kick":
                self.kicks.append(p)

    def notes(self, bus, bar, notes, inst, g=1.0, transpose=0, gate=0.95, **kw):
        for st, ln, m in notes:
            self.add(bus, self.pos(bar, st), inst(hz(m + transpose), self.dur(ln * gate), **kw), g)

    def bass(self, bus, bar, root, pattern, inst, g=1.0, **kw):
        for st, ln, iv in pattern:
            accent = 1.0 if st % 4 == 0 else 0.82
            self.add(bus, self.pos(bar, st), inst(hz(root + iv), self.dur(ln * 0.9), **kw), g * accent)

    def arp(self, bus, bar, chord, pattern, inst, rate=1.0, octave=12, g=1.0, gate=0.85, vel=None, **kw):
        tones = list(chord)
        steps = int(round(16 / rate))
        for k in range(steps):
            idx = pattern[k % len(pattern)]
            m = tones[idx % len(tones)] + 12 * (idx // len(tones)) + octave
            v = vel[k % len(vel)] if vel else 1.0
            self.add(bus, self.pos(bar, k * rate), inst(hz(m), self.dur(rate * gate), **kw), g * v)


def circular(fn, buf, warm=4.0):
    """Runs a stateful effect as if the loop had already been playing."""
    W = min(len(buf), n(warm))
    y = fn(buf[-W:] + buf)
    return y[W:W + len(buf)]


def duck(song, depth, release=0.16):
    """Sidechain gain curve from the kick hits (synthwave pump)."""
    N = song.N
    g = [1.0] * N
    a, r = n(0.004), n(release)
    shape = [1.0 - depth * (i / a) for i in range(a)] + [1.0 - depth * (1.0 - i / r) ** 2 for i in range(r)]
    for p in song.kicks:
        for i, v in enumerate(shape):
            j = (p + i) % N
            if v < g[j]:
                g[j] = v
    return g


def limiter(x, ceil, look=0.003, release=0.15):
    """Look-ahead peak limiter (centred window min + box smoothing + release)."""
    from collections import deque
    N = len(x)
    la = max(1, n(look))
    need = [min(1.0, ceil / abs(v)) if v else 1.0 for v in x]
    m = [1.0] * N
    dq = deque()
    for i in range(N + la):
        if i < N:
            while dq and need[dq[-1]] >= need[i]:
                dq.pop()
            dq.append(i)
        c = i - la
        if c >= 0:
            while dq[0] < c - la:
                dq.popleft()
            m[c] = need[dq[0]]
    h = max(1, la // 2)
    acc = [0.0]
    s = 0.0
    for v in m:
        s += v
        acc.append(s)
    avg = [(acc[min(N, i + h + 1)] - acc[max(0, i - h)]) / (min(N, i + h + 1) - max(0, i - h)) for i in range(N)]
    k = 1.0 - math.exp(-1.0 / (release * RATE))
    out = [0.0] * N
    g = 1.0
    for i in range(N):
        g += (1.0 - g) * k
        if avg[i] < g:
            g = avg[i]
        out[i] = x[i] * g
    return out


def finalize(song, levels, sends=None, ducking=None, target=MUSIC_LUFS):
    """Balances buses by gated loudness, adds circular send effects and the
    sidechain pump, then limits and normalizes the loop-safe master."""
    sends = sends or {}
    ducking = ducking or {}
    N = song.N
    duck_cache = {}
    verb_in = [0.0] * N
    echo_in = {}
    mixbus = [0.0] * N
    for name, buf in song.buses.items():
        lvl = loud_integrated(buf)
        g = db2lin(levels.get(name, -20.0) - lvl) if lvl > -69.0 else 0.0
        buf = [v * g for v in buf]
        if name in ducking:
            d = ducking[name]
            if d not in duck_cache:
                duck_cache[d] = duck(song, d)
            buf = mul(buf, duck_cache[d])
        for fx, amt in sends.get(name, {}).items():
            if fx == "verb":
                verb_in = [a + b * amt for a, b in zip(verb_in, buf)]
            else:  # ("echo", delay in 16ths)
                echo_in.setdefault(fx, [0.0] * N)
                echo_in[fx] = [a + b * amt for a, b in zip(echo_in[fx], buf)]
        mixbus = [a + b for a, b in zip(mixbus, buf)]
    for fx, buf in echo_in.items():
        steps = float(fx.split(":")[1])
        wet = circular(lambda x: echo(x, song.dur(steps), 0.42, 1.0, tail=0.0, tone_hz=3000.0, dry=0.0), buf, 6.0)
        mixbus = [a + b for a, b in zip(mixbus, wet)]
    if any(verb_in):
        verb_in = filt(verb_in, "hp", 250.0)
        wet = circular(lambda x: reverb(x, 0.78, 0.45, 1.0, tail=0.0, dry=0.0), verb_in, 4.0)
        mixbus = [a + b for a, b in zip(mixbus, wet)]
    mixbus = circular(lambda x: filt(x, "hp", 28.0), mixbus, 1.0)
    ceil = db2lin(MUSIC_CEIL_DB)
    gain_db = target - loud_integrated(mixbus)
    out = mixbus
    for _ in range(3):
        g = db2lin(gain_db)
        W = n(0.5)
        pre = [v * g for v in mixbus[-W:] + mixbus + mixbus[:W]]
        out = limiter(pre, ceil * 0.985)[W:W + N]
        err = target - loud_integrated(out)
        if abs(err) < 0.15:
            break
        gain_db += err
    pk = max(abs(v) for v in out)
    if pk > ceil:
        out = [v * ceil / pk for v in out]
    return out


# --- Tracks -----------------------------------------------------------------
# Chords are (bass root midi, voicing midi tuple). Sections are 8 bars; the
# first section is the lightest so the loop restart feels like a breath.

def _pad(song, bar, chord, bars=1, **kw):
    song.add("pad", song.pos(bar), sy_pad(tuple(hz(m) for m in chord), song.dur(16 * bars), **kw))


def _fill(song, bar, kind="snare"):
    if kind == "snare":
        song.hit("snare", dr_snare(), bar, (13, 14, 15), vel=(0.45, 0.65, 0.9))
    elif kind == "toms":
        for st, f in ((8, 165.0), (10, 135.0), (12, 110.0), (14, 90.0)):
            song.hit("toms", dr_tom(f), bar, (st,))
    elif kind == "roll":
        song.hit("snare", dr_snare(), bar, [8 + k for k in range(8)], vel=[0.3 + 0.06 * k for k in range(8)])


def track_arena():
    """Driving arcade synthwave, A minor, 128 bpm."""
    song = Song("arena_loop", 128, 32, "A minor")
    CH = {"Am": (33, (57, 60, 64)), "F": (29, (57, 60, 65)), "C": (36, (55, 60, 64)), "G": (31, (55, 59, 62)),
          "Em": (28, (55, 59, 64)), "E": (28, (56, 59, 64))}
    prog = ["Am", "F", "C", "G"] * 4 + ["F", "G", "Em", "Am", "F", "G", "E", "E"] + ["Am", "F", "C", "G"] * 2
    octave_bass = [(st, 2, 12 if st % 4 == 2 else 0) for st in range(0, 16, 2)]
    sync_bass = [(0, 3, 0), (3, 3, 0), (6, 2, 12), (8, 3, 0), (11, 3, 0), (14, 2, 12)]
    for bar in range(32):
        sec = bar // 8
        root, chord = CH[prog[bar]]
        song.hit("kick", dr_kick(), bar, (0, 4, 8, 12))
        song.hit("snare", dr_snare(), bar, (4, 12))
        song.hit("clap", dr_clap(), bar, (4, 12))
        if sec == 0:
            song.hit("hats", dr_hat(), bar, (2, 6, 10, 14))
        else:
            song.hit("hats", dr_hat(), bar, list(range(16)), vel=(0.4, 0.28, 1.0, 0.28))
        if sec in (1, 3):
            song.hit("ohats", dr_hat(True), bar, (2, 6, 10, 14))
        if bar % 8 == 0:
            song.hit("crash", dr_crash(), bar, (0,))
        song.bass("bass", bar, root, sync_bass if sec == 2 else octave_bass, sy_bass)
        _pad(song, bar, chord, cut=1800.0 if sec != 2 else 2600.0)
        if sec >= 1:
            song.arp("arp", bar, chord, (0, 1, 2, 3, 4, 3, 2, 1), sy_pluck, vel=(1.0, 0.7, 0.85, 0.7))
    for bar in (7, 15):
        _fill(song, bar)
    _fill(song, 23, "toms")
    _fill(song, 31, "roll")
    for bar in (15, 23):
        song.add("fx", song.pos(bar), fx_riser(song.dur(16)))
    song.add("fx", song.pos(30), fx_riser(song.dur(32)))
    hook1 = melody("A4:2 C5:2 E5:2 A5:4 G5:2 E5:2 D5:2 | C5:2 F5:4 E5:2 C5:2 A4:4 C5:2 | "
                   "E5:2 G5:2 C6:4 B5:2 G5:2 E5:4 | D5:4 B4:2 D5:2 G5:6 r:2")
    hook2 = melody("A5:3 G5:3 E5:2 A5:4 C6:4 | A5:2 G5:2 F5:4 E5:2 F5:2 A5:4 | "
                   "G5:3 E5:3 C5:2 E5:4 G5:4 | B5:4 A5:2 G5:2 D5:4 B4:4")
    counter = melody("A5:8 C6:8 | B5:8 D6:4 B5:4 | G5:12 E5:4 | A5:16 | C6:8 A5:8 | D6:8 B5:8 | G#5:8 B5:8 | E6:12 r:4")
    song.notes("lead", 8, hook1, sy_lead)
    song.notes("lead", 12, hook2, sy_lead)
    song.notes("lead", 16, counter, sy_lead, shape="saw", vib=0.008)
    song.notes("lead", 24, hook2, sy_lead)
    song.notes("lead", 28, hook1, sy_lead)
    song.notes("chip", 24, hook2, sy_chip, transpose=12)
    song.notes("chip", 28, hook1, sy_chip, transpose=12)
    levels = {"kick": -12.0, "snare": -16.0, "clap": -17.5, "hats": -21.0, "ohats": -23.0, "crash": -24.0, "toms": -16.0,
              "bass": -11.5, "pad": -19.0, "arp": -18.5, "lead": -13.5, "chip": -21.0, "fx": -22.0}
    sends = {"snare": {"verb": 0.25}, "clap": {"verb": 0.3}, "lead": {"echo:3": 0.3, "verb": 0.2},
             "arp": {"echo:3": 0.3}, "chip": {"echo:3": 0.35}, "pad": {"verb": 0.12}, "toms": {"verb": 0.2}}
    return song, finalize(song, levels, sends, {"bass": 0.35, "pad": 0.6, "arp": 0.4})


def track_menu():
    """Chill, inviting synthwave, D major, 110 bpm half-time."""
    song = Song("menu_loop", 110, 24, "D major")
    CH = {"Dmaj9": (38, (54, 57, 61, 64)), "Bm9": (35, (57, 61, 62, 66)), "Gmaj7": (31, (55, 59, 62, 66)),
          "A6": (33, (57, 61, 64, 66)), "Em9": (40, (55, 59, 62, 66)), "F#m7": (30, (54, 57, 61, 64)),
          "A7sus4": (33, (57, 62, 64, 67))}
    prog = [c for c in ("Dmaj9", "Bm9", "Gmaj7", "A6") for _ in (0, 1)] * 2 + \
           [c for c in ("Em9", "F#m7", "Gmaj7", "A7sus4") for _ in (0, 1)]
    bass_pat = [(0, 5, 0), (6, 2, 0), (8, 3, 7), (11, 2, 12), (14, 2, 7)]
    for bar in range(24):
        sec = bar // 8
        root, chord = CH[prog[bar]]
        if bar % 2 == 0:
            _pad(song, bar, chord, 2, cut=2100.0, attack=0.6, release=0.9, detune=0.009)
        for st, ln, v in ((0, 6, 1.0), (6, 4, 0.7), (10, 6, 0.85)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.012 * k), sy_ep(hz(m), song.dur(ln)), v)
        song.bass("bass", bar, root, bass_pat, sy_bass, kind="round", cut=500.0, env_amt=1.5, sub=0.8, drive_amt=1.0)
        song.hit("shaker", dr_shaker(), bar, list(range(16)), vel=(0.5, 0.25, 0.8, 0.25), swing=0.12)
        if bar >= 4:
            song.hit("kick", dr_kick(0.9, 0.35), bar, (0, 6) if bar % 2 == 0 else (0, 6, 11))
            song.hit("snare", dr_snare(0.9, 0.22), bar, (8,))
            song.hit("hats", dr_hat(), bar, (2, 6, 10, 14), vel=(0.7, 0.5))
        if sec >= 1:
            song.arp("arp", bar, chord, (0, 1, 2, 3, 2, 1, 3, 2), sy_pluck, rate=2.0, octave=12,
                     vel=(1.0, 0.7), bright=3200.0, decay=0.22, shape="saw", q=0.8)
    song.hit("crash", dr_crash(), 8, (0,))
    song.hit("crash", dr_crash(), 16, (0,))
    for bar in (7, 15):
        song.add("fx", song.pos(bar), fx_riser(song.dur(16)))
    lead_b = melody("F#5:6 E5:2 D5:4 A4:4 | C#5:4 E5:4 r:8 | D5:6 C#5:2 B4:4 F#4:4 | A4:8 B4:4 C#5:4 | "
                    "D5:6 E5:2 F#5:4 A5:4 | G5:8 F#5:4 E5:4 | E5:6 F#5:2 E5:4 C#5:4 | E5:12 r:4")
    lead_c = melody("B5:8 A5:4 G5:4 | F#5:8 E5:4 D5:4 | C#5:6 E5:2 A5:8 | F#5:12 r:4 | "
                    "D5:4 F#5:4 B5:8 | A5:8 G5:4 F#5:4 | E5:8 D5:4 E5:4 | E5:6 D5:2 E5:4 r:4")
    song.notes("lead", 8, lead_b, sy_soft)
    song.notes("lead", 16, lead_c, sy_soft)
    for bar in (8, 12, 16, 20):
        song.add("bells", song.pos(bar), bell(hz(CH[prog[bar]][1][-1] + 24), 2.0, 0.6, 0.6), 1.0)
    levels = {"kick": -13.0, "snare": -15.5, "hats": -22.0, "shaker": -22.5, "crash": -25.0, "bass": -14.0,
              "pad": -17.5, "ep": -15.5, "arp": -18.0, "lead": -14.0, "bells": -21.0, "fx": -24.0}
    sends = {"snare": {"verb": 0.45}, "lead": {"echo:3": 0.35, "verb": 0.3}, "arp": {"echo:3": 0.4, "verb": 0.15},
             "ep": {"verb": 0.15}, "pad": {"verb": 0.2}, "bells": {"verb": 0.4}}
    return song, finalize(song, levels, sends, {"pad": 0.4, "bass": 0.2, "ep": 0.25}, target=MUSIC_LUFS - 1.0)


def track_arena_b():
    """Dark, stealthy hunter groove, E minor (harmonic), 120 bpm."""
    song = Song("arena_loop_b", 120, 24, "E minor")
    CH = {"Em": (40, (55, 59, 64)), "C": (36, (55, 60, 64)), "B": (35, (54, 59, 63)), "Am": (33, (57, 60, 64))}
    prog = ["Em", "Em", "C", "B"] * 4 + ["Am", "Am", "C", "B", "Am", "C", "B", "B"]
    for bar in range(24):
        sec = bar // 8
        root, chord = CH[prog[bar]]
        song.hit("kick", dr_kick(1.05, 0.28), bar, (0, 6, 10) if bar % 2 == 0 else (0, 6, 10, 11))
        song.hit("snare", dr_snare(1.1, 0.16), bar, (4, 12))
        song.hit("snare", dr_snare(1.1, 0.16), bar, (7, 15), g=0.25)
        song.hit("hats", dr_hat(), bar, list(range(16)), vel=(0.6, 0.25, 0.4, 0.25), swing=0.1)
        if sec >= 1:
            song.hit("ohats", dr_hat(True), bar, (14,))
        if bar % 8 == 0:
            song.hit("crash", dr_crash(), bar, (0,))
            song.add("fx", song.pos(bar), fx_impact(), 0.8)
        last = 1 if prog[bar] == "Em" and bar % 2 == 1 else 12
        pat = [(0, 3, 0), (3, 3, 0), (6, 2, 0), (8, 2, 0), (10, 3, 12), (13, 3, last)]
        song.bass("bass", bar, root, pat, sy_bass, kind="reese", cut=420.0, env_amt=2.2, q=1.6, sub=0.7, drive_amt=1.8)
        cut = 900.0 + 2600.0 * ((bar % 8) / 7.0)
        song.arp("arp", bar, chord, (0, 1, 2), sy_pluck, octave=12, vel=(1.0, 0.6, 0.75),
                 bright=round(cut), decay=0.12, shape="square")
        if sec >= 1 and bar % 2 == 0:
            _pad(song, bar, chord, 2, cut=1100.0, attack=0.5, release=0.8)
    for bar in (7, 15):
        _fill(song, bar, "toms")
    _fill(song, 23, "roll")
    song.add("fx", song.pos(22), fx_riser(song.dur(32)))
    lead_b = melody("E5:6 F#5:2 G5:4 B4:4 | E5:8 r:8 | G5:6 E5:2 C5:4 E5:4 | D#5:8 F#5:4 B4:4 | "
                    "B5:6 A5:2 G5:4 F#5:4 | E5:8 G5:4 F#5:4 | E5:6 D5:2 C5:4 G4:4 | B4:4 D#5:4 F#5:8")
    lead_c = melody("C5:8 E5:8 | A5:12 G5:4 | G5:8 E5:8 | F#5:8 D#5:8 | E5:8 A5:8 | G5:16 | F#5:16 | D#5:8 B4:8")
    song.notes("lead", 8, lead_b, sy_lead, shape="saw", cut=2400.0, vib=0.01, layer2=0.6)
    song.notes("lead", 16, lead_c, sy_lead, shape="saw", cut=2000.0, vib=0.012, attack=0.08, layer2=0.6)
    levels = {"kick": -11.5, "snare": -16.0, "hats": -20.0, "ohats": -23.0, "crash": -25.0, "toms": -15.0,
              "bass": -11.0, "arp": -18.0, "pad": -20.0, "lead": -14.5, "fx": -21.0}
    sends = {"snare": {"verb": 0.35}, "lead": {"echo:3": 0.4, "verb": 0.3}, "arp": {"echo:4": 0.3},
             "pad": {"verb": 0.25}, "toms": {"verb": 0.3}}
    return song, finalize(song, levels, sends, {"bass": 0.3, "pad": 0.5})


def _diatonic(m, shift, scale_pcs):
    """Moves a midi note by `shift` scale degrees within scale_pcs."""
    pcs = sorted(scale_pcs)
    octv, pc = divmod(m, 12)
    i = pcs.index(pc) if pc in pcs else min(range(len(pcs)), key=lambda k: abs(pcs[k] - pc))
    j = i + shift
    return (octv + j // len(pcs)) * 12 + pcs[j % len(pcs)]


def track_arena_c():
    """Bright, heroic arcade chip-synth, F major, 136 bpm."""
    song = Song("arena_loop_c", 136, 32, "F major")
    CH = {"F": (41, (57, 60, 65)), "C": (36, (55, 60, 64)), "Dm": (38, (57, 62, 65)), "Bb": (46, (58, 62, 65)),
          "Gm": (43, (55, 58, 62))}  # chip-style bass: an octave up (C2/D2 stay)
    a_prog = ["F", "C", "Dm", "Bb", "F", "C", "Bb", "C"]
    prog = a_prog * 2 + ["Dm", "Bb", "F", "C", "Dm", "Bb", "Gm", "C"] + a_prog
    gallop = [(0, 2, 0), (2, 1, 0), (3, 1, 0), (4, 2, 12), (6, 1, 0), (7, 1, 0),
              (8, 2, 0), (10, 1, 0), (11, 1, 0), (12, 2, 12), (14, 1, 0), (15, 1, 0)]
    for bar in range(32):
        sec = bar // 8
        root, chord = CH[prog[bar]]
        song.hit("kick", dr_kick(1.0, 0.26), bar, (0, 4, 8, 12))
        song.hit("snare", dr_snare(1.05, 0.15), bar, (4, 12))
        song.hit("clap", dr_clap(), bar, (4, 12))
        song.hit("hats", dr_hat(), bar, list(range(0, 16, 2)) if sec in (0, 2) else list(range(16)),
                 vel=(1.0, 0.45) if sec in (0, 2) else (0.45, 0.3, 1.0, 0.3))
        if sec in (1, 3):
            song.hit("ohats", dr_hat(True), bar, (2, 6, 10, 14))
        if bar % 8 == 0:
            song.hit("crash", dr_crash(), bar, (0,))
        song.bass("bass", bar, root, gallop, sy_bass, kind="square", cut=900.0, env_amt=2.5, sub=0.3)
        if sec != 2:
            song.hit("stab", sy_stab(tuple(hz(m) for m in chord), song.dur(1.6)), bar, (2, 6, 10, 14), vel=(1.0, 0.8))
        else:
            _pad(song, bar, chord, cut=2400.0)
            song.arp("chiparp", bar, chord, (0, 1, 2, 3), sy_chip, rate=0.5, octave=12, gate=0.9)
    for bar in (7, 15):
        _fill(song, bar)
    _fill(song, 23, "toms")
    _fill(song, 31, "roll")
    song.add("fx", song.pos(30), fx_riser(song.dur(32)))
    hook_a = melody("F5:4 A5:4 C6:6 A5:2 | G5:4 E5:4 C5:6 E5:2 | F5:4 A5:4 D6:6 C6:2 | Bb5:4 A5:2 G5:2 F5:4 G5:4")
    hook_b = melody("A5:2 C6:2 F6:4 E6:2 C6:2 A5:4 | G5:2 C6:2 E6:4 D6:2 C6:2 G5:4 | D6:4 C6:4 Bb5:4 D6:4 | C6:8 E6:4 G6:4")
    counter = melody("D6:6 C6:2 A5:8 | Bb5:6 C6:2 D6:8 | C6:6 A5:2 F5:8 | G5:6 A5:2 E5:8 | "
                     "F5:6 E5:2 D5:8 | D5:4 F5:4 Bb5:8 | G5:6 A5:2 Bb5:8 | C6:4 Bb5:4 A5:4 G5:4")
    fmaj = (5, 7, 9, 10, 0, 2, 4)
    for bar0, mel in ((8, hook_a), (12, hook_b), (24, hook_a), (28, hook_b)):
        song.notes("lead", bar0, mel, sy_chip, duty=0.25)
        song.notes("lead2", bar0, mel, sy_lead, shape="saw", cut=3000.0, layer2=0.0)
        if bar0 >= 24:
            harm = [(st, ln, _diatonic(m, -2, fmaj)) for st, ln, m in mel]
            song.notes("harm", bar0, harm, sy_chip, duty=0.125)
    song.notes("lead2", 16, counter, sy_lead, shape="saw", cut=2600.0, vib=0.008)
    levels = {"kick": -12.5, "snare": -16.0, "clap": -17.5, "hats": -20.0, "ohats": -22.0, "crash": -23.5, "toms": -16.0,
              "bass": -14.0, "stab": -16.0, "pad": -18.5, "chiparp": -18.5, "lead": -13.0, "lead2": -16.0,
              "harm": -19.0, "fx": -22.0}
    sends = {"snare": {"verb": 0.25}, "clap": {"verb": 0.25}, "lead": {"echo:3": 0.25, "verb": 0.15},
             "lead2": {"echo:3": 0.25, "verb": 0.2}, "harm": {"echo:3": 0.25}, "chiparp": {"echo:2": 0.2},
             "stab": {"verb": 0.12}, "toms": {"verb": 0.2}}
    return song, finalize(song, levels, sends, {"bass": 0.3, "stab": 0.45, "pad": 0.55})


def track_final():
    """Final minute: the arena theme's key, faster, rolling bass and a siren lead."""
    song = Song("final_loop", 140, 32, "A minor")
    CH = {"Am": (33, (57, 60, 64)), "F": (29, (57, 60, 65)), "G": (31, (55, 59, 62)), "E": (28, (56, 59, 64))}
    a_prog = ["Am", "Am", "F", "G", "Am", "Am", "F", "E"]
    prog = a_prog * 2 + ["F", "G", "Am", "Am", "F", "G", "E", "E"] + a_prog
    rolling = [(st, 1, 12 if st % 4 == 2 else 0) for st in range(16)]
    eighths = [(st, 2, 0) for st in range(0, 16, 2)]
    for bar in range(32):
        sec = bar // 8
        root, chord = CH[prog[bar]]
        song.hit("kick", dr_kick(1.05, 0.25), bar, (0, 4, 8, 12, 14) if bar % 4 == 3 else (0, 4, 8, 12))
        if sec != 2 or bar < 20:
            song.hit("snare", dr_snare(1.1, 0.15), bar, (4, 12))
            song.hit("clap", dr_clap(), bar, (4, 12))
        song.hit("hats", dr_hat(), bar, list(range(16)), vel=(0.45, 0.3, 1.0, 0.3))
        if sec != 2:
            song.hit("ohats", dr_hat(True), bar, (2, 6, 10, 14))
        if bar % 8 == 0:
            song.hit("crash", dr_crash(), bar, (0,))
            song.add("fx", song.pos(bar), fx_impact(), 1.0)
        song.bass("bass", bar, root, eighths if sec == 2 else rolling, sy_bass, cut=650.0, env_amt=3.5, q=1.4,
                  decay=0.06, drive_amt=1.6)
        _pad(song, bar, chord, cut=2200.0)
        if sec in (1, 3):
            song.arp("arp", bar, chord, (0, 2, 1, 3, 2, 4, 3, 1), sy_pluck, vel=(1.0, 0.7), bright=4200.0, decay=0.1)
        if sec == 2:
            song.hit("stab", sy_stab(tuple(hz(m) for m in chord), song.dur(1.5)), bar, list(range(0, 16, 2)),
                     vel=(1.0, 0.7))
    # Build-up in bars 20-23: snare 8ths -> 16ths -> 32nds under a riser.
    for bar, rate in ((20, 4), (21, 2), (22, 1), (23, 0.5)):
        steps = [k * rate for k in range(int(16 / rate))]
        song.hit("snare", dr_snare(1.1, 0.12), bar, steps,
                 vel=[0.3 + 0.7 * ((bar - 20) * 16 + s) / 64.0 for s in steps])
    song.add("fx", song.pos(20), fx_riser(song.dur(64)))
    for bar in (7, 15):
        _fill(song, bar)
    _fill(song, 31, "roll")
    siren = melody("A5:2 A5:2 C6:2 A5:2 E6:4 D6:2 C6:2 | B5:2 C6:2 D6:2 C6:2 B5:4 A5:4 | "
                   "F5:2 A5:2 C6:4 D6:4 C6:4 | D6:4 B5:4 G5:4 B5:4 | "
                   "A5:2 A5:2 C6:2 A5:2 E6:4 D6:2 C6:2 | B5:2 C6:2 D6:2 C6:2 B5:4 A5:4 | "
                   "F5:2 A5:2 C6:4 D6:4 F6:4 | E6:4 G#5:4 B5:4 E6:4")
    long_c = melody("C6:16 | D6:16 | E6:16 | E6:16 | F6:16 | D6:16 | G#5:16 | B5:16")
    for bar0 in (0, 8, 24):
        song.notes("lead", bar0, siren, sy_lead, shape="saw", cut=3800.0, layer2=0.5)
    for bar0 in (8, 24):
        song.notes("lead2", bar0, siren, sy_lead, transpose=-12, shape="square", cut=2500.0, layer2=0.0)
    song.notes("lead", 16, long_c, sy_lead, shape="saw", cut=2600.0, vib=0.012, attack=0.1)
    levels = {"kick": -11.0, "snare": -15.5, "clap": -17.5, "hats": -20.0, "ohats": -22.0, "crash": -23.0,
              "bass": -11.0, "pad": -19.5, "arp": -18.0, "stab": -17.0, "lead": -13.5, "lead2": -18.5, "fx": -19.0}
    sends = {"snare": {"verb": 0.2}, "clap": {"verb": 0.25}, "lead": {"echo:3": 0.25, "verb": 0.15},
             "lead2": {"echo:3": 0.2}, "arp": {"echo:3": 0.3}, "stab": {"verb": 0.1}}
    return song, finalize(song, levels, sends, {"bass": 0.35, "pad": 0.6, "arp": 0.35, "stab": 0.4},
                          target=MUSIC_LUFS + 0.5)


TRACKS = {
    "menu_loop": track_menu,
    "arena_loop": track_arena,
    "arena_loop_b": track_arena_b,
    "arena_loop_c": track_arena_c,
    "final_loop": track_final,
}


def render_track(name):
    """Renders one music track at MUSIC_RATE (runs in a worker process)."""
    global RATE
    saved = RATE
    RATE = MUSIC_RATE
    try:
        song, samples = TRACKS[name]()
        return name, samples, {"bpm": song.bpm, "bars": song.bars, "key": song.key}
    finally:
        RATE = saved
        _ICACHE.clear()


# --- Sound effects ---------------------------------------------------------

def gunshot(seconds, crack_cut, body_hz, tail_pow, seed, body_gain=0.8, drive=2.5):
    crack = noise_burst(seconds, crack_cut, crack_cut * 0.15, tail_pow, seed)
    thump = tone(seconds * 0.6, body_hz, body_hz * 0.45, 3.0)
    click = noise_burst(0.012, 9000, 6000, 1.0, seed + 1)
    return saturate(mix(crack, thump, click, gains=[1.0, body_gain, 0.6]), drive)


def sfx():
    out = os.path.join(ROOT, "sfx")
    os.makedirs(out, exist_ok=True)
    s = {}
    # v2 audio pass: layered shots + weapon / power-up / mode / emote / UI sets.
    for section in (weapon_sfx, powerup_sfx, mode_sfx, fun_sfx):
        s.update(section())
    write_wav(os.path.join(out, "rocket_fly.wav"), rocket_fly_loop(), RATE, loop=True)
    s["empty"] = mix(noise_burst(0.03, 8000, 5000, 2.0, 15), tone(0.03, 2400, 2000, 2.0), gains=[0.6, 0.3])
    s["hit_flesh"] = saturate(mix(noise_burst(0.16, 1400, 300, 2.0, 16), tone(0.12, 160, 70, 2.0), gains=[1.0, 0.9]), 2.0)
    s["hitmarker"] = mix(tone(0.05, 2100, 2100, 2.5), tone(0.05, 3150, 3150, 3.0), gains=[0.7, 0.3])
    s["kill_confirm"] = mix(tone(0.12, 1320, 1320, 1.5), delay(tone(0.22, 1760, 1760, 1.6), 0.07), gains=[0.6, 0.6])
    s["hit_wall"] = mix(noise_burst(0.07, 7000, 2500, 2.0, 17), tone(0.04, 900, 600, 2.0), gains=[0.8, 0.3])
    rumble = noise_burst(1.6, 900, 60, 1.6, 18, attack=0.004)
    boom = tone(0.9, 70, 32, 2.0)
    crackle = noise_burst(0.25, 9000, 2000, 2.5, 19)
    s["explosion"] = saturate(mix(rumble, boom, crackle, gains=[1.0, 1.1, 0.5]), 2.2)
    bursts = [delay(noise_burst(0.09, 3500, 900, 2.0, 20 + k), k * 0.045) for k in range(5)]
    s["crate_break"] = saturate(mix(*bursts, tone(0.2, 220, 110, 2.0), gains=[0.6] * 5 + [0.5]), 1.6)
    s["grenade_bounce"] = mix(tone(0.09, 1900, 1700, 3.0, "triangle"), noise_burst(0.02, 6000, 3000, 2.0, 30), gains=[0.6, 0.4])
    s["throw"] = noise_burst(0.28, 600, 3200, 1.2, 31, attack=0.05)
    s["dash"] = mix(noise_burst(0.32, 900, 4200, 1.3, 32, attack=0.03), tone(0.25, 320, 160, 1.5), gains=[1.0, 0.25])
    s["pickup"] = mix(*(delay(tone(0.14, f, f, 1.8, "triangle"), k * 0.055) for k, f in enumerate((660, 880, 1320))))
    s["pickup_weapon"] = mix(noise_burst(0.06, 7000, 3000, 2.0, 33), tone(0.08, 300, 240, 2.0),
                             delay(tone(0.25, 880, 880, 1.5, "square"), 0.05), gains=[0.7, 0.5, 0.18])
    s["step"] = noise_burst(0.07, 500, 150, 2.5, 34)
    # Reload: magazine out (click + slide), then a softer seat later.
    s["reload"] = mix(noise_burst(0.04, 6000, 3000, 2.0, 37), tone(0.05, 900, 700, 2.0, "triangle"),
                      delay(noise_burst(0.12, 2500, 900, 1.5, 38), 0.06), gains=[0.7, 0.4, 0.35])
    # Reload done: magazine seated + bolt/slide rack.
    s["reload_done"] = mix(noise_burst(0.035, 7000, 4000, 2.0, 39), tone(0.04, 1400, 1100, 2.0, "triangle"),
                           delay(noise_burst(0.05, 8000, 5000, 2.0, 43), 0.09), delay(tone(0.05, 1900, 1600, 2.0), 0.09),
                           gains=[0.8, 0.4, 0.9, 0.35])
    s["death"] = mix(tone(0.7, 420, 90, 1.2, "saw"), noise_burst(0.5, 1200, 200, 2.0, 35), gains=[0.35, 0.6])
    s["respawn"] = mix(*(delay(tone(0.35, f, f * 1.01, 1.4, "sine"), k * 0.06) for k, f in enumerate((392, 523, 659, 784))))
    s["ui_click"] = mix(tone(0.04, 1500, 1100, 2.0, "triangle"), noise_burst(0.01, 8000, 6000, 1.0, 36), gains=[0.6, 0.3])
    s["ui_hover"] = tone(0.03, 1000, 1000, 2.0, "triangle")
    s["match_start"] = mix(tone(1.1, 220, 220, 0.6, "saw"), tone(1.1, 330, 330, 0.6, "saw"), tone(1.1, 440, 440, 0.6, "square"),
                           gains=[0.4, 0.3, 0.12])
    s["match_end"] = mix(*(delay(tone(1.2, f, f, 1.0, "triangle"), k * 0.12) for k, f in enumerate((523, 659, 784, 1047))))
    s["denied"] = mix(tone(0.15, 220, 200, 1.0, "square"), delay(tone(0.15, 180, 160, 1.0, "square"), 0.1), gains=[0.3, 0.3])
    for name, samples in s.items():
        write(os.path.join(out, name + ".wav"), samples)
    print(len(s), "sound effects written")


# --- Game feel (juice) sounds ----------------------------------------------
# Feedback for scripts/game/juice.gd, the HUD callouts and the grenade fuse.

def juice_sfx():
    out = os.path.join(ROOT, "sfx")
    os.makedirs(out, exist_ok=True)
    s = {}
    # Non-diegetic hit pip (the game raises its pitch a semitone per hit).
    s["hit_pip"] = mix(tone(0.05, 1568, 1568, 2.4, "triangle"), tone(0.035, 3136, 3136, 3.0), gains=[0.8, 0.25])
    # Brass casing landing: short inharmonic metal partials.
    s["casing_tink"] = mix(tone(0.11, 4180, 4120, 3.2), tone(0.08, 6270, 6200, 3.6), tone(0.05, 9100, 9000, 4.0),
                           noise_burst(0.008, 9000, 7000, 1.0, 60), gains=[0.5, 0.3, 0.15, 0.25])
    # Heartbeat: lub-dub of low thumps.
    def thump(seed, f0, gain):
        return [v * gain for v in mix(tone(0.16, f0, f0 * 0.6, 2.2), noise_burst(0.07, 300, 80, 2.0, seed), gains=[1.0, 0.4])]
    s["heartbeat"] = saturate(mix(thump(61, 72, 1.0), delay(thump(62, 64, 0.75), 0.17)), 1.6)
    # Callout stingers: a bright stab for big callouts, a blip pair for small.
    stab = mix(*(tone(0.6, f, f * 1.003, 1.6, "saw") for f in (392.0, 493.9, 587.3, 784.0)), gains=[0.3, 0.25, 0.25, 0.2])
    sweep = noise_burst(0.18, 1500, 9000, 0.6, 63, attack=0.12)
    s["stinger_big"] = saturate(mix(sweep, delay(stab, 0.12), delay(tone(0.5, 98, 92, 1.8), 0.12), gains=[0.35, 1.0, 0.6]), 1.8)
    s["stinger_small"] = mix(tone(0.12, 880, 880, 1.6, "square"), delay(tone(0.2, 1318.5, 1318.5, 1.8, "square"), 0.07),
                             gains=[0.22, 0.22])
    # Spawn-in: a rising whoosh into a soft shimmer.
    s["spawn_whoosh"] = mix(noise_burst(0.32, 400, 5000, 0.5, 64, attack=0.22), tone(0.4, 260, 820, 1.2, "triangle"),
                            delay(tone(0.3, 1568, 1580, 2.0), 0.2), gains=[0.6, 0.3, 0.2])
    # Grenade fuse beep.
    s["grenade_beep"] = mix(tone(0.05, 1760, 1760, 1.2, "square"), tone(0.05, 3520, 3520, 2.0), gains=[0.25, 0.15])
    # Kill burst pop (the confetti), layered under kill_confirm.
    s["kill_pop"] = saturate(mix(noise_burst(0.12, 6000, 900, 2.2, 65), tone(0.14, 240, 90, 2.5)), 2.0)
    # Match-end slow motion: a deep hit with a falling tail.
    s["slowmo"] = saturate(mix(tone(1.4, 110, 38, 1.4), noise_burst(1.2, 1200, 80, 1.8, 66, attack=0.003),
                               tone(1.0, 660, 220, 1.6, "triangle"), gains=[1.0, 0.6, 0.15]), 1.8)
    for name, samples in s.items():
        write(os.path.join(out, name + ".wav"), samples)
    print(len(s), "game feel sounds written")


# --- Music -----------------------------------------------------------------

def music():
    """Renders every v2 track (in parallel when possible) as looping WAVs."""
    out = os.path.join(ROOT, "music")
    os.makedirs(out, exist_ok=True)
    names = list(TRACKS)
    try:
        import multiprocessing
        with multiprocessing.Pool(min(len(names), os.cpu_count() or 1)) as pool:
            results = pool.map(render_track, names)
    except (ImportError, OSError):
        results = [render_track(name) for name in names]
    for name, samples, info in results:
        write_wav(os.path.join(out, name + ".wav"), samples, MUSIC_RATE, loop=True)
        print("music %-13s %5.1f s  %d bpm  %d bars  %s" % (
            name, len(samples) / MUSIC_RATE, info["bpm"], info["bars"], info["key"]))


if __name__ == "__main__":
    sfx()
    juice_sfx()
    music()
