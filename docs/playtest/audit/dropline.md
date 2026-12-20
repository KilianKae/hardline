# Dropline (isometric marble racing) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/marble_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/marble_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/marble_game_1.png (start, Meadow Steps), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/marble_game_2.png (course results), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/marble_game_3.png (Copper Works finish)
Run: `--marble --host --bot --marble-bots=5`. Log: no errors (host summary: 736 knocks, 5 falls, "starved 1").

## Newcomer read
The card and HOW TO PLAY are very clear: push not steer, no rails, respawn at checkpoint, knock rivals, 10-8-6-5... points, R to respawn.

## Findings
1. **Fixed course list** (high, given the "always new levels" goal). `CourseDefs.IDS = [meadow, copper, glacier, dusk]`: four handcrafted courses, the same every match. There's no generation.
2. **Name tags pile into unreadable mush** (medium). At the start (marble_game_1) "Glint", "Shale" and "Taw" overprint into "GlintShale…aw". Tags are large, have no backing, and sit over a pack of 6 touching marbles.
3. **The standings panel mixes two orders** (medium, confusing). During course 2 (marble_game_3) the rows are in race order but the numbers are match points: Cobalt 4 sits above Taw 5, and Flint 6 is last. Either show race position or sort by points, and label the column.
4. **Low-contrast HUD bits** (low). "OF 6" under "1ST" is nearly invisible against the sky. The feed line "Player781 finished 1ST" is red on an orange track.
5. **Courses are very short** (low). Meadow Steps is won in about 18 s, so a 4-course match is about 2 minutes of rolling with ~6 s results screens between. It's snappy, but it may feel thin.
6. In the automated menu capture the Bots row reads "None" while the text says "starts your own at once with bots in every empty seat". That's an automated-run default; real users get FILL. No bug, but the screenshot looks contradictory.
7. Back button labelled HARDLINE (SHOOTER).

## Fun check
It's bright and readable, with a nice checkpoint-dot progress row and a clear results table. Knocks happen constantly.
