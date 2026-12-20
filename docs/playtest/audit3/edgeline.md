# Edgeline (sumo marbles): audit 3

Shots: `shots/m_sumo_1.png`, `shots/h_sumo_1.png`, `shots/sumo_q_*` (QUICK, seed 11, 115 s autopilot), `shots/sumo_s2_*` (seed 4242), `shots/sumo_s3_*` (seed 907), `shots/sumo_h_*` (QUICK, keyboard newcomer model). Logs: `logs/sumo_*.log` (no ERROR, SCRIPT ERROR or leak lines, including after the 115 s run's quit).

Rings seen: Dusk Hex Spin (warm-up), Night Sweep, Neon Bays (round 2, log only), Reef Halo, Meadow Sweep, Pearl Glaze. That's 5 visibly different shape/middle/palette mixes: a hex with a turntable, crumbling edges with a long sweeper bar, a ring around a hole, and plain ice.

## Newcomer read
- The menu sentence is very good ("the ring crumbles away, so every round ends, and every round is on a new ring"). QUICK PLAY · vs EASY BOTS.
- The countdown names the ring and its twist ("PEARL GLAZE · An icy rim, whole rings drop at once.", sumo_h_1).
- Your marble has a big salmon arrow over it; there's no "YOU" text, but the arrow is unmistakable.

## Audit-2 issues
1. Big name tags at round start: **fixed.** Tags are now small floating 3D labels (Taw, Opal, Quartz, Flint) and are gone a few seconds in (sumo_q_3).
2. Exit render leaks after multi-round play: **fixed as far as I can see.** No leak or RID lines after a 2-round, 115 s run.
3. Low edge contrast on Lava/Teal: **mostly fixed.** Every ring I saw has a bright white rim line and dark tile seams. Crumbling tiles turn salmon with cracks (sumo_q_3/7) before they drop, which reads well. Pearl Glaze (white on a pale teal sea) is the faintest, but the edge is still visible.
4. Small marbles: **not fixed.** Marbles are about 40 px across at 1600x900 on a ring about 750 px wide (sumo_s3_2). On a TV across a room the bots' colours are clear, but the stripes are not.
5. Home page overflow: **not fixed.** The settings panel is a scroll box cut mid-row ("Crumble…" row half-visible at the bottom), and the rings key text runs into the scrollbar (m_sumo_1).

## New findings
1. **The first KO is slow.** The first marble went out at 63.9 s and round 1 ended at 88.5 s (`sumo_q.log`), with 499 knocks and 31 rams before anyone fell. Edges only start crumbling around 40-60 s. The first 30 s is mostly bumping on a full ring with easy bots (medium for "excitement in the first 30 s").
2. **The ring intro subtitle is italic white-on-white** on pale rings ("An icy rim, whole rings drop at once." over Pearl Glaze, sumo_h_1). It's hard to read (low-medium).
3. Long bar sweepers are a nice touch: on Night Sweep the bar crosses the whole board and lines up the shove-offs (positive).
4. The scoreboard keeps your generated name ("Player441") rather than YOU, unlike Slapline and Crownline (low).

## Fun check
This is easy to read (stay on, push others off), the rings are visibly varied and symmetric (fair), and every round ends. It loses points for a slow first 40-60 s against easy bots and small marbles at couch distance. With 4 friends shoving each other, the early phase will be livelier than against bots.

**Group fun: 7/10.**
