#!/usr/bin/env python3
"""Synthesizes the Skidline (arcade racing) sound effects (44.1 kHz) and music
loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV.

Run from the project root:  python3 tools/gen_race_audio.py
Then check levels / loops:  python3 tools/check_audio.py race_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard).
"""
import math
import os
import random
import sys

sys.dont_write_bytecode = True  # no tools/__pycache__ from importing the generator
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    TAU, SHOT_LUFS, SFX_CEIL_DB, MUSIC_RATE, MUSIC_LUFS, n, zeros, fit, mul, place, layer, curve, env_ad,
    env_pts, white, osc, filt, lp4, drive, fm, reverb, echo, voice, loud_max, loud_integrated, soft_limit,
    master_to, write_wav, norm, nz, thump, tone2, bell, chip, brass, crackle, enorm, fade_tail, tremolo,
    db2lin, lin2db, hz, melody, snare_hit,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots: max K-weighted loudness over 200 ms, relative to SHOT_LUFS
# (the same scale as gen_audio.LOUD, so race sounds sit with the shooter's).
LOUD_RACE = {
    "race_engine_loop": -8.0, "race_skid_loop": -9.0, "race_offroad_loop": -10.0,
    "race_boost": -4.0, "race_miniturbo": -6.0,
    "race_drift_charge_1": -10.0, "race_drift_charge_2": -9.0, "race_drift_charge_3": -8.0,
    "race_bump": -6.0, "race_wall": -4.0, "race_land": -7.0, "race_jump": -9.0,
    "race_beep_low": -7.0, "race_beep_go": -5.0, "race_lap": -6.0, "race_final_lap": -4.0,
    "race_finish": -4.0, "race_finish_lose": -6.0, "race_best_lap": -6.0, "race_win": -3.0,
    "race_item_box": -7.0, "race_item_roll": -14.0, "race_item_get": -7.0,
    "race_oil_drop": -6.0, "race_spin": -5.0, "race_rocket_fire": -5.0, "race_rocket_hit": -2.0,
    "race_shield_up": -6.0, "race_shield_pop": -5.0,
    "race_horn_1": -6.0, "race_horn_2": -6.0, "race_horn_3": -6.0,
    "race_knockout": -4.0, "race_wrong_way": -7.0, "race_slipstream": -8.0,
}


def times(seconds):
    return [i / ga.RATE for i in range(n(seconds))]


def mix_shares(*parts):
    """mix_shares((samples, energy_share[, offset_s]), ...): layers mixed by energy."""
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


# ============================================================================
# == Seamless loops ===========================================================
# Every source is exactly periodic in the loop length (integer-Hz modulation,
# tiled noise, wrapped grains); the processing chain runs over several periods
# and the last one is kept, so filter states are steady and sample N-1 flows
# straight into sample 0.
# ============================================================================

REPS = 3


def pnoise(seconds, seed, reps=REPS):
    return white(seconds, seed) * reps


def place_wrap(buf, src, at_i, g=1.0):
    N = len(buf)
    for j, v in enumerate(src):
        buf[(at_i + j) % N] += v * g


def master_loop(build, seconds, name):
    x = build(seconds * REPS)
    N = n(seconds)
    y = x[-N:]
    y = filt(y * REPS, "hp", 25.0)[-N:]  # circular DC block
    target = SHOT_LUFS + LOUD_RACE[name]
    ceil = db2lin(SFX_CEIL_DB)
    g = db2lin(target - loud_max(y + y, 0.2))
    z = y
    for _ in range(5):
        z = soft_limit([v * g for v in y], ceil, 0.6)  # memoryless: keeps the loop periodic
        err = target - loud_max(z + z, 0.2)
        if abs(err) < 0.1:
            break
        g *= db2lin(err)
    pk = max(abs(v) for v in z)
    if pk > ceil:
        z = [v * ceil / pk for v in z]
    return z


def engine_loop():
    """Small 4-cylinder at ~2400 rpm: 80 Hz firing pulses (cylinder-to-cylinder
    imbalance gives the 20/40 Hz lope), exhaust body + synchronous rasp. Kept
    dark (4-pole LP at 1.8 kHz) so pitch_scale 2.3 does not get shrill."""
    rng = random.Random(801)
    jitter = [rng.uniform(0.85, 1.0) for _ in range(80)]
    cyl = (1.0, 0.82, 0.93, 0.76)

    def build(T):
        N = n(T)
        ph = 0.0
        inv = 1.0 / ga.RATE
        pulse = [0.0] * N
        penv = [0.0] * N
        exp = math.exp
        sin = math.sin
        for i in range(N):
            t = i * inv
            f = 80.0 + 2.2 * sin(TAU * 2.0 * t) + 1.1 * sin(TAU * 5.0 * t + 0.7)
            k = int(ph)
            p = ph - k
            g = cyl[k % 4] * jitter[k % 80]
            e = exp(-p * 6.5)
            pulse[i] = g * (e * (1.0 - exp(-p * 70.0)) + 0.35 * sin(TAU * p) * exp(-p * 2.5))
            penv[i] = g * exp(-p * 11.0)
            ph += f * inv
        low = lp4(pulse, 700.0)
        body = filt(pulse, "bp", 330.0, 1.6)
        honk = filt(pulse, "bp", 640.0, 2.2)
        rasp = filt(mul(pnoise(1.0, 802), penv), "bp", 950.0, 0.9)
        hum = osc(80.0, T)  # firing fundamental reinforcement (80 Hz: periodic in 1 s)
        mixd = mix_shares((low, 0.5), (body, 0.22), (honk, 0.1), (rasp, 0.1), (hum, 0.08))
        return lp4(drive(norm(mixd), 1.7), 1800.0)
    return master_loop(build, 1.0, "race_engine_loop")


