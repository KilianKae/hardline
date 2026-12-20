# Timberline (block-pull tower) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pull_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pull_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pull_game_1.png / _2.png / _3.png (--bot, 4 players: game time 15, 45, 85 s), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pull_human_1.png (YOUR TURN, 35 s), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pull_human_2.png (TIME!)
Runs: `--pull --host --bot --pull-bots=3` and `--pull --host --pull-bots=1`. Logs: no errors.

## Newcomer read
Everyone knows Jenga, so the card is enough. How to Play has 7 bullets (choose, turn the tower, take hold, pull with S or push with W, GRIP/SWAY meters, the short-block gap, the shrinking clock, the scoring). On your turn the footer shows the controls and the banner says YOUR TURN / Picking a block. Good.

## Findings
1. **The selected block is almost invisible** (high for a first-timer). In pull_human_1 the hovered block is a faint lighter rectangle (centre-left, about 725,460) on light wood. A newcomer can't tell what they are about to pull. It needs a strong outline or glow.
2. **"ROUND 1/3" overflows the scoreboard panel** (medium, visible bug). The label runs past the panel's right edge in every in-game shot.
3. **Very slow pace with 4 players** (medium, fun). Only ~5 turns happened in 85 s of game time; each turn has a 35 s clock plus a settle check. Everyone else watches a still tower; GRIP/SWAY stay empty and scores stay 0 until someone topples. With 6-8 friends this gets long.
4. **Going idle = losing the round** (low-medium). The human run timed out at 35 s → "TIME!" → round lost (host summary: Player606 1 falls). That's correct per the rules, but harsh for a first-time player still reading the controls on turn one.
5. **Ran in slow motion in these captures** (needs re-check on a normal machine). Timberline (and its menu) set physics to 240 Hz with `max_physics_steps_per_frame=4`. Below 60 fps the whole game slows (85 s of game time took 373 s of wall time here, fps 8). That was with ~95 Godot processes running, so it isn't conclusive, but this is the one game whose design makes it sensitive to frame rate. Verify on a modest laptop.
6. **Placeholder card art** on the start screen (generic "T" vignette, like the other 7 newer games).
7. **The How to Play page camera** moves the tower behind the TIMBERLINE title (pull_howto_1). Cosmetic.
8. Back button labelled HARDLINE (SHOOTER).

## Fun check
The forest, lantern and wood grain look nice. The core tension (GRIP/SWAY) is invisible while spectating. Fun with 2-3 players; drags with more.
