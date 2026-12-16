#!/usr/bin/env python3
"""Level / spectrum / loop check for the generated audio (pure stdlib).

    python3 tools/check_audio.py                 # every file in assets/sfx + assets/music
    python3 tools/check_audio.py shot_ explosion # only names containing these
    python3 tools/check_audio.py --detail sniper_charge   # + envelope and pitch track

Columns: length, sample peak (dBFS), RMS (dBFS), L200 = max K-weighted loudness
over 200 ms (LUFS, the metric the generator matches), M400 = max momentary
loudness (BS.1770, 400 ms), I = integrated loudness (music), DC offset, low =
share of energy below 150 Hz, centroid (Hz), end = last sample (click risk).
Fails when a sample peak is over -0.5 dBFS; warns on DC, hot ends, loop seams.
"""
import cmath
import glob
import math
import os
import struct
import sys
import wave

sys.dont_write_bytecode = True  # no tools/__pycache__ from importing the generator
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")
PEAK_LIMIT_DB = -0.5
SHOTS = ["shot_pistol", "shot_smg", "shot_burst", "shot_shotgun", "shot_rifle"]


def read(path):
    w = wave.open(path, "rb")
    ch, width, rate, frames = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
    raw = w.readframes(frames)
    w.close()
    vals = struct.unpack("<%dh" % (frames * ch), raw)
    x = [v / 32768.0 for v in vals[::ch]]
    loop = None
    with open(path, "rb") as f:
        data = f.read()
    i = data.find(b"smpl")
    if i >= 0:
        typ, start, end = struct.unpack("<3I", data[i + 8 + 40:i + 8 + 52])
        loop = (typ, start, end)
    return x, rate, loop


def fft(a):
    n = len(a)
    j = 0
    a = list(a)
    for i in range(1, n):
        bit = n >> 1
        while j & bit:
            j ^= bit
            bit >>= 1
        j |= bit
        if i < j:
            a[i], a[j] = a[j], a[i]
    size = 2
    while size <= n:
        w = cmath.exp(-2j * math.pi / size)
        half = size // 2
        for s in range(0, n, size):
            wk = 1.0
            for k in range(half):
                u = a[s + k]
                v = a[s + k + half] * wk
                a[s + k] = u + v
                a[s + k + half] = u - v
                wk *= w
        size *= 2
    return a


