#!/usr/bin/env python3
"""Builds every Hardline map into maps/<id>.txt and validates it.

Run from the project root:  python3 tools/gen_map.py [map ids...]

Each map is one function: it draws a quadrant or a half as ASCII, mirrors
it (symmetric construction: both axes, x only, or 180 degree rotation),
then applies per-cell overrides for the few things that exist once (power
pads, the centre rifle). The validator fails loudly (exit code 1) on an
open border, unknown tiles, unreachable floor, too few spawns, spawns that
see each other, broken symmetry, 1-tile corridors, bad teleporter or jump
pad links and missing pads or metadata, and prints a per-map report
(sightlines, walkable ratio, lamp coverage, spawn distances).

Legend (DESIGN.md "Map files"):
  #  wall               .  floor             @  spawn (any team)    1/2  red/blue team spawn
  C  crate              B  barrel            L  lamp
  m  smg  s shotgun  r sniper  b burst  n grenade launcher   h health  a armor  g grenades
  P  power weapon pad   U  power-up pad
  _  low cover (blocks walking, not shots or sight)    ~  pit (blocks walking, not shots or sight)
  T  teleporter (paired in reading order: 1st<->2nd, 3rd<->4th)
  J  jump pad (launches to the nearest j)    j  jump landing
  Z  hill zone tile (each 4-connected group of Z is one zone)
Metadata lines first: "; name: Reactor", "; players: 4-8", "; modes: ffa,tdm,gun,koth",
"; theme: lab", "; ambient: #7b84a0", "; lamp: #ffd89c" (or four colours, one per
quadrant: top-left, top-right, bottom-left, bottom-right).
"""
import math
import os
import sys
from collections import deque

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
MAP_DIR = os.path.join(ROOT, "maps")

BLOCK = "#_~"                 # not walkable
SPAWNS = "@12"
PICKUPS = "msrbnhag"
LEGAL = set("#.@12CBLmsrbnhagPU_~TJjZ")
SWAP_TEAMS = str.maketrans("12", "21")
THEMES = ("foundry", "lab", "motel", "yard", "void")
MODES = ("ffa", "tdm", "gun", "koth")

# Validator limits (docs/research/map_design.md).
SPAWN_SIGHT = 10.0          # no spawn sees another within this many tiles
SIGHT_H, SIGHT_V = 10, 6    # open lines longer than this are reported
LAMP_REACH = 5.5            # tiles a lamp lights (with line of sight)
MIN_TELEPORT_GAP = 6.0      # tiles between paired teleporters (clients snap jumps)
JUMP_RANGE = (3.0, 12.0)    # tiles from a jump pad to its landing
MIN_HILLS = 3


# --- Construction helpers ------------------------------------------------------

def mirror_x(half):
    """Left half -> full width; the right half swaps team spawns."""
    return [row + row[::-1].translate(SWAP_TEAMS) for row in half]


def mirror_y(top, swap=False):
    bottom = [r.translate(SWAP_TEAMS) if swap else r for r in top[::-1]]
    return top + bottom


def rot180(half):
    """Left half -> full width, the right half is the left rotated 180 degrees."""
    h = len(half)
    return [half[y] + half[h - 1 - y][::-1].translate(SWAP_TEAMS) for y in range(h)]


class Grid:
    def __init__(self, rows):
        self.cells = [list(r) for r in rows]
        self.h = len(self.cells)
        self.w = len(self.cells[0])
        for r in self.cells:
            assert len(r) == self.w, "ragged row: %r" % "".join(r)

    @staticmethod
    def blank(w, h, fill="."):
        return Grid([fill * w for _ in range(h)])

    def put(self, x, y, c):
        self.cells[y][x] = c

    def rect(self, x0, y0, x1, y1, c):
        """Fills the inclusive rectangle x0..x1, y0..y1."""
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.cells[y][x] = c

    def border(self):
        self.rect(0, 0, self.w - 1, 0, "#")
        self.rect(0, self.h - 1, self.w - 1, self.h - 1, "#")
        self.rect(0, 0, 0, self.h - 1, "#")
        self.rect(self.w - 1, 0, self.w - 1, self.h - 1, "#")

    def items(self, spec):
        """spec: "c x,y x,y; c x,y" puts single characters."""
        for part in spec.split(";"):
            part = part.split()
            if not part:
                continue
            for xy in part[1:]:
                x, y = (int(v) for v in xy.split(","))
                self.cells[y][x] = part[0]

    def get(self, x, y):
        return self.cells[y][x]

    def rows(self):
        return ["".join(r) for r in self.cells]


