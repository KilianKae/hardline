# Research: top-down arena map design

Metrics for Hardline (64 px tiles, 1280x720 view, 290 px/s): the screen is 20 x 11.25 tiles; from the player you see 10 tiles horizontally, 5.6 vertically. 4.5 tiles/s; crossing a 40-tile map ~9 s straight, ~12 s by path.

## Principles checklist
1. Density: 80-130 walkable tiles per player, ~60% of the grid walkable. 2p ~26x16, 4p ~32x20, 6-8p 40x26 to 44x28. Don't scale a duel map up.
2. Spawn to first contact 3-9 s (13-40 tiles of path).
3. Sightlines: normal fights <= 8 tiles horizontal / 4.5 vertical. Open lines > 10 tiles horizontal or > 6 vertical allow off-screen kills: break them with wall stubs, except at most one deliberate sniper lane with a flank route. Teams attack along the horizontal axis.
4. Each zone favours 2 of 3 combat ranges.
5. Cover every 3-5 tiles on main routes; no open stretch > 6 tiles except a deliberate killing floor around a power item; routes >= 2 tiles wide, no 1-tile gaps.
6. Every room >= 2 exits, contested rooms 3; one main loop + >= 2 cross-connectors; dead ends only as <= 3-tile reward pockets.
7. Few chokepoints; an explosive barrel at a choke exit punishes camping.
8. Symmetry: teams mirror across the vertical axis or 180 deg rotation; FFA mirror on both axes or 180 deg rotation around a central atrium. Give each quadrant a landmark or its own lamp colour.
9. Spawns: >= 2x max players and >= 8 (16-24 for 8 players); no spawn sees another; back to a wall; away from heavy traffic and power items. Runtime: reject spawns in any enemy's line of sight, prefer farthest from enemies, de-weight spawns enemies stood near in the last ~7 s. Teams: ~3 spawn zones per team in the back of the base.
10. Pickups: power item exposed in the centre or a risky pocket, equidistant; trip back ~2x as risky as trip in. Health on edges/retreat routes, armour on routes into fights, never together. Starter weapon near spawns. Power-up respawn 60-120 s.
11. Height substitutes: jump pads (one-way, fixed landing, exposed on arrival), teleporters (<= 1-2 pairs), pits (block walking, not sight/shots), low cover you can shoot over.
12. Fog: every corner is an ambush -> contested rooms need 3 entrances; crates are windows (see, not shoot); show power-up icons/timers on the HUD, give pads distinct sounds; build ~15% smaller than without fog.

## Map concepts (detailed coordinates in the agent report, summarized)
1. FREIGHT YARD - teams, 44x24, mirrored x. Bases left/right with 3 doors, three lanes (warehouse top with wall stubs + health; yard middle with a crate vault hiding the power weapon -> shooting it open makes a sniper lane; dock bottom with low cover + armour). Sodium lamps.
2. REACTOR - FFA 4-8, 40x26, mirrored both axes. Walled core (4 doors) with a power-up pad; 3-wide ring around it with gaps; four L-shaped corner yards with teleporters (3,3)<->(36,22) and (36,3)<->(3,22); different lamp colour per quadrant.
3. BLACKOUT - duel / 2v2 / FFA 2-4, 30x21, 180 deg rotation. Central hall between two bands of three rooms; doors and crate windows; dark rooms with a lamp each; shotgun in the hall centre.
4. CHASM - KOTH / TDM / FFA 6-8, 44x28, 180 deg rotation. Islands over a void (pits block walking, not sight or shots); bridges 2 wide; jump pads from bases onto the centre island; hill zone with the rocket launcher on the centre island; low cover.
