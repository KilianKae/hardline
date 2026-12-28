#!/usr/bin/env python3
"""Synthesizes Frontline's (tactical card game) sound effects (44.1 kHz) and
two music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV.

Run from project root:  python3 tools/gen_frontline_audio.py [--music]
(--music renders only the two music loops)
Pure standard library; reuses tools/gen_audio.py DSP primitives.
"""
import math
import os
import random
import sys
from concurrent.futures import ProcessPoolExecutor

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    MUSIC_RATE, TAU, n, db2lin, hz, midi, zeros, fit, mul, place, layer, curve, env_ad,
    osc, filt, reverb, master_to, write_wav, nz, thump, bell, brass, enorm,
    fade_tail,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

LOUD = {
    "front_tick": -19.0,
    "front_play": -7.0,
    "front_strike": -5.0,
    "front_shield": -7.0,
    "front_buff": -8.0,
    "front_hex": -6.0,
    "front_pass": -10.0,
    "front_destroy": -4.0,
    "front_round_win": -4.0,
    "front_match_win": -3.0,
}


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def make_sfx():
    s = {}
    L = 0.05
    s["front_tick"] = fade_tail(mix_shares(
        (nz(L, 301, "bp", 3400.0, 2.5, tau=0.008), 0.6),
        (mul(osc(1800.0, L, "triangle"), env_ad(L, 0.001, 0.01)), 0.4)), 0.01)

    L = 0.18
    s["front_play"] = fade_tail(mix_shares(
        (thump(L, 210.0, 95.0, 0.005, 0.045), 0.45),
        (nz(L, 311, "bp", 2200.0, 1.4, tau=0.025), 0.35),
        (mul(osc(660.0, L, "triangle"), env_ad(L, 0.004, 0.05)), 0.2)), 0.03)

    L = 0.28
    s["front_strike"] = fade_tail(mix_shares(
        (thump(L, 280.0, 70.0, 0.003, 0.06), 0.45),
        (nz(L, 321, "bp", 1500.0, 1.0, tau=0.05), 0.40),
        (mul(osc(curve(L, [(0.0, 1200.0), (L, 260.0)]), L, "saw"), env_ad(L, 0.002, 0.06)), 0.15)), 0.04)

    L = 0.32
    sh = zeros(L)
    place(sh, bell(880.0, 0.25, 0.08, 0.5), 0.0, 0.8)
    place(sh, bell(1320.0, 0.22, 0.09, 0.5), 0.04, 0.9)
    s["front_shield"] = fade_tail(fit(reverb(sh, 0.25, 0.35, 0.12, 0.2), L), 0.05)

    L = 0.30
    bf = zeros(L)
    place(bf, mul(osc(523.25, 0.18, "triangle"), env_ad(0.18, 0.005, 0.06)), 0.0, 0.7)
    place(bf, mul(osc(659.25, 0.18, "triangle"), env_ad(0.18, 0.005, 0.07)), 0.05, 0.8)
    place(bf, mul(osc(783.99, 0.20, "triangle"), env_ad(0.20, 0.005, 0.08)), 0.10, 0.9)
    s["front_buff"] = fade_tail(bf, 0.05)

    L = 0.36
    s["front_hex"] = fade_tail(mix_shares(
        (mul(osc(curve(L, [(0.0, 420.0), (L, 140.0)]), L, "saw"), env_ad(L, 0.01, 0.12)), 0.5),
        (nz(L, 331, "bp", 1100.0, 2.0, tau=0.09), 0.5)), 0.06)

    L = 0.16
    s["front_pass"] = fade_tail(mix_shares(
        (thump(L, 320.0, 180.0, 0.004, 0.03), 0.55),
        (nz(L, 341, "lp", 1600.0, tau=0.02), 0.45)), 0.03)

    L = 0.40
    s["front_destroy"] = fade_tail(mix_shares(
        (thump(L, 140.0, 38.0, 0.004, 0.11), 0.50),
        (nz(L, 351, "lp", 1400.0, tau=0.11), 0.50)), 0.06)

    L = 0.65
    rw = zeros(L)
    for i, f in enumerate([440.0, 554.37, 659.25]):
        place(rw, brass([f], 0.38, 0.02), i * 0.09, 0.85)
    s["front_round_win"] = fade_tail(fit(reverb(rw, 0.35, 0.4, 0.15, 0.25), L), 0.08)

    L = 0.95
    mw = zeros(L)
    for i, f in enumerate([440.0, 554.37, 659.25, 880.0]):
        place(mw, brass([f], 0.45, 0.02), i * 0.11, 0.9)
    s["front_match_win"] = fade_tail(fit(reverb(mw, 0.4, 0.45, 0.18, 0.28), L), 0.12)
    return s


