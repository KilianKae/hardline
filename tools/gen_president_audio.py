#!/usr/bin/env python3
"""Synthesizes Crownline's (climbing card game) sound effects (44.1 kHz) and
its two music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV.

Run from the project root:  python3 tools/gen_president_audio.py
Then check levels / loops:  python3 tools/check_audio.py pres_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard), like tools/gen_keep_audio.py.

Sound palette: a card room. Cards flick and slap on felt, knuckles knock on
the wooden rim to pass, twos land with a thump, the tax rings up like an old
till, the Scum gets a muted-trombone "wah-wah", the President a brass flourish.
The music is a small lounge combo: brushed swing, walking bass, electric piano.
"""
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, zeros, fit, mul, place, layer, curve, env_ad,
    env_pts, osc, filt, lp4, drive, reverb, echo, loud_max, loud_integrated,
    master_to, write_wav, norm, nz, thump, bell, chip, brass, enorm, fade_tail,
    lin2db, melody, wah_note, syllable,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

LOUD = {
    "pres_tick": -20.0, "pres_your_turn": -9.0, "pres_swoosh": -12.0, "pres_play": -7.0, "pres_slam": -2.0,
    "pres_knock": -10.0, "pres_sweep": -11.0, "pres_deal": -9.0, "pres_out": -6.0, "pres_fanfare": -3.0,
    "pres_wahwah": -4.0, "pres_cash": -4.0, "pres_gift": -6.0, "pres_timer": -12.0, "pres_buzz": -8.0,
    "pres_alarm": -8.0, "pres_taunt": -8.0, "pres_round_end": -5.0, "pres_match_win": -3.0,
}


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def flick(seed, L=0.07, f=3200.0):
    """One card leaving the fingers: a short bright noise flick."""
    return mix_shares(
        (nz(L, seed, "bp", curve(L, [(0.0, f * 0.6), (L, f * 1.4)]), 1.4, attack=0.004, tau=0.02), 0.8),
        (nz(L, seed + 1, "hp", 6000.0, tau=0.006), 0.2))


def slap(seed, L=0.16, body=180.0):
    """A card landing flat on felt."""
    return mix_shares(
        (nz(L, seed, "lp", 2200.0, tau=0.025), 0.55),
        (nz(L, seed + 1, "bp", 900.0, 1.0, tau=0.018), 0.25),
        (thump(L, body, body * 0.6, 0.006, 0.03), 0.2))


def knock(seed, L=0.12):
    """Knuckle on the wooden rim."""
    return mix_shares(
        (thump(L, 420.0, 260.0, 0.004, 0.025), 0.5),
        (nz(L, seed, "bp", 1400.0, 2.5, tau=0.014), 0.4),
        (nz(L, seed + 1, "hp", 4000.0, tau=0.003), 0.1))


