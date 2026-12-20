# Timberline (block-pull tower): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pull_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pull_howto2_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pull_g_1.png / _2 / _3 (--bot, 4 players), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pull_human_1.png (Maple's turn, YOU · NEXT), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pull_human_2.png (YOUR TURN, picking)
Runs: `--pull --host --bot --pull-bots=3` and `--pull --host --pull-bots=2`. Logs: no errors. pull_g: **9 turns in about 85 s, 86 fps.**

## Newcomer read
Everyone knows Jenga. The YOUR TURN banner, the "Picking a block" sub-line, the footer controls and "You're up next, after Larch" make the turn flow clear. How to Play is 8 dense bullets.

## First-audit issues
1. The selected block was invisible: **mostly fixed.** A cyan ring and ▼ marker now sit on the chosen block (pull_human_2, pull_g_3). The block face itself is only faintly tinted.
2. "ROUND 1/3" overflowed: **fixed.**
3. Very slow pace: **much improved.** About 9 s per turn with 4 players (before: about 5 turns in 85 s). GRIP/SWAY and DOWN pips now show during other players' turns.
4. Idle meant losing: **fixed in code** (one idle pass per round, pull_server.gd:404), but How to Play still says "runs out of time, loses the round".
5. 240 Hz physics frame-rate risk: **not re-verified** (86 fps here).
6. Placeholder card art: **fixed** (tower picture).
7. The How to Play camera puts the tower behind the title: **not fixed** (pull_howto2_1).
8. Back button: **fixed.**

## New findings
1. **The turn banner covers the top of the tower**, which is where you place your block (medium-low; pull_human_2, pull_g_3).
2. **The "IT STANDS" callout** sits over the middle of the tower while the next player is picking (low; pull_g_3).
3. **The How to Play copy contradicts the idle-pass rule** (low).

## Fun check
Nice forest-and-lantern look, and the pace is now OK for 4. The highlight is good enough for a first turn.
