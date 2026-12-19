#!/usr/bin/env python3
"""Generates Slapline's deck as SVG (Godot imports SVG natively) into assets/slap/:
52 faces (card_<n>.svg, n = suit * 13 + rank - 1), the back (card_back.svg) and the
slapping hand (hand.svg, light grey so `modulate` tints it per player).

Run from the project root:  python3 tools/gen_slap_cards.py

An original deck: four suits of our own (SUNS, TIDES, LEAVES, STARS, each its own
colour), ranks drawn with a stroke font defined below (no font files, no <text>),
classic pip layouts, and geometric portraits for the jack (a feathered cap on a
yellow burst, so the slap card reads at a glance), queen (tiara) and king (crown
and beard). Pure standard library, deterministic.
"""
import math
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "slap")
W, H = 200, 280          # design units (viewBox)
SCALE = 1.5              # raster size of the SVG (300 x 420 px)
INK = "#1d1830"
PAPER = "#fbf5e6"
PAPER_EDGE = "#e5dac0"
SUIT_NAMES = ["suns", "tides", "leaves", "stars"]
SUIT_INK = ["#e2512b", "#2577d8", "#1e9a52", "#c98a00"]
SUIT_DARK = ["#9c2e12", "#164c92", "#126536", "#8a5d00"]
SUIT_LIGHT = ["#ffd9c9", "#d3e6ff", "#d0f2dc", "#fff0b8"]