def sfx():
    s = {}
    L = 0.05
    s["pres_tick"] = fade_tail(mix_shares((nz(L, 101, "bp", 3800.0, 3.0, tau=0.006), 0.6),
                                          (mul(osc(2400.0, L, "triangle"), env_ad(L, 0.001, 0.008)), 0.4)), 0.01)
    L = 0.6
    yt = zeros(L)
    place(yt, bell(987.77, 0.5, 0.18, 0.6), 0.0, 0.7)
    place(yt, bell(1318.5, 0.45, 0.2, 0.6), 0.09, 1.0)
    s["pres_your_turn"] = fade_tail(fit(reverb(yt, 0.4, 0.4, 0.18, 0.2), L), 0.1)
    s["pres_swoosh"] = fade_tail(flick(111, 0.12, 2600.0), 0.03)
    s["pres_play"] = fade_tail(layer((flick(121, 0.05), 0.35), (slap(124), 1.0, 0.035)), 0.04)
    # A two lands: a fat slap, a low thump and a short brass stab.
    L = 0.7
    stab = brass((220.0, 277.18, 329.63, 440.0), 0.35, attack=0.008, tau=0.18, hold=0.05, bright=2800.0)
    s["pres_slam"] = fade_tail(fit(reverb(mix_shares(
        (drive(norm(slap(131, 0.3, 120.0)), 1.6), 0.45),
        (thump(L, 90.0, 45.0, 0.02, 0.18), 0.3),
        (stab, 0.25, 0.02)), 0.5, 0.4, 0.15, 0.25), L), 0.12)
    L = 0.36
    kn = zeros(L)
    place(kn, knock(141), 0.0, 1.0)
    place(kn, knock(145), 0.13, 0.8)
    s["pres_knock"] = fade_tail(kn, 0.04)
    L = 0.5
    s["pres_sweep"] = fade_tail(mix_shares(
        (nz(L, 151, "bp", curve(L, [(0.0, 1200.0), (L, 2600.0)]), 0.9, attack=0.05, tau=0.25), 0.7),
        (nz(L, 152, "lp", 700.0, attack=0.03, tau=0.2), 0.3)), 0.1)
    # The deal: a riffle, then cards flicked round the table.
    L = 1.6
    dl = zeros(L)
    for k in range(18):
        place(dl, nz(0.02, 160 + k, "bp", 3000.0 + 120.0 * (k % 5), 2.0, tau=0.006), k * 0.013, 0.6)
    for k in range(22):
        place(dl, flick(200 + k * 2, 0.05, 2800.0 + 200.0 * (k % 4)), 0.28 + k * 0.058, 0.55 + 0.1 * (k % 3))
    s["pres_deal"] = fade_tail(dl, 0.08)
    L = 0.7
    od = zeros(L)
    for k, f in enumerate((783.99, 1046.5, 1318.5)):
        place(od, bell(f, 0.5, 0.2, 0.7), k * 0.06, 0.8)
    s["pres_out"] = fade_tail(fit(reverb(od, 0.5, 0.4, 0.2, 0.25), L), 0.1)

    def fanfare(notes, chord_t, chord, L, bright=3000.0):
        x = zeros(L)
        for t, f, d in notes:
            place(x, brass((f, f * 2.0), d + 0.05, attack=0.01, tau=d * 0.8, hold=d * 0.5, bright=bright, detune=0.004), t)
        place(x, brass(chord, L - chord_t - 0.05, attack=0.02, tau=0.5, hold=0.25, bright=bright * 0.8), chord_t, 0.8)
        return x

    L = 1.6
    ff = fanfare(((0.0, 523.25, 0.09), (0.1, 523.25, 0.09), (0.2, 659.25, 0.12), (0.34, 783.99, 0.16)), 0.52,
                 (261.63, 329.63, 392.0, 523.25, 659.25), L, 3400.0)
    for k, f in enumerate((2093.0, 2637.0, 3136.0)):
        place(ff, bell(f, 0.8, 0.4, 0.7), 0.52 + k * 0.06, 0.2)
    s["pres_fanfare"] = fade_tail(fit(reverb(ff, 0.6, 0.4, 0.22, 0.35), L), 0.2)
    # Wah-wah-wah-waaah.
    L = 2.0
    ww = zeros(L)
    for k, (f, d) in enumerate(((311.13, 0.32), (293.66, 0.32), (277.18, 0.32), (261.63, 0.9))):
        place(ww, wah_note(f, d, 1500.0, vib=0.02 if k == 3 else 0.0, sag=0.97 if k == 3 else 1.0), k * 0.34, 1.0)
    s["pres_wahwah"] = fade_tail(fit(reverb(ww, 0.4, 0.5, 0.15, 0.3), L), 0.25)
    # Ka-ching: a till bell and the drawer's coins.
    L = 1.0
    cs = zeros(L)
    place(cs, knock(301, 0.1), 0.0, 0.6)
    place(cs, nz(0.08, 303, "bp", 2500.0, 1.5, tau=0.03), 0.02, 0.4)
    place(cs, bell(2093.0, 0.8, 0.35, 1.0), 0.12, 0.9)
    place(cs, bell(2637.0, 0.8, 0.3, 1.0), 0.12, 0.6)
    for k in range(7):
        place(cs, bell(4200.0 + 380.0 * (k % 4), 0.12, 0.04, 1.0), 0.25 + k * 0.05, 0.25)
    s["pres_cash"] = fade_tail(fit(reverb(cs, 0.4, 0.3, 0.15, 0.2), L), 0.15)
    # A gift: a polite, slightly sarcastic "ta-da".
    L = 0.9
    gf = zeros(L)
    place(gf, chip(659.25, 0.12, 0.25, 0.05), 0.0, 0.7)
    place(gf, chip(987.77, 0.3, 0.25, 0.16), 0.12, 0.9)
    place(gf, bell(1975.5, 0.5, 0.25, 0.7), 0.12, 0.35)
    s["pres_gift"] = fade_tail(fit(echo(gf, 0.11, 0.25, 0.2, tail=0.2), L), 0.12)
    L = 0.08
    s["pres_timer"] = fade_tail(mix_shares((nz(L, 401, "bp", 2600.0, 4.0, tau=0.008), 0.5),
                                           (thump(L, 900.0, 700.0, 0.002, 0.01), 0.5)), 0.02)
    L = 0.5
    s["pres_buzz"] = fade_tail(mul(lp4(layer((osc(110.0, L, "square"), 1.0), (osc(116.0, L, "saw"), 0.6)), 1800.0),
                                   env_pts(L, [(0.0, 0.0), (0.01, 1.0), (0.4, 0.9), (L, 0.0)])), 0.05)
    L = 0.4
    al = zeros(L)
    place(al, chip(1567.98, 0.09, 0.5, 0.05), 0.0)
    place(al, chip(1567.98, 0.09, 0.5, 0.05), 0.15)
    s["pres_alarm"] = fade_tail(al, 0.05)
    # A cheeky "heh!".
    s["pres_taunt"] = fade_tail(syllable(0.22, [(0.0, 260.0), (0.1, 340.0), (0.22, 300.0)], [(0.0, "e"), (0.22, "e")],
                                         1.2, 0.08, 0.03, 501), 0.04)
    L = 1.2
    re = zeros(L)
    place(re, ga.sy_ep(523.25, 0.6), 0.0, 0.5)
    place(re, ga.sy_ep(659.25, 0.6), 0.0, 0.5)
    place(re, ga.sy_ep(783.99, 0.6), 0.0, 0.5)
    place(re, bell(1567.98, 0.8, 0.4, 0.6), 0.05, 0.3)
    s["pres_round_end"] = fade_tail(fit(reverb(re, 0.6, 0.4, 0.25, 0.3), L), 0.2)
    L = 2.6
    mw = fanfare(((0.0, 523.25, 0.1), (0.12, 659.25, 0.1), (0.24, 783.99, 0.1), (0.36, 1046.5, 0.18), (0.6, 987.77, 0.1),
                  (0.72, 1046.5, 0.2)), 1.0, (261.63, 329.63, 392.0, 523.25, 659.25, 783.99), L, 3600.0)
    for k, f in enumerate((2093.0, 2637.0, 3136.0, 4186.0)):
        place(mw, bell(f, 1.2, 0.5, 0.7), 1.0 + k * 0.07, 0.25)
    s["pres_match_win"] = fade_tail(fit(reverb(mw, 0.7, 0.4, 0.25, 0.4), L), 0.3)
    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD[k])
    return s


