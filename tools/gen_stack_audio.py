#!/usr/bin/env python3
"""Synthesizes the Teeterline (tower stacker) sound effects (44.1 kHz) and its
two music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV, into
assets/sfx/stack_*.wav and assets/music/stack_*.wav.

Run from the project root:  python3 tools/gen_stack_audio.py
Then check levels / loops:  python3 tools/check_audio.py stack_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard).

The sounds are glazed clay blocks on a stone plinth high in a dusk sky: a
soft tick as a block slides a step, a little swish and click as it turns, a
hollow clay clonk when it sets down (louder the harder it lands), a whistle
down and a far-off smash when one falls off, a bright pip for a clean drop,
a sparkling run when the hex meter fills, a whoosh up when you send a hex and
a dark wobble when one hits you, a gust of wind, the ticking hold over the
ribbon and fanfares for the win.
"""
import math
import os
import random
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, n, zeros, mul, place, layer, curve, env_ad,
    env_pts, white, osc, filt, lp4, reverb, loud_max, loud_integrated,
    master_to, write_wav, nz, thump, tone2, bell, enorm, fade_tail, tremolo, lin2db, hz, melody,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots relative to SHOT_LUFS (the shooter's scale).
LOUD = {
    "stack_move": -16.0, "stack_turn": -13.0, "stack_land": -6.0, "stack_lost": -5.0, "stack_clean": -10.0,
    "stack_charged": -7.0, "stack_hex_send": -7.0, "stack_hex_hit": -5.0, "stack_gust": -9.0,
    "stack_hold": -9.0, "stack_finish": -3.0, "stack_win": -3.0, "stack_round": -7.0, "stack_out": -5.0,
}


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def clonk(f, seconds, tau, seed, bright=1.0):
    """A hollow glazed-clay knock: a few inharmonic partials, a click, a body."""
    out = zeros(seconds)
    for ratio, g, tk in ((1.0, 1.0, 1.0), (2.32, 0.45 * bright, 0.55), (3.9, 0.22 * bright, 0.4), (5.4, 0.08 * bright, 0.3)):
        place(out, tone2(f * ratio, seconds, "sine", 0.0006, tau * tk), 0.0, g)
    place(out, nz(seconds, seed, "bp", 2600.0, 0.9, attack=0.0002, tau=0.005), 0.0, 0.35)
    return out


def stack_sfx():
    s = {}
    L = 0.07
    s["stack_move"] = mix_shares((clonk(1500.0, L, 0.008, 9301, 0.5), 0.7), (nz(L, 9302, "hp", 4000.0, attack=0.0002, tau=0.004), 0.3))
    L = 0.16
    swish = nz(L, 9311, "bp", curve(L, [(0.0, 1800.0), (L, 4200.0)]), 1.2, attack=0.03, tau=0.04)
    s["stack_turn"] = mix_shares((swish, 0.45), (clonk(1100.0, L, 0.012, 9312, 0.6), 0.55, 0.05))
    L = 0.45
    s["stack_land"] = mix_shares((thump(L, 180.0, 95.0, 0.02, 0.07), 0.45), (clonk(420.0, L, 0.06, 9321, 0.9), 0.45),
                                 (nz(L, 9322, "lp", 900.0, attack=0.001, tau=0.05), 0.1))
    # Falling off: a whistle down, then a far smash with scattering shards.
    L = 1.5
    lost = zeros(L)
    wh = mul(osc(curve(0.7, [(0.0, 1500.0), (0.7, 380.0)]), shape="sine"), env_pts(0.7, [(0.0, 0.0), (0.05, 0.5), (0.6, 0.35), (0.7, 0.0)]))
    place(lost, wh, 0.0, 0.5)
    place(lost, thump(0.5, 120.0, 60.0, 0.04, 0.15), 0.62, 0.8)
    place(lost, nz(0.6, 9331, "bp", 1400.0, 0.8, attack=0.002, tau=0.12), 0.62, 0.5)
    rng = random.Random(9332)
    t = 0.66
    while t < 1.3:
        place(lost, clonk(rng.uniform(900.0, 2200.0), 0.08, 0.01, rng.randint(0, 9999), 0.6), t, rng.uniform(0.05, 0.18) * (1.4 - t))
        t += rng.uniform(0.03, 0.09)
    s["stack_lost"] = fade_tail(reverb(lost, 0.5, 0.4, 0.18, tail=0.0), 0.2)
    L = 0.5
    pip = zeros(L)
    place(pip, bell(hz(88), L, 0.25, 0.8), 0.0, 1.0)
    place(pip, bell(hz(95), L - 0.05, 0.2, 0.7), 0.05, 0.5)
    s["stack_clean"] = fade_tail(reverb(pip, 0.35, 0.4, 0.15, tail=0.0), 0.15)
    L = 1.0
    run = zeros(L)
    for k, m in enumerate((79, 83, 86, 91, 95, 98)):
        place(run, bell(hz(m), L - k * 0.06, 0.35, 0.9), k * 0.05, 0.6)
    place(run, nz(L, 9341, "hp", 6000.0, attack=0.25, tau=0.2), 0.0, 0.15)
    s["stack_charged"] = fade_tail(reverb(run, 0.5, 0.35, 0.22, tail=0.0), 0.2)
    L = 0.8
    up = nz(L, 9351, "bp", curve(L, [(0.0, 500.0), (L * 0.7, 5000.0), (L, 7000.0)]), 1.6, attack=0.35, tau=0.15)
    shim = mul(osc(curve(L, [(0.0, 600.0), (L, 2400.0)]), shape="triangle"), env_pts(L, [(0.0, 0.0), (0.4, 0.4), (L, 0.0)]))
    s["stack_hex_send"] = fade_tail(reverb(mix_shares((up, 0.6), (shim, 0.4)), 0.4, 0.4, 0.2, tail=0.0), 0.15)
    L = 1.1
    hit = zeros(L)
    for f, d in ((233.0, 1.0), (247.0, 0.9), (311.0, 0.6)):
        wob = mul(osc(curve(L, [(0.0, f * 1.5), (L, f)]), shape="saw"), env_ad(L, 0.01, 0.4))
        place(hit, lp4(wob, 1600.0), 0.0, d * 0.3)
    place(hit, thump(0.5, 90.0, 45.0, 0.05, 0.2), 0.0, 0.7)
    s["stack_hex_hit"] = fade_tail(reverb(mul(hit, tremolo(L, 9.0, 0.5)), 0.5, 0.4, 0.2, tail=0.0), 0.2)
    L = 2.6
    wind = filt(white(L, 9361), "bp", curve(L, [(0.0, 500.0), (1.0, 1400.0), (2.0, 800.0), (L, 600.0)]), 1.1)
    wind = mul(wind, env_pts(L, [(0.0, 0.0), (0.5, 0.8), (1.2, 1.0), (2.0, 0.6), (L, 0.0)]))
    s["stack_gust"] = mul(wind, tremolo(L, 3.0, 0.35))
    L = 0.22
    s["stack_hold"] = mix_shares((clonk(1900.0, L, 0.02, 9371, 0.8), 0.6), (bell(hz(96), L, 0.08, 0.6), 0.4))
    L = 2.2
    fan = zeros(L)
    for k, chord in enumerate(((60, 64, 67), (65, 69, 72), (67, 71, 74), (72, 76, 79))):
        ln = 0.35 if k < 3 else 1.3
        for m in chord:
            place(fan, mul(ga.brass([hz(m)], ln, attack=0.015, tau=0.3, hold=0.05), env_ad(ln, 0.01, 0.35)), k * 0.15, 0.35)
    for k, m in enumerate((84, 88, 91, 96, 100)):
        place(fan, bell(hz(m), 1.2, 0.5, 0.8), 0.45 + k * 0.05, 0.45)
    s["stack_finish"] = fade_tail(reverb(fan, 0.55, 0.35, 0.25, tail=0.0), 0.3)
    L = 2.4
    win = zeros(L)
    for k, chord in enumerate(((65, 69, 72), (67, 71, 74), (72, 76, 79, 84))):
        ln = 0.45 if k < 2 else 1.5
        for m in chord:
            place(win, mul(ga.brass([hz(m)], ln, attack=0.02, tau=0.35, hold=0.05), env_ad(ln, 0.01, 0.4)), k * 0.2, 0.32)
    s["stack_win"] = fade_tail(reverb(win, 0.55, 0.35, 0.25, tail=0.0), 0.3)
    L = 1.3
    rnd = zeros(L)
    for k, m in enumerate((84, 79, 76)):
        place(rnd, bell(hz(m), L - k * 0.12, 0.45, 0.7), k * 0.11, 0.8)
    s["stack_round"] = fade_tail(reverb(rnd, 0.45, 0.4, 0.2, tail=0.0), 0.25)
    L = 1.4
    sad = zeros(L)
    for k, m in enumerate((67, 66, 65, 64)):
        ln = 0.3 if k < 3 else 0.8
        tone_ = mul(osc(curve(ln, [(0.0, hz(m)), (ln, hz(m) * (0.97 if k == 3 else 1.0))]), shape="saw"), env_ad(ln, 0.02, 0.3, hold=0.1))
        place(sad, lp4(tone_, 1200.0), k * 0.28, 0.5)
    s["stack_out"] = fade_tail(reverb(sad, 0.45, 0.4, 0.2, tail=0.0), 0.2)
    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD[k])
    return s


