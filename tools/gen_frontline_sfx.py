#!/usr/bin/env python3
"""Synthesizes Frontline's sound effects (44.1 kHz, 16-bit mono WAV).

Run from project root:  python3 tools/gen_frontline_sfx.py [name ...]
(names, or parts of them, render only those effects)

Everything belongs to the world of the medieval music (gen_frontline_audio.py):
real materials (parchment, wood, mail, stone, ice, fire), the song's own lute,
psaltery, choir, horn and frame drum for anything tuned, notes only from the D
minor pentatonic (D F G A C) so no effect clashes with a chord, and one shared
stone hall. LOUD is the whole mix: the game plays the files as they are.
Which event plays what: scripts/frontline/front_sound.gd.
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
    RATE, TAU, n, hz, midi, zeros, fit, mul, place, layer, curve, env_ad, env_pts, osc, filt,
    drive, voice, master_to, write_wav, nz, thump, crackle, enorm, fade_tail,
)
from gen_frontline_audio import (  # noqa: E402
    choir_note, frame_drum, lute_note, psaltery_note, tower_bell,
)

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "sfx")

# Loudest 200 ms of each effect (LUFS). The music sits near -21 in the game.
LOUD = {
    # hands and menus: felt more than heard
    "front_hover": -28.0, "front_tick": -23.0, "front_pick": -21.0, "front_back": -22.0,
    "front_card_1": -22.0, "front_card_2": -22.0, "front_card_3": -22.0, "front_shuffle": -19.0,
    "front_confirm": -18.0, "front_turn": -18.0, "front_pass": -16.0,
    # cards and units
    "front_play": -18.0, "front_rival": -17.0,
    "front_land_suns": -15.0, "front_land_tides": -15.5, "front_land_leaves": -15.5, "front_land_stars": -15.0,
    "front_land_heavy": -13.0, "front_wolf": -19.0, "front_raven": -20.0, "front_dragon": -14.0,
    # strikes: setting off, then landing
    "front_swing": -20.0, "front_cast_fire": -19.0, "front_cast_ice": -20.0, "front_cast_void": -19.0,
    "front_hit_blade_1": -13.5, "front_hit_blade_2": -13.5, "front_hit_blade_3": -13.5,
    "front_hit_fire": -13.0, "front_hit_ice": -13.5, "front_hit_void": -13.5,
    "front_burn": -17.0, "front_explode": -11.0, "front_block": -13.0,
    "front_destroy_1": -12.0, "front_destroy_2": -12.0, "front_smite": -10.5,
    # magic
    "front_shield": -17.0, "front_surge": -13.0, "front_mark": -17.0, "front_steal": -14.0,
    "front_ward": -12.5, "front_revive": -14.0,
    "front_buff_1": -17.5, "front_buff_2": -17.5, "front_buff_3": -17.5, "front_buff_4": -17.5,
    "front_buff_5": -17.5, "front_buff_6": -17.5,
    "front_wildfire": -14.0, "front_blizzard": -14.5, "front_bloom": -16.0, "front_sanctuary": -15.0,
    "front_clear": -18.0,
    # the match
    "front_round": -13.0, "front_round_win": -12.0, "front_round_loss": -13.0,
    "front_match_win": -10.5, "front_match_loss": -12.0,
    # the campaign between battles
    "front_coin": -19.0, "front_travel": -17.5, "front_fire": -19.0, "front_page": -20.0, "front_act": -11.5,
}


# --- Materials ----------------------------------------------------------------

def mix(*parts):
    """mix((samples, energy share[, offset]), ...): layers balanced by energy."""
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def hall(x, wet=0.22, tail=0.9, size=0.72):
    out = ga.reverb(x, size=size, damp=0.55, wet=wet, tail=tail, predelay=0.012)
    return fade_tail(out, min(0.5, tail * 0.7))


def modal(partials, L, attack=0.0008):
    """Struck object: decaying sines, [(Hz, gain, tau), ...]."""
    out = zeros(L)
    for f, g, tau in partials:
        if f < RATE * 0.42:
            d = min(L, tau * 7.0)
            place(out, mul(osc(f, d), env_ad(d, attack, tau)), 0.0, g)
    return fit(out, L)


def metal(f, L, tau, seed, count=11, tilt=0.55):
    """Blade, mail or shield rim: dense inharmonic partials that beat."""
    rng = random.Random(seed)
    parts, r = [], 1.0
    for k in range(count):
        t = tau / (1.0 + 0.32 * k) * rng.uniform(0.8, 1.2)
        g = 1.0 / (1 + k) ** tilt * rng.uniform(0.6, 1.0)
        parts += [(f * r, g, t), (f * r * rng.uniform(1.003, 1.009), g * 0.6, t * 0.9)]
        r += rng.uniform(0.38, 0.72)
    return modal(parts, L)


def wood(f, L, seed, tau=0.035):
    return mix((modal([(f, 1.0, tau), (f * 2.41, 0.5, tau * 0.6), (f * 4.2, 0.25, tau * 0.35)], L), 0.75),
               (nz(min(L, 0.03), seed, "bp", f * 3.5, 1.0, tau=0.005), 0.25))


def glass(L, seed, count, t1, lo=2300.0, hi=7000.0, tau=0.045):
    """Splinters of ice ringing as they scatter, densest at the start."""
    rng = random.Random(seed)
    out = zeros(L)
    for _ in range(count):
        t = t1 * rng.random() ** 2.0
        f = lo * (hi / lo) ** rng.random()
        k = tau * rng.uniform(0.4, 1.3)
        d = min(L - t, k * 6.0)
        if d > 0.01:
            place(out, mul(osc(f, d, phase=rng.random()), env_ad(d, 0.0006, k)), t, rng.uniform(0.3, 1.0) * (1.0 - 0.6 * t / t1))
    return fit(out, L)


def bump(L, peak, power=2.0):
    """Envelope of something passing by: rises to `peak`, falls away."""
    out = []
    for i in range(n(L)):
        t = i / RATE
        x = t / peak if t < peak else 1.0 - (t - peak) / (L - peak)
        out.append(max(0.0, math.sin(0.5 * math.pi * min(1.0, x))) ** power)
    return out


def whoosh(L, peak, f0, f1, f2, seed, q=1.1, power=2.0):
    x = filt(ga.white(L, seed), "bp", curve(L, [(0.0, f0), (peak, f1), (L, f2)]), q)
    return mul(filt(x, "hp", 90.0), bump(L, peak, power))


def paper(L, seed, bright=4200.0, grains=26):
    """Parchment: a soft slide made of tiny fibre crackles."""
    slide = mul(filt(ga.white(L, seed), "bp", bright, 0.8), bump(L, L * 0.35, 1.5))
    return mix((slide, 0.55), (crackle(L, seed + 1, grains, 0.0, L * 0.8, bright * 0.5, bright * 1.5, 0.004, 0.5), 0.45))


def flutter(L, seed, rate=11.0, depth=0.6):
    """Unsteady gain like a flame's."""
    rng = random.Random(seed)
    pts, t = [], 0.0
    while t < L:
        pts.append((t, 1.0 - depth * rng.random()))
        t += rng.uniform(0.5, 1.5) / rate
    return curve(L, pts + [(L, 1.0 - depth)], "lin")


