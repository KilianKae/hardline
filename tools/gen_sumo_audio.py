#!/usr/bin/env python3
"""Synthesizes Edgeline's (sumo marbles) sound effects (44.1 kHz) and its two
music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV.

Run from the project root:  python3 tools/gen_sumo_audio.py
Then check levels / loops:  python3 tools/check_audio.py sumo_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py and the report rows of
tools/gen_race_audio.py (both imported; their generation only runs under
their own __main__ guards). Rolling, landing and falling are Dropline's.
"""
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
import gen_race_audio as gr  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, zeros, fit, mul, place, layer, curve, env_ad, env_pts,
    osc, filt, lp4, drive, echo, reverb, master_to, write_wav, nz, thump, bell, chip, crackle, enorm,
    fade_tail, melody, brass,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots (relative to SHOT_LUFS, the same scale as the other games).
LOUD_SUMO = {
    "sumo_dash": -7.0, "sumo_ram": -3.0, "sumo_knock": -6.0, "sumo_boing": -6.0, "sumo_out": -5.0,
    "sumo_go": -4.0, "sumo_round": -5.0, "sumo_win": -3.0, "sumo_champ": -1.0, "sumo_lose": -6.0,
}


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def sumo_sfx():
    s = {}
    # Dash: a short air whoosh with a rising body.
    L = 0.32
    sweep = curve(L, [(0.0, 500.0), (0.12, 2600.0), (L, 1800.0)])
    whoosh = nz(L, 2801, "bp", sweep, 1.2, attack=0.01, tau=0.12)
    body = mul(osc(curve(L, [(0.0, 140.0), (0.1, 260.0), (L, 220.0)]), shape="triangle"), env_ad(L, 0.005, 0.08))
    s["sumo_dash"] = fade_tail(fit(mix_shares((whoosh, 0.7), (body, 0.3)), L), 0.06)

    # Ram: a heavy glass-on-glass crack with a low boom under it.
    L = 0.6
    ring = layer((bell(1900.0, L, 0.08, 0.9), 1.0), (bell(3050.0, L, 0.05, 0.7), 0.6), (bell(1220.0, L, 0.14, 0.6), 0.6))
    crack = filt(nz(0.05, 2811, "hp", 2200.0, tau=0.006), "lp", 11000.0)
    boom = thump(L, 180.0, 48.0, 0.03, 0.16)
    s["sumo_ram"] = fade_tail(fit(drive(mix_shares((ring, 0.4), (crack, 0.25), (boom, 0.35)), 1.4), L), 0.08)

    # Knock: a lighter clack (no ram).
    L = 0.3
    ring = layer((bell(2400.0, L, 0.05, 0.8), 1.0), (bell(3700.0, L, 0.035, 0.6), 0.5))
    click = filt(nz(0.025, 2821, "hp", 2800.0, tau=0.003), "lp", 12000.0)
    s["sumo_knock"] = fade_tail(fit(mix_shares((ring, 0.6), (click, 0.25), (thump(L, 380.0, 220.0, 0.006, 0.02), 0.15)), L), 0.05)

    # Bumper: a springy rubber boing (pitch wobble down).
    L = 0.5
    wob = [f * (1.0 + 0.08 * ga.math.sin(ga.TAU * 18.0 * i / ga.RATE)) for i, f in
           enumerate(curve(L, [(0.0, 520.0), (0.05, 330.0), (L, 260.0)]))]
    tone = mul(layer((osc(wob), 1.0), (osc([2.0 * v for v in wob], shape="triangle"), 0.3)), env_ad(L, 0.002, 0.16))
    s["sumo_boing"] = fade_tail(fit(mix_shares((tone, 0.8), (thump(L, 160.0, 90.0, 0.01, 0.05), 0.2)), L), 0.06)

    # Out: a falling whistle, then a far soft thud into the clouds.
    L = 1.3
    wf = curve(L, [(0.0, 1600.0), (1.0, 260.0), (L, 220.0)])
    whistle = mul(layer((osc(wf), 1.0), (osc([v * 1.5 for v in wf], shape="triangle"), 0.25)),
                  env_pts(L, [(0.0, 0.0), (0.04, 1.0), (0.8, 0.5), (1.05, 0.0), (L, 0.0)]))
    poof = zeros(L)
    place(poof, nz(0.28, 2831, "lp", 600.0, attack=0.02, tau=0.1), 1.0, 1.0)
    s["sumo_out"] = fade_tail(mix_shares((whistle, 0.65), (poof, 0.35)), 0.1)

    # Go: a gong-ish strike with a bright edge.
    L = 1.2
    gong = layer((bell(196.0, L, 0.6, 0.6), 1.0), (bell(293.7, L, 0.45, 0.5), 0.6), (bell(587.3, L, 0.25, 0.8), 0.4))
    strike = thump(L, 120.0, 70.0, 0.02, 0.1)
    s["sumo_go"] = fade_tail(fit(reverb(mix_shares((gong, 0.7), (strike, 0.3)), 0.5, 0.4, 0.25, tail=0.3), L), 0.15)

    # Round won (by someone): a short three-note rise.
    def ding(f, d):
        return layer((bell(f, d, 0.3, 0.7), 1.0), (chip(f * 2.0, d, 0.25, 0.05), 0.2))
    L = 1.0
    rd = zeros(L)
    for t, f in ((0.0, 587.33), (0.09, 739.99), (0.18, 880.0)):
        place(rd, ding(f, 0.55), t, 0.85)
    s["sumo_round"] = fade_tail(fit(reverb(rd, 0.45, 0.4, 0.25, tail=0.3), L), 0.12)

    # Match won: arpeggio and a held brass chord.
    L = 1.8
    fin = zeros(L)
    for t, f in ((0.0, 587.33), (0.08, 739.99), (0.16, 880.0), (0.24, 1174.66)):
        place(fin, ding(f, 0.6), t, 0.8)
    place(fin, brass((293.66, 440.0, 587.33, 880.0), 1.3, attack=0.03, tau=0.6, hold=0.4, bright=3000.0), 0.32, 0.7)
    s["sumo_win"] = fade_tail(fit(reverb(fin, 0.6, 0.35, 0.25, tail=0.4), L), 0.12)

    # You won the match: a gong, a climbing run, a held major chord and a
    # cheer swelling under it (round 4: the win moment).
    L = 2.8
    champ = zeros(L)
    place(champ, layer((bell(196.0, 1.6, 0.7, 0.6), 1.0), (bell(392.0, 1.4, 0.5, 0.6), 0.6), (thump(0.6, 110.0, 60.0, 0.02, 0.12), 0.8)), 0.0, 0.8)
    for t, f in ((0.10, 587.33), (0.18, 739.99), (0.26, 880.0), (0.34, 1174.66), (0.42, 1479.98)):
        place(champ, ding(f, 0.7), t, 0.75)
    place(champ, brass((293.66, 369.99, 440.0, 587.33, 880.0), 2.0, attack=0.04, tau=0.9, hold=0.9, bright=3400.0), 0.5, 0.8)
    cheer = mul(nz(2.2, 2841, "bp", 1500.0, 0.8, attack=0.35, tau=0.9),
                [0.75 + 0.25 * ga.math.sin(ga.TAU * 7.0 * i / ga.RATE) for i in range(int(2.2 * ga.RATE))])
    place(champ, cheer, 0.45, 0.35)
    s["sumo_champ"] = fade_tail(fit(reverb(champ, 0.6, 0.35, 0.25, tail=0.4), L), 0.2)

    # You lost (the round or the match): a soft falling three-note sigh.
    L = 1.2
    lose = zeros(L)
    for t, f in ((0.0, 440.0), (0.16, 369.99), (0.34, 293.66)):
        place(lose, layer((bell(f, 0.7, 0.35, 0.5), 1.0), (osc(curve(0.6, [(0.0, f), (0.6, f * 0.97)]), shape="triangle"), 0.25)), t, 0.8)
    place(lose, thump(0.4, 120.0, 70.0, 0.01, 0.1), 0.34, 0.4)
    s["sumo_lose"] = fade_tail(fit(reverb(lose, 0.45, 0.4, 0.25, tail=0.3), L), 0.15)

    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD_SUMO[k])
    return s