# == Music ===================================================================

def track_build():
    """Bouncy clay-pot funk: pizzicato bass, marimba, claps, F major, 112 bpm."""
    song = ga.Song("stack_loop", 112, 8, "F major")
    CH = {"F": (41, (57, 60, 64, 65)), "Bb": (46, (58, 62, 65, 69)), "C": (36, (55, 60, 64, 67)),
          "Dm": (38, (57, 60, 62, 65)), "Gm": (43, (58, 62, 65, 67)), "C7": (36, (58, 60, 64, 67))}
    prog = ["F", "Bb", "Dm", "C", "F", "Bb", "Gm", "C7"]
    pat = [(0, 2, 0), (3, 1, 0), (6, 2, 7), (8, 2, 12), (11, 1, 7), (14, 2, 5)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.8, 0.22), bar, (0, 6, 10))
        song.hit("clap", ga.dr_clap(), bar, (4, 12), vel=(0.8, 0.9))
        song.hit("hats", ga.dr_hat(), bar, (2, 6, 10, 14), vel=(0.6, 0.4), swing=0.12)
        song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.5, 0.2, 0.6, 0.3), swing=0.12)
        song.bass("bass", bar, root, pat, ga.sy_bass, kind="round", cut=600.0, env_amt=2.0, sub=0.8, drive_amt=1.1)
        for st, ln, v in ((2, 1, 0.7), (6, 1, 0.55), (10, 1, 0.7), (14, 1, 0.55)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.006 * k), ga.sy_ep(hz(m), song.dur(ln)), v)
        ga._pad(song, bar, chord, 1, cut=1500.0, attack=0.4, release=0.5)
    lead = melody("C5:2 F5:2 A5:2 C6:2 A5:2 G5:2 F5:4 | D5:2 F5:2 Bb5:3 A5:1 G5:2 F5:2 D5:4 | "
                  "F5:2 A5:2 D6:2 C6:2 A5:2 F5:2 D5:4 | E5:2 G5:2 C6:4 Bb5:2 A5:2 G5:4 | "
                  "C5:2 F5:2 A5:2 C6:2 D6:2 C6:2 A5:4 | Bb5:2 A5:2 G5:2 F5:2 D5:4 F5:4 | "
                  "G5:2 Bb5:2 D6:3 C6:1 Bb5:2 A5:2 G5:4 | E5:2 G5:2 Bb5:2 C6:2 E6:4 C6:4")
    song.notes("marimba", 0, lead, bell, tau=0.22, bright=0.45)
    levels = {"kick": -14.0, "clap": -20.0, "hats": -24.0, "shaker": -23.0, "bass": -13.0, "ep": -19.0,
              "pad": -23.0, "marimba": -14.0}
    sends = {"marimba": {"echo:3": 0.2, "verb": 0.25}, "ep": {"verb": 0.2}, "pad": {"verb": 0.3}, "clap": {"verb": 0.25}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "ep": 0.2}, target=MUSIC_LUFS - 2.0)


