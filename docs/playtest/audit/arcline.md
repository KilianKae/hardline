# Arcline (turn-based artillery) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/artillery_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/artillery_howto_1.png (**not** How to Play: `--menu-page` isn't wired in arc_menu.gd, so this is the home page again; text read from `_build_howto()`), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/artillery_game_1.png / _2.png / _3.png (--bot, 4 cannons), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/artillery_human_1.png (human aiming HUD), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/artillery_human_2.png (after a timeout shot)
Runs: `--artillery --host --bot --arc-bots=3` and `--artillery --host --arc-bots=2`. Logs: no ERROR lines, but **every Arcline run (menu included) ends with** `WARNING: 1 RID of type "CanvasItem" was leaked` **and** `2 ObjectDB instances were leaked at exit`. No other game does this.

## Newcomer read
Good. Worms/Scorched Earth is familiar, and the home page's THE RANGE box already explains turns, craters and the win condition. How to Play covers keys, the short aim line, wind, the 4 shells, falling ground and the turn clock. The aiming HUD (ANGLE 45°, POWER 60, shell slots with counts, a "Standard round. Unlimited." description, the turn clock, the key footer) is excellent.

## Findings
1. **SUDDEN DEATH / rising flood is never explained** (medium). It appears mid-round (artillery_game_3) with "The flood is rising: low ground goes under first" in yellow on orange striped terrain, which is hard to read and absent from How to Play.
2. **The turn banner uses your generated name** (low-medium). "PLAYER052 IS AIMING", not "YOUR TURN". The red ▼ over your cannon helps.
3. **The key footer is cramped** (low). "A / D swing · W / S power…" sits under the aim panel at the very bottom edge, partly overlapping the panel frame (artillery_human_1).
4. **The camera can leave your cannon off-screen** while following shots (artillery_game_1: your cannon isn't visible).
5. **Exit-time leaks** (low, see above). Probably a node or CanvasItem not freed in the arc menu/scene.
6. Placeholder card art on the start screen.
7. Back button labelled HARDLINE (SHOOTER).

## Fun check
It looks great: layered strata, chunky debris and smoke, collapses, health bars. Terrain is seeded per round. An idle human's auto-shot hit the hill beside itself, which is a nice comic moment. It's ready for a group, apart from the sudden-death surprise.