def skid_loop():
    """Tyre squeal: two wobbling tonal partials (~1.18 / 1.73 kHz) with a
    chattering amplitude, over band-passed scrub noise."""
    def smooth_rand(T, seed, cut):
        r = norm(lp4(lp4(pnoise(1.0, seed), cut), cut))
        return r

    def build(T):
        t = times(T)
        f1 = [1180.0 + 110.0 * math.sin(TAU * 4.0 * x) + 45.0 * math.sin(TAU * 9.0 * x + 1.3) for x in t]
        f2 = [1730.0 + 80.0 * math.sin(TAU * 6.0 * x + 0.4) + 40.0 * math.sin(TAU * 11.0 * x) for x in t]
        s1 = layer((osc(f1), 1.0), (osc([2.0 * v for v in f1]), 0.28), (osc([3.0 * v for v in f1]), 0.07))
        s2 = osc(f2)
        a1 = [0.72 + 0.28 * v for v in smooth_rand(T, 811, 9.0)]
        a2 = [0.55 + 0.45 * v for v in smooth_rand(T, 812, 14.0)]
        chatter = [1.0 - 0.18 * (0.5 + 0.5 * math.sin(TAU * 23.0 * x)) for x in t]
        hiss = filt(pnoise(1.0, 813), "bp", 2600.0, 0.8)
        grit = filt(pnoise(1.0, 814), "bp", 1250.0, 2.5)
        mixd = mix_shares((mul(mul(s1, a1), chatter), 0.45), (mul(s2, a2), 0.17), (hiss, 0.23), (grit, 0.15))
        return lp4(drive(norm(mixd), 1.3), 6500.0)
    return master_loop(build, 1.0, "race_skid_loop")


def offroad_loop():
    """Gravel / grass: low rumble with bumps, wrapped gravel grains, soft swish."""
    rng = random.Random(821)
    N1 = n(1.0)
    crunch = [0.0] * N1
    for k in range(110):
        d = rng.uniform(0.005, 0.02)
        g = rng.random() ** 1.6
        place_wrap(crunch, nz(d, 8220 + k, "bp", rng.uniform(800.0, 3400.0), 1.2, tau=d / 3.0), rng.randrange(N1), g)
    thuds = [0.0] * N1
    for k in range(7):
        place_wrap(thuds, thump(0.12, rng.uniform(85.0, 110.0), 50.0, 0.015, 0.025), rng.randrange(N1),
                   rng.uniform(0.5, 1.0))

    def build(T):
        t = times(T)
        bumps = norm(lp4(pnoise(1.0, 823), 12.0))
        amp = [0.7 + 0.18 * math.sin(TAU * 7.0 * x) + 0.12 * b for x, b in zip(t, bumps)]
        rumble = mul(lp4(pnoise(1.0, 824), 230.0), amp)
        swish = filt(pnoise(1.0, 825), "bp", 3200.0, 0.9)
        mixd = mix_shares((rumble, 0.5), (crunch * REPS, 0.3), (thuds * REPS, 0.12), (swish, 0.08))
        return lp4(drive(norm(mixd), 1.4), 5000.0)
    return master_loop(build, 1.0, "race_offroad_loop")


# ============================================================================
# == One-shot effects ==========================================================
# ============================================================================

