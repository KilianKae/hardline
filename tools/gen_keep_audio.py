#!/usr/bin/env python3
"""Synthesizes the Keepline (four-keep paddle game) sound effects (44.1 kHz)
and its two music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV.

Run from the project root:  python3 tools/gen_keep_audio.py
Then check levels / loops:  python3 tools/check_audio.py keep_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard), like tools/gen_race_audio.py.

Sound palette: stone and crystal. Wards ring like struck stone bells, bricks
crunch, hearts shatter like glass over a low boom, and the match music is a
driving D-dorian loop with a lute-like pluck.
"""
import os
import sys

sys.dont_write_bytecode = True  # no tools/__pycache__ from importing the generator
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, n, zeros, fit, mul, place, layer, curve, env_ad,
    env_pts, osc, filt, lp4, drive, reverb, echo, loud_max, loud_integrated,
    master_to, write_wav, norm, nz, thump, bell, chip, brass, crackle, enorm, fade_tail, tremolo,
    lin2db, hz, melody,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots: max K-weighted loudness over 200 ms, relative to SHOT_LUFS
# (the same scale as the shooter's and Skidline's sounds).
LOUD_KEEP = {
    "keep_wall": -13.0, "keep_ward": -7.0, "keep_brick": -6.0, "keep_crumble": -11.0,
    "keep_heart": -1.0, "keep_catch": -7.0, "keep_release": -5.0, "keep_launch": -9.0,
    "keep_multi": -5.0, "keep_orb": -10.0, "keep_power": -6.0, "keep_rumble": -6.0,
    "keep_round_win": -4.0, "keep_round_lose": -6.0, "keep_match_win": -3.0,
    "keep_hot": -5.0, "keep_breach": -6.0,
}


def mix_shares(*parts):
    """mix_shares((samples, energy_share[, offset_s]), ...): layers mixed by energy."""
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def stone_bell(f, d, tau):
    """A struck stone: a bell with a dull, slightly inharmonic body."""
    return layer((bell(f, d, tau, 0.35), 1.0), (bell(f * 1.47, d, tau * 0.5, 0.2), 0.35),
                 (mul(osc(f * 0.5, d, "triangle"), env_ad(d, 0.001, tau * 0.6)), 0.4))