# --- Maps ----------------------------------------------------------------------

def arena():
    """Foundry: the original map (one quadrant mirrored four ways), spawns spread
    out so none sees another, a power weapon and a power-up pad at the centre."""
    q = [
        "####################",
        "#1...L...#..1..L...Z",
        "#..CC....#....g....Z",
        "#..C...B.#..........",
        "#........###..##....",
        "##..h..........#....",
        "#......##......#.C..",
        "#..L...#1.a....B....",
        "#1.....#...........L",
        "###..###..C...###...",
        "#.........m.........",
        "#..s...........L....",
        "#......B....##ZZ....",
    ]
    g = Grid(mirror_y(mirror_x(q)))
    W, H = g.w, g.h
    for x in (19, 20):
        for y in (12, 13):
            g.put(x, y, ".")
    g.put(19, 12, "r")         # the centre rifle stays
    g.put(20, 13, "P")         # power weapon pad beside it
    # Armour on one diagonal (two total), grenade launchers on the other.
    g.put(W - 1 - 10, 7, "n")
    g.put(10, H - 1 - 7, "n")
    # A burst rifle in the north and south halls, between their two spawns.
    g.put(19, 3, "b")
    g.put(20, H - 1 - 3, "b")
    # Power-up pad in the open north hall, beside its lamp.
    g.put(19, 8, "U")
    return g, dict(name="Foundry", players="4-8", modes="ffa,tdm,gun,koth", theme="foundry",
                   ambient="#757d99", lamp="#ffdb9e"), "mirror_xy"


def chasm():
    """Chasm: islands over a void (180 degree rotation). Red holds the west
    shore, blue the east; each shore is walled with three openings. 2-wide
    bridges link the shore to its corner islands, those to the north and
    south islands, and those to the centre island (main hill, rocket
    launcher). A jump pad in each shore flies onto the centre island. The
    void blocks walking, never sight or shots, so pylons rise out of it to
    break the longest lines."""
    H = 28
    h = Grid.blank(22, H, "~")
    h.rect(0, 0, 21, 0, "#")
    h.rect(0, H - 1, 21, H - 1, "#")
    h.rect(0, 0, 0, H - 1, "#")
    # West shore: a front wall with three openings, two dividers.
    h.rect(1, 1, 6, 26, ".")
    for y0, y1 in ((1, 4), (9, 11), (16, 18), (23, 26)):
        h.rect(6, y0, 6, y1, "#")
    h.rect(1, 9, 3, 9, "#")
    h.rect(1, 18, 3, 18, "#")
    h.rect(1, 1, 2, 1, "#")
    h.rect(1, 26, 2, 26, "#")
    h.rect(3, 4, 3, 5, "#")
    h.rect(3, 22, 3, 23, "#")
    # Corner islands with a ruin each, bridged to the shore.
    h.rect(9, 1, 14, 8, ".")
    h.rect(7, 6, 8, 7, ".")
    h.rect(9, 19, 14, 26, ".")
    h.rect(7, 20, 8, 21, ".")
    h.rect(11, 3, 12, 4, "#")
    h.rect(11, 23, 12, 24, "#")
    # North / south islands (their east halves come from the rotation): a
    # wall splits the top, bridges from the corner islands, a bridge down
    # to the centre island.
    h.rect(18, 1, 21, 5, ".")
    h.rect(21, 1, 21, 3, "#")
    h.rect(15, 2, 17, 3, ".")
    h.rect(18, 22, 21, 26, ".")
    h.rect(21, 24, 21, 26, "#")
    h.rect(15, 24, 17, 25, ".")
    h.rect(20, 6, 21, 9, ".")
    # Centre island: pillars, crates screening the hill, low rails.
    h.rect(15, 10, 21, 17, ".")
    h.rect(17, 12, 18, 12, "#")
    h.rect(17, 15, 18, 15, "#")
    h.rect(1, 13, 2, 14, "#")
    # Pylons in the void (never on rows 13-14: the jump flights).
    h.rect(16, 4, 16, 8, "#")
    h.rect(16, 19, 16, 23, "#")
    h.rect(10, 12, 10, 12, "#")
    h.rect(10, 15, 10, 15, "#")
    # Jump pad from the shore onto the centre island.
    h.items("J 5,13; j 16,13")
    # Hill zones: centre, north and south islands.
    h.rect(20, 12, 21, 15, "Z")
    h.rect(19, 4, 21, 5, "Z")
    h.rect(19, 22, 21, 23, "Z")
    # Lamps, spawns and pickups.
    h.items("L 5,1 5,10 5,17 5,26 13,1 13,26 18,1 15,10 19,26")
    h.items("1 4,8 1,16 3,21 3,1 2,25 1,11 12,1 13,23")
    h.items("C 19,13 19,14; B 14,12")
    h.items("m 2,11; s 4,1; h 1,20; g 4,26; r 14,8; b 10,26; a 18,26")
    g = Grid(rot180(h.rows()))
    g.put(21, 13, "P")
    g.put(22, 14, ".")
    g.put(21, 4, "U")
    g.put(22, 23, "n")
    return g, dict(name="Chasm", players="6-8", modes="koth,tdm,ffa,gun", theme="void",
                   ambient="#5c5880", lamp="#b9a4ff"), "rot180"


