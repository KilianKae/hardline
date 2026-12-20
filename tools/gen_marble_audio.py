#!/usr/bin/env python3
"""Synthesizes Dropline's (marble racing) sound effects (44.1 kHz) and its race
music loop (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV.

Run from the project root:  python3 tools/gen_marble_audio.py
Then check levels / loops:  python3 tools/check_audio.py marble_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py and the loop mastering of
tools/gen_race_audio.py (both imported; their generation only runs under
their own __main__ guards). The countdown beeps are Skidline's.
"""
import math
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
import gen_race_audio as gr  # noqa: E402
from gen_audio import (  # noqa: E402
    TAU, SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, n, zeros, fit, mul, place, layer, curve, env_ad, env_pts,
    osc, filt, lp4, drive, echo, reverb, master_to, write_wav, norm, nz, thump, bell, chip, crackle, enorm,
    fade_tail, tremolo, hz, melody, brass,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots (relative to SHOT_LUFS, the same scale as the other games).
LOUD_MARBLE = {
    "marble_roll_loop": -10.0, "marble_knock": -5.0, "marble_land": -8.0, "marble_fall": -7.0,
    "marble_respawn": -9.0, "marble_checkpoint": -7.0, "marble_finish": -4.0,
    "marble_win": -3.0, "marble_close": -11.0,
}
gr.LOUD_RACE.update(LOUD_MARBLE)  # gr.master_loop looks its targets up there


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def roll_loop():
    """A heavy glass ball on stone: low rumble with slow grain (periodic in 1 s)
    plus soft ticks of the surface texture at 24 Hz; game code raises pitch with speed."""
    def build(T):
        N = n(T)
        rumble = lp4(gr.pnoise(1.0, 901), 240.0)
        grain = filt(gr.pnoise(1.0, 902), "bp", 900.0, 0.8)
        wob = [0.75 + 0.25 * math.sin(TAU * 3.0 * i / ga.RATE) for i in range(N)]
        ticks = zeros(T)
        tick = mul(filt(nz(0.02, 903, "hp", 1800.0, tau=0.004), "lp", 6000.0), env_ad(0.02, 0.0005, 0.004))
        step = ga.RATE // 24
        for k in range(N // step):
            place(ticks, tick, k * step / ga.RATE, 0.35 + 0.3 * ((k * 7) % 5) / 5.0)
        hum = osc(48.0, T)
        return mix_shares((mul(rumble, wob), 0.55), (mul(grain, wob), 0.18), (ticks[:N], 0.12), (hum, 0.15))
    return gr.master_loop(build, 1.0, "marble_roll_loop")


def marble_sfx():
    s = {}
    # Glass on glass: a bright click with two inharmonic ring partials.
    L = 0.35
    ring = layer((bell(2650.0, L, 0.06, 0.8), 1.0), (bell(4120.0, L, 0.04, 0.6), 0.6), (bell(1730.0, L, 0.09, 0.5), 0.5))
    click = filt(nz(0.03, 911, "hp", 3000.0, tau=0.003), "lp", 12000.0)
    s["marble_knock"] = fade_tail(fit(mix_shares((ring, 0.6), (click, 0.25), (thump(L, 420.0, 260.0, 0.006, 0.015), 0.15)), L), 0.05)

    # Landing: a dull thud and a short rattle.
    L = 0.3
    rattle = crackle(L, 921, 6, 0.01, 0.12, 1500.0, 4000.0, 0.008)
    s["marble_land"] = fit(mix_shares((thump(L, 120.0, 55.0, 0.02, 0.06), 0.6), (nz(L, 922, "lp", 800.0, tau=0.04), 0.25),
                                      (rattle, 0.15)), L)

    # Falling off: a descending whistle into the wind.
    L = 1.1
    wf = curve(L, [(0.0, 1400.0), (L, 320.0)])
    whistle = mul(layer((osc(wf), 1.0), (osc([v * 1.5 for v in wf], shape="triangle"), 0.25)), env_pts(L, [(0.0, 0.0), (0.05, 1.0), (0.7, 0.6), (L, 0.0)]))
    wind = nz(L, 931, "bp", curve(L, [(0.0, 1800.0), (L, 500.0)]), 0.8, attack=0.2, tau=0.5)
    s["marble_fall"] = fade_tail(mix_shares((whistle, 0.55), (wind, 0.45)), 0.1)

    # Respawn: a soft rising pop.
    L = 0.35
    pf = curve(L, [(0.0, 380.0), (0.12, 1200.0), (L, 1150.0)])
    pop = mul(layer((osc(pf), 1.0), (osc([2.0 * v for v in pf]), 0.2)), env_ad(L, 0.004, 0.09))
    s["marble_respawn"] = fit(echo(mix_shares((pop, 0.7), (bell(1760.0, L, 0.12, 0.4), 0.3, 0.08)), 0.07, 0.3, 0.2, tail=0.1), L)

    # Checkpoint: a two-note chime (fifth up).
    def ding(f, d):
        return layer((bell(f, d, 0.3, 0.7), 1.0), (chip(f * 2.0, d, 0.25, 0.05), 0.2))
    cp = layer((ding(880.0, 0.5), 0.9), (ding(1318.5, 0.55), 1.0, 0.08))
    s["marble_checkpoint"] = fade_tail(fit(reverb(cp, 0.4, 0.4, 0.25, tail=0.3), 0.8), 0.1)

    # Finish: a bright arpeggio and a held chord.
    L = 1.5
    fin = zeros(L)
    for t, f in ((0.0, 659.25), (0.08, 783.99), (0.16, 987.77), (0.24, 1318.5)):
        place(fin, ding(f, 0.6), t, 0.8)
    place(fin, brass((329.63, 493.88, 659.25, 987.77), 1.1, attack=0.03, tau=0.5, hold=0.3, bright=3000.0), 0.32, 0.7)
    s["marble_finish"] = fade_tail(fit(reverb(fin, 0.6, 0.35, 0.25, tail=0.4), L), 0.12)

    # Winning (the race or the match): the finish's arpeggio climbing an
    # octave higher, then a full held chord with a shimmer on top.
    L = 2.6
    win = zeros(L)
    for t, f in ((0.0, 659.25), (0.07, 783.99), (0.14, 987.77), (0.21, 1318.5), (0.28, 1567.98), (0.35, 1975.53)):
        place(win, ding(f, 0.7), t, 0.75)
    place(win, brass((329.63, 415.30, 493.88, 659.25, 987.77), 1.9, attack=0.04, tau=0.9, hold=0.6, bright=3400.0), 0.42, 0.8)
    for t, f in ((0.5, 2637.0), (0.62, 3135.96), (0.74, 2637.0), (0.86, 3951.07)):
        place(win, bell(f, 0.9, 0.35, 0.5), t, 0.25)
    s["marble_win"] = fade_tail(fit(reverb(win, 0.7, 0.35, 0.3, tail=0.5), L), 0.2)

    # A close call (teetering on an edge and saved): a short rising swish.
    L = 0.4
    swf = curve(L, [(0.0, 700.0), (L, 2600.0)])
    swish = nz(L, 941, "bp", swf, 1.2, attack=0.05, tau=0.18)
    tone = mul(osc(curve(L, [(0.0, 520.0), (L, 1040.0)]), shape="triangle"), env_pts(L, [(0.0, 0.0), (0.06, 1.0), (0.25, 0.5), (L, 0.0)]))
    s["marble_close"] = fade_tail(fit(mix_shares((swish, 0.7), (tone, 0.3)), L), 0.08)

    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD_MARBLE[k])
    return s


def track_marble():
    """Breezy, bouncing race loop, E major, 132 bpm, 8 bars: plucked arps
    like marbles skittering down steps, over a round bass."""
    song = ga.Song("marble_loop", 132, 8, "E major")
    CH = {"E": (40, (56, 59, 64)), "C#m": (37, (56, 61, 64)), "A": (45, (57, 61, 64)), "B": (47, (59, 63, 66)),
          "G#m": (44, (56, 59, 63)), "Asus2": (45, (57, 59, 64))}
    prog = ["E", "C#m", "A", "B", "E", "G#m", "Asus2", "B"]
    bounce = [(0, 2, 0), (3, 1, 12), (4, 2, 7), (6, 1, 12), (8, 2, 0), (10, 1, 7), (11, 1, 12), (12, 2, 0), (14, 2, 7)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(1.0, 0.26), bar, (0, 6, 8) if bar % 2 == 0 else (0, 8, 10))
        song.hit("snare", ga.dr_snare(1.05, 0.16), bar, (4, 12))
        song.hit("hats", ga.dr_hat(), bar, list(range(0, 16, 2)), vel=(0.8, 0.5))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.5, 0.2, 0.7, 0.25), swing=0.1)
        if bar % 4 == 0:
            song.hit("crash", ga.dr_crash(), bar, (0,))
        song.bass("bass", bar, root, bounce, ga.sy_bass, kind="round", cut=650.0, env_amt=2.5, sub=0.8, drive_amt=1.2)
        song.arp("arp", bar, chord, (0, 1, 2, 3, 2, 1, 2, 3), ga.sy_pluck, rate=2.0, octave=12,
                 vel=(1.0, 0.65, 0.8, 0.6), bright=3600.0, decay=0.12, shape="triangle", q=0.9)
        ga._pad(song, bar, chord, 1, cut=1500.0, attack=0.3, release=0.5)
    ga._fill(song, 3)
    ga._fill(song, 7, "toms")
    song.add("fx", song.pos(7), ga.fx_riser(song.dur(16)))
    lead = melody("B5:2 G#5:2 E5:2 G#5:2 B5:4 C#6:2 B5:2 | G#5:4 E5:2 C#5:2 E5:8 | "
                  "C#6:2 B5:2 A5:2 E5:2 F#5:4 A5:4 | B5:6 A5:2 F#5:4 D#5:4 | "
                  "E5:2 G#5:2 B5:2 E6:2 D#6:4 B5:4 | G#5:2 B5:2 D#6:2 B5:2 G#5:8 | "
                  "A5:2 C#6:2 E6:2 C#6:2 B5:4 A5:4 | F#5:4 G#5:4 A5:4 D#5:4")
    song.notes("lead", 0, lead, ga.sy_soft)
    song.notes("bells", 4, [nt for nt in lead if nt[0] >= 64], bell, transpose=12)
    levels = {"kick": -12.5, "snare": -16.0, "hats": -22.0, "shaker": -23.0, "crash": -25.0, "toms": -17.0,
              "bass": -12.5, "arp": -18.0, "pad": -20.0, "lead": -14.0, "bells": -22.0, "fx": -24.0}
    sends = {"snare": {"verb": 0.3}, "lead": {"echo:3": 0.3, "verb": 0.25}, "arp": {"echo:3": 0.3},
             "pad": {"verb": 0.25}, "bells": {"verb": 0.4}, "toms": {"verb": 0.2}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.25, "pad": 0.5, "arp": 0.3})


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    rows = []
    # --only=a,b: just those effects (no loops or music).
    only = [a.split("=", 1)[1].split(",") for a in sys.argv[1:] if a.startswith("--only=")]
    for nm, x in marble_sfx().items():
        if only and nm not in only[0]:
            continue
        write_wav(os.path.join(ROOT, "sfx", nm + ".wav"), x, ga.RATE)
        rows.append(gr.report_row(nm, x, ga.RATE, False))
    if only:
        for name, ln, pk, l200, integ, loop in rows:
            print("%-22s %6.2f %7.2f %7.2f %7s" % (name, ln, pk, l200, "%.2f" % integ if integ is not None else "-"))
        return
    x = roll_loop()
    write_wav(os.path.join(ROOT, "sfx", "marble_roll_loop.wav"), x, ga.RATE, loop=True)
    rows.append(gr.report_row("marble_roll_loop", x, ga.RATE, True))
    saved = ga.RATE
    ga.RATE = MUSIC_RATE
    try:
        song, m = track_marble()
        write_wav(os.path.join(ROOT, "music", "marble_loop.wav"), m, MUSIC_RATE, loop=True)
        rows.append(gr.report_row("marble_loop", m, MUSIC_RATE, True))
    finally:
        ga.RATE = saved
    print("%-22s %6s %7s %7s %7s" % ("file", "len s", "peak", "L200", "I"))
    for name, ln, pk, l200, integ, loop in rows:
        print("%-22s %6.2f %7.2f %7.2f %7s%s" % (name, ln, pk, l200, "%.2f" % integ if integ is not None else "-",
                                                 "  loop" if loop else ""))
    print("%d files written in %.1f s" % (len(rows), time.time() - t0))


if __name__ == "__main__":
    main()
