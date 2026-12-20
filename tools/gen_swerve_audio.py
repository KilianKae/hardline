#!/usr/bin/env python3
"""Synthesizes the Swerveline (neon trail-steering) sound effects (44.1 kHz)
and its two music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV,
into assets/sfx/sw_*.wav and assets/music/sw_*.wav.

Run from the project root:  python3 tools/gen_swerve_audio.py
Then check levels / loops:  python3 tools/check_audio.py sw_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard).

The sounds are lines of light on a dark grid: an electric short-circuit
crackle when a head crashes, sine blips for the countdown and a bright
rising chord for GO, glassy pings for orbs (up for a good one, a sour
downward wobble for a bad one, a whoosh for a wipe), a tight tick when a
trail brushes past, a zip for threading a gap, a phase sweep for wrapping
through a wall, and synth stingers for rounds and matches.
"""
import os
import random
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, zeros, mul, place, env_ad, env_pts, white, osc, filt, lp4, drive,
    reverb, echo, loud_max, loud_integrated, master_to, write_wav, nz, thump, tone2, bell, enorm, fade_tail,
    tremolo, lin2db, hz, melody, layer, curve,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

LOUD = {
    "sw_crash": 0.0, "sw_out": -4.0, "sw_beep": -10.0, "sw_go": -4.0, "sw_orb_spawn": -14.0,
    "sw_good": -6.0, "sw_bad": -6.0, "sw_wipe": -5.0, "sw_duel": -4.0, "sw_near": -13.0,
    "sw_squeeze": -8.0, "sw_wrap": -9.0, "sw_point": -10.0, "sw_round": -6.0, "sw_round_end": -6.0,
    "sw_win": -3.0, "sw_champ": -1.0, "sw_lose": -6.0, "sw_replay": -9.0,
}


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def zap(seconds, f0, f1, seed, buzz=0.4):
    """An electric zap: a falling square sweep with a noisy buzz on it."""
    f = curve(seconds, [(0.0, f0), (seconds, f1)], "exp")
    sq = mul(osc(f, seconds, "square", duty=0.3), env_ad(seconds, 0.001, seconds * 0.35))
    bz = mul(filt(white(seconds, seed), "bp", f0 * 1.5, 1.4), env_ad(seconds, 0.0005, seconds * 0.2))
    return mix_shares((lp4(sq, 5200.0), 1.0 - buzz), (bz, buzz))


def arp(notes, step, shape="saw", tau=0.12, cut=4200.0, vel=1.0):
    total = step * len(notes) + tau * 4
    out = zeros(total)
    for k, m in enumerate(notes):
        d = tau * 4
        x = lp4(mul(osc(hz(m), d, shape), env_ad(d, 0.002, tau)), cut)
        place(out, x, k * step, vel)
    return out


def chord_hit(notes, seconds, shape="saw", cut=3000.0, tau=0.5):
    out = zeros(seconds)
    for m in notes:
        for det in (-0.006, 0.006):
            x = mul(osc(hz(m) * (1.0 + det), seconds, shape), env_ad(seconds, 0.01, tau))
            place(out, lp4(x, cut), 0.0, 0.5)
    return out


