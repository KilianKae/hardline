#!/usr/bin/env python3
"""Synthesizes every sound effect and the music loop as 16-bit mono WAV.

Run from the project root:  python3 tools/gen_audio.py
Pure standard library (no numpy), deterministic seeds.
"""
import math
import os
import random
import struct
import wave

RATE = 22050
ROOT = os.path.join(os.path.dirname(__file__), "..", "assets")
TAU = math.tau


def write(path, samples, rate=RATE):
    peak = max(1e-9, max(abs(s) for s in samples))
    gain = min(1.0, 0.95 / peak)
    frames = bytearray()
    for s in samples:
        v = int(max(-1.0, min(1.0, s * gain)) * 32767)
        frames += struct.pack("<h", v)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(bytes(frames))


def n(seconds):
    return int(seconds * RATE)


def env(i, total, attack=0.002, decay_pow=1.0):
    t = i / RATE
    a = min(1.0, t / attack) if attack > 0 else 1.0
    d = max(0.0, 1.0 - i / total) ** decay_pow
    return a * d


class LowPass:
    """One-pole low pass; cutoff in Hz, may change per sample."""

    def __init__(self):
        self.y = 0.0

    def __call__(self, x, cutoff):
        k = 1.0 - math.exp(-TAU * cutoff / RATE)
        self.y += (x - self.y) * k
        return self.y


class HighPass:
    def __init__(self):
        self.lp = LowPass()

    def __call__(self, x, cutoff):
        return x - self.lp(x, cutoff)


def noise_burst(seconds, cut_start, cut_end, decay_pow=2.0, seed=1, attack=0.001):
    rng = random.Random(seed)
    lp = LowPass()
    total = n(seconds)
    out = []
    for i in range(total):
        f = i / total
        cutoff = cut_start + (cut_end - cut_start) * f
        out.append(lp(rng.uniform(-1, 1), cutoff) * env(i, total, attack, decay_pow))
    return out


def tone(seconds, f_start, f_end, decay_pow=1.5, shape="sine", attack=0.002):
    total = n(seconds)
    out = []
    phase = 0.0
    for i in range(total):
        f = f_start + (f_end - f_start) * (i / total)
        phase += f / RATE
        p = phase % 1.0
        if shape == "sine":
            v = math.sin(TAU * p)
        elif shape == "square":
            v = 1.0 if p < 0.5 else -1.0
        elif shape == "saw":
            v = 2.0 * p - 1.0
        else:  # triangle
            v = 4.0 * abs(p - 0.5) - 1.0
        out.append(v * env(i, total, attack, decay_pow))
    return out


def mix(*tracks, gains=None):
    length = max(len(t) for t in tracks)
    gains = gains or [1.0] * len(tracks)
    out = [0.0] * length
    for t, g in zip(tracks, gains):
        for i, v in enumerate(t):
            out[i] += v * g
    return out


def delay(samples, offset_s):
    return [0.0] * n(offset_s) + samples


def saturate(samples, drive=2.0):
    return [math.tanh(s * drive) for s in samples]


# --- Sound effects ---------------------------------------------------------

def gunshot(seconds, crack_cut, body_hz, tail_pow, seed, body_gain=0.8, drive=2.5):
    crack = noise_burst(seconds, crack_cut, crack_cut * 0.15, tail_pow, seed)
    thump = tone(seconds * 0.6, body_hz, body_hz * 0.45, 3.0)
    click = noise_burst(0.012, 9000, 6000, 1.0, seed + 1)
    return saturate(mix(crack, thump, click, gains=[1.0, body_gain, 0.6]), drive)


