#!/usr/bin/env python3
"""Frontline's engraved icons, crests and badge parts, drawn as SVG and rendered to sheets.

  python3 tools/gen_frontline_icons.py      (needs rsvg-convert)
  then import with Godot (--headless --import)

Every icon is a list of parts on a grid where radius r of FrontArt.icon is 50 units and one cell
is 128 units wide. Parts are painted grey, so the sprite can be tinted; between two parts stays a
thin gap, like an engraved line. Each icon has two cells: "cut" (glyph with a black outline and a
soft shadow, for dark or busy ground; black stays black under any tint) and "ink" (glyph only, for
parchment). Each icon has two designs: "fine" with bevelled edges, and "bold", fatter and with
less detail, for icons of a few pixels. Each design is rendered at several sizes, so the game
always finds one close to what it needs and nothing has to be shrunk far.
The order of the cells is FrontArt.ICONS plus FrontArt.PARTS, read from the script."""
import math
import os
import re
import subprocess
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets/frontline/icons")
SIZES = {"fine": [32, 48, 64, 96, 128, 192], "bold": [16, 20, 24, 32, 48, 64]}
COLS = 12


# --- Parts ------------------------------------------------------------------------------------

class Part:
    """One shape. tone: brightness; w: line width (0 = filled); sep: keeps a gap to the parts
    under it; cut: only removes; tf: SVG transform."""
    def __init__(self, shape, tone=1.0, w=0.0, sep=True, cut=False, tf="", cap="round"):
        self.shape, self.tone, self.w, self.sep, self.cut, self.tf, self.cap = shape, tone, w, sep, cut, tf, cap

    def svg(self, col, grow=0.0):
        s = f'stroke-linejoin="round" stroke-linecap="{self.cap}" '
        if self.w:
            s += f'fill="none" stroke="{col}" stroke-width="{self.w + grow * 2:.2f}"'
        else:
            s += f'fill="{col}" stroke="{col}" stroke-width="{grow * 2:.2f}"' if grow else f'fill="{col}"'
        return f'<g transform="{self.tf}"><{self.shape} {s}/></g>' if self.tf else f'<{self.shape} {s}/>'


def P(d, tone=1.0, **k): return Part(f'path d="{d}"', tone, **k)
def C(x, y, r, tone=1.0, **k): return Part(f'circle cx="{x}" cy="{y}" r="{r}"', tone, **k)
def E(x, y, rx, ry, tone=1.0, **k): return Part(f'ellipse cx="{x}" cy="{y}" rx="{rx}" ry="{ry}"', tone, **k)


def moved(parts, tf):
    for p in parts:
        p.tf = f"{tf} {p.tf}".strip()
    return parts


def polar(a, r): return math.cos(math.radians(a)) * r, math.sin(math.radians(a)) * r


def star(n, r1, r2, start=-90.0):
    """A star as facets: every point has a lit and a shaded half."""
    out = []
    for i in range(n):
        a = start + 360.0 * i / n
        R = r1[i % len(r1)]
        tip = polar(a, R)
        for m in (-1, 1):
            b = polar(a + m * 180.0 / n, r2)
            mid = a + m * 90
            lit = 0.5 + 0.5 * math.cos(math.radians(mid - 225))
            out.append(P(f"M0,0 L{tip[0]:.2f},{tip[1]:.2f} L{b[0]:.2f},{b[1]:.2f}Z", 0.55 + 0.45 * lit, sep=False))
    return out


def star_path(n, r1, r2, start):
    pts = [polar(start + i * 180.0 / n, r1 if i % 2 == 0 else r2) for i in range(n * 2)]
    return "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in pts) + "Z"


# --- Icons: b is True for the bold design -------------------------------------------------------

def heart(b):
    return [P("M0,48 C-18,32 -50,14 -50,-14 C-50,-34 -36,-44 -24,-44 C-12,-44 -4,-36 0,-27 Z", 1.0, sep=False),
            P("M0,48 C18,32 50,14 50,-14 C50,-34 36,-44 24,-44 C12,-44 4,-36 0,-27 Z", 0.74, sep=False)]

def sword(b):
    w = 13 if b else 9.5
    p = [P(f"M0,-67 L-{w},-50 L-{w - 1},20 L0,20Z", 1.0, sep=False), P(f"M0,-67 L{w},-50 L{w - 1},20 L0,20Z", 0.62, sep=False),
            P("M-6,28 L6,28 L6,52 L-6,52Z" if not b else "M-7,28 L7,28 L7,58 L-7,58Z", 0.62),
            P("M-30,14 Q-20,22 0,22 Q20,22 30,14 L32,25 Q18,34 0,34 Q-18,34 -32,25Z" if not b else
              "M-31,14 L31,14 L31,31 L-31,31Z", 0.92)] + ([] if b else [C(0, 58, 8.5, 0.9)])
    return moved(p, "rotate(45)")

def blades(b):
    if b:
        out = []
        for m in (1, -1):
            out += moved([P("M0,-68 L-10.5,-52 L-10.5,24 H10.5 V-52Z", 1.0 if m < 0 else 0.8), P("M-7,30 H7 V60 H-7Z", 0.7),
                          P("M-23,19 H23 V33 H-23Z", 1.0 if m < 0 else 0.85)], f"translate(0,-1) rotate({-45 * m})")
        return out
    # The blades cross well above the guards; the cut keeps the front one clear of the other.
    def one(flip):
        l, r = (0.62, 1.0) if flip else (1.0, 0.62)
        return [P("M0,-60 L-9,-46 V26 H9 V-46Z", w=5, cut=True), P("M0,-60 L-9,-46 V26 H0Z", l, sep=False), P("M0,-60 L9,-46 V26 H0Z", r, sep=False),
                P("M-5,34 H5 V54 H-5Z", 0.66), P("M-21,18 Q0,28 21,18 L23,29 Q0,38 -23,29Z", 0.95), C(0, 60, 8, 0.92)]
    return moved(one(True), "translate(0,-1) rotate(-45)") + moved(one(False), "translate(0,-1) rotate(45)")

