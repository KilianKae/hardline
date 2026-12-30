#!/usr/bin/env python3
"""Draws Beltline's sprites as SVG into assets/belt/ (64 px to a tile, seen
from above, light from the top left). Team pieces come twice: b_* (blue) and
r_* (red). Belts are not here: assets/shaders/belt_belt.gdshader draws them.

Run from the project root:  python3 tools/gen_belt_sprites.py
"""
import math
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "belt")
TEAMS = {"b": ("#46aaff", "#1c5f9e", "#b9e0ff"), "r": ("#ff5f4d", "#9c2a20", "#ffc9bf")}
DARK, STEEL, LIGHT, EDGE = "#2b323c", "#4b5563", "#77849a", "#14181e"


def svg(name, w, h, body, defs=""):
    with open(os.path.join(OUT, name + ".svg"), "w") as f:
        f.write('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">'
                '<defs><linearGradient id="m" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#5d6878"/>'
                '<stop offset="1" stop-color="#363e4a"/></linearGradient>'
                '<linearGradient id="d" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3a434f"/>'
                '<stop offset="1" stop-color="#20262e"/></linearGradient>'
                '<radialGradient id="g"><stop offset="0" stop-color="#fff6c8"/><stop offset=".45" stop-color="#ffb13d"/>'
                '<stop offset="1" stop-color="#d1431a"/></radialGradient>%s</defs>%s</svg>' % (w, h, w, h, defs, body))


def rect(x, y, w, h, r, fill, stroke=EDGE, sw=2.5, extra=""):
    return '<rect x="%g" y="%g" width="%g" height="%g" rx="%g" fill="%s" stroke="%s" stroke-width="%g" %s/>' % (x, y, w, h, r, fill, stroke, sw, extra)


def circ(x, y, r, fill, stroke=EDGE, sw=2.5, extra=""):
    return '<circle cx="%g" cy="%g" r="%g" fill="%s" stroke="%s" stroke-width="%g" %s/>' % (x, y, r, fill, stroke, sw, extra)


def path(d, fill="none", stroke=EDGE, sw=2.5, extra=""):
    return '<path d="%s" fill="%s" stroke="%s" stroke-width="%g" stroke-linejoin="round" %s %s/>' % (d, fill, stroke, sw, "" if "linecap" in extra else 'stroke-linecap="round"', extra)


def poly(cx, cy, r, n, rot=0.0):
    return "M" + "L".join("%.1f %.1f" % (cx + r * math.cos(rot + k * math.tau / n), cy + r * math.sin(rot + k * math.tau / n)) for k in range(n)) + "Z"


def gear(cx, cy, r, n, depth):
    pts = []
    for k in range(n * 4):
        rr = r if k % 4 in (0, 1) else r - depth
        a = (k + 0.5) * math.tau / (n * 4)
        pts.append("%.1f %.1f" % (cx + rr * math.cos(a), cy + rr * math.sin(a)))
    return "M" + "L".join(pts) + "Z"


def plate(s, c, inset=4, r=12):
    """A machine's body: steel slab, lit top edge, team trim, bolts."""
    col, dark, light = c
    o = rect(inset, inset, s - 2 * inset, s - 2 * inset, r, "url(#m)", EDGE, 3)
    o += rect(inset + 5, inset + 5, s - 2 * inset - 10, s - 2 * inset - 10, r - 4, "none", col, 3.5)
    o += path("M%g %gH%g" % (inset + r, inset + 2.6, s - inset - r), stroke="#9aa8bb", sw=1.6, extra='opacity=".7"')
    for x in (inset + 12, s - inset - 12):
        for y in (inset + 12, s - inset - 12):
            o += circ(x, y, 2.6, "#8b98ab", EDGE, 1)
    return o


