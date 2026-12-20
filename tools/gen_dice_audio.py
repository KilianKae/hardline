#!/usr/bin/env python3
"""Synthesizes the Bluffline (liar's dice) sound effects (44.1 kHz) and its two
music loops (32 kHz, RIFF 'smpl' loop chunk) as 16-bit mono WAV, into
assets/sfx/dice_*.wav and assets/music/dice_*.wav.

Run from the project root:  python3 tools/gen_dice_audio.py
Then check levels / loops:  python3 tools/check_audio.py dice_

Pure standard library, deterministic seeds. Reuses the DSP toolkit, mastering
and music engine of tools/gen_audio.py (imported; its generation only runs
under its own __main__ guard).

The sounds are bone dice in a leather cup over green felt: the rattle of the
shake, the slam of the cup, the dice settling, a soft leather lift, the clack
of a bid, a rising wooden tick for every counted die, stings for LIAR and
SPOT ON, the verdicts, a die flung off the table and one dropped back in, a
cup toppling when a player is out, a fanfare for the last cup standing, a
sting when you win a call and the room cheering when YOU win.
"""
import os
import random
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as ga  # noqa: E402
from gen_audio import (  # noqa: E402
    SHOT_LUFS, MUSIC_RATE, MUSIC_LUFS, n, zeros, mul, place, layer, env_ad, env_pts, white, filt, lp4,
    reverb, loud_max, loud_integrated, master_to, write_wav, nz, thump, tone2, bell, enorm, fade_tail,
    tremolo, lin2db, hz, melody,
)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")

# Loudness slots relative to SHOT_LUFS (the shooter's scale).
LOUD = {
    "dice_rattle": -8.0, "dice_slam": -4.0, "dice_tumble": -10.0, "dice_lift": -12.0, "dice_bid": -8.0,
    "dice_pick": -16.0, "dice_turn": -9.0, "dice_tick": -7.0, "dice_liar": -2.0, "dice_spot": -3.0,
    "dice_holds": -5.0, "dice_caught": -5.0, "dice_lose": -6.0, "dice_gain": -7.0, "dice_out": -4.0,
    "dice_win": -3.0, "dice_round": -6.0, "dice_emote": -12.0, "dice_cheer": -4.0, "dice_callwin": -5.0,
}


def mix_shares(*parts):
    return layer(*[(enorm(p[0], p[1]), 1.0) + tuple(p[2:]) for p in parts])


def click(f, seconds, tau, seed, bright=1.0):
    """One die on another: a hard, short, inharmonic click."""
    out = zeros(seconds)
    for ratio, g, tk in ((1.0, 1.0, 1.0), (1.73, 0.6 * bright, 0.6), (2.9, 0.35 * bright, 0.4)):
        place(out, tone2(f * ratio, seconds, "sine", 0.0003, tau * tk), 0.0, g)
    place(out, nz(seconds, seed, "hp", 3500.0, attack=0.0001, tau=0.002), 0.0, 0.6)
    return out


def knock(f, seconds, tau, seed, bright=1.0):
    """A dry wood knock: a few short partials and a click."""
    out = zeros(seconds)
    for ratio, g, tk in ((1.0, 1.0, 1.0), (1.58, 0.55 * bright, 0.7), (2.41, 0.3 * bright, 0.5)):
        place(out, tone2(f * ratio, seconds, "sine", 0.0005, tau * tk), 0.0, g)
    place(out, nz(seconds, seed, "hp", 2500.0, attack=0.0002, tau=0.004), 0.0, 0.5)
    return out


def clatter(seconds, seed, count, t0, t1, lo=1800.0, hi=3600.0, muffle=None, decay=1.0):
    """`count` dice clicks scattered between t0 and t1, quieter towards the end."""
    rng = random.Random(seed)
    out = zeros(seconds)
    for _ in range(count):
        t = rng.uniform(t0, t1)
        k = (t - t0) / max(0.001, t1 - t0)
        place(out, click(rng.uniform(lo, hi), 0.05, rng.uniform(0.004, 0.009), rng.randint(0, 99999)), t,
              rng.uniform(0.3, 1.0) * (1.0 - 0.7 * k * decay))
    if muffle:
        out = lp4(out, muffle)
    return out