def bow(b):
    if b:
        # The string stays faint: as strong as the limbs it would close the shape to a box.
        p = [P("M-13,-49 L-30,0 L-13,49", 0.35, w=3),
             P("M-20,-56 C16,-52 36,-28 36,0 C36,28 16,52 -20,56 C-4,42 18,26 18,0 C18,-26 -4,-42 -20,-56Z", 1.0),
             P("M-54,0 L40,0", 1.0, w=9, cap="butt"), P("M36,-19 L70,0 L36,19Z", 1.0), P("M-66,-13 L-48,-13 L-38,0 L-48,13 L-66,13 L-56,0Z", 1.0, sep=False)]
    else:
        p = [P("M-11,-51 L-34,0 L-11,51", 0.75, w=2.6),
             P("M-14,-56 C10,-50 31,-28 31,-2 L20,-2 C18,-22 6,-36 -10,-43 C-16,-46 -19,-52 -14,-56Z", 1.0),
             P("M-14,56 C10,50 31,28 31,2 L20,2 C18,22 6,36 -10,43 C-16,46 -19,52 -14,56Z", 0.72),
             P("M-46,0 L40,0", 0.9, w=5.5, cap="butt"), P("M36,-13 L62,0 L42,0Z", 1.0, sep=False), P("M36,13 L62,0 L42,0Z", 0.65, sep=False),
             P("M-58,-11 L-42,-11 L-32,-1.5 L-50,-1.5Z", 1.0), P("M-58,11 L-42,11 L-32,1.5 L-50,1.5Z", 0.7)]
    return moved(p, "rotate(-45)")

def any_(b):
    if b:
        return [P("M0,-57 L43,-17 H16 V-5 H-16 V-17 H-43Z", 1.0), P("M0,57 L43,17 H16 V5 H-16 V17 H-43Z", 0.86)]
    return [P("M0,-56 L-40,-18 L-14,-18 L-14,-9 L0,-9Z", 1.0, sep=False), P("M0,-56 L40,-18 L14,-18 L14,-9 L0,-9Z", 0.74, sep=False),
            P("M0,56 L-40,18 L-14,18 L-14,9 L0,9Z", 0.92, sep=False), P("M0,56 L40,18 L14,18 L14,9 L0,9Z", 0.64, sep=False),
            P("M-46,0 L46,0", 0.95, w=8)]

HEATER = "M-42,-42 Q-20,-38 0,-50 Q20,-38 42,-42 C45,-4 34,30 0,51 C-34,30 -45,-4 -42,-42Z"

def shield(b):
    if b:
        return [P("M0,-50 Q-20,-38 -42,-42 C-45,-4 -34,30 0,51Z", 1.0, sep=False), P("M0,-50 Q20,-38 42,-42 C45,-4 34,30 0,51Z", 0.66, sep=False),
                P("M0,-28 V30 M-26,-10 H26", w=9, cut=True)]
    return [P(HEATER, 0.86), P("M-5,-35 Q-18,-29 -31,-30 L-31,-13 L-5,-13Z", 1.0), P("M5,-35 Q18,-29 31,-30 L31,-13 L5,-13Z", 0.8),
            P("M-5,-3 L-30,-3 C-27,14 -18,27 -5,36Z", 0.8), P("M5,-3 L30,-3 C27,14 18,27 5,36Z", 0.6), C(0, -8, 11, 1.0)]

def up(b):
    out = []
    h = 27 if b else 25
    for y, t in ((-50, 1.0), (0, 0.9)):
        out += [P(f"M0,{y} L-46,{y + 32} L-46,{y + 32 + h - 7} L-37,{y + 32 + h - 7} L0,{y + h}Z", t, sep=False),
                P(f"M0,{y} L46,{y + 32} L46,{y + 32 + h - 7} L37,{y + 32 + h - 7} L0,{y + h}Z", t * 0.7, sep=False)]
    return moved(out, "translate(0,-3)")

def eye(b):
    lid = "M-57,1 C-34,-46 34,-46 57,1 C34,48 -34,48 -57,1Z"
    if b:
        return [P(lid, 1.0), C(0, 1, 24, cut=True), C(0, 1, 13.5, 1.0, sep=False)]
    return [P("M-54,-10 C-34,-46 34,-46 54,-10 C30,-34 -30,-34 -54,-10Z", 0.8), P("M-52,4 C-32,-32 32,-32 52,4 C32,38 -32,38 -52,4Z", 1.0),
            C(0, 2, 22, cut=True), C(0, 2, 18.5, 0.78, sep=False), C(0, 2, 8.5, cut=True), C(-6, -5, 5, 1.0, sep=False)]

def lock(b):
    w = 13 if b else 11
    return [P("M-22,2 V-20 A22,22 0 0 1 22,-20 V2", 0.82, w=w, cap="butt"),
            P("M-36,-6 H36 Q41,-6 41,0 V38 Q41,48 31,48 H-31 Q-41,48 -41,38 V0 Q-41,-6 -36,-6Z", 1.0),
            P("M0,8 A8.5,8.5 0 0 1 5.5,23 L9,36 H-9 L-5.5,23 A8.5,8.5 0 0 1 0,8Z", cut=True)]

def weather(b):
    if b:
        # The bolt hangs under a flat cloud: laid over it, both melt into one lump.
        return [P("M-34,4 C-60,4 -60,-28 -37,-30 C-34,-58 4,-62 14,-41 C32,-50 48,-36 44,-24 C60,-19 56,4 38,4Z", 0.72),
                P("M2,-12 L-21,28 L-3,28 L-13,60 L27,16 L9,16 L23,-12Z", 1.0)]
    return [P("M-31,9 C-56,9 -58,-20 -36,-24 C-36,-50 -4,-59 9,-39 C27,-48 45,-34 41,-19 C58,-14 55,9 35,9Z", 0.8),
            P("M7,-18 L-20,20 L-3,20 L-13,54 L25,9 L7,9 L21,-18Z", 1.0), P("M-32,23 L-40,42 M36,23 L28,42", 0.8, w=7.5)]