# ============================================================================
# == Music =====================================================================
# ============================================================================

def walk(chord_root, nxt):
    """A walking bass bar: root, third-ish, fifth, a chromatic step to the next root."""
    step = -1 if nxt > chord_root else 1
    return [(0, 4, 0), (4, 4, 4 if (chord_root % 12) in (0, 5, 7) else 3), (8, 4, 7), (12, 4, nxt - chord_root + step)]


def track_table():
    """Card-room swing, Bb major, 116 bpm, 8 bars: brushes, walking bass, Rhodes, vibes."""
    song = ga.Song("pres_loop", 116, 8, "Bb major")
    CH = {"Bbmaj7": (34, (57, 58, 62, 65)), "G7": (31, (53, 59, 62, 65)), "Cm7": (36, (55, 58, 60, 63)),
          "F7": (29, (51, 57, 60, 63)), "Dm7": (38, (53, 57, 60, 62)), "Ebmaj7": (39, (55, 58, 62, 63))}
    prog = ["Bbmaj7", "G7", "Cm7", "F7", "Dm7", "G7", "Cm7", "F7"]
    sw = 0.33
    for bar in range(8):
        root, chord = CH[prog[bar]]
        nxt = CH[prog[(bar + 1) % 8]][0]
        song.hit("kick", ga.dr_kick(0.8, 0.25), bar, (0, 10) if bar % 2 else (0, 8))
        song.hit("snare", ga.dr_snare(0.6, 0.12), bar, (4, 12), vel=(0.5,))
        song.hit("hats", ga.dr_hat(), bar, (0, 4, 6, 8, 12, 14), vel=(0.8, 0.9, 0.5, 0.8, 0.9, 0.5), swing=sw)
        song.hit("shaker", ga.dr_shaker(), bar, list(range(0, 16, 2)), vel=(0.6, 0.35), swing=sw)
        song.bass("bass", bar, root, walk(root, nxt), ga.sy_bass, kind="round", cut=700.0, env_amt=1.4, sub=0.8,
                  drive_amt=1.0, decay=0.2)
        for st in ((0, 6) if bar % 2 == 0 else (2, 10)):
            song.add("keys", song.pos(bar, st), layer(*[(ga.sy_ep(ga.hz(m), song.dur(3)), 0.3) for m in chord]))
    song.hit("crash", ga.dr_crash(), 0, (0,), g=0.6)
    ga._fill(song, 7, "snare")
    lead = melody("F5:3 D5:1 Bb4:4 C5:2 D5:2 F5:4 | G5:3 F5:1 D5:4 B4:4 r:4 | C5:2 Eb5:2 G5:4 Bb5:3 G5:1 F5:4 | "
                  "Eb5:6 D5:2 C5:4 A4:4 | D5:2 F5:2 A5:4 G5:3 F5:1 D5:4 | B4:3 D5:1 F5:4 G5:4 r:4 | "
                  "Eb5:3 G5:1 Bb5:4 A5:2 G5:2 F5:4 | Eb5:4 C5:4 A4:4 F4:4")
    swung = [(st + (sw if int(st) % 2 == 1 else 0.0), ln, m) for st, ln, m in lead]
    song.notes("vibes", 0, swung, bell, transpose=0, gate=1.0, tau=0.5, bright=0.6)
    levels = {"kick": -16.0, "snare": -21.0, "hats": -20.0, "shaker": -25.0, "crash": -26.0, "bass": -12.5,
              "keys": -17.5, "vibes": -14.0}
    sends = {"keys": {"verb": 0.25}, "vibes": {"echo:3": 0.25, "verb": 0.35}, "snare": {"verb": 0.2}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.1}, target=MUSIC_LUFS - 2.0)