def race_sfx():
    s = {}
    # --- Driving ------------------------------------------------------------
    L = 0.8
    roar_f = curve(L, [(0.0, 60.0), (0.35, 150.0), (L, 190.0)])
    roar = layer((osc(roar_f, shape="saw"), 0.6), (osc([v * 1.5 for v in roar_f], shape="square"), 0.3))
    roar = drive(norm(filt(roar, "lp", curve(L, [(0.0, 300.0), (0.3, 2200.0), (L, 1100.0)]), 1.3)), 2.0)
    roar = mul(roar, env_pts(L, [(0.0, 0.0), (0.04, 0.7), (0.3, 1.0), (0.6, 0.6), (L, 0.0)]))
    s["race_boost"] = fade_tail(mix_shares(
        (thump(L, 110.0, 42.0, 0.04, 0.12), 0.25), (roar, 0.4),
        (nz(L, 501, "bp", curve(L, [(0.0, 400.0), (0.4, 3500.0), (L, 2000.0)]), 1.0, attack=0.15, tau=0.3), 0.25),
        (nz(L, 502, "hp", 5000.0, attack=0.005, tau=0.12), 0.05),
        (crackle(L, 503, 18, 0.03, 0.5, 1500.0, 5000.0, 0.01), 0.05)), 0.1)

    L = 0.4
    zf = curve(L, [(0.0, 900.0), (0.06, 2600.0), (L, 2400.0)])
    zing = layer((osc(zf), 1.0), (osc([2.0 * v for v in zf]), 0.22), (lp4(osc(zf, shape="pulse", duty=0.25), 5000.0), 0.2))
    zing = mul(mul(zing, env_ad(L, 0.01, 0.11)), tremolo(L, 28.0, 0.3))
    mt = mix_shares((filt(nz(L, 511, "hp", 2500.0, attack=0.002, tau=0.07), "lp", 9000.0), 0.35), (zing, 0.45),
                    (thump(L, 180.0, 90.0, 0.01, 0.03), 0.2))
    s["race_miniturbo"] = fit(echo(mt, 0.06, 0.25, 0.18, tail=0.1), L)

    for lvl, f in ((1, 1568.0), (2, 2093.0), (3, 2637.0)):
        L = 0.2 + 0.02 * lvl
        gl = curve(L, [(0.0, f * 0.75), (0.03, f), (L, f)])
        p = mul(layer((osc(gl), 1.0), (osc([2.0 * v for v in gl]), 0.15 * lvl), (osc([3.01 * v for v in gl]), 0.05 * lvl)),
                env_ad(L, 0.002, 0.045 + 0.012 * lvl))
        if lvl >= 2:
            place(p, bell(f * 1.5, L - 0.03, 0.06, 0.5 * lvl), 0.03, 0.5)
        if lvl >= 3:
            place(p, bell(f * 2.0, L - 0.05, 0.05, 0.6), 0.05, 0.4)
        spark = crackle(L, 520 + lvl, 3 * lvl, 0.0, 0.12, 4000.0, 8000.0, 0.006)
        s["race_drift_charge_%d" % lvl] = fit(layer((p, 1.0), (norm(spark), 0.08 * lvl)), L)

    L = 0.25
    s["race_bump"] = drive(norm(mix_shares(
        (thump(L, 170.0, 85.0, 0.012, 0.035), 0.45), (nz(L, 531, "bp", 850.0, 2.0, tau=0.018), 0.3),
        (nz(L, 532, "bp", 2400.0, 1.5, tau=0.008), 0.1),
        (mul(fm(520.0, L, 2.71, curve(L, [(0.0, 2.5), (L, 0.3)], "lin")), env_ad(L, 0.001, 0.045)), 0.15))), 1.5)

    L = 0.35
    rf = [170.0 * (1.0 + 0.15 * math.sin(TAU * 22.0 * x) * math.exp(-x / 0.08)) * (1.0 - 0.3 * x) for x in times(L)]
    s["race_wall"] = fade_tail(drive(norm(mix_shares(
        (thump(L, 120.0, 45.0, 0.03, 0.08), 0.4), (mul(osc(rf), env_ad(L, 0.002, 0.06)), 0.25),
        (nz(L, 541, "lp", 700.0, tau=0.06), 0.2), (crackle(L, 542, 10, 0.02, 0.28, 1500.0, 4500.0, 0.012), 0.15))), 1.7), 0.05)

    L = 0.3
    th = layer((thump(L, 95.0, 40.0, 0.025, 0.06), 1.0), (thump(L - 0.04, 90.0, 40.0, 0.025, 0.05), 0.7, 0.04))
    spring = mul(osc(curve(L, [(0.0, 300.0), (L, 240.0)]), shape="triangle"), env_ad(L, 0.003, 0.05))
    s["race_land"] = fit(mix_shares((th, 0.5), (spring, 0.1), (nz(L, 551, "lp", 900.0, tau=0.05), 0.25),
                                    (nz(L, 552, "bp", 1800.0, 2.5, tau=0.01), 0.15, 0.04)), L)

    L = 0.3
    s["race_jump"] = mix_shares(
        (nz(L, 561, "bp", curve(L, [(0.0, 450.0), (0.15, 3000.0), (L, 2000.0)]), 1.1, attack=0.08, tau=0.09), 0.65),
        (thump(L, 140.0, 80.0, 0.02, 0.03), 0.2),
        (mul(osc(curve(L, [(0.0, 180.0), (0.2, 420.0)])), env_ad(L, 0.004, 0.06)), 0.15))

    # --- Race flow ----------------------------------------------------------
    L, f = 0.25, 493.88
    s["race_beep_low"] = mul(layer((osc(f, L), 1.0), (lp4(osc(f, L, "square"), 2600.0), 0.35)),
                             env_ad(L, 0.003, 0.04, 0.15))
    L, f = 0.6, 987.77
    go = layer((osc(f, L), 1.0), (lp4(osc(f, L, "square"), 4500.0), 0.35), (osc(2.0 * f, L), 0.15), (osc(f * 0.5, L), 0.3))
    s["race_beep_go"] = mul(go, env_ad(L, 0.003, 0.12, 0.32))

    def ding(f, d):
        return layer((bell(f, d, 0.25, 0.6), 1.0), (chip(f, d, 0.25, 0.07), 0.35))
    lap = layer((ding(783.99, 0.4), 0.8), (ding(1046.5, 0.41), 1.0, 0.09))
    s["race_lap"] = fade_tail(fit(echo(lap, 0.09, 0.25, 0.18, tail=0.1), 0.5), 0.08)

    L = 1.2
    fl = zeros(L)
    for t, fr, d in ((0.0, 440.0, 0.08), (0.1, 440.0, 0.08), (0.2, 440.0, 0.08), (0.3, 587.33, 0.12), (0.45, 880.0, 0.62)):
        place(fl, brass((fr, fr * 2.0), d + 0.05, attack=0.01, tau=d * 0.8, hold=d * 0.5, bright=3400.0, detune=0.004), t)
    place(fl, brass((146.83, 293.66, 369.99, 440.0), 0.72, attack=0.02, tau=0.35, hold=0.2, bright=2400.0), 0.45, 0.8)
    for t, g in ((0.0, 0.5), (0.3, 0.6), (0.45, 0.9)):
        place(fl, thump(0.4, 120.0, 55.0, 0.04, 0.12), t, g)
    place(fl, snare_hit(0.25, 831), 0.2, 0.25)
    place(fl, nz(0.75, 832, "hp", 5000.0, attack=0.01, tau=0.3), 0.45, 0.12)
    s["race_final_lap"] = fade_tail(fit(reverb(fl, 0.6, 0.4, 0.22, 0.3), L), 0.15)

    L = 1.8
    fi = zeros(L)
    for t, fr in ((0.0, 392.0), (0.09, 493.88), (0.18, 587.33)):
        place(fi, brass((fr, fr * 2.0), 0.13, attack=0.008, tau=0.07, hold=0.04, bright=3600.0, detune=0.004), t)
    place(fi, brass((783.99, 1567.98), 0.27, attack=0.008, tau=0.18, hold=0.08, bright=3600.0, detune=0.004), 0.27)
    for t, chord, top, bass_f, d in ((0.55, (311.13, 392.0, 466.16), 783.99, 155.56, 0.2),
                                     (0.75, (349.23, 440.0, 523.25), 880.0, 174.61, 0.2),
                                     (0.95, (392.0, 493.88, 587.33), 987.77, 98.0, 0.85)):
        place(fi, brass(chord + (top,), d + 0.05, attack=0.012, tau=d * 0.8, hold=d * 0.5, bright=3200.0), t, 1.1)
        place(fi, brass((bass_f, bass_f * 2.0), d + 0.05, attack=0.015, tau=d, hold=d * 0.5, bright=1200.0), t, 0.5)
        place(fi, thump(0.5, 115.0, 50.0, 0.05, 0.14), t, 0.7)
    place(fi, nz(0.85, 841, "hp", 4500.0, attack=0.003, tau=0.4), 0.95, 0.18)
    rng = random.Random(842)
    for k in range(7):
        place(fi, bell(rng.uniform(2600.0, 5200.0), 0.3, 0.07), 1.0 + k * 0.06, 0.12)
    s["race_finish"] = fade_tail(fit(reverb(fi, 0.7, 0.4, 0.25, 0.4), L), 0.3)

    # 1st place: the same fanfare, then a held G major chord over a crowd cheer.
    L = 3.2
    wn = zeros(L)
    place(wn, fi, 0.0, 1.0)
    for k, fr in enumerate((196.0, 246.94, 293.66, 392.0, 493.88, 587.33, 783.99)):
        place(wn, brass((fr, fr * 2.0), 1.5, attack=0.03, tau=1.0, hold=0.7, bright=3200.0), 1.3 + k * 0.012, 0.42)
    place(wn, brass((98.0, 196.0), 1.5, attack=0.03, tau=1.1, hold=0.6, bright=1100.0), 1.3, 0.5)
    for t in (1.3, 1.6, 1.9):
        place(wn, thump(0.5, 115.0, 50.0, 0.05, 0.14), t, 0.7)
    place(wn, snare_hit(0.6, 851), 1.3, 0.3)
    cl = 2.4
    cx = zeros(cl)
    for k in range(9):
        p = 190.0 + 37.0 * k + (k % 3) * 11.0
        v = voice(curve(cl, [(0.0, p * 0.92), (0.4, p * 1.12), (cl, p)]), cl,
                  [(0.0, "a"), (cl * 0.5, "e" if k % 2 else "a"), (cl, "a")], 1.0 + 0.04 * k, 0.2, seed=860 + k)
        place(cx, mul(norm(v), env_pts(cl, [(0.0, 0.0), (0.4, 1.0), (cl * 0.7, 0.6), (cl, 0.0)])), 0.02 * k, 0.12)
    hiss = mul(nz(cl, 870, "bp", 1500.0, 0.6, attack=0.25, tau=cl * 0.5), tremolo(cl, 9.0, 0.3))
    claps = crackle(cl, 871, 90, 0.2, cl * 0.85, 1200.0, 5000.0, 0.008, 0.7)
    place(wn, mix_shares((cx, 0.45), (hiss, 0.3), (claps, 0.25)), 0.8, 0.35)
    s["race_win"] = fade_tail(fit(reverb(wn, 0.7, 0.4, 0.25, 0.4), L), 0.4)

    def soft(f, d):
        return mul(layer((osc(f, d, "triangle"), 1.0), (osc(2.0 * f, d), 0.1)),
                   env_pts(d, [(0.0, 0.0), (0.012, 1.0), (d * 0.5, 0.7), (d, 0.0)]))
    L = 1.2
    fo = zeros(L)
    for t, fr in ((0.0, 783.99), (0.15, 659.25), (0.3, 698.46), (0.45, 587.33)):
        place(fo, soft(fr, 0.2), t, 0.8)
    for k, fr in enumerate((261.63, 329.63, 392.0, 587.33)):
        place(fo, soft(fr, 0.62), 0.6 + k * 0.012, 0.45)
    place(fo, bell(1046.5, 0.55, 0.25, 0.4), 0.6, 0.25)
    place(fo, thump(0.3, 110.0, 60.0, 0.03, 0.08), 0.6, 0.3)
    s["race_finish_lose"] = fade_tail(fit(reverb(fo, 0.5, 0.4, 0.2, 0.3), L), 0.15)

    L = 0.6
    bl = zeros(L)
    for k, fr in enumerate((1318.5, 1661.2, 1975.5, 2637.0)):
        place(bl, bell(fr, L - k * 0.05 - 0.05, 0.18), k * 0.05, 0.8 if k < 3 else 1.0)
    sh = zeros(L)
    for fr in (2637.0, 3322.4):
        for d in (-4.0, 4.0):
            place(sh, osc(fr + d, L), 0.0, 0.2)
    sh = mul(sh, env_pts(L, [(0.0, 0.0), (0.15, 1.0), (0.35, 0.5), (L, 0.0)]))
    glit = crackle(L, 851, 14, 0.1, 0.5, 5000.0, 9000.0, 0.006)
    s["race_best_lap"] = fade_tail(fit(echo(layer((bl, 1.0), (sh, 0.35), (norm(glit), 0.12)), 0.08, 0.3, 0.2, tail=0.1), L), 0.1)

    # --- Items --------------------------------------------------------------
    L = 0.4
    pop = mul(osc(curve(L, [(0.0, 2600.0), (0.025, 700.0), (L, 600.0)])), env_ad(L, 0.0008, 0.018))
    glass = zeros(L)
    for fr, g, tk in ((2093.0, 1.0, 0.09), (3170.0, 0.6, 0.07), (4410.0, 0.4, 0.05), (5620.0, 0.25, 0.035)):
        place(glass, tone2(fr, L, "sine", 0.001, tk), 0.005, g)
    sp = zeros(L)
    rng = random.Random(602)
    for k in range(6):
        place(sp, bell(rng.uniform(3000.0, 6000.0), 0.18, 0.04), 0.04 + k * 0.035, rng.uniform(0.5, 1.0))
    s["race_item_box"] = fit(mix_shares((pop, 0.3), (nz(L, 601, "hp", 3500.0, tau=0.01), 0.15), (glass, 0.3),
                                        (fit(sp, L), 0.25)), L)

    L = 0.05
    s["race_item_roll"] = layer((tone2(1800.0, L, "triangle", 0.0005, 0.008), 1.0),
                                (nz(L, 611, "bp", 3000.0, 2.0, tau=0.004), 0.4))

    L = 0.3
    ig = layer((chip(1046.5, 0.12, 0.25, 0.04), 0.8), (chip(1568.0, 0.24, 0.25, 0.08), 1.0, 0.06),
               (bell(3136.0, 0.24, 0.1), 0.3, 0.06), (thump(0.1, 300.0, 150.0, 0.01, 0.02), 0.3))
    s["race_item_get"] = fade_tail(fit(echo(ig, 0.07, 0.2, 0.15, tail=0.1), L), 0.05)

    L = 0.35
    blorp = mul(mul(osc(curve(L, [(0.0, 320.0), (0.15, 110.0), (L, 100.0)])), tremolo(L, 30.0, 0.5)), env_ad(L, 0.005, 0.07))
    drops = zeros(L)
    rng = random.Random(622)
    for k in range(4):
        d, f0 = 0.035, rng.uniform(900.0, 1600.0)
        place(drops, mul(osc(curve(d, [(0.0, f0), (d, f0 * 1.6)])), env_ad(d, 0.001, 0.008)), 0.06 + k * 0.05 + rng.uniform(0, 0.02),
              rng.uniform(0.5, 1.0))
    s["race_oil_drop"] = fit(mix_shares(
        (nz(L, 621, "bp", curve(L, [(0.0, 2200.0), (0.08, 500.0), (L, 300.0)]), 2.5, attack=0.002, tau=0.06), 0.4),
        (nz(L, 623, "lp", 500.0, tau=0.05), 0.25), (blorp, 0.2), (fit(drops, L), 0.15)), L)

    L = 0.9
    tt = times(L)
    sqf = [v * (1.0 + 0.04 * math.sin(TAU * 7.0 * x)) for v, x in zip(curve(L, [(0.0, 1500.0), (L, 550.0)]), tt)]
    spin_env = env_pts(L, [(0.0, 0.0), (0.03, 1.0), (0.6, 0.7), (L, 0.0)])
    squeal = mul(layer((osc(sqf), 1.0), (osc([2.0 * v for v in sqf]), 0.25)), spin_env)
    tyre = mul(filt(white(L, 631), "bp", 2000.0, 1.0), spin_env)
    wf = [v * (1.0 + 0.07 * math.sin(TAU * 9.0 * x)) for v, x in zip(curve(L, [(0.0, 900.0), (L, 250.0)]), tt)]
    wob = mul(mul(osc(wf, shape="triangle"), tremolo(L, 12.0, 0.4)),
              env_pts(L, [(0.0, 0.0), (0.1, 0.8), (0.7, 0.6), (L, 0.0)]))
    whirl = mul(nz(L, 632, "bp", 900.0, 1.0, attack=0.05, tau=0.4), tremolo(L, curve(L, [(0.0, 9.0), (L, 3.0)]), 0.8))
    s["race_spin"] = fade_tail(mix_shares((squeal, 0.35), (tyre, 0.2), (wob, 0.35), (whirl, 0.1)), 0.1)

    L = 0.5
    hiss = filt(nz(L, 642, "bp", curve(L, [(0.0, 1200.0), (0.15, 3500.0), (L, 2000.0)]), 1.0, attack=0.02, tau=0.18),
                "lp", curve(L, [(0.0, 9000.0), (L, 2000.0)]))
    whistle = mul(osc(curve(L, [(0.0, 500.0), (L, 1300.0)])), env_pts(L, [(0.0, 0.0), (0.05, 1.0), (0.3, 0.5), (L, 0.0)]))
    s["race_rocket_fire"] = fade_tail(mix_shares(
        (thump(L, 150.0, 60.0, 0.015, 0.04), 0.25), (nz(L, 641, "bp", 1500.0, 0.8, tau=0.03), 0.15), (hiss, 0.4),
        (whistle, 0.12), (crackle(L, 643, 12, 0.02, 0.35, 1500.0, 5000.0, 0.008), 0.08)), 0.08)

    L = 0.7
    rh = mix_shares((thump(L, 115.0, 36.0, 0.05, 0.13), 0.4),
                    (nz(L, 651, "lp", curve(L, [(0.0, 4000.0), (L, 400.0)]), attack=0.001, tau=0.09), 0.35),
                    (nz(0.006, 653, "hp", 2500.0, tau=0.0015), 0.02),
                    (crackle(L, 652, 20, 0.02, 0.4, 1500.0, 6000.0, 0.012), 0.1),
                    (mul(fm(380.0, L, 2.71, curve(L, [(0.0, 4.0), (L, 0.3)], "lin")), env_ad(L, 0.001, 0.08)), 0.08))
    s["race_rocket_hit"] = fade_tail(fit(reverb(drive(norm(rh), 1.6), 0.4, 0.4, 0.15, 0.15), L), 0.15)

    L = 0.5
    vw = mul(mul(fm(curve(L, [(0.0, 180.0), (0.25, 700.0), (L, 650.0)]), None, 2.0, curve(L, [(0.0, 2.5), (L, 0.5)], "lin")),
                 env_pts(L, [(0.0, 0.0), (0.03, 1.0), (0.3, 0.6), (L, 0.0)])), tremolo(L, 24.0, 0.4))
    shim = zeros(L)
    for fr in (1046.5, 1568.0, 2093.0):
        for d in (-3.0, 3.0):
            place(shim, osc(fr + d, L), 0.0, 0.2)
    shim = mul(mul(shim, tremolo(L, 14.0, 0.35)), env_pts(L, [(0.0, 0.0), (0.12, 1.0), (L, 0.0)]))
    bub = mul(osc(curve(0.15, [(0.0, 300.0), (0.15, 900.0)])), env_ad(0.15, 0.002, 0.04))
    s["race_shield_up"] = fade_tail(fit(reverb(mix_shares((vw, 0.45), (shim, 0.35), (bub, 0.2)), 0.5, 0.3, 0.2, 0.15), L), 0.08)

    L = 0.4
    sp = zeros(L)
    rng = random.Random(663)
    for k in range(6):
        place(sp, bell(rng.uniform(2500.0, 6000.0), 0.2, 0.05), k * 0.025 + rng.uniform(0, 0.02), rng.uniform(0.5, 1.0))
    s["race_shield_pop"] = fade_tail(fit(reverb(mix_shares(
        (mul(osc(curve(L, [(0.0, 500.0), (0.03, 2600.0), (L, 2600.0)])), env_ad(L, 0.0005, 0.02)), 0.3),
        (crackle(L, 661, 14, 0.0, 0.2, 3000.0, 8000.0, 0.01), 0.2), (fit(sp, L), 0.2),
        (nz(L, 662, "hp", 2000.0, tau=0.04), 0.15), (thump(L, 200.0, 90.0, 0.015, 0.04), 0.15)), 0.4, 0.3, 0.15, 0.1), L), 0.06)

    # --- Horns ----------------------------------------------------------------
    def car_honk(d):
        h = layer((osc(415.3, d, "saw"), 1.0), (osc(523.25, d, "saw"), 1.0), (osc(415.3, d, "square"), 0.3))
        h = filt(filt(h, "lp", 2800.0), "peak", 1200.0, 1.2, 6.0)
        return mul(h, env_pts(d, [(0.0, 0.0), (0.008, 1.0), (d - 0.02, 0.9), (d, 0.0)]))
    s["race_horn_1"] = drive(norm(fit(layer((car_honk(0.12), 1.0), (car_honk(0.17), 1.0, 0.17)), 0.35)), 1.5)

    L = 0.35
    sag = curve(L, [(0.0, 1.0), (0.1, 1.0), (L, 0.97)])
    truck = layer((osc([146.83 * v for v in sag], shape="saw"), 1.0), (osc([185.0 * v for v in sag], shape="saw"), 0.9),
                  (osc([110.0 * v for v in sag], shape="square"), 0.5))
    truck = drive(norm(filt(truck, "lp", 1300.0, 1.5)), 2.2)
    s["race_horn_2"] = mul(truck, env_pts(L, [(0.0, 0.0), (0.02, 1.0), (L - 0.04, 0.85), (L, 0.0)]))

    def squeak(d, p, seed):
        pc = curve(d, [(0.0, 800.0 * p), (0.03, 1250.0 * p), (d, 1150.0 * p)])
        v = voice(pc, d, [(0.0, "i"), (d, "e")], 1.5, 0.1, seed=seed, src="triangle")
        return mul(layer((norm(v), 1.0), (osc(pc), 0.3)), env_pts(d, [(0.0, 0.0), (0.012, 1.0), (d * 0.7, 0.8), (d, 0.0)]))
    s["race_horn_3"] = fit(layer((squeak(0.13, 1.0, 671), 1.0), (squeak(0.16, 1.12, 673), 1.0, 0.18)), 0.35)

    # --- Mode / warnings --------------------------------------------------------
    L = 0.8
    bf = curve(L, [(0.0, 300.0), (L, 95.0)])
    buzzer = lp4(layer((osc(bf, shape="square"), 1.0), (osc([v * 1.06 for v in bf], shape="square"), 1.0)), 2500.0)
    buzzer = mul(mul(buzzer, tremolo(L, 18.0, 0.5)), env_pts(L, [(0.0, 0.0), (0.01, 1.0), (0.5, 0.8), (L, 0.0)]))
    s["race_knockout"] = fade_tail(mix_shares(
        (buzzer, 0.55), (nz(L, 701, "bp", curve(L, [(0.0, 3500.0), (L, 350.0)]), 1.2, attack=0.1, tau=0.4), 0.3),
        (thump(0.3, 130.0, 50.0, 0.02, 0.07), 0.15)), 0.08)

    def buzz(d):
        b = layer((osc(311.13, d, "square"), 1.0), (osc(329.63, d, "square"), 1.0))
        return lp4(mul(b, env_ad(d, 0.004, 0.03, d - 0.05)), 2400.0)
    s["race_wrong_way"] = fit(layer((buzz(0.15), 1.0), (buzz(0.17), 1.0, 0.2)), 0.4)

    L = 0.6
    s["race_slipstream"] = fade_tail(mix_shares(
        (nz(L, 711, "bp", curve(L, [(0.0, 500.0), (0.25, 2200.0), (L, 1400.0)]), 1.6, attack=0.18, tau=0.25), 0.6),
        (mul(nz(L, 712, "hp", 3500.0, attack=0.15, tau=0.2), tremolo(L, 11.0, 0.3)), 0.2),
        (nz(L, 713, "lp", 300.0, attack=0.15, tau=0.25), 0.2)), 0.08)

    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD_RACE[k])
    return s


