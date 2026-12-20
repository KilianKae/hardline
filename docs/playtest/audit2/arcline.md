# Arcline (turn-based artillery): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/artillery_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/artillery_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/artillery_g_1.png / _2 / _3 (--bot, 4 cannons), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/artillery_human_1.png / _2 (your aim HUD), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/artillery_flood_1.png / _2 / _3 (`--arc-flood=1`: rising water)
Runs: `--artillery --host --bot --arc-bots=3`, `--artillery --host --arc-bots=2`, `--artillery --host --bot --arc-bots=1 --arc-flood=1`. Logs: **no errors and no leak warnings** in any Arcline run or menu.

## Newcomer read
Good. THE RANGE box explains turns, craters and the win. How to Play now covers sudden death and the LAST SHOT cross.

## First-audit issues
1. Sudden death / flood unexplained: **fixed.** It has a How to Play bullet, and the flood is now clear blue water (artillery_flood_2). The in-game warning text wasn't captured.
2. CanvasItem RID and ObjectDB exit leaks: **fixed.**
3. The turn banner used your generated name: **fixed** ("YOUR TURN", "YOUR SHOT IS AWAY"; rivals get "PETARD IS AIMING"). "YOUR TURN" only shows for 1.2 s, though.
4. Cramped key footer: **fixed.**
5. The camera can leave your cannon off-screen: **not fixed.** While following a high shot the frame is sky and dunes with no cannon visible (artillery_flood_1).
6. Placeholder art, back button and `--menu-page`: **fixed.**

## New findings
1. **Clouds draw over the scoreboard panel** (low; artillery_flood_1/2, clouds over the Petard row).
2. **After 1.2 s the aim panel has no "your turn" title.** The red ▼ and the clock carry it (low; artillery_human_1/2).

## Fun check
Lovely strata terrain, readable aim HUD, wind gauge and LAST SHOT marker. Ready.
