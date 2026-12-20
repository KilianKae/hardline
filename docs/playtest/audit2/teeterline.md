# Teeterline (physics tower stacker): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/stack_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/stack_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/stack_g_1.png (race 2:26), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/stack_g_2.png (race 1:56, FROST hex), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/stack_g_3.png (round 2 survival)
Run: `--stack --host --bot --stack-bots=3`. Log: no errors. **12 fps** under machine load, so the pace can't be judged.

## Newcomer read
Fine. The card's "hex the leader" is still jargon, but How to Play decodes it.

## First-audit issues
1. Survival rule contradiction: **mostly fixed.** Both texts now say a collapse costs a life, but the HUD says blocks falling off "together" and How to Play says "one after another" (stack_hud.gd:225 vs stack_menu.gd:480).
2. HEX READY didn't name the key: **fixed in code** ("HEX READY: X · press E"; not captured).
3. The finish ribbon ran through the HUD: **fixed.** The panels are opaque and the ribbon shows between them.
4. Black rival quadrant: **fixed.** Three rivals now use two top panels plus one wide bottom panel.
5. The hex feed covered your tower: **fixed** (backed line, stack_g_2).
6. Slow-motion run: **not re-verifiable** (12 fps machine-wide).
7. Back button: **fixed.**

## New findings
1. **The FROST callouts are hard to read and overlap.** "ICY PIECE NEXT" overprints the ribbon and the FINISH label, and "FROST! next piece is ice" is big grey-blue italic on purple sky above your tower (medium-low; stack_g_2).
2. **Race round 1 runs long.** At 1:56 left the leader was at 13.8 m of 15 (info).

## Fun check
Lively and colourful. The survival round with hearts reads well. Fine for a group once the callouts are fixed.
