# Tiltline (3D ball-on-rod arcade): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/tilt_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/tilt_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/tilt_g1_1.png / _2 / _3 (seed 11), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/tilt_g2_1.png / _2 (seed 4242), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/tilt_g3_1.png / _2 (seed 99001), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/crop_tilt_practice.png
Runs: `--tilt --host --bot --tilt-bots=3 --tilt-seed=<n>`. Logs: no errors or leaks. [tilt-geo] board 1 was SHELVES (seeds 11 and 4242) and SCATTER (99001); board 2 was CLUSTERS on all three seeds.

## Newcomer read
Much better. The card ("Two motors tilt a rod: roll a steel ball up into the lit hole") and the menu blurb ("Lift the steel ball up the board, past the holes, and drop it into the lit one") now say what you do. How to Play is complete. The PRACTICE line ("nothing counts. Lift the ball into the glowing star") is a good first-30-seconds coach.

## First-audit issues
1. Solo QUICK PLAY had no AI: **fixed for real users** (Settings.tilt_bots = 2; automated runs force 0, which is why the capture says "No AI players"). The copy "AI players only play if you add them" now contradicts the default.
2. Your ball was a tiny dot: **partly fixed.** A red ring now marks your ball (tilt_g1_1, tilt_g2_2), but the ball itself is still about 10 px on a busy starfield.
3. Neighbour cabinets are cut off under the HUD panels: **not fixed** (all tilt_g shots).
4. Cryptic copy: **fixed.**
5. Back button: **fixed.**

## New findings
1. **The PRACTICE banner overprints the STANDINGS header**: "…Round in 3 s" runs into "STANDINGS" (medium-low; crop_tilt_practice.png, tilt_g1_1).
2. **Generated boards look the same to a newcomer** (medium for the "varied levels" goal). Across three seeds, board 1 is always a zigzag of 10 numbered rings among dark holes, in the same purple starfield and colours (tilt_g1_2, tilt_g2_2, tilt_g3_2). The generator varies the hole layout, but at a glance nothing feels new.
3. **The setup stepper text is cut off**: it shows "Fresh boards every ro", and the left arrow overlaps the "F" (low; tilt_menu_1).
4. The footer key hint sits on top of the red cabinet's joysticks (cosmetic).

## Fun check
Scores move, "STAR 2 +686" pops, and the standings reshuffle. Readable and arcade-y, but board 1 looks the same every time, and the side cabinets are noise.
