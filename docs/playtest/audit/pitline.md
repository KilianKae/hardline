# Pitline (tilt-maze duel) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pitline_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pitline_howto_1.png (**the switch doesn't open How to Play**: `--menu-page` is not wired in pit_menu.gd, so this is the home page again; text read from `_build_howto()`), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pitline_game_1.png (Maple Run 0:06), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pitline_game_2.png (round won), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/pitline_game_3.png (Switchback)
Run: `--pitline --host --bot --pit-bots=2`. Log: no errors. The player's bot won 2 rounds in about 50 s of game time.

## Newcomer read
Card plus menu blurb ("Two knobs, one steel ball, holes everywhere. First in the cup wins") are clear. HOW TO PLAY (7 bullets) explains knobs, lag, checkpoints in order, the brass cup, ghost rivals, jolts and the 10 s finish window. It's good but long. The in-game footer lists the keys.

## Findings
1. **Only 3 handcrafted mazes, cycled in a fixed order** (high, given the goal that ball games always generate new levels). `PitMazes.ORDER = [maple_run, switchback, whirlpool]`, and a first-to-3 match replays them. There's no generation.
2. **"Duel" is really a parallel time trial** (medium, expectation). Rivals are faint ghost balls on your own board (pitline_game_1/3: barely visible white and green glows). There's no interaction beyond optional "jolts". Friends may expect head-to-head.
3. **Jargon in the results** (low). The round table shows rivals as "cp 2", and the standings bars have no legend. "CHECKPOINT 1 / 3" can be read either as "heading to 1" or "1 done".
4. **The round-result panel covers the whole board** for the 7 s countdown (low).
5. `--menu-page=howto` is not supported (test-tooling gap). Same for Arcline.
6. Back button labelled HARDLINE (SHOOTER).

## Fun check
This is the best-looking game in the set: warm wood, depth, a dotted route line, numbered checkpoints. The bot finishes Maple Run in 14 s, so round one is easy, as intended.