def track_fight():
    """Stomping arena loop, D minor, 118 bpm, 8 bars: taiko-ish toms and a
    heavy half-time groove under a plucked riff."""
    song = ga.Song("sumo_loop", 118, 8, "D minor")
    CH = {"Dm": (38, (57, 62, 65)), "Bb": (34, (58, 62, 65)), "C": (36, (55, 60, 64)), "A": (33, (57, 61, 64)),
          "Gm": (43, (55, 58, 62)), "F": (41, (57, 60, 65))}
    prog = ["Dm", "Dm", "Bb", "C", "Dm", "Gm", "Bb", "A"]
    stomp = [(0, 3, 0), (3, 1, 0), (6, 2, 12), (8, 3, 0), (11, 1, 0), (14, 2, 7)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.9, 0.32), bar, (0, 3, 8, 11))
        song.hit("snare", ga.dr_clap(), bar, (4, 12))
        song.hit("toms", ga.dr_tom(98.0), bar, (6, 14) if bar % 2 else (14,), vel=(0.9,))
        song.hit("toms", ga.dr_tom(73.0), bar, (7, 15) if bar % 2 else (15,), vel=(0.8,))
        song.hit("hats", ga.dr_hat(), bar, list(range(0, 16, 2)), vel=(0.7, 0.45))
        if bar % 4 == 0:
            song.hit("crash", ga.dr_crash(), bar, (0,))
        song.bass("bass", bar, root, stomp, ga.sy_bass, kind="saw", cut=520.0, env_amt=2.8, sub=0.9, drive_amt=1.5)
        song.arp("arp", bar, chord, (0, 2, 1, 2, 0, 2, 1, 2), ga.sy_pluck, rate=2.0, octave=12,
                 vel=(1.0, 0.6, 0.8, 0.6), bright=3000.0, decay=0.1, shape="saw", q=1.0)
        ga._pad(song, bar, chord, 1, cut=1200.0, attack=0.25, release=0.4)
    ga._fill(song, 3, "toms")
    ga._fill(song, 7, "toms")
    song.add("fx", song.pos(7), ga.fx_riser(song.dur(16)))
    lead = melody("D5:4 F5:2 A5:2 G5:4 F5:4 | E5:4 D5:4 A4:8 | "
                  "D5:2 F5:2 Bb5:4 A5:4 G5:4 | G5:4 E5:4 C5:8 | "
                  "D5:4 F5:2 A5:2 D6:4 C6:4 | Bb5:4 A5:4 G5:8 | "
                  "F5:2 G5:2 Bb5:4 A5:4 F5:4 | E5:4 C#5:4 E5:4 A5:4")
    song.notes("lead", 0, lead, ga.sy_lead)
    levels = {"kick": -12.0, "snare": -16.5, "toms": -15.5, "hats": -23.0, "crash": -25.0,
              "bass": -12.5, "arp": -19.0, "pad": -21.0, "lead": -15.5, "fx": -24.0}
    sends = {"snare": {"verb": 0.3}, "lead": {"echo:3": 0.25, "verb": 0.2}, "arp": {"echo:3": 0.25},
             "pad": {"verb": 0.25}, "toms": {"verb": 0.3}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.25, "pad": 0.5, "arp": 0.3})


