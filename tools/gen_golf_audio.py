#!/usr/bin/env python3
"""Synthesizes the Puttline (mini golf) sound effects (44.1 kHz) and its two
music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV.

Run from the project root:  python3 tools/gen_golf_audio.py
Then check levels / loops:  python3 tools/check_audio.py golf_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard), like tools/gen_keep_audio.py.

Sound palette: a boardwalk course at sunset. The putter tocks, rails knock
like painted wood, balls clack, and the cup is the star: a quick rattle
round the rim, a hollow plastic clunk, a second little bounce and a chime.
The music is a breezy seaside shuffle with ukulele-like plucks and marimba.
"""
import os
import sys

sys.dont_write_bytecode = True  # no tools/__pycache__ from importing the generator
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, zeros, fit, mul, place, layer, curve, env_ad,
    env_pts, osc, filt, drive, reverb, echo, loud_max, loud_integrated,
    master_to, write_wav, norm, nz, thump, bell, chip, brass, crackle, enorm, fade_tail, tremolo,
    lin2db, melody, voice,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots: max K-weighted loudness over 200 ms, relative to SHOT_LUFS.
LOUD_GOLF = {
    "golf_putt": -8.0, "golf_rail": -12.0, "golf_knock": -8.0, "golf_blocker": -10.0, "golf_bumper": -8.0,
    "golf_cup": -3.0, "golf_ace": -2.0, "golf_cheer": -7.0, "golf_lip": -7.0, "golf_splash": -6.0,
    "golf_sand": -12.0, "golf_tunnel": -12.0, "golf_pop": -11.0, "golf_loop_whoosh": -8.0, "golf_jump": -9.0,
    "golf_land": -11.0, "golf_charge": -18.0, "golf_intro": -8.0, "golf_go": -6.0, "golf_hole_over": -8.0,
    "golf_win": -3.0, "golf_out": -7.0,
}


def mix_shares(*parts):
    """mix_shares((samples, energy_share[, offset_s]), ...): layers mixed by energy."""
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def tink(f, L, tau=0.018):
    """A small hard tick: the ball on the cup's rim."""
    return layer((bell(f, L, tau, 0.9), 1.0), (bell(f * 1.52, L, tau * 0.6, 0.6), 0.4))


def marimba(f, L, tau=0.22):
    return layer((bell(f, L, tau, 0.25), 1.0), (bell(f * 4.0, L, tau * 0.2, 0.3), 0.18),
                 (mul(osc(f, L, "triangle"), env_ad(L, 0.002, tau * 0.5)), 0.4))