def fire(L, peak, seed, body=700.0, sparks=30):
    roar = filt(ga.white(L, seed), "lp", curve(L, [(0.0, body * 0.5), (peak, body * 2.2), (L, body * 0.5)]), 0.8)
    hiss = filt(ga.white(L, seed + 1), "bp", 2600.0, 0.7)
    e = mul(bump(L, peak, 1.6), flutter(L, seed + 2))
    return mix((mul(filt(roar, "hp", 70.0), e), 0.72), (mul(hiss, e), 0.12),
               (crackle(L, seed + 3, sparks, peak * 0.4, L * 0.95, 1400.0, 5200.0, 0.007, 0.6), 0.16))


def rustle(L, seed, count=70, lo=1800.0, hi=5600.0):
    leaves = crackle(L, seed, count, 0.0, L * 0.95, lo, hi, 0.014, 0.8)
    return mix((leaves, 0.7), (mul(filt(ga.white(L, seed + 5), "bp", 3300.0, 0.7), bump(L, L * 0.2)), 0.3))


def boom(L, f0=95.0, f1=50.0, tau=0.22, seed=1):
    """Big war drum: slack skin, deep shell."""
    return mix((thump(L, f0 * 1.5, f1, 0.03, tau, attack=0.003), 0.8),
               (modal([(f1 * 2.3, 1.0, tau * 0.4), (f1 * 3.6, 0.5, tau * 0.25)], L, 0.003), 0.12),
               (nz(min(L, 0.2), seed, "lp", 900.0, attack=0.002, tau=0.03), 0.08))


def horn(name, L, seed, peak=0.10, soft=0.0, release=0.35):
    """Natural war horn: overtones open up as it is blown harder."""
    rng = random.Random(seed)
    f = hz(midi(name))
    env = env_pts(L, [(0.0, 0.0), (peak, 1.0), (peak + 0.12, 0.82), (max(peak + 0.13, L - release), 0.74), (L, 0.0)])
    out = zeros(L)
    for det in (1.0, rng.uniform(1.002, 1.005), rng.uniform(0.995, 0.998)):
        drift = rng.uniform(4.2, 5.4)
        ph = rng.random()
        fr = []
        for i in range(n(L)):
            t = i / RATE
            fr.append(f * det * (1.0 - 0.03 * math.exp(-t / 0.03)) * (1.0 + 0.0025 * min(1.0, t * 1.5) * math.sin(TAU * (drift * t + ph))))
        for k in range(1, 11):
            if f * k > 5200.0:
                break
            g = 1.0 / k ** (0.75 + soft)
            place(out, mul(osc([v * k for v in fr], phase=rng.random()), [e ** (0.8 + 0.28 * k) for e in env]), 0.0, g)
    breath = mul(filt(ga.white(L, seed), "bp", f * 3.0, 0.8), env)
    return mix((filt(out, "peak", 520.0, 1.0, 3.0), 0.985), (breath, 0.015))


