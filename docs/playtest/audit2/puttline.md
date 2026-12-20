# Puttline (simultaneous mini golf): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/golf_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/golf_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/golf_g1_1.png (The Hill, octagon + ramp), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/golf_g1_2.png (scorecard + HURRY), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/golf_g1_3.png (Sandbar), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/golf_g1_4.png (Bumper Cars), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/golf_g2_1.png / _2 (Dune Gardens, Two Lanes), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/golf_g3_1.png / _2 (Under the Pier, two pads + pipes), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/crop_golf_you.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/crop_golf_hurry.png
Runs: `--golf --host --bot --golf-bots=3 --golf-seed=<n> [--golf-hole=4|8]`. Logs: no errors. [golf-gen] gives par 2-4 holes after 1-5 tries in 0.6-2.6 s each; client hashes match.

## Newcomer read
Very clear. The card, the menu ("A new course every match · 9 holes") and a 7-bullet How to Play agree. The hole intro card ("HOLE 9 · UNDER THE PIER · PAR 3 · 6 STROKES MAX · 65 SECONDS · A pipe cuts the corner…") is excellent.

## First-audit issues
1. One fixed course: **fixed.** The routes vary (octagon with ramp, L, Z, two lanes round a block, two pads joined by pipes), and the Dune theme changes the backdrop.
2. Tee dots and posts looked like balls: **fixed** (tee markers are small bars; bumpers are studded discs).
3. The HURRY banner was unreadable on the felt: **not fixed, now worse.** It's dark red on a dark plate and drawn *over the scorecard rows* (crop_golf_hurry.png, golf_g1_2).
4. Unlabelled score columns: **fixed** (PUTTS / VS PAR).
5. The automated "No bots" capture: **unchanged** (real default is 3).
6. Hub art and back button: **fixed.**

## New findings
1. **The "YOU ▼" marker can point at a rival's ball** on a crowded tee. In golf_g1_4 the arrow sits on the blue ball, and yours is the red one below it (medium; crop_golf_you.png).
2. **Callouts are gold on the sand-coloured Dune theme**, so "MULLIGAN: HOLE IN ONE!" and the side feed are low contrast (low-medium; golf_g2_2).
3. **Some holes are bland for their names.** "Bumper Cars" has one bumper; "Sandbar" is an L with one bunker (low; golf_g1_3/4).
4. **The Jungle Ruins theme barely shows**: it's plain green felt on dark green (low; golf_g1_*).

## Fun check
Generated holes are playable and varied, and simultaneous putting is lively. A good party pick once the YOU marker and HURRY banner are fixed.
