#!/usr/bin/env python3
"""Synthesizes the Pitline (tilt-maze duel) sound effects (44.1 kHz) and its two
music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV, into
assets/sfx/pit_*.wav and assets/music/pit_*.wav.

Run from the project root:  python3 tools/gen_pitline_audio.py
Then check levels / loops:  python3 tools/check_audio.py pit_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard).

The sounds are a steel bearing on lacquered maple: a hollow rolling rumble
(looped; the game sets its volume and pitch from the ball's speed), dry wood
clacks off the walls with a little metal ring, the tick of a rim, the drop
into a hole and the rattle down the return chute, the ball set back down,
chimes for checkpoints and the brass cup, a table thump for a rival's jolt.
"""
import math
import os
import random
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, SFX_CEIL_DB, MUSIC_RATE, MUSIC_LUFS, n, zeros, fit, mul, place, layer, curve, env_ad,
    env_pts, white, osc, filt, lp4, drive, reverb, echo, loud_max, loud_integrated, soft_limit,
    master_to, write_wav, norm, nz, thump, tone2, bell, enorm, fade_tail, tremolo, db2lin, lin2db, hz, melody,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots relative to SHOT_LUFS (the shooter's scale).
LOUD = {
    "pit_roll_loop": -9.0, "pit_clack": -6.0, "pit_rim": -11.0, "pit_drop": -5.0, "pit_place": -9.0,
    "pit_check": -6.0, "pit_goal": -3.0, "pit_jolt": -8.0, "pit_win": -3.0, "pit_round": -6.0,
}
REPS = 3


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def master_loop(build, seconds, name):
    """Renders `build` over REPS periods and keeps the last one (filters settled,
    sample N-1 flows into sample 0), then levels it without breaking the loop."""
    x = build(seconds * REPS)
    N = n(seconds)
    y = filt(x[-N:] * REPS, "hp", 25.0)[-N:]
    target = SHOT_LUFS + LOUD[name]
    ceil = db2lin(SFX_CEIL_DB)
    g = db2lin(target - loud_max(y + y, 0.2))
    z = y
    for _ in range(5):
        z = soft_limit([v * g for v in y], ceil, 0.6)
        err = target - loud_max(z + z, 0.2)
        if abs(err) < 0.1:
            break
        g *= db2lin(err)
    pk = max(abs(v) for v in z)
    if pk > ceil:
        z = [v * ceil / pk for v in z]
    return z


def roll_loop():
    """A bearing rolling on a hollow maple board: low rumble with two board
    resonances, a faint fine grain, and a slow wobble (the ball is never quite
    round to the ear). Periodic in 2 s: integer-Hz modulation, tiled noise."""
    def build(T):
        noise = white(2.0, 9101) * int(round(T / 2.0))
        rumble = lp4(noise, 260.0)
        body1 = filt(noise, "bp", 180.0, 4.0)
        body2 = filt(noise, "bp", 430.0, 3.0)
        grain = filt(white(2.0, 9102) * int(round(T / 2.0)), "hp", 2800.0)
        grain = mul(grain, tremolo(T, 23.0, 0.6))
        wob = tremolo(T, 3.0, 0.25)
        x = mix_shares((rumble, 0.5), (body1, 0.22), (body2, 0.14), (grain, 0.05))
        return mul(x, wob)
    return master_loop(build, 2.0, "pit_roll_loop")


def knock(f, seconds, tau, seed, bright=1.0):
    """A dry wood knock: a few short inharmonic partials and a click."""
    out = zeros(seconds)
    for ratio, g, tk in ((1.0, 1.0, 1.0), (1.58, 0.55 * bright, 0.7), (2.41, 0.3 * bright, 0.5), (3.7, 0.12 * bright, 0.35)):
        place(out, tone2(f * ratio, seconds, "sine", 0.0005, tau * tk), 0.0, g)
    place(out, nz(seconds, seed, "hp", 2500.0, attack=0.0002, tau=0.004), 0.0, 0.5)
    return out


def pit_sfx():
    s = {}
    L = 0.22
    s["pit_clack"] = mix_shares((knock(820.0, L, 0.018, 9201), 0.7), (bell(3150.0, L, 0.05, 0.6), 0.2),
                                (thump(L, 240.0, 150.0, 0.01, 0.025), 0.1))
    L = 0.12
    s["pit_rim"] = mix_shares((bell(4400.0, L, 0.022, 0.5), 0.6), (nz(L, 9211, "hp", 5000.0, attack=0.0002, tau=0.003), 0.4))
    # The drop: rim ticks, the thunk into the tray, the rattle down the chute.
    L = 1.3
    drop = zeros(L)
    place(drop, bell(4200.0, 0.1, 0.02, 0.5), 0.0, 0.35)
    place(drop, bell(3600.0, 0.1, 0.02, 0.5), 0.045, 0.3)
    place(drop, thump(0.3, 170.0, 85.0, 0.03, 0.09), 0.12, 1.0)
    place(drop, knock(300.0, 0.25, 0.05, 9221, 0.6), 0.12, 0.7)
    chute = mul(lp4(white(1.0, 9222), 420.0), env_pts(1.0, [(0.0, 0.0), (0.08, 0.8), (0.6, 0.5), (1.0, 0.0)]))
    chute = mul(chute, tremolo(1.0, 17.0, 0.5))
    place(drop, chute, 0.25, 0.45)
    rng = random.Random(9223)
    t = 0.3
    while t < 1.15:
        place(drop, knock(rng.uniform(500.0, 900.0), 0.06, 0.008, rng.randint(0, 9999), 0.5), t, rng.uniform(0.05, 0.16) * (1.2 - t))
        t += rng.uniform(0.04, 0.11)
    s["pit_drop"] = fade_tail(drop, 0.15)
    L = 0.3
    s["pit_place"] = mix_shares((thump(L, 210.0, 120.0, 0.012, 0.04), 0.5), (knock(650.0, L, 0.012, 9231), 0.35),
                                (bell(3800.0, L, 0.04, 0.5), 0.15))
    L = 0.9
    chime = zeros(L)
    place(chime, bell(hz(84), L, 0.35, 0.8), 0.0, 1.0)
    place(chime, bell(hz(91), L - 0.08, 0.4, 0.8), 0.08, 0.9)
    s["pit_check"] = fade_tail(reverb(chime, 0.4, 0.4, 0.18, tail=0.0), 0.2)
    L = 1.8
    goal = zeros(L)
    place(goal, thump(0.4, 150.0, 70.0, 0.03, 0.12), 0.0, 0.8)
    place(goal, knock(420.0, 0.3, 0.04, 9241, 0.8), 0.0, 0.4)
    for k, m in enumerate((72, 76, 79, 84, 88)):
        place(goal, bell(hz(m + 12), L - 0.1 - k * 0.07, 0.5, 0.9), 0.1 + k * 0.07, 0.75)
    s["pit_goal"] = fade_tail(reverb(goal, 0.5, 0.35, 0.22, tail=0.0), 0.3)
    L = 0.5
    rattle = mul(filt(white(L, 9251), "bp", 900.0, 1.2), mul(env_ad(L, 0.002, 0.06), tremolo(L, 31.0, 0.7)))
    s["pit_jolt"] = mix_shares((thump(L, 95.0, 55.0, 0.04, 0.12), 0.6), (rattle, 0.25), (knock(260.0, L, 0.03, 9252), 0.15))
    L = 2.2
    win = zeros(L)
    for k, chord in enumerate(((60, 64, 67), (62, 65, 69), (64, 67, 72))):
        for m in chord:
            place(win, mul(ga.brass([hz(m)], 0.5 if k < 2 else 1.2, attack=0.02, tau=0.35, hold=0.05), env_ad(0.5 if k < 2 else 1.2, 0.01, 0.4)), k * 0.18, 0.4)
    for k, m in enumerate((84, 88, 91, 96)):
        place(win, bell(hz(m), 1.2, 0.5, 0.8), 0.36 + k * 0.06, 0.5)
    s["pit_win"] = fade_tail(reverb(win, 0.55, 0.35, 0.25, tail=0.0), 0.3)
    L = 1.4
    rnd = zeros(L)
    for k, m in enumerate((79, 76, 72)):
        place(rnd, bell(hz(m), L - k * 0.12, 0.45, 0.7), k * 0.12, 0.8)
    s["pit_round"] = fade_tail(reverb(rnd, 0.45, 0.4, 0.2, tail=0.0), 0.25)
    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD[k])
    return s