def sun(b):
    out = []
    for i in range(8):
        a = i * 45
        h = 12.5 if not b else 13
        lit = 0.62 + 0.38 * (0.5 + 0.5 * math.cos(math.radians(a - 135)))
        out.append(P(f"M27,-{h} L{54 if i % 2 == 0 else 48},0 L27,{h}Z", lit, tf=f"rotate({a - 90})"))
    return out + [C(0, 0, 23, 1.0)]

def snow(b):
    out = []
    if b:
        out += [P("M-51,0 H51", 1.0, w=12, sep=False, tf=f"rotate({i * 60 - 90})") for i in range(3)]
        return out + [P("M25,0 L40,-16 M25,0 L40,16", 1.0, w=8.5, sep=False, tf=f"rotate({i * 60 - 90})") for i in range(6)]
    for i in range(6):
        out.append(P("M8,0 H51 M25,0 L40,-15 M25,0 L40,15", 1.0 if i in (5, 0, 4) else 0.84, w=8.5, sep=False, tf=f"rotate({i * 60 - 90})"))
    return out + [P("M0,-15 L13,-7.5 L13,7.5 L0,15 L-13,7.5 L-13,-7.5Z", 1.0)]

SPARK = "M0,-54 C5,-16 16,-5 54,0 C16,5 5,16 0,54 C-5,16 -16,5 -54,0 C-16,-5 -5,-16 0,-54Z"

def spell(b):
    if b:
        return [P("M0,-46 L11,-11 L46,0 L11,11 L0,46 L-11,11 L-46,0 L-11,-11Z", 0.75, tf="rotate(45) scale(0.84)"),
                P("M0,-60 C8,-24 24,-8 60,0 C24,8 8,24 0,60 C-8,24 -24,8 -60,0 C-24,-8 -8,-24 0,-60Z", 1.0)]
    return [P("M0,-46 L7,-10 L46,0 L10,7 L0,46 L-7,10 L-46,0 L-10,-7Z", 0.68, tf="rotate(45) scale(0.86)"),
            P(SPARK, 1.0), P("M0,-54 C5,-16 16,-5 54,0 C16,5 5,16 0,54 L0,0Z", 0.7, sep=False), P("M0,0 L54,0 C16,5 5,16 0,54Z", 0.55, sep=False),
            P("M0,0 L-54,0 C-16,5 -5,16 0,54Z", 0.82, sep=False), C(0, 0, 7, 1.0)]

def paw(b):
    out = [P("M0,-3 C15,-3 21,10 29,18 C40,30 33,47 17,46 C10,45 6,42 0,42 C-6,42 -10,45 -17,46 C-33,47 -40,30 -29,18 C-21,10 -15,-3 0,-3Z", 1.0)]
    for x, y, a, t in ((-41, -8, -24, 1.0), (-16, -31, -8, 1.0), (16, -31, 8, 0.88), (41, -8, 24, 0.8)):
        # The fine toes end in a claw of one piece with them.
        toe = E(0, 0, 11.5, 14.5, t) if b else P("M0,-25 C3,-18 12,-12 12,0 C12,9 7,15 0,15 C-7,15 -12,9 -12,0 C-12,-12 -3,-18 0,-25Z", t)
        toe.tf = f"translate({x},{y}) rotate({a})"
        out.append(toe)
    return moved(out, "translate(0,3)")

def flame(b):
    o = "M8,-55 C8,-34 38,-20 39,12 C40,36 22,51 0,51 C-23,51 -39,35 -38,11 C-37,-6 -26,-14 -25,-34 C-15,-28 -10,-18 -10,-8 C0,-18 8,-32 8,-55Z"
    i = "M1,44 C-14,44 -19,33 -16,22 C-12,11 1,7 1,-9 C14,2 20,13 18,26 C17,38 10,44 1,44Z"
    if b:
        return [P(o, 1.0), P("M1,42 C-12,42 -15,32 -12,23 C-8,13 1,12 2,0 C12,10 16,18 14,28 C13,37 8,42 1,42Z", cut=True)]
    return [P(o, 0.82), P(i, 1.0), P("M22,-14 C30,0 33,10 28,24", w=2.6, cut=True)]

def ankh(b):
    w, k = (15, 8.5) if b else (12.5, 6.5)
    return [P("M0,-4 C-16,-14 -22,-23 -22,-33 A22,17 0 0 1 22,-33 C22,-23 16,-14 0,-4Z", 1.0, w=w, sep=False),
            P(f"M-{k},0 L{k},0 L{k + 6},55 L-{k + 6},55Z", 0.76, sep=False),
            P(f"M-43,-{k + 3} L0,-{k - 1} L43,-{k + 3} L43,{k + 3} L0,{k - 1} L-43,{k + 3}Z", 0.95, tf="translate(0,7)")]

def moon(b):
    c = P("M12,-49 A50,50 0 1 0 48,19 A40,40 0 1 1 12,-49Z", 1.0)
    return [c] if b else [c] + moved(star(5, [13], 5.5), "translate(24,-15)")

def hand(b):
    # A closed fist: four fingers side by side, the thumb laid over them.
    w = 19 if b else 18.5
    out = [P("M-28,18 H30 L25,60 H-23Z", 0.72, sep=not b), P("M-43,-8 H40 V14 C40,32 30,38 18,38 H-18 C-34,38 -43,28 -43,12Z", 0.9, sep=False)]
    for x, y, t in ((-33, -33, 1.0), (-11, -41, 1.0), (11, -39, 0.94), (32, -30, 0.86)):
        out.append(P(f"M{x},{y} V-3", t, w=w))
    if not b:
        out.append(P("M-41,-17 H-25 M-19,-20 H-3 M3,-19 H19 M25,-15 H40", w=2.6, cut=True))
    return moved(out + [P("M37,4 C28,16 10,19 -17,17", 1.0, w=20 if b else 18)], "rotate(-10) translate(1,-1)")

