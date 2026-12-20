# Puttline (mini golf): audit 3

Shots: `shots/m_golf_1.png`, `shots/h_golf_1.png`, `shots/golf_q_*` (QUICK PLAY, Jungle Ruins course seed 836996280, holes 1-3), `shots/golf_h3_2.png` (Dune), `shots/golf_h6_2.png`, `shots/golf_h9_2.png` (Lagoon/sea themes). Logs: `logs/golf_*.log` (clean). All holes generate in 0.3-4.2 s (hole 8 took 9 tries and 4154 ms, all while you play earlier holes). Holes 1-3 took 14-30 s each.

## Newcomer read
- The hole intro card is excellent: "HOLE 1 / SANDTRAP / PAR 2 · 5 STROKES MAX · 55 SECONDS / Stay out of the sand." (golf_q_1).
- Controls are always in the footer, with a power bar and STROKE n / LIMIT. The goal is obvious.
- The YOU marker sits on your ball ("YOU ▼" over red, golf_q_1/4, golf_h6/h9).

## Audit-2 issues
1. YOU marker on a rival's ball: **fixed** in every shot (it follows the red ball).
2. HURRY banner dark red over the scorecard: **fixed.** It's now a gold "HURRY! 20 SECONDS" pill mid-board, plus a small gold HURRY! under the clock (golf_q_3).
3. Gold callouts on Dune: **partly fixed.** Callouts are now dark pills in the player's colour ("Player672: Bogey (3)", "Fairway: Par (2)", golf_q_3), so they no longer sit on sand. But the blue "Fairway" text on the navy pill is low contrast.
4. Bland holes: **partly fixed.** Hole features are varied (tunnel, ramp/hump, pond, bumpers, boost arrows, gates, sand, lagoons), and names and tips match them. But the footprints are still mostly L, Z or straight corridors at one scale (golf_q_2/4/5, golf_h3/h9). They look like the same template with different props.
5. Jungle Ruins theme barely shows: **not fixed.** The whole "ruins" course (log `ruins:`) is a dark green fairway with grey stone walls on a dark green sea (golf_q_*). There are no ruins props, and the course is the darkest, least distinctive theme. Dune (orange sand, red brick) and Lagoon (blue sea, wood) are clearly themed.

## New findings
1. **The scoreboard and callouts use your generated name** ("Player672: Bogey (3)") while the board says YOU (low; same as Edgeline).
2. **The YOU text can be lost at the wall**: on golf_h3_2 only the small triangle shows, at the wall to the right of the ball (low).
3. **The clock shows a "--:--" style glyph during the hole intro** (golf_q_1) (cosmetic).
4. There's no hole-by-hole excitement beyond the cup: a hole-in-one or birdie gets the same small pill as a bogey (low; I didn't capture a hole-in-one).

## Fun check
This is the most "pick up and play" of the physics games: 15-30 s holes, simultaneous play (no waiting), clear par and limit, ball-on-ball bumps, and a scoreboard that resorts every hole. The courses are fair and clean. Visually they repeat and the ruins theme is weak, but friends will happily play 9 holes.

**Group fun: 8/10.**
