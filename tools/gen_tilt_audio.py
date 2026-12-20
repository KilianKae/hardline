#!/usr/bin/env python3
"""Synthesizes the Tiltline (3D bar-and-ball arcade) sounds: the rod motors'
hum and the steel ball rolling on the rod (seamless loops), clacks, drops,
star chimes, the constellation fanfare, and two music loops (in-game and the
attract-mode menu).

Run from the project root:  python3 tools/gen_tilt_audio.py
Then check levels / loops:  python3 tools/check_audio.py tilt_

Pure standard library, deterministic seeds. Reuses gen_audio's DSP toolkit,
mastering and music engine, and gen_race_audio's loop mastering.
"""
import math
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
import gen_race_audio as gr  # noqa: E402
from gen_audio import (  # noqa: E402
    TAU, SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, n, fit, mul, place, layer, curve, env_ad, env_pts,
    osc, filt, lp4, drive, fm, reverb, echo, master_to, write_wav, norm, nz, thump, bell, brass,
    crackle, enorm, fade_tail, tremolo, hz, melody, zeros,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

LOUD_TILT = {
    "tilt_motor_loop": -14.0, "tilt_roll_loop": -12.0,
    "tilt_clack": -9.0, "tilt_drop": -6.0, "tilt_star": -5.0, "tilt_miss": -6.0,
    "tilt_clear": -3.0, "tilt_over": -5.0, "tilt_feed": -10.0, "tilt_coin": -6.0,
    "tilt_jolt": -4.0, "tilt_win": -2.0,
    "tilt_hit": -5.0, "tilt_ko": -3.0, "tilt_frenzy": -4.0,
}
gr.LOUD_RACE.update(LOUD_TILT)


def mix_shares(*parts):
    return gr.mix_shares(*parts)


# ============================================================================
# == Loops (exactly periodic in 1 s, see gen_race_audio) ======================
# ============================================================================

def motor_loop():
    """Small DC gear motor driving a lead screw: 100 Hz mains-like hum and its
    harmonics, a gear whine at 840 Hz with a slow wobble, brush hiss."""
    def build(T):
        hum = layer((osc(100.0, T), 1.0), (osc(200.0, T), 0.5), (osc(300.0, T), 0.25))
        wobble = [840.0 + 14.0 * math.sin(TAU * 3.0 * i / ga.RATE) for i in range(n(T))]
        whine = mul(osc(wobble), [0.75 + 0.25 * math.sin(TAU * 7.0 * i / ga.RATE) for i in range(n(T))])
        whine2 = osc([w * 2.0 for w in wobble])
        brush = filt(gr.pnoise(1.0, 901), "bp", 3200.0, 1.2)
        return mix_shares((hum, 0.35), (whine, 0.3), (whine2, 0.08), (brush, 0.27))
    return gr.master_loop(build, 1.0, "tilt_motor_loop")


def roll_loop():
    """A steel ball rolling on a steel rod: a dark rumble with a faint metallic
    ring and the tick of a seam passing the contact 9 times a second."""
    def build(T):
        N = n(T)
        rumble = filt(filt(gr.pnoise(1.0, 911), "lp", 520.0, 0.9), "hp", 90.0)
        ring = mul(filt(gr.pnoise(1.0, 912), "bp", 2900.0, 9.0), [0.6 + 0.4 * math.sin(TAU * 2.0 * i / ga.RATE) for i in range(N)])
        ticks = [0.0] * N
        for k in range(int(9 * T)):
            at = int(k * ga.RATE / 9.0)
            src = mul(filt(nz(0.02, 913 + k % 9, "bp", 1800.0, 2.0, tau=0.004), "hp", 600.0), [1.0] * n(0.02))
            gr.place_wrap(ticks, src, at, 0.6)
        return mix_shares((rumble, 0.7), (ring, 0.12), (ticks, 0.18))
    return gr.master_loop(build, 1.0, "tilt_roll_loop")


# ============================================================================
# == One-shots ================================================================
# ============================================================================

def tilt_sfx():
    s = {}
    # The ball hits the brass side wall.
    L = 0.18
    ping = layer((bell(3150.0, L, 0.03, 0.8), 1.0), (bell(4730.0, L, 0.02, 0.6), 0.6), (bell(2210.0, L, 0.05, 0.5), 0.4))
    s["tilt_clack"] = fit(mix_shares((ping, 0.55), (thump(L, 420.0, 180.0, 0.004, 0.012), 0.3),
                                     (nz(L, 921, "hp", 3000.0, tau=0.004), 0.15)), L)

    # Into a hole: rim rattle, a thunk deep in the tube, the ball rolling off behind the board.
    L = 0.9
    d = zeros(L)
    for k, (t, g) in enumerate(((0.0, 1.0), (0.045, 0.7), (0.075, 0.45))):
        clk = layer((bell(2600.0 - 300 * k, 0.12, 0.025, 0.7), 1.0), (nz(0.05, 930 + k, "bp", 3500.0, 1.5, tau=0.006), 0.6))
        place(d, clk, t, g)
    place(d, thump(0.35, 190.0, 70.0, 0.02, 0.07), 0.12, 1.4)
    place(d, nz(0.3, 935, "bp", 900.0, 1.4, tau=0.05), 0.12, 0.4)
    roll = mul(filt(nz(0.6, 936, "lp", 380.0, attack=0.05, tau=0.3), "hp", 80.0), env_pts(0.6, [(0.0, 0.0), (0.08, 1.0), (0.6, 0.0)]))
    place(d, roll, 0.25, 0.8)
    s["tilt_drop"] = fade_tail(d, 0.1)

    # A star: a bright two-note chime with shimmer (pitched up per star in the game).
    L = 1.4
    c = zeros(L)
    place(c, bell(1046.5, 1.2, 0.5, 0.9), 0.0, 1.0)
    place(c, bell(1568.0, 1.1, 0.45, 1.0), 0.07, 0.9)
    place(c, bell(2093.0, 1.0, 0.35, 1.0), 0.14, 0.6)
    place(c, crackle(1.0, 941, 14, 0.05, 0.7, 5000.0, 9000.0, 0.008), 0.05, 0.12)
    s["tilt_star"] = fit(reverb(c, 0.5, 0.4, 0.25, tail=0.3), L)

    # A lost ball: a low falling buzz.
    L = 0.8
    f = curve(L, [(0.0, 220.0), (L, 70.0)])
    buzz = mul(lp4(layer((osc(f, shape="saw"), 1.0), (osc([v * 1.01 for v in f], shape="saw"), 0.8)), 1200.0),
               env_pts(L, [(0.0, 0.0), (0.02, 1.0), (0.5, 0.7), (L, 0.0)]))
    s["tilt_miss"] = fade_tail(mix_shares((buzz, 0.7), (thump(L, 120.0, 50.0, 0.03, 0.1), 0.3)), 0.1)

    # Constellation complete: rising arpeggio, brass chord, bells.
    L = 2.6
    x = zeros(L)
    for k, m in enumerate((72, 76, 79, 84, 88, 91)):
        place(x, bell(hz(m), 1.6, 0.6, 1.0), 0.08 * k, 0.8)
    place(x, brass((hz(60), hz(64), hz(67), hz(72)), 1.8, attack=0.05, tau=0.9, hold=0.6, bright=2600.0), 0.48, 0.9)
    place(x, crackle(2.0, 951, 40, 0.4, 2.0, 4500.0, 9500.0, 0.008), 0.0, 0.15)
    s["tilt_clear"] = fit(reverb(x, 0.65, 0.35, 0.3, tail=0.5), L)

    # Game over: three falling tones.
    L = 1.5
    o = zeros(L)
    for k, m in enumerate((67, 63, 58)):
        tone = mul(lp4(osc(hz(m), 0.45, shape="square"), 2200.0), env_ad(0.45, 0.01, 0.25))
        place(o, tone, 0.3 * k, 0.8)
    s["tilt_over"] = fit(reverb(o, 0.5, 0.4, 0.2, tail=0.3), L)

    # The ball rolls out of the feeder onto the rod.
    L = 0.45
    fr = zeros(L)
    for k in range(5):
        place(fr, nz(0.03, 960 + k, "bp", 2000.0 + 300 * k, 2.0, tau=0.006), 0.04 * k, 0.6 - 0.08 * k)
    place(fr, filt(nz(0.4, 966, "lp", 420.0, attack=0.02, tau=0.15), "hp", 80.0), 0.03, 0.8)
    s["tilt_feed"] = fit(fr, L)

    # A coin drops in; the credit beeps.
    L = 0.7
    cn = zeros(L)
    place(cn, bell(4200.0, 0.2, 0.06, 0.9), 0.0, 0.8)
    place(cn, bell(3600.0, 0.2, 0.05, 0.9), 0.07, 0.6)
    place(cn, thump(0.15, 300.0, 120.0, 0.01, 0.03), 0.1, 0.6)
    for k, m in enumerate((84, 91)):
        place(cn, mul(osc(hz(m), 0.12, shape="square"), env_ad(0.12, 0.002, 0.08)), 0.3 + 0.12 * k, 0.35)
    s["tilt_coin"] = fit(cn, L)

    # A rival's star bumps your cabinet: a solenoid slams (a heavy knock in the
    # wooden case), the steel rattles, a relay buzzes.
    L = 0.7
    j = zeros(L)
    place(j, thump(0.4, 150.0, 45.0, 0.003, 0.09), 0.0, 1.6)
    place(j, nz(0.08, 971, "bp", 700.0, 1.2, tau=0.02), 0.0, 0.7)
    for k in range(6):
        place(j, bell(2400.0 + 520.0 * k, 0.1, 0.02, 0.7), 0.012 + 0.021 * k, 0.5 - 0.06 * k)
    zap = mul(lp4(osc(120.0, 0.25, shape="square"), 1800.0), env_pts(0.25, [(0.0, 0.0), (0.01, 1.0), (0.2, 0.6), (0.25, 0.0)]))
    place(j, zap, 0.05, 0.35)
    s["tilt_jolt"] = fade_tail(j, 0.1)

    # Your star's jolt lands on a rival: a rising zing, then a bright slap.
    L = 0.6
    h = zeros(L)
    rise = mul(fm(curve(0.16, [(0.0, 900.0), (0.16, 2600.0)]), 0.16, 2.0, 1.5), env_pts(0.16, [(0.0, 0.0), (0.02, 0.8), (0.16, 1.0)]))
    place(h, rise, 0.0, 0.35)
    place(h, thump(0.25, 220.0, 70.0, 0.002, 0.06), 0.16, 1.2)
    place(h, nz(0.06, 977, "bp", 2400.0, 1.0, tau=0.015), 0.16, 0.6)
    place(h, bell(3200.0, 0.3, 0.08, 0.8), 0.17, 0.4)
    s["tilt_hit"] = fade_tail(h, 0.1)

    # Your jolt cost a rival a ball: ka-ching, and their ball drains away.
    L = 1.2
    ko = zeros(L)
    place(ko, thump(0.2, 180.0, 80.0, 0.002, 0.05), 0.0, 1.0)
    for k, m in enumerate((79, 84, 91)):
        place(ko, bell(hz(m), 0.6, 0.18, 1.0), 0.04 + 0.07 * k, 0.6)
    wah = mul(lp4(osc(curve(0.5, [(0.0, 330.0), (0.5, 120.0)]), 0.5, shape="saw"), 1400.0), env_pts(0.5, [(0.0, 0.0), (0.03, 1.0), (0.4, 0.7), (0.5, 0.0)]))
    place(ko, wah, 0.32, 0.4)
    s["tilt_ko"] = fit(reverb(ko, 0.4, 0.3, 0.2, tail=0.3), L)

    # FRENZY: the last 30 s, stars count double: an alarm bell and a rising siren.
    L = 1.4
    fz = zeros(L)
    for k in range(6):
        place(fz, bell(1800.0, 0.09, 0.03, 0.8), 0.09 * k, 0.45)
    siren = mul(osc(curve(0.8, [(0.0, 440.0), (0.8, 990.0)]), 0.8, shape="square"), env_pts(0.8, [(0.0, 0.0), (0.05, 0.6), (0.7, 1.0), (0.8, 0.0)]))
    place(fz, lp4(siren, 2600.0), 0.5, 0.3)
    s["tilt_frenzy"] = fit(reverb(fz, 0.4, 0.3, 0.2, tail=0.3), L)

    # YOU WIN: the replay knocker twice, then a bright rising fanfare and bells.
    L = 3.2
    w = zeros(L)
    for k in range(2):
        place(w, thump(0.3, 160.0, 60.0, 0.003, 0.08), 0.13 * k, 1.2)
    for k, m in enumerate((67, 72, 76, 79)):
        place(w, brass((hz(m), hz(m + 12)), 0.22, attack=0.01, tau=0.12, hold=0.1, bright=3200.0), 0.3 + 0.13 * k, 0.7)
    place(w, brass((hz(60), hz(64), hz(67), hz(72), hz(76)), 1.9, attack=0.04, tau=1.0, hold=0.8, bright=3400.0), 0.86, 1.0)
    for k, m in enumerate((84, 88, 91, 96)):
        place(w, bell(hz(m), 1.3, 0.5, 1.0), 0.86 + 0.09 * k, 0.5)
    place(w, crackle(2.0, 981, 50, 0.4, 2.0, 4500.0, 9500.0, 0.008), 0.8, 0.18)
    s["tilt_win"] = fit(reverb(w, 0.6, 0.35, 0.3, tail=0.5), L)

    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD_TILT[k])
    return s