def harp(names, step, L, seed, note=psaltery_note, slow=0.0):
    out = zeros(L)
    for i, name in enumerate(names):
        t = i * step + slow * i * i
        place(out, note(hz(midi(name)), seed + 7 * i), t, 0.75 + 0.25 * (i + 1) / len(names))
    return fade_tail(fit(out, L), min(0.6, L * 0.4))


def bell_toll(L):
    return fade_tail(fit(tower_bell(hz(midi("D4"))), L), L * 0.5)


def choir(names, seconds):
    return layer(*[(choir_note(hz(midi(m)), seconds, i), 1.0) for i, m in enumerate(names)])


def swelled(x, L, peak, power=2.0):
    return mul(fit(x, L), bump(L, peak, power))


# --- Hands and menus ------------------------------------------------------------

def hover():
    return paper(0.07, 11, 5200.0, 8)


def tick():
    return wood(640.0, 0.12, 21, 0.018)


def pick():
    return mix((paper(0.16, 31, 3800.0), 0.6), (wood(420.0, 0.12, 33, 0.02), 0.4, 0.05))


def back():
    return mix((paper(0.13, 41, 2800.0, 14), 0.5), (wood(330.0, 0.12, 43, 0.022), 0.5, 0.04))


def card(k):
    snap = nz(0.03, 53 + k, "bp", 2600.0 + 350 * k, 1.2, tau=0.006)
    return mix((paper(0.15, 50 + 10 * k, 3700.0 + 400 * k, 18), 0.6), (snap, 0.25, 0.075), (wood(300.0 + 25 * k, 0.1, 57 + k, 0.014), 0.15, 0.08))


def shuffle():
    out = zeros(0.62)
    for k in range(7):
        place(out, enorm(card(k % 3 + 1)), 0.055 * k + 0.004 * (k % 3), 0.55 + 0.08 * k)
    return place(out, enorm(wood(290.0, 0.14, 65, 0.025)), 0.44, 0.8)


def confirm():
    """A seal pressed onto the table."""
    return hall(mix((wood(210.0, 0.25, 71, 0.05), 0.6), (thump(0.25, 130.0, 80.0, 0.02, 0.05), 0.25),
                    (harp(["D4", "A4"], 0.03, 0.9, 73, lute_note), 0.15, 0.02)), 0.16, 0.5)


def turn():
    return hall(harp(["D4", "A4", "D5"], 0.085, 1.5, 81, lute_note), 0.3, 0.9)


def give_up():
    """Passing: the gate is barred and the lute falls back home."""
    return hall(mix((wood(140.0, 0.4, 91, 0.07), 0.35), (frame_drum(92, True), 0.35),
                    (harp(["A3", "D3"], 0.2, 1.5, 93, lute_note), 0.30, 0.08)), 0.28, 0.9)


# --- Cards and units ---------------------------------------------------------------

def play():
    return mix((whoosh(0.34, 0.12, 500.0, 1700.0, 700.0, 101), 0.6), (paper(0.2, 102, 3400.0), 0.4))


def rival():
    return hall(mix((frame_drum(111, True), 0.55), (whoosh(0.42, 0.16, 350.0, 1100.0, 450.0, 112), 0.3), (paper(0.24, 113, 2700.0), 0.15)), 0.3, 0.8)


def footfall(L, seed, f=78.0):
    return mix((thump(L, f * 1.9, f, 0.018, 0.07, attack=0.0015), 0.75), (nz(L, seed, "lp", 750.0, tau=0.045), 0.25))


def land_suns():
    """Mailed boots."""
    mail = layer((metal(880.0, 0.4, 0.05, 121), 1.0), (metal(1240.0, 0.4, 0.04, 122), 0.6, 0.035), (metal(1010.0, 0.4, 0.04, 123), 0.4, 0.085))
    return hall(mix((footfall(0.4, 124), 0.66), (mail, 0.22), (fire(0.4, 0.08, 125, 600.0, 10), 0.12)), 0.18, 0.6)


def land_tides():
    """A cloaked step on frozen ground."""
    frost = crackle(0.4, 131, 26, 0.0, 0.26, 2400.0, 6400.0, 0.006, 0.8)
    return hall(mix((footfall(0.4, 132, 74.0), 0.66), (whoosh(0.34, 0.07, 900.0, 1500.0, 600.0, 133), 0.14), (frost, 0.12), (glass(0.5, 134, 7, 0.16), 0.08)), 0.24, 0.7)


def land_leaves():
    """Paws and roots through undergrowth."""
    return hall(mix((footfall(0.35, 141, 86.0), 0.5), (footfall(0.3, 142, 98.0), 0.14, 0.075), (rustle(0.45, 143, 60), 0.24), (wood(230.0, 0.2, 144, 0.03), 0.12, 0.01)), 0.18, 0.6)


