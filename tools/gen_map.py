#!/usr/bin/env python3
"""Builds maps/arena.txt from one quadrant mirrored four ways, then applies
per-cell overrides so the rarest items exist once (centre rifle) or twice.
Legend: # wall  . floor  @ spawn  C crate  B barrel  L lamp
        m smg  s shotgun  r rifle  h health  a armor  g grenades"""
import os
Q = [
    "####################",
    "#@.......#.........@",
    "#..CC....#....g.....",
    "#..C...B.#..........",
    "#........###..##....",
    "##..h..........#....",
    "#......####....#.C..",
    "#..L...#..a....B....",
    "#.@....#...........L",
    "###..###..C...###...",
    "#.........m.........",
    "#..s...........L....",
    "#......B....##.....@",
]
W, H = len(Q[0]) * 2, len(Q) * 2
top = [row + row[::-1] for row in Q]
grid = [list(r) for r in top + top[::-1]]
def put(x, y, c): grid[y][x] = c
# Centre: one rifle, lamps stay on the diagonal pair only.
for x in (19, 20):
    for y in (12, 13):
        put(x, y, ".")
put(19, 12, "r")
# Armor only on one diagonal (two total), shotguns on the other.
put(W - 1 - 10, 7, "g"); put(10, H - 1 - 7, "g")
os.makedirs("maps", exist_ok=True)
with open("maps/arena.txt", "w") as f:
    f.write("\n".join("".join(r) for r in grid) + "\n")
print("\n".join("".join(r) for r in grid))
from collections import Counter
print(Counter(c for r in grid for c in r if c not in "#."), W, H)