def golf_sfx():
    s = {}
    # --- Putts and knocks -----------------------------------------------------
    L = 0.22
    s["golf_putt"] = fade_tail(mix_shares(
        (thump(L, 950.0, 520.0, 0.004, 0.03), 0.45),
        (nz(L, 901, "hp", 3200.0, tau=0.004), 0.25),
        (bell(1840.0, L, 0.028, 0.7), 0.2),
        (thump(L, 180.0, 110.0, 0.01, 0.04), 0.1)), 0.04)

    L = 0.16
    s["golf_rail"] = fit(mix_shares(
        (thump(L, 330.0, 190.0, 0.006, 0.03), 0.55),
        (nz(L, 911, "bp", 1250.0, 1.5, tau=0.012), 0.35),
        (bell(760.0, L, 0.03, 0.4), 0.1)), L)

    L = 0.18
    s["golf_knock"] = fade_tail(mix_shares(
        (bell(2640.0, L, 0.022, 0.9), 0.4),
        (bell(3390.0, L, 0.016, 0.8), 0.25),
        (nz(L, 921, "hp", 4200.0, tau=0.003), 0.25),
        (thump(L, 600.0, 400.0, 0.003, 0.015), 0.1)), 0.04)

    L = 0.2
    s["golf_blocker"] = fade_tail(mix_shares(
        (thump(L, 240.0, 140.0, 0.008, 0.04), 0.55),
        (nz(L, 931, "bp", 820.0, 1.8, tau=0.03), 0.35),
        (bell(520.0, L, 0.05, 0.3), 0.1)), 0.04)

    L = 0.36
    bf = curve(L, [(0.0, 280.0), (0.04, 560.0), (0.12, 430.0), (L, 400.0)])
    s["golf_bumper"] = fade_tail(mix_shares(
        (mul(layer((osc(bf), 1.0), (osc([v * 2.0 for v in bf], shape="triangle"), 0.3)),
             mul(env_ad(L, 0.002, 0.12), tremolo(L, 22.0, 0.4))), 0.6),
        (thump(L, 160.0, 90.0, 0.01, 0.05), 0.25),
        (nz(L, 941, "bp", 2200.0, 1.0, tau=0.01), 0.15)), 0.06)

    # --- The cup: rattle round the rim, hollow clunk, a bounce, a chime --------
    L = 1.15
    cup = zeros(L)
    for k, (t, f, g) in enumerate(((0.0, 3150.0, 0.55), (0.06, 3420.0, 0.6), (0.11, 3010.0, 0.5),
                                   (0.15, 3600.0, 0.42), (0.185, 3280.0, 0.3))):
        place(cup, tink(f, 0.12, 0.014 + 0.002 * k), t, g)
    clunk = mix_shares(
        (thump(0.5, 210.0, 95.0, 0.012, 0.09), 0.45),
        (nz(0.5, 951, "bp", 430.0, 4.5, attack=0.001, tau=0.11), 0.25),
        (bell(640.0, 0.5, 0.14, 0.25), 0.15),
        (bell(1010.0, 0.5, 0.08, 0.3), 0.08),
        (nz(0.5, 952, "hp", 2500.0, tau=0.004), 0.07))
    place(cup, clunk, 0.22, 1.0)
    place(cup, clunk, 0.36, 0.32)
    place(cup, clunk, 0.43, 0.12)
    chime = layer((bell(1567.98, 0.7, 0.3, 0.6), 1.0), (bell(2093.0, 0.65, 0.28, 0.55), 0.7, 0.07),
                  (bell(3135.96, 0.5, 0.2, 0.5), 0.35, 0.12))
    place(cup, chime, 0.42, 0.45)
    s["golf_cup"] = fade_tail(fit(reverb(cup, 0.35, 0.4, 0.14, 0.3), L), 0.2)

    L = 0.55
    lip = zeros(L)
    for k, (t, f) in enumerate(((0.0, 3300.0), (0.045, 3550.0), (0.09, 3150.0))):
        place(lip, tink(f, 0.14, 0.02), t, 0.9 - k * 0.15)
    place(lip, nz(0.4, 961, "bp", curve(0.4, [(0.0, 1800.0), (0.4, 700.0)]), 1.2, attack=0.02, tau=0.12), 0.1, 0.3)
    s["golf_lip"] = fade_tail(fit(reverb(lip, 0.3, 0.4, 0.12, 0.2), L), 0.1)

    # --- Hole-in-one and birdie: fanfare, bells, a crowd -------------------------
    def crowd(L, seed, swell=0.25):
        x = zeros(L)
        for k in range(9):
            p = 190.0 + 37.0 * k + (k % 3) * 11.0
            v = voice(curve(L, [(0.0, p * 0.92), (swell, p * 1.12), (L, p)]), L,
                      [(0.0, "a"), (L * 0.5, "e" if k % 2 else "a"), (L, "a")], 1.0 + 0.04 * k, 0.2, seed=seed + k)
            place(x, mul(norm(v), env_pts(L, [(0.0, 0.0), (swell, 1.0), (L * 0.7, 0.6), (L, 0.0)])), 0.02 * k, 0.12)
        hiss = mul(nz(L, seed + 50, "bp", 1500.0, 0.6, attack=swell * 0.6, tau=L * 0.5), tremolo(L, 9.0, 0.3))
        claps = crackle(L, seed + 60, 70, swell * 0.5, L * 0.85, 1200.0, 5000.0, 0.008, 0.7)
        return mix_shares((x, 0.45), (hiss, 0.3), (claps, 0.25))

    s["golf_cheer"] = fade_tail(fit(reverb(crowd(1.3, 971), 0.6, 0.4, 0.2, 0.3), 1.3), 0.3)

    L = 2.2
    ace = zeros(L)
    for t, f, d in ((0.0, 523.25, 0.1), (0.11, 659.25, 0.1), (0.22, 783.99, 0.1), (0.33, 1046.5, 0.22)):
        place(ace, brass((f, f * 2.0), d + 0.05, attack=0.01, tau=d * 0.8, hold=d * 0.5, bright=3400.0, detune=0.004), t)
    place(ace, brass((261.63, 329.63, 392.0, 523.25), 1.4, attack=0.02, tau=0.6, hold=0.3, bright=3000.0), 0.55, 0.8)
    for k, f in enumerate((2093.0, 2637.0, 3136.0, 4186.0, 3136.0, 4186.0)):
        place(ace, bell(f, 0.9, 0.35, 0.7), 0.55 + k * 0.06, 0.22)
    place(ace, crowd(1.6, 981, 0.3), 0.5, 0.9)
    s["golf_ace"] = fade_tail(fit(reverb(ace, 0.7, 0.4, 0.22, 0.4), L), 0.35)

    # --- Hazards ------------------------------------------------------------------
    L = 0.8
    sp = mix_shares(
        (thump(L, 420.0, 110.0, 0.02, 0.07), 0.3),
        (nz(L, 991, "lp", curve(L, [(0.0, 3500.0), (L, 500.0)]), attack=0.004, tau=0.18), 0.35),
        (crackle(L, 992, 40, 0.03, 0.5, 1800.0, 6500.0, 0.01, 0.8), 0.25),
        (mul(osc(curve(L, [(0.0, 900.0), (0.08, 300.0), (L, 260.0)])), env_ad(L, 0.002, 0.05)), 0.1))
    s["golf_splash"] = fade_tail(fit(reverb(sp, 0.4, 0.5, 0.15, 0.3), L), 0.15)

    L = 0.32
    s["golf_sand"] = fade_tail(mix_shares(
        (nz(L, 1001, "bp", 1600.0, 0.7, attack=0.008, tau=0.08), 0.6),
        (thump(L, 140.0, 80.0, 0.01, 0.05), 0.25),
        (crackle(L, 1002, 25, 0.0, 0.2, 2500.0, 7000.0, 0.005, 0.5), 0.15)), 0.06)

    L = 0.7
    tn = mix_shares(
        (filt(nz(L, 1011, "lp", 380.0, attack=0.03, tau=0.3), "bp", 260.0, 3.0), 0.55),
        (mul(osc(curve(L, [(0.0, 140.0), (L, 95.0)]), shape="triangle"), env_ad(L, 0.02, 0.25)), 0.25),
        (thump(L, 200.0, 120.0, 0.01, 0.05), 0.2))
    s["golf_tunnel"] = fade_tail(fit(echo(tn, 0.07, 0.45, 0.35, tail=0.1), L), 0.12)

    L = 0.16
    s["golf_pop"] = fade_tail(mix_shares(
        (mul(osc(curve(L, [(0.0, 380.0), (0.05, 1250.0), (L, 1100.0)])), env_ad(L, 0.002, 0.04)), 0.6),
        (nz(L, 1021, "bp", 2600.0, 1.2, tau=0.006), 0.4)), 0.03)

    L = 0.9
    wf = curve(L, [(0.0, 350.0), (0.45, 3200.0), (L, 900.0)])
    s["golf_loop_whoosh"] = fade_tail(mix_shares(
        (nz(L, 1031, "bp", wf, 1.4, attack=0.15, tau=0.35), 0.6),
        (mul(osc([v * 0.25 for v in wf], shape="triangle"), env_pts(L, [(0.0, 0.0), (0.3, 1.0), (L, 0.0)])), 0.25),
        (bell(1318.5, L, 0.3, 0.5), 0.15, 0.4)), 0.15)

    L = 0.3
    s["golf_jump"] = fade_tail(mix_shares(
        (mul(osc(curve(L, [(0.0, 260.0), (0.14, 980.0), (L, 900.0)]), shape="triangle"), env_ad(L, 0.005, 0.1)), 0.5),
        (nz(L, 1041, "bp", curve(L, [(0.0, 800.0), (L, 3600.0)]), 1.0, attack=0.02, tau=0.1), 0.35),
        (thump(L, 220.0, 120.0, 0.008, 0.03), 0.15)), 0.05)

    L = 0.24
    s["golf_land"] = fade_tail(mix_shares(
        (thump(L, 170.0, 75.0, 0.01, 0.06), 0.6),
        (nz(L, 1051, "lp", 900.0, tau=0.04), 0.4)), 0.04)

    L = 0.07
    s["golf_charge"] = fade_tail(chip(1180.0, L, 0.25, 0.03), 0.02)

    # --- Flow -----------------------------------------------------------------------
    L = 0.9
    it = zeros(L)
    place(it, marimba(783.99, 0.7), 0.0, 0.8)
    place(it, marimba(1046.5, 0.7), 0.12, 1.0)
    place(it, marimba(1567.98, 0.6, 0.18), 0.24, 0.5)
    s["golf_intro"] = fade_tail(fit(reverb(it, 0.5, 0.4, 0.2, 0.3), L), 0.15)

    L = 0.7
    g = zeros(L)
    place(g, bell(1318.5, 0.6, 0.25, 0.8), 0.0, 0.9)
    place(g, bell(1975.5, 0.6, 0.28, 0.8), 0.05, 0.8)
    place(g, nz(0.3, 1061, "hp", 5000.0, attack=0.01, tau=0.08), 0.0, 0.15)
    s["golf_go"] = fade_tail(fit(reverb(g, 0.5, 0.4, 0.2, 0.3), L), 0.12)

    L = 1.1
    ho = zeros(L)
    for k, f in enumerate((523.25, 659.25, 783.99, 1046.5)):
        place(ho, marimba(f, 0.8, 0.25), k * 0.07, 0.7)
    s["golf_hole_over"] = fade_tail(fit(reverb(ho, 0.5, 0.4, 0.22, 0.3), L), 0.2)

    L = 2.4
    w = zeros(L)
    for t, f, d in ((0.0, 523.25, 0.1), (0.12, 523.25, 0.1), (0.24, 523.25, 0.1), (0.36, 698.46, 0.16),
                    (0.56, 783.99, 0.12), (0.7, 698.46, 0.1), (0.82, 783.99, 0.16)):
        place(w, brass((f, f * 2.0), d + 0.05, attack=0.01, tau=d * 0.8, hold=d * 0.5, bright=3300.0, detune=0.004), t)
    place(w, brass((261.63, 349.23, 440.0, 523.25, 698.46), 1.3, attack=0.02, tau=0.5, hold=0.25, bright=2800.0), 1.0, 0.8)
    for k, f in enumerate((2093.0, 2637.0, 3136.0, 4186.0)):
        place(w, bell(f, 1.1, 0.45, 0.7), 1.0 + k * 0.07, 0.25)
    place(w, crowd(1.3, 1071, 0.3), 1.0, 0.6)
    s["golf_win"] = fade_tail(fit(reverb(w, 0.7, 0.4, 0.25, 0.4), L), 0.3)

    L = 1.0
    o = zeros(L)
    place(o, brass((392.0, 784.0), 0.32, attack=0.03, tau=0.25, hold=0.12, bright=1500.0), 0.0)
    place(o, brass((369.99, 739.99), 0.62, attack=0.03, tau=0.45, hold=0.2, bright=1300.0, detune=0.012), 0.3)
    s["golf_out"] = fade_tail(fit(reverb(o, 0.5, 0.45, 0.2, 0.3), L), 0.15)

    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD_GOLF[k])
    return s


