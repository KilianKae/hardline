# Puttline (simultaneous mini golf) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/golf_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/golf_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/golf_game_1.png (hole 1), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/golf_game_2.png (hole 3 Sandbar), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/golf_game_3.png (hole 4 Tide Gates, HURRY), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/golf_human_1.png / _2.png (idle human, hole 1)
Runs: `--golf --host --bot --golf-bots=3` and `--golf --host --golf-bots=3`. Logs: no errors.

## Newcomer read
Very clear. The card ("everyone putts at once. Knock rivals off line" / "Fewest strokes"), the menu paragraph, and How to Play (key table, then simultaneity, PAR / LIMIT / CLOCK, water, hazards, cup speed). The in-game footer repeats aim, power and cancel. "YOU ▼" marks your ball.

## Findings
1. **One fixed 9-hole course** (high, given the "always new levels" goal). `GolfCourses.ORDER = ["pier"]`: the same holes every match, no generation. Hole 1 "First Light" is a straight box with two posts.
2. **Things that look like balls but aren't** (medium, confusing). The yellow tee-marker dots are the same size and colour as the yellow player's ball (golf_human_1: Dimple at 502,543 next to identical tee dots at 190,360/547). The cream posts (638,398 / 638,510) look like white golf balls. Make posts look like posts and tee markers like pegs.
3. **The "HURRY! 20 SECONDS" banner is olive on green felt** (low-medium). It's barely readable (golf_game_3).
4. **The SCORES "HOLE" column means strokes this hole** while "TOTAL" means relative to par ("E", "+1"), and an orange dot means over par. That's unexplained, but golfers will get it.
5. The menu default reads "No bots (just you)" in the automated capture; real users default to 3 bots. The capture only looks contradictory.
6. Placeholder card art on the start screen.
7. Back button labelled HARDLINE (SHOOTER).

## Fun check
Clean, readable top-down greens with lively simultaneous putting and bot variety (aces, bogeys). A 40 s hole clock keeps it moving. Good party candidate once the course varies.