# ============================================================================
# == Music =====================================================================
# Same loop-safe engine as the arena tracks (gen_audio.Song / finalize).
# ============================================================================

def track_menu():
    """Relaxed, bouncy garage loop, F major, 104 bpm, 8 bars."""
    song = ga.Song("race_menu_loop", 104, 8, "F major")
    CH = {"Fmaj7": (41, (53, 57, 60, 64)), "Dm7": (38, (53, 57, 60, 62)), "Gm7": (43, (53, 58, 62, 65)),
          "C7": (36, (52, 58, 60, 64)), "Bbmaj7": (46, (53, 57, 62, 65)), "C7sus4": (36, (53, 58, 60, 65))}
    prog = ["Fmaj7", "Dm7", "Gm7", "C7", "Fmaj7", "Dm7", "Bbmaj7", "C7sus4"]
    bounce = [(0, 3, 0), (3, 1, 12), (4, 2, 7), (6, 2, 12), (8, 3, 0), (11, 1, 12), (12, 2, 7), (14, 1, 12), (15, 1, 7)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.95, 0.3), bar, (0, 6, 8) if bar % 2 == 0 else (0, 6, 8, 14))
        song.hit("snare", ga.dr_snare(0.95, 0.18), bar, (4, 12))
        song.hit("clap", ga.dr_clap(), bar, (4, 12))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.55, 0.25, 0.8, 0.3), swing=0.14)
        song.hit("hats", ga.dr_hat(), bar, (2, 6, 10, 14), vel=(0.8, 0.55))
        if bar % 4 == 3:
            song.hit("ohats", ga.dr_hat(True), bar, (14,))
        song.bass("bass", bar, root, bounce, ga.sy_bass, kind="round", cut=600.0, env_amt=2.0, sub=0.8, drive_amt=1.1)
        for st, ln, v in ((0, 3, 1.0), (6, 2, 0.75), (10, 3, 0.85), (14, 2, 0.6)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.01 * k), ga.sy_ep(hz(m + 12), song.dur(ln)), v)
        ga._pad(song, bar, chord, 1, cut=1600.0, attack=0.4, release=0.6)
        if bar >= 4:
            song.arp("arp", bar, chord, (0, 2, 1, 3, 2, 1, 3, 2), ga.sy_pluck, rate=2.0, octave=12,
                     vel=(1.0, 0.7), bright=3000.0, decay=0.2, shape="saw", q=0.8)
    song.hit("crash", ga.dr_crash(), 0, (0,))
    ga._fill(song, 3)
    song.add("fx", song.pos(7), ga.fx_riser(song.dur(16)))
    lead = melody("r:4 C5:2 F5:2 A5:3 G5:1 F5:2 E5:2 | D5:6 C5:2 A4:4 r:4 | r:4 Bb4:2 D5:2 F5:3 E5:1 D5:2 C5:2 | "
                  "E5:8 G5:4 r:4 | r:2 A5:2 C6:2 A5:2 G5:3 F5:1 E5:2 F5:2 | D5:4 F5:4 A5:6 r:2 | "
                  "Bb5:3 A5:1 F5:2 D5:2 C5:4 D5:4 | C5:8 r:8")
    song.notes("lead", 0, lead, ga.sy_soft)
    song.notes("bells", 0, [nt for nt in lead if nt[0] >= 64], bell, transpose=12)
    levels = {"kick": -13.0, "snare": -16.0, "clap": -18.0, "hats": -22.0, "ohats": -24.0, "shaker": -22.0,
              "crash": -25.0, "bass": -13.5, "ep": -16.5, "pad": -20.0, "arp": -19.0, "lead": -14.0, "bells": -22.0,
              "fx": -24.0}
    sends = {"snare": {"verb": 0.35}, "clap": {"verb": 0.3}, "lead": {"echo:3": 0.3, "verb": 0.25},
             "arp": {"echo:3": 0.35}, "ep": {"verb": 0.15}, "pad": {"verb": 0.2}, "bells": {"verb": 0.4}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "ep": 0.2}, target=MUSIC_LUFS - 1.0)