# --- Music: medieval ambient ---------------------------------------------------
# D Dorian, slow 3/4. Lute, recorder, vielle, psaltery, a low choir and a frame
# drum in a big stone hall. Each track is one through-composed minute or more;
# note tails and reverb past the end are folded onto the start, so it loops
# without a seam.

LUTE_CHORDS = {  # low to high, open medieval voicings
    "Dm": ["D3", "A3", "D4", "F4", "A4"], "D5": ["D3", "A3", "D4", "E4", "A4"],
    "C": ["C3", "G3", "C4", "E4", "G4"], "F": ["F3", "C4", "F4", "G4", "A4"],
    "G": ["G3", "B3", "D4", "G4", "B4"], "Am": ["A2", "E3", "A3", "C4", "E4"],
    "A5": ["A2", "E3", "A3", "D4", "E4"],
}
CHOIR_CHORDS = {
    "Dm": ["D3", "A3", "F4"], "D5": ["D3", "A3", "D4"], "C": ["C3", "G3", "E4"],
    "F": ["F3", "C4", "F4"], "G": ["G3", "D4", "G4"], "Am": ["A2", "E3", "C4"],
    "A5": ["A2", "E3", "A3"],
}
# Lute bar patterns: (beat, string index, velocity)
LUTE_FULL = [
    [(0, 0, 1.0), (0.5, 1, 0.55), (1, 2, 0.7), (1.5, 3, 0.6), (2, 4, 0.75), (2.5, 2, 0.5)],
    [(0, 0, 1.0), (1, 2, 0.6), (1.5, 3, 0.65), (2, 1, 0.55), (2.5, 3, 0.5)],
    [(0, 0, 0.95), (0.06, 2, 0.6), (0.12, 4, 0.7), (1.5, 1, 0.5), (2, 3, 0.65)],
    [(0, 0, 1.0), (0.5, 2, 0.55), (1, 4, 0.75), (1.5, 3, 0.55), (2, 2, 0.6)],
]
LUTE_SPARSE = [
    [(0, 0, 0.9), (1, 2, 0.5), (2, 3, 0.55)],
    [(0, 0, 0.85), (0.08, 1, 0.5), (0.16, 3, 0.6)],
    [(0, 0, 0.9), (1.5, 4, 0.5), (2, 2, 0.45)],
]


def pluck(f, seconds, t60, seed, bright=2600.0, pos=0.18):
    """Plucked string (Karplus-Strong), tuned with a fractional delay."""
    period = ga.RATE / f - 0.5  # the averaging filter adds half a sample
    size = int(period)
    frac = period - size
    exc = filt(ga.white((size + 1) / ga.RATE + 0.001, seed), "lp", bright)[:size + 1]
    mean = sum(exc) / len(exc)
    exc = [v - mean for v in exc]
    k = max(1, int(size * pos))
    line = [exc[i] - exc[i - k] for i in range(size + 1)]  # pluck position comb
    g = 10.0 ** (-3.0 / (f * t60))
    out = [0.0] * n(seconds)
    m = size + 1
    prev = 0.0
    idx = 0
    for i in range(len(out)):
        # line[idx] is m samples old, the next one m - 1 = size samples old
        nxt = line[idx + 1 if idx + 1 < m else 0]
        d = line[idx] * frac + nxt * (1.0 - frac)
        line[idx] = g * 0.5 * (d + prev)
        prev = d
        out[i] = d
        idx += 1
        if idx >= m:
            idx = 0
    return fade_tail(out, min(0.3, seconds * 0.3))


def lute_note(f, seed):
    """A two-string course: a hair out of tune, struck a moment apart."""
    out = pluck(f, 2.8, 2.6, seed)
    place(out, pluck(f * 1.0018, 2.7, 2.4, seed + 1), 0.007, 0.7)
    return out