def reactor():
    """Reactor: a walled core (four doors, power weapon and power-up pads)
    inside a 3-wide ring with gaps; four L-shaped corner yards joined by
    teleporters (west to east); rooms between them; a lamp colour per
    quadrant. Mirrored on both axes."""
    q = Grid([
        "####################",
        "#..................#",
        "#..................#",
        "#........#.........#",
        "#........#####..####",
        "#....######.........",
        "#....######.........",
        "#....######.........",
        "#....######...#####.",
        "###...........#.....",
        "#.............#.....",
        "#.........#...#.....",
        "#.........#.........",
    ])
    q.rect(13, 1, 13, 1, "#")
    q.rect(1, 12, 4, 12, "#")
    q.rect(17, 11, 18, 11, "_")
    q.items("T 3,3")
    q.items("Z 6,11 7,11 6,12 7,12; Z 16,2 17,2 16,3 17,3")
    q.items("L 6,1 1,6 12,6 16,9 11,1 9,12")
    q.items("1 4,6 7,1 1,10 15,1")
    q.items("s 8,4; g 18,3; h 4,11; a 12,11; m 8,9; b 11,5")
    g = Grid(mirror_y(mirror_x(q.rows())))
    g.put(19, 12, "P")
    g.put(20, 13, "U")
    # Sniper rifles in the north rooms, grenade launchers in the south ones.
    g.items("r 18,1 21,1; n 18,24 21,24")
    return g, dict(name="Reactor", players="4-8", modes="ffa,tdm,gun,koth", theme="lab", ambient="#6f7a96",
                   lamp="#9fd8ff,#ffd29a,#c4a4ff,#9effc0"), "mirror_xy"


def blackout():
    """Blackout: a central hall between two bands of three dark rooms, a lamp
    in each; doors and crate windows (see through, shoot through only once
    broken); the shotgun in the hall centre, the power weapon in the north
    middle room, the power-up pad in the south one. 180 degree rotation."""
    h = Grid([
        "###############",
        "#.............#",
        "#.............#",
        "#...##...#.....",
        "#...##...#.....",
        "#........#.....",
        "#........#.....",
        "###..##CC##..##",
        "#..........#...",
        "#..........#...",
        "#......##......",
        "#....#.........",
        "#....#.........",
        "######..#####..",
        "#........#.....",
        "#.........##...",
        "#...##...#.....",
        "#...##...#.....",
        "#........C.....",
        "#........C....#",
        "###############",
    ])
    h.items("L 6,1 12,1 7,9 6,19 12,19")
    h.items("Z 2,2 3,2 2,3 3,3")
    h.items("Z 13,9 14,9 13,10 14,10 13,11 14,11")
    h.items("1 7,1 1,6 1,14 10,19")
    h.items("m 1,4; h 8,5; a 3,8; g 9,12; b 7,17; n 12,17; h 4,14")
    h.items("P 13,3")
    g = Grid(rot180(h.rows()))
    g.put(16, 17, "U")
    g.put(14, 10, "s")
    g.put(15, 10, ".")
    return g, dict(name="Blackout", players="2-4", modes="ffa,tdm,gun,koth", theme="motel", ambient="#4d4658",
                   lamp="#ffb27a"), "rot180"


