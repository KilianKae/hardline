#!/usr/bin/env python3
"""Synthesizes Slapline's (card slapping) sound effects (44.1 kHz) and its three
music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV, into
assets/sfx/slap_*.wav and assets/music/slap_*.wav.

Run from the project root:  python3 tools/gen_slap_audio.py
Then check levels / loops:  python3 tools/check_audio.py slap_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard).

The sounds are a card table, loud: a palm smacking a pile on felt (three
takes so a pile-up of hands never repeats), the snap of a card turned, a deal
swish, the riffle of a pile swept in plus a coin-bright sting, a buzzer for a
wrong slap, a whiff for a late one, a brass stab under every callout, a
sudden-death alarm, a knock-out drop and the winner's fanfare.
"""
import math
import os
import random
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, n, zeros, mul, place, layer, env_ad, env_pts, white, osc, filt, lp4,
    drive, reverb, loud_max, loud_integrated, master_to, write_wav, nz, thump, tone2, bell, enorm, fade_tail,
    tremolo, lin2db, hz, melody,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots relative to SHOT_LUFS (the shooter's scale): the slap is the loudest thing.
LOUD = {
    "slap_hit": -1.0, "slap_hit2": -1.0, "slap_hit3": -1.0, "slap_flip": -9.0, "slap_deal": -11.0,
    "slap_take": -4.0, "slap_wrong": -5.0, "slap_late": -12.0, "slap_call": -4.0, "slap_sudden": -4.0,
    "slap_out": -6.0, "slap_win": -3.0, "slap_tick": -12.0, "slap_join": -9.0, "slap_close": -6.0,
    "slap_near": -10.0,
}


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def smack(seed, body_hz, crack_hz):
    """A palm on a pile of cards on felt: a sharp skin crack, the dull body of the
    hand and table, a papery rattle of the cards under it."""
    L = 0.42
    crack = nz(L, seed, "bp", crack_hz, 0.9, attack=0.0003, tau=0.012)
    crack2 = nz(L, seed + 1, "hp", 3800.0, attack=0.0002, tau=0.006)
    body = thump(L, body_hz, body_hz * 0.45, 0.025, 0.07)
    table = filt(nz(L, seed + 2, "lp", 520.0, attack=0.0008, tau=0.06), "bp", 210.0, 1.6)
    rattle = mul(filt(white(L, seed + 3), "bp", 2400.0, 1.4), mul(env_ad(L, 0.004, 0.05), tremolo(L, 47.0, 0.7)))
    x = mix_shares((crack, 0.36), (crack2, 0.14), (body, 0.28), (table, 0.12), (rattle, 0.1))
    x = drive(x, 1.6)
    return fade_tail(reverb(x, 0.25, 0.5, 0.07, tail=0.0), 0.08)


def flick(seed, f=2600.0, L=0.12):
    """A card snapped face up: a bright tick and a short paper flutter."""
    tick = nz(L, seed, "bp", f, 1.2, attack=0.0002, tau=0.004)
    flap = mul(filt(white(L, seed + 1), "bp", 1500.0, 0.8), env_pts(L, [(0.0, 0.0), (0.006, 1.0), (0.05, 0.25), (L, 0.0)]))
    return mix_shares((tick, 0.6), (flap, 0.4))


def swish(seed, L=0.28, f0=900.0, f1=3200.0):
    w = white(L, seed)
    k = len(w)
    cut = [f0 + (f1 - f0) * (i / k) ** 0.6 for i in range(k)]
    return mul(filt(w, "bp", cut, 1.1, block=32), env_pts(L, [(0.0, 0.0), (0.12, 1.0), (L, 0.0)]))


def slap_sfx():
    s = {}
    s["slap_hit"] = smack(5101, 96.0, 1900.0)
    s["slap_hit2"] = smack(5111, 84.0, 1650.0)
    s["slap_hit3"] = smack(5121, 108.0, 2200.0)
    s["slap_flip"] = flick(5201)
    s["slap_deal"] = mix_shares((swish(5211, 0.22), 0.7), (flick(5212, 3000.0, 0.1), 0.3, 0.17))
    # The take: a riffle of cards swept in, then a bright double sting.
    L = 1.1
    take = zeros(L)
    rng = random.Random(5301)
    t = 0.0
    while t < 0.42:
        place(take, flick(rng.randint(0, 9999), rng.uniform(2200.0, 3600.0), 0.05), t, rng.uniform(0.25, 0.5) * (1.0 - t))
        t += rng.uniform(0.012, 0.03)
    place(take, swish(5302, 0.45, 600.0, 2600.0), 0.0, 0.5)
    for k, m in enumerate((84, 91)):
        place(take, bell(hz(m), 0.7, 0.3, 1.0), 0.3 + k * 0.08, 0.55)
    s["slap_take"] = fade_tail(reverb(take, 0.35, 0.4, 0.15, tail=0.0), 0.2)
    # Wrong: a two-note buzzer, square and beating.
    L = 0.5
    buzz = layer((osc(118.0, L, "square"), 0.5), (osc(124.0, L, "square"), 0.5))
    buzz = mul(lp4(buzz, 1400.0), env_pts(L, [(0.0, 0.0), (0.01, 1.0), (0.18, 0.9), (0.2, 0.2), (0.24, 0.95), (0.42, 0.8), (L, 0.0)]))
    s["slap_wrong"] = drive(buzz, 1.4)
    L = 0.3
    s["slap_late"] = mul(lp4(white(L, 5401), 900.0), env_pts(L, [(0.0, 0.0), (0.08, 1.0), (L, 0.0)]))
    # The callout stab: a brass chord on a kick and a clap.
    L = 0.9
    call = zeros(L)
    place(call, ga.brass([hz(m) for m in (55, 62, 67, 71)], 0.7, attack=0.008, tau=0.35, hold=0.04), 0.0, 0.7)
    place(call, ga.dr_kick(1.1, 0.25), 0.0, 0.6)
    place(call, ga.dr_clap(5501), 0.0, 0.4)
    s["slap_call"] = fade_tail(reverb(call, 0.45, 0.35, 0.16, tail=0.0), 0.2)
    # Sudden death: a two-tone alarm, three times.
    L = 1.5
    alarm = zeros(L)
    for k in range(3):
        for j, f in enumerate((880.0, 660.0)):
            place(alarm, tone2(f, 0.22, "square", 0.004, 0.2, hold=0.16), k * 0.48 + j * 0.24, 0.5)
    s["slap_sudden"] = fade_tail(reverb(lp4(alarm, 3200.0), 0.5, 0.4, 0.15, tail=0.0), 0.2)
    L = 1.2
    down = zeros(L)
    for k, m in enumerate((67, 63, 60, 55)):
        place(down, tone2(hz(m), 0.32, "triangle", 0.004, 0.22, hold=0.05), k * 0.15, 0.6)
    place(down, thump(0.5, 110.0, 50.0, 0.05, 0.16), 0.6, 0.6)
    s["slap_out"] = fade_tail(reverb(down, 0.4, 0.4, 0.15, tail=0.0), 0.2)
    L = 2.4
    win = zeros(L)
    for k, chord in enumerate(((60, 64, 67), (62, 65, 69), (64, 67, 72), (67, 72, 76))):
        d = 0.24 if k < 3 else 1.4
        for m in chord:
            place(win, ga.brass([hz(m)], d, attack=0.012, tau=0.4, hold=0.05), k * 0.16, 0.4)
    place(win, ga.dr_crash(5601), 0.48, 0.3)
    for k, m in enumerate((84, 88, 91, 96)):
        place(win, bell(hz(m), 1.2, 0.5, 0.8), 0.5 + k * 0.06, 0.4)
    s["slap_win"] = fade_tail(reverb(win, 0.55, 0.35, 0.22, tail=0.0), 0.3)
    # The game is over and you did not win: a warm "so close" (rising, then a
    # soft fall onto the sixth), not a sad trombone; it says "again!".
    L = 1.6
    close = zeros(L)
    for k, (m, d) in enumerate(((67, 0.18), (72, 0.18), (74, 0.22), (69, 1.0))):
        place(close, ga.brass([hz(m), hz(m - 7)], d, attack=0.01, tau=0.35, hold=0.04), k * 0.15, 0.4)
    place(close, bell(hz(81), 0.9, 0.4, 0.7), 0.45, 0.25)
    s["slap_close"] = fade_tail(reverb(close, 0.5, 0.35, 0.2, tail=0.0), 0.3)
    # A near miss (your slap was in, a hair behind): a quick falling pair of ticks.
    L = 0.35
    near = zeros(L)
    for k, m in enumerate((88, 83)):
        place(near, bell(hz(m), 0.2, 0.08, 0.9), k * 0.07, 0.6)
    s["slap_near"] = fade_tail(near, 0.08)
    s["slap_tick"] = mix_shares((nz(0.08, 5701, "bp", 3200.0, 2.0, attack=0.0002, tau=0.01), 0.6),
                                (tone2(1800.0, 0.08, "sine", 0.001, 0.02), 0.4))
    L = 0.5
    join = zeros(L)
    for k, m in enumerate((72, 79)):
        place(join, bell(hz(m), 0.4, 0.2, 0.7), k * 0.07, 0.6)
    s["slap_join"] = fade_tail(join, 0.1)
    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD[k])
    return s


