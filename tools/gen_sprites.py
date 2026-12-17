#!/usr/bin/env python3
"""Generates every sprite of the game as SVG (Godot imports SVG natively).

Run from the project root:  python3 tools/gen_sprites.py
All art faces +X (right): Godot's zero rotation.
Player body sprites are drawn in light greys so `modulate` tints them
to each player's colour.
"""
import math
import os
import random

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sprites")


def svg(name, w, h, body, defs=""):
    path = os.path.join(OUT, name + ".svg")
    with open(path, "w") as f:
        f.write(
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">'
            f"<defs>{defs}</defs>{body}</svg>\n"
        )


def radial(id_, stops, cx="50%", cy="50%", r="50%"):
    s = "".join(f'<stop offset="{o}" stop-color="{c}" stop-opacity="{a}"/>' for o, c, a in stops)
    return f'<radialGradient id="{id_}" cx="{cx}" cy="{cy}" r="{r}">{s}</radialGradient>'


def linear(id_, stops, x1=0, y1=0, x2=0, y2=1):
    s = "".join(f'<stop offset="{o}" stop-color="{c}" stop-opacity="{a}"/>' for o, c, a in stops)
    return f'<linearGradient id="{id_}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">{s}</linearGradient>'


def blob(cx, cy, r, points, jitter, rng):
    """Closed smooth-ish polygon path around (cx, cy)."""
    pts = []
    for i in range(points):
        a = i / points * math.tau
        rr = r * (1.0 + rng.uniform(-jitter, jitter))
        pts.append((cx + math.cos(a) * rr, cy + math.sin(a) * rr))
    d = f"M{pts[0][0]:.1f},{pts[0][1]:.1f} "
    for i in range(points):
        p1 = pts[(i + 1) % points]
        p0 = pts[i]
        mx, my = (p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2
        d += f"Q{p0[0]:.1f},{p0[1]:.1f} {mx:.1f},{my:.1f} "
    return d + "Z"


SKIN = "#e7b48c"
SKIN_DARK = "#b9825d"
METAL = "#2c3038"
METAL_HI = "#4b5260"
METAL_LO = "#1a1c22"


def player():
    # Body: shoulders seen from above, tintable greys. 64x64, centre (32,32).
    defs = radial("b", [(0, "#ffffff", 1), (0.75, "#d9d9d9", 1), (1, "#a8a8a8", 1)], cx="45%", cy="40%")
    body = (
        '<ellipse cx="30" cy="32" rx="15" ry="22" fill="url(#b)" stroke="#7a7a7a" stroke-width="2"/>'
        # shoulder pads
        '<ellipse cx="31" cy="14" rx="9" ry="6" fill="#cfcfcf" stroke="#7a7a7a" stroke-width="1.5"/>'
        '<ellipse cx="31" cy="50" rx="9" ry="6" fill="#cfcfcf" stroke="#7a7a7a" stroke-width="1.5"/>'
        # backpack strap / back plate
        '<rect x="15" y="24" width="8" height="16" rx="3" fill="#9c9c9c" stroke="#6e6e6e" stroke-width="1.5"/>'
    )
    svg("player_body", 64, 64, body, defs)
    # Head: dark helmet with visor band, untinted. 32x32.
    defs = radial("h", [(0, "#5a6070", 1), (0.7, "#30343e", 1), (1, "#1d2027", 1)], cx="40%", cy="35%")
    head = (
        '<circle cx="16" cy="16" r="11" fill="url(#h)" stroke="#111317" stroke-width="1.5"/>'
        '<path d="M22,8 A11,11 0 0 1 22,24 L19,22 A8,8 0 0 0 19,10 Z" fill="#7fd8ff" opacity="0.85"/>'
        '<circle cx="12" cy="13" r="3" fill="#ffffff" opacity="0.18"/>'
    )
    svg("player_head", 32, 32, head, defs)
    # Dead body: flat silhouette, tinted too.
    dead = (
        '<ellipse cx="32" cy="32" rx="16" ry="24" fill="#bdbdbd" stroke="#6e6e6e" stroke-width="2"/>'
        '<circle cx="52" cy="32" r="10" fill="#30343e" stroke="#111317" stroke-width="1.5"/>'
        '<ellipse cx="36" cy="8" rx="10" ry="4" fill="#a0a0a0" transform="rotate(-25 36 8)"/>'
        '<ellipse cx="36" cy="56" rx="10" ry="4" fill="#a0a0a0" transform="rotate(25 36 56)"/>'
    )
    svg("player_dead", 72, 64, dead)


def gun(name, w, h, parts, defs=""):
    """Writes the held gun (with hands) and a hand-less pickup item."""
    svg(name, w, h, parts, defs)
    import re
    bare = re.sub(r'<circle [^>]*fill="%s"[^>]*/>' % SKIN, "", parts)
    svg(name.replace("gun_", "item_"), w, h, bare, defs)


def guns():
    hand = lambda x, y, r=5: f'<circle cx="{x}" cy="{y}" r="{r}" fill="{SKIN}" stroke="{SKIN_DARK}" stroke-width="1.5"/>'
    # Origin of every gun sprite is its left edge at mid height; the player
    # places it at the shoulder line.
    gun("gun_pistol", 40, 20,
        f'<rect x="10" y="7" width="26" height="6" rx="2" fill="{METAL}" stroke="{METAL_LO}" stroke-width="1.2"/>'
        f'<rect x="12" y="8" width="18" height="2" fill="{METAL_HI}"/>'
        + hand(12, 10, 5.5))
    gun("gun_smg", 52, 24,
        f'<rect x="8" y="8" width="38" height="8" rx="2" fill="{METAL}" stroke="{METAL_LO}" stroke-width="1.2"/>'
        f'<rect x="46" y="10" width="5" height="4" fill="{METAL_LO}"/>'
        f'<rect x="22" y="15" width="6" height="8" rx="1" fill="{METAL_LO}"/>'
        f'<rect x="10" y="9" width="30" height="2" fill="{METAL_HI}"/>'
        + hand(12, 12, 5.5) + hand(36, 12, 5))
    gun("gun_shotgun", 64, 24,
        f'<rect x="4" y="8" width="20" height="9" rx="3" fill="#6b4a2f" stroke="#3e2a1a" stroke-width="1.2"/>'
        f'<rect x="20" y="9" width="40" height="7" rx="2" fill="{METAL}" stroke="{METAL_LO}" stroke-width="1.2"/>'
        f'<rect x="30" y="15" width="18" height="4" rx="2" fill="#7a5636"/>'
        f'<rect x="22" y="10" width="34" height="2" fill="{METAL_HI}"/>'
        + hand(14, 12, 5.5) + hand(40, 14, 5))
    # The Sniper (weapon id RIFLE): skeleton stock, long thin barrel with a
    # muzzle brake, a big scope (turrets, bells, cyan lens) over the receiver.
    # Same size and anchor as before; the muzzle is at x=75.
    gun("gun_rifle", 76, 24,
        f'<path d="M2,7.6 L20,9 V15 L2,16.4 Z M6,10.6 L15.5,11 V13 L6,13.4 Z" fill-rule="evenodd" '
        f'fill="{METAL_LO}" stroke="#0c0d10" stroke-width="1"/>'
        f'<rect x="17" y="8.6" width="28" height="6.8" rx="1.6" fill="{METAL}" stroke="{METAL_LO}" stroke-width="1"/>'
        f'<rect x="43" y="9.4" width="20" height="5.2" rx="1.4" fill="{METAL}" stroke="{METAL_LO}" stroke-width="1"/>'
        f'<rect x="61" y="10.5" width="7" height="3" fill="{METAL}" stroke="{METAL_LO}" stroke-width="0.8"/>'
        f'<rect x="66.5" y="8.9" width="9" height="6.2" rx="1" fill="{METAL_LO}" stroke="#0c0d10" stroke-width="0.8"/>'
        f'<path d="M69.5,9.6 V14.4 M72.5,9.6 V14.4" stroke="{METAL_HI}" stroke-width="1"/>'
        f'<rect x="44" y="10.2" width="17" height="1.3" fill="{METAL_HI}"/>'
        f'<path d="M24.5,15 L25.5,19" stroke="{METAL_LO}" stroke-width="1.6"/>'
        f'<circle cx="25.6" cy="19.6" r="2" fill="{METAL_HI}" stroke="{METAL_LO}" stroke-width="1"/>'
        # scope: turret cross, tube, ocular and objective bells, lens
        f'<rect x="32.5" y="4.6" width="4.6" height="14.8" rx="1.2" fill="#15171c" stroke="#08090b" stroke-width="0.8"/>'
        f'<rect x="21" y="9" width="29" height="6" rx="2.4" fill="#1d2026" stroke="#08090b" stroke-width="0.9"/>'
        f'<rect x="20" y="8.2" width="5" height="7.6" rx="1.6" fill="#15171c" stroke="#08090b" stroke-width="0.8"/>'
        f'<path d="M45,9 L49,7.2 H53.4 V16.8 H49 L45,15 Z" fill="#15171c" stroke="#08090b" stroke-width="0.9" stroke-linejoin="round"/>'
        f'<rect x="52" y="8" width="2.2" height="8" rx="0.8" fill="#7fd8ff"/>'
        f'<rect x="52.4" y="8.8" width="1" height="3" fill="#ffffff" opacity="0.9"/>'
        f'<rect x="23" y="10" width="24" height="1.2" rx="0.6" fill="#4a5262"/>'
        f'<rect x="33.4" y="5.4" width="2.8" height="1.4" fill="#4a5262"/>'
        + hand(14, 12, 5.5) + hand(60, 13, 5))


# =============================================================================
# HARDLINE 2.0 ART — weapons, projectiles, power-ups, mode markers, hats, map
# themes, menu/results UI. Everything below is called from `hardline_art()`.
# Conventions: world art faces +X; HUD/overlay icons are drawn upright.
# "Tintable" sprites are drawn in whites/light greys over dark bases so
# `modulate` colours the glowing parts and leaves the metal dark: bullet,
# aura, spawn_shield, powerup_pad, teleporter, jump_pad, jump_landing,
# hill_flag (cloth).
# Usage notes:
# - gun_<name>: same anchor as before (left edge, mid height, drawn at x=4 from
#   the player). Muzzle x in the sprite: rifle 75, burst 63, launcher 56,
#   rocket 66 (tube mouth; the warhead tip is at 79).
# - hat_<n>: 44x44, centred like player_head: same position (3, 0) and
#   scale 0.85 as the head (or a child of the head at scale 1), drawn above it.
# - floor_<theme>: 256x256 like `floor` (seamless, aligned to the 64 grid);
#   wall_<theme>, low_wall, pit_edge, jump pads: 64x64.
# - pit_edge: the floor lies beyond the TOP edge, the drop runs toward +y and
#   fades to transparent; draw pits as a dark fill (#050608) and rotate the
#   strip so its top faces the neighbouring floor.
# =============================================================================

INK = "#14161b"          # outline for icons and UI art
GOLD = ("#fff0a0", "#ffd24a", "#e89a1a", "#7a4a00")   # light, mid, dark, outline
RED = "#ff5a4a"           # UiTheme.ACCENT / Player.COLORS[0]
BLUE = "#4aa8ff"          # Player.COLORS[1]
HAZARD = ("#f4c21b", "#1d1d1d")


def hand(x, y, r=5):
    return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{SKIN}" stroke="{SKIN_DARK}" stroke-width="1.5"/>'


def pts_d(pts, close=True):
    d = "M" + " L".join(f"{x:.2f},{y:.2f}" for x, y in pts)
    return d + (" Z" if close else "")


def ring_pts(cx, cy, r, n, rot=-90.0):
    return [(cx + math.cos(math.radians(rot + i * 360.0 / n)) * r,
             cy + math.sin(math.radians(rot + i * 360.0 / n)) * r) for i in range(n)]


def star_d(cx, cy, r1, r2, n=5, rot=-90.0):
    pts = []
    for i in range(n * 2):
        r = r1 if i % 2 == 0 else r2
        a = math.radians(rot + i * 180.0 / n)
        pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
    return pts_d(pts)


def arc_d(cx, cy, r, a0, a1):
    """Open circular arc path from angle a0 to a1 (degrees, clockwise)."""
    x0, y0 = cx + math.cos(math.radians(a0)) * r, cy + math.sin(math.radians(a0)) * r
    x1, y1 = cx + math.cos(math.radians(a1)) * r, cy + math.sin(math.radians(a1)) * r
    large = 1 if (a1 - a0) % 360 > 180 else 0
    return f"M{x0:.2f},{y0:.2f} A{r},{r} 0 {large} 1 {x1:.2f},{y1:.2f}"


def fluff_d(cx, cy, r, n=12, bump=1.25):
    """Scalloped circle (pompoms, puffs): n outward bumps around radius r."""
    pts = [(cx + math.cos(i / n * math.tau) * r, cy + math.sin(i / n * math.tau) * r) for i in range(n)]
    d = f"M{pts[0][0]:.2f},{pts[0][1]:.2f} "
    for i in range(n):
        a = (i + 0.5) / n * math.tau
        qx, qy = cx + math.cos(a) * (r + bump * 2), cy + math.sin(a) * (r + bump * 2)
        p1 = pts[(i + 1) % n]
        d += f"Q{qx:.2f},{qy:.2f} {p1[0]:.2f},{p1[1]:.2f} "
    return d + "Z"


def hazard_stripes(clip_id, clip_d, x0, y0, w, h, step=8.0, colors=HAZARD):
    """Yellow/black diagonal stripes filling `clip_d` (bounding box x0,y0,w,h)."""
    defs = f'<clipPath id="{clip_id}"><path d="{clip_d}" fill-rule="evenodd"/></clipPath>'
    body = f'<g clip-path="url(#{clip_id})"><rect x="{x0}" y="{y0}" width="{w}" height="{h}" fill="{colors[0]}"/>'
    x = x0 - h
    while x < x0 + w:
        body += (f'<path d="M{x:.1f},{y0 + h:.1f} L{x + h:.1f},{y0:.1f} L{x + h + step / 2:.1f},{y0:.1f} '
                 f'L{x + step / 2:.1f},{y0 + h:.1f} Z" fill="{colors[1]}"/>')
        x += step
    return defs, body + "</g>"


# Blocky display font (cap height 100) for the logo, podium and badges:
# (advance width, [outer contour, holes...]) drawn with fill-rule evenodd.
GLYPHS = {
    "H": (80, [[(0, 0), (26, 0), (26, 37), (54, 37), (54, 0), (80, 0), (80, 100), (54, 100), (54, 63), (26, 63), (26, 100), (0, 100)]]),
    "A": (80, [[(0, 100), (0, 28), (28, 0), (52, 0), (80, 28), (80, 100), (54, 100), (54, 76), (26, 76), (26, 100)],
               [(26, 52), (54, 52), (54, 34), (46, 25), (34, 25), (26, 34)]]),
    "R": (80, [[(0, 0), (58, 0), (78, 20), (78, 42), (64, 56), (80, 100), (52, 100), (39, 64), (26, 64), (26, 100), (0, 100)],
               [(26, 24), (48, 24), (52, 28), (52, 36), (48, 40), (26, 40)]]),
    "D": (78, [[(0, 0), (54, 0), (78, 24), (78, 76), (54, 100), (0, 100)],
               [(26, 24), (44, 24), (52, 32), (52, 68), (44, 76), (26, 76)]]),
    "L": (64, [[(0, 0), (26, 0), (26, 74), (64, 74), (64, 100), (0, 100)]]),
    "I": (26, [[(0, 0), (26, 0), (26, 100), (0, 100)]]),
    "N": (80, [[(0, 0), (24, 0), (56, 54), (56, 0), (80, 0), (80, 100), (56, 100), (24, 46), (24, 100), (0, 100)]]),
    "E": (66, [[(0, 0), (66, 0), (66, 24), (26, 24), (26, 38), (58, 38), (58, 62), (26, 62), (26, 76), (66, 76), (66, 100), (0, 100)]]),
    "G": (78, [[(24, 0), (78, 0), (78, 24), (32, 24), (26, 30), (26, 70), (32, 76), (52, 76), (52, 64), (42, 64), (42, 44),
                (78, 44), (78, 100), (24, 100), (0, 76), (0, 24)]]),
    "1": (48, [[(2, 18), (22, 0), (46, 0), (46, 100), (20, 100), (20, 32), (2, 32)]]),
    "2": (70, [[(0, 0), (52, 0), (70, 18), (70, 46), (38, 76), (70, 76), (70, 100), (0, 100), (0, 74), (44, 42), (44, 24), (0, 24)]]),
    "3": (70, [[(0, 0), (56, 0), (70, 14), (70, 40), (60, 50), (70, 60), (70, 86), (56, 100), (0, 100), (0, 76), (44, 76),
                (44, 62), (16, 62), (16, 38), (44, 38), (44, 24), (0, 24)]]),
}


def text_d(text, x, y, h, gap=12):
    """Path data for `text` in the block font, top-left at (x, y), cap height h."""
    k = h / 100.0
    d = ""
    for ch in text:
        if ch == " ":
            x += 40 * k
            continue
        w, contours = GLYPHS[ch]
        for c in contours:
            d += pts_d([(x + px * k, y + py * k) for px, py in c]) + " "
        x += (w + gap) * k
    return d.strip()


def text_width(text, h, gap=12):
    k = h / 100.0
    return sum((40 if ch == " " else GLYPHS[ch][0] + gap) for ch in text) * k - gap * k


def inked(d, fill, ink=INK, width=3.0, extra=""):
    """A path with an outside outline: thick ink stroke below, fill on top."""
    return (f'<path d="{d}" fill="{ink}" stroke="{ink}" stroke-width="{width}" stroke-linejoin="round" fill-rule="evenodd"/>'
            f'<path d="{d}" fill="{fill}" fill-rule="evenodd" {extra}/>')


# --- Weapons ------------------------------------------------------------------

def weapons_hardline():
    # Burst rifle: tan polymer furniture, red-dot sight, curved magazine and
    # three vent slots (one per round of the burst). Muzzle at x=63.
    defs = linear("t", [(0, "#d9bd8a", 1), (1, "#a8874f", 1)])
    gun("gun_burst", 64, 24,
        f'<path d="M3,7.8 L18,9 V15 L3,16.2 Z" fill="url(#t)" stroke="#5e4a2a" stroke-width="1.1" stroke-linejoin="round"/>'
        f'<rect x="3.5" y="9.4" width="3" height="5.2" rx="1" fill="#5e4a2a"/>'
        f'<path d="M25.5,15 H32 L34.5,22.5 L28.5,23.2 Z" fill="#3a3326" stroke="#1d1a14" stroke-width="1" stroke-linejoin="round"/>'
        f'<rect x="16" y="8.2" width="27" height="7.6" rx="1.8" fill="{METAL}" stroke="{METAL_LO}" stroke-width="1.1"/>'
        f'<rect x="41" y="8.6" width="15" height="6.8" rx="2" fill="url(#t)" stroke="#5e4a2a" stroke-width="1.1"/>'
        f'<path d="M42.6,10.4 H46.6 M42.6,12 H46.6 M42.6,13.6 H46.6" stroke="#5e4a2a" stroke-width="0.9"/>'
        f'<rect x="55" y="10.4" width="5" height="3.2" fill="{METAL}" stroke="{METAL_LO}" stroke-width="0.8"/>'
        f'<rect x="58.6" y="9.4" width="4.8" height="5.2" rx="1" fill="{METAL_LO}"/>'
        f'<rect x="18" y="9.2" width="22" height="1.6" fill="{METAL_HI}"/>'
        f'<rect x="23" y="9.6" width="9" height="4.8" rx="1.2" fill="#15171c" stroke="#08090b" stroke-width="0.7"/>'
        f'<circle cx="30.4" cy="12" r="1.5" fill="#ff4a3a"/>'
        + hand(13, 12, 5.5) + hand(51.5, 13, 5), defs)

    # Grenade launcher: stubby fat barrel, big olive revolving drum (seen from
    # above: a fluted cylinder), folding stock. Muzzle at x=56.
    defs = (linear("d", [(0, "#55602e", 1), (0.3, "#a3b25e", 1), (0.55, "#8a9a48", 1), (1, "#3c4520", 1)])
            + linear("b", [(0, "#3a3f49", 1), (0.4, "#4b5260", 1), (1, "#1f2228", 1)]))
    gun("gun_launcher", 58, 28,
        f'<path d="M2,10 H15 V18 H2 Z M5,12.4 H12.5 V15.6 H5 Z" fill-rule="evenodd" fill="{METAL_LO}" stroke="#0c0d10" stroke-width="1"/>'
        f'<rect x="13" y="9.5" width="12" height="9" rx="1.5" fill="{METAL}" stroke="{METAL_LO}" stroke-width="1"/>'
        f'<rect x="36" y="7.4" width="17" height="13.2" rx="2" fill="url(#b)" stroke="{METAL_LO}" stroke-width="1.2"/>'
        f'<rect x="51.5" y="6.4" width="5" height="15.2" rx="1.6" fill="{METAL_LO}" stroke="#0c0d10" stroke-width="0.9"/>'
        f'<rect x="38" y="8.6" width="12" height="1.6" fill="{METAL_HI}"/>'
        f'<rect x="20" y="3.6" width="20" height="20.8" rx="4" fill="url(#d)" stroke="#262c12" stroke-width="1.3"/>'
        f'<path d="M22,8.6 H38 M22,14 H38 M22,19.4 H38" stroke="#3c4520" stroke-width="1.1" opacity="0.8"/>'
        f'<rect x="19" y="5" width="2.6" height="18" rx="1" fill="#3c4520"/>'
        f'<rect x="38.4" y="5" width="2.6" height="18" rx="1" fill="#3c4520"/>'
        f'<rect x="23" y="6.2" width="12" height="1.4" rx="0.7" fill="#d4e08a" opacity="0.6"/>'
        + hand(14, 14, 5.5) + hand(45, 15, 5), defs)

    # Rocket launcher (power weapon): fat olive tube, flared exhaust, hazard
    # band, side sight, red warhead peeking out of the muzzle. Muzzle at x=66,
    # warhead tip at x=79.
    defs = (linear("o", [(0, "#4a5628", 1), (0.35, "#7f8f45", 1), (0.6, "#6b7a38", 1), (1, "#323a1a", 1)])
            + linear("w", [(0, "#ff8a6a", 1), (0.45, "#e8402a", 1), (1, "#8e1a10", 1)]))
    hd, hb = hazard_stripes("hz", "M50,7.2 H58 V22.8 H50 Z", 50, 7, 8, 16, step=5.0)
    gun("gun_rocket", 80, 30,
        defs=defs + hd,
        parts=f'<path d="M1,4.6 L9,8 V22 L1,25.4 Z" fill="#2a3016" stroke="#151909" stroke-width="1.2" stroke-linejoin="round"/>'
        f'<path d="M64,9.2 Q72,9.4 79,15 Q72,20.6 64,20.8 Z" fill="url(#w)" stroke="#5a0f08" stroke-width="1.1"/>'
        f'<path d="M66,11.2 Q71,11.6 74.5,14" stroke="#ffd0c0" stroke-width="1.1" fill="none" opacity="0.8"/>'
        f'<rect x="7" y="6.8" width="56" height="16.4" rx="3" fill="url(#o)" stroke="#232912" stroke-width="1.3"/>'
        + hb +
        f'<rect x="50" y="7.2" width="8" height="15.6" fill="none" stroke="#232912" stroke-width="1"/>'
        f'<rect x="60" y="5.4" width="6.4" height="19.2" rx="1.6" fill="#2a3016" stroke="#151909" stroke-width="1.1"/>'
        f'<rect x="10" y="9" width="38" height="2" rx="1" fill="#b4c46a" opacity="0.55"/>'
        f'<path d="M14,7 V23 M30,7 V23" stroke="#323a1a" stroke-width="1.4"/>'
        f'<rect x="34" y="2" width="11" height="6" rx="1.5" fill="#15171c" stroke="#08090b" stroke-width="0.9"/>'
        f'<rect x="43.4" y="3" width="1.6" height="4" fill="#ff6a3a"/>'
        f'<rect x="24" y="22" width="6" height="6.5" rx="1.5" fill="{METAL}" stroke="{METAL_LO}" stroke-width="1"/>'
        + hand(22, 17, 5.5) + hand(44, 18, 5))


# --- Projectiles ----------------------------------------------------------------

def projectiles():
    # Bullet: bright slug with a hot white core, near-white so `modulate`
    # gives it the shooter's colour. Points +x, 18x6.
    defs = (linear("g", [(0, "#ffffff", 0), (0.55, "#ffffff", 0.35), (1, "#ffffff", 0.75)], x2=1, y2=0)
            + linear("c", [(0, "#ffffff", 0.2), (0.5, "#ffffff", 1), (1, "#ffffff", 1)], x2=1, y2=0))
    svg("bullet", 18, 6,
        '<path d="M0,3 L10,0.4 Q18,0.4 18,3 Q18,5.6 10,5.6 Z" fill="url(#g)"/>'
        '<path d="M4,3 L11,1.5 Q16.6,1.5 16.6,3 Q16.6,4.5 11,4.5 Z" fill="url(#c)"/>'
        '<ellipse cx="13.6" cy="3" rx="2.6" ry="1" fill="#ffffff"/>', defs)
    # Rocket: white body, red nose, dark fins, glowing nozzle. 28x12.
    defs = (linear("b", [(0, "#ffffff", 1), (0.5, "#dfe3ea", 1), (1, "#8e96a4", 1)])
            + linear("n", [(0, "#ff8a6a", 1), (0.5, "#e8402a", 1), (1, "#8e1a10", 1)])
            + radial("f", [(0, "#ffffff", 1), (0.35, "#ffd36a", 1), (1, "#ff7a1a", 0)]))
    svg("rocket", 28, 12,
        '<ellipse cx="4" cy="6" rx="4" ry="3.6" fill="url(#f)"/>'
        '<path d="M3.4,0.6 H7 L12,4.2 H6 Z M3.4,11.4 H7 L12,7.8 H6 Z" fill="#3a4250" stroke="#14171c" stroke-width="0.9" stroke-linejoin="round"/>'
        '<rect x="5" y="4.4" width="3" height="3.2" fill="#2a2e36"/>'
        '<path d="M7,3.4 H21 L21,8.6 H7 Z" fill="url(#b)" stroke="#2a2e36" stroke-width="0.9"/>'
        '<path d="M21,3.4 Q25.5,3.6 27.6,6 Q25.5,8.4 21,8.6 Z" fill="url(#n)" stroke="#5a0f08" stroke-width="0.9"/>'
        '<rect x="17.4" y="3.6" width="1.6" height="4.8" fill="#f4c21b"/>'
        '<path d="M8,4.6 H20" stroke="#ffffff" stroke-width="0.9" opacity="0.8"/>', defs)
    # Launcher grenade: olive shell, brass band, blinking red light. 14x14.
    defs = radial("s", [(0, "#b9c86e", 1), (0.6, "#7d8c3e", 1), (1, "#46511f", 1)], cx="38%", cy="35%")
    defs += '<clipPath id="k"><circle cx="7" cy="7" r="5.8"/></clipPath>'
    svg("launcher_grenade", 14, 14,
        '<circle cx="7" cy="7" r="6.1" fill="url(#s)" stroke="#20260c" stroke-width="1.2"/>'
        '<rect x="3.6" y="0" width="2.2" height="14" fill="#d8b04a" clip-path="url(#k)"/>'
        '<rect x="3.6" y="0" width="0.8" height="14" fill="#fff0b0" opacity="0.7" clip-path="url(#k)"/>'
        '<circle cx="9" cy="7" r="1.9" fill="#ff3a2a" stroke="#5a0f08" stroke-width="0.6"/>'
        '<circle cx="8.6" cy="6.5" r="0.7" fill="#ffffff"/>', defs)
    # Sniper laser dot: hot white centre, red glow. 12x12.
    defs = radial("d", [(0, "#ffffff", 1), (0.18, "#ffffff", 1), (0.32, "#ff5a5a", 0.95), (0.6, "#ff2a2a", 0.4), (1, "#ff0000", 0)])
    svg("sniper_dot", 12, 12, '<circle cx="6" cy="6" r="6" fill="url(#d)"/>', defs)


# --- Power-ups, pads, aura ------------------------------------------------------

def powerup_badge(name, light, mid, dark, glyph, extra_defs=""):
    """Hexagonal power-up badge, 40x40: bright rim, dark tinted core, glyph."""
    hex_o = pts_d(ring_pts(20, 20, 18, 6))
    hex_i = pts_d(ring_pts(20, 20, 14.2, 6))
    defs = (linear("r", [(0, light, 1), (0.5, mid, 1), (1, dark, 1)])
            + radial("c", [(0, mid, 0.55), (0.7, dark, 0.5), (1, "#0b0c10", 0.9)], cy="40%")
            + extra_defs)
    body = (f'<path d="{hex_o}" fill="#101217" stroke="{INK}" stroke-width="4.5" stroke-linejoin="round"/>'
            f'<path d="{hex_o}" fill="url(#r)" stroke="url(#r)" stroke-width="1.5" stroke-linejoin="round"/>'
            f'<path d="{hex_i}" fill="#101217" stroke-linejoin="round"/>'
            f'<path d="{hex_i}" fill="url(#c)"/>'
            f'<path d="{pts_d(ring_pts(20, 20, 16.2, 6)[4:] + ring_pts(20, 20, 16.2, 6)[:1], close=False)}" '
            f'stroke="#ffffff" stroke-width="1.2" fill="none" opacity="0.55" stroke-linecap="round"/>'
            + glyph)
    svg(name, 40, 40, body, defs)


def powerups():
    # Double damage: "2x" on red.
    two = text_d("2", 9.2, 12.5, 15)
    glyph = (inked(two, "#ffffff", width=3.2)
             + '<path d="M22.4,18.6 L29.4,26.6 M29.4,18.6 L22.4,26.6" stroke="#14161b" stroke-width="5.6" stroke-linecap="round"/>'
             '<path d="M22.4,18.6 L29.4,26.6 M29.4,18.6 L22.4,26.6" stroke="#ffffff" stroke-width="2.8" stroke-linecap="round"/>')
    powerup_badge("pu_damage", "#ff9a8a", "#ff3b3b", "#a5101e", glyph)
    # Haste: lightning bolt on amber.
    bolt = "M23.2,6.6 L12.2,22 H18.8 L16.4,33.4 L27.8,16.8 H21.2 L24.6,6.6 Z"
    glyph = inked(bolt, "url(#y)", width=3.2)
    powerup_badge("pu_speed", "#fff2a0", "#ffc42a", "#c26a08", glyph,
                  linear("y", [(0, "#ffffff", 1), (0.6, "#fff3a8", 1), (1, "#ffd23a", 1)]))
    # Overshield: shield with a plus on cyan.
    shield = "M20,7.4 L29.4,10.8 V18.4 C29.4,24.8 25.4,29.2 20,31.8 C14.6,29.2 10.6,24.8 10.6,18.4 V10.8 Z"
    glyph = (inked(shield, "url(#w)", width=3.2)
             + '<path d="M20,13.6 V25 M14.3,19.3 H25.7" stroke="#13a8d8" stroke-width="3.6" stroke-linecap="round"/>')
    powerup_badge("pu_shield", "#c4f8ff", "#3ad8ff", "#1270c0", glyph,
                  linear("w", [(0, "#ffffff", 1), (1, "#c8f4ff", 1)]))

    # Power-up pad: ornate dark metal disc with white glowing inlays (tint it
    # with the power-up's colour), 96x96.
    defs = (radial("m", [(0, "#2c323e", 1), (0.8, "#1e222b", 1), (1, "#15181e", 1)])
            + radial("g", [(0, "#ffffff", 0), (0.6, "#ffffff", 0), (0.72, "#ffffff", 0.55), (0.8, "#ffffff", 0.08), (1, "#ffffff", 0)])
            + radial("e", [(0, "#ffffff", 0.55), (0.5, "#ffffff", 0.18), (1, "#ffffff", 0)]))
    notches = "".join(
        f'<path d="{pts_d([(48 + math.cos(a - 0.11) * 40, 48 + math.sin(a - 0.11) * 40), (48 + math.cos(a) * 36, 48 + math.sin(a) * 36), (48 + math.cos(a + 0.11) * 40, 48 + math.sin(a + 0.11) * 40)])}" fill="#ffffff" opacity="0.9"/>'
        for a in (i * math.tau / 8 for i in range(8)))
    bolts = "".join(f'<circle cx="{48 + math.cos(a) * 41.5:.1f}" cy="{48 + math.sin(a) * 41.5:.1f}" r="1.6" fill="#596173"/>'
                    for a in (math.tau / 16 + i * math.tau / 8 for i in range(8)))
    svg("powerup_pad", 96, 96,
        '<circle cx="48" cy="48" r="45" fill="url(#m)" stroke="#0b0d11" stroke-width="2"/>'
        '<circle cx="48" cy="48" r="43.2" fill="none" stroke="#4a5262" stroke-width="1.2"/>'
        '<circle cx="48" cy="48" r="38" fill="none" stroke="#d6dbe4" stroke-width="2.2" stroke-dasharray="11.4 3.5" opacity="0.75"/>'
        + notches + bolts +
        '<circle cx="48" cy="48" r="45" fill="url(#g)"/>'
        '<circle cx="48" cy="48" r="31" fill="none" stroke="#ffffff" stroke-width="2.6"/>'
        '<circle cx="48" cy="48" r="26" fill="#111419" stroke="#3a4150" stroke-width="1.5"/>'
        '<circle cx="48" cy="48" r="26" fill="url(#e)"/>'
        '<circle cx="48" cy="48" r="17" fill="none" stroke="#ffffff" stroke-width="1.2" stroke-dasharray="3 3" opacity="0.6"/>', defs)

    # Power weapon pad: octagonal hazard plate with orange chevrons pointing
    # at the centre, 96x96. Distinct from the soft round `pad`.
    oct_o = pts_d(ring_pts(48, 48, 46, 8, rot=-67.5))
    oct_r = pts_d(ring_pts(48, 48, 43, 8, rot=-67.5))
    inner = "M48,15 A33,33 0 1 0 48.01,15 Z"
    hd, hb = hazard_stripes("hz", oct_r + " " + inner, 0, 0, 96, 96, step=10.0)
    defs = (radial("m", [(0, "#30363f", 1), (1, "#1a1d23", 1)])
            + radial("g", [(0, "#ff7a2a", 0), (0.62, "#ff7a2a", 0), (0.8, "#ff9a3a", 0.75), (0.9, "#ff7a2a", 0.15), (1, "#ff7a2a", 0)])
            + hd)
    chevrons = ""
    for i in range(4):
        a = math.radians(i * 90)
        def p(r, s):
            return (48 + math.cos(a) * r - math.sin(a) * s, 48 + math.sin(a) * r + math.cos(a) * s)
        chevrons += f'<path d="{pts_d([p(27, -7), p(19, 0), p(27, 7), p(24, 7), p(16.5, 0), p(24, -7)])}" fill="#ffb03a" stroke="#4a1a00" stroke-width="0.8" stroke-linejoin="round"/>'
    lights = "".join(
        f'<circle cx="{48 + math.cos(a) * 38:.1f}" cy="{48 + math.sin(a) * 38:.1f}" r="2.6" fill="#ff3a2a" stroke="#3a0a05" stroke-width="1"/>'
        f'<circle cx="{48 + math.cos(a) * 38 - 0.7:.1f}" cy="{48 + math.sin(a) * 38 - 0.7:.1f}" r="0.9" fill="#ffd0c0"/>'
        for a in (math.radians(45 + i * 90) for i in range(4)))
    svg("power_pad", 96, 96,
        f'<path d="{oct_o}" fill="url(#m)" stroke="#0b0d11" stroke-width="2.4" stroke-linejoin="round"/>'
        + hb +
        f'<path d="{oct_r}" fill="none" stroke="#0b0d11" stroke-width="1.6" stroke-linejoin="round"/>'
        + lights +
        '<circle cx="48" cy="48" r="33" fill="#15181e" stroke="#0b0d11" stroke-width="2"/>'
        '<circle cx="48" cy="48" r="33" fill="url(#g)"/>'
        '<circle cx="48" cy="48" r="29" fill="none" stroke="#ff8a2a" stroke-width="1.6" opacity="0.85"/>'
        + chevrons +
        '<circle cx="48" cy="48" r="11" fill="#1f232b" stroke="#3a414e" stroke-width="1.5"/>'
        '<circle cx="48" cy="48" r="5" fill="#ff7a2a" opacity="0.8"/>', defs)

    # Aura: soft glow ring around a powered-up player, white (tint it), 128x128.
    defs = radial("a", [(0, "#ffffff", 0.0), (0.35, "#ffffff", 0.06), (0.6, "#ffffff", 0.22), (0.74, "#ffffff", 0.75),
                        (0.8, "#ffffff", 0.55), (0.9, "#ffffff", 0.12), (1, "#ffffff", 0)])
    wisps = "".join(
        f'<path d="{arc_d(64, 64, 49, a, a + 50)}" stroke="#ffffff" stroke-width="2" fill="none" opacity="0.45" stroke-linecap="round"/>'
        for a in (10, 130, 250))
    svg("aura", 128, 128, '<circle cx="64" cy="64" r="64" fill="url(#a)"/>' + wisps, defs)


# --- Mode / meta markers (upright HUD-style icons) --------------------------------

def markers():
    # Crown for the leader, 32x28.
    defs = linear("g", [(0, GOLD[0], 1), (0.45, GOLD[1], 1), (1, GOLD[2], 1)])
    crown = "M3.5,23 V9.5 L10,15.5 L16,4.5 L22,15.5 L28.5,9.5 V23 Z"
    svg("crown", 32, 28,
        f'<path d="{crown}" fill="url(#g)" stroke="{GOLD[3]}" stroke-width="2.4" stroke-linejoin="round"/>'
        f'<rect x="3.5" y="19.5" width="25" height="5.5" rx="1" fill="{GOLD[2]}" stroke="{GOLD[3]}" stroke-width="2"/>'
        f'<circle cx="3.5" cy="8.4" r="2.4" fill="{GOLD[1]}" stroke="{GOLD[3]}" stroke-width="1.5"/>'
        f'<circle cx="16" cy="3.6" r="2.4" fill="{GOLD[1]}" stroke="{GOLD[3]}" stroke-width="1.5"/>'
        f'<circle cx="28.5" cy="8.4" r="2.4" fill="{GOLD[1]}" stroke="{GOLD[3]}" stroke-width="1.5"/>'
        f'<circle cx="16" cy="22.2" r="2.1" fill="#ff3a4a" stroke="{GOLD[3]}" stroke-width="1"/>'
        f'<circle cx="9" cy="22.2" r="1.5" fill="#3ac8ff" stroke="{GOLD[3]}" stroke-width="0.8"/>'
        f'<circle cx="23" cy="22.2" r="1.5" fill="#3ac8ff" stroke="{GOLD[3]}" stroke-width="0.8"/>'
        f'<path d="M7,12.5 L10,15.5 M16,8 V12" stroke="#ffffff" stroke-width="1.2" opacity="0.6" stroke-linecap="round"/>', defs)

    # Bounty: flame with a skull, 28x32.
    defs = (linear("f", [(0, "#fff27a", 1), (0.45, "#ffa02a", 1), (1, "#e8401a", 1)], y1=1, y2=0)
            + linear("i", [(0, "#ffffff", 1), (1, "#fff6b0", 1)], y1=1, y2=0))
    flame = ("M14,31 C6,31 2,25.5 2.6,19.5 C3.2,14 7,11.5 7.4,6.5 C10.6,9 11.4,12 11,14.6 "
             "C13,10.5 13.2,5.5 11.6,1 C18.6,4 24.4,11 25,18.6 C25.6,25.6 21.4,31 14,31 Z")
    inner = "M14,29 C9.6,29 7.2,26 7.6,22.4 C8,19.6 10,18 10.6,15.6 C13,17.4 13.4,19.4 13.2,21 C15.2,19.6 16.2,16.6 16,14 C19.8,16.6 21,20 20.8,23 C20.6,26.6 18,29 14,29 Z"
    skull = "M14,16.6 C11,16.6 9.6,18.6 9.6,21 C9.6,22.6 10.4,23.6 11.4,24.2 V26.4 H16.6 V24.2 C17.6,23.6 18.4,22.6 18.4,21 C18.4,18.6 17,16.6 14,16.6 Z"
    svg("bounty", 28, 32,
        f'<path d="{flame}" fill="url(#f)" stroke="#6a1606" stroke-width="2" stroke-linejoin="round"/>'
        f'<path d="{inner}" fill="url(#i)" opacity="0.55"/>'
        f'<path d="{skull}" fill="#ffffff" stroke="{INK}" stroke-width="1.4" stroke-linejoin="round"/>'
        f'<circle cx="12.3" cy="21" r="1.4" fill="{INK}"/><circle cx="15.7" cy="21" r="1.4" fill="{INK}"/>'
        f'<path d="M13,24.4 V26.2 M15,24.4 V26.2" stroke="{INK}" stroke-width="0.9"/>', defs)

    # Hill zone banner: white cloth (tint it) on a dark pole, 32x40.
    defs = linear("c", [(0, "#ffffff", 1), (1, "#c9ced8", 1)])
    cloth = "M8.5,5 C14,3 19,7 23.5,5.4 C26,4.6 28,4 30,4.6 V19.4 C28,18.8 26,19.4 23.5,20.2 C19,21.8 14,17.8 8.5,19.8 Z"
    svg("hill_flag", 32, 40,
        '<ellipse cx="7.5" cy="37" rx="6" ry="2.2" fill="#000000" opacity="0.35"/>'
        f'<path d="{cloth}" fill="url(#c)" stroke="{INK}" stroke-width="1.8" stroke-linejoin="round"/>'
        '<path d="M8.5,12.4 C14,10.4 19,14.4 23.5,12.8 C26,12 28,11.4 30,12" stroke="#9aa3b0" stroke-width="1.2" fill="none" opacity="0.7"/>'
        f'<rect x="6" y="3" width="3.2" height="34.5" rx="1.4" fill="#3a404c" stroke="{INK}" stroke-width="1.2"/>'
        f'<circle cx="7.6" cy="3" r="2.6" fill="{GOLD[1]}" stroke="{GOLD[3]}" stroke-width="1.2"/>', defs)

    # Team emblems, 32x32: red claw slashes, blue twin chevrons.
    shield = "M16,2 L28.5,6 V15.5 C28.5,23 23.5,27.8 16,30.6 C8.5,27.8 3.5,23 3.5,15.5 V6 Z"
    for name, light, mid, dark, glyph in (
            ("team_red", "#ff9a8a", RED, "#b8241a",
             '<path d="M10.8,22.6 L14.6,9.6 M15.4,23.6 L19.2,10.6 M20,21.4 L22.8,12" stroke="#ffffff" stroke-width="3" stroke-linecap="round"/>'),
            ("team_blue", "#a8d8ff", BLUE, "#1a5cc0",
             '<path d="M10,15.6 L16,9.6 L22,15.6 M10,22.6 L16,16.6 L22,22.6" stroke="#ffffff" stroke-width="3.2" '
             'stroke-linecap="round" stroke-linejoin="round" fill="none"/>')):
        defs = linear("s", [(0, light, 1), (0.5, mid, 1), (1, dark, 1)])
        svg(name, 32, 32,
            f'<path d="{shield}" fill="url(#s)" stroke="{INK}" stroke-width="2.2" stroke-linejoin="round"/>'
            f'<path d="M16,4.6 L26,7.8 V15.5 C26,21.4 22.2,25.4 16,27.9" stroke="#ffffff" stroke-width="1.2" fill="none" opacity="0.35"/>'
            + glyph, defs)

    # Gun Game level-up star, 32x32.
    defs = linear("g", [(0, GOLD[0], 1), (0.5, GOLD[1], 1), (1, GOLD[2], 1)])
    svg("star", 32, 32,
        f'<path d="{star_d(16, 17, 14.5, 6.4)}" fill="url(#g)" stroke="{GOLD[3]}" stroke-width="2.2" stroke-linejoin="round"/>'
        f'<path d="{star_d(16, 17, 8, 3.6)}" fill="#fff6c8" opacity="0.55"/>'
        '<path d="M27.5,3 V7.4 M25.3,5.2 H29.7" stroke="#ffffff" stroke-width="1.4" stroke-linecap="round"/>', defs)

    # Spawn protection bubble, white (tint it), 80x80.
    defs = (radial("b", [(0, "#ffffff", 0.04), (0.7, "#ffffff", 0.08), (0.88, "#ffffff", 0.3), (0.96, "#ffffff", 0.85), (1, "#ffffff", 0)])
            + '<clipPath id="k"><circle cx="40" cy="40" r="37"/></clipPath>')
    hexes = ""
    for row in range(-1, 7):
        for col in range(-1, 6):
            cx = col * 15 + (7.5 if row % 2 else 0) + 4
            cy = row * 13 + 2
            hexes += pts_d(ring_pts(cx, cy, 7.6, 6, rot=-90)) + " "
    svg("spawn_shield", 80, 80,
        '<circle cx="40" cy="40" r="40" fill="url(#b)"/>'
        f'<path d="{hexes}" fill="none" stroke="#ffffff" stroke-width="0.8" opacity="0.16" clip-path="url(#k)"/>'
        '<circle cx="40" cy="40" r="37.6" fill="none" stroke="#ffffff" stroke-width="1.6" opacity="0.9"/>'
        f'<path d="{arc_d(40, 40, 32, 200, 250)}" stroke="#ffffff" stroke-width="3" fill="none" opacity="0.7" stroke-linecap="round"/>'
        f'<path d="{arc_d(40, 40, 32, 258, 266)}" stroke="#ffffff" stroke-width="3" fill="none" opacity="0.7" stroke-linecap="round"/>', defs)


# --- Hats: 44x44, top-down facing +x, centred on the head (player_head r=11) ----

def hats():
    rng = random.Random(44)
    C = 22

    # 1 Baseball cap: red crown with panel seams, bill forward.
    defs = radial("c", [(0, "#ff7a6a", 1), (0.7, "#e2392f", 1), (1, "#b52a22", 1)], cx="40%", cy="40%")
    seams = "".join(f'<path d="M{20 + math.cos(math.radians(a)) * 12:.1f},{22 + math.sin(math.radians(a)) * 12:.1f} L20,22" '
                    f'stroke="#8e1e18" stroke-width="0.9" opacity="0.6"/>' for a in (0, 60, 120, 180, 240, 300))
    svg("hat_1", 44, 44,
        f'<path d="M28,11.6 C37,11.8 41.6,16 41.6,22 C41.6,28 37,32.2 28,32.4 Z" fill="#b52a22" stroke="{INK}" stroke-width="1.6" stroke-linejoin="round"/>'
        '<path d="M33,14.2 C37.6,15.4 39.4,18.4 39.4,22 C39.4,25.6 37.6,28.6 33,29.8" stroke="#ff8a7a" stroke-width="1" fill="none" opacity="0.7" stroke-dasharray="1.6 1.4"/>'
        f'<circle cx="20" cy="22" r="12.4" fill="url(#c)" stroke="{INK}" stroke-width="1.6"/>'
        + seams +
        '<circle cx="20" cy="22" r="2" fill="#8e1e18"/>'
        '<circle cx="27.6" cy="22" r="2.6" fill="#ffffff" stroke="#8e1e18" stroke-width="0.8"/>', defs)

    # 2 Beanie: teal knit with rolled cuff and a cream pompom.
    defs = radial("c", [(0, "#4fd0bc", 1), (0.75, "#2a9d8f", 1), (1, "#1d7468", 1)], cx="45%", cy="40%")
    ribs = "".join(f'<path d="M{21 + math.cos(a) * 5:.1f},{22 + math.sin(a) * 5:.1f} L{21 + math.cos(a) * 9.6:.1f},{22 + math.sin(a) * 9.6:.1f}" '
                   f'stroke="#1d7468" stroke-width="1" opacity="0.7"/>' for a in (i * math.tau / 16 for i in range(16)))
    cuff = "".join(f'<path d="M{21 + math.cos(a) * 10.4:.1f},{22 + math.sin(a) * 10.4:.1f} L{21 + math.cos(a) * 12.8:.1f},{22 + math.sin(a) * 12.8:.1f}" '
                   f'stroke="#16584f" stroke-width="1" opacity="0.8"/>' for a in (i * math.tau / 28 for i in range(28)))
    pom = fluff_d(21, 22, 5.2, 11, 0.9)
    svg("hat_2", 44, 44,
        f'<circle cx="21" cy="22" r="13" fill="url(#c)" stroke="{INK}" stroke-width="1.6"/>'
        '<circle cx="21" cy="22" r="11.6" fill="none" stroke="#238577" stroke-width="2.6"/>'
        + cuff + ribs +
        '<circle cx="21" cy="22" r="9.6" fill="none" stroke="#f0e2b8" stroke-width="1.6"/>'
        f'<path d="{pom}" fill="#f6eedb" stroke="#a89870" stroke-width="1.2"/>'
        '<circle cx="19.6" cy="20.6" r="1.8" fill="#ffffff"/>', defs)

    # 3 Top hat: wide black brim, red band, glossy crown.
    defs = radial("c", [(0, "#4a4d58", 1), (0.6, "#2a2c33", 1), (1, "#1b1c21", 1)], cx="35%", cy="35%")
    svg("hat_3", 44, 44,
        f'<circle cx="21.5" cy="22" r="16.8" fill="#1c1d23" stroke="#08080a" stroke-width="1.6"/>'
        '<circle cx="21.5" cy="22" r="15.6" fill="none" stroke="#5a5e6a" stroke-width="1"/>'
        '<circle cx="21.5" cy="22" r="11.8" fill="none" stroke="#c8283a" stroke-width="2.6"/>'
        '<circle cx="21.5" cy="22" r="10.4" fill="url(#c)" stroke="#08080a" stroke-width="1"/>'
        f'<path d="{arc_d(21.5, 22, 7.4, 190, 265)}" stroke="#ffffff" stroke-width="1.6" fill="none" opacity="0.4" stroke-linecap="round"/>', defs)

    # 4 Cowboy hat: wide tan brim with curled sides, creased crown, dark band.
    defs = (radial("b", [(0, "#d39a5c", 1), (0.7, "#b47a42", 1), (1, "#8f5c2e", 1)])
            + linear("c", [(0, "#e2ad6e", 1), (1, "#b47a42", 1)]))
    svg("hat_4", 44, 44,
        f'<ellipse cx="21" cy="22" rx="19.6" ry="16.6" fill="url(#b)" stroke="#4e3016" stroke-width="1.6"/>'
        f'<path d="{arc_d(21, 22, 15.4, 205, 335)}" stroke="#7d4f25" stroke-width="2.6" fill="none" stroke-linecap="round"/>'
        f'<path d="{arc_d(21, 22, 15.4, 25, 155)}" stroke="#7d4f25" stroke-width="2.6" fill="none" stroke-linecap="round"/>'
        '<ellipse cx="20.4" cy="22" rx="11.4" ry="9.6" fill="#4a2e16"/>'
        '<ellipse cx="20.4" cy="22" rx="10" ry="8.2" fill="url(#c)" stroke="#5e3a1a" stroke-width="1"/>'
        '<path d="M12.6,22 C16,21.2 22,21.2 28.2,22" stroke="#8a5a2c" stroke-width="1.6" fill="none" stroke-linecap="round"/>'
        '<ellipse cx="27" cy="18.4" rx="1.8" ry="1.2" fill="#8a5a2c" opacity="0.8"/>'
        '<ellipse cx="27" cy="25.6" rx="1.8" ry="1.2" fill="#8a5a2c" opacity="0.8"/>', defs)

    # 5 Headphones: dark band over the head, big pink ear cups.
    defs = linear("p", [(0, "#ff8ac0", 1), (1, "#e02a7a", 1)], x2=1, y2=0)
    cups = ""
    for y, cush in ((2.6, 10.4), (33, 32.2)):
        cups += (f'<rect x="14.5" y="{y}" width="14" height="8.4" rx="3.6" fill="url(#p)" stroke="{INK}" stroke-width="1.5"/>'
                 f'<rect x="16" y="{cush}" width="11" height="1.8" rx="0.9" fill="#2b2e36"/>'
                 f'<circle cx="21.5" cy="{y + 4.2:.1f}" r="1.6" fill="#ffffff" opacity="0.85"/>')
    svg("hat_5", 44, 44,
        f'<rect x="18.6" y="7" width="6" height="30" rx="2.6" fill="#2b2e36" stroke="{INK}" stroke-width="1.4"/>'
        '<rect x="20.2" y="9" width="1.4" height="26" rx="0.7" fill="#ff6aa8" opacity="0.8"/>'
        + cups, defs)

    # 6 Viking: steel helmet with bronze band, ivory horns curving forward.
    defs = (radial("s", [(0, "#d4dae2", 1), (0.6, "#8e98a6", 1), (1, "#5a6270", 1)], cx="40%", cy="38%")
            + linear("h", [(0, "#fbf3de", 1), (0.7, "#e4d2a6", 1), (1, "#a68a55", 1)], x2=1, y2=0))
    horn = "M14.6,12.4 C12,5.6 19,1.2 33.6,2.2 C25,4.2 22.4,7.4 24.6,11.2 Z"
    horn_b = "M14.6,31.6 C12,38.4 19,42.8 33.6,41.8 C25,39.8 22.4,36.6 24.6,32.8 Z"
    svg("hat_6", 44, 44,
        f'<path d="{horn}" fill="url(#h)" stroke="#4a3a1a" stroke-width="1.3" stroke-linejoin="round"/>'
        f'<path d="{horn_b}" fill="url(#h)" stroke="#4a3a1a" stroke-width="1.3" stroke-linejoin="round"/>'
        '<path d="M28.6,2.6 L33.6,2.2 L30.4,3.8 Z M28.6,41.4 L33.6,41.8 L30.4,40.2 Z" fill="#6a5530"/>'
        f'<circle cx="20.5" cy="22" r="12" fill="url(#s)" stroke="{INK}" stroke-width="1.6"/>'
        '<circle cx="20.5" cy="22" r="10.6" fill="none" stroke="#b8903e" stroke-width="1.8"/>'
        '<rect x="9" y="20" width="23" height="4" rx="1.4" fill="#c9a24a" stroke="#6a4e1a" stroke-width="0.8"/>'
        '<circle cx="13" cy="22" r="0.9" fill="#6a4e1a"/><circle cx="28" cy="22" r="0.9" fill="#6a4e1a"/>'
        '<circle cx="17" cy="16.6" r="2.4" fill="#ffffff" opacity="0.35"/>', defs)

    # 7 Halo: floating golden ring with a soft glow.
    defs = radial("g", [(0, "#ffd84a", 0), (0.55, "#ffd84a", 0), (0.74, "#ffe27a", 0.55), (0.9, "#ffd84a", 0.12), (1, "#ffd84a", 0)])
    svg("hat_7", 44, 44,
        '<circle cx="21" cy="22" r="20" fill="url(#g)"/>'
        '<circle cx="21" cy="22" r="13.6" fill="none" stroke="#a87a10" stroke-width="4.6"/>'
        '<circle cx="21" cy="22" r="13.6" fill="none" stroke="#ffd84a" stroke-width="3"/>'
        f'<path d="{arc_d(21, 22, 13.6, 190, 280)}" stroke="#fffbe0" stroke-width="1.2" fill="none" stroke-linecap="round"/>', defs)

    # 8 Propeller cap: red/blue panels, green bill, yellow propeller.
    panels = ""
    for i, col in enumerate(("#e8413a", "#2f7de0", "#e8413a", "#2f7de0")):
        a0, a1 = math.radians(45 + i * 90), math.radians(135 + i * 90)
        panels += (f'<path d="M21,22 L{21 + math.cos(a0) * 12.4:.2f},{22 + math.sin(a0) * 12.4:.2f} '
                   f'A12.4,12.4 0 0 1 {21 + math.cos(a1) * 12.4:.2f},{22 + math.sin(a1) * 12.4:.2f} Z" fill="{col}"/>')
    blades = '<ellipse cx="21" cy="22" rx="15" ry="3.4" fill="#ffd23a" stroke="#6a4a00" stroke-width="1.1" transform="rotate(-32 21 22)"/>'
    svg("hat_8", 44, 44,
        f'<path d="M30,14.6 C36.6,15.2 39,18.4 39,22 C39,25.6 36.6,28.8 30,29.4 Z" fill="#3cc45a" stroke="{INK}" stroke-width="1.5" stroke-linejoin="round"/>'
        f'<circle cx="21" cy="22" r="12.4" fill="#e8413a" stroke="{INK}" stroke-width="1.6"/>'
        + panels +
        '<circle cx="21" cy="22" r="12.4" fill="none" stroke="#000000" stroke-width="1" opacity="0.2"/>'
        f'<circle cx="21" cy="22" r="12.4" fill="none" stroke="{INK}" stroke-width="1.6"/>'
        + blades +
        '<path d="M10.6,27.6 L31.4,16.4" stroke="#fff6b0" stroke-width="1" opacity="0.7" stroke-linecap="round"/>'
        '<circle cx="21" cy="22" r="2.6" fill="#3a3f49" stroke="#14161b" stroke-width="1"/>', "")

    # 9 Chef hat: puffy white toque (cluster of puffs) seen from above.
    puffs = [(21, 22, 9.4)] + [(21 + math.cos(a) * 8.6, 22 + math.sin(a) * 8.6, 5.8)
                               for a in (i * math.tau / 7 + 0.3 for i in range(7))]
    defs = radial("w", [(0, "#ffffff", 1), (0.75, "#f1f3f7", 1), (1, "#d3d9e2", 1)], cx="40%", cy="38%")
    svg("hat_9", 44, 44,
        "".join(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{r}" fill="#8e98a8" stroke="#8e98a8" stroke-width="3"/>' for x, y, r in puffs)
        + "".join(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{r}" fill="url(#w)"/>' for x, y, r in puffs[1:])
        + "".join(f'<path d="{arc_d(x, y, r - 1.6, math.degrees(math.atan2(y - 22, x - 21)) - 70, math.degrees(math.atan2(y - 22, x - 21)) + 70)}" '
                  f'stroke="#c3cad5" stroke-width="1" fill="none"/>' for x, y, r in puffs[1:])
        + '<circle cx="21" cy="22" r="9.4" fill="url(#w)"/>'
        '<circle cx="21" cy="22" r="9.4" fill="none" stroke="#d3d9e2" stroke-width="1"/>'
        '<circle cx="18.4" cy="19.4" r="3" fill="#ffffff"/>', defs)

    # 10 Party hat: a cone seen from above, tipped back: base circle over the
    # head, apex behind it with a pompom; rings of colour around the cone.
    bx, by, br, ax = 24.0, 22.0, 10.6, 5.0
    th = math.asin(br / (bx - ax))
    t1 = (bx + math.cos(math.pi / 2 + th) * br, by + math.sin(math.pi / 2 + th) * br)
    t2 = (bx + math.cos(-math.pi / 2 - th) * br, by + math.sin(-math.pi / 2 - th) * br)
    cone = (f"M{ax},{by} L{t1[0]:.2f},{t1[1]:.2f} A{br},{br} 0 1 0 {t2[0]:.2f},{t2[1]:.2f} Z")
    rings = "".join(f'<circle cx="{ax}" cy="{by}" r="{r + 2.2}" fill="none" stroke="#ffd23a" stroke-width="4.4"/>' for r in (7.6, 16.4, 25.2))
    dots = "".join(f'<circle cx="{x}" cy="{y}" r="1.1" fill="#ffffff"/>' for x, y in ((17.4, 18.6), (18.6, 26.6), (27.4, 15.8), (28.6, 22.6), (26.2, 29.4)))
    defs = '<clipPath id="k"><path d="' + cone + '"/></clipPath>'
    defs += radial("s", [(0, "#ffffff", 0.35), (1, "#ffffff", 0)], cx="60%", cy="35%")
    svg("hat_10", 44, 44,
        f'<path d="{cone}" fill="#ff5fa8" stroke="{INK}" stroke-width="1.6" stroke-linejoin="round"/>'
        f'<g clip-path="url(#k)">{rings}{dots}<circle cx="{bx}" cy="{by}" r="{br}" fill="url(#s)"/></g>'
        f'<path d="{cone}" fill="none" stroke="{INK}" stroke-width="1.6" stroke-linejoin="round"/>'
        f'<path d="{fluff_d(ax + 0.6, by, 4, 10, 0.8)}" fill="#7fe8ff" stroke="#1a6a8a" stroke-width="1.1"/>'
        f'<circle cx="{ax - 0.4}" cy="{by - 1.4}" r="1.5" fill="#ffffff"/>', defs)

    # 11 Bandana: blue cloth with white dots, knot and tails at the back.
    defs = radial("c", [(0, "#6aa8ff", 1), (0.7, "#2f6fd6", 1), (1, "#1f4ea8", 1)], cx="45%", cy="40%")
    dots = "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#ffffff" opacity="0.9"/>' for x, y, r in
                   ((16, 16, 1.1), (24, 15, 0.9), (14.5, 25.5, 0.9), (22, 29, 1.1), (27, 22, 0.8), (19, 22, 1.2), (12.4, 20, 0.7), (25, 26.4, 0.7)))
    svg("hat_11", 44, 44,
        f'<path d="M9.4,19.6 L1.6,12.6 L3.4,18.6 L1,21.4 L7.4,21.6 Z" fill="#2558b8" stroke="{INK}" stroke-width="1.3" stroke-linejoin="round"/>'
        f'<path d="M9.4,24.4 L2.4,31.8 L3.6,25.8 L1.4,23 L7.4,22.6 Z" fill="#2558b8" stroke="{INK}" stroke-width="1.3" stroke-linejoin="round"/>'
        f'<circle cx="21" cy="22" r="12" fill="url(#c)" stroke="{INK}" stroke-width="1.6"/>'
        f'<path d="{arc_d(21, 22, 10.6, -62, 62)}" stroke="#173f8c" stroke-width="2.2" fill="none"/>'
        + dots +
        f'<circle cx="9.6" cy="22" r="3.4" fill="#2f66cc" stroke="{INK}" stroke-width="1.3"/>'
        '<path d="M8.4,20.6 C9.6,21.6 9.6,22.4 8.4,23.4" stroke="#123070" stroke-width="0.9" fill="none"/>', defs)

    # 12 Alien boppers: thin headband with two springy antennae and glowing
    # green balls.
    defs = (radial("g", [(0, "#b8ff6a", 0.7), (0.5, "#8aff4a", 0.25), (1, "#8aff4a", 0)])
            + radial("b", [(0, "#eaffb0", 1), (0.5, "#8ef04a", 1), (1, "#3a9a14", 1)], cx="38%", cy="35%"))

    def spring(x0, y0, x1, y1, n=6, amp=1.8):
        pts = []
        for i in range(n * 2 + 1):
            t = i / (n * 2)
            x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            nx, ny = -(y1 - y0), (x1 - x0)
            ln = math.hypot(nx, ny)
            s = (amp if i % 2 else -amp) if 0 < i < n * 2 else 0
            pts.append((x + nx / ln * s, y + ny / ln * s))
        return pts_d(pts, close=False)

    svg("hat_12", 44, 44,
        '<circle cx="31" cy="8" r="7.5" fill="url(#g)"/><circle cx="31" cy="36" r="7.5" fill="url(#g)"/>'
        f'<rect x="18.8" y="9.4" width="4.2" height="25.2" rx="2" fill="#3a2f58" stroke="{INK}" stroke-width="1.2"/>'
        f'<path d="{spring(21, 12.4, 29.6, 9.4)}" stroke="{INK}" stroke-width="2.6" fill="none" stroke-linejoin="round"/>'
        f'<path d="{spring(21, 12.4, 29.6, 9.4)}" stroke="#d8dde6" stroke-width="1.2" fill="none" stroke-linejoin="round"/>'
        f'<path d="{spring(21, 31.6, 29.6, 34.6)}" stroke="{INK}" stroke-width="2.6" fill="none" stroke-linejoin="round"/>'
        f'<path d="{spring(21, 31.6, 29.6, 34.6)}" stroke="#d8dde6" stroke-width="1.2" fill="none" stroke-linejoin="round"/>'
        '<circle cx="31" cy="8" r="4.4" fill="url(#b)" stroke="#1f5a0c" stroke-width="1.2"/>'
        '<circle cx="31" cy="36" r="4.4" fill="url(#b)" stroke="#1f5a0c" stroke-width="1.2"/>'
        '<circle cx="29.8" cy="6.8" r="1.3" fill="#ffffff"/><circle cx="29.8" cy="34.8" r="1.3" fill="#ffffff"/>', defs)


# --- Map themes and world tiles ---------------------------------------------------
# Floors are 256x256 like `floor` (seamless, features aligned to the 64 grid);
# walls and world tiles are 64x64.

def theme_lab():
    rng = random.Random(31)
    out = '<rect width="256" height="256" fill="#6c7786"/>'
    for i in range(4):
        for j in range(4):
            x, y = i * 64, j * 64
            base = rng.choice(["#8d98a6", "#8a95a3", "#909bab", "#8b97a4"])
            out += (f'<rect x="{x + 1.5}" y="{y + 1.5}" width="61" height="61" rx="2" fill="{base}"/>'
                    f'<path d="M{x + 2.5},{y + 60} V{y + 2.5} H{x + 61}" stroke="#a6b0bd" stroke-width="1.2" fill="none"/>'
                    f'<path d="M{x + 61.6},{y + 3} V{y + 61.6} H{x + 3}" stroke="#7a8594" stroke-width="1.2" fill="none"/>')
    # Vent grates, a cyan light panel, cyan corner marks, scuffs.
    for gx, gy in ((64, 128), (192, 0)):
        out += f'<rect x="{gx + 14}" y="{gy + 14}" width="36" height="36" rx="3" fill="#3e4652" stroke="#5c6674" stroke-width="1.5"/>'
        out += "".join(f'<rect x="{gx + 18}" y="{gy + 18 + k * 6}" width="28" height="3" rx="1.5" fill="#242a33"/>' for k in range(5))
    out += ('<rect x="142" y="78" width="44" height="36" rx="3" fill="#5f7d8c" stroke="#4a5866" stroke-width="1.2"/>'
            '<rect x="146" y="82" width="36" height="28" rx="2" fill="#7fe6f2" opacity="0.55"/>'
            '<path d="M150,96 H178" stroke="#e8ffff" stroke-width="2" opacity="0.8"/>')
    for cx, cy in ((64, 64), (192, 192), (0, 192), (128, 0), (128, 256), (256, 192)):
        out += f'<path d="M{cx - 9},{cy - 3} H{cx - 3} V{cy - 9} M{cx + 9},{cy + 3} H{cx + 3} V{cy + 9}" stroke="#3fc8dc" stroke-width="2" fill="none" opacity="0.85"/>'
    out += '<path d="M0,224 H256" stroke="#3fc8dc" stroke-width="3" opacity="0.35"/>'
    for _ in range(10):
        x, y = rng.uniform(10, 246), rng.uniform(10, 246)
        out += f'<path d="M{x:.1f},{y:.1f} q{rng.uniform(-8, 8):.1f},{rng.uniform(-3, 3):.1f} {rng.uniform(6, 16):.1f},{rng.uniform(-4, 4):.1f}" stroke="#6e7987" stroke-width="0.8" fill="none" opacity="0.45"/>'
    svg("floor_lab", 256, 256, out)

    wall = '<rect width="64" height="64" fill="#a9b3bf"/>'
    for i in range(2):
        for j in range(2):
            x, y = i * 32, j * 32
            wall += (f'<rect x="{x + 1}" y="{y + 1}" width="30" height="30" rx="1.5" fill="#d3dae3"/>'
                     f'<rect x="{x + 3.5}" y="{y + 3.5}" width="25" height="25" rx="1" fill="#e2e8ef"/>'
                     f'<path d="M{x + 3.5},{y + 28.5} V{y + 3.5} H{x + 28.5}" stroke="#f4f7fa" stroke-width="1" fill="none"/>')
            if i == j:
                wall += (f'<rect x="{x + 8}" y="{y + 14}" width="16" height="4" rx="2" fill="#2fb8d0"/>'
                         f'<rect x="{x + 9.5}" y="{y + 15}" width="13" height="1.4" rx="0.7" fill="#c8fbff"/>')
            else:
                wall += "".join(f'<circle cx="{x + px}" cy="{y + py}" r="1.1" fill="#9aa5b2"/>' for px in (7, 25) for py in (7, 25))
    svg("wall_lab", 64, 64, wall)


def theme_motel():
    rng = random.Random(32)
    out = '<rect width="256" height="256" fill="#4c2324"/>'
    out += "".join(
        f'<circle cx="{rng.uniform(0, 256):.1f}" cy="{rng.uniform(0, 256):.1f}" r="{rng.uniform(0.5, 1.3):.1f}" '
        f'fill="{rng.choice(["#5c2b2a", "#3f1c1d", "#62302c"])}" opacity="0.8"/>' for _ in range(500))
    for i in range(4):
        for j in range(4):
            x, y = i * 64, j * 64
            out += (f'<path d="M{x},{y + 32} L{x + 32},{y} L{x + 64},{y + 32} L{x + 32},{y + 64} Z" fill="none" stroke="#6e3328" stroke-width="3"/>'
                    f'<path d="M{x + 32},{y + 21} L{x + 43},{y + 32} L{x + 32},{y + 43} L{x + 21},{y + 32} Z" fill="#5e2a26" stroke="#a8763a" stroke-width="1.6"/>'
                    f'<circle cx="{x + 32}" cy="{y + 32}" r="3" fill="#c48a3e"/>')
    for i in range(5):
        for j in range(5):
            x, y = i * 64, j * 64
            out += "".join(f'<circle cx="{x + dx}" cy="{y + dy}" r="1.8" fill="#8e4a32"/>' for dx, dy in ((0, -6), (6, 0), (0, 6), (-6, 0)))
            out += f'<circle cx="{x}" cy="{y}" r="2.2" fill="#c48a3e"/>'
    out += "".join(f'<path d="{blob(rng.uniform(30, 226), rng.uniform(30, 226), rng.uniform(10, 20), 9, 0.3, rng)}" fill="#2a1112" opacity="0.22"/>' for _ in range(4))
    svg("floor_motel", 256, 256, out)

    wall = '<rect width="64" height="64" fill="#7c946e"/>'
    for k in range(4):
        x = k * 16
        wall += (f'<rect x="{x + 8}" y="0" width="8" height="64" fill="#6c8460"/>'
                 f'<path d="M{x + 0.5},0 V64" stroke="#c9ab5a" stroke-width="1" opacity="0.8"/>')
    for x, y in ((8, 16), (40, 16), (24, 48), (56, 48)):
        wall += (f'<path d="M{x},{y - 5} L{x + 3.4},{y} L{x},{y + 5} L{x - 3.4},{y} Z" fill="#ece2bc" stroke="#9c8a52" stroke-width="0.6"/>'
                 f'<circle cx="{x}" cy="{y}" r="1" fill="#9c4a36"/>')
    wall += '<path d="M0,63 H64" stroke="#4a3020" stroke-width="2"/><path d="M0,0.5 H64" stroke="#a7b896" stroke-width="1" opacity="0.6"/>'
    svg("wall_motel", 64, 64, wall)


def theme_yard():
    rng = random.Random(33)
    out = '<rect width="256" height="256" fill="#3a3d42"/>'
    out += "".join(
        f'<circle cx="{rng.uniform(0, 256):.1f}" cy="{rng.uniform(0, 256):.1f}" r="{rng.uniform(0.4, 1.2):.1f}" '
        f'fill="{rng.choice(["#4a4e55", "#2e3135", "#52565d", "#34373c"])}" opacity="0.85"/>' for _ in range(900))
    out += "".join(f'<path d="{blob(rng.uniform(30, 226), rng.uniform(30, 226), rng.uniform(9, 20), 10, 0.35, rng)}" fill="#202226" opacity="0.4"/>' for _ in range(3))
    # Paint: a dashed yellow lane line and white bay stripes, worn.
    for k in range(4):
        out += f'<rect x="{k * 64 + 10}" y="189" width="40" height="6" fill="#d6b03a" opacity="0.7"/>'
    for x in (40, 168):
        out += f'<rect x="{x - 2.5}" y="0" width="5" height="120" fill="#d8dade" opacity="0.5"/>'
    out += '<path d="M72,128 L104,100 M84,128 L116,100 M96,128 L128,100 M108,128 L136,104" stroke="#d6b03a" stroke-width="4" opacity="0.35"/>'
    out += "".join(
        f'<circle cx="{rng.uniform(0, 256):.1f}" cy="{rng.uniform(0, 256):.1f}" r="{rng.uniform(0.8, 2):.1f}" fill="#3a3d42"/>' for _ in range(160))
    for _ in range(4):
        x, y, a = rng.uniform(30, 226), rng.uniform(30, 226), rng.uniform(0, math.tau)
        for branch in range(2):
            d = f"M{x:.1f},{y:.1f}"
            bx, by, ba = x, y, a + (0 if branch == 0 else rng.choice((-1, 1)) * 0.9)
            for _ in range(7 if branch == 0 else 4):
                ba += rng.uniform(-0.55, 0.55)
                bx += math.cos(ba) * rng.uniform(4, 7)
                by += math.sin(ba) * rng.uniform(4, 7)
                d += f" L{bx:.1f},{by:.1f}"
            out += (f'<path d="{d}" stroke="#4c5057" stroke-width="1.8" fill="none" stroke-linejoin="round" opacity="0.5" transform="translate(0.6 0.8)"/>'
                    f'<path d="{d}" stroke="#222428" stroke-width="1.1" fill="none" stroke-linejoin="round"/>')
    svg("floor_yard", 256, 256, out)

    wall = '<rect width="64" height="64" fill="#9a4a2e"/>'
    for k in range(8):
        x = k * 8
        wall += (f'<rect x="{x + 1}" y="0" width="3.6" height="64" fill="#b55a39"/>'
                 f'<rect x="{x + 1}" y="0" width="1" height="64" fill="#d07a54" opacity="0.7"/>'
                 f'<path d="M{x + 6.4},0 V64" stroke="#7a3520" stroke-width="1.4"/>')
    wall += '<rect x="0" y="0" width="64" height="3" fill="#6a2e1c"/><rect x="0" y="3" width="64" height="1" fill="#c86a46" opacity="0.6"/>'
    wall += "".join(f'<path d="{blob(rng.uniform(6, 58), rng.uniform(10, 58), rng.uniform(2, 5), 7, 0.4, rng)}" fill="#5e2a18" opacity="0.45"/>' for _ in range(3))
    svg("wall_yard", 64, 64, wall)


def theme_void():
    rng = random.Random(34)
    out = '<rect width="256" height="256" fill="#0d0a14"/>'
    for i in range(2):
        for j in range(2):
            x, y = i * 128, j * 128
            holes = ""
            if (i + j) % 2 == 0:
                for gx in range(14):
                    for gy in range(14):
                        holes += f"M{x + 9 + gx * 8},{y + 9 + gy * 8} h6 v6 h-6 Z "
            else:
                for gy in range(28):
                    holes += f"M{x + 9},{y + 9.5 + gy * 4} h110 v2 h-110 Z "
            out += (f'<rect x="{x + 1}" y="{y + 1}" width="126" height="126" rx="3" fill="#2e2642"/>'
                    f'<path d="{holes}" fill="#0b0912"/>'
                    f'<rect x="{x + 1}" y="{y + 1}" width="126" height="126" rx="3" fill="none" stroke="#3e3458" stroke-width="7"/>'
                    f'<rect x="{x + 4.5}" y="{y + 4.5}" width="119" height="119" rx="1" fill="none" stroke="#8a5cff" stroke-width="1" opacity="0.4"/>'
                    f'<path d="M{x + 2},{y + 125} V{y + 2} H{x + 125}" stroke="#55497a" stroke-width="1.2" fill="none"/>')
            if (i + j) % 2 == 1:
                out += "".join(f'<rect x="{x + 9 + k * 27.5}" y="{y + 9}" width="3" height="110" fill="#2e2642"/>' for k in range(5))
            out += "".join(f'<circle cx="{x + px}" cy="{y + py}" r="1.8" fill="#5f5385" stroke="#1a1426" stroke-width="0.6"/>'
                           for px in (5, 123) for py in (5, 123))
    svg("floor_void", 256, 256, out)

    wall = '<rect width="64" height="64" fill="#2c2340"/>'
    for x, y, w in ((0, 0, 16), (16, 0, 32), (48, 0, 16), (0, 32, 48), (48, 32, 16)):
        wall += (f'<rect x="{x + 1.5}" y="{y + 1.5}" width="{w - 3}" height="29" rx="1" fill="#372c52"/>'
                 f'<path d="M{x + 2},{y + 29} V{y + 2} H{x + w - 2}" stroke="#4a3d6c" stroke-width="1" fill="none"/>')
    seams = "M0,0 H64 M0,32 H64 M0,64 H64 M16,0 V32 M48,0 V32 M48,32 V64"
    wall += f'<path d="{seams}" stroke="#140f20" stroke-width="2.2"/>'
    wall += f'<path d="{seams}" stroke="#9b6bff" stroke-width="0.9" opacity="0.7"/>'
    wall += "".join(f'<circle cx="{x}" cy="{y}" r="1.8" fill="#d2b8ff"/>' for x, y in ((16, 32), (48, 32), (48, 0), (48, 64), (16, 0), (16, 64)))
    svg("wall_void", 64, 64, wall)


def world_tiles():
    rng = random.Random(35)
    # Low cover: a waist-high concrete block with chamfered sides, a hazard
    # strip on top and a short shadow. 64x64 per map cell.
    hd, hb = hazard_stripes("hz", "M14,27 H50 V37 H14 Z", 14, 27, 36, 10, step=7.0)
    defs = linear("t", [(0, "#c3c8cf", 1), (1, "#a2a8b1", 1)]) + hd
    specks = "".join(f'<circle cx="{rng.uniform(13, 51):.1f}" cy="{rng.uniform(13, 51):.1f}" r="{rng.uniform(0.4, 0.9):.1f}" fill="#8a919b" opacity="0.7"/>' for _ in range(26))
    svg("low_wall", 64, 64,
        '<rect x="8" y="10" width="54" height="52" rx="5" fill="#000000" opacity="0.32"/>'
        '<path d="M4,4 H60 V60 H4 Z" fill="#6f7680" stroke="#2e3238" stroke-width="2" stroke-linejoin="round"/>'
        '<path d="M4,4 L12,12 H52 L60,4 Z" fill="#8f96a0"/>'
        '<path d="M4,60 L12,52 H52 L60,60 Z" fill="#555b64"/>'
        '<path d="M60,4 L52,12 V52 L60,60 Z" fill="#636a74"/>'
        '<rect x="12" y="12" width="40" height="40" rx="1.5" fill="url(#t)" stroke="#5a6069" stroke-width="1"/>'
        + specks + hb +
        '<rect x="14" y="27" width="36" height="10" fill="none" stroke="#2e3238" stroke-width="0.8"/>'
        '<path d="M13,51 V13 H51" stroke="#dfe3e8" stroke-width="1" fill="none" opacity="0.7"/>'
        '<path d="M4,4 H60 V60 H4 Z" fill="none" stroke="#2e3238" stroke-width="2" stroke-linejoin="round"/>', defs)

    # Pit edge strip: the floor is beyond the top edge (y=0), the drop goes
    # toward +y and fades to transparent; lay it over a dark pit fill, rotated
    # so its top faces the floor.
    hd, hb = hazard_stripes("hz", "M0,0 H64 V5 H0 Z", 0, 0, 64, 5, step=8.0)
    defs = (linear("f", [(0, "#2c3039", 1), (0.55, "#14161b", 1), (1, "#07080a", 1)])
            + linear("d", [(0, "#07080a", 1), (1, "#07080a", 0)]) + hd)
    streaks = "".join(f'<path d="M{x:.1f},11 V{rng.uniform(20, 32):.1f}" stroke="#0d0f13" stroke-width="{rng.uniform(1, 2.2):.1f}" opacity="0.8"/>'
                      for x in (4, 11, 19, 26, 33, 41, 48, 55, 61))
    svg("pit_edge", 64, 64,
        '<rect x="0" y="34" width="64" height="30" fill="url(#d)"/>'
        '<rect x="0" y="9" width="64" height="25.5" fill="url(#f)"/>'
        + streaks + hb +
        '<rect x="0" y="5" width="64" height="4.4" fill="#7a8291"/>'
        '<rect x="0" y="5" width="64" height="1" fill="#b4bcc8"/>'
        '<rect x="0" y="9.4" width="64" height="1.6" fill="#000000" opacity="0.6"/>', defs)

    # Teleporter: dark ring with a white swirl and lights (tint it), 96x96.
    arms = ""
    for k in range(4):
        a0 = k * math.tau / 4
        left, right = [], []
        for i in range(25):
            t = i / 24
            a = a0 + t * 2.4
            r = 5 + 28 * t
            w = 4.2 * (1 - t) + 0.6
            left.append((48 + math.cos(a) * r + math.cos(a + 1.5708) * w, 48 + math.sin(a) * r + math.sin(a + 1.5708) * w))
            right.append((48 + math.cos(a) * r - math.cos(a + 1.5708) * w, 48 + math.sin(a) * r - math.sin(a + 1.5708) * w))
        arms += pts_d(left + right[::-1]) + " "
    defs = (radial("m", [(0, "#2a303b", 1), (1, "#171a20", 1)])
            + radial("w", [(0, "#ffffff", 0.95), (0.5, "#ffffff", 0.7), (1, "#ffffff", 0.25)])
            + radial("g", [(0, "#ffffff", 0.6), (0.4, "#ffffff", 0.2), (0.85, "#ffffff", 0.05), (1, "#ffffff", 0)]))
    lights = "".join(f'<circle cx="{48 + math.cos(a) * 40.5:.1f}" cy="{48 + math.sin(a) * 40.5:.1f}" r="2" fill="#ffffff"/>'
                     for a in (i * math.tau / 6 for i in range(6)))
    svg("teleporter", 96, 96,
        '<circle cx="48" cy="48" r="45" fill="url(#m)" stroke="#0b0d11" stroke-width="2"/>'
        '<circle cx="48" cy="48" r="40.5" fill="none" stroke="#3a4150" stroke-width="4"/>'
        + lights +
        '<circle cx="48" cy="48" r="36" fill="#07080b" stroke="#ffffff" stroke-width="2.4"/>'
        '<circle cx="48" cy="48" r="36" fill="url(#g)"/>'
        f'<path d="{arms}" fill="url(#w)"/>'
        '<circle cx="48" cy="48" r="5" fill="#ffffff"/>', defs)

    # Jump pad: dark plate with three chevrons pointing +x (tint it), 64x64.
    chev = ""
    for k, a in enumerate((0.45, 0.7, 1.0)):
        x = 16 + k * 12
        chev += f'<path d="{pts_d([(x, 15), (x + 12, 32), (x, 49), (x - 7, 49), (x + 5, 32), (x - 7, 15)])}" fill="#eaffff" opacity="{a}" stroke-linejoin="round"/>'
    svg("jump_pad", 64, 64,
        '<rect x="3" y="3" width="58" height="58" rx="10" fill="#1d2129" stroke="#0b0d11" stroke-width="2"/>'
        '<rect x="6.5" y="6.5" width="51" height="51" rx="7" fill="none" stroke="#4a5262" stroke-width="1.5"/>'
        '<rect x="9" y="9" width="46" height="46" rx="5" fill="#ffffff" opacity="0.06"/>'
        + chev +
        '<path d="M10,6.5 H54 M10,57.5 H54" stroke="#ffffff" stroke-width="1.6" opacity="0.5" stroke-dasharray="4 3"/>', "")

    # Jump landing: target ring (tint it), 64x64.
    ticks = "".join(f'<path d="M{32 + math.cos(a) * 14:.1f},{32 + math.sin(a) * 14:.1f} L{32 + math.cos(a) * 21:.1f},{32 + math.sin(a) * 21:.1f}" '
                    f'stroke="#ffffff" stroke-width="2.4" stroke-linecap="round"/>' for a in (i * math.tau / 4 for i in range(4)))
    defs = radial("g", [(0, "#ffffff", 0.18), (0.7, "#ffffff", 0.06), (0.9, "#ffffff", 0.2), (1, "#ffffff", 0)])
    svg("jump_landing", 64, 64,
        '<circle cx="32" cy="32" r="31" fill="url(#g)"/>'
        '<circle cx="32" cy="32" r="27.5" fill="none" stroke="#000000" stroke-width="4.4" opacity="0.35" stroke-dasharray="9.6 4.8"/>'
        '<circle cx="32" cy="32" r="27.5" fill="none" stroke="#ffffff" stroke-width="2.6" stroke-dasharray="9.6 4.8" opacity="0.95"/>'
        '<circle cx="32" cy="32" r="14" fill="none" stroke="#ffffff" stroke-width="1.6" opacity="0.6"/>'
        + ticks +
        '<circle cx="32" cy="32" r="4" fill="#ffffff"/>', defs)


# --- UI: mode icons, awards, podium, logo, emotes -------------------------------------

def mode_icons():
    bg = radial("i", [(0, "#3a4252", 1), (1, "#161a21", 1)])
    frame = '<rect x="2" y="2" width="60" height="60" rx="13" fill="url(#i)" stroke="#2d3442" stroke-width="1.5"/>'
    skull = ("M32,20 C25.6,20 22.4,24.4 22.4,29.4 C22.4,32.6 24.2,34.8 26,35.8 V40.4 H38 V35.8 "
             "C39.8,34.8 41.6,32.6 41.6,29.4 C41.6,24.4 38.4,20 32,20 Z")
    svg("mode_ffa", 64, 64, frame +
        f'<circle cx="32" cy="32" r="20" fill="none" stroke="{INK}" stroke-width="7"/>'
        f'<circle cx="32" cy="32" r="20" fill="none" stroke="{RED}" stroke-width="4"/>'
        f'<path d="M32,6 V16 M32,48 V58 M6,32 H16 M48,32 H58" stroke="{INK}" stroke-width="7" stroke-linecap="round"/>'
        '<path d="M32,7 V16 M32,48 V57 M7,32 H16 M48,32 H57" stroke="#ffffff" stroke-width="4" stroke-linecap="round"/>'
        + inked(skull, "#f2f2f2", width=3) +
        f'<circle cx="28.2" cy="30" r="2.6" fill="{INK}"/><circle cx="35.8" cy="30" r="2.6" fill="{INK}"/>'
        f'<path d="M30,36.6 V40.4 M34,36.6 V40.4" stroke="{INK}" stroke-width="1.5"/>', bg)

    shield = "M0,0 L13,4 V14 C13,21.6 8,26.4 0,29.4 C-8,26.4 -13,21.6 -13,14 V4 Z"
    defs = (bg + linear("r", [(0, "#ff9a8a", 1), (0.5, RED, 1), (1, "#b8241a", 1)])
            + linear("b", [(0, "#a8d8ff", 1), (0.5, BLUE, 1), (1, "#1a5cc0", 1)]))
    svg("mode_tdm", 64, 64, frame +
        f'<g transform="translate(21.5 15) rotate(-14) scale(0.92)"><path d="{shield}" fill="url(#r)" stroke="{INK}" stroke-width="2.6" stroke-linejoin="round"/>'
        '<path d="M-5,19 L-2,8 M0,20 L3,9 M5,18 L7.4,10.4" stroke="#ffffff" stroke-width="2.6" stroke-linecap="round"/></g>'
        f'<g transform="translate(42.5 17) rotate(14) scale(0.92)"><path d="{shield}" fill="url(#b)" stroke="{INK}" stroke-width="2.6" stroke-linejoin="round"/>'
        '<path d="M-6,13 L0,7.4 L6,13 M-6,20 L0,14.4 L6,20" stroke="#ffffff" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round" fill="none"/></g>', defs)

    # Gun Game: a pistol (side view) and gold level-up chevrons.
    pistol = "M10,30 H40 V36.4 H24.6 L22.6,48 H14.2 L16.4,36.4 H10 Z"
    defs = bg + linear("g", [(0, GOLD[0], 1), (0.5, GOLD[1], 1), (1, GOLD[2], 1)])
    svg("mode_gun", 64, 64, frame +
        inked(pistol, "#e9ecf2", width=3.4) +
        '<rect x="12" y="31.4" width="26" height="1.6" fill="#ffffff"/>'
        '<path d="M26,36.4 Q27,41 31,41 M38,36.4 V34" stroke="#14161b" stroke-width="1.4" fill="none"/>'
        f'<path d="M42,28 L50,18 L58,28 M42,40 L50,30 L58,40" stroke="{INK}" stroke-width="7.4" stroke-linecap="round" stroke-linejoin="round" fill="none"/>'
        '<path d="M42,28 L50,18 L58,28 M42,40 L50,30 L58,40" stroke="url(#g)" stroke-width="4.2" stroke-linecap="round" stroke-linejoin="round" fill="none"/>', defs)

    # King of the Hill: a gold crown on a green hill.
    defs = (bg + linear("h", [(0, "#8ae86a", 1), (1, "#2f8a3a", 1)])
            + linear("g", [(0, GOLD[0], 1), (0.45, GOLD[1], 1), (1, GOLD[2], 1)]))
    crown = "M20,32 V17 L26.4,23 L32,12.4 L37.6,23 L44,17 V32 Z"
    svg("mode_koth", 64, 64, frame +
        f'<path d="M5,54 C14,36 24,32 32,32 C40,32 50,36 59,54 Z" fill="url(#h)" stroke="{INK}" stroke-width="2.6" stroke-linejoin="round"/>'
        '<path d="M13,47 C19,39 25,37 30,36.4" stroke="#c8ffb0" stroke-width="1.6" fill="none" opacity="0.6" stroke-linecap="round"/>'
        f'<path d="{crown}" fill="url(#g)" stroke="{GOLD[3]}" stroke-width="2.6" stroke-linejoin="round"/>'
        f'<rect x="20" y="28" width="24" height="5" rx="1" fill="{GOLD[2]}" stroke="{GOLD[3]}" stroke-width="2"/>'
        f'<circle cx="32" cy="11.6" r="2.4" fill="{GOLD[1]}" stroke="{GOLD[3]}" stroke-width="1.5"/>'
        '<circle cx="32" cy="30.5" r="1.8" fill="#ff3a4a"/>', defs)


def award(name, light, mid, dark, glyph, extra_defs=""):
    """Award medallion, 64x64: ribbon tails, coloured rim, dark face, glyph."""
    defs = (linear("r", [(0, light, 1), (0.5, mid, 1), (1, dark, 1)])
            + radial("f", [(0, "#3a4252", 1), (1, "#161a21", 1)], cy="35%") + extra_defs)
    body = (f'<path d="M20,40 L13,61 L20.5,57.4 L25,63 L30,44 Z" fill="{dark}" stroke="{INK}" stroke-width="2" stroke-linejoin="round"/>'
            f'<path d="M44,40 L51,61 L43.5,57.4 L39,63 L34,44 Z" fill="{dark}" stroke="{INK}" stroke-width="2" stroke-linejoin="round"/>'
            f'<path d="M22,44.4 L17.4,58.6 M42,44.4 L46.6,58.6" stroke="{light}" stroke-width="1.4" opacity="0.6"/>'
            f'<circle cx="32" cy="28" r="25" fill="url(#r)" stroke="{INK}" stroke-width="2.4"/>'
            f'<circle cx="32" cy="28" r="19.6" fill="url(#f)" stroke="{INK}" stroke-width="1.6"/>'
            f'<path d="{arc_d(32, 28, 22.4, 200, 290)}" stroke="#ffffff" stroke-width="1.4" fill="none" opacity="0.45" stroke-linecap="round"/>'
            + glyph)
    svg(name, 64, 64, body, defs)


def awards():
    g = linear("g", [(0, GOLD[0], 1), (0.5, GOLD[1], 1), (1, GOLD[2], 1)])
    # MVP: gold trophy.
    cup = "M23,15 H41 V22 C41,29 37.4,32.6 34,33.4 V36.4 H37.4 V39.4 H26.6 V36.4 H30 V33.4 C26.6,32.6 23,29 23,22 Z"
    award("award_mvp", GOLD[0], GOLD[1], GOLD[2],
          f'<path d="M23.6,18 H18.6 C18.6,24.6 21.4,27 25,27.4 M40.4,18 H45.4 C45.4,24.6 42.6,27 39,27.4" stroke="{INK}" stroke-width="4.4" fill="none" stroke-linecap="round"/>'
          f'<path d="M23.6,18 H18.6 C18.6,24.6 21.4,27 25,27.4 M40.4,18 H45.4 C45.4,24.6 42.6,27 39,27.4" stroke="{GOLD[1]}" stroke-width="2" fill="none" stroke-linecap="round"/>'
          + inked(cup, "url(#g)", width=3) +
          f'<path d="{star_d(32, 22.6, 4.6, 2)}" fill="#ffffff"/>', g)
    # Sharpshooter: crosshair on a bullseye.
    award("award_sharpshooter", "#a8d8ff", BLUE, "#1a5cc0",
          '<circle cx="32" cy="28" r="12" fill="#ffffff" stroke="#14161b" stroke-width="1.6"/>'
          f'<circle cx="32" cy="28" r="8" fill="{RED}"/><circle cx="32" cy="28" r="4.4" fill="#ffffff"/><circle cx="32" cy="28" r="2" fill="{RED}"/>'
          '<path d="M32,9.6 V17 M32,39 V46.4 M13.6,28 H21 M43,28 H50.4" stroke="#14161b" stroke-width="4.4" stroke-linecap="round"/>'
          f'<path d="M32,10.4 V17 M32,39 V45.6 M14.4,28 H21 M43,28 H49.6" stroke="{BLUE}" stroke-width="2.2" stroke-linecap="round"/>')
    # Demolition: lit bomb.
    award("award_demolition", "#ffc08a", "#ff8a2a", "#c2500e",
          f'<circle cx="30" cy="31" r="10.6" fill="#2a2e36" stroke="{INK}" stroke-width="2"/>'
          '<circle cx="26.6" cy="27.4" r="3" fill="#ffffff" opacity="0.35"/>'
          f'<rect x="33" y="17.4" width="7" height="6" rx="1.4" fill="#5a606c" stroke="{INK}" stroke-width="1.6" transform="rotate(40 36.5 20.4)"/>'
          '<path d="M39,18 C41,15 43,15.6 44,13.6" stroke="#c9a46a" stroke-width="1.8" fill="none" stroke-linecap="round"/>'
          f'<path d="{star_d(44.6, 12.4, 5.4, 2.2, n=6)}" fill="#ffd84a" stroke="#c2500e" stroke-width="1"/>'
          '<circle cx="44.6" cy="12.4" r="1.6" fill="#ffffff"/>')
    # Survivor: heart with a pulse line.
    heart = "M32,42 C24,36.4 16.6,30.6 16.6,23.4 C16.6,18.6 20,15.4 24.2,15.4 C27.6,15.4 30.4,17.4 32,20.2 C33.6,17.4 36.4,15.4 39.8,15.4 C44,15.4 47.4,18.6 47.4,23.4 C47.4,30.6 40,36.4 32,42 Z"
    award("award_survivor", "#b8f5a8", "#5ee06a", "#258a3a",
          inked(heart, "#5ee06a", width=3) +
          '<path d="M17.6,27 H25 L27.6,22 L31,32.4 L34.2,24.4 L36,27 H46.4" stroke="#ffffff" stroke-width="2.2" fill="none" stroke-linejoin="round" stroke-linecap="round"/>')
    # Fearless: horned helmet (front view).
    helm = "M19.6,33 C19.6,24 25,18.4 32,18.4 C39,18.4 44.4,24 44.4,33 Z"
    award("award_fearless", "#ff9a8a", RED, "#b8241a",
          f'<path d="M21,27 C14.4,26 12,20 13.4,13.4 C15.6,18.4 18.6,20.4 23,20.6 Z" fill="#f2e6c8" stroke="{INK}" stroke-width="1.8" stroke-linejoin="round"/>'
          f'<path d="M43,27 C49.6,26 52,20 50.6,13.4 C48.4,18.4 45.4,20.4 41,20.6 Z" fill="#f2e6c8" stroke="{INK}" stroke-width="1.8" stroke-linejoin="round"/>'
          + inked(helm, "#b9c2ce", width=3) +
          f'<rect x="18" y="31.4" width="28" height="5" rx="1.6" fill="#c9a24a" stroke="{INK}" stroke-width="1.6"/>'
          f'<path d="M32,18.6 V36" stroke="#c9a24a" stroke-width="3.2"/>'
          '<path d="M25,24 C26,21.6 27.6,20.6 29,20.2" stroke="#ffffff" stroke-width="1.4" fill="none" opacity="0.7" stroke-linecap="round"/>')
    # Bounty: money bag with a dollar sign.
    bag = "M27,17 C25.4,15.2 26,13.4 28,13.4 H36 C38,13.4 38.6,15.2 37,17 C44,20.4 47,28 45.6,34 C44.6,38.4 40.6,40.6 32,40.6 C23.4,40.6 19.4,38.4 18.4,34 C17,28 20,20.4 27,17 Z"
    award("award_bounty", "#fff0a0", "#ffc93a", "#c2840e",
          inked(bag, "#c99a5a", width=3) +
          '<path d="M26.4,17.4 H37.6" stroke="#6a4a20" stroke-width="2.2" stroke-linecap="round"/>'
          '<path d="M36,24.4 C35,22.8 33.6,22.4 32,22.4 C29.6,22.4 28,23.6 28,25.4 C28,29.6 36.4,27.6 36.4,32 C36.4,34 34.6,35.2 32,35.2 C30,35.2 28.6,34.6 27.6,33 M32,20.4 V37.2" '
          'stroke="#3a2810" stroke-width="2.4" fill="none" stroke-linecap="round"/>')
    # Crates: a cracked crate with flying splinters.
    award("award_crates", "#e8c08a", "#c08850", "#7a4f26",
          f'<rect x="21" y="18" width="22" height="22" rx="2" fill="#c8924f" stroke="{INK}" stroke-width="2"/>'
          '<path d="M24,21 L40,37 M40,21 L24,37" stroke="#8a5a2b" stroke-width="3.4" stroke-linecap="round"/>'
          '<path d="M21,25.4 H43 M21,32.6 H43" stroke="#8a5a2b" stroke-width="1.2"/>'
          '<path d="M30,18 L33,25 L29.6,29 L34,34" stroke="#2a1708" stroke-width="1.8" fill="none" stroke-linecap="round" stroke-linejoin="round"/>'
          '<path d="M46,15 L50,12 M47.6,20 L52,19 M15,16 L19,19" stroke="#ffd8a0" stroke-width="2.2" stroke-linecap="round"/>')
    # Revenge: U-turn arrow onto a skull.
    award("award_revenge", "#e2b8ff", "#c46bff", "#7a2ac0",
          '<path d="M19.6,40 V24.6 C19.6,18.6 23.4,15 29,15 C34.6,15 38.4,18.6 38.4,24.6 V25" stroke="#14161b" stroke-width="7" fill="none" stroke-linecap="round"/>'
          '<path d="M19.6,40 V24.6 C19.6,18.6 23.4,15 29,15 C34.6,15 38.4,18.6 38.4,24.6 V25" stroke="#ffffff" stroke-width="3.6" fill="none" stroke-linecap="round"/>'
          f'<path d="M32.4,24 L38.4,31.4 L44.4,24 Z" fill="#ffffff" stroke="{INK}" stroke-width="2" stroke-linejoin="round"/>'
          f'<path d="M38.4,32.6 C34.8,32.6 33,35 33,37.6 C33,39.4 34,40.6 35,41.2 V43.6 H41.8 V41.2 C42.8,40.6 43.8,39.4 43.8,37.6 C43.8,35 42,32.6 38.4,32.6 Z" fill="#c46bff" stroke="{INK}" stroke-width="1.6" stroke-linejoin="round"/>'
          '<circle cx="36.5" cy="37.4" r="1.4" fill="#14161b"/><circle cx="40.3" cy="37.4" r="1.4" fill="#14161b"/>'
          '<path d="M37.4,41 V43.4 M39.4,41 V43.4" stroke="#14161b" stroke-width="0.9"/>')
    # Pacifist: peace sign.
    award("award_pacifist", "#d0fff0", "#8ff0c8", "#2aa878",
          '<circle cx="32" cy="28" r="12.6" fill="none" stroke="#14161b" stroke-width="6.4"/>'
          '<path d="M32,15.4 V40.6 M32,28.4 L23.4,37.2 M32,28.4 L40.6,37.2" stroke="#14161b" stroke-width="6.4" stroke-linecap="round"/>'
          '<circle cx="32" cy="28" r="12.6" fill="none" stroke="#ffffff" stroke-width="3.4"/>'
          '<path d="M32,15.4 V40.6 M32,28.4 L23.4,37.2 M32,28.4 L40.6,37.2" stroke="#ffffff" stroke-width="3.4" stroke-linecap="round"/>')
    # Tried: a smiley with a band-aid and a sweat drop.
    award("award_tried", "#ffc8e8", "#ff8fd0", "#c2408a",
          f'<circle cx="32" cy="29" r="12.4" fill="#ffd84a" stroke="{INK}" stroke-width="2"/>'
          '<circle cx="27.6" cy="27.4" r="1.7" fill="#14161b"/><circle cx="36.4" cy="27.4" r="1.7" fill="#14161b"/>'
          '<path d="M26.6,33 Q32,37.6 37.4,33" stroke="#14161b" stroke-width="1.8" fill="none" stroke-linecap="round"/>'
          f'<g transform="rotate(-30 29 20)"><rect x="22" y="17.6" width="14" height="5" rx="2.4" fill="#f0c8a0" stroke="{INK}" stroke-width="1.2"/>'
          '<rect x="27" y="17.6" width="4" height="5" fill="#d8a878"/></g>'
          f'<path d="M45,17 C46.8,20 47.6,21.6 47.6,22.8 C47.6,24.4 46.4,25.4 45,25.4 C43.6,25.4 42.4,24.4 42.4,22.8 C42.4,21.6 43.2,20 45,17 Z" fill="#7fd8ff" stroke="{INK}" stroke-width="1.2"/>')


def podium():
    defs = (linear("f", [(0, "#3e4658", 1), (1, "#232835", 1)])
            + linear("t", [(0, "#5a6378", 1), (1, "#465066", 1)])
            + linear("g1", [(0, GOLD[0], 1), (0.5, GOLD[1], 1), (1, GOLD[2], 1)])
            + linear("g2", [(0, "#ffffff", 1), (0.5, "#d0d6e0", 1), (1, "#8a94a6", 1)])
            + linear("g3", [(0, "#ffd0a0", 1), (0.5, "#d8894a", 1), (1, "#8e4f1e", 1)]))
    out = '<ellipse cx="120" cy="116" rx="116" ry="4" fill="#000000" opacity="0.35"/>'
    for x0, x1, top, digit, grad, trim in ((6, 84, 50, "2", "g2", "#c8d0dc"), (156, 234, 68, "3", "g3", "#d8894a"),
                                         (80, 160, 26, "1", "g1", GOLD[1])):
        out += (f'<path d="M{x0},{top + 8} L{x0 + 6},{top} H{x1 - 6} L{x1},{top + 8} Z" fill="url(#t)" stroke="{INK}" stroke-width="2" stroke-linejoin="round"/>'
                f'<rect x="{x0}" y="{top + 8}" width="{x1 - x0}" height="{114 - top - 8}" fill="url(#f)" stroke="{INK}" stroke-width="2"/>'
                f'<rect x="{x0 + 1}" y="{top + 9}" width="{x1 - x0 - 2}" height="4" fill="{trim}"/>'
                f'<rect x="{x0 + 1}" y="{top + 13}" width="{x1 - x0 - 2}" height="1.5" fill="#000000" opacity="0.3"/>')
        h = 34 if digit == "1" else 28
        w = text_width(digit, h)
        cx = (x0 + x1) / 2
        out += inked(text_d(digit, cx - w / 2, top + 22, h), f"url(#{grad})", width=4)
    svg("podium", 240, 120, out, defs)


def logo():
    word_l, word_r = "HARDL", "NE"
    h = 100
    gap = 12
    k = h / 100.0
    w_l = text_width(word_l, h, gap)
    w_r = text_width(word_r, h, gap)
    slash_w = 30
    total = w_l + gap + slash_w + gap + w_r
    x0 = (720 - total - 22.6) / 2  # centred incl. skew, outline and extrusion
    y0 = 30
    d_l = text_d(word_l, x0, y0, h, gap)
    xs = x0 + w_l + gap
    d_r = text_d(word_r, xs + slash_w + gap, y0, h, gap)
    letters = d_l + " " + d_r
    tilt = math.tan(math.radians(10))
    off = tilt * (y0 + h)  # keeps the baseline in place under the skew
    # The "I" is a red slash that overshoots the cap height; a crosshair ring
    # sits on it.
    slash = pts_d([(xs + 6, y0 + h + 14), (xs + slash_w + 6, y0 + h + 14), (xs + slash_w + 22, y0 - 16), (xs + 22, y0 - 16)])
    cy = y0 + h / 2 - 1
    cx = xs + slash_w / 2 + 14 - tilt * cy + off
    defs = (linear("w", [(0, "#ffffff", 1), (0.55, "#eef1f6", 1), (1, "#b9c1cf", 1)])
            + linear("r", [(0, "#ff8a6a", 1), (0.5, RED, 1), (1, "#c8261a", 1)], x2=1, y2=0)
            + linear("u", [(0, RED, 0), (0.2, RED, 1), (0.8, RED, 1), (1, RED, 0)], x2=1, y2=0))
    g_open = f'<g transform="translate({off:.2f} 0) skewX(-10)">'
    body = (
        # underline: a hard line running through the whole word
        f'<rect x="{x0 - 30}" y="{y0 + h + 10}" width="{total + 60}" height="5" fill="url(#u)"/>'
        + g_open +
        # extrusion, outline, face
        f'<path d="{letters}" transform="translate(5 7)" fill="#5a0f0a" stroke="#0b0c10" stroke-width="10" stroke-linejoin="round" fill-rule="evenodd"/>'
        f'<path d="{letters}" fill="#0b0c10" stroke="#0b0c10" stroke-width="10" stroke-linejoin="round" fill-rule="evenodd"/>'
        f'<path d="{letters}" fill="url(#w)" fill-rule="evenodd"/>'
        '</g>'
        # crosshair reticle over the letters, centred on the slash
        f'<circle cx="{cx:.2f}" cy="{cy}" r="47" fill="none" stroke="#0b0c10" stroke-width="10"/>'
        f'<path d="M{cx:.2f},{cy - 63} V{cy - 37} M{cx:.2f},{cy + 37} V{cy + 63} M{cx - 57:.2f},{cy} H{cx - 39:.2f} M{cx + 39:.2f},{cy} H{cx + 57:.2f}" '
        'stroke="#0b0c10" stroke-width="10" stroke-linecap="round"/>'
        f'<circle cx="{cx:.2f}" cy="{cy}" r="47" fill="none" stroke="{RED}" stroke-width="4.4"/>'
        f'<path d="M{cx:.2f},{cy - 61} V{cy - 39} M{cx:.2f},{cy + 39} V{cy + 61} M{cx - 55:.2f},{cy} H{cx - 41:.2f} M{cx + 41:.2f},{cy} H{cx + 55:.2f}" '
        f'stroke="{RED}" stroke-width="4.4" stroke-linecap="round"/>'
        + g_open +
        f'<path d="{slash}" transform="translate(5 7)" fill="#5a0f0a" stroke="#0b0c10" stroke-width="10" stroke-linejoin="round"/>'
        f'<path d="{slash}" fill="#0b0c10" stroke="#0b0c10" stroke-width="10" stroke-linejoin="round"/>'
        f'<path d="{slash}" fill="url(#r)"/>'
        f'<path d="{pts_d([(xs + 24, y0 - 10), (xs + 29, y0 - 10), (xs + 15, y0 + h + 8), (xs + 11, y0 + h + 8)])}" fill="#ffffff" opacity="0.3"/>'
        '</g>'
        f'<circle cx="{cx:.2f}" cy="{cy}" r="5.5" fill="#ffffff" stroke="#0b0c10" stroke-width="3"/>'
    )
    svg("logo", 720, 160, body, defs)


def emotes():
    bubble = ("M12,3 H36 C41,3 45,7 45,12 V28 C45,33 41,37 36,37 H21 L10.6,45.4 L12.6,37 H12 "
              "C7,37 3,33 3,28 V12 C3,7 7,3 12,3 Z")
    base = (f'<path d="{bubble}" fill="#000000" opacity="0.3" transform="translate(1.5 2)"/>'
            f'<path d="{bubble}" fill="#f6f7fb" stroke="{INK}" stroke-width="2.4" stroke-linejoin="round"/>'
            '<path d="M8,12 C8,9 10,7.6 12.6,7.6 H22" stroke="#ffffff" stroke-width="2" fill="none" stroke-linecap="round"/>')
    svg("emote_1", 48, 48, base +
        f'<path d="M21,9 H27 L26,25 H22 Z" fill="{RED}" stroke="{INK}" stroke-width="1.6" stroke-linejoin="round"/>'
        f'<circle cx="24" cy="30.4" r="3.2" fill="{RED}" stroke="{INK}" stroke-width="1.6"/>')
    gg = text_d("GG", 0, 0, 18, gap=14)
    w = text_width("GG", 18, gap=14)
    svg("emote_2", 48, 48, base +
        f'<g transform="translate({24 - w / 2:.2f} 11)">'
        + inked(gg, "#2a6fd6", ink="#0f2a5a", width=2.4) + '</g>')
    heart = ("M24,32.6 C18.4,28.6 12.6,24.4 12.6,18.4 C12.6,14.6 15.4,12 18.6,12 C21.2,12 23,13.6 24,15.6 "
             "C25,13.6 26.8,12 29.4,12 C32.6,12 35.4,14.6 35.4,18.4 C35.4,24.4 29.6,28.6 24,32.6 Z")
    svg("emote_3", 48, 48, base +
        inked(heart, "#ff4a6a", width=2.6) +
        '<path d="M16.4,17.6 C16.6,15.6 17.8,14.8 19.2,14.8" stroke="#ffffff" stroke-width="1.6" fill="none" stroke-linecap="round" opacity="0.85"/>')
    svg("emote_4", 48, 48, base +
        f'<circle cx="24" cy="20" r="12" fill="#ffd84a" stroke="{INK}" stroke-width="1.8"/>'
        '<path d="M16.6,17.4 L20.4,15.4 L16.6,13.4 M31.4,17.4 L27.6,15.4 L31.4,13.4" stroke="#14161b" stroke-width="1.8" fill="none" stroke-linecap="round" stroke-linejoin="round"/>'
        f'<path d="M16.4,21 H31.6 C31.6,26 28.4,29.4 24,29.4 C19.6,29.4 16.4,26 16.4,21 Z" fill="#5a1a1a" stroke="{INK}" stroke-width="1.5" stroke-linejoin="round"/>'
        '<path d="M19.6,26.6 C21.6,25 26.4,25 28.4,26.6 C27,28.4 25.6,29 24,29 C22.4,29 21,28.4 19.6,26.6 Z" fill="#ff6a7a"/>'
        '<path d="M10.8,19.6 C9.4,21.4 9,22.6 9.6,23.6 C10.2,24.4 11.4,24.4 12,23.6 C12.6,22.6 12,21.2 10.8,19.6 Z" fill="#7fd8ff" stroke="#14161b" stroke-width="0.9"/>'
        '<path d="M37.2,19.6 C38.6,21.4 39,22.6 38.4,23.6 C37.8,24.4 36.6,24.4 36,23.6 C35.4,22.6 36,21.2 37.2,19.6 Z" fill="#7fd8ff" stroke="#14161b" stroke-width="0.9"/>')


def hardline_art():
    weapons_hardline()
    projectiles()
    powerups()
    markers()
    hats()
    theme_lab()
    theme_motel()
    theme_yard()
    theme_void()
    world_tiles()
    mode_icons()
    awards()
    podium()
    logo()
    emotes()

# ===================== end of HARDLINE 2.0 ART =========================================


def props():
    rng = random.Random(7)
    # Wooden crate, 64x64.
    defs = linear("w", [(0, "#c8924f", 1), (1, "#9c6a34", 1)])
    planks = "".join(
        f'<rect x="6" y="{6 + i * 13}" width="52" height="12" fill="url(#w)" stroke="#6d4520" stroke-width="1"/>'
        for i in range(4)
    )
    grain = "".join(
        f'<path d="M{rng.randint(10, 30)},{y} q8,{rng.uniform(-1.5, 1.5):.1f} {rng.randint(14, 24)},0" '
        f'stroke="#8a5a2b" stroke-width="1" fill="none" opacity="0.6"/>'
        for y in (12, 25, 38, 51)
    )
    crate = (
        '<rect x="2" y="2" width="60" height="60" rx="4" fill="#5b3a1a"/>'
        + planks + grain +
        '<path d="M8,8 L56,56 M56,8 L8,56" stroke="#7b4f26" stroke-width="7" stroke-linecap="round"/>'
        '<path d="M8,8 L56,56 M56,8 L8,56" stroke="#b07a40" stroke-width="3" stroke-linecap="round"/>'
        '<rect x="2" y="2" width="60" height="60" rx="4" fill="none" stroke="#3b250f" stroke-width="3"/>'
        + "".join(f'<circle cx="{x}" cy="{y}" r="2" fill="#d9d2c0"/>' for x in (7, 57) for y in (7, 57))
    )
    svg("crate", 64, 64, crate, defs)
    # Damaged crate overlay (cracks), drawn over the crate when hp is low.
    cracks = (
        '<path d="M14,10 L24,26 L18,34 L30,50" stroke="#2a1708" stroke-width="2.5" fill="none" stroke-linecap="round"/>'
        '<path d="M50,16 L40,28 L46,38" stroke="#2a1708" stroke-width="2" fill="none" stroke-linecap="round"/>'
    )
    svg("crate_cracks", 64, 64, cracks)
    # Splinter particle.
    svg("splinter", 16, 6, '<rect x="0" y="1" width="16" height="4" rx="1.5" fill="#b07a40" stroke="#6d4520" stroke-width="1"/>')
    # Explosive barrel (top view), 56x56.
    defs = radial("r", [(0, "#ff6a4d", 1), (0.7, "#d23a22", 1), (1, "#8e1f10", 1)], cx="40%", cy="38%")
    barrel = (
        '<circle cx="28" cy="28" r="25" fill="url(#r)" stroke="#5a1209" stroke-width="2.5"/>'
        '<circle cx="28" cy="28" r="19" fill="none" stroke="#7d1a0d" stroke-width="2.5"/>'
        '<circle cx="28" cy="28" r="11" fill="#f4c21b" stroke="#7a5d00" stroke-width="1.5"/>'
        '<path d="M28,19.5 L36,33 L20,33 Z" fill="#1d1d1d"/>'
        '<rect x="27" y="23" width="2" height="5" fill="#f4c21b"/><rect x="27" y="29.5" width="2" height="2" fill="#f4c21b"/>'
        '<circle cx="40" cy="15" r="3.5" fill="#3a3a3a" stroke="#1d1d1d" stroke-width="1"/>'
        '<path d="M10,20 A20,20 0 0 1 22,8" stroke="#ffffff" stroke-width="3" fill="none" opacity="0.25" stroke-linecap="round"/>'
    )
    svg("barrel", 56, 56, barrel, defs)
    # Lamp post top (static light source).
    defs = radial("l", [(0, "#fffbe0", 1), (0.5, "#ffd76a", 1), (1, "#b8862a", 1)])
    svg("lamp", 28, 28,
        '<circle cx="14" cy="14" r="12" fill="#2b2f38" stroke="#14161b" stroke-width="2"/>'
        '<circle cx="14" cy="14" r="7" fill="url(#l)"/>', defs)


def world():
    rng = random.Random(3)
    # Floor: 256x256 tile, four 128 slabs with subtle variation and grit.
    slabs = ""
    shades = ["#2a2f38", "#2c313b", "#292e36", "#2d323c"]
    for i, (x, y) in enumerate([(0, 0), (128, 0), (0, 128), (128, 128)]):
        slabs += f'<rect x="{x}" y="{y}" width="128" height="128" fill="{shades[i]}"/>'
        slabs += f'<rect x="{x + 2}" y="{y + 2}" width="124" height="124" fill="none" stroke="#353b46" stroke-width="2"/>'
    grit = "".join(
        f'<circle cx="{rng.uniform(0, 256):.1f}" cy="{rng.uniform(0, 256):.1f}" r="{rng.uniform(0.6, 1.8):.1f}" '
        f'fill="{rng.choice(["#3a404c", "#23272e", "#404754"])}" opacity="{rng.uniform(0.4, 0.9):.2f}"/>'
        for _ in range(160)
    )
    stains = "".join(
        f'<path d="{blob(rng.uniform(20, 236), rng.uniform(20, 236), rng.uniform(8, 22), 9, 0.35, rng)}" '
        f'fill="#1f232a" opacity="0.35"/>'
        for _ in range(5)
    )
    grout = '<path d="M128,0 V256 M0,128 H256" stroke="#1c2026" stroke-width="3"/>'
    grout += '<path d="M0,1 H256 M1,0 V256" stroke="#1c2026" stroke-width="2"/>'
    svg("floor", 256, 256, slabs + stains + grit + grout)
    # Wall top texture, 64x64 repeatable.
    wall = '<rect width="64" height="64" fill="#4a5161"/>'
    wall += '<rect x="0" y="0" width="64" height="32" fill="#4e5566"/>'
    wall += '<path d="M0,32 H64 M32,0 V32 M16,32 V64 M48,32 V64" stroke="#3a404d" stroke-width="2"/>'
    wall += "".join(
        f'<circle cx="{rng.uniform(0, 64):.1f}" cy="{rng.uniform(0, 64):.1f}" r="{rng.uniform(0.5, 1.4):.1f}" fill="#5c6477" opacity="0.7"/>'
        for _ in range(24)
    )
    svg("wall", 64, 64, wall)


def pickups():
    defs = radial("p", [(0, "#ffffff", 0), (0.62, "#ffffff", 0), (0.72, "#ffffff", 0.9), (0.82, "#ffffff", 0.35), (1, "#ffffff", 0)])
    svg("pad", 96, 96, '<circle cx="48" cy="48" r="46" fill="url(#p)"/>'
        '<circle cx="48" cy="48" r="30" fill="#ffffff" opacity="0.07"/>', defs)
    svg("medkit", 36, 32,
        '<rect x="2" y="5" width="32" height="25" rx="5" fill="#f2f2f2" stroke="#9aa0a8" stroke-width="2"/>'
        '<rect x="12" y="1" width="12" height="6" rx="2" fill="none" stroke="#9aa0a8" stroke-width="2.5"/>'
        '<path d="M18,10 V25 M10.5,17.5 H25.5" stroke="#e23a3a" stroke-width="6" stroke-linecap="round"/>')
    defs = linear("a", [(0, "#7ec8ff", 1), (1, "#2a6fd6", 1)])
    svg("armor", 36, 40,
        '<path d="M18,2 L33,8 V20 C33,30 26,36 18,39 C10,36 3,30 3,20 V8 Z" fill="url(#a)" stroke="#123a7a" stroke-width="2.5"/>'
        '<path d="M18,8 L27,12 V20 C27,26 23,30 18,32 Z" fill="#ffffff" opacity="0.3"/>', defs)
    defs = radial("g", [(0, "#8fd46a", 1), (0.8, "#4d8a2f", 1), (1, "#2f5a1b", 1)], cx="38%", cy="38%")
    svg("grenade", 22, 22,
        '<circle cx="10" cy="12" r="8.5" fill="url(#g)" stroke="#1f3a12" stroke-width="1.5"/>'
        '<path d="M4,12 H16 M10,5 V19" stroke="#2f5a1b" stroke-width="1.2" opacity="0.7"/>'
        '<rect x="15" y="3" width="6" height="5" rx="1.5" fill="#9aa0a8" stroke="#4b5260" stroke-width="1"/>'
        '<circle cx="20" cy="3" r="2.2" fill="none" stroke="#c9ced6" stroke-width="1.3"/>', defs)


def fx():
    rng = random.Random(11)
    # Light texture for PointLight2D: soft radial falloff.
    defs = radial("l", [(0, "#ffffff", 1), (0.25, "#ffffff", 0.7), (0.6, "#ffffff", 0.22), (1, "#ffffff", 0)])
    svg("light", 256, 256, '<rect width="256" height="256" fill="url(#l)"/>', defs)
    defs = radial("d", [(0, "#ffffff", 1), (0.5, "#ffffff", 0.6), (1, "#ffffff", 0)])
    svg("soft_dot", 32, 32, '<rect width="32" height="32" fill="url(#d)"/>', defs)
    defs = linear("s", [(0, "#ffffff", 0), (0.6, "#fff6c8", 1), (1, "#ffffff", 1)], x1=0, y1=0, x2=1, y2=0)
    svg("spark", 24, 6, '<rect x="0" y="1" width="24" height="4" rx="2" fill="url(#s)"/>', defs)
    # Muzzle flash, origin at the left edge.
    pts = []
    for i in range(14):
        a = (i / 14 - 0.5) * 1.6
        r = 30 if i % 2 == 0 else 13
        pts.append((4 + math.cos(a) * r, 16 + math.sin(a) * r * 0.75))
    d = "M4,16 " + " ".join(f"L{x:.1f},{y:.1f}" for x, y in pts) + " Z"
    defs = radial("m", [(0, "#ffffff", 1), (0.35, "#fff2a8", 1), (1, "#ff9a1f", 0.85)], cx="10%", cy="50%", r="90%")
    svg("muzzle", 40, 32, f'<path d="{d}" fill="url(#m)"/><circle cx="6" cy="16" r="6" fill="#ffffff"/>', defs)
    # Decals.
    blood = "".join(
        f'<path d="{blob(rng.uniform(22, 42), rng.uniform(22, 42), rng.uniform(6, 13), 10, 0.4, rng)}" fill="#7a0f14" opacity="0.85"/>'
        for _ in range(4)
    )
    blood += "".join(
        f'<circle cx="{32 + math.cos(a) * rr:.1f}" cy="{32 + math.sin(a) * rr:.1f}" r="{rng.uniform(1.2, 3.2):.1f}" fill="#8c1218"/>'
        for a, rr in ((rng.uniform(0, math.tau), rng.uniform(16, 29)) for _ in range(12))
    )
    svg("blood", 64, 64, blood)
    defs = radial("c", [(0, "#000000", 0.85), (0.55, "#0b0b0b", 0.55), (1, "#000000", 0)])
    scorch = f'<path d="{blob(64, 64, 58, 16, 0.18, rng)}" fill="url(#c)"/>'
    scorch += "".join(
        f'<path d="M64,64 L{64 + math.cos(a) * rr:.1f},{64 + math.sin(a) * rr:.1f}" stroke="#000" stroke-width="{rng.uniform(1, 3):.1f}" opacity="0.35"/>'
        for a, rr in ((rng.uniform(0, math.tau), rng.uniform(30, 60)) for _ in range(14))
    )
    svg("scorch", 128, 128, scorch, defs)
    svg("bullet_hole", 12, 12, '<circle cx="6" cy="6" r="3.2" fill="#0d0f12" opacity="0.8"/><circle cx="6" cy="6" r="5" fill="none" stroke="#000" stroke-width="1" opacity="0.25"/>')
    # Smoke puff.
    defs = radial("k", [(0, "#ffffff", 0.9), (0.6, "#ffffff", 0.45), (1, "#ffffff", 0)])
    svg("smoke", 64, 64, f'<path d="{blob(32, 32, 26, 9, 0.2, rng)}" fill="url(#k)"/>', defs)
    # Shockwave ring.
    defs = radial("w", [(0, "#ffffff", 0), (0.78, "#ffffff", 0), (0.9, "#ffffff", 0.9), (1, "#ffffff", 0)])
    svg("ring", 128, 128, '<circle cx="64" cy="64" r="64" fill="url(#w)"/>', defs)


def ui():
    svg("crosshair", 32, 32,
        '<circle cx="16" cy="16" r="9" fill="none" stroke="#000" stroke-width="4" opacity="0.5"/>'
        '<circle cx="16" cy="16" r="9" fill="none" stroke="#ffffff" stroke-width="2"/>'
        '<path d="M16,1 V8 M16,24 V31 M1,16 H8 M24,16 H31" stroke="#000" stroke-width="4" opacity="0.5"/>'
        '<path d="M16,2 V8 M16,24 V30 M2,16 H8 M24,16 H30" stroke="#ffffff" stroke-width="2"/>'
        '<circle cx="16" cy="16" r="1.5" fill="#ff5a5a"/>')
    svg("hitmarker", 32, 32,
        '<path d="M6,6 L12,12 M26,6 L20,12 M6,26 L12,20 M26,26 L20,20" stroke="#ffffff" stroke-width="3" stroke-linecap="round"/>')
    svg("skull", 24, 24,
        '<path d="M12,2 C6,2 3,6 3,11 C3,14 5,16 7,17 V21 H17 V17 C19,16 21,14 21,11 C21,6 18,2 12,2 Z" fill="#f2f2f2"/>'
        '<circle cx="8.5" cy="11" r="2.6" fill="#1b1d22"/><circle cx="15.5" cy="11" r="2.6" fill="#1b1d22"/>'
        '<path d="M10,18 V21 M14,18 V21" stroke="#1b1d22" stroke-width="1.4"/>')
    # App icon (also icon.svg): the logo's mark, the red slash of the I under
    # the crosshair ring, on the menu's dark slate.
    defs = (radial("i", [(0, "#262c38", 1), (1, "#0c0f15", 1)], cy="38%", r="70%")
            + linear("ir", [(0, "#ff8a6a", 1), (0.5, RED, 1), (1, "#c8261a", 1)], x2=1, y2=0))
    slash = pts_d([(46, 112), (70, 112), (84, 16), (60, 16)])
    shine = pts_d([(66, 22), (70, 22), (58, 106), (54, 106)])
    svg("icon_game", 128, 128,
        '<rect width="128" height="128" rx="26" fill="url(#i)"/>'
        '<rect x="1.5" y="1.5" width="125" height="125" rx="25" fill="none" stroke="#ffffff" stroke-opacity="0.07" stroke-width="3"/>'
        # ring and ticks, dark under red
        '<circle cx="65" cy="64" r="36" fill="none" stroke="#0b0c10" stroke-width="11"/>'
        '<path d="M65,10 V34 M65,94 V118 M11,64 H35 M95,64 H119" stroke="#0b0c10" stroke-width="11" stroke-linecap="round"/>'
        f'<circle cx="65" cy="64" r="36" fill="none" stroke="{RED}" stroke-width="5.5"/>'
        f'<path d="M65,12 V34 M65,94 V116 M13,64 H35 M95,64 H117" stroke="{RED}" stroke-width="5.5" stroke-linecap="round"/>'
        # the slash: extrusion, outline, face, shine
        f'<path d="{slash}" transform="translate(4 5)" fill="#5a0f0a" stroke="#0b0c10" stroke-width="8" stroke-linejoin="round"/>'
        f'<path d="{slash}" fill="#0b0c10" stroke="#0b0c10" stroke-width="8" stroke-linejoin="round"/>'
        f'<path d="{slash}" fill="url(#ir)"/>'
        f'<path d="{shine}" fill="#ffffff" opacity="0.35"/>'
        '<circle cx="65" cy="64" r="6" fill="#ffffff" stroke="#0b0c10" stroke-width="3"/>', defs)


# --- Game feel (juice) ------------------------------------------------------
# Cosmetic sprites for scripts/game/juice.gd and the HUD feedback. Tintable
# ones are white so `modulate` gives them a player's colour.

def juice():
    rng = random.Random(23)
    # Shell casings (brass, and a red shotgun shell), seen from above.
    svg("casing", 10, 5,
        '<rect x="0.5" y="0.5" width="9" height="4" rx="1.6" fill="#e0b85c" stroke="#6e5016" stroke-width="1"/>'
        '<rect x="7" y="0.5" width="2.5" height="4" rx="1" fill="#a9822e"/>')
    svg("shell", 14, 6,
        '<rect x="0.5" y="0.5" width="13" height="5" rx="2" fill="#c43b2c" stroke="#5a170f" stroke-width="1"/>'
        '<rect x="0.5" y="0.5" width="4" height="5" rx="1" fill="#e0b85c" stroke="#6e5016" stroke-width="1"/>')
    # Confetti chip and a chunky gib, both tinted with the victim's colour.
    svg("confetti", 10, 6, '<rect x="0.5" y="0.5" width="9" height="5" rx="1" fill="#ffffff"/>')
    svg("gib", 16, 16, f'<path d="{blob(8, 8, 6, 7, 0.35, rng)}" fill="#ffffff" stroke="#9a9a9a" stroke-width="1"/>')
    # Paint splat left where a player fell (tinted with the killer's colour).
    splat = f'<path d="{blob(64, 64, 30, 14, 0.38, rng)}" fill="#ffffff"/>'
    for _ in range(14):
        a = rng.uniform(0, math.tau)
        d = rng.uniform(34, 58)
        splat += f'<circle cx="{64 + math.cos(a) * d:.1f}" cy="{64 + math.sin(a) * d:.1f}" r="{rng.uniform(2, 6.5):.1f}" fill="#ffffff"/>'
    for _ in range(6):
        a = rng.uniform(0, math.tau)
        splat += (f'<path d="M{64 + math.cos(a) * 24:.1f},{64 + math.sin(a) * 24:.1f} '
                  f'L{64 + math.cos(a) * rng.uniform(40, 52):.1f},{64 + math.sin(a) * rng.uniform(40, 52):.1f}" '
                  f'stroke="#ffffff" stroke-width="{rng.uniform(3, 6):.1f}" stroke-linecap="round"/>')
    svg("splat", 128, 128, splat)
    # Ring at each player's feet, and the local player's aim chevron.
    svg("foot_ring", 64, 64,
        '<circle cx="32" cy="32" r="27" fill="none" stroke="#000000" stroke-width="6" opacity="0.35"/>'
        '<circle cx="32" cy="32" r="27" fill="none" stroke="#ffffff" stroke-width="3"/>')
    svg("aim_arrow", 16, 16, '<path d="M3,2 L14,8 L3,14 L6,8 Z" fill="#ffffff" stroke="#000000" stroke-width="1" stroke-opacity="0.4"/>')
    # Bright disc: the one-frame muzzle circle, spawn and hitstop flashes.
    defs = radial("f", [(0, "#ffffff", 1), (0.55, "#ffffff", 1), (0.75, "#ffffff", 0.5), (1, "#ffffff", 0)])
    svg("flash_disc", 64, 64, '<circle cx="32" cy="32" r="32" fill="url(#f)"/>', defs)
    # HUD: wedge pointing (+X) toward whoever hit you.
    defs = linear("dd", [(0, "#ff3b30", 0), (0.3, "#ff3b30", 0.9), (0.7, "#ff3b30", 0.9), (1, "#ff3b30", 0)])
    svg("damage_dir", 48, 120,
        '<path d="M3,4 Q46,60 3,116 L17,116 Q36,60 17,4 Z" fill="url(#dd)" stroke="#3a0000" stroke-width="1" stroke-opacity="0.5"/>'
        '<path d="M31,48 L45,60 L31,72 Z" fill="#ff7a6a" stroke="#3a0000" stroke-width="1" stroke-opacity="0.5"/>', defs)


def main():
    os.makedirs(OUT, exist_ok=True)
    player()
    guns()
    hardline_art()  # Hardline 2.0 art section
    props()
    world()
    pickups()
    fx()
    ui()
    juice()
    # Project icon at the root as well.
    with open(os.path.join(OUT, "icon_game.svg")) as f:
        icon = f.read()
    with open(os.path.join(OUT, "..", "..", "icon.svg"), "w") as f:
        f.write(icon)
    print("sprites written to", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