def team_pieces(t, c):
    col, dark, light = c
    # Core, 3 x 3.
    o = path("M34 6H158L186 34V158L158 186H34L6 158V34Z", "url(#m)", EDGE, 4)
    o += path("M38 15H154L177 38V154L154 177H38L15 154V38Z", "none", col, 5)
    for a in range(4):
        o += '<g transform="rotate(%d 96 96)"><path d="M78 20H114L108 40H84Z" fill="%s" stroke="%s" stroke-width="2.5"/>' % (a * 90, DARK, EDGE)
        o += '<path d="M85 25H107M87 31H105" stroke="%s" stroke-width="2.4"/></g>' % LIGHT
    o += circ(96, 96, 52, "url(#d)", EDGE, 4) + circ(96, 96, 44, "none", col, 3) + path(poly(96, 96, 33, 6, math.pi / 6), dark, EDGE, 3)
    o += path(poly(96, 96, 24, 6, math.pi / 6), col, light, 2.5) + circ(96, 96, 10, "#ffffff", "none", 0, 'opacity=".85"')
    svg(t + "_core", 192, 192, o)
    # Miner, 2 x 2: a frame round a hole; the drill turns in it.
    o = plate(128, c) + circ(64, 64, 41, "#171b21", EDGE, 3) + circ(64, 64, 41, "none", "#ffd23f", 3, 'stroke-dasharray="10 11.4"')
    svg(t + "_miner", 128, 128, o)
    # Smelter: a furnace mouth and two stacks.
    o = plate(128, c) + rect(30, 42, 68, 54, 12, "url(#d)", EDGE, 3) + rect(40, 52, 48, 34, 8, "url(#g)", EDGE, 2.5)
    o += path("M48 52V86M56 52V86M64 52V86M72 52V86M80 52V86", stroke="#2a1a14", sw=3, extra='opacity=".75"')
    for x in (42, 86):
        o += circ(x, 28, 10, STEEL, EDGE, 2.5) + circ(x, 28, 5.5, "#0d0f12", EDGE, 1.5)
    svg(t + "_smelter", 128, 128, o)
    # Press: a stamp over shells.
    o = plate(128, c) + rect(26, 34, 76, 60, 8, "url(#d)", EDGE, 3)
    for x in (40, 58, 76):
        o += path("M%g 84V62Q%g 48 %g 62V84Z" % (x, x + 6, x + 12), "#ffe14d", "#6b5410", 2) + path("M%g 78H%g" % (x, x + 12), stroke="#a87b1c", sw=2.4)
    o += rect(30, 26, 68, 14, 4, LIGHT, EDGE, 2.5) + path("M36 33H92", stroke="#ffd23f", sw=4, extra='stroke-dasharray="8 7"')
    svg(t + "_press", 128, 128, o)
    # Bot factory, 3 x 3: a bay with a lift, gantry rails, a big gear.
    o = plate(192, c, 5, 18) + rect(34, 34, 124, 124, 14, "url(#d)", EDGE, 3.5)
    o += path(gear(96, 96, 50, 12, 8), "#3b4450", EDGE, 3) + circ(96, 96, 36, "#1a1f26", col, 4)
    o += path("M42 52H150M42 140H150", stroke="#ffd23f", sw=5, extra='stroke-dasharray="12 9"')
    for x, y in ((24, 96), (168, 96), (96, 24), (96, 168)):
        o += circ(x, y, 6, dark, EDGE, 2)
    svg(t + "_factory", 192, 192, o)
    # Gun tower: base and gun (points right).
    o = path(poly(32, 32, 29, 8, math.pi / 8), "url(#m)", EDGE, 3) + path(poly(32, 32, 22.5, 8, math.pi / 8), "none", col, 3) + circ(32, 32, 15, "#1b2027", EDGE, 2)
    svg(t + "_turret", 64, 64, o)
    o = rect(38, 21.5, 36, 7, 2.5, LIGHT, EDGE, 2) + rect(38, 35.5, 36, 7, 2.5, LIGHT, EDGE, 2) + rect(68, 20, 8, 10, 2, "#333b46", EDGE, 1.6) + rect(68, 34, 8, 10, 2, "#333b46", EDGE, 1.6)
    o += path("M20 18H38L46 25V39L38 46H20Q14 32 20 18Z", col, EDGE, 2.8) + path("M23 23H36L41 28", stroke=light, sw=2.4, extra='opacity=".8"') + circ(30, 33, 5, dark, EDGE, 1.8)
    svg(t + "_gun", 80, 64, o)
    # Arc tower, 2 x 2: a coil.
    o = plate(128, c) + circ(64, 64, 40, "url(#d)", EDGE, 3)
    for r, cc in ((33, "#b3662d"), (26, "#e08a45"), (19, "#b3662d")):
        o += circ(64, 64, r, "none", EDGE, 7) + circ(64, 64, r, "none", cc, 4.2)
    o += circ(64, 64, 11, "#dff6ff", col, 3.5)
    svg(t + "_tesla", 128, 128, o)
    # Wall.
    o = rect(2, 2, 60, 60, 7, "#5b6675", EDGE, 3) + rect(9, 9, 46, 46, 5, "#718096", "#8fa0b6", 2) + path("M9 32H55M32 9V55", stroke="#4a5462", sw=3) + rect(25, 25, 14, 14, 3, col, EDGE, 2)
    svg(t + "_wall", 64, 64, o)
    # Magnet.
    o = path(poly(32, 32, 29, 6), "url(#m)", EDGE, 3) + circ(32, 32, 20, "#1b2027", EDGE, 2)
    o += path("M20 42V30A12 12 0 0 1 44 30V42", stroke=EDGE, sw=12, extra='stroke-linecap="butt"') + path("M20 42V30A12 12 0 0 1 44 30V42", stroke=col, sw=8, extra='stroke-linecap="butt"')
    o += rect(15.5, 38, 9, 7, 0, "#eef3f8", EDGE, 1.5) + rect(39.5, 38, 9, 7, 0, "#eef3f8", EDGE, 1.5)
    svg(t + "_magnet", 64, 64, o)
    # Bots (look right). Runner: a dart on two wheels.
    o = rect(12, 6, 16, 8, 3, DARK, EDGE, 2) + rect(12, 34, 16, 8, 3, DARK, EDGE, 2)
    o += path("M6 14Q4 24 6 34L26 38L44 24L26 10Z", col, EDGE, 2.8) + path("M10 17L25 14L35 21", stroke=light, sw=2.4, extra='opacity=".85"') + circ(25, 24, 5.5, "#fff3b0", EDGE, 2)
    svg(t + "_runner", 48, 48, o)
    # Gunner: a box on tracks with a long gun.
    o = rect(6, 5, 40, 11, 5, DARK, EDGE, 2.2) + rect(6, 40, 40, 11, 5, DARK, EDGE, 2.2)
    o += path("M12 7V14M20 7V14M28 7V14M36 7V14M12 42V49M20 42V49M28 42V49M36 42V49", stroke="#66758a", sw=2.4)
    o += rect(10, 13, 34, 30, 7, col, EDGE, 2.8) + path("M15 18H36", stroke=light, sw=2.4, extra='opacity=".8"')
    o += rect(30, 24, 32, 8, 2.5, LIGHT, EDGE, 2.2) + circ(27, 28, 9.5, dark, EDGE, 2.5) + circ(27, 28, 4, "#fff3b0", EDGE, 1.4)
    svg(t + "_gunner", 64, 56, o)
    # Crusher: a slab with a ram.
    o = rect(8, 4, 64, 17, 7, DARK, EDGE, 2.6) + rect(8, 75, 64, 17, 7, DARK, EDGE, 2.6)
    o += path("M" + "M".join("%d 7V18M%d 78V89" % (x, x) for x in range(16, 70, 9)), stroke="#66758a", sw=3)
    o += path("M14 18H62L74 30V66L62 78H14Q6 48 14 18Z", col, EDGE, 3.4) + path("M18 25H58L66 33", stroke=light, sw=3, extra='opacity=".8"')
    o += path("M74 22L92 30V66L74 74Z", "#8d9bb0", EDGE, 3) + path("M80 28V68M86 31V65", stroke="#ffd23f", sw=3.2, extra='stroke-dasharray="7 5"')
    o += circ(38, 48, 17, dark, EDGE, 3) + circ(38, 48, 9, "url(#g)", EDGE, 2)
    svg(t + "_crusher", 96, 96, o)
    # The builder drone: four rotors (the view spins them) and an eye.
    o = "".join(path("M32 32L%g %g" % (32 + 19 * dx, 32 + 19 * dy), stroke=EDGE, sw=9) + path("M32 32L%g %g" % (32 + 19 * dx, 32 + 19 * dy), stroke=LIGHT, sw=5) for dx in (-1, 1) for dy in (-1, 1))
    o += "".join(circ(32 + 19 * dx, 32 + 19 * dy, 9.5, DARK, col, 3) for dx in (-1, 1) for dy in (-1, 1))
    o += path(poly(32, 32, 15, 8, math.pi / 8), col, EDGE, 2.8) + circ(36, 32, 6.5, "#10151b", EDGE, 1.5) + circ(37.5, 32, 3.4, "#fff3b0", "none", 0)
    svg(t + "_drone", 64, 64, o)


