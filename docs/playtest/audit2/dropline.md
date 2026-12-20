# Dropline (marble racing): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/marble_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/marble_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/marble_g1_1.png (Willow Terraces start), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/marble_g1_2.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/marble_g1_3.png (Piston Drive), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/marble_g1_4.png (Glacier Crest), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/marble_g2_1.png / _2 (Daisy Downs, seed 3456), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/marble_g3_1.png / _2 (Shell Keys, seed 98765), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/crop_marble_place.png
Runs: `--marble --host --bot --marble-bots=5 --marble-seed=<n>`. Logs: no errors. Host summary for 3 courses: **0 falls**, 877 knocks.

## Newcomer read
Clear. The card says "on a new course every race", and the menu shows "Tracks: Fresh every race" with a line about the six themes. How to Play covers push-not-steer, no rails, checkpoints and points.

## First-audit issues
1. Four fixed courses: **fixed.** Five different generated courses with clearly different themes (meadow, copper, glacier, a second meadow, lagoon). This is the strongest variety among the ball games.
2. Name-tag mush: **partly fixed.** Tags are smaller and translucent, but the pack still blends them ("Mica/Jasper", "Taw/Shale", marble_g1_3, marble_g3_1).
3. Standings mixed two orders: **fixed** by headers (THIS RACE | MATCH PTS).
4. Low-contrast "OF 6": **not fixed.** It's grey on sky, and marbles and tags draw over the unbacked place label (crop_marble_place.png).
5. Very short courses: **not fixed.** 18-21 s per course (log), so a 4-course match is about 2 minutes plus results.
6. The automated Bots row said "None": **fixed** (shows "Fill the field").
7. Back button: **fixed.**

## New findings
1. **Nobody falls.** 6 marbles over 3 generated courses with 0 falls. The "no rails" danger never shows, which may make races feel like a straight roll to the line (medium-low; autopilot plus normal bots only, so humans may differ).
2. **The start pad is chequered like the finish** (marble_g1_1, marble_g3_1). A newcomer may think they're at the finish (low).
3. **The menu panel runs off the bottom** of the default 1600x900 window in the classic-course list (low; marble_menu_1). Decorative marbles also roll behind the menu labels.

## Fun check
Bright and good-looking, and the courses really are new each race. It needs longer or riskier courses to be exciting.