def sfx():
    out = os.path.join(ROOT, "sfx")
    os.makedirs(out, exist_ok=True)
    s = {}
    s["shot_pistol"] = gunshot(0.28, 6500, 150, 3.0, 10)
    s["shot_smg"] = gunshot(0.14, 7500, 190, 3.5, 11, 0.6)
    s["shot_shotgun"] = gunshot(0.55, 4200, 90, 2.2, 12, 1.2, 3.0)
    s["shot_rifle"] = mix(gunshot(0.7, 8000, 110, 2.4, 13, 1.0, 3.2),
                          delay(noise_burst(0.5, 1800, 400, 2.0, 14), 0.06), gains=[1.0, 0.35])
    s["empty"] = mix(noise_burst(0.03, 8000, 5000, 2.0, 15), tone(0.03, 2400, 2000, 2.0), gains=[0.6, 0.3])
    s["hit_flesh"] = saturate(mix(noise_burst(0.16, 1400, 300, 2.0, 16), tone(0.12, 160, 70, 2.0), gains=[1.0, 0.9]), 2.0)
    s["hitmarker"] = mix(tone(0.05, 2100, 2100, 2.5), tone(0.05, 3150, 3150, 3.0), gains=[0.7, 0.3])
    s["kill_confirm"] = mix(tone(0.12, 1320, 1320, 1.5), delay(tone(0.22, 1760, 1760, 1.6), 0.07), gains=[0.6, 0.6])
    s["hit_wall"] = mix(noise_burst(0.07, 7000, 2500, 2.0, 17), tone(0.04, 900, 600, 2.0), gains=[0.8, 0.3])
    rumble = noise_burst(1.6, 900, 60, 1.6, 18, attack=0.004)
    boom = tone(0.9, 70, 32, 2.0)
    crackle = noise_burst(0.25, 9000, 2000, 2.5, 19)
    s["explosion"] = saturate(mix(rumble, boom, crackle, gains=[1.0, 1.1, 0.5]), 2.2)
    bursts = [delay(noise_burst(0.09, 3500, 900, 2.0, 20 + k), k * 0.045) for k in range(5)]
    s["crate_break"] = saturate(mix(*bursts, tone(0.2, 220, 110, 2.0), gains=[0.6] * 5 + [0.5]), 1.6)
    s["grenade_bounce"] = mix(tone(0.09, 1900, 1700, 3.0, "triangle"), noise_burst(0.02, 6000, 3000, 2.0, 30), gains=[0.6, 0.4])
    s["throw"] = noise_burst(0.28, 600, 3200, 1.2, 31, attack=0.05)
    s["dash"] = mix(noise_burst(0.32, 900, 4200, 1.3, 32, attack=0.03), tone(0.25, 320, 160, 1.5), gains=[1.0, 0.25])
    s["pickup"] = mix(*(delay(tone(0.14, f, f, 1.8, "triangle"), k * 0.055) for k, f in enumerate((660, 880, 1320))))
    s["pickup_weapon"] = mix(noise_burst(0.06, 7000, 3000, 2.0, 33), tone(0.08, 300, 240, 2.0),
                             delay(tone(0.25, 880, 880, 1.5, "square"), 0.05), gains=[0.7, 0.5, 0.18])
    s["step"] = noise_burst(0.07, 500, 150, 2.5, 34)
    # Reload: magazine out (click + slide), then a softer seat later.
    s["reload"] = mix(noise_burst(0.04, 6000, 3000, 2.0, 37), tone(0.05, 900, 700, 2.0, "triangle"),
                      delay(noise_burst(0.12, 2500, 900, 1.5, 38), 0.06), gains=[0.7, 0.4, 0.35])
    # Reload done: magazine seated + bolt/slide rack.
    s["reload_done"] = mix(noise_burst(0.035, 7000, 4000, 2.0, 39), tone(0.04, 1400, 1100, 2.0, "triangle"),
                           delay(noise_burst(0.05, 8000, 5000, 2.0, 43), 0.09), delay(tone(0.05, 1900, 1600, 2.0), 0.09),
                           gains=[0.8, 0.4, 0.9, 0.35])
    s["death"] = mix(tone(0.7, 420, 90, 1.2, "saw"), noise_burst(0.5, 1200, 200, 2.0, 35), gains=[0.35, 0.6])
    s["respawn"] = mix(*(delay(tone(0.35, f, f * 1.01, 1.4, "sine"), k * 0.06) for k, f in enumerate((392, 523, 659, 784))))
    s["ui_click"] = mix(tone(0.04, 1500, 1100, 2.0, "triangle"), noise_burst(0.01, 8000, 6000, 1.0, 36), gains=[0.6, 0.3])
    s["ui_hover"] = tone(0.03, 1000, 1000, 2.0, "triangle")
    s["match_start"] = mix(tone(1.1, 220, 220, 0.6, "saw"), tone(1.1, 330, 330, 0.6, "saw"), tone(1.1, 440, 440, 0.6, "square"),
                           gains=[0.4, 0.3, 0.12])
    s["match_end"] = mix(*(delay(tone(1.2, f, f, 1.0, "triangle"), k * 0.12) for k, f in enumerate((523, 659, 784, 1047))))
    s["denied"] = mix(tone(0.15, 220, 200, 1.0, "square"), delay(tone(0.15, 180, 160, 1.0, "square"), 0.1), gains=[0.3, 0.3])
    for name, samples in s.items():
        write(os.path.join(out, name + ".wav"), samples)
    print(len(s), "sound effects written")