def sting(chord, seconds, bright, seed):
    """A short brass stab with a felt-mallet thump under it."""
    out = zeros(seconds)
    place(out, ga.brass([hz(m) for m in chord], seconds, attack=0.012, tau=0.45, hold=0.08, bright=bright), 0.0, 1.0)
    place(out, thump(0.5, 110.0, 55.0, 0.03, 0.14), 0.0, 0.9)
    return out


def dice_sfx():
    s = {}
    # The shake: strokes of the cup (about 7 a second), dice hitting leather.
    L = 1.05
    shake = zeros(L)
    rng = random.Random(9301)
    for k in range(7):
        t = 0.02 + k * 0.142
        place(shake, clatter(0.16, 9310 + k, 7, 0.0, 0.09, 1400.0, 3000.0), t, 0.8 + 0.2 * rng.random())
        place(shake, lp4(nz(0.1, 9320 + k, "bp", 700.0, q=0.8, attack=0.004, tau=0.03), 900.0), t, 0.25)
    s["dice_rattle"] = fade_tail(lp4(shake, 5200.0), 0.05)
    # The slam: leather on felt, the dice jump inside.
    L = 0.45
    slam = zeros(L)
    place(slam, thump(0.35, 120.0, 52.0, 0.025, 0.09), 0.0, 1.0)
    place(slam, lp4(nz(0.2, 9331, "bp", 400.0, q=0.7, attack=0.0008, tau=0.03), 1200.0), 0.0, 0.5)
    place(slam, knock(240.0, 0.2, 0.03, 9332, 0.5), 0.0, 0.3)
    place(slam, clatter(0.3, 9333, 6, 0.008, 0.11, 1500.0, 2600.0, muffle=2600.0), 0.0, 0.4)
    s["dice_slam"] = fade_tail(slam, 0.08)
    # The dice settling under your own cup.
    L = 0.8
    tum = zeros(L)
    t = 0.0
    gap = 0.03
    rng = random.Random(9341)
    while t < 0.7:
        place(tum, click(rng.uniform(1700.0, 3200.0), 0.05, 0.006, rng.randint(0, 9999)), t, 1.0 - t)
        t += gap
        gap *= rng.uniform(1.12, 1.3)
    s["dice_tumble"] = fade_tail(lp4(tum, 6000.0), 0.05)
    # The cups lift: a soft leather whoosh.
    L = 0.5
    s["dice_lift"] = fade_tail(mul(filt(white(L, 9351), "bp", 900.0, 0.7), env_pts(L, [(0.0, 0.0), (0.15, 1.0), (0.5, 0.0)])), 0.05)
    # A bid: a bone token set down on felt.
    L = 0.25
    s["dice_bid"] = mix_shares((knock(980.0, L, 0.012, 9361), 0.6), (click(2600.0, L, 0.006, 9362), 0.25),
                               (thump(L, 190.0, 120.0, 0.01, 0.03), 0.15))
    L = 0.08
    s["dice_pick"] = mix_shares((knock(1500.0, L, 0.006, 9371, 0.4), 1.0))
    L = 0.9
    turn = zeros(L)
    place(turn, bell(hz(79), L, 0.35, 0.7), 0.0, 1.0)
    place(turn, bell(hz(84), L - 0.1, 0.4, 0.7), 0.1, 0.9)
    s["dice_turn"] = fade_tail(reverb(turn, 0.35, 0.4, 0.15, tail=0.0), 0.2)
    # One counted die: a wooden tock with a little bell (the game raises the pitch).
    L = 0.4
    s["dice_tick"] = fade_tail(mix_shares((knock(620.0, L, 0.05, 9381, 0.8), 0.6), (bell(hz(76), L, 0.18, 0.6), 0.4)), 0.1)
    # LIAR! A minor stab, a slam and a crash swell.
    L = 1.3
    liar = zeros(L)
    place(liar, sting((50, 53, 57, 62), 0.7, 2400.0, 9391), 0.0, 1.0)
    place(liar, lp4(ga.dr_crash(9392), 7000.0), 0.0, 0.35)
    place(liar, thump(0.6, 80.0, 40.0, 0.05, 0.2), 0.0, 0.8)
    s["dice_liar"] = fade_tail(reverb(liar, 0.5, 0.35, 0.2, tail=0.0), 0.2)
    # SPOT ON: a bright rising run of bells over the thump.
    L = 1.3
    spot = zeros(L)
    place(spot, thump(0.5, 100.0, 50.0, 0.04, 0.15), 0.0, 0.7)
    for k, m in enumerate((72, 76, 79, 83, 86)):
        place(spot, bell(hz(m), 0.9, 0.35, 0.9), 0.03 * k, 0.6)
    s["dice_spot"] = fade_tail(reverb(spot, 0.5, 0.35, 0.22, tail=0.0), 0.2)
    # The bid holds: a firm major chord.
    L = 1.2
    holds = zeros(L)
    place(holds, sting((55, 59, 62, 67), 0.6, 3000.0, 9401), 0.0, 0.8)
    for k, m in enumerate((79, 83, 86)):
        place(holds, bell(hz(m), 0.8, 0.4, 0.8), 0.06 + 0.05 * k, 0.5)
    s["dice_holds"] = fade_tail(reverb(holds, 0.45, 0.4, 0.2, tail=0.0), 0.2)
    # Caught bluffing: a sagging brass "wah-wah".
    L = 1.3
    caught = zeros(L)
    for k, m in enumerate((58, 57, 56, 53)):
        dur = 0.22 if k < 3 else 0.6
        place(caught, ga.wah_note(hz(m), dur, open_hz=1500.0, vib=0.02 if k == 3 else 0.0, sag=0.97), 0.2 * k, 0.8)
    s["dice_caught"] = fade_tail(reverb(caught, 0.4, 0.4, 0.15, tail=0.0), 0.2)
    # A lost die: flung off the table, it bounces on the wooden floor.
    L = 1.1
    lose = zeros(L)
    place(lose, mul(filt(white(0.3, 9411), "bp", 1600.0, 1.0), env_pts(0.3, [(0.0, 0.0), (0.12, 1.0), (0.3, 0.0)])), 0.0, 0.25)
    t = 0.3
    gap = 0.22
    g = 1.0
    for _ in range(6):
        place(lose, knock(720.0, 0.12, 0.02, int(t * 1000), 0.7), t, g)
        t += gap
        gap *= 0.62
        g *= 0.62
    s["dice_lose"] = fade_tail(lose, 0.08)
    # A die won back: it drops in with a sparkle.
    L = 1.0
    gain = zeros(L)
    t = 0.0
    gap = 0.16
    g = 1.0
    for _ in range(5):
        place(gain, click(2400.0, 0.06, 0.008, int(t * 1000) + 7), t, g)
        t += gap
        gap *= 0.6
        g *= 0.7
    for k, m in enumerate((84, 88, 91)):
        place(gain, bell(hz(m), 0.6, 0.3, 0.9), 0.05 + 0.06 * k, 0.45)
    s["dice_gain"] = fade_tail(reverb(gain, 0.4, 0.4, 0.18, tail=0.0), 0.15)
    # Out: the cup topples and a low brass falls away.
    L = 1.6
    out = zeros(L)
    place(out, thump(0.4, 140.0, 60.0, 0.03, 0.1), 0.0, 0.9)
    place(out, knock(320.0, 0.3, 0.05, 9421, 0.6), 0.05, 0.5)
    for k, m in enumerate((55, 51, 48)):
        place(out, ga.brass([hz(m)], 0.4 if k < 2 else 0.8, attack=0.02, tau=0.35, hold=0.05, bright=1500.0), 0.25 + 0.22 * k, 0.6)
    s["dice_out"] = fade_tail(reverb(out, 0.45, 0.4, 0.2, tail=0.0), 0.25)
    # The match: a fanfare for the last cup standing.
    L = 2.4
    win = zeros(L)
    for k, chord in enumerate(((57, 60, 64), (59, 62, 65), (60, 64, 69))):
        dur = 0.5 if k < 2 else 1.3
        for m in chord:
            place(win, mul(ga.brass([hz(m)], dur, attack=0.02, tau=0.35, hold=0.05), env_ad(dur, 0.01, 0.4)), k * 0.2, 0.4)
    for k, m in enumerate((81, 84, 88, 93)):
        place(win, bell(hz(m), 1.2, 0.5, 0.8), 0.4 + k * 0.06, 0.5)
    place(win, clatter(1.0, 9431, 14, 0.4, 0.9, 1600.0, 3200.0), 0.0, 0.3)
    s["dice_win"] = fade_tail(reverb(win, 0.55, 0.35, 0.25, tail=0.0), 0.3)
    L = 1.4
    rnd = zeros(L)
    for k, m in enumerate((76, 72, 69)):
        place(rnd, bell(hz(m), L - k * 0.12, 0.45, 0.7), k * 0.12, 0.8)
    s["dice_round"] = fade_tail(reverb(rnd, 0.45, 0.4, 0.2, tail=0.0), 0.25)
    L = 0.18
    s["dice_emote"] = fade_tail(mix_shares((bell(hz(88), L, 0.06, 0.4), 0.6), (knock(1200.0, L, 0.01, 9441, 0.4), 0.4)), 0.05)
    # YOU WIN: the room cheers under the fanfare (a crowd of claps that swells
    # and thins out, a rising bell run, a held major chord).
    L = 3.0
    cheer = zeros(L)
    rng = random.Random(9451)
    for i in range(260):
        t = rng.uniform(0.0, 2.4)
        g = rng.uniform(0.3, 1.0) * min(1.0, t / 0.25 + 0.2) * (1.0 - t / 2.8)
        place(cheer, nz(0.045, 9460 + i, "bp", rng.uniform(900.0, 2600.0), q=1.2, attack=0.0008, tau=0.012), t, g * 0.5)
    place(cheer, lp4(nz(2.6, 9459, "bp", 1100.0, q=0.6, attack=0.25, tau=0.9, hold=0.6), 3200.0), 0.0, 0.18)
    for k, m in enumerate((72, 76, 79, 84, 88)):
        place(cheer, bell(hz(m), 0.9, 0.35, 0.9), 0.05 + k * 0.07, 0.42)
    for m in (60, 64, 67, 72):
        place(cheer, mul(ga.brass([hz(m)], 1.6, attack=0.03, tau=0.6, hold=0.3), env_ad(1.6, 0.02, 0.7)), 0.4, 0.3)
    s["dice_cheer"] = fade_tail(reverb(cheer, 0.5, 0.35, 0.22, tail=0.0), 0.35)
    # You won the call: a bright two-step up with a clack of dice.
    L = 0.9
    cw = zeros(L)
    for k, chord in enumerate(((67, 72, 76), (72, 76, 79, 84))):
        for m in chord:
            place(cw, bell(hz(m + 12), 0.6 if k else 0.3, 0.3, 0.9), k * 0.11, 0.35)
    place(cw, sting((60, 64, 67), 0.5, 2600.0, 9471), 0.11, 0.5)
    place(cw, clatter(0.3, 9472, 6, 0.0, 0.12, 2000.0, 3600.0), 0.0, 0.4)
    s["dice_callwin"] = fade_tail(reverb(cw, 0.4, 0.4, 0.18, tail=0.0), 0.15)
    for k in list(s):
        s[k] = master_to(s[k], SHOT_LUFS + LOUD[k])
    return s