def track_menu():
    """Late lounge, Eb major, 84 bpm, 8 bars: just keys, bass and a soft vibe line."""
    song = ga.Song("pres_menu_loop", 84, 8, "Eb major")
    CH = {"Ebmaj7": (39, (55, 58, 62, 63)), "Cm7": (36, (55, 58, 60, 63)), "Fm7": (41, (56, 60, 63, 65)),
          "Bb7": (34, (56, 58, 62, 65)), "Abmaj7": (44, (55, 60, 63, 67)), "G7": (31, (53, 59, 62, 65))}
    prog = ["Ebmaj7", "Cm7", "Fm7", "Bb7", "Abmaj7", "G7", "Cm7", "Bb7"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        nxt = CH[prog[(bar + 1) % 8]][0]
        song.hit("hats", ga.dr_hat(), bar, (4, 12), vel=(0.6,))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(0, 16, 2)), vel=(0.5, 0.25), swing=0.3)
        song.bass("bass", bar, root, [(0, 8, 0), (8, 6, 7), (14, 2, nxt - root - 1)], ga.sy_bass, kind="round",
                  cut=500.0, env_amt=1.2, sub=0.9, drive_amt=1.0, decay=0.3)
        song.add("keys", song.pos(bar, 0), layer(*[(ga.sy_ep(ga.hz(m), song.dur(12)), 0.3) for m in chord]))
    lead = melody("r:4 G5:4 Bb5:4 G5:4 | Eb5:8 r:8 | r:4 Ab5:4 C6:4 Ab5:4 | F5:8 r:8 | "
                  "r:4 Eb5:4 G5:4 C6:4 | B5:8 G5:8 | r:4 G5:4 Eb5:4 C5:4 | D5:12 r:4")
    song.notes("vibes", 0, lead, bell, gate=1.0, tau=0.7, bright=0.5)
    levels = {"hats": -24.0, "shaker": -26.0, "bass": -14.0, "keys": -17.0, "vibes": -15.0}
    sends = {"keys": {"verb": 0.35}, "vibes": {"echo:3": 0.3, "verb": 0.45}}
    return song, ga.finalize(song, levels, sends, {}, target=MUSIC_LUFS - 3.0)


TRACKS = {"pres_loop": track_table, "pres_menu_loop": track_menu}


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
    for nm, x in sfx().items():
        write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    only = sys.argv[1:]
    jobs = [j for j in ["pres_loop", "pres_menu_loop", "sfx"] if not only or j in only]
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