# --- Game feel (juice) sounds ----------------------------------------------
# Feedback for scripts/game/juice.gd, the HUD callouts and the grenade fuse.

def juice_sfx():
    out = os.path.join(ROOT, "sfx")
    os.makedirs(out, exist_ok=True)
    s = {}
    # Non-diegetic hit pip (the game raises its pitch a semitone per hit).
    s["hit_pip"] = mix(tone(0.05, 1568, 1568, 2.4, "triangle"), tone(0.035, 3136, 3136, 3.0), gains=[0.8, 0.25])
    # Brass casing landing: short inharmonic metal partials.
    s["casing_tink"] = mix(tone(0.11, 4180, 4120, 3.2), tone(0.08, 6270, 6200, 3.6), tone(0.05, 9100, 9000, 4.0),
                           noise_burst(0.008, 9000, 7000, 1.0, 60), gains=[0.5, 0.3, 0.15, 0.25])
    # Heartbeat: lub-dub of low thumps.
    def thump(seed, f0, gain):
        return [v * gain for v in mix(tone(0.16, f0, f0 * 0.6, 2.2), noise_burst(0.07, 300, 80, 2.0, seed), gains=[1.0, 0.4])]
    s["heartbeat"] = saturate(mix(thump(61, 72, 1.0), delay(thump(62, 64, 0.75), 0.17)), 1.6)
    # Callout stingers: a bright stab for big callouts, a blip pair for small.
    stab = mix(*(tone(0.6, f, f * 1.003, 1.6, "saw") for f in (392.0, 493.9, 587.3, 784.0)), gains=[0.3, 0.25, 0.25, 0.2])
    sweep = noise_burst(0.18, 1500, 9000, 0.6, 63, attack=0.12)
    s["stinger_big"] = saturate(mix(sweep, delay(stab, 0.12), delay(tone(0.5, 98, 92, 1.8), 0.12), gains=[0.35, 1.0, 0.6]), 1.8)
    s["stinger_small"] = mix(tone(0.12, 880, 880, 1.6, "square"), delay(tone(0.2, 1318.5, 1318.5, 1.8, "square"), 0.07),
                             gains=[0.22, 0.22])
    # Spawn-in: a rising whoosh into a soft shimmer.
    s["spawn_whoosh"] = mix(noise_burst(0.32, 400, 5000, 0.5, 64, attack=0.22), tone(0.4, 260, 820, 1.2, "triangle"),
                            delay(tone(0.3, 1568, 1580, 2.0), 0.2), gains=[0.6, 0.3, 0.2])
    # Grenade fuse beep.
    s["grenade_beep"] = mix(tone(0.05, 1760, 1760, 1.2, "square"), tone(0.05, 3520, 3520, 2.0), gains=[0.25, 0.15])
    # Kill burst pop (the confetti), layered under kill_confirm.
    s["kill_pop"] = saturate(mix(noise_burst(0.12, 6000, 900, 2.2, 65), tone(0.14, 240, 90, 2.5)), 2.0)
    # Match-end slow motion: a deep hit with a falling tail.
    s["slowmo"] = saturate(mix(tone(1.4, 110, 38, 1.4), noise_burst(1.2, 1200, 80, 1.8, 66, attack=0.003),
                               tone(1.0, 660, 220, 1.6, "triangle"), gains=[1.0, 0.6, 0.15]), 1.8)
    for name, samples in s.items():
        write(os.path.join(out, name + ".wav"), samples)
    print(len(s), "game feel sounds written")