def yard():
    """Freight Yard: red base west, blue base east (mirrored on x), each with
    three doors onto three lanes: the warehouse (north, shelves as wall
    stubs, health), the yard (middle, a crate vault hiding the power
    weapon: shoot it open and the lane becomes the sniper line) and the dock
    (south, low cover along the water, armour). Sodium lamps."""
    H = 24
    h = Grid.blank(22, H)
    h.rect(0, 0, 21, 0, "#")
    h.rect(0, H - 1, 21, H - 1, "#")
    h.rect(0, 0, 0, H - 1, "#")
    # Base: east wall with three doors, two inner walls with offset gaps.
    h.rect(8, 1, 8, 22, "#")
    for y0 in (4, 11, 18):
        h.rect(8, y0, 8, y0 + 1, ".")
    h.rect(1, 8, 7, 8, "#")
    h.rect(1, 15, 7, 15, "#")
    h.rect(5, 8, 6, 8, ".")
    h.rect(2, 15, 3, 15, ".")
    h.rect(3, 4, 4, 4, "#")
    h.rect(3, 19, 4, 19, "#")
    h.rect(3, 11, 3, 12, "#")
    # Lane walls with gaps.
    h.rect(9, 8, 21, 8, "#")
    h.rect(9, 15, 21, 15, "#")
    h.rect(12, 8, 13, 8, ".")
    h.rect(18, 15, 19, 15, ".")
    # Warehouse: shelves.
    h.rect(12, 1, 13, 4, "#")
    h.rect(17, 5, 18, 7, "#")
    h.rect(21, 1, 21, 2, "#")
    # Yard: a gate of stubs, scattered crates, the crate vault (power weapon).
    h.rect(14, 9, 14, 10, "#")
    h.rect(14, 13, 14, 14, "#")
    h.rect(20, 10, 21, 10, "C")
    h.rect(20, 13, 21, 13, "C")
    h.rect(20, 11, 20, 12, "C")
    h.items("C 11,13 17,10; B 10,9")
    # Dock: a container, stubs and low cover along the water.
    h.rect(9, 21, 21, 22, "~")
    h.rect(13, 18, 14, 20, "#")
    h.rect(11, 16, 11, 17, "#")
    h.rect(17, 18, 18, 18, "_")
    h.rect(21, 18, 21, 18, "_")
    # Hill zones: warehouse, around the vault, dock.
    h.rect(20, 4, 21, 5, "Z")
    h.rect(19, 9, 19, 14, "Z")
    h.rect(20, 9, 21, 9, "Z")
    h.rect(20, 14, 21, 14, "Z")
    h.rect(20, 19, 21, 20, "Z")
    h.items("L 4,1 1,11 4,22 10,1 16,7 10,10 16,12 9,20 16,16 15,4")
    h.items("1 1,1 1,5 6,1 1,10 1,13 4,14 1,17 1,22")
    h.items("h 20,7; m 10,5; s 15,1; b 10,14; g 17,9; r 7,12; a 19,16; n 12,20")
    g = Grid(mirror_x(h.rows()))
    g.put(21, 11, "P")
    g.put(22, 19, "U")
    g.put(21, 19, ".")
    return g, dict(name="Freight Yard", players="4-8", modes="tdm,koth", theme="yard", ambient="#6b6658",
                   lamp="#ffb54d"), "mirror_x"


MAPS = [
    ("arena", arena),
    ("reactor", reactor),
    ("blackout", blackout),
    ("yard", yard),
    ("chasm", chasm),
]


# --- Validation ----------------------------------------------------------------