def bomb(b):
    out = [P("M13,-25 L26,-38 L38,-26 L25,-13Z", 0.72), C(-9, 13, 40 if b else 38, 0.95 if b else 0.88)]
    out.append(P("M28,-32 C32,-46 42,-44 45,-36" if b else "M31,-31 C34,-48 46,-46 44,-32", 0.8, w=7 if b else 4.5))
    if b:
        return out + [P("M-30,8 A23,23 0 0 1 -14,-9", w=9, cut=True)]
    return out + moved(star(6, [15, 12], 5), "translate(43,-28)") + [P("M-33,8 A26,26 0 0 1 -14,-13", 1.0, w=7)]

def target(b):
    out = [C(0, 0, 30, 0.95, w=13 if b else 11)]
    for i in range(4):
        out.append(P("M56,-8 L56,8 L18,6 L18,-6Z" if b else "M56,-9 L56,9 L15,3.5 L15,-3.5Z", (0.76, 0.76, 1.0, 1.0)[i], tf=f"rotate({i * 90})"))
    return out + [C(0, 0, 8.5 if b else 7.5, 1.0)]

def skull(b):
    out = [P("M0,-50 C32,-50 45,-28 43,-4 C42,8 34,13 31,20 C29,27 24,30 16,30 L-16,30 C-24,30 -29,27 -31,20 C-34,13 -42,8 -43,-4 C-45,-28 -32,-50 0,-50Z", 1.0)]
    if b:
        return out + [P("M-20,34 H20 V50 H-20Z", 0.85), C(-18, -3, 12.5, cut=True), C(18, -3, 12.5, cut=True), P("M0,12 L6,24 H-6Z", cut=True),
                      P("M0,32 V52", w=6, cut=True)]
    return out + [P("M-23,34 Q0,39 23,34 L20,48 Q0,55 -20,48Z", 0.8),
                  P("M-33,-6 C-30,-17 -12,-16 -8,-5 C-7,6 -14,12 -22,11 C-30,10 -35,4 -33,-6Z", cut=True),
                  P("M33,-6 C30,-17 12,-16 8,-5 C7,6 14,12 22,11 C30,10 35,4 33,-6Z", cut=True),
                  P("M0,8 L7,21 L0,18 L-7,21Z", cut=True), P("M-11,27 V48 M0,27 V50 M11,27 V48", w=2.8, cut=True)]

def cards(b):
    r = "M-25,-39 H25 Q31,-39 31,-33 V33 Q31,39 25,39 H-25 Q-31,39 -31,33 V-33 Q-31,-39 -25,-39Z"
    # Two cards are enough: a third is only a sliver between them.
    return [P(r, 0.66, tf="translate(-18,-5) rotate(-18)"), P(r, 1.0, tf="translate(17,5) rotate(12)"),
            P("M0,-24 L17,0 L0,24 L-17,0Z" if b else "M0,-22 L15,0 L0,22 L-15,0Z", cut=True, tf="translate(17,5) rotate(12)")]

def drum(b):
    out = [P("M-46,0 C-45,14 45,14 46,0 L40,38 C34,56 -34,56 -40,38Z", 0.78),
           P("M-46,28 C-34,42 34,42 46,28" if b else "M-40,17 L-26,42 L-10,21 L4,46 L18,21 L30,40 L40,17", w=6 if b else 4.5, cut=True),
           E(0, -3, 47, 16, 1.0)]
    for m in (-1, 1):
        out.append(P(f"M{48 * m},-52 L{14 * m},-14", 1.0 if m < 0 else 0.88, w=11.5 if b else 8.5))
        if not b:
            out.append(C(14 * m, -14, 8.5, 1.0 if m < 0 else 0.88))
    return out

def bird(b):
    if b:
        wing = "M4,14 C6,-20 24,-46 55,-50 C54,-26 46,-4 24,10 Z"
    else:
        wing = "M4,16 C4,-16 22,-44 55,-52 C53,-44 52,-41 50,-37 C52,-37 49,-26 45,-23 C47,-22 42,-12 37,-10 C38,-7 32,0 27,2 C24,9 14,16 4,16Z"
    out = [P(wing, 1.0, tf="scale(-1,1)"), P(wing, 0.78)]
    if not b:
        cut = "M12,4 C20,-10 32,-24 47,-36 M12,10 C22,0 32,-8 42,-21"
        out += [P(cut, w=2.6, cut=True), P(cut, w=2.6, cut=True, tf="scale(-1,1)")]
        out += [P("M-3,14 C-6,30 -20,38 -26,50 C-12,49 -2,36 0,22Z", 0.9), P("M3,14 C6,30 20,38 26,50 C12,49 2,36 0,22Z", 0.7)]
    out.append(P("M0,-37 C9,-37 10,-28 7,-21 C12,-8 11,8 7,20 C6,32 3,42 0,54 C-3,42 -6,32 -7,20 C-11,8 -12,-8 -7,-19 L-17,-22 C-13,-32 -7,-37 0,-37Z" if not b else
                 "M0,-36 C11,-36 11,-26 8,-18 C15,-4 13,10 9,22 L20,46 L0,36 L-20,46 L-9,22 C-13,10 -15,-4 -8,-16 L-20,-20 C-15,-31 -9,-36 0,-36Z", 1.0))
    return out + ([] if b else [C(-3, -28, 2.6, cut=True)])

def wave(b):
    out = [P("M-54,26 C-38,22 -40,-40 8,-46 C38,-49 54,-28 50,-10 C47,5 30,8 24,-2 C20,-10 26,-17 32,-14 C28,-26 11,-23 7,-6 C3,12 20,25 54,24 L54,31 C36,35 18,27 4,31 C-14,37 -36,37 -54,31Z", 1.0)]
    if b:
        return moved(out + [P("M-52,45 C-36,51 -18,43 0,43 C18,43 34,51 52,44", 0.8, w=10)], "translate(0,-2)")
    return moved(out + [P("M-34,18 C-24,8 -22,-24 6,-34", w=3, cut=True), P("M-54,40 C-36,47 -18,38 0,38 C18,38 34,46 54,39 L54,48 C36,55 18,47 0,47 C-18,47 -36,56 -54,49Z", 0.74)], "translate(0,-2)")