def keep_sfx():
    s = {}
    # --- Bounces --------------------------------------------------------------
    L = 0.14
    s["keep_wall"] = fit(mix_shares(
        (thump(L, 260.0, 140.0, 0.006, 0.025), 0.5),
        (nz(L, 801, "bp", 1900.0, 1.6, tau=0.012), 0.35),
        (mul(osc(880.0, L, "triangle"), env_ad(L, 0.001, 0.02)), 0.15)), L)

    L = 0.32
    s["keep_ward"] = fade_tail(mix_shares(
        (stone_bell(523.25, L, 0.11), 0.55),
        (mul(chip(1046.5, L, 0.25, 0.03), env_ad(L, 0.001, 0.04)), 0.15),
        (thump(L, 200.0, 110.0, 0.008, 0.03), 0.2),
        (nz(L, 811, "hp", 4000.0, tau=0.006), 0.1)), 0.06)

    # --- Bricks ---------------------------------------------------------------
    L = 0.45
    s["keep_brick"] = fade_tail(drive(norm(mix_shares(
        (thump(L, 150.0, 60.0, 0.015, 0.05), 0.35),
        (nz(L, 821, "bp", curve(L, [(0.0, 1800.0), (L, 600.0)]), 1.2, tau=0.06), 0.3),
        (crackle(L, 822, 26, 0.0, 0.35, 900.0, 4200.0, 0.014, 0.6), 0.3),
        (nz(L, 823, "lp", 500.0, tau=0.12), 0.05))), 1.4), 0.08)

    L = 0.4
    s["keep_crumble"] = fade_tail(mix_shares(
        (crackle(L, 831, 18, 0.0, 0.32, 500.0, 2500.0, 0.018, 0.5), 0.5),
        (nz(L, 832, "lp", 420.0, attack=0.02, tau=0.15), 0.35),
        (thump(L, 90.0, 50.0, 0.02, 0.07), 0.15)), 0.08)

    # --- The heart ------------------------------------------------------------
    L = 1.6
    boom = mul(drive(norm(layer((thump(L, 80.0, 32.0, 0.05, 0.45), 1.0),
                               (nz(L, 841, "lp", curve(L, [(0.0, 1400.0), (L, 120.0)]), tau=0.5), 0.6))), 1.5),
               env_pts(L, [(0.0, 0.0), (0.006, 1.0), (0.5, 0.45), (L, 0.0)]))
    glass = zeros(L)
    for k, (t, f) in enumerate(((0.0, 2637.0), (0.015, 3520.0), (0.03, 2093.0), (0.05, 4186.0), (0.08, 3136.0),
                                (0.12, 2793.0), (0.17, 3951.0), (0.25, 2349.0))):
        place(glass, bell(f, L - t, 0.25 + 0.05 * k, 0.8), t, 0.5 / (1.0 + 0.15 * k))
    shards = crackle(L, 842, 60, 0.0, 0.7, 2500.0, 9000.0, 0.01, 0.9)
    s["keep_heart"] = fade_tail(fit(reverb(mix_shares((boom, 0.45), (glass, 0.35), (shards, 0.2)), 0.7, 0.35, 0.28, 0.6), L), 0.3)

    # --- Catch and release ----------------------------------------------------
    L = 0.3
    zf = curve(L, [(0.0, 180.0), (0.08, 420.0), (L, 380.0)])
    s["keep_catch"] = fade_tail(mix_shares(
        (thump(L, 120.0, 70.0, 0.01, 0.04), 0.35),
        (mul(layer((osc(zf), 1.0), (lp4(osc(zf, shape="square"), 1800.0), 0.4)), env_ad(L, 0.004, 0.12)), 0.45),
        (mul(tremolo(L, 30.0, 0.8), nz(L, 851, "bp", 900.0, 2.0, attack=0.01, tau=0.1)), 0.2)), 0.05)

    L = 0.5
    rf = curve(L, [(0.0, 300.0), (0.18, 1500.0), (L, 1100.0)])
    s["keep_release"] = fade_tail(mix_shares(
        (nz(L, 861, "bp", curve(L, [(0.0, 600.0), (0.2, 4500.0), (L, 2500.0)]), 1.1, attack=0.03, tau=0.18), 0.45),
        (mul(layer((osc(rf), 1.0), (osc([2.0 * v for v in rf]), 0.3)), env_ad(L, 0.01, 0.14)), 0.4),
        (thump(L, 170.0, 80.0, 0.01, 0.03), 0.15)), 0.08)

    # --- Round flow -----------------------------------------------------------
    L = 0.7
    lc = zeros(L)
    place(lc, bell(1318.5, 0.6, 0.25, 0.7), 0.0, 0.8)
    place(lc, bell(1975.5, 0.55, 0.3, 0.7), 0.08, 1.0)
    s["keep_launch"] = fade_tail(fit(reverb(mix_shares(
        (lc, 0.7), (nz(L, 871, "hp", 6000.0, attack=0.1, tau=0.2), 0.3)), 0.5, 0.4, 0.2, 0.25), L), 0.1)

    L = 1.0
    mh = zeros(L)
    place(mh, brass((293.66, 440.0), 0.32, attack=0.02, tau=0.2, hold=0.12, bright=2600.0), 0.0)
    place(mh, brass((440.0, 587.33, 880.0), 0.6, attack=0.02, tau=0.35, hold=0.2, bright=3200.0), 0.3)
    s["keep_multi"] = fade_tail(fit(reverb(mh, 0.6, 0.4, 0.22, 0.3), L), 0.15)

    L = 0.6
    s["keep_orb"] = fade_tail(fit(echo(layer((bell(1760.0, L, 0.2, 0.9), 1.0), (bell(2637.0, L, 0.15, 0.6), 0.5, 0.06)),
                                       0.11, 0.3, 0.25, tail=0.1), L), 0.1)

    L = 0.7
    pw = zeros(L)
    for k, f in enumerate((659.25, 783.99, 987.77, 1318.5, 1567.98)):
        place(pw, chip(f, 0.16, 0.25, 0.07), k * 0.055, 0.9)
        place(pw, bell(f * 2.0, 0.3, 0.12, 0.6), k * 0.055, 0.3)
    s["keep_power"] = fade_tail(fit(echo(pw, 0.09, 0.25, 0.2, tail=0.1), L), 0.1)

    L = 1.6
    s["keep_rumble"] = fade_tail(mix_shares(
        (mul(nz(L, 881, "lp", 160.0, attack=0.25, tau=0.9), tremolo(L, 7.0, 0.5)), 0.5),
        (crackle(L, 882, 50, 0.1, 1.4, 400.0, 2200.0, 0.02, 0.5), 0.3),
        (thump(L, 70.0, 38.0, 0.05, 0.6), 0.2)), 0.25)

    # Sparks burn hot: a rising fiery whoosh over a low brass growl.
    L = 1.2
    hot = zeros(L)
    place(hot, brass((146.83, 220.0), 0.9, attack=0.15, tau=0.45, hold=0.3, bright=1400.0), 0.1, 0.7)
    s["keep_hot"] = fade_tail(fit(reverb(mix_shares(
        (nz(L, 891, "bp", curve(L, [(0.0, 300.0), (0.55, 3200.0), (L, 1800.0)]), 0.9, attack=0.4, tau=0.5), 0.45),
        (crackle(L, 892, 40, 0.15, 1.0, 1200.0, 5000.0, 0.012, 0.6), 0.25),
        (hot, 0.3)), 0.5, 0.4, 0.2, 0.25), L), 0.2)

    # A keep is breached: two quick falling stone-bell warnings.
    L = 0.7
    br = zeros(L)
    place(br, stone_bell(880.0, 0.3, 0.09), 0.0, 1.0)
    place(br, stone_bell(659.25, 0.45, 0.12), 0.16, 1.0)
    s["keep_breach"] = fade_tail(fit(echo(br, 0.12, 0.2, 0.2, tail=0.1), L), 0.1)

    def fanfare(notes, chord_t, chord, L, bright=3000.0):
        x = zeros(L)
        for t, f, d in notes:
            place(x, brass((f, f * 2.0), d + 0.05, attack=0.01, tau=d * 0.8, hold=d * 0.5, bright=bright, detune=0.004), t)
        place(x, brass(chord, L - chord_t - 0.05, attack=0.02, tau=0.5, hold=0.25, bright=bright * 0.8), chord_t, 0.8)
        return x

    L = 1.3
    rw = fanfare(((0.0, 587.33, 0.1), (0.12, 739.99, 0.1), (0.24, 880.0, 0.14)), 0.4, (293.66, 369.99, 440.0, 587.33), L)
    place(rw, bell(1760.0, 0.8, 0.4, 0.6), 0.4, 0.25)
    s["keep_round_win"] = fade_tail(fit(reverb(rw, 0.6, 0.4, 0.22, 0.3), L), 0.15)

    L = 1.1
    rl = zeros(L)
    place(rl, brass((440.0, 880.0), 0.3, attack=0.02, tau=0.25, hold=0.1, bright=2000.0), 0.0)
    place(rl, brass((349.23, 698.46), 0.65, attack=0.02, tau=0.45, hold=0.15, bright=1800.0), 0.28)
    s["keep_round_lose"] = fade_tail(fit(reverb(rl, 0.5, 0.45, 0.2, 0.3), L), 0.15)

    L = 2.4
    mw = fanfare(((0.0, 587.33, 0.1), (0.12, 587.33, 0.1), (0.24, 587.33, 0.1), (0.36, 783.99, 0.16), (0.56, 880.0, 0.12),
                  (0.7, 783.99, 0.1), (0.82, 880.0, 0.16)), 1.0, (293.66, 369.99, 440.0, 587.33, 739.99), L, 3400.0)
    for k, f in enumerate((1760.0, 2217.5, 2637.0, 3520.0)):
        place(mw, bell(f, 1.2, 0.5, 0.7), 1.0 + k * 0.07, 0.25)
    s["keep_match_win"] = fade_tail(fit(reverb(mw, 0.7, 0.4, 0.25, 0.4), L), 0.3)

    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD_KEEP[k])
    return s