def psaltery_note(f, seed):
    return pluck(f, 3.6, 3.8, seed, bright=5200.0, pos=0.11)


def vibrato(f, seconds, depth, rate=4.8, delay=0.35):
    out = []
    for i in range(n(seconds)):
        t = i / ga.RATE
        k = min(1.0, max(0.0, (t - delay) / 0.5))
        out.append(f * (1.0 + depth * k * math.sin(TAU * rate * t)))
    return out


def swell(seconds, attack, release, peak=1.0):
    hold = max(attack + 0.01, seconds - release)
    return curve(seconds, [(0.0, 0.0), (attack, peak), (hold, peak * 0.85), (seconds, 0.0)], "lin")


def recorder_note(f, seconds, seed):
    L = seconds + 0.12
    fr = vibrato(f, L, 0.0035)
    tone = layer((osc(fr, shape="sine"), 1.0),
                 (osc([v * 2.0 for v in fr], shape="sine"), 0.10),
                 (osc([v * 3.0 for v in fr], shape="sine"), 0.13))
    breath = filt(ga.white(L, seed), "bp", f * 2.0, 1.2)
    out = mul(layer((tone, 1.0), (breath, 0.10)), swell(L, 0.07, 0.16))
    return place(out, nz(0.06, seed + 1, "bp", f * 2.5, 1.5, attack=0.004, tau=0.018), 0.0, 0.10)


def vielle_note(f, seconds, attack=0.22, release=0.4, cut=1500.0):
    """Bowed fiddle: two detuned saws through a wooden body."""
    L = seconds + release * 0.6
    x = layer((osc(vibrato(f, L, 0.003, 5.1), shape="saw"), 0.6),
              (osc(f * 1.003, L, "saw", phase=0.37), 0.4))
    x = filt(filt(x, "lp", cut), "peak", 480.0, 1.4, 5.0)
    return mul(x, swell(L, attack, release))


def choir_note(f, seconds, i):
    """Distant 'ooh': detuned voices through two soft formants."""
    L = seconds + 1.6
    x = zeros(L)
    for k, det in enumerate((0.9955, 1.0, 1.0048)):
        fr = vibrato(f * det, L, 0.004, 4.1 + 0.5 * k + 0.17 * i, 0.0)
        place(x, osc(fr, shape="saw", phase=(0.31 * k + 0.17 * i) % 1.0), 0.0, 0.4)
    x = layer((filt(x, "bp", 420.0, 1.6), 1.0), (filt(x, "bp", 850.0, 2.2), 0.45),
              (filt(x, "lp", 300.0), 0.5))
    return mul(filt(x, "lp", 1500.0), swell(L, 1.3, 1.9))


def frame_drum(seed, soft):
    return layer((thump(0.7, 118.0, 82.0, 0.03, 0.17, attack=0.004), 1.0),
                 (nz(0.25, seed, "lp", 700.0 if soft else 1300.0, attack=0.002, tau=0.04), 0.35))


def tower_bell(f):
    """Far-off church bell: inharmonic partials, minor-third tierce."""
    L = 7.0
    out = zeros(L)
    for ratio, amp, tau in ((0.5, 0.5, 2.4), (1.0, 0.8, 1.8), (1.19, 0.5, 1.4),
                            (1.5, 0.25, 1.0), (2.0, 0.5, 0.9), (2.74, 0.15, 0.5)):
        place(out, mul(osc(f * ratio, L, "sine"), env_ad(L, 0.012, tau)), 0.0, amp)
    return fade_tail(out, 1.0)


def phrase(text):
    """'A4:1.5 -:0.5 ...' -> [(beat, note, beats)], '-' is a rest."""
    out, beat = [], 0.0
    for tok in text.replace("|", " ").split():
        name, beats = tok.split(":")
        if name != "-":
            out.append((beat, name, float(beats)))
        beat += float(beats)
    return out, beat


def hall(x):
    return reverb(x, size=0.92, damp=0.5, wet=0.9, tail=6.0, predelay=0.035, dry=0.0)