def mirror(b):
    # A looking-glass on a foot. With a handle it looks like a lens.
    if b:
        return [P("M-8,28 H8 V44 H32 V57 H-32 V44 H-8Z", 0.85), E(0, -14, 37, 42, 1.0), E(0, -14, 25, 30, cut=True),
                P("M-11,-9 L10,-32", 1.0, w=10, sep=False)]
    return [P("M-7,28 H7 L9,42 C22,43 32,48 34,57 H-34 C-32,48 -22,43 -9,42Z", 0.85), E(0, -14, 37, 41, 0.92), E(0, -14, 27, 31, cut=True),
            E(0, -14, 23.5, 27.5, 0.5, sep=False), P("M-15,-8 L8,-36 M-3,5 L16,-18", 1.0, w=7, sep=False),
            P("M0,-64 L9,-54 L0,-46 L-9,-54Z", 1.0), P("M-44,-14 a7,7 0 1 0 14,0 a7,7 0 1 0 -14,0Z M30,-14 a7,7 0 1 0 14,0 a7,7 0 1 0 -14,0Z", 0.9)]

def hook(b):
    w = 16.5 if b else 14
    out = [P("M15,-22 V13 C15,45 -29,45 -29,12", 0.92, w=w, cap="butt"),
           P("M-24,-28 C-32,-9 -46,0 -50,20 C-41,17 -36,16 -27,17 C-20,17 -11,20 -4,25 C-5,6 -18,-6 -24,-28Z", 1.0, sep=False)]
    return moved(out + [C(15, -35, 12, 1.0, w=11 if b else 9)], "translate(11,1) scale(1.1)")

def seed(b):
    leaf = "M1,-4 C-2,-34 22,-50 52,-48 C50,-20 30,2 1,-4Z"
    out = [P("M0,14 V-8", 0.85, w=9 if b else 6), P(leaf, 0.86), P(leaf, 1.0, tf="translate(-1,3) scale(-0.86,0.86)"),
           P("M0,51 C-14,46 -27,34 -26,20 L26,20 C27,34 14,46 0,51Z", 0.8), P("M-31,8 Q0,2 31,8 Q33,18 27,20 Q0,25 -27,20 Q-33,18 -31,8Z", 1.0)]
    if b:
        return [out[0], out[1], out[2], P("M0,51 C-18,46 -30,32 -28,12 Q0,4 28,12 C30,32 18,46 0,51Z", 1.0)]
    return out + [P("M8,-9 C18,-18 28,-28 42,-39", w=2.8, cut=True), P("M8,-9 C18,-18 28,-28 42,-39", w=2.8, cut=True, tf="translate(-1,3) scale(-0.86,0.86)")]

def echo(b):
    # Sickles, not even bands: thick in the middle they stay bright when they are small.
    def sickle(x, r, a, thick, tone):
        h, s = r * math.sin(math.radians(a)), r * (1 - math.cos(math.radians(a)))
        inner = (h * h + (s - thick) ** 2) / (2 * (s - thick))
        return P(f"M{x - s:.1f},{-h:.1f} A{r},{r} 0 0 1 {x - s:.1f},{h:.1f} A{inner:.1f},{inner:.1f} 0 0 0 {x - s:.1f},{-h:.1f}Z", tone, w=0)
    if b:
        return [C(-38, 0, 15, 1.0), P("M-12,-29 A38,38 0 0 1 -12,29", 1.0, w=15), P("M14,-48 A62,62 0 0 1 14,48", 0.9, w=16)]
    return [C(-41, 0, 13, 1.0), sickle(-5, 34, 62, 13, 1.0), sickle(25, 52, 58, 16, 0.92), sickle(55, 70, 52, 16, 0.8)]

def merge(b):
    # Two rings linked into one.
    w, r = (17, 24) if b else (14.5, 25.5)
    x, y = 20, 7
    out = [C(-x, -y, r, 1.0, w=w), C(x, y, r, 0.9 if b else 0.78, w=w)]
    a0, a1 = polar(-22, r), polar(48, r)
    return out + [P(f"M{-x + a0[0]:.1f},{-y + a0[1]:.1f} A{r},{r} 0 0 1 {-x + a1[0]:.1f},{-y + a1[1]:.1f}", 1.0, w=w, cap="butt")]

def bell(b):
    body = "M0,-42 C22,-42 27,-24 29,-4 C30,10 34,18 43,25 L-43,25 C-34,18 -30,10 -29,-4 C-27,-24 -22,-42 0,-42Z"
    out = [C(0, 40, 11.5, 0.8), C(0, -46, 7 if not b else 8, 0.85, w=0 if b else 5), P(body, 1.0)]
    if b:
        return out + [P("M-46,24 H46", 1.0, w=11, sep=False)]
    return out + [P("M0,-42 C22,-42 27,-24 29,-4 C30,10 34,18 43,25 L12,25 C16,0 14,-24 0,-42Z", 0.74, sep=False),
                  P("M-47,24 Q0,32 47,24 L47,33 Q0,42 -47,33Z", 0.95), P("M-28,4 Q0,10 28,4", w=3, cut=True)]

def tower(b):
    top = "M-37,-50 H-19 V-38 H-9 V-50 H9 V-38 H19 V-50 H37 V-22 L28,-13 H-28 L-37,-22Z"
    if b:
        return [P("M-27,-20 H27 V32 H35 V50 H-35 V32 H-27Z", 0.86), P(top, 1.0), P("M-10,52 V22 A10,10 0 0 1 10,22 V52Z", cut=True)]
    return [P("M-26,-8 H26 L29,36 H-29Z", 0.9), P("M6,-8 H26 L29,36 H9Z", 0.64, sep=False), P(top, 1.0), P("M9,-50 V-38 H19 V-50 H37 V-22 L28,-13 H9Z", 0.76, sep=False),
            P("M-37,40 H37 V51 H-37Z", 0.9), P("M-9,52 V26 A9,10 0 0 1 9,26 V52Z", cut=True), P("M0,-3 V8", w=6, cut=True)]