def sw_sfx():
    s = {}
    # The crash: a sharp crack, a short-circuit crackle and a sinking zap.
    L = 1.3
    x = zeros(L)
    place(x, enorm(nz(0.05, 7301, "hp", 2500.0, attack=0.0002, tau=0.01), 0.25))
    place(x, enorm(zap(0.5, 1400.0, 90.0, 7302, 0.5), 0.35))
    place(x, enorm(thump(L, 140.0, 40.0, 0.03, 0.18), 0.3))
    place(x, ga.crackle(L, 7303, 46, 0.0, 0.9, 1800.0, 7000.0, dur=0.01), 0.0, 0.45)
    s["sw_crash"] = fade_tail(reverb(drive(x, 1.5), 0.45, 0.4, 0.2, tail=0.0), 0.3)
    # You are out: a glum two-note fall under the crash.
    L = 1.2
    x = zeros(L)
    place(x, lp4(mul(osc(curve(0.5, [(0, hz(64)), (0.5, hz(60))], "exp"), 0.5, "saw"), env_ad(0.5, 0.005, 0.25)), 1800.0), 0.0, 0.6)
    place(x, lp4(mul(osc(curve(0.8, [(0, hz(57)), (0.8, hz(52))], "exp"), 0.8, "saw"), env_ad(0.8, 0.005, 0.4)), 1400.0), 0.22, 0.6)
    s["sw_out"] = fade_tail(reverb(x, 0.5, 0.4, 0.25, tail=0.0), 0.25)
    L = 0.22
    s["sw_beep"] = fade_tail(mix_shares((tone2(hz(76), L, "sine", 0.002, 0.07), 0.7), (tone2(hz(88), L, "square", 0.002, 0.03), 0.3)), 0.05)
    L = 1.4
    x = chord_hit([64, 71, 76, 83], L, "saw", 3800.0, 0.45)
    rise = mul(filt(white(0.4, 7311), "bp", 3000.0, 1.0), env_pts(0.4, [(0, 0), (0.05, 1), (0.4, 0)]))
    place(x, enorm(rise, 0.3))
    place(x, ga.dr_kick(1.0, 0.25), 0.0, 0.8)
    s["sw_go"] = fade_tail(reverb(x, 0.5, 0.35, 0.25, tail=0.0), 0.3)
    L = 0.5
    s["sw_orb_spawn"] = fade_tail(reverb(mix_shares((bell(hz(91), L, 0.12, 0.6), 0.6), (bell(hz(98), L - 0.05, 0.1, 0.5), 0.4)), 0.3, 0.4, 0.3, tail=0.0), 0.1)
    L = 0.9
    s["sw_good"] = fade_tail(reverb(arp([72, 76, 79, 84, 88], 0.05, "square", 0.08, 5000.0), 0.4, 0.35, 0.25, tail=0.0), 0.2)
    L = 0.9
    f = curve(L, [(0.0, hz(70)), (L, hz(50))], "exp")
    wob = mul(osc(f, L, "saw"), mul(env_ad(L, 0.005, 0.35), tremolo(L, 11.0, 0.6)))
    s["sw_bad"] = fade_tail(reverb(mix_shares((lp4(wob, 2400.0), 0.75), (zap(0.25, 900.0, 200.0, 7321, 0.3), 0.25)), 0.4, 0.4, 0.2, tail=0.0), 0.2)
    L = 1.6
    sweep = mul(filt(white(L, 7331), "bp", 1200.0, 0.7), env_pts(L, [(0, 0), (0.5, 1.0), (1.2, 0.3), (L, 0)]))
    hiss = mul(filt(white(L, 7332), "hp", 5000.0), env_pts(L, [(0, 0), (0.45, 0.7), (L, 0)]))
    shine = arp([84, 88, 91, 96], 0.07, "sine", 0.2, 8000.0)
    x = mix_shares((sweep, 0.5), (hiss, 0.2), (shine, 0.3, 0.45))
    s["sw_wipe"] = fade_tail(reverb(x, 0.6, 0.35, 0.3, tail=0.0), 0.3)
    # The duel: two low pulses and a tense bend.
    L = 1.6
    x = zeros(L)
    place(x, ga.dr_kick(0.7, 0.4), 0.0, 0.9)
    place(x, ga.dr_kick(0.7, 0.4), 0.28, 0.9)
    bend = mul(osc(curve(1.2, [(0, hz(45)), (1.2, hz(46.5))], "lin"), 1.2, "saw"), env_pts(1.2, [(0, 0), (0.1, 1), (0.9, 0.7), (1.2, 0)]))
    place(x, lp4(bend, 900.0), 0.28, 0.6)
    place(x, chord_hit([69, 75], 1.0, "square", 2000.0, 0.4), 0.28, 0.25)
    s["sw_duel"] = fade_tail(reverb(drive(x, 1.3), 0.5, 0.4, 0.2, tail=0.0), 0.3)
    L = 0.12
    s["sw_near"] = mix_shares((nz(L, 7341, "bp", 4200.0, 2.5, attack=0.0002, tau=0.02), 0.6), (tone2(2600.0, L, "sine", 0.0005, 0.02), 0.4))
    L = 0.4
    f = curve(L, [(0.0, 600.0), (0.25, 3200.0)], "exp")
    zip_ = mul(osc(f, L, "saw"), env_ad(L, 0.003, 0.1))
    s["sw_squeeze"] = fade_tail(mix_shares((lp4(zip_, 6000.0), 0.6), (bell(hz(96), L, 0.1, 0.5), 0.4, 0.12)), 0.08)
    L = 0.6
    f = curve(L, [(0.0, 300.0), (0.3, 2400.0), (L, 500.0)], "exp")
    ph = mul(osc(f, L, "sine"), env_ad(L, 0.004, 0.2))
    s["sw_wrap"] = fade_tail(echo(mix_shares((ph, 0.7), (nz(L, 7351, "bp", 2000.0, 1.0, tau=0.15), 0.3)), 0.07, 0.3, 0.3), 0.1)
    L = 0.3
    s["sw_point"] = fade_tail(mix_shares((bell(hz(84), L, 0.08, 0.9), 0.6), (bell(hz(91), L - 0.04, 0.07, 0.8), 0.4, 0.04)), 0.06)
    L = 1.5
    x = arp([57, 64, 69, 72, 76], 0.08, "saw", 0.14, 3200.0)
    place(x, ga.dr_snare(0.8, 0.12), 0.0, 0.4)
    s["sw_round"] = fade_tail(reverb(x, 0.5, 0.35, 0.25, tail=0.0), 0.3)
    L = 1.6
    x = chord_hit([60, 67, 72, 76], L, "saw", 2600.0, 0.6)
    place(x, ga.dr_kick(0.8, 0.3), 0.0, 0.7)
    s["sw_round_end"] = fade_tail(reverb(x, 0.55, 0.35, 0.25, tail=0.0), 0.3)
    L = 2.4
    x = arp([72, 76, 79, 84, 88, 91], 0.07, "square", 0.1, 6000.0)
    place(x, chord_hit([72, 76, 79, 84], 1.6, "saw", 4200.0, 0.7), 0.42, 0.8)
    place(x, ga.dr_kick(1.0, 0.3), 0.42, 0.8)
    place(x, ga.dr_crash(), 0.42, 0.4)
    s["sw_win"] = fade_tail(reverb(x, 0.6, 0.35, 0.28, tail=0.0), 0.4)
    L = 3.6
    x = zeros(L)
    for k, ch in enumerate(([60, 64, 67], [65, 69, 72], [67, 71, 74], [72, 76, 79, 84])):
        d = 0.36 if k < 3 else 2.4
        place(x, chord_hit(ch, d, "saw", 3800.0, 0.3 if k < 3 else 0.9), [0.0, 0.36, 0.72, 1.08][k], 0.7)
        place(x, ga.dr_kick(1.0, 0.3), [0.0, 0.36, 0.72, 1.08][k], 0.7)
    place(x, arp([84, 88, 91, 96, 100], 0.06, "square", 0.1, 7000.0), 1.08, 0.4)
    place(x, ga.dr_crash(), 1.08, 0.45)
    s["sw_champ"] = fade_tail(reverb(x, 0.65, 0.35, 0.3, tail=0.0), 0.5)
    L = 2.0
    x = zeros(L)
    for k, m in enumerate((67, 63, 58)):
        d = 0.4 if k < 2 else 1.3
        place(x, lp4(mul(osc(hz(m), d, "saw"), env_ad(d, 0.01, 0.35 if k < 2 else 0.7)), 1600.0), k * 0.32, 0.6)
    s["sw_lose"] = fade_tail(reverb(x, 0.5, 0.4, 0.25, tail=0.0), 0.3)
    L = 0.7
    f = curve(L, [(0.0, 1800.0), (L, 300.0)], "exp")
    rw = mul(osc(f, L, "saw"), env_pts(L, [(0, 0), (0.05, 1), (L, 0)]))
    s["sw_replay"] = fade_tail(mix_shares((lp4(rw, 3000.0), 0.6), (mul(white(L, 7361), tremolo(L, 30.0, 0.9)), 0.15), (bell(hz(88), L, 0.2, 0.5), 0.25)), 0.1)
    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD[k])
    return s