# ============================================================================
# == Music =====================================================================
# ============================================================================

def track_game():
    """Late-night arcade: unhurried synthwave, A minor, 92 bpm, 8 bars. Sits
    under the machine sounds (hum, roll, clacks), so it stays soft."""
    song = ga.Song("tilt_loop", 92, 8, "A minor")
    CH = {"Am9": (33, (57, 60, 64, 71)), "Fmaj7": (29, (57, 60, 64, 65)), "Cmaj7": (36, (55, 59, 64, 67)),
          "G6": (31, (55, 59, 62, 64)), "Dm9": (38, (57, 60, 62, 65)), "Esus4": (40, (57, 59, 64, 69))}
    prog = ["Am9", "Fmaj7", "Cmaj7", "G6", "Am9", "Dm9", "Fmaj7", "Esus4"]
    pulse = [(0, 2, 0), (2, 2, 12), (4, 2, 0), (6, 2, 12), (8, 2, 0), (10, 2, 12), (12, 2, 0), (14, 2, 7)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.9, 0.35), bar, (0, 8, 11) if bar % 2 else (0, 8))
        song.hit("snare", ga.dr_snare(0.9, 0.22), bar, (4, 12))
        song.hit("hats", ga.dr_hat(), bar, (2, 6, 10, 14), vel=(0.7, 0.5))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(0, 16, 2)), vel=(0.5, 0.3))
        song.bass("bass", bar, root, pulse, ga.sy_bass, kind="saw", cut=520.0, env_amt=2.5, sub=0.8, drive_amt=1.1)
        ga._pad(song, bar, chord, 1, cut=1400.0, attack=0.6, release=0.8)
        song.arp("arp", bar, chord, (0, 1, 2, 3, 2, 1, 3, 2), ga.sy_pluck, rate=2.0, octave=12,
                 vel=(0.9, 0.6), bright=2600.0, decay=0.22, shape="saw", q=0.8)
    lead = melody("r:8 E5:4 C5:4 | A4:8 r:4 G4:2 A4:2 | E5:6 D5:2 C5:4 B4:4 | D5:12 r:4 | "
                  "r:8 E5:4 G5:4 | A5:6 G5:2 F5:4 E5:4 | C5:8 A4:4 C5:4 | B4:12 r:4")
    song.notes("lead", 0, lead, ga.sy_soft)
    song.notes("bells", 0, lead[::2], bell, transpose=12)
    song.hit("crash", ga.dr_crash(), 0, (0,))
    levels = {"kick": -14.0, "snare": -18.0, "hats": -24.0, "shaker": -25.0, "crash": -27.0, "bass": -15.0,
              "pad": -18.0, "arp": -21.0, "lead": -17.0, "bells": -25.0}
    sends = {"snare": {"verb": 0.4}, "lead": {"echo:3": 0.35, "verb": 0.35}, "arp": {"echo:3": 0.35},
             "pad": {"verb": 0.3}, "bells": {"verb": 0.5}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.25, "pad": 0.45}, target=MUSIC_LUFS - 3.0)