# == Music ===================================================================

def _funk(song, bars, prog, CH, hats16=True, bass_pat=None, stab_steps=(2, 7, 10)):
    for bar in range(bars):
        root, chord = CH[prog[bar % len(prog)]]
        song.hit("kick", ga.dr_kick(1.0, 0.22), bar, (0, 6, 8, 11) if bar % 2 else (0, 8, 10))
        song.hit("snare", ga.dr_snare(0.9, 0.14), bar, (4, 12))
        song.hit("clap", ga.dr_clap(), bar, (4, 12) if bar % 4 != 3 else (4, 12, 14, 15), vel=(1.0, 0.9, 0.6, 0.8))
        song.hit("hats", ga.dr_hat(), bar, list(range(16)) if hats16 else (2, 6, 10, 14), vel=(0.5, 0.25, 0.9, 0.25), swing=0.08)
        if bar % 4 == 0:
            song.hit("crash", ga.dr_crash(), bar, (0,))
        song.bass("bass", bar, root, bass_pat, ga.sy_bass, kind="square", cut=900.0, env_amt=3.5, sub=0.8, drive_amt=1.6)
        for st in stab_steps:
            song.add("stab", song.pos(bar, st), ga.sy_stab(tuple(hz(m) for m in chord), song.dur(1.5)), 0.9)