def track_menu():
    """Dusk over the clouds: slow Rhodes, a soft pad and a music-box line, Bb major, 84 bpm."""
    song = ga.Song("stack_menu_loop", 84, 8, "Bb major")
    CH = {"Bb": (46, (58, 62, 65, 69)), "Gm": (43, (58, 62, 65, 67)), "Eb": (39, (58, 63, 67, 70)),
          "F": (41, (57, 60, 65, 69)), "Cm": (36, (58, 60, 63, 67)), "Dm": (38, (57, 62, 65, 69))}
    prog = ["Bb", "Gm", "Eb", "F", "Cm", "Dm", "Eb", "F"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.7, 0.25), bar, (0, 10))
        song.hit("shaker", ga.dr_shaker(), bar, (2, 6, 10, 14), vel=(0.5, 0.3), swing=0.1)
        song.bass("bass", bar, root, [(0, 6, 0), (8, 4, 7), (12, 4, 12)], ga.sy_bass, kind="round", cut=420.0, env_amt=1.0, sub=0.9, drive_amt=1.0)
        for st, ln, v in ((0, 6, 0.9), (8, 6, 0.7)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.02 * k), ga.sy_ep(hz(m), song.dur(ln)), v)
        ga._pad(song, bar, chord, 1, cut=1100.0, attack=0.8, release=0.9)
    box = melody("D6:2 C6:2 Bb5:4 F5:4 D6:4 | Bb5:4 G5:4 D5:8 | Eb6:2 D6:2 C6:4 G5:4 Bb5:4 | "
                 "A5:4 C6:4 F6:8 | Eb6:2 D6:2 C6:4 G5:4 C6:4 | D6:4 A5:4 F5:8 | "
                 "G5:2 Bb5:2 Eb6:4 D6:2 C6:2 Bb5:4 | C6:8 r:8")
    song.notes("box", 0, box, bell, tau=0.5, bright=0.7)
    levels = {"kick": -17.0, "shaker": -24.0, "bass": -14.0, "ep": -16.0, "pad": -19.0, "box": -16.0}
    sends = {"box": {"echo:3": 0.3, "verb": 0.4}, "ep": {"verb": 0.25}, "pad": {"verb": 0.35}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "ep": 0.2}, target=MUSIC_LUFS - 3.0)