# == Music ===================================================================

def track_game():
    """Night drive on the grid: pulsing octave bass, gated pad, arpeggio and
    a square lead, A minor, 118 bpm."""
    song = ga.Song("sw_loop", 118, 8, "A minor")
    CH = {"Am": (45, (57, 60, 64, 69)), "F": (41, (57, 60, 65, 69)), "C": (36, (55, 60, 64, 67)),
          "G": (43, (55, 59, 62, 67)), "Em": (40, (55, 59, 64, 67)), "Dm": (38, (57, 62, 65, 69))}
    prog = ["Am", "F", "C", "G", "Am", "F", "Dm", "Em"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.9, 0.25), bar, (0, 4, 8, 12))
        song.hit("snare", ga.dr_snare(0.9, 0.14), bar, (4, 12))
        song.hit("hats", ga.dr_hat(), bar, (2, 6, 10, 14), vel=(0.55, 0.4))
        song.bass("bass", bar, root, [(i, 1, 0 if i % 2 == 0 else 12) for i in range(16)], ga.sy_bass, kind="saw", cut=700.0, env_amt=2.0, sub=0.8, drive_amt=1.2)
        for st in range(16):
            m = chord[(st * 3) % len(chord)] + 12
            song.add("arp", song.pos(bar, st), ga.sy_pluck(hz(m), song.dur(1), bright=3200.0, decay=0.1), 0.5)
        ga._pad(song, bar, chord, 1, cut=1400.0, attack=0.2, release=0.4)
    lead = melody("E5:4 A5:4 C6:6 B5:2 | A5:4 G5:4 F5:8 | E5:4 G5:4 C6:6 D6:2 | B5:8 G5:8 | "
                  "E5:4 A5:4 C6:6 E6:2 | D6:4 C6:4 A5:8 | F5:4 A5:4 D6:4 C6:4 | B5:12 r:4")
    song.notes("lead", 0, lead, ga.sy_lead, shape="square", cut=3800.0)
    levels = {"kick": -14.0, "snare": -18.0, "hats": -25.0, "bass": -14.0, "arp": -22.0, "pad": -24.0, "lead": -19.0}
    sends = {"lead": {"echo:3": 0.25, "verb": 0.3}, "arp": {"echo:3": 0.15}, "pad": {"verb": 0.35}, "snare": {"verb": 0.25}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.35, "pad": 0.4, "arp": 0.3}, target=MUSIC_LUFS - 3.0)