def track_play():
    """Table-slapping funk: claps on every backbeat, a slap bass, brass stabs; E minor, 116 bpm."""
    song = ga.Song("slap_loop", 116, 8, "E minor")
    CH = {"Em7": (28, (59, 62, 64, 67)), "A7": (33, (57, 61, 64, 67)), "Cmaj7": (36, (59, 60, 64, 67)),
          "B7": (35, (59, 63, 66, 69))}
    prog = ["Em7", "Em7", "A7", "Em7", "Cmaj7", "A7", "Em7", "B7"]
    pat = [(0, 2, 0), (3, 1, 12), (4, 2, 0), (7, 1, 10), (8, 2, 0), (10, 1, 7), (11, 1, 10), (12, 2, 12), (14, 2, 7)]
    _funk(song, 8, prog, CH, True, pat)
    lead = melody("E5:2 G5:2 A5:1 B5:3 r:2 D6:2 B5:4 | A5:2 G5:2 E5:4 r:8 | "
                  "G5:2 A5:2 C#6:2 E6:2 D6:2 C#6:2 A5:4 | B5:6 r:10 | "
                  "E5:2 G5:2 A5:1 B5:3 r:2 D6:2 E6:4 | G6:2 E6:2 D6:4 B5:8 | "
                  "C6:2 B5:2 A5:2 G5:2 E5:4 G5:4 | F#5:4 A5:4 B5:8")
    song.notes("lead", 0, lead, ga.sy_lead, shape="square", vib=0.004, cut=3600.0)
    levels = {"kick": -12.0, "snare": -18.0, "clap": -15.0, "hats": -22.0, "crash": -25.0, "bass": -11.5,
              "stab": -17.0, "lead": -16.0}
    sends = {"clap": {"verb": 0.25}, "stab": {"verb": 0.2}, "lead": {"echo:3": 0.25, "verb": 0.18}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.35, "stab": 0.4}, target=MUSIC_LUFS - 1.0)