# ============================================================================
# == Music =====================================================================
# ============================================================================

def uke(f, dur, **kw):
    """Ukulele-ish: a bright triangle pluck with a quick body."""
    return ga.sy_pluck(f, dur, bright=3000.0, decay=0.12, shape="triangle", q=0.8)


def mrb(f, dur, **kw):
    return marimba(f, dur + 0.25, 0.2)


def track_match():
    """Breezy boardwalk shuffle, C major / mixolydian, 112 bpm, 12 bars."""
    song = ga.Song("golf_loop", 112, 12, "C major")
    CH = {"C": (36, (55, 60, 64, 67)), "F": (41, (57, 60, 65, 69)), "G7": (43, (55, 59, 62, 65)),
          "Am": (45, (57, 60, 64, 69)), "Bb": (46, (58, 62, 65, 70)), "Dm7": (38, (57, 60, 62, 65))}
    prog = ["C", "F", "C", "G7", "Am", "F", "Bb", "G7", "C", "Dm7", "F", "G7"]
    walk = [(0, 3, 0), (4, 2, 7), (6, 2, 9), (8, 3, 12), (12, 2, 7), (14, 2, 4)]
    strum = [(0, 2), (3, 1), (6, 2), (8, 2), (10, 1), (12, 2), (14, 2)]
    for bar in range(12):
        sec = bar // 4
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.9, 0.26), bar, (0, 7, 10) if bar % 2 else (0, 8))
        song.hit("clap", ga.dr_clap(), bar, (4, 12), vel=(0.8, 1.0))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.55, 0.25, 0.7, 0.3), swing=0.08)
        if bar % 4 == 0:
            song.hit("crash", ga.dr_crash(), bar, (0,))
        song.bass("bass", bar, root, walk, ga.sy_bass, kind="round", cut=650.0, env_amt=1.8, sub=0.8, drive_amt=1.0)
        for st, ln in strum:
            for k, m in enumerate(chord):
                song.add("uke", song.pos(bar, st + k * 0.08), uke(ga.hz(m + 12), song.dur(ln)), 0.55 if st % 4 else 0.8)
        if sec >= 1:
            song.arp("marimba", bar, chord, (0, 2, 1, 3, 2, 3, 1, 2), mrb, rate=2.0, octave=12, vel=(0.9, 0.5, 0.7, 0.5))
        if sec == 2:
            ga._pad(song, bar, chord, cut=1400.0, detune=0.007)
    ga._fill(song, 3, "snare")
    ga._fill(song, 7, "toms")
    ga._fill(song, 11, "roll")
    song.add("fx", song.pos(11), ga.fx_riser(song.dur(16)))
    lead = melody("E5:2 G5:2 C6:3 B5:1 A5:2 G5:2 E5:4 | F5:2 A5:2 C6:4 A5:2 G5:2 F5:4 | "
                  "E5:2 G5:2 C6:2 E6:2 D6:3 C6:1 B5:4 | D6:4 B5:2 G5:2 F5:4 D5:4 | "
                  "E5:3 C5:1 E5:2 A5:2 G5:4 E5:4 | F5:2 A5:2 C6:2 F6:2 E6:4 C6:4 | "
                  "D6:2 Bb5:2 F5:2 D5:2 F5:4 Bb5:4 | B5:4 A5:2 G5:2 F5:4 D5:4")
    song.notes("lead", 4, lead, ga.sy_soft, vib=0.006)
    song.notes("bells", 4, [nt for nt in lead if nt[0] >= 79], ga.bell, transpose=12)
    levels = {"kick": -12.5, "clap": -17.0, "shaker": -21.5, "crash": -25.0, "toms": -16.0, "snare": -17.0,
              "bass": -12.5, "uke": -16.0, "marimba": -18.0, "pad": -21.0, "lead": -14.0, "bells": -24.0, "fx": -23.0}
    sends = {"clap": {"verb": 0.3}, "lead": {"echo:3": 0.3, "verb": 0.25}, "uke": {"verb": 0.15},
             "marimba": {"echo:3": 0.25, "verb": 0.2}, "pad": {"verb": 0.3}, "bells": {"verb": 0.4}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.35, "uke": 0.15})