def track_menu():
    """Idle on the grid: slow pad, soft arpeggio, a distant lead, E minor, 92 bpm."""
    song = ga.Song("sw_menu_loop", 92, 8, "E minor")
    CH = {"Em": (40, (55, 59, 64, 67)), "C": (36, (55, 60, 64, 67)), "G": (43, (55, 59, 62, 67)),
          "D": (38, (54, 57, 62, 66)), "Am": (45, (57, 60, 64, 69)), "B": (47, (54, 59, 63, 66))}
    prog = ["Em", "C", "G", "D", "Em", "C", "Am", "B"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.6, 0.3), bar, (0, 8))
        song.hit("hats", ga.dr_hat(), bar, (4, 12), vel=(0.35, 0.3))
        song.bass("bass", bar, root, [(0, 6, 0), (8, 6, 0), (14, 2, 7)], ga.sy_bass, kind="round", cut=420.0, env_amt=1.0, sub=0.9, drive_amt=1.0)
        for st in range(0, 16, 2):
            m = chord[(st // 2) % len(chord)] + 12
            song.add("arp", song.pos(bar, st), ga.sy_pluck(hz(m), song.dur(2), bright=2400.0, decay=0.2), 0.55)
        ga._pad(song, bar, chord, 1, cut=1100.0, attack=0.8, release=1.0)
    lead = melody("B4:8 E5:4 G5:4 | E5:8 C5:8 | D5:8 G5:4 B5:4 | A5:12 r:4 | "
                  "B5:8 G5:4 E5:4 | G5:8 E5:8 | C5:8 E5:4 A5:4 | F#5:12 r:4")
    song.notes("lead", 0, lead, ga.sy_soft)
    levels = {"kick": -17.0, "hats": -26.0, "bass": -15.0, "arp": -19.0, "pad": -19.0, "lead": -18.0}
    sends = {"lead": {"echo:3": 0.3, "verb": 0.45}, "arp": {"echo:3": 0.2, "verb": 0.25}, "pad": {"verb": 0.35}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "arp": 0.25}, target=MUSIC_LUFS - 3.0)


TRACKS = {"sw_loop": track_game, "sw_menu_loop": track_menu}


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
    for nm, x in sw_sfx().items():
        write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    jobs = ["sw_loop", "sw_menu_loop", "sfx"]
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
