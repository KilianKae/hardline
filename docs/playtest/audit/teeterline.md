# Teeterline (physics tower stacker) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/stack_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/stack_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/stack_game_1.png (race, 2:24), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/stack_game_2.png (race, 2:01, hexes flying), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/stack_game_3.png (round 2 survival countdown)
Run: `--stack --host --bot --stack-bots=3`. Log: no errors.

## Newcomer read
Card: "Race: hold the ribbon line for 3 s. Survival: last tower with lives left." HOW TO PLAY explains blocks, keys, race, survival, the hex meter and the four hexes. "Hex the leader" is jargon on the card, but the page decodes it.

## Findings
1. **Survival rule text contradicts itself** (medium). The round intro says "Every block that falls off costs a life"; How to Play says "A collapse (blocks falling off, one after another) costs one." Pick one.
2. **The HEX READY prompt never says which key** (medium). "HEX READY: RUSH" appears in big letters over the tower (stack_game_2), and the hex meter beside it shows 0 pips at the same moment. A newcomer won't know to press E/Enter (pad Y). The banner also covers the active play area.
3. **The finish ribbon runs through the HUD** (low). The gold dashed FINISH line passes behind or through the HEX METER and NEXT boxes (stack_game_1/2).
4. **A quarter of the screen is wasted** (low). With 3 rivals the 2x2 rival grid leaves the bottom-right quadrant pure black.
5. **The hex event feed stacks in the bottom-left over your tower** (low). Three coloured lines on top of blocks.
6. **Ran slowly in this capture** (unverified). 62 s of game time took 168 s of wall time with fps 5, while 3 other windowed games plus about 90 other Godot processes ran. Re-check on a quiet machine before blaming the game.
7. Back button labelled HARDLINE (SHOOTER).

## Fun check
Lively: a Tetris-like look with wobble, hexes flying between players, mixed race then survival rounds. Visually busy but fun-looking.

- Start-screen card uses the placeholder generic letter vignette (GamePreview only draws real art for shooter/race/tilt/keep/pitline/marble). See /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/hub_scene_1.png.