def land_stars():
    """A shield set down on flagstones."""
    stone = mix((modal([(172.0, 1.0, 0.05), (395.0, 0.7, 0.03), (930.0, 0.4, 0.015)], 0.3), 0.6), (crackle(0.35, 151, 16, 0.01, 0.25, 700.0, 2600.0, 0.01), 0.4))
    return hall(mix((footfall(0.4, 152, 66.0), 0.6), (stone, 0.26), (metal(587.0, 0.6, 0.11, 153), 0.14)), 0.22, 0.7)


def land_heavy():
    """Added under aces and giants."""
    grit = crackle(0.8, 161, 40, 0.02, 0.6, 300.0, 1800.0, 0.018, 1.2)
    return hall(mix((boom(0.9, 100.0, 43.0, 0.2, 162), 0.82), (grit, 0.18)), 0.25, 0.9)


def wolf():
    L = 1.0
    f = curve(L, [(0.0, 330.0), (0.16, 560.0), (0.45, 587.0), (0.75, 540.0), (L, 380.0)])
    f = [v * (1.0 + 0.008 * math.sin(TAU * 5.5 * i / RATE)) for i, v in enumerate(f)]
    x = voice(f, L, [(0.0, "u"), (0.3, "o"), (L, "u")], 1.25, 0.08, seed=171)
    return hall(mul(x, env_pts(L, [(0.0, 0.0), (0.12, 0.8), (0.45, 1.0), (0.75, 0.6), (L, 0.0)])), 0.5, 1.0, 0.85)


def raven():
    out = zeros(0.62)
    for k, (t, d, p) in enumerate(((0.0, 0.2, 1.0), (0.28, 0.26, 0.92))):
        f = curve(d, [(0.0, 470.0 * p), (d * 0.3, 560.0 * p), (d, 400.0 * p)])
        rasp = [0.45 + 0.55 * abs(math.sin(TAU * 38.0 * i / RATE)) for i in range(n(d))]  # the croak
        x = mul(voice(f, d, [(0.0, "a"), (d, "e")], 1.35, 0.5, (190.0, 230.0, 320.0), 181 + k), rasp)
        place(out, mul(x, env_pts(d, [(0.0, 0.0), (0.025, 1.0), (d * 0.6, 0.8), (d, 0.0)])), t, 1.0 - 0.2 * k)
    wings = zeros(0.62)
    for k in range(4):
        place(wings, whoosh(0.13, 0.04, 300.0, 700.0, 300.0, 185 + k), 0.03 + 0.14 * k, 1.0 - 0.15 * k)
    return hall(mix((out, 0.6), (wings, 0.4)), 0.35, 0.8)


def dragon():
    L = 1.15
    f = curve(L, [(0.0, 62.0), (0.22, 104.0), (0.6, 84.0), (L, 46.0)])
    rng = random.Random(191)
    f = [v * (1.0 + 0.05 * math.sin(TAU * 23.0 * i / RATE) + 0.02 * rng.uniform(-1, 1)) for i, v in enumerate(f)]
    throat = voice(f, L, [(0.0, "o"), (0.25, "a"), (L, "u")], 0.72, 0.9, (150.0, 190.0, 280.0), 192)
    e = env_pts(L, [(0.0, 0.0), (0.14, 1.0), (0.5, 0.85), (L, 0.0)])
    roar = drive(ga.norm(mul(throat, mul(e, flutter(L, 193, 26.0, 0.45)))), 2.2)
    return hall(mix((roar, 0.72), (fire(L, 0.35, 194, 650.0, 24), 0.28)), 0.3, 1.0)


# --- Strikes ------------------------------------------------------------------------
# A hit travels for 0.34 s (FrontBeats.TRAVEL), so the launch swells into it.

def swing():
    return mix((whoosh(0.36, 0.24, 420.0, 1900.0, 900.0, 201, 1.5, 2.4), 0.85), (metal(2350.0, 0.4, 0.09, 202, 6), 0.15, 0.03))


def cast_fire():
    return mix((fire(0.44, 0.28, 211, 800.0, 16), 0.8), (whoosh(0.4, 0.27, 260.0, 950.0, 420.0, 212), 0.2))


def cast_ice():
    ring = swelled(glass(0.44, 221, 22, 0.42, 2600.0, 6400.0, 0.12), 0.44, 0.28)
    return mix((whoosh(0.42, 0.28, 1100.0, 3400.0, 1800.0, 222, 1.3), 0.62), (ring, 0.38))


def cast_void():
    L = 0.46
    low = swelled(voice(curve(L, [(0.0, 73.4), (L, 146.8)]), L, [(0.0, "u"), (L, "o")], 0.8, 0.4, seed=231), L, 0.33, 2.5)
    return mix((low, 0.6), (whoosh(L, 0.33, 180.0, 620.0, 300.0, 232, 1.4, 2.5), 0.4))