def scales(b):
    if b:
        out = [P("M0,-46 V40", 0.95, w=13, cap="butt"), P("M-26,49 H26", 0.95, w=13), P("M-40,-31 H40", 1.0, w=12, sep=False)]
        for m in (-1, 1):
            out += [P(f"M{36 * m},-26 V6", 1.0 if m < 0 else 0.85, w=8, sep=False),
                    P(f"M{36 * m - 23},3 H{36 * m + 23} C{36 * m + 21},29 {36 * m - 21},29 {36 * m - 23},3Z", 1.0 if m < 0 else 0.85)]
        return out
    out = [P("M-5.5,-38 H5.5 L8,40 H-8Z", 0.85), P("M-31,53 Q-28,38 0,37 Q28,38 31,53Z", 0.92)]
    for m in (-1, 1):
        out += [P(f"M{37 * m},-29 L{37 * m - 16},6 M{37 * m},-29 L{37 * m + 16},6", 0.95, w=4.5),
                P(f"M{37 * m - 22},4 H{37 * m + 22} C{37 * m + 19},29 {37 * m - 19},29 {37 * m - 22},4Z", 1.0 if m < 0 else 0.78)]
    return out + [P("M-45,-26 C-30,-42 -14,-30 0,-36 C14,-30 30,-42 45,-26 C30,-26 14,-16 0,-20 C-14,-16 -30,-26 -45,-26Z", 1.0), C(0, -45, 9.5, 1.0)]

def crown(b):
    if b:
        return [P("M-52,-28 L-27,-4 L0,-46 L27,-4 L52,-28 L40,22 H-40Z", 1.0), P("M-40,29 H40 V45 H-40Z", 0.8)]
    out = [P("M-47,-24 C-40,-6 -30,-4 -23,-10 C-14,-16 -6,-26 0,-39 C6,-26 14,-16 23,-10 C30,-4 40,-6 47,-24 L38,23 Q0,31 -38,23Z", 1.0),
           P("M0,-39 C6,-26 14,-16 23,-10 C30,-4 40,-6 47,-24 L38,23 Q19,27 0,27Z", 0.74, sep=False),
           P("M-39,29 Q0,38 39,29 L37,43 Q0,52 -37,43Z", 0.92)]
    out += [C(-48, -28, 7.5, 1.0), C(0, -44, 8.5, 1.0), C(48, -28, 7.5, 0.85)]
    return out + [P("M0,-6 L8,6 L0,18 L-8,6Z", cut=True), C(-23, 9, 4.5, cut=True), C(23, 9, 4.5, cut=True)]

def bloom(b):
    out = []
    for i in range(5):
        lit = 0.68 + 0.32 * (0.5 + 0.5 * math.cos(math.radians(i * 72 - 90 - 225)))
        out.append(P("M0,-8 C-24,-18 -23,-51 -5,-52 L0,-46 L5,-52 C23,-51 24,-18 0,-8Z" if not b else "M0,-6 C-26,-18 -22,-52 0,-52 C22,-52 26,-18 0,-6Z", lit, tf=f"translate(0,3) rotate({i * 72})"))
        if not b:
            out.append(P("M0,-20 V-36", w=2.8, cut=True, tf=f"translate(0,3) rotate({i * 72})"))
    return out + [C(0, 3, 13 if b else 12, 1.0)]

def temple(b):
    if b:
        return [P("M0,-54 L53,-22 V-9 H-53 V-22Z", 1.0), P("M-33,-3 V35 M0,-3 V35 M33,-3 V35", 0.9, w=15, cap="butt"), P("M-53,36 H53 V52 H-53Z", 1.0)]
    out = [P("M0,-54 L54,-23 L51,-10 H-51 L-54,-23Z", 1.0), P("M0,-41 L27,-23 H-27Z", cut=True), C(0, -29, 5, 1.0, sep=False)]
    for x, t in ((-34, 1.0), (0, 0.9), (34, 0.76)):
        out.append(P(f"M{x - 10},-5 H{x + 10} V1 L{x + 7},4 V26 L{x + 10},29 V34 H{x - 10} V29 L{x - 7},26 V4 L{x - 10},1Z", t))
    return out + [P("M-46,38 H46 V44 L54,46 V54 H-54 V46 L-46,44Z", 0.88)]

def hourglass(b):
    w = 11 if b else 9
    glass = "M-26,-38 H26 C26,-16 6,-10 6,0 C6,10 26,16 26,38 H-26 C-26,16 -6,10 -6,0 C-6,-10 -26,-16 -26,-38Z"
    if b:
        return [P(glass, 1.0), P("M-14,-34 H14 L0,-18Z", cut=True), P("M-34,-45 H34 M-34,45 H34", 0.9, w=w + 2)]
    return [P("M-33,-40 V40 M33,-40 V40", 0.75, w=5), P(glass, 1.0), P("M-19,-33 H19 C18,-25 13,-20 8,-15 H-8 C-13,-20 -18,-25 -19,-33Z", cut=True),
            P("M0,12 C8,20 18,24 19,33 H-19 C-18,24 -8,20 0,12Z", 0.6, sep=False), P("M-37,-46 H37 M-37,46 H37", 0.95, w=w)]

def leaf(b):
    d = "M-34,40 C-54,-6 -10,-50 48,-48 C50,8 12,52 -34,40Z"
    if b:
        return [P("M-48,52 L-30,34", 0.9, w=10), P(d, 1.0), P("M-30,36 L20,-20", w=8, cut=True)]
    return [P("M-50,53 L-30,34", 0.85, w=7), P(d, 1.0), P("M-34,40 C-10,12 20,-20 48,-48 C50,8 12,52 -34,40Z", 0.72, sep=False),
            P("M-36,40 L36,-36 M-16,19 L-20,-10 M-16,19 L12,22 M4,-2 L0,-28 M4,-2 L31,0", w=3.2, cut=True)]