def shared():
    # What turns in a miner.
    o = path(gear(40, 40, 36, 6, 13), "#8b98ab", EDGE, 3) + circ(40, 40, 15, STEEL, EDGE, 2.5) + path(poly(40, 40, 8, 3), "#ffd23f", EDGE, 2)
    svg("drill", 80, 80, o)
    o = rect(3, 3, 58, 58, 9, "#39424e", EDGE, 3) + path("M32 9L41 20H23ZM32 55L23 44H41ZM9 32L20 23V41ZM55 32L44 41V23Z", "#ffd23f", EDGE, 1.6) + circ(32, 32, 8, STEEL, EDGE, 2)
    svg("splitter", 64, 64, o)
    o = rect(3, 3, 58, 58, 9, "#39424e", EDGE, 3) + path("M32 3V61M3 32H61", stroke="#20262e", sw=22) + path("M32 4V60", stroke="#5b6675", sw=3, extra='stroke-dasharray="6 5"') + path("M4 32H60", stroke="#5b6675", sw=3, extra='stroke-dasharray="6 5"') + rect(24, 24, 16, 16, 3, "#ffd23f", EDGE, 2)
    svg("junction", 64, 64, o)
    # Items, 24 px.
    svg("item_0", 24, 24, path("M4 14L8 5L16 4L21 11L18 20L8 20Z", "#7f95ab", EDGE, 2) + path("M8 8L14 7L17 11", stroke="#c5d6e6", sw=1.8))
    svg("item_1", 24, 24, path("M4 14L8 5L16 4L21 11L18 20L8 20Z", "#c9793f", EDGE, 2) + path("M8 8L14 7L17 11", stroke="#ffc391", sw=1.8))
    svg("item_2", 24, 24, rect(3, 6, 18, 12, 2.5, "#d5e0ea", EDGE, 2) + path("M6 9.5H18", stroke="#ffffff", sw=2))
    svg("item_3", 24, 24, rect(3, 6, 18, 12, 2.5, "#ff9a4f", EDGE, 2) + path("M6 9.5H18", stroke="#ffd9b5", sw=2))
    svg("item_4", 24, 24, path("M4 8H14Q21 12 14 16H4Z", "#ffe14d", EDGE, 2) + path("M8 8V16", stroke="#a87b1c", sw=2.2))
    o = path("M6 30L14 12L26 16L36 7L43 24L36 40L18 42Z", "#5d6878", EDGE, 3) + path("M14 16L24 20L20 31M36 12L31 25L38 34", stroke="#a7b5c8", sw=2.6) + circ(27, 29, 6, "#ffd23f", EDGE, 2.2) + circ(27, 29, 2, EDGE, "none", 0)
    svg("scrap", 48, 48, o)


os.makedirs(OUT, exist_ok=True)
for key, cols in TEAMS.items():
    team_pieces(key, cols)
shared()
print("%d sprites" % len([f for f in os.listdir(OUT) if f.endswith(".svg")]))