# == Music ===================================================================

def track_table():
    """Back-room swing: brushes, a walking bass, a sly clarinet-ish line on a soft
    lead, Rhodes comping, A minor, 96 bpm."""
    song = ga.Song("dice_loop", 96, 8, "A minor")
    CH = {"Am7": (45, (55, 60, 64, 67)), "Dm7": (38, (57, 60, 62, 65)), "E7": (40, (56, 59, 62, 64)),
          "Fmaj7": (41, (57, 60, 64, 65)), "Bm7b5": (47, (57, 59, 62, 65)), "Gm7": (43, (58, 62, 65, 67)),
          "C7": (36, (58, 60, 64, 67))}
    prog = ["Am7", "Dm7", "Bm7b5", "E7", "Am7", "Fmaj7", "Bm7b5", "E7"]
    walk = [(0, 3, 0), (4, 3, 3), (8, 3, 7), (12, 3, 5)]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.75, 0.22), bar, (0, 8))
        song.hit("shaker", ga.dr_shaker(), bar, list(range(0, 16, 2)), vel=(0.6, 0.35), swing=0.2)
        song.hit("snare", ga.dr_snare(0.5, 0.1), bar, (4, 12), vel=(0.55, 0.65))
        song.hit("hats", ga.dr_hat(), bar, (2, 6, 10, 14), vel=(0.5, 0.35), swing=0.2)
        song.bass("bass", bar, root, walk, ga.sy_bass, kind="round", cut=480.0, env_amt=1.4, sub=0.9, drive_amt=1.0)
        for st, ln, v in ((2, 2, 0.75), (10, 2, 0.65)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.014 * k), ga.sy_ep(hz(m), song.dur(ln)), v)
    lead = melody("E5:3 r:1 G5:2 A5:2 C6:4 B5:2 A5:2 | F5:4 r:2 E5:2 D5:4 F5:4 | "
                  "D5:3 r:1 F5:2 G#5:2 B5:4 A5:2 G#5:2 | E5:8 r:8 | "
                  "A5:3 r:1 C6:2 E6:2 D6:4 C6:2 A5:2 | C6:4 r:2 A5:2 F5:4 E5:4 | "
                  "D5:2 F5:2 A5:2 G#5:2 B5:4 D6:4 | C6:3 B5:1 G#5:4 E5:8")
    song.notes("lead", 0, lead, ga.sy_soft, attack=0.03, release=0.2, vib=0.006)
    levels = {"kick": -16.0, "snare": -22.0, "hats": -25.0, "shaker": -23.0, "bass": -13.0, "ep": -19.0, "lead": -16.0}
    sends = {"lead": {"echo:3": 0.18, "verb": 0.32}, "ep": {"verb": 0.25}, "snare": {"verb": 0.25}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "ep": 0.2}, target=MUSIC_LUFS - 3.0)