# --- The stroke font: glyphs on a 10 x 14 box (10: 14 wide), y down ------------------
GLYPHS = {
    "A": (10, "M0,14 L5,0 L10,14 M2.2,8.6 L7.8,8.6"),
    "2": (10, "M0.6,3.6 C0.6,-0.9 9.4,-0.9 9.4,3.8 C9.4,7.2 3,9.6 0.2,14 L10,14"),
    "3": (10, "M1,0.8 L9.2,0.8 L4.6,6.1 C8.2,5.9 10,7.9 10,10.2 C10,12.9 7.8,14.2 5,14.2 C2.6,14.2 1,13.1 0.3,11.6"),
    "4": (10, "M7.4,14 L7.4,0 L0,9.6 L10,9.6"),
    "5": (10, "M9.2,0.8 L1.6,0.8 L0.9,6.6 C2.1,5.6 3.5,5.2 5,5.2 C8,5.2 10,7.2 10,9.8 C10,12.6 7.8,14.2 5,14.2 C2.8,14.2 1,13.2 0.2,11.6"),
    "6": (10, "M8.8,1.6 C7.8,0.6 6.6,0.2 5.3,0.2 C2,0.2 0,3.5 0,8.2 C0,12.1 2,14.2 5,14.2 C8,14.2 10,12.2 10,9.6 C10,6.9 8,5.1 5.2,5.1 C2.8,5.1 0.8,6.5 0.2,8.5"),
    "7": (10, "M0,0.8 L10,0.8 L3.8,14"),
    "8": (10, "M5,6.6 C2.4,6.6 0.9,5.2 0.9,3.4 C0.9,1.5 2.6,0.2 5,0.2 C7.4,0.2 9.1,1.5 9.1,3.4 C9.1,5.2 7.6,6.6 5,6.6 "
               "C2,6.6 0,8.2 0,10.4 C0,12.6 2.2,14.2 5,14.2 C7.8,14.2 10,12.6 10,10.4 C10,8.2 8,6.6 5,6.6 Z"),
    "9": (10, "M1.2,12.6 C2.2,13.6 3.4,14.2 4.7,14.2 C8,14.2 10,10.9 10,6.2 C10,2.3 8,0.2 5,0.2 C2,0.2 0,2.2 0,4.8 "
               "C0,7.5 2,9.3 4.8,9.3 C7.2,9.3 9.2,7.9 9.8,5.9"),
    "10": (14, "M0.6,2.8 L3.6,0.4 L3.6,14 M10.4,0.2 C7.9,0.2 6.6,3.3 6.6,7.2 C6.6,11.1 7.9,14.2 10.4,14.2 "
                "C12.8,14.2 14,11.1 14,7.2 C14,3.3 12.8,0.2 10.4,0.2 Z"),
    "J": (10, "M2.6,0.8 L10,0.8 M7.6,0.8 L7.6,10 C7.6,12.8 6,14.2 3.8,14.2 C1.8,14.2 0.5,13 0,11"),
    "Q": (10, "M5,0.2 C2,0.2 0,3.3 0,7.2 C0,11.1 2,14.2 5,14.2 C8,14.2 10,11.1 10,7.2 C10,3.3 8,0.2 5,0.2 Z M6,9.8 L10,14.6"),
    "K": (10, "M1,0 L1,14 M9.6,0 L1,8.6 M3.9,5.6 L10,14"),
}
RANKS = ["", "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]


def glyph(text, x, y, size, color, width=2.3, anchor="left"):
    """A rank in the stroke font; `size` is the glyph height in units."""
    gw, d = GLYPHS[text]
    k = size / 14.0
    if anchor == "center":
        x -= gw * k / 2.0
    return (f'<path d="{d}" transform="translate({x:.2f},{y:.2f}) scale({k:.4f})" fill="none" stroke="{color}" '
            f'stroke-width="{width / k:.3f}" stroke-linecap="round" stroke-linejoin="round"/>')


# --- Suits: shapes about one unit across, centred on the origin -----------------------

def suit_path(s):
    if s == 0:  # a sun: a disc and eight rays
        parts = []
        for i in range(8):
            a = i * math.tau / 8
            c, sn = math.cos(a), math.sin(a)
            px, py = -sn, c
            tip = (c * 0.56, sn * 0.56)
            b1 = (c * 0.3 + px * 0.11, sn * 0.3 + py * 0.11)
            b2 = (c * 0.3 - px * 0.11, sn * 0.3 - py * 0.11)
            parts.append(f"M{b1[0]:.3f},{b1[1]:.3f} L{tip[0]:.3f},{tip[1]:.3f} L{b2[0]:.3f},{b2[1]:.3f} Z")
        parts.append("M0.3,0 A0.3,0.3 0 1 1 -0.3,0 A0.3,0.3 0 1 1 0.3,0 Z")
        return " ".join(parts)
    if s == 1:  # a tide: a drop with a curl
        return ("M0,-0.56 C0.2,-0.3 0.42,-0.08 0.42,0.16 C0.42,0.42 0.23,0.56 0,0.56 C-0.23,0.56 -0.42,0.42 -0.42,0.16 "
                "C-0.42,-0.08 -0.2,-0.3 0,-0.56 Z")
    if s == 2:  # a leaf with its stem
        return ("M0,-0.56 C0.34,-0.36 0.42,0.02 0.3,0.26 C0.2,0.42 0.08,0.46 0.03,0.47 L0.06,0.58 L-0.06,0.58 L-0.03,0.47 "
                "C-0.08,0.46 -0.2,0.42 -0.3,0.26 C-0.42,0.02 -0.34,-0.36 0,-0.56 Z")
    pts = []  # a star, five points
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        r = 0.56 if i % 2 == 0 else 0.24
        pts.append(f"{math.cos(a) * r:.3f},{math.sin(a) * r + 0.04:.3f}")
    return "M" + " L".join(pts) + " Z"


def suit_detail(s):
    """A light inner mark drawn over a filled suit (the drop's curl, the leaf's rib)."""
    if s == 1:
        return "M-0.18,0.18 C-0.18,0.32 -0.06,0.4 0.08,0.4"
    if s == 2:
        return "M0,-0.4 L0,0.4 M0,-0.05 L0.17,-0.2 M0,0.15 L-0.17,0.0"
    return ""


def suit(s, x, y, size, rot=0.0, color=None):
    col = color or SUIT_INK[s]
    out = f'<g transform="translate({x:.2f},{y:.2f}) rotate({rot}) scale({size:.3f})">'
    out += f'<path d="{suit_path(s)}" fill="{col}"/>'
    det = suit_detail(s)
    if det:
        out += f'<path d="{det}" fill="none" stroke="#ffffff" stroke-opacity="0.55" stroke-width="0.06" stroke-linecap="round"/>'
    return out + "</g>"


# --- Card faces -----------------------------------------------------------------------

PIPS = {
    2: [(0.5, 0.0), (0.5, 1.0)],
    3: [(0.5, 0.0), (0.5, 0.5), (0.5, 1.0)],
    4: [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)],
    5: [(0.0, 0.0), (1.0, 0.0), (0.5, 0.5), (0.0, 1.0), (1.0, 1.0)],
    6: [(0.0, 0.0), (1.0, 0.0), (0.0, 0.5), (1.0, 0.5), (0.0, 1.0), (1.0, 1.0)],
    7: [(0.0, 0.0), (1.0, 0.0), (0.5, 0.25), (0.0, 0.5), (1.0, 0.5), (0.0, 1.0), (1.0, 1.0)],
    8: [(0.0, 0.0), (1.0, 0.0), (0.5, 0.25), (0.0, 0.5), (1.0, 0.5), (0.5, 0.75), (0.0, 1.0), (1.0, 1.0)],
    9: [(0.0, 0.0), (1.0, 0.0), (0.0, 1 / 3), (1.0, 1 / 3), (0.5, 0.5), (0.0, 2 / 3), (1.0, 2 / 3), (0.0, 1.0), (1.0, 1.0)],
    10: [(0.0, 0.0), (1.0, 0.0), (0.5, 1 / 6), (0.0, 1 / 3), (1.0, 1 / 3), (0.0, 2 / 3), (1.0, 2 / 3), (0.5, 5 / 6),
         (0.0, 1.0), (1.0, 1.0)],
}