def track_race_a():
    """Energetic arcade racer, D minor, 144 bpm, 16 bars."""
    song = ga.Song("race_loop_a", 144, 16, "D minor")
    CH = {"Dm": (38, (57, 62, 65)), "Bb": (34, (58, 62, 65)), "C": (36, (55, 60, 64)), "A": (33, (57, 61, 64)),
          "Gm": (43, (55, 58, 62)), "F": (41, (57, 60, 65))}
    prog = ["Dm", "Dm", "Bb", "C", "Dm", "Dm", "Bb", "A", "Gm", "Bb", "F", "C", "Gm", "Bb", "A", "A"]
    rolling = [(st, 1, 12 if st % 4 == 2 else 0) for st in range(16)]
    eighths = [(st, 2, 12 if st % 8 == 6 else 0) for st in range(0, 16, 2)]
    for bar in range(16):
        sec = bar // 8
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(1.05, 0.25), bar, (0, 4, 8, 10, 12) if bar % 4 == 3 else (0, 4, 8, 12))
        song.hit("snare", ga.dr_snare(1.1, 0.15), bar, (4, 12))
        song.hit("clap", ga.dr_clap(), bar, (4, 12))
        song.hit("hats", ga.dr_hat(), bar, list(range(16)), vel=(0.45, 0.3, 1.0, 0.3))
        if sec == 1:
            song.hit("ohats", ga.dr_hat(True), bar, (2, 6, 10, 14))
        if bar % 8 == 0:
            song.hit("crash", ga.dr_crash(), bar, (0,))
            song.add("fx", song.pos(bar), ga.fx_impact(), 0.8)
        song.bass("bass", bar, root, eighths if bar >= 14 else rolling, ga.sy_bass, cut=700.0, env_amt=3.5, q=1.3,
                  decay=0.06, drive_amt=1.5)
        if sec == 0:
            song.hit("stab", ga.sy_stab(tuple(hz(m) for m in chord), song.dur(1.5)), bar, (2, 6, 10, 14), vel=(1.0, 0.75))
        else:
            ga._pad(song, bar, chord, cut=2200.0)
            song.arp("arp", bar, chord, (0, 1, 2, 3, 4, 3, 2, 1), ga.sy_pluck, vel=(1.0, 0.7), bright=4000.0, decay=0.1)
    ga._fill(song, 7)
    ga._fill(song, 11, "toms")
    ga._fill(song, 15, "roll")
    song.add("fx", song.pos(14), ga.fx_riser(song.dur(32)))
    hook = melody("D5:2 F5:2 A5:3 G5:1 F5:2 E5:2 D5:2 E5:2 | F5:3 E5:1 D5:2 C5:2 D5:6 r:2 | "
                  "D5:2 F5:2 Bb5:3 A5:1 G5:2 F5:2 D5:2 F5:2 | E5:3 F5:1 G5:2 E5:2 C5:6 r:2 | "
                  "D5:2 F5:2 A5:3 G5:1 F5:2 E5:2 D5:2 E5:2 | F5:3 G5:1 A5:2 C6:2 A5:4 G5:2 F5:2 | "
                  "D6:4 C6:2 Bb5:2 A5:2 G5:2 F5:2 G5:2 | A5:2 E5:2 C#5:2 E5:2 A5:6 r:2")
    counter = melody("G5:6 A5:2 Bb5:4 D6:4 | D6:6 C6:2 Bb5:4 F5:4 | A5:6 Bb5:2 C6:4 A5:4 | G5:8 E5:4 C5:4 | "
                     "Bb5:6 A5:2 G5:4 D5:4 | F5:6 G5:2 Bb5:4 D6:4 | C#6:4 E6:4 A5:4 C#6:4 | E6:8 D6:2 C#6:2 A5:4")
    song.notes("lead", 0, hook, ga.sy_lead, layer2=0.45)
    song.notes("chip", 0, [nt for nt in hook if nt[0] >= 64], ga.sy_chip, transpose=12)
    song.notes("lead", 8, counter, ga.sy_lead, shape="saw", vib=0.008, cut=3600.0)
    dmin = (2, 4, 5, 7, 9, 10, 0)
    song.notes("chip", 8, [(st, ln, ga._diatonic(m, -2, dmin)) for st, ln, m in counter if st >= 64], ga.sy_chip, duty=0.125)
    levels = {"kick": -11.0, "snare": -15.5, "clap": -17.5, "hats": -20.0, "ohats": -22.0, "crash": -23.0,
              "toms": -16.0, "bass": -11.0, "stab": -16.5, "pad": -19.5, "arp": -18.0, "lead": -13.0, "chip": -20.0,
              "fx": -20.0}
    sends = {"snare": {"verb": 0.2}, "clap": {"verb": 0.25}, "lead": {"echo:3": 0.25, "verb": 0.15},
             "chip": {"echo:3": 0.3}, "arp": {"echo:3": 0.3}, "stab": {"verb": 0.1}, "toms": {"verb": 0.2}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.35, "pad": 0.55, "arp": 0.35, "stab": 0.4})