# ============================================================================
# == Music =====================================================================
# Same loop-safe engine as the arena and race tracks (gen_audio.Song / finalize).
# ============================================================================

def track_match():
    """Driving siege march, D dorian, 132 bpm, 12 bars: lute plucks over toms."""
    song = ga.Song("keep_loop", 132, 12, "D dorian")
    CH = {"Dm7": (38, (57, 60, 62, 65)), "C": (36, (55, 60, 64, 67)), "Bbmaj7": (34, (57, 58, 62, 65)),
          "A7": (33, (55, 61, 64, 69)), "F": (41, (57, 60, 65, 69)), "G": (43, (55, 59, 62, 67))}
    prog = ["Dm7", "C", "Bbmaj7", "A7", "Dm7", "C", "Bbmaj7", "A7", "Dm7", "F", "G", "A7"]
    gallop = [(0, 2, 0), (3, 1, 0), (4, 2, 12), (7, 1, 0), (8, 2, 0), (11, 1, 7), (12, 2, 12), (15, 1, 7)]
    for bar in range(12):
        sec = bar // 4
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(1.0, 0.27), bar, (0, 6, 8, 14) if bar % 2 else (0, 8, 10))
        song.hit("snare", ga.dr_snare(1.0, 0.16), bar, (4, 12))
        song.hit("hats", ga.dr_hat(), bar, list(range(0, 16, 2)), vel=(0.8, 0.45))
        if sec >= 1:
            song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.5, 0.25, 0.7, 0.25), swing=0.06)
        if bar % 4 == 0:
            song.hit("crash", ga.dr_crash(), bar, (0,))
        song.bass("bass", bar, root, gallop, ga.sy_bass, kind="saw", cut=800.0, env_amt=3.0, decay=0.07, q=1.3,
                  sub=0.7, drive_amt=1.3)
        song.arp("lute", bar, chord, (0, 2, 1, 3, 2, 1, 3, 2), ga.sy_pluck, rate=2.0, octave=12,
                 vel=(1.0, 0.6, 0.8, 0.6), bright=2600.0, decay=0.14, shape="saw", q=0.9)
        if sec >= 1:
            ga._pad(song, bar, chord, cut=1500.0, detune=0.008)
    ga._fill(song, 3, "toms")
    ga._fill(song, 7, "toms")
    ga._fill(song, 11, "roll")
    song.add("fx", song.pos(11), ga.fx_riser(song.dur(16)))
    lead = melody("D5:2 F5:2 A5:4 G5:2 F5:2 E5:2 D5:2 | E5:4 G5:4 C6:6 r:2 | D6:3 C6:3 A5:2 F5:4 G5:4 | "
                  "E5:6 C#5:2 A4:4 r:4 | A5:2 A5:2 C6:2 D6:4 C6:2 A5:4 | C6:3 A5:3 F5:2 G5:4 A5:4 | "
                  "B5:4 G5:2 D5:2 E5:4 G5:4 | A5:6 G5:2 E5:4 C#5:4")
    song.notes("lead", 4, lead, ga.sy_lead, shape="square", cut=3200.0, vib=0.008, layer2=0.4)
    song.notes("bells", 4, [nt for nt in lead if nt[0] >= 72], bell, transpose=12)
    levels = {"kick": -11.5, "snare": -16.0, "hats": -21.0, "shaker": -23.0, "crash": -24.0, "toms": -15.5,
              "bass": -12.0, "lute": -16.5, "pad": -20.0, "lead": -13.5, "bells": -23.0, "fx": -22.0}
    sends = {"snare": {"verb": 0.3}, "lead": {"echo:3": 0.3, "verb": 0.2}, "lute": {"echo:3": 0.2, "verb": 0.15},
             "pad": {"verb": 0.25}, "toms": {"verb": 0.25}, "bells": {"verb": 0.4}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.25, "pad": 0.5, "lute": 0.3})