def hit_blade(k):
    f = (930.0, 1090.0, 830.0)[k - 1]
    clash = layer((metal(f, 0.6, 0.075, 240 + k), 1.0), (metal(f * 1.63, 0.5, 0.05, 250 + k), 0.6, 0.006), (metal(f * 0.71, 0.5, 0.04, 260 + k), 0.4, 0.045))
    return hall(mix((clash, 0.32), (nz(0.06, 270 + k, "bp", 3000.0, 0.8, tau=0.009), 0.12),
                    (thump(0.3, 210.0, 82.0, 0.014, 0.06), 0.42), (nz(0.2, 280 + k, "bp", 520.0, 0.9, tau=0.035), 0.14)), 0.2, 0.7)


def hit_fire():
    return hall(mix((boom(0.5, 110.0, 56.0, 0.11, 291), 0.46), (fire(0.7, 0.045, 292, 1000.0, 34), 0.42), (nz(0.1, 293, "bp", 1500.0, 0.7, tau=0.02), 0.12)), 0.2, 0.7)


def hit_ice():
    crack = layer((nz(0.05, 301, "bp", 2400.0, 0.9, tau=0.007), 1.0), (nz(0.04, 302, "bp", 3600.0, 1.0, tau=0.006), 0.6, 0.022))
    return hall(mix((crack, 0.24), (glass(0.6, 303, 34, 0.3), 0.26), (thump(0.3, 180.0, 88.0, 0.015, 0.055), 0.38), (crackle(0.4, 304, 24, 0.02, 0.32, 1800.0, 5200.0, 0.006), 0.12)), 0.26, 0.8)


def hit_void():
    L = 0.6
    groan = mul(filt(osc(curve(L, [(0.0, 147.0), (L, 73.0)]), L, "saw"), "lp", 620.0, 1.2), env_ad(L, 0.004, 0.13))
    return hall(mix((boom(0.6, 90.0, 44.0, 0.13, 311), 0.5), (groan, 0.2), (whoosh(L, 0.05, 1500.0, 700.0, 180.0, 312, 1.2, 1.2), 0.3)), 0.34, 0.9)


def burn():
    return hall(fire(0.75, 0.2, 321, 850.0, 40), 0.14, 0.5)


def explode():
    debris = crackle(1.0, 331, 60, 0.05, 0.85, 500.0, 3200.0, 0.016, 1.1)
    return hall(mix((boom(0.9, 125.0, 42.0, 0.19, 332), 0.5), (fire(1.1, 0.06, 333, 900.0, 40), 0.3), (nz(0.3, 334, "lp", 2200.0, tau=0.05), 0.12), (debris, 0.08)), 0.28, 1.1)


def block():
    """The blow rings off the shield, and the ward splinters."""
    rim = metal(392.0, 1.0, 0.17, 341, 12, 0.45)
    return hall(mix((rim, 0.36), (thump(0.3, 240.0, 118.0, 0.012, 0.05), 0.3), (nz(0.04, 342, "bp", 2600.0, 0.8, tau=0.007), 0.12), (glass(0.6, 343, 26, 0.3, 2100.0, 6000.0), 0.22, 0.02)), 0.26, 0.9)


def destroy(k):
    """Shield and armour give way, then the body falls."""
    s = 350 + 20 * k
    split = layer((wood(190.0 + 20 * k, 0.3, s, 0.045), 1.0), (wood(265.0 - 20 * k, 0.3, s + 1, 0.035), 0.7, 0.05), (wood(150.0, 0.3, s + 2, 0.05), 0.6, 0.12))
    scatter = layer((metal(720.0 + 90 * k, 0.4, 0.06, s + 3), 1.0, 0.07), (metal(1050.0, 0.4, 0.05, s + 4), 0.6, 0.18), (metal(900.0, 0.4, 0.05, s + 5), 0.4, 0.30))
    return hall(mix((boom(0.8, 105.0, 46.0, 0.15, s + 6), 0.52), (split, 0.18), (scatter, 0.08), (crackle(0.8, s + 7, 46, 0.02, 0.65, 400.0, 2600.0, 0.016), 0.14), (nz(0.4, s + 8, "lp", 1100.0, tau=0.07), 0.08)), 0.28, 1.0)


def smite():
    """A pillar of light from the sky."""
    L = 1.2
    crack = layer((nz(0.12, 401, "hp", 1400.0, tau=0.016), 1.0), (nz(0.1, 402, "bp", 2300.0, 0.7, tau=0.02), 0.7, 0.035), (nz(0.1, 403, "bp", 1500.0, 0.7, tau=0.02), 0.5, 0.08))
    roll = mul(filt(ga.white(L, 404), "lp", 420.0), mul(env_ad(L, 0.01, 0.3), flutter(L, 405, 14.0, 0.7)))
    return hall(mix((boom(1.0, 115.0, 40.0, 0.22, 406), 0.44), (crack, 0.16), (roll, 0.24), (bell_toll(1.8), 0.16)), 0.34, 1.3)


# --- Magic ----------------------------------------------------------------------------

def shield():
    return hall(mix((harp(["D5", "A5"], 0.055, 1.2, 411), 0.5), (metal(587.3, 0.9, 0.16, 412, 7, 0.9), 0.3), (whoosh(0.4, 0.14, 1200.0, 3200.0, 2000.0, 413, 1.4), 0.2)), 0.36, 0.9)