# --- Music -----------------------------------------------------------------

def music():
    out = os.path.join(ROOT, "music")
    os.makedirs(out, exist_ok=True)
    bpm = 124
    beat = 60.0 / bpm
    bars = 16
    total = n(bars * 4 * beat)
    buf = [0.0] * total
    rng = random.Random(99)

    def add(start_s, samples, gain):
        o = n(start_s)
        for i, v in enumerate(samples):
            j = o + i
            if j >= total:
                j -= total  # wrap into the loop start so the seam is seamless
            buf[j] += v * gain

    kick = [math.sin(TAU * (50 * i / RATE + 90 * (1 - math.exp(-i / RATE * 30)) / 30)) * math.exp(-i / RATE * 9)
            for i in range(n(0.35))]
    snare = mix(noise_burst(0.22, 5000, 1500, 2.2, 40), tone(0.12, 200, 160, 2.0), gains=[0.8, 0.4])
    hat = [v for v in noise_burst(0.05, 12000, 9000, 3.0, 41)]
    hp = HighPass()
    hat = [hp(v, 5000) for v in hat]
    open_hat = [hp(v, 5000) for v in noise_burst(0.18, 12000, 9000, 1.8, 42)]

    # A minor: Am - F - C - G, two bars each, repeated.
    roots = [55.0, 43.65, 65.41, 49.0]
    chords = [(220.0, 261.63, 329.63), (174.61, 220.0, 261.63), (196.0, 261.63, 329.63), (196.0, 246.94, 293.66)]
    bass_pattern = [0, 0, 12, 0, 0, 7, 0, 10]  # semitone offsets per eighth

    for bar in range(bars):
        section = bar // 4  # 0 intro-ish, 1-3 full
        chord_i = (bar // 2) % 4
        bar_t = bar * 4 * beat
        for b in range(4):
            t = bar_t + b * beat
            add(t, kick, 0.9)
            if b in (1, 3) and section >= 1:
                add(t, snare, 0.45)
        for e in range(8):
            t = bar_t + e * beat / 2
            add(t, hat if e % 2 == 0 else open_hat if (e == 7 and section >= 2) else hat, 0.12 if e % 2 else 0.08)
            # Bass: filtered saw.
            f = roots[chord_i] * 2 ** (bass_pattern[e] / 12)
            length = n(beat / 2 * 0.92)
            lp = LowPass()
            phase = 0.0
            note = []
            for i in range(length):
                phase += f / RATE
                saw = 2.0 * (phase % 1.0) - 1.0
                cut = 300 + 1800 * math.exp(-i / RATE * 14)
                note.append(lp(saw, cut) * env(i, length, 0.004, 0.6))
            add(t, note, 0.55)
        # Pad chord across the whole bar (soft detuned triangles).
        if bar % 2 == 0:
            length = n(8 * beat)
            pad = [0.0] * length
            for fr in chords[chord_i]:
                for det in (0.997, 1.003):
                    ph = rng.random()
                    ff = fr * det
                    for i in range(0, length):
                        ph += ff / RATE
                        p = ph % 1.0
                        pad[i] += (4.0 * abs(p - 0.5) - 1.0)
            for i in range(length):
                a = min(1.0, i / n(0.8)) * min(1.0, (length - i) / n(0.8))
                pad[i] *= a
            add(bar_t, pad, 0.035)
        # Arp lead from bar 8 on.
        if section >= 2:
            notes = chords[chord_i]
            for e in range(16):
                t = bar_t + e * beat / 4
                f = notes[(e * 2 + e // 4) % 3] * 2
                add(t, tone(beat / 4 * 0.8, f, f, 2.5, "square"), 0.05)
    lp = LowPass()
    buf = [lp(v, 9000) for v in buf]
    buf = saturate(buf, 1.3)
    write(os.path.join(out, "arena_loop.wav"), buf)
    print("music written: %.1f s" % (total / RATE))


if __name__ == "__main__":
    sfx()
    juice_sfx()
    music()