def track_menu():
    """Calm courtyard at dusk, F major, 96 bpm, 8 bars."""
    song = ga.Song("keep_menu_loop", 96, 8, "F major")
    CH = {"Fmaj7": (41, (53, 57, 60, 64)), "Am7": (45, (55, 57, 60, 64)), "Bbmaj7": (46, (53, 57, 62, 65)),
          "C": (36, (55, 60, 64, 67)), "Dm7": (38, (53, 57, 60, 62)), "Gm7": (43, (53, 58, 62, 65))}
    prog = ["Fmaj7", "Am7", "Bbmaj7", "C", "Dm7", "Bbmaj7", "Gm7", "C"]
    walk = [(0, 4, 0), (6, 2, 7), (8, 4, 12), (14, 2, 7)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.9, 0.3), bar, (0, 10))
        song.hit("snare", ga.dr_snare(0.9, 0.2), bar, (8,))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(16)), vel=(0.5, 0.2, 0.7, 0.25), swing=0.12)
        song.bass("bass", bar, root, walk, ga.sy_bass, kind="round", cut=500.0, env_amt=1.5, sub=0.8, drive_amt=1.0)
        ga._pad(song, bar, chord, 1, cut=1300.0, attack=0.5, release=0.7)
        song.arp("lute", bar, chord, (0, 1, 2, 3, 2, 1, 2, 3), ga.sy_pluck, rate=2.0, octave=12,
                 vel=(0.9, 0.55), bright=2200.0, decay=0.22, shape="triangle", q=0.7)
    song.hit("crash", ga.dr_crash(), 0, (0,))
    song.add("fx", song.pos(7), ga.fx_riser(song.dur(16)))
    lead = melody("r:4 C5:2 F5:2 A5:4 G5:4 | E5:6 C5:2 A4:4 r:4 | r:2 D5:2 F5:2 A5:2 Bb5:4 A5:4 | G5:8 E5:4 r:4 | "
                  "r:2 A5:2 F5:2 D5:2 E5:4 F5:4 | D5:6 F5:2 A5:8 | Bb5:3 A5:1 G5:2 F5:2 D5:4 G5:4 | E5:8 r:8")
    song.notes("lead", 0, lead, ga.sy_soft)
    song.notes("bells", 0, [nt for nt in lead if nt[0] >= 69], bell, transpose=12)
    levels = {"kick": -14.0, "snare": -18.0, "shaker": -22.0, "crash": -25.0, "bass": -14.0, "pad": -18.5,
              "lute": -18.0, "lead": -14.5, "bells": -23.0, "fx": -25.0}
    sends = {"snare": {"verb": 0.4}, "lead": {"echo:3": 0.3, "verb": 0.3}, "lute": {"echo:3": 0.3, "verb": 0.2},
             "pad": {"verb": 0.3}, "bells": {"verb": 0.45}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.35}, target=MUSIC_LUFS - 1.0)


TRACKS = {"keep_loop": track_match, "keep_menu_loop": track_menu}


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
    for nm, x in keep_sfx().items():
        write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    only = sys.argv[1:]
    jobs = [j for j in ["keep_loop", "keep_menu_loop", "sfx"] if not only or j in only]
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