def frame(s, accent=None):
    a = accent or SUIT_INK[s]
    return (f'<rect x="1.5" y="1.5" width="{W - 3}" height="{H - 3}" rx="15" fill="{PAPER}" stroke="{PAPER_EDGE}" stroke-width="3"/>'
            f'<rect x="9" y="9" width="{W - 18}" height="{H - 18}" rx="10" fill="none" stroke="{a}" stroke-opacity="0.35" stroke-width="1.6"/>')


def corners(s, r):
    text = RANKS[r]
    col = SUIT_INK[s] if r != 11 else SUIT_DARK[s]
    one = glyph(text, 14, 14, 42, col, 5.2) + suit(s, 14 + GLYPHS[text][0] * 42 / 14 / 2, 74, 20)
    return one + f'<g transform="rotate(180 {W / 2} {H / 2})">{one}</g>'


def pips(s, r):
    x0, x1, y0, y1 = 72, 128, 60, 220
    out = ""
    size = 34 if r <= 3 else (28 if r <= 8 else 26)
    for px, py in PIPS[r]:
        x = x0 + (x1 - x0) * px
        y = y0 + (y1 - y0) * py
        out += suit(s, x, y, size, 180 if py > 0.55 else 0)
    return out


def ace(s):
    out = f'<circle cx="100" cy="140" r="56" fill="{SUIT_LIGHT[s]}"/>'
    out += f'<circle cx="100" cy="140" r="56" fill="none" stroke="{SUIT_INK[s]}" stroke-width="3"/>'
    for i in range(24):
        a = i * math.tau / 24
        out += (f'<line x1="{100 + math.cos(a) * 61:.1f}" y1="{140 + math.sin(a) * 61:.1f}" x2="{100 + math.cos(a) * 68:.1f}" '
                f'y2="{140 + math.sin(a) * 68:.1f}" stroke="{SUIT_INK[s]}" stroke-width="2.4" stroke-linecap="round"/>')
    return out + suit(s, 100, 140, 86)


def burst(cx, cy, r, color, n=18):
    pts = []
    for i in range(n * 2):
        a = i * math.pi / n
        rr = r if i % 2 == 0 else r * 0.62
        pts.append(f"{cx + math.cos(a) * rr:.1f},{cy + math.sin(a) * rr:.1f}")
    return f'<polygon points="{" ".join(pts)}" fill="{color}"/>'