BUFF_NOTES = ("D5", "F5", "G5", "A5", "C6", "D6")


def buff(k):
    """One step of a rising harp run: allies lifted in a row climb the scale."""
    f = BUFF_NOTES[k - 1]
    low = {"D5": "D4", "F5": "F4", "G5": "G4", "A5": "A4", "C6": "C5", "D6": "D5"}[f]
    return hall(mix((harp([f], 0.0, 1.0, 420 + k), 0.62), (harp([low], 0.0, 1.0, 430 + k, lute_note), 0.24), (rustle(0.35, 440 + k, 26, 2600.0, 6000.0), 0.14)), 0.34, 0.8)


def surge():
    """Solar Fury: fire and horns climb together."""
    L = 1.3
    return hall(mix((fire(L, 0.4, 451, 900.0, 50), 0.34), (horn("D3", L, 452, 0.3), 0.22), (horn("A3", L - 0.1, 453, 0.3), 0.2, 0.08), (boom(0.8, 100.0, 48.0, 0.16, 454), 0.24)), 0.3, 1.1)


def mark():
    """A curse whispered: breath, then a low far bell."""
    whisper = mul(voice(curve(0.5, [(0.0, 110.0), (0.5, 98.0)]), 0.5, [(0.0, "i"), (0.2, "e"), (0.5, "u")], 1.1, 6.0, seed=461), bump(0.5, 0.12))
    return hall(mix((whisper, 0.42), (fade_tail(fit(tower_bell(hz(midi("A3"))), 1.3), 0.7), 0.4), (frame_drum(462, True), 0.18)), 0.4, 1.0)


def steal():
    """Breathed in backwards for 0.55 s (FrontBeats), then gone."""
    L = 0.56
    suck = [a * b for a, b in zip(fit(choir(["D3", "A3", "D4"], 1.2)[n(0.7):], L), [(i / n(L)) ** 2.6 for i in range(n(L))])]
    wind = mul(filt(ga.white(L, 471), "bp", curve(L, [(0.0, 240.0), (L, 1900.0)]), 1.4), [(i / n(L)) ** 3.0 for i in range(n(L))])
    return hall(mix((fade_tail(suck, 0.02), 0.34), (fade_tail(wind, 0.02), 0.26), (boom(0.7, 95.0, 46.0, 0.14, 472), 0.28, L - 0.01), (whoosh(0.5, 0.04, 1400.0, 700.0, 200.0, 473, 1.2, 1.2), 0.12, L - 0.01)), 0.36, 1.0)


def ward():
    """The rune flares and the enemy spell shatters on it."""
    return hall(mix((bell_toll(2.0), 0.24), (metal(440.0, 1.1, 0.2, 481, 12, 0.5), 0.2), (glass(0.9, 482, 60, 0.5, 1900.0, 7000.0, 0.09), 0.26), (thump(0.4, 200.0, 73.0, 0.02, 0.09), 0.3)), 0.36, 1.2)


def revive():
    return hall(mix((fade_tail(fit(choir(["D3", "A3", "D4"], 0.9), 2.2), 0.8), 0.45), (harp(["D4", "G4", "A4", "D5", "A5"], 0.11, 2.0, 491), 0.35), (bell_toll(2.0), 0.2, 0.44)), 0.36, 1.1)


# Weather sets off with the wave and is at its height as it lands 0.34 s later.

def wildfire():
    return hall(mix((fire(1.7, 0.4, 501, 950.0, 90), 0.8), (boom(0.8, 95.0, 48.0, 0.16, 502), 0.2, 0.33)), 0.22, 0.9)


def blizzard():
    L = 1.9
    def gust(f0, f1, seed, q):
        x = filt(ga.white(L, seed), "bp", curve(L, [(0.0, f0), (0.42, f1), (1.0, f0 * 1.3), (L, f0 * 0.7)]), q)
        return mul(x, mul(bump(L, 0.42, 1.4), flutter(L, seed + 1, 5.0, 0.5)))
    return hall(mix((gust(420.0, 900.0, 511, 3.5), 0.5), (gust(900.0, 2100.0, 513, 2.5), 0.24), (glass(L, 515, 40, 1.4, 2800.0, 7000.0, 0.09), 0.12, 0.2), (thump(0.5, 130.0, 62.0, 0.03, 0.12), 0.14, 0.34)), 0.36, 1.0)


def bloom():
    return hall(mix((rustle(1.4, 521, 150), 0.34), (harp(["D4", "F4", "A4", "C5", "D5"], 0.085, 1.9, 522), 0.5, 0.06), (whoosh(0.9, 0.35, 500.0, 1300.0, 600.0, 523), 0.16)), 0.36, 1.0)


def sanctuary():
    return hall(mix((fade_tail(fit(choir(["D3", "A3", "D4", "A4"], 0.7), 2.1), 0.8), 0.5), (harp(["A4", "D5", "A5"], 0.13, 1.8, 531), 0.28, 0.2), (bell_toll(2.0), 0.22, 0.3)), 0.36, 1.0)


