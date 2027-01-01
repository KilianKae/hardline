#!/usr/bin/env python3
"""Synthesizes the Arcline (artillery duel) sound effects (44.1 kHz) and its two
music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV, into
assets/sfx/arc_*.wav and assets/music/arc_*.wav.

Run from the project root:  python3 tools/gen_artillery_audio.py
Then check levels / loops:  python3 tools/check_audio.py arc_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard).

The sounds are small tin mortars on dirt hills: a deep cough from the barrel,
a falling whistle on the way down, a heavy earth blast with clods pattering
back down, a smaller pop for bomblets, the grind of an auger, the boing of a
skipping shell, the crunch of a cannon landing after a fall, a clang on a
direct hit and a big metal blast when a cannon is knocked out; chimes and
ticks for turns, brass for rounds and matches.
"""
import os
import random
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, n, zeros, mul, place, env_ad, env_pts, white, osc, filt, lp4, drive,
    reverb, loud_max, loud_integrated, master_to, write_wav, nz, thump, tone2, bell, enorm, fade_tail, tremolo,
    lin2db, hz, melody, layer, curve,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots relative to SHOT_LUFS (the shooter's scale).
LOUD = {
    "arc_fire": -2.0, "arc_boom": 1.5, "arc_boom_small": -3.0, "arc_dirt": -9.0, "arc_dig": -8.0,
    "arc_bounce": -6.0, "arc_split": -5.0, "arc_whistle": -10.0, "arc_fall": -5.0, "arc_hit": -4.0,
    "arc_death": 1.0, "arc_turn": -8.0, "arc_tick": -12.0, "arc_select": -11.0, "arc_round": -5.0,
    "arc_win": -3.0, "arc_lose": -6.0, "arc_match_win": -1.0,
    "arc_shotgun": -1.5, "arc_laser": -2.5, "arc_zap": -2.5, "arc_jet": -5.0, "arc_holy": -2.0,
    "arc_bat": -1.5, "arc_flame": -5.0, "arc_tele": -4.5, "arc_beep": -8.0, "arc_build": -4.0,
}


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def clods(seconds, seed, start, end, count, lo=180.0, hi=520.0):
    """Earth falling back: many short low knocks thinning out."""
    out = zeros(seconds)
    rng = random.Random(seed)
    for _ in range(count):
        t = start + (end - start) * (rng.random() ** 1.7)
        f = rng.uniform(lo, hi)
        k = mix_shares((thump(0.09, f, f * 0.6, 0.01, 0.025), 0.6), (nz(0.09, rng.randint(0, 99999), "bp", f * 3.0, 1.2, tau=0.012), 0.4))
        place(out, k, t, rng.uniform(0.15, 0.6) * (1.0 - (t - start) / max(0.01, end - start)) + 0.05)
    return out


def blast(seconds, seed, low0, low1, body_hz, tau, crack=1.0):
    """An earth blast: pitch-dropping thump, a dark noise roar, a crack."""
    out = zeros(seconds)
    place(out, enorm(thump(seconds, low0, low1, 0.08, tau * 0.6), 0.55))
    roar = mul(lp4(white(seconds, seed), body_hz), env_pts(seconds, [(0.0, 0.0), (0.006, 1.0), (0.12, 0.55), (seconds * 0.6, 0.12), (seconds, 0.0)]))
    place(out, enorm(roar, 0.32))
    place(out, enorm(nz(0.12, seed + 1, "hp", 1800.0, attack=0.0003, tau=0.012), 0.08 * crack))
    return drive(out, 1.6)


def arc_sfx():
    s = {}
    # The barrel's cough: a short low thump, a puff of noise, a little room.
    L = 0.9
    x = zeros(L)
    place(x, enorm(thump(L, 150.0, 48.0, 0.04, 0.16), 0.6))
    place(x, enorm(nz(L, 9601, "lp", 900.0, attack=0.001, tau=0.08), 0.3))
    place(x, enorm(nz(0.06, 9602, "bp", 2400.0, 1.1, attack=0.0003, tau=0.008), 0.1))
    s["arc_fire"] = fade_tail(reverb(drive(x, 1.4), 0.5, 0.5, 0.18, tail=0.0), 0.2)
    L = 2.2
    x = blast(L, 9611, 110.0, 28.0, 520.0, 0.5)
    place(x, clods(L, 9612, 0.25, 1.9, 34), 0.0, 0.5)
    s["arc_boom"] = fade_tail(reverb(x, 0.65, 0.5, 0.22, tail=0.0), 0.4)
    L = 1.1
    x = blast(L, 9621, 170.0, 55.0, 900.0, 0.22, 1.4)
    place(x, clods(L, 9622, 0.12, 0.9, 12, 260.0, 700.0), 0.0, 0.4)
    s["arc_boom_small"] = fade_tail(reverb(x, 0.45, 0.5, 0.18, tail=0.0), 0.25)
    L = 1.4
    s["arc_dirt"] = fade_tail(clods(L, 9631, 0.0, 1.2, 40), 0.2)
    L = 0.5
    grind = mul(filt(white(L, 9641), "bp", 700.0, 1.6), tremolo(L, 38.0, 0.8))
    rum = lp4(white(L, 9642), 180.0)
    s["arc_dig"] = fade_tail(mul(mix_shares((grind, 0.5), (rum, 0.5)), env_pts(L, [(0, 0), (0.02, 1), (0.4, 0.7), (L, 0)])), 0.08)
    L = 0.6
    f = curve(L, [(0.0, 620.0), (0.35, 260.0)], "exp")
    boing = mul(osc(f, L, "sine"), env_ad(L, 0.002, 0.16))
    s["arc_bounce"] = mix_shares((boing, 0.45), (thump(L, 200.0, 90.0, 0.02, 0.06), 0.4), (nz(0.08, 9651, "bp", 1500.0, 1.0, tau=0.01), 0.15))
    L = 0.7
    pop = mix_shares((thump(L, 300.0, 120.0, 0.015, 0.05), 0.5), (nz(L, 9661, "bp", 2200.0, 0.9, tau=0.03), 0.3))
    place(pop, ga.crackle(L, 9662, 18, 0.03, 0.5, 2500.0, 6000.0), 0.0, 0.35)
    s["arc_split"] = fade_tail(pop, 0.15)
    L = 1.7
    f = curve(L, [(0.0, 1900.0), (L, 650.0)], "lin")
    wh = mul(osc(f, L, "sine"), env_pts(L, [(0, 0), (0.25, 0.7), (1.3, 1.0), (L, 0.0)]))
    wh = mul(wh, tremolo(L, 7.0, 0.15))
    air = mul(filt(white(L, 9671), "bp", 1400.0, 2.0), env_pts(L, [(0, 0), (1.2, 0.6), (L, 0)]))
    s["arc_whistle"] = mix_shares((wh, 0.8), (air, 0.2))
    L = 0.8
    x = mix_shares((thump(L, 120.0, 50.0, 0.03, 0.14), 0.55), (nz(L, 9681, "lp", 1200.0, tau=0.06), 0.25),
                   (clods(L, 9682, 0.02, 0.5, 10, 300.0, 800.0), 0.2))
    place(x, bell(820.0, 0.4, 0.08, 0.5), 0.0, 0.08)
    s["arc_fall"] = fade_tail(x, 0.15)
    L = 1.2
    clang = zeros(L)
    for ratio, g, tk in ((1.0, 1.0, 1.0), (2.76, 0.6, 0.6), (5.4, 0.35, 0.4), (8.9, 0.2, 0.25)):
        place(clang, tone2(540.0 * ratio, L, "sine", 0.0005, 0.35 * tk), 0.0, g)
    s["arc_hit"] = fade_tail(mix_shares((clang, 0.55), (thump(L, 160.0, 70.0, 0.02, 0.08), 0.35), (nz(0.1, 9691, "hp", 3000.0, tau=0.01), 0.1)), 0.25)
    L = 2.8
    x = blast(L, 9701, 95.0, 24.0, 420.0, 0.7)
    for k, (fr, at) in enumerate(((430.0, 0.0), (610.0, 0.05), (350.0, 0.11))):
        place(x, enorm(tone2(fr, 1.0, "sine", 0.0005, 0.25), 0.05), at)
    rng = random.Random(9702)
    t = 0.35
    while t < 2.2:
        place(x, bell(rng.uniform(900.0, 2400.0), 0.25, 0.05, 0.6), t, rng.uniform(0.02, 0.07))
        t += rng.uniform(0.08, 0.22)
    s["arc_death"] = fade_tail(reverb(x, 0.7, 0.45, 0.25, tail=0.0), 0.5)
    L = 0.8
    ch = zeros(L)
    place(ch, bell(hz(79), L, 0.3, 0.7), 0.0, 1.0)
    place(ch, bell(hz(84), L - 0.09, 0.35, 0.7), 0.09, 0.9)
    s["arc_turn"] = fade_tail(reverb(ch, 0.35, 0.4, 0.15, tail=0.0), 0.2)
    L = 0.08
    s["arc_tick"] = mix_shares((nz(L, 9711, "bp", 3200.0, 2.0, attack=0.0002, tau=0.005), 0.6), (tone2(1800.0, L, "sine", 0.0005, 0.01), 0.4))
    L = 0.16
    s["arc_select"] = mix_shares((nz(L, 9721, "bp", 2000.0, 1.5, attack=0.0002, tau=0.006), 0.4), (tone2(1250.0, L, "square", 0.001, 0.03), 0.3),
                                 (tone2(1870.0, L, "sine", 0.03, 0.04), 0.3))
    L = 1.8
    r = zeros(L)
    for k, chord in enumerate(((55, 59, 62), (60, 64, 67))):
        for m in chord:
            d = 0.35 if k == 0 else 1.2
            place(r, mul(ga.brass([hz(m)], d, attack=0.02, tau=0.4, hold=0.05), env_ad(d, 0.01, 0.4)), k * 0.22, 0.4)
    place(r, ga.dr_snare(0.7, 0.15), 0.0, 0.5)
    place(r, ga.dr_snare(0.7, 0.15), 0.11, 0.35)
    place(r, ga.dr_kick(0.9, 0.3), 0.22, 0.7)
    s["arc_round"] = fade_tail(reverb(r, 0.5, 0.35, 0.22, tail=0.0), 0.3)
    L = 2.6
    w = zeros(L)
    for k, chord in enumerate(((60, 64, 67), (60, 64, 67), (65, 69, 72), (67, 71, 74), (72, 76, 79))):
        d = 0.22 if k < 4 else 1.6
        for m in chord:
            place(w, mul(ga.brass([hz(m)], d, attack=0.015, tau=0.35, hold=0.04), env_ad(d, 0.01, 0.5)), [0.0, 0.16, 0.32, 0.48, 0.64][k], 0.35)
    place(w, ga.dr_crash(), 0.64, 0.4)
    s["arc_win"] = fade_tail(reverb(w, 0.55, 0.35, 0.25, tail=0.0), 0.35)
    # The match: a longer brass fanfare that climbs, with a drum roll and two crashes.
    L = 3.6
    mw = zeros(L)
    steps = ((55, 60, 64), (60, 64, 67), (60, 64, 67), (64, 67, 72), (65, 69, 72), (67, 72, 76), (72, 76, 79))
    at = [0.0, 0.14, 0.28, 0.42, 0.62, 0.82, 1.06]
    for k, chord in enumerate(steps):
        d = 0.2 if k < 6 else 2.0
        for m in chord:
            place(mw, mul(ga.brass([hz(m)], d, attack=0.015, tau=0.35, hold=0.04), env_ad(d, 0.01, 0.5)), at[k], 0.32)
    for k in range(10):
        place(mw, ga.dr_snare(0.5 + 0.04 * k, 0.12), 0.62 + k * 0.045, 0.3)
    place(mw, ga.dr_kick(0.9, 0.3), 1.06, 0.8)
    place(mw, ga.dr_crash(), 1.06, 0.45)
    place(mw, ga.dr_crash(), 1.9, 0.25)
    s["arc_match_win"] = fade_tail(reverb(mw, 0.6, 0.35, 0.28, tail=0.0), 0.5)
    L = 1.8
    lo = zeros(L)
    for k, m in enumerate((67, 63, 60)):
        d = 0.32 if k < 2 else 1.1
        place(lo, mul(ga.brass([hz(m - 12)], d, attack=0.03, tau=0.35, hold=0.05), env_ad(d, 0.01, 0.4)), k * 0.3, 0.5)
    s["arc_lose"] = fade_tail(reverb(lo, 0.45, 0.4, 0.2, tail=0.0), 0.3)

    # Crisp double-barrel / gatling firearm crack.
    L = 0.55
    sg = zeros(L)
    place(sg, enorm(thump(L, 210.0, 62.0, 0.015, 0.09), 0.52))
    place(sg, enorm(nz(L, 9731, "bp", 1750.0, 0.85, attack=0.0004, tau=0.045), 0.36))
    place(sg, enorm(nz(0.05, 9732, "hp", 3200.0, attack=0.0002, tau=0.007), 0.12))
    s["arc_shotgun"] = fade_tail(reverb(drive(sg, 1.55), 0.38, 0.45, 0.15, tail=0.0), 0.15)

    # Railgun / orbital beam searing zap.
    L = 0.85
    lf = curve(L, [(0.0, 2600.0), (0.09, 640.0), (0.55, 190.0), (L, 120.0)], "exp")
    lz = mul(osc(lf, L, "saw"), env_pts(L, [(0.0, 0.0), (0.004, 1.0), (0.18, 0.55), (L, 0.0)]))
    lz = lp4(lz, 3600.0)
    lair = nz(L, 9741, "bp", 2400.0, 1.4, attack=0.001, tau=0.14)
    s["arc_laser"] = fade_tail(reverb(drive(mix_shares((lz, 0.7), (lair, 0.3)), 1.35), 0.45, 0.4, 0.18, tail=0.0), 0.2)

    # Tesla chain-lightning crackle and buzz.
    L = 0.75
    zb = mul(osc(curve(L, [(0.0, 160.0), (0.3, 128.0), (L, 96.0)], "lin"), L, "saw"), tremolo(L, 52.0, 0.85))
    zb = mul(lp4(zb, 2400.0), env_pts(L, [(0.0, 0.0), (0.01, 0.9), (0.45, 0.5), (L, 0.0)]))
    zc = ga.crackle(L, 9751, 34, 0.02, 0.65, 1800.0, 6200.0)
    s["arc_zap"] = fade_tail(mix_shares((zb, 0.55), (zc, 0.45)), 0.16)

    # Air-strike jet pass / jump-pack thruster roar.
    L = 1.35
    jf = mul(filt(white(L, 9761), "bp", 580.0, 1.1), env_pts(L, [(0.0, 0.0), (0.28, 0.85), (0.62, 1.0), (1.05, 0.4), (L, 0.0)]))
    jr = mul(lp4(white(L, 9762), 210.0), env_pts(L, [(0.0, 0.0), (0.35, 1.0), (0.95, 0.5), (L, 0.0)]))
    jw = mul(osc(curve(L, [(0.0, 980.0), (0.6, 720.0), (L, 380.0)], "lin"), L, "sine"), env_pts(L, [(0.0, 0.0), (0.35, 0.5), (L, 0.0)]))
    s["arc_jet"] = fade_tail(mix_shares((jf, 0.5), (jr, 0.35), (jw, 0.15)), 0.25)

    # Holy Hand Grenade angelic choral chord ("Hallelujah!").
    L = 1.25
    hc = zeros(L)
    for m, g in ((60, 0.32), (64, 0.3), (67, 0.3), (72, 0.36), (76, 0.24)):
        v1 = ga.brass([hz(m), hz(m) * 1.003], L, attack=0.06, tau=0.65, hold=0.35, bright=2100.0)
        place(hc, mul(v1, env_pts(L, [(0.0, 0.0), (0.09, 0.85), (0.72, 1.0), (L, 0.0)])), 0.0, g)
    place(hc, bell(hz(84), 0.9, 0.35, 0.7), 0.04, 0.22)
    s["arc_holy"] = fade_tail(reverb(hc, 0.7, 0.45, 0.32, tail=0.0), 0.28)

    # Baseball Bat / kinetic ram crack + air whoosh.
    L = 0.65
    bt = zeros(L)
    place(bt, enorm(thump(L, 340.0, 95.0, 0.006, 0.055), 0.5))
    place(bt, enorm(tone2(1120.0, 0.22, "sine", 0.0005, 0.04), 0.22))
    whoosh = mul(filt(white(L, 9771), "bp", 900.0, 1.4), env_pts(L, [(0.0, 0.0), (0.04, 0.3), (0.18, 1.0), (0.45, 0.2), (L, 0.0)]))
    place(bt, enorm(whoosh, 0.28))
    s["arc_bat"] = fade_tail(reverb(drive(bt, 1.35), 0.35, 0.4, 0.14, tail=0.0), 0.15)

    # Napalm / flamethrower fiery rush + crackle.
    L = 0.9
    fl = mul(filt(white(L, 9781), "bp", 740.0, 0.9), env_pts(L, [(0.0, 0.0), (0.04, 1.0), (0.45, 0.65), (L, 0.0)]))
    fl2 = ga.crackle(L, 9782, 26, 0.025, 0.5, 1600.0, 5200.0)
    s["arc_flame"] = fade_tail(mix_shares((fl, 0.7), (fl2, 0.3)), 0.2)

    # Teleport shimmer warp.
    L = 0.65
    tf1 = mul(osc(curve(L, [(0.0, 360.0), (0.28, 1480.0), (L, 920.0)], "exp"), L, "sine"), tremolo(L, 26.0, 0.55))
    tf1 = mul(tf1, env_pts(L, [(0.0, 0.0), (0.04, 0.9), (0.35, 0.8), (L, 0.0)]))
    tf2 = bell(hz(88), L, 0.22, 0.6)
    s["arc_tele"] = fade_tail(reverb(mix_shares((tf1, 0.65), (tf2, 0.35)), 0.55, 0.4, 0.24, tail=0.0), 0.18)

    # Proximity mine / homing target lock double-beep.
    L = 0.32
    bp = zeros(L)
    place(bp, tone2(1680.0, 0.1, "sine", 0.002, 0.045), 0.0, 0.85)
    place(bp, tone2(2120.0, 0.12, "sine", 0.002, 0.055), 0.12, 1.0)
    s["arc_beep"] = fade_tail(bp, 0.06)

    # Girder / sentry / monolith metallic clank-thud.
    L = 0.6
    bd = zeros(L)
    place(bd, enorm(thump(L, 145.0, 52.0, 0.015, 0.11), 0.55))
    for ratio, g in ((1.0, 0.7), (2.32, 0.45), (3.85, 0.25)):
        place(bd, tone2(310.0 * ratio, 0.45, "sine", 0.0008, 0.11), 0.0, g * 0.35)
    place(bd, enorm(nz(0.12, 9791, "bp", 1600.0, 1.2, tau=0.025), 0.18))
    s["arc_build"] = fade_tail(reverb(bd, 0.4, 0.45, 0.16, tail=0.0), 0.15)
    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD[k])
    return s


