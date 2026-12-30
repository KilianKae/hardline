#!/usr/bin/env python3
"""Synthesizes Beltline's sound effects (assets/sfx/bl_*.wav, 44.1 kHz) and its
two music loops (assets/music/bl_*.wav, 32 kHz with a loop chunk).

Run from the project root:  python3 tools/gen_belt_audio.py [bl_loop|bl_menu_loop|sfx]
Then check levels / loops:  python3 tools/check_audio.py bl_

Pure standard library on the toolkit of tools/gen_audio.py. A factory floor:
relays, stamps, small motors and dry little guns; the music is a slow machine
groove (press on two and four, a ticking conveyor, a bass that keeps going).
"""
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, zeros, mul, place, env_ad, env_pts, white, osc, filt, lp4, drive,
    reverb, master_to, write_wav, nz, thump, tone2, bell, enorm, fade_tail, hz, melody, layer, curve, lin2db,
    loud_max, loud_integrated,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")
LOUD = {"bl_gun": -9.0, "bl_pew": -10.0, "bl_ram": -4.0, "bl_zap": -6.0, "bl_pop": -6.0, "bl_wreck": -2.0, "bl_boom": 1.0,
        "bl_place": -6.0, "bl_belt": -12.0, "bl_remove": -9.0, "bl_no": -10.0, "bl_spawn": -9.0, "bl_scrap": -8.0,
        "bl_charge": -3.0, "bl_alarm": -4.0, "bl_core": -4.0, "bl_join": -8.0, "bl_start": -4.0, "bl_win": -1.0, "bl_lose": -4.0}