# == Music ===================================================================

def track_race():
    """Workshop swing: brushes, upright bass, a marimba line, D dorian, 100 bpm."""
    song = ga.Song("pit_loop", 100, 8, "D dorian")
    CH = {"Dm7": (38, (57, 60, 62, 65)), "G7": (43, (59, 62, 65, 67)), "Em7": (40, (59, 62, 64, 67)),
          "A7": (45, (57, 61, 64, 67)), "Fmaj7": (41, (57, 60, 64, 65)), "Cmaj7": (36, (55, 59, 60, 64))}
    prog = ["Dm7", "G7", "Dm7", "G7", "Fmaj7", "Em7", "Dm7", "A7"]
    walk = [(0, 3, 0), (4, 3, 7), (8, 3, 12), (12, 3, 10)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.8, 0.22), bar, (0, 10))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.6, 0.2, 0.75, 0.3), swing=0.18)
        song.hit("snare", ga.dr_snare(0.6, 0.12), bar, (4, 12), vel=(0.7, 0.8))
        song.hit("hats", ga.dr_hat(), bar, (2, 6, 10, 14), vel=(0.6, 0.4), swing=0.18)
        song.bass("bass", bar, root, walk, ga.sy_bass, kind="round", cut=520.0, env_amt=1.5, sub=0.9, drive_amt=1.0)
        for st, ln, v in ((0, 2, 0.9), (6, 2, 0.6), (10, 2, 0.75)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.012 * k), ga.sy_ep(hz(m), song.dur(ln)), v)
        ga._pad(song, bar, chord, 1, cut=1300.0, attack=0.5, release=0.6)
    lead = melody("D5:2 F5:2 A5:3 G5:1 F5:2 E5:2 D5:2 C5:2 | B4:4 D5:2 G5:4 F5:2 E5:4 | "
                  "D5:2 F5:2 A5:3 C6:1 B5:2 A5:2 G5:2 F5:2 | G5:8 r:8 | "
                  "A5:3 G5:1 F5:2 E5:2 C5:4 E5:4 | G5:3 F5:1 E5:2 D5:2 B4:8 | "
                  "D5:2 E5:2 F5:2 A5:2 D6:4 C6:4 | A5:6 G5:2 E5:4 C#5:4")
    song.notes("marimba", 0, lead, bell, tau=0.25, bright=0.5)
    levels = {"kick": -15.0, "snare": -21.0, "hats": -24.0, "shaker": -22.0, "bass": -13.0, "ep": -18.0,
              "pad": -22.0, "marimba": -14.0}
    sends = {"marimba": {"echo:3": 0.22, "verb": 0.3}, "ep": {"verb": 0.2}, "pad": {"verb": 0.3}, "snare": {"verb": 0.25}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "ep": 0.2}, target=MUSIC_LUFS - 2.0)