def track_sudden():
    """Sudden death: the same funk, faster and in F# minor, with a pulsing alarm line; 136 bpm."""
    song = ga.Song("slap_sudden_loop", 136, 8, "F# minor")
    CH = {"F#m7": (30, (61, 64, 66, 69)), "D7": (38, (60, 62, 66, 69)), "E7": (40, (62, 64, 68, 71)),
          "C#7": (37, (61, 65, 68, 71))}
    prog = ["F#m7", "F#m7", "D7", "E7", "F#m7", "D7", "E7", "C#7"]
    pat = [(st, 1, 12 if st % 4 == 2 else 0) for st in range(0, 16)]
    _funk(song, 8, prog, CH, True, pat, (2, 6, 10, 14))
    for bar in range(8):
        root, chord = CH[prog[bar]]
        for st in range(0, 16, 4):
            song.add("pulse", song.pos(bar, st), ga.sy_chip(hz(chord[3] + 12), song.dur(1.0)), 0.6)
    song.add("fx", song.pos(6), ga.fx_riser(song.dur(32)))
    levels = {"kick": -11.0, "snare": -17.0, "clap": -15.0, "hats": -21.0, "crash": -24.0, "bass": -11.0,
              "stab": -16.5, "pulse": -22.0, "fx": -23.0}
    sends = {"clap": {"verb": 0.2}, "stab": {"verb": 0.18}, "pulse": {"echo:3": 0.3}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.4, "stab": 0.4}, target=MUSIC_LUFS)


def track_menu():
    """Back-room lounge: brushed drums, upright bass, Rhodes; A minor, 92 bpm."""
    song = ga.Song("slap_menu_loop", 92, 8, "A minor")
    CH = {"Am9": (33, (55, 59, 60, 64)), "Dm9": (38, (57, 60, 64, 65)), "G13": (31, (57, 59, 64, 65)),
          "Cmaj9": (36, (55, 59, 62, 64)), "E7": (40, (56, 59, 62, 64))}
    prog = ["Am9", "Dm9", "G13", "Cmaj9", "Am9", "Dm9", "E7", "E7"]
    walk = [(0, 3, 0), (4, 3, 7), (8, 3, 12), (12, 3, 10)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.8, 0.22), bar, (0, 10))
        song.hit("snare", ga.dr_snare(0.6, 0.1), bar, (4, 12), vel=(0.6, 0.7))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.6, 0.2, 0.75, 0.3), swing=0.16)
        song.bass("bass", bar, root, walk, ga.sy_bass, kind="round", cut=520.0, env_amt=1.5, sub=0.9, drive_amt=1.0)
        for st, ln, v in ((0, 3, 0.9), (6, 2, 0.6), (10, 3, 0.75)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.012 * k), ga.sy_ep(hz(m), song.dur(ln)), v)
    lead = melody("E5:3 C5:1 A4:4 r:4 B4:2 C5:2 | D5:3 F5:1 A5:4 G5:4 F5:4 | E5:2 D5:2 B4:4 G4:8 | "
                  "C5:2 E5:2 G5:4 B5:8 | A5:3 E5:1 C5:4 r:4 E5:2 A5:2 | F5:3 D5:1 A4:8 r:4 | "
                  "G#4:2 B4:2 D5:2 E5:2 G#5:8 | B5:8 r:8")
    song.notes("vib", 0, lead, bell, tau=0.35, bright=0.6)
    levels = {"kick": -17.0, "snare": -22.0, "shaker": -23.0, "bass": -13.0, "ep": -17.0, "vib": -15.0}
    sends = {"vib": {"echo:3": 0.25, "verb": 0.35}, "ep": {"verb": 0.25}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "ep": 0.2}, target=MUSIC_LUFS - 3.0)


TRACKS = {"slap_loop": track_play, "slap_sudden_loop": track_sudden, "slap_menu_loop": track_menu}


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
    rows = []
    for nm, x in slap_sfx().items():
        write_wav(os.path.join(ROOT, "sfx", nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    jobs = list(TRACKS) + ["sfx"]
    if len(sys.argv) > 1:
        jobs = [j for j in jobs if j in sys.argv[1:]]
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