def track_menu():
    """Attract mode: dreamy and slow, D major, 84 bpm, 8 bars."""
    song = ga.Song("tilt_menu_loop", 84, 8, "D major")
    CH = {"Dmaj9": (38, (57, 61, 64, 66)), "Bm7": (35, (57, 59, 62, 66)), "Gmaj7": (31, (55, 59, 62, 66)),
          "A6": (33, (57, 61, 64, 66)), "Em9": (40, (55, 59, 62, 66)), "Asus4": (33, (57, 62, 64, 69))}
    prog = ["Dmaj9", "Bm7", "Gmaj7", "A6", "Dmaj9", "Em9", "Gmaj7", "Asus4"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.85, 0.4), bar, (0, 10))
        song.hit("snare", ga.dr_snare(0.85, 0.25), bar, (8,))
        song.hit("hats", ga.dr_hat(), bar, (4, 12), vel=(0.5,))
        song.bass("bass", bar, root, [(0, 6, 0), (6, 2, 7), (8, 6, 12), (14, 2, 7)], ga.sy_bass, kind="round",
                  cut=450.0, env_amt=1.5, sub=0.9, drive_amt=1.0)
        ga._pad(song, bar, chord, 1, cut=1800.0, attack=0.8, release=1.0)
        for st in (0, 6, 10):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.015 * k), ga.sy_ep(hz(m + 12), song.dur(4)), 0.7)
    lead = melody("r:4 F#5:4 A5:4 E5:4 | D5:12 r:4 | r:4 B4:4 D5:4 F#5:4 | E5:12 r:4 | "
                  "r:4 F#5:4 A5:4 B5:4 | A5:8 G5:4 F#5:4 | D5:8 E5:4 F#5:4 | E5:12 r:4")
    song.notes("bells", 0, lead, bell, transpose=12)
    song.notes("lead", 0, lead, ga.sy_soft)
    levels = {"kick": -16.0, "snare": -20.0, "hats": -26.0, "bass": -15.0, "pad": -16.0, "ep": -19.0,
              "lead": -19.0, "bells": -21.0}
    sends = {"snare": {"verb": 0.5}, "lead": {"echo:3": 0.4, "verb": 0.4}, "pad": {"verb": 0.35},
             "bells": {"verb": 0.55}, "ep": {"verb": 0.25}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.3}, target=MUSIC_LUFS - 2.0)


TRACKS = {"tilt_loop": track_game, "tilt_menu_loop": track_menu}


def job(name):
    if name in TRACKS:
        saved = ga.RATE
        ga.RATE = MUSIC_RATE
        try:
            _, x = TRACKS[name]()
            write_wav(os.path.join(ROOT, "music", name + ".wav"), x, MUSIC_RATE, loop=True)
            return [gr.report_row(name, x, MUSIC_RATE, True)]
        finally:
            ga.RATE = saved
            ga._ICACHE.clear()
    out = os.path.join(ROOT, "sfx")
    rows = []
    if name == "loops":
        for nm, fn in (("tilt_motor_loop", motor_loop), ("tilt_roll_loop", roll_loop)):
            x = fn()
            write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE, loop=True)
            rows.append(gr.report_row(nm, x, ga.RATE, True))
    else:
        for nm, x in tilt_sfx().items():
            write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
            rows.append(gr.report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    jobs = ["tilt_loop", "tilt_menu_loop", "sfx", "loops"]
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