def track_menu():
    """Slow and warm: Rhodes, pad and a music-box line, F major, 80 bpm."""
    song = ga.Song("pit_menu_loop", 80, 8, "F major")
    CH = {"Fmaj7": (41, (57, 60, 64, 65)), "Am7": (45, (55, 60, 64, 67)), "Bbmaj7": (46, (57, 62, 65, 69)),
          "C7": (36, (58, 60, 64, 67)), "Dm7": (38, (57, 60, 62, 65)), "Gm7": (43, (58, 62, 65, 67))}
    prog = ["Fmaj7", "Am7", "Bbmaj7", "C7", "Dm7", "Gm7", "Bbmaj7", "C7"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.7, 0.25), bar, (0,))
        song.hit("shaker", ga.dr_shaker(), bar, (2, 6, 10, 14), vel=(0.5, 0.3), swing=0.12)
        song.bass("bass", bar, root, [(0, 6, 0), (8, 6, 7)], ga.sy_bass, kind="round", cut=420.0, env_amt=1.0, sub=0.9, drive_amt=1.0)
        for st, ln, v in ((0, 6, 0.9), (8, 6, 0.7)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.02 * k), ga.sy_ep(hz(m), song.dur(ln)), v)
        ga._pad(song, bar, chord, 1, cut=1100.0, attack=0.8, release=0.9)
    box = melody("C6:2 A5:2 F5:4 G5:2 A5:2 C6:4 | E6:4 C6:4 G5:8 | D6:2 C6:2 Bb5:4 A5:2 G5:2 F5:4 | "
                 "E5:4 G5:4 C6:8 | F6:2 E6:2 D6:4 C6:2 A5:2 F5:4 | G5:4 Bb5:4 D6:8 | "
                 "F5:2 A5:2 C6:4 D6:2 C6:2 A5:4 | G5:8 r:8")
    song.notes("box", 0, box, bell, tau=0.5, bright=0.7)
    levels = {"kick": -17.0, "shaker": -24.0, "bass": -14.0, "ep": -16.0, "pad": -19.0, "box": -16.0}
    sends = {"box": {"echo:3": 0.3, "verb": 0.4}, "ep": {"verb": 0.25}, "pad": {"verb": 0.35}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "ep": 0.2}, target=MUSIC_LUFS - 3.0)


TRACKS = {"pit_loop": track_race, "pit_menu_loop": track_menu}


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
    if name == "loops":
        x = roll_loop()
        write_wav(os.path.join(out, "pit_roll_loop.wav"), x, ga.RATE, loop=True)
        return [report_row("pit_roll_loop", x, ga.RATE, True)]
    rows = []
    for nm, x in pit_sfx().items():
        write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    jobs = ["pit_loop", "pit_menu_loop", "sfx", "loops"]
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
