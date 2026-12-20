# Tiltline (3D ball-on-rod arcade) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/tilt_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/tilt_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/tilt_game_1.png (countdown), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/tilt_game_2.png (t≈30 s), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/tilt_game_3.png (t≈52 s)
Run: `--tilt --host --bot --tilt-bots=3`. Log: no errors. Host: 17 targets, 0 misses in 1 round.

## Newcomer read
The card's "raise the rod, sink the stars" and the menu's "Steer a steel ball **up the stars**" are cryptic. Without the How to Play page you would not know there are two motors, one per rod end. The HOW TO PLAY page is good: rod, two motors, lit star, 3 balls, constellation bonus, and "best score when balls are gone or clock runs out" all explained. The in-game footer (W/S left motor · ↑/↓ right motor · both together to lift) helps.

## Findings
1. **Solo QUICK PLAY has no AI by default** (medium). `Settings.tilt_bots := 0`, so the menu shows "No AI players". A lone newcomer plays a score attack with nobody to beat.
2. **Your own ball is tiny** (medium, readability). In tilt_game_2/3 the steel ball is about 10 px against a starry, busy playfield full of identical dark holes, and the rod is a hairline. The lit target star is clear; the ball is not. On a TV across the room this will be hard to follow.
3. **Neighbour cabinets are cut off at the screen edges and covered by the HUD panels** (low). The left/right side machines are half visible under the TILTLINE and STANDINGS boxes. That adds noise and isn't useful to read.
4. The menu blurb "Steer a steel ball up the stars" is unclear copy (low). Suggest "Lift a steel ball up the board and drop it in the lit star."
5. Back button labelled HARDLINE (SHOOTER) (see Skidline).

## Fun check
Scoring visibly moves (+562 pops, STAR 2 banner, standings reshuffle). Boards are seeded and generated (TiltBoard.make(seed, n)), so this is the one ball game that does make new levels. The neat rows of identical holes look samey from board to board.