def render_song(song):
    old_rate = ga.RATE
    ga.RATE = MUSIC_RATE
    try:
        rng = random.Random(song["seed"])
        beat = 60.0 / song["bpm"]
        bar = 3.0 * beat
        chords = song["chords"].split()
        total = n(len(chords) * bar)
        bus = {k: [] for k in song["mix"]}

        def late():  # players are never exactly on the grid
            return rng.uniform(0.0, 0.022)

        last = None
        for b, ch in enumerate(chords):
            t = b * bar
            style = song["lute"][b // 4]
            if style != "-":
                pool = LUTE_FULL if style == "f" else LUTE_SPARSE
                pat = rng.choice([q for q in pool if q is not last])
                last = pat
                for at, string, vel in pat:
                    note = lute_note(hz(midi(LUTE_CHORDS[ch][string])), rng.randrange(1 << 30))
                    place(bus["lute"], note, t + at * beat + late(), vel * rng.uniform(0.85, 1.1))
            if song["choir"][b // 4] == "x":
                for i, name in enumerate(CHOIR_CHORDS[ch]):
                    place(bus["choir"], choir_note(hz(midi(name)), bar, i), t, 1.0 - 0.15 * i)
            if b % 4 == 0 and song["drone"][b // 4] == "x":
                for name, g in (("D3", 1.0), ("A2", 0.7)):
                    place(bus["drone"], vielle_note(hz(midi(name)), 4 * bar, 1.8, 2.4, 620.0), t, g)
            if song.get("drum") and song["drum"][b // 4] == "x":
                hits = [(0, 1.0)] + rng.choice([[(2, 0.4)], [(1.5, 0.35), (2, 0.5)], [], [(2, 0.35), (2.5, 0.3)]])
                for at, vel in hits:
                    place(bus["drum"], frame_drum(rng.randrange(1 << 30), vel < 0.9), t + at * beat + late(), vel)

        for inst, start_bar, text in song["lines"]:
            notes, beats = phrase(text)
            assert beats % 3 == 0, (inst, start_bar, beats)
            for at, name, length in notes:
                f = hz(midi(name))
                t = start_bar * bar + at * beat + late()
                vel = rng.uniform(0.88, 1.0)
                if inst == "recorder":
                    x = recorder_note(f, length * beat, rng.randrange(1 << 30))
                elif inst == "vielle":
                    x = vielle_note(f, length * beat)
                else:
                    x = psaltery_note(f, rng.randrange(1 << 30))
                place(bus[inst], x, t, vel)
        for b in song.get("bells", []):
            place(bus["bell"], tower_bell(hz(midi("D4"))), b * bar)

        dry, send = zeros(0.0), zeros(0.0)
        for name, (level, wet) in song["mix"].items():
            x = bus[name]
            if name == "lute":  # small wooden body
                x = filt(filt(x, "peak", 210.0, 1.2, 4.0), "peak", 430.0, 1.5, 2.5)
            x = filt(x, "hp", 70.0)
            g = db2lin(level - ga.loud_integrated(x))
            place(dry, x, 0.0, g * (1.0 - wet))
            place(send, x, 0.0, g * wet)
        mixed = place(dry, filt(hall(send), "hp", 160.0))

        out = [0.0] * total  # fold everything past the end onto the start
        for i, v in enumerate(mixed):
            out[i % total] += v
        g = db2lin(AMBIENT_LUFS - ga.loud_integrated(out))
        return ga.soft_limit([v * g for v in out], db2lin(ga.MUSIC_CEIL_DB), 0.7)
    finally:
        ga.RATE = old_rate


AMBIENT_LUFS = -18.0  # sits under the card sounds, quieter than the action games

MATCH_SONG = {
    "seed": 1217, "bpm": 72.0,
    "chords": "D5 C Dm Am  F C Am Dm   Dm C Dm Am  F C Am Dm "
              "F C G Dm  F Am G A5   Dm C Dm Am  F C G D5",
    # one letter per 4 bars: f full, s sparse, - rest
    "lute": "sfffs-ff", "choir": "--x-xxx-", "drone": "xx-x-xxx", "drum": "-xxx--x-",
    "lines": [
        ("psaltery", 2, "-:1 A4:1 D5:1 | E5:3"),
        ("psaltery", 6, "E5:1 C5:1 A4:1 | D5:3"),
        ("recorder", 8, "A4:1.5 D5:0.5 E5:1 | E5:2 D5:0.5 C5:0.5 | D5:1.5 E5:0.5 F5:1 | E5:2 -:1 |"
                        "A5:1.5 G5:0.5 F5:1 | G5:1 E5:1 C5:1 | E5:1.5 D5:0.5 C5:1 | D5:2.5 -:0.5"),
        ("vielle", 16, "A4:2 G4:1 | G4:1 E4:2 | D4:1 G4:1 B4:1 | A4:3 |"
                       "C5:2 A4:1 | C5:1 B4:1 A4:1 | B4:1.5 A4:0.5 G4:1 | A4:3"),
        ("psaltery", 20, "-:2 F5:1 | E5:1 -:2 | -:1 D5:1 G5:1 | E5:1 D5:1 A4:1"),
        ("recorder", 24, "D5:0.5 E5:0.5 F5:1 A5:1 | G5:2 E5:1 | F5:1 E5:0.5 D5:0.5 A4:1 | C5:2 -:1 |"
                         "F5:1 G5:0.5 A5:0.5 C6:1 | G5:1.5 F5:0.5 E5:1 | D5:1 B4:1 D5:1 | D5:2.5 -:0.5"),
        ("vielle", 28, "A4:3 | G4:2 E4:1 | G4:3 | A4:3"),
        ("psaltery", 26, "-:2 A5:1 | E5:1 C5:1 A4:1"),
    ],
    "mix": {  # bus: (LUFS before mastering, share sent to the hall)
        "lute": (-20.0, 0.35), "recorder": (-22.0, 0.55), "vielle": (-24.0, 0.55),
        "psaltery": (-25.0, 0.6), "choir": (-27.0, 0.65), "drone": (-29.0, 0.4), "drum": (-28.0, 0.4),
    },
}

MENU_SONG = {
    "seed": 1348, "bpm": 60.0,
    "chords": "D5 D5 C Dm  F C G Dm   Am G F C  Dm F C D5   F G Am D5",
    "lute": "sss-s", "choir": "-xxxx", "drone": "xx-xx",
    "lines": [
        ("psaltery", 1, "-:1 A4:1 E5:1 | G4:1 -:1 C5:1 | D5:3"),
        ("recorder", 4, "C5:1.5 D5:0.5 F5:1 | E5:2 C5:1 | D5:1 C5:0.5 B4:0.5 G4:1 | A4:3"),
        ("vielle", 8, "C5:2 B4:1 | B4:1 G4:2 | A4:2 F4:1 | G4:3"),
        ("psaltery", 12, "A4:1 D5:1 F5:1 | C5:1 -:1 A5:1 | G5:1 E5:1 C5:1 | D5:3"),
        ("recorder", 13, "-:3 | -:1 G4:1 C5:1 | D5:3"),
        ("recorder", 16, "A5:2 G5:0.5 F5:0.5 | G5:1 D5:2 | E5:1 C5:1 E5:1 | D5:3"),
        ("vielle", 16, "F4:3 | G4:2 B4:1 | A4:3 | A4:3"),
    ],
    "bells": [0, 12],
    "mix": {
        "lute": (-23.0, 0.45), "recorder": (-22.0, 0.65), "vielle": (-24.0, 0.6),
        "psaltery": (-24.0, 0.6), "choir": (-24.0, 0.65), "drone": (-28.0, 0.4), "bell": (-31.0, 0.8),
    },
}


def main():
    sfx_dir = os.path.join(ROOT, "sfx")
    mus_dir = os.path.join(ROOT, "music")
    os.makedirs(sfx_dir, exist_ok=True)
    os.makedirs(mus_dir, exist_ok=True)

    if "--music" not in sys.argv[1:]:
        for name, wav in make_sfx().items():
            out = master_to(wav, LOUD[name])
            write_wav(os.path.join(sfx_dir, name + ".wav"), out)

    songs = {"front_loop": MATCH_SONG, "front_menu_loop": MENU_SONG}
    with ProcessPoolExecutor(max_workers=2) as pool:  # about 1 min of pure Python each
        for name, wav in zip(songs, pool.map(render_song, songs.values())):
            write_wav(os.path.join(mus_dir, name + ".wav"), wav, rate=MUSIC_RATE, loop=True)

    print("Generated Frontline SFX and music loops.")


if __name__ == "__main__":
    main()
