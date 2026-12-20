# Tiltline (3D ball-on-rod arcade): audit 3

Shots: `shots/m_tilt_1.png`, `shots/h_tilt_1.png`, `shots/tilt_s1_*` (seed 11, 2-minute round, 6 moments up to the last 5 s), `shots/tilt_s2_*` (seed 4242), `shots/tilt_s3_*` (seed 907). All solo with 2 easy AI and the autopilot. Logs: `logs/tilt_*.log` (clean).

## Newcomer read
- The card and menu copy are plain ("Two motors tilt a rod... drop it into the lit one"). How to Play has 7 clear bullets, keys included.
- The board intro is good: a big board name, a one-line hint ("board 1 · zigzag stars") and the countdown digit (tilt_s1_2).
- The "vs EASY BOTS" line under QUICK PLAY is hidden in my shot only because test runs default to 0 bots (`tilt_menu.gd:234`). The stepper showed "No AI players" in my shot, but that's because automated runs skip saved settings and default to 0 bots; a real profile sees the default of 2 (not an issue).

## Audit-2 issues
1. PRACTICE banner overprints STANDINGS: **fixed.** It now sits at the top of the playfield (tilt_s1_1).
2. Generated boards look the same to a newcomer: **partly fixed.** My 3 seeds all opened on TERRACES (host logs: `b1 SHELVES, b2 CLUSTERS, …`; tilt_s1_2, tilt_s2_2, tilt_s3_2). A headless probe over 24 seeds (`probe/tilt_styles.gd`, `logs/tilt_probe.log`) shows that was bad luck, not a fixed order. Board 1 was TERRACES 9 times, STARFIELD 9, HERRINGBONE 4 and RACEWAY 2; LAGOON and ARCHIPELAGO are kept off board 1 on purpose. So the order does shuffle, but 3 of 4 first boards are one of two styles. In a 2-3 minute round a newcomer seldom clears board 1, so most of the variety stays unseen.
3. Setup stepper text cut off ("Fresh boards every ro"): **fixed** ("Fresh each round" fits, m_tilt_1).
4. Footer key hint on the joysticks / side cabinets cut off: **partly fixed.** The side cabinets are gone from view (black sides), but see new finding 1.

## New findings
1. **The footer key hint overprints the score panel late in the round** (medium-low; tilt_s1_6). In the last seconds the camera rises with the ball, the cabinet slides down, and "W / S left motor · ↑ / ↓ right motor..." is drawn straight over SCORE / BONUS / STAR / BALLS. A blue marquee strip with your name is cut off at the top edge.
2. **Board 1 is usually Terraces or Starfield** (low-medium for the "varied levels" goal). The 24-seed probe gave 75% TERRACES or STARFIELD and only 4 of 6 styles possible. Since most newcomers only see board 1, two sessions in a row often look alike. My earlier suspicion of a seed-independent shuffle is **wrong**: the probe disproves it.
3. **Easy AI barely score.** At 1:33 left, the AI had 1 star each against the autopilot's 3; at the end it was 9 vs 6 and 5 (tilt_s1_4/6). That is fine for a first round. But Tiltline is a solo-skill race with no interaction, so with friends the "group" part is only the standings panel (design note).
4. With most of the screen black, the playfield is a narrow column (about 360 px of 1600). On a TV across a room the holes and the ball are small (low).

## Fun check
The goal is clear, scores pop ("STAR 4 +907"), and the standings reshuffle. It's a good one-more-go arcade toy, but the first board is usually one of two styles (Terraces or Starfield), and there is no player interaction. It's weak as a group game unless everyone watches the standings.

**Group fun: 5/10.**