# == Music ===================================================================

def track_battle():
    """A brisk field march: snare rolls, tuba-ish bass, brass stabs and a
    fife line, G mixolydian, 112 bpm."""
    song = ga.Song("arc_loop", 112, 8, "G mixolydian")
    CH = {"G": (43, (55, 59, 62, 67)), "F": (41, (53, 57, 60, 65)), "C": (36, (55, 60, 64, 67)),
          "D": (38, (54, 57, 62, 66)), "Em": (40, (55, 59, 64, 67))}
    prog = ["G", "F", "C", "G", "Em", "C", "D", "D"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.9, 0.25), bar, (0, 8))
        song.hit("snare", ga.dr_snare(0.8, 0.12), bar, (4, 12, 14, 15) if bar % 2 else (4, 12), vel=(0.8, 0.9, 0.45, 0.55))
        song.hit("hats", ga.dr_hat(), bar, (2, 6, 10, 14), vel=(0.5, 0.35))
        song.bass("bass", bar, root, [(0, 3, 0), (4, 3, 7), (8, 3, 12), (12, 3, 7)], ga.sy_bass, kind="round", cut=480.0, env_amt=1.6, sub=1.0, drive_amt=1.3)
        for st, ln, v in ((2, 1, 0.7), (6, 1, 0.55), (10, 1, 0.7), (14, 1, 0.55)):
            for k, m in enumerate(chord[:3]):
                song.add("brass", song.pos(bar, st), ga.brass([hz(m)], song.dur(ln), attack=0.012, tau=0.12, hold=0.02), v)
        ga._pad(song, bar, chord, 1, cut=1200.0, attack=0.4, release=0.5)
    fife = melody("D6:2 B5:2 G5:2 B5:2 D6:4 G6:4 | F6:3 E6:1 D6:2 C6:2 A5:8 | "
                  "C6:2 E6:2 G6:4 E6:2 C6:2 G5:4 | B5:2 A5:2 G5:4 D5:8 | "
                  "E6:2 D6:2 B5:2 G5:2 E5:4 G5:4 | C6:3 B5:1 A5:2 G5:2 E5:8 | "
                  "D6:2 F#6:2 A6:4 F#6:2 D6:2 A5:4 | D6:4 C6:4 A5:4 F#5:4")
    song.notes("fife", 0, fife, ga.chip, duty=0.5, tau=0.12, cutoff=5200.0)
    levels = {"kick": -15.0, "snare": -19.0, "hats": -25.0, "bass": -13.0, "brass": -20.0, "pad": -24.0, "fife": -18.0}
    sends = {"fife": {"echo:3": 0.18, "verb": 0.25}, "brass": {"verb": 0.25}, "pad": {"verb": 0.3}, "snare": {"verb": 0.2}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "brass": 0.25}, target=MUSIC_LUFS - 3.0)