def track_menu():
    """Sunset on the pier, F major, 88 bpm, 8 bars: electric piano and marimba."""
    song = ga.Song("golf_menu_loop", 88, 8, "F major")
    CH = {"Fmaj7": (41, (57, 60, 64, 65)), "Dm7": (38, (57, 60, 62, 65)), "Gm7": (43, (58, 62, 65, 67)),
          "C7": (36, (58, 60, 64, 67)), "Bbmaj7": (46, (57, 58, 62, 65)), "Am7": (45, (55, 60, 64, 67))}
    prog = ["Fmaj7", "Dm7", "Gm7", "C7", "Fmaj7", "Am7", "Bbmaj7", "C7"]
    walk = [(0, 4, 0), (6, 2, 7), (8, 4, 12), (14, 2, 7)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.85, 0.3), bar, (0, 10))
        song.hit("clap", ga.dr_clap(), bar, (8,), vel=(0.7,))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.45, 0.2, 0.6, 0.2), swing=0.12)
        song.bass("bass", bar, root, walk, ga.sy_bass, kind="round", cut=480.0, env_amt=1.4, sub=0.85, drive_amt=1.0)
        for st in (0, 6, 10):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st + k * 0.05), ga.sy_ep(ga.hz(m), song.dur(3)), 0.3)
        song.arp("marimba", bar, chord, (0, 1, 2, 3, 2, 1, 3, 2), mrb, rate=2.0, octave=12, vel=(0.8, 0.45, 0.6, 0.45))
        ga._pad(song, bar, chord, 1, cut=1200.0, attack=0.5, release=0.7)
    song.hit("crash", ga.dr_crash(), 0, (0,))
    song.add("fx", song.pos(7), ga.fx_riser(song.dur(16)))
    lead = melody("r:4 C5:2 F5:2 A5:4 G5:4 | F5:6 D5:2 A4:4 r:4 | r:2 Bb4:2 D5:2 G5:2 Bb5:4 A5:4 | G5:8 E5:4 r:4 | "
                  "r:2 A5:2 F5:2 C5:2 E5:4 F5:4 | E5:6 C5:2 G5:8 | F5:3 E5:1 D5:2 F5:2 A5:4 G5:4 | E5:8 r:8")
    song.notes("lead", 0, lead, ga.sy_soft)
    song.notes("bells", 0, [nt for nt in lead if nt[0] >= 69], ga.bell, transpose=12)
    levels = {"kick": -14.5, "clap": -19.0, "shaker": -22.0, "crash": -25.0, "bass": -14.0, "ep": -18.0,
              "marimba": -19.5, "pad": -19.0, "lead": -14.5, "bells": -23.0, "fx": -25.0}
    sends = {"clap": {"verb": 0.4}, "lead": {"echo:3": 0.3, "verb": 0.3}, "ep": {"verb": 0.25},
             "marimba": {"echo:3": 0.3, "verb": 0.2}, "pad": {"verb": 0.3}, "bells": {"verb": 0.45}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.35}, target=MUSIC_LUFS - 1.0)