def clear():
    return hall(mix((whoosh(0.9, 0.3, 1400.0, 800.0, 260.0, 541, 1.0, 1.6), 0.7), (harp(["A4", "D5"], 0.12, 1.2, 542), 0.3, 0.16)), 0.34, 0.9)


# --- The match --------------------------------------------------------------------------

def horns(notes, L):
    """[(at, note, seconds, gain), ...]"""
    out = zeros(L)
    for i, (at, name, sec, g) in enumerate(notes):
        place(out, enorm(horn(name, sec, 600 + 13 * i + n(at) % 97, 0.07 if sec < 0.4 else 0.1), sec), at, g)
    return out


def drums(hits, L):
    out = zeros(L)
    for i, (at, g) in enumerate(hits):
        place(out, enorm(boom(0.9, 98.0, 49.0, 0.2, 640 + i)), at, g)
    return out


def round_start():
    L = 1.7
    return hall(mix((drums([(0.0, 0.7), (0.24, 0.5), (0.48, 1.0)], L), 0.6), (horns([(0.48, "D3", 1.0, 1.0), (0.48, "A3", 1.0, 0.8)], L), 0.4)), 0.32, 1.2)


def round_win():
    L = 1.7
    h = horns([(0.0, "D3", 0.24, 0.8), (0.0, "A3", 0.24, 0.8), (0.24, "G3", 0.24, 0.8), (0.24, "D4", 0.24, 0.8),
               (0.48, "D3", 1.1, 0.8), (0.48, "A3", 1.1, 0.9), (0.48, "D4", 1.1, 1.0)], L)
    return hall(mix((h, 0.58), (drums([(0.0, 0.6), (0.24, 0.5), (0.48, 1.0)], L), 0.34), (harp(["D5", "A5"], 0.06, 1.2, 651), 0.08, 0.5)), 0.32, 1.2)


def round_loss():
    L = 1.8
    h = horns([(0.0, "A3", 0.42, 0.9), (0.42, "G3", 0.42, 0.8), (0.84, "D3", 0.95, 1.0)], L)
    return hall(mix((filt(h, "lp", 1100.0), 0.62), (drums([(0.0, 0.5), (0.84, 1.0)], L), 0.38)), 0.36, 1.2)


def match_win():
    L = 4.2
    q = 0.21
    h = horns([(0.0, "D3", q, 0.8), (0.0, "A3", q, 0.8), (q, "A3", q, 0.7), (q, "D4", q, 0.8), (2 * q, "A3", q, 0.7), (2 * q, "D4", q, 0.8),
               (3 * q, "C4", 2 * q, 0.8), (3 * q, "G4", 2 * q, 0.9), (3 * q, "C3", 2 * q, 0.8), (5 * q, "G3", q, 0.7), (5 * q, "D4", q, 0.8),
               (6 * q, "D3", 2.6, 0.9), (6 * q, "A3", 2.6, 0.9), (6 * q, "D4", 2.6, 0.9), (6 * q, "A4", 2.6, 0.9)], L)
    d = drums([(0.0, 0.8), (q, 0.4), (2 * q, 0.5), (3 * q, 0.9), (5 * q, 0.5), (6 * q, 1.2), (8 * q, 0.5), (9 * q, 0.6), (10 * q, 0.9)], L)
    ch = fade_tail(fit(choir(["D3", "A3", "D4", "A4"], 2.0), 2.9), 0.8)
    return hall(mix((h, 0.48), (d, 0.28), (ch, 0.14, 6 * q - 0.35), (bell_toll(2.9), 0.1, 6 * q)), 0.34, 1.6)


def match_loss():
    L = 3.6
    h = horns([(0.0, "D3", 0.8, 0.8), (0.0, "F3", 0.8, 0.7), (0.8, "C3", 0.8, 0.8), (0.8, "G3", 0.8, 0.6), (1.6, "A2", 1.8, 1.0), (1.6, "D3", 1.8, 0.8)], L)
    ch = fade_tail(fit(choir(["D3", "A3"], 1.6), 3.0), 1.0)
    return hall(mix((filt(h, "lp", 900.0), 0.5), (drums([(0.0, 0.6), (0.8, 0.5), (1.6, 1.0)], L), 0.22), (ch, 0.14, 0.6), (bell_toll(2.4), 0.14, 1.6)), 0.38, 1.6)


# --- The campaign -------------------------------------------------------------------------

def coin():
    """A few struck coins dropped into a purse."""
    rng = random.Random(701)
    ring = zeros(0.55)
    for k, t in enumerate((0.0, 0.055, 0.095, 0.165, 0.25)):
        f = 2350.0 * rng.uniform(0.85, 1.25)
        place(ring, modal([(f, 1.0, 0.05), (f * 1.006, 0.7, 0.045), (f * 1.52, 0.6, 0.035), (f * 2.31, 0.35, 0.02)], 0.3), t, 1.0 - 0.13 * k)
    return hall(mix((ring, 0.62), (paper(0.3, 702, 2300.0, 16), 0.2, 0.02), (thump(0.2, 170.0, 95.0, 0.012, 0.03), 0.18, 0.25)), 0.14, 0.5)