def spectrum(x, rate, win=4096, max_windows=24):
    """Welch average power spectrum -> (freqs, power)."""
    if len(x) < win:
        x = x + [0.0] * (win - len(x))
    hann = [0.5 - 0.5 * math.cos(2 * math.pi * i / (win - 1)) for i in range(win)]
    starts = list(range(0, len(x) - win + 1, win // 2))
    if len(starts) > max_windows:
        step = len(starts) / max_windows
        starts = [starts[int(k * step)] for k in range(max_windows)]
    acc = [0.0] * (win // 2)
    for s in starts:
        X = fft([x[s + i] * hann[i] for i in range(win)])
        for k in range(win // 2):
            acc[k] += abs(X[k]) ** 2
    return [k * rate / win for k in range(win // 2)], acc


def bands(x, rate):
    f, p = spectrum(x, rate)
    tot = sum(p) or 1e-12
    low = sum(pp for ff, pp in zip(f, p) if ff < 150) / tot
    cen = sum(ff * pp for ff, pp in zip(f, p)) / tot
    return low, cen


def pitch_track(x, rate, win=2048, hop=1024):
    out = []
    for s in range(0, max(1, len(x) - win), hop):
        seg = x[s:s + win]
        if len(seg) < win:
            break
        X = fft([v * (0.5 - 0.5 * math.cos(2 * math.pi * i / (win - 1))) for i, v in enumerate(seg)])
        mags = [abs(c) for c in X[1:win // 2]]
        k = max(range(len(mags)), key=mags.__getitem__) + 1
        out.append(round(k * rate / win))
    return out


def envelope(x, rate, step=0.02):
    h = max(1, int(step * rate))
    return [round(ga.lin2db(max(abs(v) for v in x[i:i + h])), 1) for i in range(0, len(x), h)]


def analyse(path, detail=False):
    x, rate, loop = read(path)
    name = os.path.basename(path)[:-4]
    music = os.path.basename(os.path.dirname(path)) == "music"
    pk = max(abs(v) for v in x)
    rms = math.sqrt(sum(v * v for v in x) / len(x))
    dc = sum(x) / len(x)
    r = {
        "name": name, "music": music, "len": len(x) / rate, "rate": rate, "peak": ga.lin2db(pk),
        "rms": ga.lin2db(rms), "dc": dc, "end": abs(x[-1]), "start": abs(x[0]), "loop": loop,
        "l200": ga.loud_max(x, 0.2, rate), "m400": ga.loud_max(x, 0.4, rate),
    }
    if music or loop:
        r["int"] = ga.loud_integrated(x, rate)
        diffs = sorted(abs(x[i + 1] - x[i]) for i in range(len(x) - 1))
        r["seam"] = abs(x[0] - x[-1])
        r["d99"] = diffs[int(len(diffs) * 0.999)]
        r["dmed"] = diffs[len(diffs) // 2]
    r["low"], r["cen"] = bands(x, rate)
    if detail:
        r["env"] = envelope(x, rate)
        r["pitch"] = pitch_track(x, rate)
    return r


def main(argv):
    detail = "--detail" in argv
    filters = [a for a in argv if not a.startswith("--")]
    files = sorted(glob.glob(os.path.join(ROOT, "sfx", "*.wav"))) + sorted(glob.glob(os.path.join(ROOT, "music", "*.wav")))
    if filters:
        files = [f for f in files if any(k in os.path.basename(f) for k in filters)]
    fails, warns = [], []
    rows = []
    print("%-20s %6s %6s %7s %7s %7s %7s %7s %8s %5s %6s %6s" % (
        "name", "rate", "len s", "peak", "rms", "L200", "M400", "I", "DC", "low%", "cent", "end"))
    for f in files:
        r = analyse(f, detail)
        rows.append(r)
        print("%-20s %6d %6.2f %7.2f %7.2f %7.2f %7.2f %7s %8.5f %5.1f %6.0f %6.4f%s" % (
            r["name"], r["rate"], r["len"], r["peak"], r["rms"], r["l200"], r["m400"],
            "%.2f" % r["int"] if "int" in r else "-", r["dc"], r["low"] * 100, r["cen"], r["end"],
            "  loop" if r["loop"] else ""))
        if detail:
            print("    env(20ms dB):", r["env"])
            print("    pitch(Hz):", r["pitch"])
        if r["peak"] > PEAK_LIMIT_DB:
            fails.append("%s peak %.2f dBFS > %.1f" % (r["name"], r["peak"], PEAK_LIMIT_DB))
        if abs(r["dc"]) > 0.002:
            warns.append("%s DC offset %.4f" % (r["name"], r["dc"]))
        if not r["loop"] and r["end"] > 0.01:
            warns.append("%s ends at %.3f (click risk)" % (r["name"], r["end"]))
        if "seam" in r:
            if r["seam"] > max(4 * r["d99"], 0.002):
                warns.append("%s loop seam jump %.4f vs p99.9 step %.4f" % (r["name"], r["seam"], r["d99"]))
            if r["loop"] is None:
                warns.append("%s has no smpl loop chunk" % r["name"])
    shots = [r for r in rows if r["name"] in SHOTS]
    if len(shots) > 1:
        ls = [r["l200"] for r in shots]
        print("\nshots L200 spread: %.2f LU (min %.2f, max %.2f)" % (max(ls) - min(ls), min(ls), max(ls)))
    musics = [r for r in rows if r["music"]]
    if musics:
        print("music integrated: " + ", ".join("%s %.2f LUFS" % (r["name"], r["int"]) for r in musics))
        for r in musics:
            print("  %-14s seam |x[0]-x[-1]| = %.5f, median step %.5f, p99.9 step %.5f, loop %s" % (
                r["name"], r["seam"], r["dmed"], r["d99"], r["loop"]))
    total = sum(os.path.getsize(f) for f in files)
    print("\n%d files, %.2f MB" % (len(files), total / 1e6))
    for w in warns:
        print("WARN", w)
    for e in fails:
        print("FAIL", e)
    print("OK" if not fails else "FAILED")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