def track_race_b():
    """Synthwave funk, B minor, 128 bpm, 12 bars."""
    song = ga.Song("race_loop_b", 128, 12, "B minor")
    CH = {"Bm7": (35, (57, 62, 66, 71)), "Gmaj7": (31, (54, 59, 62, 67)), "Em7": (40, (55, 59, 62, 64)),
          "F#7": (42, (58, 61, 64, 66)), "A6": (33, (57, 61, 64, 66))}
    prog = ["Bm7", "Gmaj7", "Em7", "F#7"] * 2 + ["Gmaj7", "A6", "Bm7", "F#7"]
    funk = [(0, 2, 0), (3, 1, 12), (4, 1, 0), (6, 2, 0), (8, 1, 12), (10, 1, 0), (11, 2, 7), (14, 1, 12), (15, 1, 7)]
    for bar in range(12):
        sec = bar // 4
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(1.0, 0.28), bar, (0, 4, 8, 12))
        song.hit("snare", ga.dr_snare(1.0, 0.17), bar, (4, 12))
        song.hit("clap", ga.dr_clap(), bar, (4, 12))
        song.hit("hats", ga.dr_hat(), bar, list(range(16)), vel=(0.5, 0.25, 0.8, 0.25), swing=0.08)
        if sec >= 1:
            song.hit("ohats", ga.dr_hat(True), bar, (2, 6, 10, 14))
        if bar % 4 == 0:
            song.hit("crash", ga.dr_crash(), bar, (0,))
        song.bass("bass", bar, root, funk, ga.sy_bass, kind="square", cut=900.0, env_amt=4.0, decay=0.045, q=1.8,
                  sub=0.7, drive_amt=1.4)
        for st, ln, v in ((0, 1.5, 0.9), (3, 1.5, 0.7), (6, 1.5, 1.0), (10, 1.5, 0.75), (14, 1.5, 0.85)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.008 * k), ga.sy_ep(hz(m + 12), song.dur(ln)), v)
        ga._pad(song, bar, chord, cut=1600.0, detune=0.009)
        if sec != 1:
            song.arp("arp", bar, chord, (0, 1, 2, 3, 2, 1, 3, 4), ga.sy_pluck, octave=12, vel=(1.0, 0.6, 0.8, 0.6),
                     bright=2800.0, decay=0.12, shape="square")
    ga._fill(song, 3)
    ga._fill(song, 7, "toms")
    ga._fill(song, 11, "roll")
    song.add("fx", song.pos(11), ga.fx_riser(song.dur(16)))
    lead = melody("F#5:3 A5:3 B5:2 r:2 A5:2 F#5:2 D5:2 | E5:3 F#5:3 D5:6 r:4 | G5:3 F#5:3 E5:2 r:2 B4:2 D5:2 E5:2 | "
                  "F#5:6 E5:2 C#5:4 A#4:4 | B5:4 A5:2 F#5:2 D5:4 F#5:4 | E5:2 F#5:2 A5:4 C#6:6 r:2 | "
                  "D6:3 C#6:3 B5:2 A5:2 F#5:2 A5:4 | A#5:4 C#6:4 F#5:6 r:2")
    song.notes("lead", 4, lead, ga.sy_lead, shape="saw", cut=3000.0, vib=0.01, layer2=0.5)
    song.notes("lead2", 4, [nt for nt in lead if nt[0] >= 64], ga.sy_lead, transpose=-12, shape="square", cut=2000.0,
               layer2=0.0)
    levels = {"kick": -11.5, "snare": -16.0, "clap": -17.5, "hats": -21.0, "ohats": -23.0, "crash": -24.0,
              "toms": -16.0, "bass": -11.5, "ep": -17.0, "pad": -19.0, "arp": -19.5, "lead": -13.5, "lead2": -19.0,
              "fx": -22.0}
    sends = {"snare": {"verb": 0.3}, "clap": {"verb": 0.3}, "lead": {"echo:3": 0.35, "verb": 0.25},
             "lead2": {"echo:3": 0.25}, "arp": {"echo:3": 0.3}, "ep": {"verb": 0.15}, "pad": {"verb": 0.2},
             "toms": {"verb": 0.25}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.25, "pad": 0.6, "ep": 0.3, "arp": 0.35})


TRACKS = {"race_menu_loop": track_menu, "race_loop_a": track_race_a, "race_loop_b": track_race_b}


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
    if name == "loops":
        for nm, fn in (("race_engine_loop", engine_loop), ("race_skid_loop", skid_loop), ("race_offroad_loop", offroad_loop)):
            x = fn()
            write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE, loop=True)
            rows.append(report_row(nm, x, ga.RATE, True))
    else:  # one-shots
        for nm, x in race_sfx().items():
            write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
            rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    jobs = ["race_loop_a", "race_loop_b", "race_menu_loop", "sfx", "loops"]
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