DROP = "M0,-54 C10,-30 36,-8 36,17 C36,38 20,51 0,51 C-20,51 -36,38 -36,17 C-36,-8 -10,-30 0,-54Z"

def drop(b):
    return [P(DROP, 0.86 if not b else 1.0), P("M-21,15 C-21,29 -13,37 -2,39", w=9 if b else 6.5, cut=True)] + ([] if b else
            [P("M0,-54 C10,-30 36,-8 36,17 C36,38 20,51 0,51 C22,30 18,-10 0,-54Z", 0.66, sep=False)])

def star5(b):
    if b:
        # Facets turn to grey dust when small: one bright shape with a shaded side.
        d = star_path(5, 59, 28, -90)
        return moved([P(d, 1.0, sep=False), P(" L".join(d.split(" L")[:6]) + "Z", 0.74, sep=False)], "translate(0,4)")
    return moved(star(5, [58], 24), "translate(0,4)")

def arrow(b):
    if b:
        return [P("M-54,-13 H4 V-39 L56,0 L4,39 V13 H-54 L-43,0Z", 1.0)]
    return [P("M-56,-13 H2 V-42 L57,0 H-43Z", 1.0, sep=False), P("M-56,13 H2 V42 L57,0 H-43Z", 0.68, sep=False)]

def flag(b):
    # A swallow-tailed banner on its pole.
    if b:
        return [P("M-37,-50 V56", 0.85, w=13), P("M-26,-49 H54 L36,-21 L54,8 H-26Z", 1.0)]
    return [P("M-40,-46 H-31 V58 H-40Z", 0.85), C(-35.5, -52, 8.5, 1.0),
            P("M-26,-43 C-8,-54 8,-34 24,-41 C36,-46 46,-46 57,-42 L39,-17 L55,11 C42,7 34,8 24,12 C8,18 -8,-1 -26,10Z", 1.0),
            P("M5,-41.5 C12,-39 18,-38.5 24,-41 C36,-46 46,-46 57,-42 L39,-17 L55,11 C42,7 34,8 24,12 C18,14 11,13 5,11Z", 0.74, sep=False)]


# Faction crests.

def suns(b):
    out = []
    for i in range(8):
        a = i * 45 - 90
        lit = 0.62 + 0.38 * (0.5 + 0.5 * math.cos(math.radians(a - 225)))
        # Straight rays and wavy ones in turn, as on old coats of arms.
        ray = "M24,-13 L56,0 L24,13Z" if b else "M24,-11 L55,0 L24,11Z" if i % 2 == 0 or b else "M22,-10 C32,-14 38,2 52,-6 C46,10 34,4 22,11Z"
        out.append(P(ray, lit, tf=f"rotate({a})"))
    out.append(C(0, 0, 24, 1.0))
    if b:
        return out[:-1] + [C(0, 0, 25, 1.0)]
    return out + [P("M-14,-5 Q-9,-10 -4,-5 M4,-5 Q9,-10 14,-5 M-9,9 Q0,17 9,9 M0,-3 L-2,4 H2", w=3, cut=True)]

def tides(b):
    out = [P(DROP, 1.0)]
    if b:
        return out + [P("M-40,14 C-24,0 -14,0 -2,12 C10,24 22,24 40,10", w=10, cut=True)]
    return out + [P("M0,-54 C10,-30 36,-8 36,17 C36,38 20,51 0,51 C20,30 18,-10 0,-54Z", 0.7, sep=False),
                  P("M-38,8 C-28,-6 -10,-10 0,2 C6,12 -6,18 -8,9 M-4,16 C8,24 24,18 38,4", w=5, cut=True),
                  P("M-32,34 C-18,24 -8,30 2,35 C12,40 22,36 32,28", w=4.5, cut=True)]

def leaves(b):
    # An oak leaf, stem down.
    half = "M0,-54 C12,-54 17,-46 14,-38 C27,-42 37,-31 30,-20 C27,-15 23,-14 21,-13 C36,-15 46,-1 37,9 C32,15 24,14 21,13 C28,20 25,33 14,33 C7,33 3,31 0,34Z"
    out = [P("M0,26 C0,40 2,46 7,54", 0.85, w=10 if b else 6.5), P(half, 1.0, sep=False, tf="scale(-1,1)"), P(half, 0.7, sep=False)]
    if b:
        out = [out[0], P(half, 1.0, sep=False, tf="scale(-1,1)"), P(half, 0.82, sep=False), P("M0,-26 V34", w=8, cut=True)]
    else:
        out.append(P("M0,-42 V34 M0,-18 L-13,-29 M0,-18 L13,-29 M0,4 L-20,-6 M0,4 L20,-6 M0,23 L-14,17 M0,23 L14,17", w=3.2, cut=True))
    return moved(out, "rotate(14)")

def stars(b):
    if b:
        # Four long points over four short ones, like the spell mark but with eight clear tips.
        return [P(star_path(4, 44, 19, -45), 0.7), P(star_path(4, 61, 16, -90), 1.0)]
    return star(8, [56, 43], 21) + [C(0, 0, 9, 1.0)]


# --- Rendering ----------------------------------------------------------------------------------

DRAW = {"any": any_, "star": star5, "emblem_suns": suns, "emblem_tides": tides, "emblem_leaves": leaves, "emblem_stars": stars}
FULL = 'x="-64" y="-64" width="128" height="128"'


def grey(t): return "#%02x%02x%02x" % ((round(255 * t),) * 3)


