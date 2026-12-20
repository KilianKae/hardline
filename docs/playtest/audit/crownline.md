# Crownline (President / climbing cards) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/president_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/president_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/president_game_1.png / _2.png / _3.png (--bot), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/president_human_1.png / _2.png (human seat, YOUR TURN)
Runs: `--president --host --bot` and `--president --host`. Logs: no errors.

## Newcomer read
Clear. The menu paragraph, the How to Play key table and five rules bullets (rank order 3…2, same count higher, titles, card swap, timed turns) cover everything. In game, "beat it: a single higher than 7" under the pile is a great coaching line, and unplayable cards grey out.

## Findings
1. **Banner collides with seat labels and the pile** (medium, cosmetic but ugly). "MAYOR IS OUT FIRST!" covers the "Banker" name, and "the next PRESIDENT" overprints the top of the centre card (president_game_3).
2. **Bot names are title words** (low-medium, confusing). Mayor, Count, Banker, Bishop, Sheriff, Viscount, Senator in a game whose whole vocabulary is President / Vice / Citizen / Scum. "Count to play" in the footer reads like an instruction, and "Mayor leads" / "MAYOR IS OUT FIRST — the next PRESIDENT" is muddled.
3. **The hand fan overlaps heavily** (low). With 11+ cards only the corner index shows; the selected card pops up, which is fine. Consider spacing out on wide screens.
4. The left-hand play log fades to near-invisible purple for older lines (cosmetic).
5. Back button labelled HARDLINE (SHOOTER).

## Fun check
It's attractive: cartoon faces, the YOUR TURN bar, PLAY 8 / PASS buttons with key hints. It reads like a polished card game.

- Start-screen card uses the placeholder generic letter vignette (GamePreview only draws real art for shooter/race/tilt/keep/pitline/marble). See /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/hub_scene_1.png.