def mix(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def note(m, L, shape="saw", tau=0.3, cut=2400.0, attack=0.004):
    return lp4(mul(osc(hz(m), L, shape), env_ad(L, attack, tau)), cut)


def sfx():
    s = {}
    L = 0.12
    s["bl_gun"] = fade_tail(mix((nz(L, 9101, "bp", 2300.0, 0.9, attack=0.0002, tau=0.014), 0.6), (thump(L, 260.0, 90.0, 0.01, 0.03), 0.4)), 0.03)
    L = 0.16
    s["bl_pew"] = fade_tail(mix((mul(osc(curve(L, [(0, 1500.0), (L, 420.0)], "exp"), L, "square", duty=0.3), env_ad(L, 0.001, 0.035)), 0.6), (nz(L, 9102, "hp", 3000.0, attack=0.0002, tau=0.01), 0.4)), 0.04)
    L = 0.6
    s["bl_ram"] = fade_tail(reverb(drive(mix((thump(L, 170.0, 42.0, 0.02, 0.13), 0.65), (nz(L, 9103, "bp", 700.0, 0.8, tau=0.06), 0.35)), 1.6), 0.3, 0.4, 0.12, tail=0.0), 0.15)
    L = 0.45
    x = zeros(L)
    place(x, ga.crackle(L, 9104, 34, 0.0, 0.3, 2200.0, 8000.0, dur=0.008), 0.0, 0.8)
    place(x, mul(osc(curve(L, [(0, 180.0), (L, 95.0)], "exp"), L, "saw"), env_ad(L, 0.001, 0.1)), 0.0, 0.35)
    s["bl_zap"] = fade_tail(drive(x, 1.4), 0.1)
    L = 0.5
    s["bl_pop"] = fade_tail(reverb(mix((thump(L, 210.0, 60.0, 0.015, 0.07), 0.5), (nz(L, 9105, "bp", 1500.0, 0.7, tau=0.05), 0.35), (bell(hz(83), L, 0.09, 0.7), 0.15, 0.02)), 0.3, 0.4, 0.15, tail=0.0), 0.15)
    L = 1.0
    x = mix((thump(L, 130.0, 36.0, 0.03, 0.2), 0.5), (nz(L, 9106, "lp", 1800.0, tau=0.16), 0.35))
    for k in range(6):
        place(x, enorm(bell(hz(66 + (k * 5) % 13), 0.3, 0.05, 0.8), 0.07), 0.08 + k * 0.07)
    s["bl_wreck"] = fade_tail(reverb(drive(x, 1.4), 0.45, 0.4, 0.18, tail=0.0), 0.25)
    L = 2.8
    x = mix((thump(L, 110.0, 26.0, 0.05, 0.6), 0.55), (nz(L, 9107, "lp", 1300.0, tau=0.6), 0.35))
    place(x, enorm(ga.crackle(2.2, 9108, 60, 0.0, 1.8, 900.0, 5000.0, dur=0.02), 0.2), 0.15)
    s["bl_boom"] = fade_tail(reverb(drive(x, 1.6), 0.7, 0.4, 0.3, tail=0.0), 0.8)
    # Building: a stamp and a ratchet click.
    L = 0.4
    x = mix((thump(L, 190.0, 75.0, 0.01, 0.06), 0.5), (nz(L, 9109, "bp", 1900.0, 1.2, tau=0.02), 0.3))
    place(x, enorm(bell(hz(79), 0.25, 0.05, 0.7), 0.2), 0.05)
    s["bl_place"] = fade_tail(x, 0.1)
    L = 0.08
    s["bl_belt"] = fade_tail(mix((nz(L, 9110, "bp", 2600.0, 2.0, attack=0.0002, tau=0.012), 0.6), (tone2(640.0, L, "square", 0.0005, 0.012), 0.4)), 0.02)
    L = 0.3
    s["bl_remove"] = fade_tail(mix((mul(osc(curve(L, [(0, 700.0), (L, 160.0)], "exp"), L, "saw"), env_ad(L, 0.002, 0.08)), 0.5), (nz(L, 9111, "bp", 1400.0, 1.0, tau=0.05), 0.5)), 0.08)
    L = 0.22
    x = zeros(L)
    for k in range(2):
        place(x, tone2(hz(52), 0.09, "square", 0.002, 0.03), k * 0.09, 0.7)
    s["bl_no"] = fade_tail(lp4(x, 1800.0), 0.03)
    L = 0.55
    x = zeros(L)
    for k, m in enumerate((60, 67, 72)):
        place(x, note(m, 0.25, "square", 0.05, 2600.0), k * 0.06, 0.5)
    place(x, enorm(nz(0.3, 9112, "bp", 900.0, 1.5, attack=0.05, tau=0.1), 0.15))
    s["bl_spawn"] = fade_tail(x, 0.15)
    L = 0.35
    s["bl_scrap"] = fade_tail(mix((bell(hz(86), L, 0.08, 0.8), 0.5), (bell(hz(93), L - 0.05, 0.08, 0.7), 0.35, 0.05), (nz(L, 9113, "hp", 5000.0, tau=0.012), 0.15)), 0.08)
    L = 1.5
    x = zeros(L)
    for k, m in enumerate((50, 50, 57, 62)):
        place(x, note(m, 0.9 if k == 3 else 0.22, "saw", 0.45 if k == 3 else 0.1, 2200.0), [0, 0.14, 0.28, 0.42][k], 0.6)
        place(x, ga.dr_kick(0.9, 0.2), [0, 0.14, 0.28, 0.42][k], 0.6)
    s["bl_charge"] = fade_tail(reverb(drive(x, 1.3), 0.5, 0.4, 0.2, tail=0.0), 0.3)
    L = 1.1
    x = zeros(L)
    for k in range(3):
        place(x, lp4(mul(osc(curve(0.3, [(0, hz(69)), (0.3, hz(64))], "exp"), 0.3, "saw"), env_pts(0.3, [(0, 0), (0.02, 1), (0.24, 0.8), (0.3, 0)])), 2000.0), k * 0.34, 0.6)
    s["bl_alarm"] = fade_tail(reverb(x, 0.4, 0.4, 0.18, tail=0.0), 0.15)
    L = 0.7
    s["bl_core"] = fade_tail(reverb(mix((bell(hz(45), L, 0.25, 0.9), 0.5), (thump(L, 120.0, 45.0, 0.02, 0.1), 0.5)), 0.4, 0.4, 0.2, tail=0.0), 0.2)
    L = 0.5
    s["bl_join"] = fade_tail(mix((note(67, L, "square", 0.08), 0.5), (note(74, L - 0.1, "square", 0.1), 0.5, 0.1)), 0.12)
    L = 1.8
    x = zeros(L)
    for k, m in enumerate((45, 52, 57, 64, 69)):
        place(x, note(m, 1.2, "saw", 0.5, 1800.0 + 300 * k, 0.02), k * 0.09, 0.45)
    place(x, ga.dr_kick(1.0, 0.3), 0.0, 0.8)
    place(x, ga.dr_snare(0.9, 0.16), 0.45, 0.5)
    s["bl_start"] = fade_tail(reverb(x, 0.55, 0.4, 0.22, tail=0.0), 0.4)
    L = 3.4
    x = zeros(L)
    for k, ch in enumerate(([57, 61, 64], [62, 66, 69], [64, 68, 71], [57, 64, 69, 73])):
        at = k * 0.32
        for m in ch:
            place(x, note(m, 0.3 if k < 3 else 2.2, "saw", 0.2 if k < 3 else 0.9, 3400.0, 0.008), at, 0.35)
        place(x, ga.dr_kick(1.0, 0.3), at, 0.7)
    place(x, ga.dr_crash(), 0.96, 0.45)
    s["bl_win"] = fade_tail(reverb(x, 0.6, 0.35, 0.28, tail=0.0), 0.6)
    L = 2.6
    x = zeros(L)
    for k, m in enumerate((57, 53, 50, 45)):
        place(x, note(m, 0.5 if k < 3 else 1.4, "saw", 0.3 if k < 3 else 0.8, 1300.0, 0.01), k * 0.34, 0.6)
    s["bl_lose"] = fade_tail(reverb(x, 0.55, 0.4, 0.25, tail=0.0), 0.5)
    return {k: master_to(v, SHOT_LUFS + LOUD[k]) for k, v in s.items()}


CH = {"Dm": (38, (57, 62, 65, 69)), "Bb": (34, (58, 62, 65, 70)), "F": (41, (57, 60, 65, 69)), "C": (36, (55, 60, 64, 67)),
      "Gm": (43, (55, 58, 62, 67)), "A": (33, (57, 61, 64, 69))}


def track_game():
    """The line at work: D minor, 104 bpm, a stamp on 2 and 4, conveyor ticks."""
    song = ga.Song("bl_loop", 104, 16, "D minor")
    prog = ["Dm", "Dm", "Bb", "C", "Dm", "Dm", "Gm", "A", "Dm", "F", "Bb", "C", "Gm", "Bb", "A", "A"]
    for bar in range(16):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.85, 0.28), bar, (0, 6, 8) if bar % 4 != 3 else (0, 6, 8, 14))
        song.hit("snare", ga.dr_snare(0.8, 0.12), bar, (4, 12))
        song.hit("hats", ga.dr_hat(), bar, tuple(range(0, 16, 2)), vel=(0.5, 0.25))
        song.bass("bass", bar, root, [(0, 2, 0), (3, 1, 0), (6, 2, 12), (8, 2, 0), (11, 1, 7), (14, 2, 10)], ga.sy_bass, kind="saw", cut=520.0, env_amt=1.6, sub=0.9, drive_amt=1.2)
        for st in range(0, 16):
            if (st * 5 + bar) % 8 in (0, 3, 6):
                song.add("tick", song.pos(bar, st), ga.sy_pluck(hz(chord[(st + bar) % 4] + 12), song.dur(1), bright=2600.0, decay=0.07), 0.5)
        ga._pad(song, bar, chord, 1, cut=1000.0, attack=0.4, release=0.6)
    lead = melody("r:16 | r:16 | D5:6 F5:2 E5:4 C5:4 | D5:12 r:4 | r:16 | A4:4 D5:4 F5:6 E5:2 | D5:8 Bb4:8 | C#5:12 r:4 | "
                  "F5:6 E5:2 D5:4 A4:4 | C5:12 r:4 | D5:6 F5:2 G5:4 F5:4 | E5:12 r:4 | D5:4 Bb4:4 G4:8 | F5:6 E5:2 D5:8 | E5:8 C#5:8 | A4:12 r:4")
    song.notes("lead", 0, lead, ga.sy_soft)
    levels = {"kick": -15.0, "snare": -19.0, "hats": -27.0, "bass": -14.5, "tick": -22.0, "pad": -23.0, "lead": -20.0}
    sends = {"lead": {"echo:3": 0.25, "verb": 0.35}, "tick": {"echo:3": 0.2}, "pad": {"verb": 0.35}, "snare": {"verb": 0.2}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.3, "pad": 0.4, "tick": 0.2}, target=MUSIC_LUFS - 4.0)