TRACKS = {"stack_loop": track_build, "stack_menu_loop": track_menu}


def report_row(name, samples, rate, loop):
    return (name, len(samples) / rate, lin2db(max(abs(v) for v in samples)),
            loud_max(samples, 0.2, rate), loud_integrated(samples, rate) if rate == MUSIC_RATE else None, loop)


def job(name):
    if name in TRACKS:
        saved = ga.RATE
        ga.RATE = MUSIC_RATE
        try:
            song, x = TRACKS[name]()
            write_wav(os.path.join(ROOT, "music", name + ".wav"), x, MUSIC_RATE, loop=True)
            return [report_row(name, x, MUSIC_RATE, True)]
        finally:
            ga.RATE = saved
            ga._ICACHE.clear()
    out = os.path.join(ROOT, "sfx")
    rows = []
    for nm, x in stack_sfx().items():
        write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    jobs = ["stack_loop", "stack_menu_loop", "sfx"]
    try:
        import multiprocessing
        with multiprocessing.Pool(min(len(jobs), os.cpu_count() or 1)) as pool:
            results = pool.map(job, jobs)
    except (ImportError, OSError):
        results = [job(j) for j in jobs]
    rows = sorted((r for rs in results for r in rs), key=lambda r: (r[4] is not None, r[0]))
    print("%-18s %6s %7s %7s %7s" % ("file", "len s", "peak", "L200", "I"))
    for name, ln, pk, l200, integ, loop in rows:
        print("%-18s %6.2f %7.2f %7.2f %7s%s" % (name, ln, pk, l200, "%.2f" % integ if integ is not None else "-",
                                               "  loop" if loop else ""))
    print("%d files written in %.1f s" % (len(rows), time.time() - t0))


if __name__ == "__main__":
    main()