def travel():
    """Four hooves on a dirt road, walking off."""
    out = zeros(0.95)
    for k, (t, f) in enumerate(((0.0, 300.0), (0.19, 235.0), (0.38, 290.0), (0.57, 225.0))):
        hoof = mix((wood(f, 0.16, 711 + k, 0.022), 0.5), (footfall(0.25, 715 + k, 84.0), 0.38), (crackle(0.2, 719 + k, 10, 0.0, 0.13, 900.0, 2800.0, 0.008), 0.12))
        place(out, enorm(hoof), t, 1.0 - 0.16 * k)
    return hall(out, 0.16, 0.6)


def campfire():
    """Logs catch, crackle, and settle."""
    return hall(mix((fire(2.0, 0.45, 721, 520.0, 60), 0.72), (crackle(2.0, 725, 26, 0.1, 1.8, 900.0, 3600.0, 0.014, 0.9), 0.18),
                    (harp(["D4", "A4", "F4"], 0.24, 1.7, 727, lute_note), 0.1, 0.25)), 0.16, 0.7)


def page():
    """A heavy leaf turned over and laid down."""
    lift = mul(filt(ga.white(0.42, 731), "bp", curve(0.42, [(0.0, 1700.0), (0.26, 3900.0), (0.42, 2300.0)]), 0.9), bump(0.42, 0.24, 1.6))
    return hall(mix((lift, 0.5), (crackle(0.45, 732, 34, 0.0, 0.36, 1900.0, 5600.0, 0.005, 0.6), 0.3), (paper(0.16, 733, 2100.0, 12), 0.2, 0.31)), 0.16, 0.5)


def act():
    """A new land opens: drums, two horn calls, and the choir behind them."""
    L = 3.6
    h = horns([(0.0, "D3", 0.36, 0.7), (0.36, "A3", 0.72, 0.9), (1.2, "C4", 0.3, 0.7), (1.5, "D3", 1.7, 0.7), (1.5, "A3", 1.7, 0.8), (1.5, "D4", 1.7, 1.0)], L)
    ch = fade_tail(fit(choir(["D3", "A3", "D4"], 1.6), 2.2), 0.8)
    return hall(mix((h, 0.5), (drums([(0.0, 0.9), (0.36, 0.5), (1.2, 0.6), (1.5, 1.2)], L), 0.3), (ch, 0.12, 1.3), (harp(["D4", "A4", "D5"], 0.12, 1.8, 741), 0.08, 1.6)), 0.36, 1.5)


MAKERS = {
    "front_hover": hover, "front_tick": tick, "front_pick": pick, "front_back": back, "front_shuffle": shuffle,
    "front_confirm": confirm, "front_turn": turn, "front_pass": give_up, "front_play": play, "front_rival": rival,
    "front_land_suns": land_suns, "front_land_tides": land_tides, "front_land_leaves": land_leaves,
    "front_land_stars": land_stars, "front_land_heavy": land_heavy, "front_wolf": wolf, "front_raven": raven,
    "front_dragon": dragon, "front_swing": swing, "front_cast_fire": cast_fire, "front_cast_ice": cast_ice,
    "front_cast_void": cast_void, "front_hit_fire": hit_fire, "front_hit_ice": hit_ice, "front_hit_void": hit_void,
    "front_burn": burn, "front_explode": explode, "front_block": block, "front_smite": smite, "front_shield": shield,
    "front_surge": surge, "front_mark": mark, "front_steal": steal, "front_ward": ward, "front_revive": revive,
    "front_wildfire": wildfire, "front_blizzard": blizzard, "front_bloom": bloom, "front_sanctuary": sanctuary,
    "front_clear": clear, "front_round": round_start, "front_round_win": round_win, "front_round_loss": round_loss,
    "front_match_win": match_win, "front_match_loss": match_loss,
    "front_coin": coin, "front_travel": travel, "front_fire": campfire, "front_page": page, "front_act": act,
}
NUMBERED = {"front_card": (card, 3), "front_hit_blade": (hit_blade, 3), "front_destroy": (destroy, 2), "front_buff": (buff, 6)}


def render(name):
    if name in MAKERS:
        x = MAKERS[name]()
    else:
        base, k = name.rsplit("_", 1)
        x = NUMBERED[base][0](int(k))
    x = filt(x, "hp", 32.0)
    return master_to(fade_tail(x, min(0.03, len(x) / RATE * 0.2)), LOUD[name], peak_db=-3.0, max_boost_db=20.0)  # several land at once: leave room


def main():
    want = [w for w in LOUD if len(sys.argv) < 2 or any(a in w for a in sys.argv[1:])]
    assert set(LOUD) == set(MAKERS) | {"%s_%d" % (b, k + 1) for b, (_, c) in NUMBERED.items() for k in range(c)}
    with ProcessPoolExecutor() as pool:
        for name, wav in zip(want, pool.map(render, want)):
            write_wav(os.path.join(OUT, name + ".wav"), wav)
    print("Generated %d Frontline effects." % len(want))


if __name__ == "__main__":
    main()