def parse_meta(meta):
    out = {}
    lo, _, hi = meta["players"].partition("-")
    out["min_players"] = int(lo)
    out["max_players"] = int(hi or lo)
    out["modes"] = [m.strip() for m in meta["modes"].split(",")]
    return out


def bresenham(x0, y0, x1, y1):
    pts = []
    dx, dy = abs(x1 - x0), -abs(y1 - y0)
    sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
    err = dx + dy
    while True:
        pts.append((x0, y0))
        if x0 == x1 and y0 == y1:
            return pts
        e2 = 2 * err
        if e2 >= dy:
            err += dy
            x0 += sx
        if e2 <= dx:
            err += dx
            y0 += sy


class Check:
    def __init__(self, map_id, g, meta, sym):
        self.id = map_id
        self.g = g
        self.meta = meta
        self.sym = sym
        self.errors = []
        self.warnings = []
        self.lines = []
        self.W, self.H = g.w, g.h

    def err(self, msg):
        self.errors.append(msg)

    def warn(self, msg):
        self.warnings.append(msg)

    def info(self, msg):
        self.lines.append(msg)

    def c(self, x, y):
        if 0 <= x < self.W and 0 <= y < self.H:
            return self.g.cells[y][x]
        return "#"

    def walkable(self, x, y):
        return self.c(x, y) not in BLOCK

    def wall(self, x, y):
        return self.c(x, y) == "#"

    def find(self, chars):
        return [(x, y) for y in range(self.H) for x in range(self.W) if self.g.cells[y][x] in chars]

    def sees(self, a, b):
        """Bresenham over walls, both ways (it is not symmetric): seen if either line is clear."""
        return any(not any(self.wall(x, y) for x, y in bresenham(p[0], p[1], q[0], q[1])[1:-1])
                   for p, q in ((a, b), (b, a)))

    # --- Graph -----------------------------------------------------------------

    def build_links(self):
        self.links = {}  # tile -> [tile] extra one-way edges
        tps = self.find("T")
        if len(tps) % 2:
            self.err("odd number of teleporters (%d): every T needs a partner" % len(tps))
        self.tele_pairs = []
        for i in range(0, len(tps) - 1, 2):
            a, b = tps[i], tps[i + 1]
            self.tele_pairs.append((a, b))
            self.links.setdefault(a, []).append(b)
            self.links.setdefault(b, []).append(a)
            gap = math.dist(a, b)
            if gap < MIN_TELEPORT_GAP:
                self.err("teleporters %s and %s only %.1f tiles apart" % (a, b, gap))
            for t in (a, b):
                if not any(self.walkable(t[0] + dx, t[1] + dy) and self.c(t[0] + dx, t[1] + dy) not in "CBTJ"
                           for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    self.err("teleporter %s has no open side to exit on" % (t,))
        lands = self.find("j")
        self.jumps = []
        for p in self.find("J"):
            if not lands:
                self.err("jump pad %s has no landing" % (p,))
                continue
            best = min(lands, key=lambda q: (math.dist(p, q), q))
            self.jumps.append((p, best))
            self.links.setdefault(p, []).append(best)
            d = math.dist(p, best)
            if not JUMP_RANGE[0] <= d <= JUMP_RANGE[1]:
                self.err("jump %s -> %s is %.1f tiles (want %.0f-%.0f)" % (p, best, d, *JUMP_RANGE))
            if not self.flight_clear(p, best):
                self.err("jump %s -> %s flies through a wall" % (p, best))
        used = {b for _, b in self.jumps}
        for q in lands:
            if q not in used:
                self.err("landing %s has no jump pad" % (q,))

    def flight_clear(self, a, b):
        """The straight flight a -> b (player radius wide) touches no wall tile."""
        ax, ay = a[0] + 0.5, a[1] + 0.5
        bx, by = b[0] + 0.5, b[1] + 0.5
        steps = int(math.dist(a, b) * 8) + 1
        r = 18.0 / 64.0
        for i in range(steps + 1):
            t = i / steps
            x, y = ax + (bx - ax) * t, ay + (by - ay) * t
            for ox, oy in ((-r, -r), (r, -r), (-r, r), (r, r)):
                if self.wall(int(math.floor(x + ox)), int(math.floor(y + oy))):
                    return False
        return True

    def neighbours(self, t, blocked=None):
        x, y = t
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if self.walkable(*n) and n != blocked:
                yield n
        for n in self.links.get(t, ()):
            if n != blocked:
                yield n

    def bfs(self, start, blocked=None, reverse=False):
        dist = {start: 0}
        q = deque([start])
        edges = self.reverse_edges if reverse else None
        while q:
            t = q.popleft()
            nxt = edges.get(t, ()) if reverse else self.neighbours(t, blocked)
            for n in nxt:
                if n not in dist and n != blocked:
                    dist[n] = dist[t] + 1
                    q.append(n)
        return dist

    def build_reverse(self):
        self.reverse_edges = {}
        for t in self.floor:
            for n in self.neighbours(t):
                self.reverse_edges.setdefault(n, []).append(t)

    # --- Checks ----------------------------------------------------------------

    def run(self):
        g, W, H = self.g, self.W, self.H
        for key in ("name", "players", "modes", "theme", "ambient", "lamp"):
            if key not in self.meta:
                self.err("missing metadata '%s'" % key)
        pm = parse_meta(self.meta)
        max_p = pm["max_players"]
        modes = pm["modes"]
        for m in modes:
            if m not in MODES:
                self.err("unknown mode %s" % m)
        if self.meta.get("theme") not in THEMES:
            self.err("unknown theme %s" % self.meta.get("theme"))
        bad = {c for r in g.cells for c in r if c not in LEGAL}
        if bad:
            self.err("unknown tiles %s" % "".join(sorted(bad)))
        for x in range(W):
            for y in (0, H - 1):
                if not self.wall(x, y):
                    self.err("border open at %d,%d" % (x, y))
        for y in range(H):
            for x in (0, W - 1):
                if not self.wall(x, y):
                    self.err("border open at %d,%d" % (x, y))
        self.floor = [(x, y) for y in range(H) for x in range(W) if self.walkable(x, y)]
        self.build_links()
        self.build_reverse()
        spawns = self.find(SPAWNS)
        # Reachability: every floor tile from every spawn, and back.
        floor_set = set(self.floor)
        for s in spawns:
            seen = self.bfs(s)
            missing = floor_set - set(seen)
            if missing:
                self.err("%d floor tiles unreachable from spawn %s, e.g. %s" % (len(missing), s, sorted(missing)[:4]))
                break
        if spawns:
            back = self.bfs(spawns[0], reverse=True)
            trapped = floor_set - set(back)
            if trapped:
                self.err("%d floor tiles cannot get back to the spawns, e.g. %s" % (len(trapped), sorted(trapped)[:4]))
        # Spawns.
        team = {c: len(self.find(c)) for c in SPAWNS}
        need = max(8, 2 * max_p)
        if len(spawns) < need:
            self.err("%d spawns, need >= %d (2x %d players, at least 8)" % (len(spawns), need, max_p))
        if team["1"] != team["2"]:
            self.err("team spawns unbalanced: %d red, %d blue" % (team["1"], team["2"]))
        for t in "12":
            if team[t] + team["@"] < max_p:
                self.err("team %s has %d spawns, need >= %d" % (t, team[t] + team["@"], max_p))
        ffa = any(m in ("ffa", "gun") for m in modes)
        for i, a in enumerate(spawns):
            for b in spawns[i + 1:]:
                ca, cb = self.c(*a), self.c(*b)
                if not ffa and ca == cb and ca != "@":
                    continue  # team-only map: team mates may see each other
                if math.dist(a, b) <= SPAWN_SIGHT and self.sees(a, b):
                    self.err("spawns %s and %s see each other (%.1f tiles)" % (a, b, math.dist(a, b)))
        no_back = [s for s in spawns if not any(self.wall(s[0] + dx, s[1] + dy)
                                                for dx in (-1, 0, 1) for dy in (-1, 0, 1))]
        if no_back:
            self.warn("spawns without a wall at their back: %s" % no_back)
        # Pads and zones.
        if len(self.find("P")) < 1:
            self.err("no power weapon pad P")
        if len(self.find("U")) < 1:
            self.err("no power-up pad U")
        hills = self.hill_groups()
        if len(hills) < MIN_HILLS:
            self.err("%d hill zones, need >= %d" % (len(hills), MIN_HILLS))
        if len(self.tele_pairs) > 2:
            self.warn("%d teleporter pairs (research: at most 1-2)" % len(self.tele_pairs))
        self.check_symmetry()
        self.check_narrow(spawns)
        self.report(spawns, hills, max_p, modes)

    def hill_groups(self):
        zs = set(self.find("Z"))
        groups = []
        while zs:
            start = zs.pop()
            group = [start]
            q = deque([start])
            while q:
                x, y = q.popleft()
                for n in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if n in zs:
                        zs.remove(n)
                        group.append(n)
                        q.append(n)
            groups.append(sorted(group))
        return sorted(groups)

    def mirror_cells(self, x, y):
        W, H = self.W, self.H
        if self.sym == "mirror_xy":
            return [(W - 1 - x, y), (x, H - 1 - y)]
        if self.sym == "mirror_x":
            return [(W - 1 - x, y)]
        if self.sym == "rot180":
            return [(W - 1 - x, H - 1 - y)]
        return []

    def check_symmetry(self):
        def cls(c):
            if c in SPAWNS:
                return "S"
            if c in "#_~TJjZ":
                return c
            return "."
        bad, items = [], []
        for y in range(self.H):
            for x in range(self.W):
                c = self.c(x, y)
                for mx, my in self.mirror_cells(x, y):
                    m = self.c(mx, my)
                    if cls(c) != cls(m):
                        bad.append((x, y))
                    elif c not in SPAWNS and c != m and (x, y) < (mx, my):
                        items.append("%s%s/%s%s" % (c, (x, y), m, (mx, my)))
        if bad:
            self.err("%s symmetry broken at %d tiles, e.g. %s" % (self.sym, len(bad), bad[:6]))
        if items:
            self.warn("asymmetric items (singles on purpose?): %s" % ", ".join(items))

    def check_narrow(self, spawns):
        """No 1-tile-wide passages, except the mouth of a dead-end pocket (<= 3 tiles)."""
        if not spawns:
            return
        full = set(self.bfs(spawns[0]))
        bad = []
        for (x, y) in self.floor:
            horiz = not self.walkable(x - 1, y) and not self.walkable(x + 1, y)
            vert = not self.walkable(x, y - 1) and not self.walkable(x, y + 1)
            if not (horiz or vert):
                continue
            start = spawns[0] if spawns[0] != (x, y) else spawns[1]
            cut = full - set(self.bfs(start, blocked=(x, y))) - {(x, y)}
            open_sides = sum(1 for _ in self.neighbours((x, y)))
            if (0 < len(cut) <= 3) or (not cut and open_sides <= 1):
                continue  # reward pocket or a notch in a wall
            bad.append(((x, y), len(cut)))
        if bad:
            self.err("1-tile-wide passages at %s" % ", ".join("%s(cuts %d)" % b for b in bad))

    # --- Report ----------------------------------------------------------------

    def runs(self, horizontal):
        out = []
        outer = range(self.H) if horizontal else range(self.W)
        inner = self.W if horizontal else self.H
        for a in outer:
            start = None
            for b in range(inner + 1):
                x, y = (b, a) if horizontal else (a, b)
                open_ = b < inner and not self.wall(x, y)
                if open_ and start is None:
                    start = b
                elif not open_ and start is not None:
                    length = b - start
                    # Only lines a player can stand on at both ends count.
                    cells = [((s, a) if horizontal else (a, s)) for s in range(start, b)]
                    walk = [c for c in cells if self.walkable(*c)]
                    if walk:
                        span = (walk[-1][0] - walk[0][0]) if horizontal else (walk[-1][1] - walk[0][1])
                        out.append((span, a, walk[0], walk[-1]))
                    start = None
        return out

    def report(self, spawns, hills, max_p, modes):
        W, H = self.W, self.H
        n_floor = len(self.floor)
        self.info("size %dx%d, %s, walkable %d (%.0f%%), %.0f tiles per player at %d" % (
            W, H, self.sym, n_floor, 100.0 * n_floor / (W * H), n_floor / max_p, max_p))
        team = {c: len(self.find(c)) for c in SPAWNS}
        self.info("spawns %d (red %d, blue %d, any %d); props %d crates %d barrels; lamps %d" % (
            len(spawns), team["1"], team["2"], team["@"], len(self.find("C")), len(self.find("B")),
            len(self.find("L"))))
        items = {c: len(self.find(c)) for c in PICKUPS + "PU_~TJj"}
        self.info("items " + " ".join("%s:%d" % (c, n) for c, n in items.items() if n))
        self.info("hill zones %d: %s" % (len(hills), ", ".join(
            "%d tiles @%s" % (len(h), h[len(h) // 2]) for h in hills)))
        for a, b in self.tele_pairs:
            self.info("teleporter %s <-> %s (%.1f tiles)" % (a, b, math.dist(a, b)))
        for a, b in self.jumps:
            self.info("jump pad %s -> %s (%.1f tiles)" % (a, b, math.dist(a, b)))
        h_long = sorted([r for r in self.runs(True) if r[0] > SIGHT_H], reverse=True)
        v_long = sorted([r for r in self.runs(False) if r[0] > SIGHT_V], reverse=True)
        self.info("open sightlines > %d horizontal: %d %s" % (SIGHT_H, len(h_long), " ".join(
            "y%d:%d-%d(%d)" % (r[1], r[2][0], r[3][0], r[0]) for r in h_long[:8])))
        self.info("open sightlines > %d vertical: %d %s" % (SIGHT_V, len(v_long), " ".join(
            "x%d:%d-%d(%d)" % (r[1], r[2][1], r[3][1], r[0]) for r in v_long[:8])))
        lamps = self.find("L")
        lit = 0
        for t in self.floor:
            if any(math.dist(t, l) <= LAMP_REACH and self.sees(t, l) for l in lamps):
                lit += 1
        self.info("lamp coverage %.0f%% of floor within %.1f tiles in sight of a lamp" % (
            100.0 * lit / max(1, n_floor), LAMP_REACH))
        # Spawn distances (path tiles) to the power pads and to the nearest enemy spawn.
        for pad in self.find("PU"):
            d = self.bfs(pad)
            per = {}
            for s in spawns:
                per.setdefault(self.c(*s), []).append(d.get(s, -1))
            self.info("%s %s path from spawns: %s" % (self.c(*pad), pad, "  ".join(
                "%s %d-%d" % (t, min(v), max(v)) for t, v in sorted(per.items()))))
        first = []
        for s in spawns:
            d = self.bfs(s)
            others = [d.get(o, 999) for o in spawns if o != s and (self.c(*o) != self.c(*s) or "ffa" in modes)]
            if others:
                first.append(min(others))
        if first:
            self.info("spawn to nearest rival spawn: %d-%d tiles of path (%.1f-%.1f s)" % (
                min(first), max(first), min(first) / 4.5, max(first) / 4.5))


# --- Main ----------------------------------------------------------------------

def write_map(map_id, g, meta):
    os.makedirs(MAP_DIR, exist_ok=True)
    lines = ["; %s: %s" % (k, meta[k]) for k in ("name", "players", "modes", "theme", "ambient", "lamp")]
    with open(os.path.join(MAP_DIR, map_id + ".txt"), "w") as f:
        f.write("\n".join(lines + g.rows()) + "\n")


def main(argv):
    wanted = argv[1:]
    failed = []
    for map_id, build in MAPS:
        if wanted and map_id not in wanted:
            continue
        g, meta, sym = build()
        write_map(map_id, g, meta)
        chk = Check(map_id, g, meta, sym)
        chk.run()
        print("== %s (%s) %s" % (map_id, meta["name"], "FAIL" if chk.errors else "ok"))
        for row in g.rows():
            print("   " + row)
        for line in chk.lines:
            print("   " + line)
        for w in chk.warnings:
            print("   warning: " + w)
        for e in chk.errors:
            print("   ERROR: " + e)
        if chk.errors:
            failed.append(map_id)
        print()
    if failed:
        print("VALIDATION FAILED: %s" % ", ".join(failed))
        return 1
    print("all maps valid")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