def track_menu():
    """Night shift: the same shop, idling. D minor, 84 bpm."""
    song = ga.Song("bl_menu_loop", 84, 8, "D minor")
    prog = ["Dm", "Bb", "F", "C", "Dm", "Bb", "Gm", "A"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.6, 0.3), bar, (0, 8))
        song.hit("hats", ga.dr_hat(), bar, (4, 10, 12), vel=(0.35, 0.25))
        song.bass("bass", bar, root, [(0, 6, 0), (8, 4, 0), (12, 4, 7)], ga.sy_bass, kind="round", cut=400.0, env_amt=1.0, sub=0.9, drive_amt=1.0)
        for st in range(0, 16, 2):
            song.add("tick", song.pos(bar, st), ga.sy_pluck(hz(chord[(st // 2 * 3) % 4] + 12), song.dur(2), bright=2000.0, decay=0.16), 0.5)
        ga._pad(song, bar, chord, 1, cut=950.0, attack=0.8, release=1.0)
    lead = melody("r:16 | D5:8 F5:8 | A4:12 r:4 | G4:8 C5:8 | r:16 | D5:8 Bb4:8 | G4:8 A4:8 | C#5:12 r:4")
    song.notes("lead", 0, lead, ga.sy_soft)
    levels = {"kick": -18.0, "hats": -28.0, "bass": -15.0, "tick": -20.0, "pad": -19.0, "lead": -19.0}
    sends = {"lead": {"echo:3": 0.3, "verb": 0.45}, "tick": {"echo:3": 0.2, "verb": 0.25}, "pad": {"verb": 0.35}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "tick": 0.25}, target=MUSIC_LUFS - 4.0)


TRACKS = {"bl_loop": track_game, "bl_menu_loop": track_menu}


def job(name):
    if name in TRACKS:
        saved = ga.RATE
        ga.RATE = MUSIC_RATE
        try:
            _song, x = TRACKS[name]()
            write_wav(os.path.join(ROOT, "music", name + ".wav"), x, MUSIC_RATE, loop=True)
            return ["%-14s %6.2f s  %7.2f LUFS" % (name, len(x) / MUSIC_RATE, loud_integrated(x, MUSIC_RATE))]
        finally:
            ga.RATE = saved
            ga._ICACHE.clear()
    rows = []
    for nm, x in sfx().items():
        write_wav(os.path.join(ROOT, "sfx", nm + ".wav"), x, ga.RATE)
        rows.append("%-14s %6.2f s  peak %6.2f  L200 %6.2f" % (nm, len(x) / ga.RATE, lin2db(max(abs(v) for v in x)), loud_max(x, 0.2, ga.RATE)))
    return rows


if __name__ == "__main__":
    import multiprocessing
    jobs = [j for j in ["bl_loop", "bl_menu_loop", "sfx"] if len(sys.argv) < 2 or j in sys.argv[1:]]
    with multiprocessing.Pool(len(jobs)) as pool:
        for rows in pool.map(job, jobs):
            print("\n".join(rows))