def cell(name, bold, ink, uid):
    if name.startswith("disc"):
        return disc(name, bold)
    parts = (DRAW.get(name) or globals()[name])(bold)
    gap = 3.4 if bold else 1.9
    out = ""
    if not ink:
        solid = [p for p in parts if not p.cut]
        shadow = "".join(p.svg("#000", 5) for p in solid)
        out += f'<g filter="url(#soft)" opacity="{0.55 if bold else 0.6}" transform="translate(1.5,3.5)">{shadow}</g>'
        out += f'<g opacity="{0.9 if bold else 0.94}">' + "".join(p.svg("#000", 6.5 if bold else 4) for p in solid) + '</g>'
    glyph = ""
    for i, p in enumerate(parts):
        if p.cut:
            continue
        over = [q for q in parts[i + 1:] if q.cut or q.sep]
        tone = p.tone if not bold else 0.4 + 0.6 * p.tone
        if ink:
            tone = 0.25 + 0.75 * tone
        s = p.svg(grey(tone))
        if over:
            holes = "".join(q.svg("#000", 0 if q.cut else gap) for q in over)
            out += f'<mask id="m{uid}_{i}" maskUnits="userSpaceOnUse" {FULL}><rect {FULL} fill="#fff"/>{holes}</mask>'
            s = f'<g mask="url(#m{uid}_{i})">{s}</g>'
        glyph += s
    return out + f'<g filter="url(#{"none" if bold else "bevel"})">{glyph}</g>'.replace(' filter="url(#none)"', "")


def disc(name, bold):
    """The badge: a dished plate, a turned metal rim, and the light on both."""
    rim = 9.5 if bold else 7.0
    mid = 50 - rim
    if name == "disc":
        return ('<g filter="url(#soft)" opacity="0.75" transform="translate(1.5,4.5)"><circle r="51"/></g>'
                f'<circle r="51.5" opacity="0.9"/><circle r="{mid}" fill="#fff"/>')
    if name == "disc_rim":
        r = (50 + mid) / 2
        return (f'<circle r="{r}" fill="none" stroke="url(#rim)" stroke-width="{rim}"/>'
                f'<circle r="{mid + 1.6}" fill="none" stroke="url(#rimin)" stroke-width="3.2"/>')
    return (f'<circle r="{mid}" fill="url(#dish)"/><circle r="{mid - 2.2}" fill="none" stroke="#000" stroke-opacity="0.5" stroke-width="4.4"/>'
            f'<path d="M-34,-33 A47.4,47.4 0 0 1 8,-46.7" fill="none" stroke="#fff" stroke-opacity="0.62" stroke-width="2.6" stroke-linecap="round"/>'
            f'<path d="M22,30 A37,37 0 0 1 -12,35" fill="none" stroke="#fff" stroke-opacity="0.16" stroke-width="5" stroke-linecap="round"/>')


DEFS = f'''<defs>
<filter id="soft" filterUnits="userSpaceOnUse" {FULL}><feGaussianBlur stdDeviation="3"/></filter>
<filter id="bevel" filterUnits="userSpaceOnUse" {FULL} color-interpolation-filters="sRGB">
 <feGaussianBlur in="SourceAlpha" stdDeviation="1.7" result="h"/>
 <feDiffuseLighting in="h" surfaceScale="4.6" diffuseConstant="1.2" lighting-color="#fff" result="l"><fePointLight x="-75" y="-95" z="150"/></feDiffuseLighting>
 <feComposite in="SourceGraphic" in2="l" operator="arithmetic" k1="1.08" k2="0" k3="0" k4="0" result="c"/>
 <feComposite in="c" in2="SourceAlpha" operator="in"/>
</filter>
<linearGradient id="rim" x1="0.15" y1="0.1" x2="0.85" y2="0.9"><stop offset="0" stop-color="#fff"/><stop offset="0.45" stop-color="#b4b4b4"/><stop offset="0.72" stop-color="#6e6e6e"/><stop offset="1" stop-color="#c8c8c8"/></linearGradient>
<linearGradient id="rimin" x1="0.15" y1="0.1" x2="0.85" y2="0.9"><stop offset="0" stop-color="#4c4c4c"/><stop offset="0.55" stop-color="#8a8a8a"/><stop offset="1" stop-color="#fff"/></linearGradient>
<radialGradient id="dish" cx="0.62" cy="0.7" r="0.75"><stop offset="0" stop-color="#fff" stop-opacity="0.17"/><stop offset="0.5" stop-color="#fff" stop-opacity="0.05"/><stop offset="0.75" stop-color="#000" stop-opacity="0.1"/><stop offset="1" stop-color="#000" stop-opacity="0.6"/></radialGradient>
</defs>'''


def names():
    src = open(os.path.join(ROOT, "scripts/frontline/front_art.gd")).read()
    out = []
    for const in ("ICONS", "PARTS"):
        block = re.search(r"const %s: Array\[String\] = \[(.*?)\]" % const, src, re.S).group(1)
        out += re.findall(r'"(\w+)"', block)
    return out


def main():
    os.makedirs(OUT, exist_ok=True)
    todo = names()
    rows = math.ceil(len(todo) * 2 / COLS)
    for design, sizes in SIZES.items():
        body = ""
        for i, n in enumerate(todo):
            for ink in (0, 1):
                k = i * 2 + ink
                # The inner svg clips to its own cell, so nothing bleeds into the next one.
                body += (f'<svg x="{k % COLS * 128}" y="{k // COLS * 128}" width="128" height="128" viewBox="-64 -64 128 128">'
                         + cell(n, design == "bold", bool(ink), k) + "</svg>\n")
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{COLS * 128}" height="{rows * 128}" viewBox="0 0 {COLS * 128} {rows * 128}">{DEFS}\n{body}</svg>')
        with tempfile.NamedTemporaryFile("w", suffix=".svg") as f:
            f.write(svg)
            f.flush()
            for s in sizes:
                png = os.path.join(OUT, f"{design}_{s}.png")
                subprocess.run(["rsvg-convert", "-w", str(COLS * s), "-h", str(rows * s), "-o", png, f.name], check=True)
                print(png, os.path.getsize(png))


if __name__ == "__main__":
    main()
