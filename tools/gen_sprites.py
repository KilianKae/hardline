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


def gun(name, w, h, parts):
    """Writes the held gun (with hands) and a hand-less pickup item."""
    svg(name, w, h, parts)
    import re
    bare = re.sub(r'<circle [^>]*fill="%s"[^>]*/>' % SKIN, "", parts)
    svg(name.replace("gun_", "item_"), w, h, bare)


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
    gun("gun_rifle", 76, 24,
        f'<rect x="4" y="8" width="18" height="9" rx="3" fill="{METAL_LO}"/>'
        f'<rect x="18" y="9" width="54" height="6" rx="2" fill="{METAL}" stroke="{METAL_LO}" stroke-width="1.2"/>'
        f'<rect x="30" y="4" width="16" height="5" rx="2" fill="#15171c"/>'
        f'<circle cx="46" cy="6.5" r="2.2" fill="#7fd8ff"/>'
        f'<rect x="20" y="10" width="46" height="2" fill="{METAL_HI}"/>'
        + hand(14, 12, 5.5) + hand(44, 13, 5))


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
    defs = radial("i", [(0, "#3a4252", 1), (1, "#161a21", 1)])
    svg("icon_game", 128, 128,
        '<rect width="128" height="128" rx="24" fill="url(#i)"/>'
        '<circle cx="64" cy="64" r="34" fill="none" stroke="#ff5a4a" stroke-width="8"/>'
        '<path d="M64,14 V44 M64,84 V114 M14,64 H44 M84,64 H114" stroke="#ffffff" stroke-width="8" stroke-linecap="round"/>'
        '<circle cx="64" cy="64" r="7" fill="#ffd34a"/>', defs)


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