def track_menu():
    """Easy menu loop, F major, 96 bpm, 8 bars: electric piano and soft lead."""
    song = ga.Song("sumo_menu_loop", 96, 8, "F major")
    CH = {"F": (41, (57, 60, 65)), "Dm": (38, (57, 62, 65)), "Bb": (46, (58, 62, 65)), "C": (36, (55, 60, 64)),
          "Am": (45, (57, 60, 64)), "Gm": (43, (55, 58, 62))}
    prog = ["F", "Dm", "Bb", "C", "F", "Am", "Gm", "C"]
    walk = [(0, 4, 0), (6, 2, 7), (8, 4, 0), (12, 2, 12), (14, 2, 7)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(1.0, 0.25), bar, (0, 10))
        song.hit("snare", ga.dr_snare(1.0, 0.14), bar, (8,))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.5, 0.2, 0.6, 0.25), swing=0.12)
        song.bass("bass", bar, root, walk, ga.sy_bass, kind="round", cut=600.0, env_amt=2.0, sub=0.8, drive_amt=1.1)
        song.arp("arp", bar, chord, (0, 1, 2, 1), ga.sy_pluck, rate=1.0, octave=12,
                 vel=(0.9, 0.6, 0.75, 0.6), bright=2800.0, decay=0.18, shape="triangle", q=0.8)
        ga._pad(song, bar, chord, 1, cut=1400.0, attack=0.35, release=0.6)
    lead = melody("A5:6 G5:2 F5:4 C5:4 | D5:8 r:8 | D5:4 F5:4 Bb5:4 A5:4 | G5:12 r:4 | "
                  "A5:6 C6:2 A5:4 F5:4 | E5:8 C5:8 | D5:4 Bb4:4 D5:4 G5:4 | E5:12 r:4")
    song.notes("lead", 0, lead, ga.sy_soft)
    song.notes("bells", 4, [nt for nt in lead if nt[0] >= 64], bell, transpose=12)
    levels = {"kick": -13.5, "snare": -18.0, "shaker": -23.0, "bass": -13.0, "arp": -18.0, "pad": -19.5,
              "lead": -15.0, "bells": -23.0}
    sends = {"snare": {"verb": 0.3}, "lead": {"echo:3": 0.3, "verb": 0.3}, "arp": {"echo:3": 0.3},
             "pad": {"verb": 0.3}, "bells": {"verb": 0.4}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4})


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    rows = []
    for nm, x in sumo_sfx().items():
        write_wav(os.path.join(ROOT, "sfx", nm + ".wav"), x, ga.RATE)
        rows.append(gr.report_row(nm, x, ga.RATE, False))
    saved = ga.RATE
    ga.RATE = MUSIC_RATE
    try:
        for make in (track_fight, track_menu):
            song, m = make()
            write_wav(os.path.join(ROOT, "music", song.name + ".wav"), m, MUSIC_RATE, loop=True)
            rows.append(gr.report_row(song.name, m, MUSIC_RATE, True))
    finally:
        ga.RATE = saved
    print("%-22s %6s %7s %7s %7s" % ("file", "len s", "peak", "L200", "I"))
    for name, ln, pk, l200, integ, loop in rows:
        print("%-22s %6.2f %7.2f %7.2f %7s%s" % (name, ln, pk, l200, "%.2f" % integ if integ is not None else "-",
                                                 "  loop" if loop else ""))
    print("%d files written in %.1f s" % (len(rows), time.time() - t0))


if __name__ == "__main__":
    main()