def track_menu():
    """Lamp-lit and slow: Rhodes, pad and a music-box line, D minor, 76 bpm."""
    song = ga.Song("dice_menu_loop", 76, 8, "D minor")
    CH = {"Dm9": (38, (57, 60, 64, 65)), "Gm7": (43, (58, 62, 65, 67)), "Bbmaj7": (46, (57, 62, 65, 69)),
          "A7": (45, (57, 61, 64, 67)), "Fmaj7": (41, (57, 60, 64, 65)), "Em7b5": (40, (58, 62, 64, 67))}
    prog = ["Dm9", "Gm7", "Bbmaj7", "A7", "Dm9", "Fmaj7", "Em7b5", "A7"]
    for bar in range(8):
        root, chord = CH[prog[bar]]
        song.hit("kick", ga.dr_kick(0.7, 0.25), bar, (0,))
        song.hit("shaker", ga.dr_shaker(), bar, (2, 6, 10, 14), vel=(0.5, 0.3), swing=0.14)
        song.bass("bass", bar, root, [(0, 6, 0), (8, 6, 7)], ga.sy_bass, kind="round", cut=420.0, env_amt=1.0, sub=0.9, drive_amt=1.0)
        for st, ln, v in ((0, 6, 0.85), (8, 6, 0.7)):
            for k, m in enumerate(chord):
                song.add("ep", song.pos(bar, st) + n(0.02 * k), ga.sy_ep(hz(m), song.dur(ln)), v)
        ga._pad(song, bar, chord, 1, cut=1000.0, attack=0.8, release=0.9)
    box = melody("A5:2 F5:2 D5:4 E5:2 F5:2 A5:4 | D6:4 A5:4 G5:8 | F5:2 G5:2 A5:4 Bb5:2 A5:2 G5:4 | "
                 "E5:4 C#5:4 A4:8 | A5:2 F5:2 D5:4 E5:2 F5:2 A5:4 | C6:4 A5:4 F5:8 | "
                 "G5:2 Bb5:2 E5:4 G5:2 F5:2 E5:4 | C#5:8 r:8")
    song.notes("box", 0, box, bell, tau=0.5, bright=0.7)
    levels = {"kick": -17.0, "shaker": -24.0, "bass": -14.0, "ep": -16.0, "pad": -19.0, "box": -16.0}
    sends = {"box": {"echo:3": 0.3, "verb": 0.4}, "ep": {"verb": 0.25}, "pad": {"verb": 0.35}}
    return song, ga.finalize(song, levels, sends, {"bass": 0.2, "pad": 0.4, "ep": 0.2}, target=MUSIC_LUFS - 3.0)


TRACKS = {"dice_loop": track_table, "dice_menu_loop": track_menu}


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
    for nm, x in dice_sfx().items():
        write_wav(os.path.join(out, nm + ".wav"), x, ga.RATE)
        rows.append(report_row(nm, x, ga.RATE, False))
    return rows


def main():
    import time
    t0 = time.time()
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    jobs = ["dice_loop", "dice_menu_loop", "sfx"]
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