def portrait(s, r):
    """A face card's panel: a geometric figure in the suit's colours."""
    ink, dark, light = SUIT_INK[s], SUIT_DARK[s], SUIT_LIGHT[s]
    px, py, pw, ph = 40, 44, 120, 192
    out = f'<clipPath id="p"><rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8"/></clipPath>'
    bg = "#ffd23a" if r == 11 else light
    out += f'<rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{bg}"/>'
    out += '<g clip-path="url(#p)">'
    if r == 11:
        out += burst(100, 128, 120, "#ffe98a", 16)
    else:
        for i in range(7):
            out += f'<line x1="{px}" y1="{py + 20 + i * 28}" x2="{px + pw}" y2="{py + 8 + i * 28}" stroke="#ffffff" stroke-opacity="0.45" stroke-width="7"/>'
    skin = "#f3c9a1"
    hair = {11: "#6b3a1d", 12: "#2b1d14", 13: "#d9d4cc"}[r]
    # Robe / tunic: shoulders from the bottom of the panel.
    out += f'<path d="M48,236 C52,184 70,170 100,168 C130,170 148,184 152,236 Z" fill="{ink}"/>'
    out += f'<path d="M78,236 L100,176 L122,236 Z" fill="{dark}"/>'
    if r == 11:  # a zig-zag collar
        zz = " ".join(f"L{70 + i * 7.5:.1f},{176 if i % 2 == 0 else 186}" for i in range(9))
        out += f'<path d="M70,176 {zz} L130,176 L130,170 L70,170 Z" fill="#ffffff"/>'
    elif r == 12:  # a pearl necklace
        for i in range(9):
            a = math.pi * (0.15 + 0.7 * i / 8)
            out += f'<circle cx="{100 - math.cos(a) * 24:.1f}" cy="{170 + math.sin(a) * 14:.1f}" r="3.2" fill="#ffffff"/>'
    else:  # an ermine collar
        out += '<path d="M64,182 C80,170 120,170 136,182 L136,192 C120,182 80,182 64,192 Z" fill="#ffffff"/>'
        for i in range(5):
            out += f'<rect x="{72 + i * 13}" y="181" width="3" height="6" fill="{INK}"/>'
    # Neck and head.
    out += f'<rect x="92" y="140" width="16" height="32" rx="6" fill="{skin}"/>'
    if r == 12:  # long hair behind the head
        out += f'<path d="M66,150 C62,100 76,80 100,80 C124,80 138,100 134,150 C128,166 114,160 112,140 L88,140 C86,160 72,166 66,150 Z" fill="{hair}"/>'
    out += f'<ellipse cx="100" cy="122" rx="25" ry="29" fill="{skin}"/>'
    # Eyes, nose, mouth: a calm, front-facing figure.
    out += f'<circle cx="91" cy="120" r="2.8" fill="{INK}"/><circle cx="109" cy="120" r="2.8" fill="{INK}"/>'
    out += f'<path d="M100,124 L97,133 L101,133" fill="none" stroke="#b07a55" stroke-width="2" stroke-linecap="round"/>'
    out += f'<path d="M93,140 C97,143 103,143 107,140" fill="none" stroke="#a0453a" stroke-width="2.4" stroke-linecap="round"/>'
    out += f'<circle cx="85" cy="133" r="4.5" fill="#f29b8c" fill-opacity="0.5"/><circle cx="115" cy="133" r="4.5" fill="#f29b8c" fill-opacity="0.5"/>'
    if r == 11:  # a slanted cap with a long feather
        out += f'<path d="M72,108 C72,86 88,78 104,80 C120,82 130,92 130,104 L76,114 Z" fill="{ink}"/>'
        out += f'<path d="M70,112 L132,100 L133,106 L71,118 Z" fill="{dark}"/>'
        out += (f'<path d="M118,86 C134,62 156,56 166,52 C156,66 142,80 124,92 Z" fill="#ffffff" stroke="{dark}" stroke-width="1.5"/>')
        out += f'<path d="M84,98 C80,104 78,110 77,116" fill="none" stroke="{hair}" stroke-width="7" stroke-linecap="round"/>'
    elif r == 12:  # a tiara
        out += f'<path d="M76,100 C80,92 92,88 100,88 C108,88 120,92 124,100 Z" fill="{hair}"/>'
        out += f'<path d="M80,96 L86,80 L93,92 L100,72 L107,92 L114,80 L120,96 Z" fill="#ffd23a" stroke="{dark}" stroke-width="1.5" stroke-linejoin="round"/>'
        out += f'<circle cx="100" cy="84" r="3.5" fill="{ink}"/>'
    else:  # a crown and a beard
        out += f'<path d="M100,146 C86,146 77,138 76,126 C82,134 90,136 100,136 C110,136 118,134 124,126 C123,138 114,146 100,146 Z" fill="{hair}"/>'
        out += f'<path d="M91,136 C95,133 105,133 109,136" fill="none" stroke="{hair}" stroke-width="4" stroke-linecap="round"/>'
        out += f'<path d="M74,104 L74,76 L85,90 L93,70 L100,86 L107,70 L115,90 L126,76 L126,104 Z" fill="#ffd23a" stroke="{dark}" stroke-width="1.6" stroke-linejoin="round"/>'
        out += f'<rect x="74" y="98" width="52" height="8" fill="{ink}"/>'
        for x in (84, 100, 116):
            out += f'<circle cx="{x}" cy="102" r="2.6" fill="#ffffff"/>'
    out += suit(s, 138, 66, 26) + suit(s, 62, 214, 26, 180, "#ffffff")
    out += "</g>"
    out += f'<rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="none" stroke="{dark}" stroke-width="3"/>'
    return out


