#!/usr/bin/env python3
"""Synthesizes the Timberline (block-pull tower) sound effects (44.1 kHz) and its
two music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV, into
assets/sfx/pull_*.wav and assets/music/pull_*.wav.

Run from the project root:  python3 tools/gen_pull_audio.py
Then check levels / loops:  python3 tools/check_audio.py pull_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard).

The sounds are pine blocks on a stump at dusk: the dry hiss of wood sliding
on wood (looped; the game sets its volume and pitch from the block's speed),
a stick-slip creak (looped; volume from the strain and the sway), knocks and
clacks of blocks meeting, the soft thud of one set on top, a cascade when the
tower goes, and small marimba cues for turns and rounds.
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
    "pull_scrape_loop": -9.0, "pull_creak_loop": -10.0, "pull_tick": -13.0, "pull_grab": -10.0,
    "pull_free": -7.0, "pull_place": -7.0, "pull_stood": -7.0, "pull_turn": -6.0, "pull_clack": -6.0,
    "pull_crash": -1.0, "pull_lose": -4.0, "pull_win": -3.0, "pull_round": -6.0,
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



def scrape_loop():
    """Pine sliding on pine: band-limited friction hiss with two board
    resonances and a fine stick-slip grain. Periodic in 2 s (tiled noise,
    integer-Hz modulation)."""
    def build(T):
        reps = int(round(T / 2.0))
        noise = white(2.0, 9301) * reps
        hiss = filt(filt(noise, "bp", 1800.0, 0.9), "lp", 5200.0)
        body1 = filt(noise, "bp", 520.0, 5.0)
        body2 = filt(noise, "bp", 1150.0, 4.0)
        grain = mul(filt(white(2.0, 9302) * reps, "hp", 3200.0), tremolo(T, 37.0, 0.85))
        x = mix_shares((hiss, 0.5), (body1, 0.2), (body2, 0.16), (grain, 0.14))
        return mul(x, tremolo(T, 5.0, 0.2))
    return master_loop(build, 2.0, "pull_scrape_loop")


def creak_loop():
    """Stick-slip creak: a train of tiny slips whose rate drifts between about
    35 and 110 Hz, rung through the wood's body resonances. Periodic in 3 s:
    one period is built and tiled before filtering."""
    P = 3.0
    rng = random.Random(9311)
    period = zeros(P)
    t = 0.0
    while t < P - 0.02:
        ph = t / P
        rate = 70.0 + 38.0 * math.sin(2 * math.pi * ph) + 14.0 * math.sin(2 * math.pi * 3 * ph + 1.0)
        amp = 0.45 + 0.55 * max(0.0, math.sin(2 * math.pi * 2 * ph + 0.4)) ** 1.5
        i = n(t)
        if i < len(period):
            period[i] += amp * rng.uniform(0.7, 1.0)
            if i + 1 < len(period):
                period[i + 1] -= amp * 0.6
        t += 1.0 / rate * rng.uniform(0.85, 1.15)

    def build(T):
        x = period * int(round(T / P))
        b1 = filt(x, "bp", 310.0, 9.0)
        b2 = filt(x, "bp", 740.0, 7.0)
        b3 = filt(x, "bp", 1630.0, 5.0)
        air = filt(white(P, 9312) * int(round(T / P)), "bp", 900.0, 1.5)
        return mix_shares((b1, 0.45), (b2, 0.3), (b3, 0.15), (mul(air, tremolo(T, 2.0, 0.6)), 0.1))
    return master_loop(build, P, "pull_creak_loop")


def knock(f, seconds, tau, seed, bright=1.0):
    """A dry wood knock: a few short inharmonic partials and a click."""
    out = zeros(seconds)
    for ratio, g, tk in ((1.0, 1.0, 1.0), (1.58, 0.55 * bright, 0.7), (2.41, 0.3 * bright, 0.5), (3.7, 0.12 * bright, 0.35)):
        place(out, tone2(f * ratio, seconds, "sine", 0.0005, tau * tk), 0.0, g)
    place(out, nz(seconds, seed, "hp", 2500.0, attack=0.0002, tau=0.004), 0.0, 0.5)
    return out


def marimba(f, seconds, tau=0.35, bright=0.6):
    """Wooden bar: fundamental, the 4th partial, a little knock."""
    out = zeros(seconds)
    place(out, tone2(f, seconds, "sine", 0.001, tau), 0.0, 1.0)
    place(out, tone2(f * 3.93, seconds, "sine", 0.0005, tau * 0.25), 0.0, 0.35 * bright)
    place(out, tone2(f * 9.2, seconds, "sine", 0.0003, tau * 0.08), 0.0, 0.12 * bright)
    place(out, nz(seconds, int(f) % 997, "bp", f * 2.0, 1.0, attack=0.0002, tau=0.005), 0.0, 0.15)
    return out


def pull_sfx():
    s = {}
    L = 0.09
    s["pull_tick"] = mix_shares((knock(1450.0, L, 0.008, 9401, 0.6), 0.8), (nz(L, 9402, "hp", 4000.0, attack=0.0002, tau=0.003), 0.2))
    # Fingertips set on the block: a soft muffled tap and a tiny rub.
    L = 0.18
    rub = mul(filt(white(L, 9411), "bp", 2200.0, 1.0), env_pts(L, [(0.0, 0.0), (0.02, 0.6), (0.1, 0.2), (L, 0.0)]))
    s["pull_grab"] = mix_shares((knock(520.0, L, 0.012, 9412, 0.4), 0.6), (rub, 0.4))
    # The block comes free: the last of the slide, a lift, a little knock against the next block.
    L = 0.45
    free = zeros(L)
    tail = mul(filt(white(0.2, 9421), "bp", 1700.0, 1.0), env_pts(0.2, [(0.0, 0.8), (0.15, 0.3), (0.2, 0.0)]))
    place(free, tail, 0.0, 0.6)
    place(free, knock(760.0, 0.2, 0.02, 9422, 0.8), 0.14, 0.9)
    place(free, knock(1020.0, 0.12, 0.012, 9423, 0.5), 0.2, 0.35)
    s["pull_free"] = fade_tail(free, 0.06)
    # Set on top: a hollow thud, then a settle.
    L = 0.4
    put = zeros(L)
    place(put, thump(0.3, 190.0, 110.0, 0.012, 0.05), 0.0, 0.6)
    place(put, knock(430.0, 0.3, 0.03, 9431, 0.7), 0.0, 0.6)
    place(put, knock(610.0, 0.12, 0.012, 9432, 0.4), 0.07, 0.25)
    s["pull_place"] = fade_tail(put, 0.08)
    L = 1.0
    st = zeros(L)
    for k, m in enumerate((67, 74)):
        place(st, marimba(hz(m), L - k * 0.1, 0.4), k * 0.1, 0.9)
    s["pull_stood"] = fade_tail(reverb(st, 0.4, 0.4, 0.18, tail=0.0), 0.2)
    L = 1.0
    tu = zeros(L)
    for k, m in enumerate((72, 79, 84)):
        place(tu, marimba(hz(m), L - k * 0.08, 0.45), k * 0.08, 0.85)
    s["pull_turn"] = fade_tail(reverb(tu, 0.45, 0.4, 0.2, tail=0.0), 0.2)
    L = 0.25
    s["pull_clack"] = mix_shares((knock(880.0, L, 0.02, 9441), 0.75), (knock(1330.0, L, 0.01, 9442, 0.5), 0.15),
                                 (thump(L, 230.0, 140.0, 0.01, 0.03), 0.1))
    # TIMBER: a crack, the lean, then dozens of blocks landing on stump and grass.
    L = 3.0
    crash = zeros(L)
    place(crash, nz(0.12, 9451, "hp", 1800.0, attack=0.0003, tau=0.025), 0.0, 0.5)
    place(crash, knock(340.0, 0.3, 0.04, 9452, 0.9), 0.0, 0.7)
    rng = random.Random(9453)
    t = 0.25
    while t < 2.4:
        dens = 1.0 - (t - 0.25) / 2.3
        g = rng.uniform(0.25, 0.9) * (0.4 + 0.6 * dens) * min(1.0, (t - 0.2) * 3.0)
        place(crash, knock(rng.uniform(380.0, 1150.0), 0.18, rng.uniform(0.01, 0.03), rng.randint(0, 99999), rng.uniform(0.4, 1.0)), t, g)
        if rng.random() < 0.3:
            place(crash, thump(0.25, rng.uniform(120.0, 170.0), 70.0, 0.015, 0.07), t, g * 0.8)
        t += rng.uniform(0.015, 0.07) * (1.6 - dens)
    rumble = mul(lp4(white(L, 9454), 180.0), env_pts(L, [(0.0, 0.0), (0.35, 1.0), (1.2, 0.6), (2.6, 0.0), (L, 0.0)]))
    place(crash, rumble, 0.0, 0.5)
    s["pull_crash"] = fade_tail(reverb(crash, 0.55, 0.4, 0.15, tail=0.0), 0.4)
    L = 1.6
    lose = zeros(L)
    for k, m in enumerate((64, 63, 62, 58)):
        ln = 0.3 if k < 3 else 0.9
        place(lose, mul(ga.brass([hz(m - 12)], ln, attack=0.02, tau=0.3, hold=0.05, bright=1400.0), env_ad(ln, 0.01, 0.3)), k * 0.22, 0.6)
    s["pull_lose"] = fade_tail(reverb(lose, 0.45, 0.4, 0.18, tail=0.0), 0.3)
    L = 2.2
    win = zeros(L)
    for k, m in enumerate((67, 71, 74, 79, 83, 86)):
        place(win, marimba(hz(m), L - 0.1 - k * 0.07, 0.6), k * 0.07, 0.75)
    for m in (55, 59, 62):
        place(win, mul(ga.brass([hz(m)], 1.4, attack=0.04, tau=0.6, hold=0.1, bright=1800.0), env_ad(1.4, 0.03, 0.5)), 0.42, 0.25)
    s["pull_win"] = fade_tail(reverb(win, 0.55, 0.35, 0.25, tail=0.0), 0.3)
    L = 1.4
    rnd = zeros(L)
    for k, m in enumerate((79, 74, 71)):
        place(rnd, marimba(hz(m), L - k * 0.12, 0.5), k * 0.12, 0.8)
    s["pull_round"] = fade_tail(reverb(rnd, 0.45, 0.4, 0.2, tail=0.0), 0.25)
    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD[k])
    return s


# == Music ===================================================================

def track_game():
    """Held breath: a slow heartbeat, woodblock ticks, a fingerpicked line,
    a low pad. A minor, 76 bpm. The game muffles it while a pull is tense."""
    song = ga.Song("pull_loop", 76, 8, "A minor")
    CH = {"Am": (45, (57, 60, 64)), "F": (41, (57, 60, 65)), "C": (36, (55, 60, 64)), "G": (43, (55, 59, 62)),
          "Dm": (38, (57, 62, 65)), "E": (40, (56, 59, 64))}
    prog = ["Am", "Am", "F", "G", "Am", "Dm", "F", "E"]
    wood = knock(1250.0, 0.08, 0.01, 9501, 0.6)
    wood_lo = knock(800.0, 0.1, 0.014, 9502, 0.6)
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.75, 0.3), bar, (0, 3), vel=(0.9, 0.55))
        song.hit("wood", wood, bar, (4, 12), vel=(0.6, 0.5))
        song.hit("wood", wood_lo, bar, (10,) if bar % 2 else (10, 14), vel=(0.4, 0.3))
        song.bass("bass", bar, root, [(0, 7, 0), (8, 6, 0)], ga.sy_bass, kind="round", cut=360.0, env_amt=1.0, sub=1.0, drive_amt=1.0)
        pick = [0, 1, 2, 1, 0, 2, 1, 2]
        for k in range(8):
            m = chord[pick[k] % 3] + (12 if k in (2, 5) else 0)
            song.add("pick", song.pos(bar, k * 2), ga.sy_pluck(hz(m), song.dur(1.8), bright=1800.0, decay=0.28, shape="triangle"), 0.9 if k % 4 == 0 else 0.6)
        ga._pad(song, bar, chord, 1, cut=900.0, attack=0.8, release=0.9)
    lead = melody("r:16 | r:8 E5:4 C5:4 | A4:8 r:8 | B4:4 D5:4 r:8 | "
                  "r:16 | r:8 F5:4 D5:4 | C5:8 A4:4 r:4 | B4:4 G#4:4 r:8")
    song.notes("bar", 0, lead, marimba, tau=0.5, bright=0.4)
    levels = {"kick": -16.0, "wood": -22.0, "bass": -14.0, "pick": -17.0, "pad": -21.0, "bar": -17.0}
    sends = {"bar": {"echo:3": 0.25, "verb": 0.35}, "pick": {"verb": 0.25}, "pad": {"verb": 0.35}, "wood": {"verb": 0.2}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.15, "pad": 0.3, "pick": 0.1}, target=MUSIC_LUFS - 3.0)


def track_menu():
    """Campfire: fingerpicked guitar, a marimba tune, brushes. G major, 84 bpm."""
    song = ga.Song("pull_menu_loop", 84, 8, "G major")
    CH = {"G": (43, (55, 59, 62)), "Em": (40, (55, 59, 64)), "C": (36, (55, 60, 64)), "D": (38, (57, 62, 66)),
          "Am": (45, (57, 60, 64))}
    prog = ["G", "Em", "C", "D", "G", "Em", "Am", "D"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.7, 0.25), bar, (0, 8), vel=(0.8, 0.6))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(0, 16, 2)), vel=(0.5, 0.3), swing=0.12)
        song.hit("wood", knock(1100.0, 0.08, 0.01, 9511, 0.6), bar, (4, 12), vel=(0.6, 0.6))
        song.bass("bass", bar, root, [(0, 6, 0), (8, 4, 7), (12, 3, 12)], ga.sy_bass, kind="round", cut=420.0, env_amt=1.0, sub=0.9, drive_amt=1.0)
        pick = [0, 2, 1, 2, 0, 2, 1, 2]
        for k in range(8):
            m = chord[pick[k]] + (12 if k % 2 else 0)
            song.add("pick", song.pos(bar, k * 2), ga.sy_pluck(hz(m), song.dur(1.8), bright=2400.0, decay=0.25, shape="triangle"), 0.85 if k % 4 == 0 else 0.6)
        ga._pad(song, bar, chord, 1, cut=1100.0, attack=0.7, release=0.9)
    tune = melody("D5:4 B4:2 D5:2 G5:4 F#5:4 | E5:4 G5:2 E5:2 B4:8 | C5:4 E5:2 G5:2 A5:4 G5:4 | F#5:8 r:8 | "
                  "D5:4 B4:2 D5:2 G5:4 B5:4 | A5:4 G5:2 E5:2 B4:8 | C5:4 E5:2 A5:2 G5:4 E5:4 | F#5:4 A5:4 D5:8")
    song.notes("bar", 0, tune, marimba, tau=0.45, bright=0.6)
    levels = {"kick": -17.0, "shaker": -25.0, "wood": -23.0, "bass": -14.0, "pick": -16.0, "pad": -21.0, "bar": -15.0}
    sends = {"bar": {"echo:3": 0.2, "verb": 0.35}, "pick": {"verb": 0.25}, "pad": {"verb": 0.35}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "pick": 0.15}, target=MUSIC_LUFS - 3.0)


TRACKS = {"pull_loop": track_game, "pull_menu_loop": track_menu}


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
    if name in ("pull_scrape_loop", "pull_creak_loop"):
        x = scrape_loop() if name == "pull_scrape_loop" else creak_loop()
        write_wav(os.path.join(out, name + ".wav"), x, ga.RATE, loop=True)
        return [report_row(name, x, ga.RATE, True)]
    rows = []
    for nm, x in pull_sfx().items():
        write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    jobs = ["pull_loop", "pull_menu_loop", "sfx", "pull_scrape_loop", "pull_creak_loop"]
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