TRACKS = {"golf_loop": track_match, "golf_menu_loop": track_menu}


# ============================================================================
# == Jobs ======================================================================
# ============================================================================

def report_row(name, samples, rate, loop):
    return (name, len(samples) / rate, lin2db(max(abs(v) for v in samples)),
            loud_max(samples, 0.2, rate), loud_integrated(samples, rate) if rate == MUSIC_RATE else None, loop)


def job(name):
    """Renders one job in a worker process; returns report rows."""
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
    for nm, x in golf_sfx().items():
        write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    only = sys.argv[1:]
    jobs = [j for j in ["golf_loop", "golf_menu_loop", "sfx"] if not only or j in only]
    try:
        import multiprocessing
        with multiprocessing.Pool(min(len(jobs), os.cpu_count() or 1)) as pool:
            results = pool.map(job, jobs)
    except (ImportError, OSError):
        results = [job(j) for j in jobs]
    rows = sorted((r for rs in results for r in rs), key=lambda r: (r[4] is not None, r[0]))
    print("%-22s %6s %7s %7s %7s" % ("file", "len s", "peak", "L200", "I"))
    for name, ln, pk, l200, integ, loop in rows:
        print("%-22s %6.2f %7.2f %7.2f %7s%s" % (name, ln, pk, l200, "%.2f" % integ if integ is not None else "-",
                                                 "  loop" if loop else ""))
    print("%d files written in %.1f s" % (len(rows), time.time() - t0))


if __name__ == "__main__":
    main()