def track_menu():
    """Dusk over the range: slow pad, plucked guitar and a lone horn, D minor, 76 bpm."""
    song = ga.Song("arc_menu_loop", 76, 8, "D minor")
    CH = {"Dm": (38, (57, 62, 65, 69)), "Bb": (46, (58, 62, 65, 70)), "F": (41, (57, 60, 65, 69)),
          "C": (36, (55, 60, 64, 67)), "Gm": (43, (58, 62, 67, 70)), "A": (45, (57, 61, 64, 69))}
    prog = ["Dm", "Bb", "F", "C", "Gm", "Dm", "Bb", "A"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.6, 0.3), bar, (0,))
        song.hit("shaker", ga.dr_shaker(), bar, (4, 12), vel=(0.4, 0.3))
        song.bass("bass", bar, root, [(0, 8, 0), (8, 6, 7)], ga.sy_bass, kind="round", cut=380.0, env_amt=1.0, sub=0.9, drive_amt=1.0)
        for k, st in enumerate((0, 3, 6, 8, 11, 14)):
            m = chord[k % len(chord)]
            song.add("pluck", song.pos(bar, st), ga.sy_pluck(hz(m), song.dur(3), bright=2600.0, decay=0.3), 0.7)
        ga._pad(song, bar, chord, 1, cut=1000.0, attack=0.9, release=1.0)
    horn = melody("A4:6 D5:2 F5:8 | E5:4 D5:4 C5:8 | F5:6 A5:2 G5:4 F5:4 | E5:12 r:4 | "
                  "D5:6 G5:2 Bb5:8 | A5:4 F5:4 D5:8 | D5:4 F5:4 Bb5:4 A5:4 | A5:8 C#5:8")
    song.notes("horn", 0, horn, lambda f, d, **k: ga.brass([f], d, attack=0.08, tau=0.6, hold=0.2, bright=1600.0))
    levels = {"kick": -18.0, "shaker": -25.0, "bass": -15.0, "pluck": -17.0, "pad": -19.0, "horn": -17.0}
    sends = {"horn": {"echo:3": 0.2, "verb": 0.45}, "pluck": {"verb": 0.25}, "pad": {"verb": 0.35}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "pluck": 0.2}, target=MUSIC_LUFS - 3.0)


TRACKS = {"arc_loop": track_battle, "arc_menu_loop": track_menu}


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
    for nm, x in arc_sfx().items():
        write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    jobs = ["arc_loop", "arc_menu_loop", "sfx"]
    only = sys.argv[1:]
    if only:
        jobs = [j for j in jobs if j in only]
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