def face(card):
    s, r = card // 13, card % 13 + 1
    body = frame(s, "#c79a00" if r == 11 else None)
    if r == 1:
        body += ace(s)
    elif r >= 11:
        body += portrait(s, r)
    else:
        body += pips(s, r)
    body += corners(s, r)
    return body


def back():
    out = f'<rect x="1.5" y="1.5" width="{W - 3}" height="{H - 3}" rx="15" fill="#2a1747" stroke="#140a26" stroke-width="3"/>'
    out += f'<rect x="12" y="12" width="{W - 24}" height="{H - 24}" rx="9" fill="#3b1f63"/>'
    out += '<clipPath id="b"><rect x="12" y="12" width="176" height="256" rx="9"/></clipPath><g clip-path="url(#b)">'
    for i in range(-14, 16):  # a lattice of thin gold diagonals
        x = i * 16
        out += f'<line x1="{x}" y1="0" x2="{x + 280}" y2="280" stroke="#ff4d6d" stroke-opacity="0.28" stroke-width="2"/>'
        out += f'<line x1="{x + 280}" y1="0" x2="{x}" y2="280" stroke="#ffd23a" stroke-opacity="0.2" stroke-width="2"/>'
    out += "</g>"
    out += f'<rect x="12" y="12" width="{W - 24}" height="{H - 24}" rx="9" fill="none" stroke="#ffd23a" stroke-width="2.5"/>'
    out += f'<rect x="20" y="20" width="{W - 40}" height="{H - 40}" rx="6" fill="none" stroke="#ffd23a" stroke-opacity="0.5" stroke-width="1.2"/>'
    out += '<circle cx="100" cy="140" r="52" fill="#2a1747" stroke="#ffd23a" stroke-width="3"/>'
    out += burst(100, 140, 47, "#ff4d6d", 12)
    out += '<circle cx="100" cy="140" r="33" fill="#2a1747"/>'
    out += f'<g transform="translate(100,143) scale(0.24)">{hand_shapes("#ffd23a", None)}</g>'
    for x, y in ((34, 34), (166, 34), (34, 246), (166, 246)):
        out += f'<g transform="translate({x},{y}) rotate(45)"><rect x="-7" y="-7" width="14" height="14" fill="#ffd23a"/></g>'
    return out


def hand_shapes(fill, outline, ow=0.0):
    """An open right palm, fingers up, about 200 x 230 units centred on (0, 0):
    as an outline pass (thick strokes) and a fill pass, so overlaps never show."""
    shapes = [
        '<ellipse cx="4" cy="38" rx="66" ry="70"/>',
        '<rect x="-60" y="-104" width="30" height="120" rx="15" transform="rotate(-8 -45 0)"/>',
        '<rect x="-26" y="-128" width="31" height="140" rx="15.5"/>',
        '<rect x="10" y="-122" width="31" height="136" rx="15.5" transform="rotate(4 25 0)"/>',
        '<rect x="44" y="-92" width="28" height="108" rx="14" transform="rotate(12 58 0)"/>',
        '<rect x="-84" y="-22" width="34" height="96" rx="17" transform="rotate(-38 -67 26)"/>',
    ]
    out = ""
    if outline:
        out += f'<g fill="{outline}" stroke="{outline}" stroke-width="{ow}" stroke-linejoin="round">' + "".join(shapes) + "</g>"
    out += f'<g fill="{fill}">' + "".join(shapes) + "</g>"
    return out


def hand():
    out = '<g transform="translate(110,140)">'
    out += f'<g transform="translate(6,10)" opacity="0.35">{hand_shapes("#000000", "#000000", 12)}</g>'
    out += hand_shapes("#f4f4f4", "#3a3a44", 10)
    # Knuckle creases and a palm line, faint.
    out += ('<path d="M-42,-6 C-20,2 20,2 50,-8 M-30,40 C-10,30 20,34 40,52" fill="none" stroke="#9a9aa6" '
            'stroke-width="5" stroke-linecap="round" stroke-opacity="0.6"/>')
    return out + "</g>"


def write(name, body, w=W, h=H, scale=SCALE):
    path = os.path.join(OUT, name + ".svg")
    with open(path, "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w * scale:.0f}" height="{h * scale:.0f}" '
                f'viewBox="0 0 {w} {h}">{body}</svg>\n')


def main():
    os.makedirs(OUT, exist_ok=True)
    for c in range(52):
        write("card_%d" % c, face(c))
    write("card_back", back())
    write("hand", hand(), 220, 280, 1.0)
    print("wrote 54 SVGs to assets/slap/")


if __name__ == "__main__":
    main()
