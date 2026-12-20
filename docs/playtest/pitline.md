# Pitline playtest log

Review of Pitline (`scripts/pitline/`) after 8609423 (gentler knobs), 2026-12-19. The user found
the game too hard. Nobody had played the new knob feel by hand yet.

## How it was tested

- `tests/pitline_sim_test.gd`: physics and bots on every maze (existing).
- `tests/pitline_feel_test.gd` (new): model **people**, not bots, on every maze, with jolts on.
  - Keyboard players at three reaction times (novice 0.26 s, casual 0.2 s, expert 0.15 s). Keys
    are on/off and go through the real `PitLocal.key_knobs`. Each player sees partly where the
    ball is heading, holds a key at least 80 ms, and sometimes holds it too long.
  - A pad player with a gentle, shaky hand.
  - A zero-lag control model (`--probe`) finishes every run, which shows that the falls below
    come from human lag, not from a broken controller.
- `tests/pitline_input_test.gd` (new): real key events through Godot's `Input`: taps, holds,
  spring back, LEVEL, the couch halves, and the ball settling.
- Windowed `--screenshot` runs: solo, couch 2 and couch 4 at 1600×900, and `pitline_look.gd`.
- Headless bot races, idle-host rounds, an 8-player host, and a LAN host + join on 127.0.0.1.
- The "before" numbers come from the same feel test run on a checkout of 93a76a1, with only the
  knob helper backported.

## Findings

1. **Keyboard play was nearly impossible for people (the main "too hard").**
   - Casual keys on Maple Run, the first maze, fell **16.1 times a run** and finished 7/12 within
     120 s.
   - Switchback: 1/12 finishes. Whirlpool: 0/12.
   - The pad was fine on the first maze (25.6 s, 0.08 falls) but fell 6 times a run on
     Whirlpool.
   - Cause: three lags in a row. A held key turns the knob, the knob tilts the board, the tilt
     accelerates the ball, and on a level board the ball coasts on for 3+ s. With 0.2 s of human
     reaction time, key on/off control overshoots into holes. Changing the key mapping alone
     (key = lean target, at any speed) did not help.
2. **Jolts were unfair.** A ball resting beside a hole, nobody touching it, was knocked in by 3
   jolts in **183 of 344** positions tried.
3. **Split screen with 2 players cut off the right-hand knob and frame.** The camera was fixed for
   16:9, but each pane is 0.89:1.
4. **A new player never reached the cup against bots.** The 10 s finish grace started when the
   bot finished, about 17 s in, so the round ended at about 27 s, long before a beginner's 35-45 s.
5. **The bot ladder was flat.** Normal (16 s) was barely slower than hard (15 s), and even easy
   (23 s) beat the expert keyboard model. The default skill was normal.
6. **Nothing on the board said which checkpoint was next.** Only the HUD did.
7. **Launch bug (shared file).** In `main_menu.gd`, the Dropline merge stole Pitline's `return`.
   As a result `--pitline --host` opened the menu, never hosted, and never quit, and on a normal
   start the shooter menu ran its setup behind the Pitline menu.
8. Two bots could get the same name ("Gimbal" twice).
9. "1 resources still in use at exit": the rolling sound loop was still playing when a test quit.
   This was in the baseline too.

## What changed

| Change | Where |
| --- | --- |
| Rolling drag `AIR` 0.06 → 1.8/s: let go and the ball stops within about 1 s (top speed about 0.27 m/s) | `pit_sim.gd` |
| Keyboard knob speed 0.9 → 0.7/s (full lean after about 1.4 s) | `pit_local.gd` |
| Jolt kick never points at a hole within 3 cm, and a 0.8 s look-ahead on a copy rejects any kick that drops the ball; otherwise the board only shakes | `pit_sim.gd` |
| Bots plan with the drag (as fast as before); speeds `[0.05, 0.075, 0.17]`; easy is the default | `pit_bot.gd`, `pit_config.gd` |
| Maple Run: 3 lane-centre holes removed (12 → 9). Whirlpool: 2 corridor squeezes removed (13 → 11) | `pit_mazes.gd` |
| Cameras pull back until the box, frame and both knobs fit the pane | `pitline.gd` |
| Pulsing cyan ring over the next checkpoint, then the cup | `pit_board_view.gd` |
| Finish grace starts with the first *person's* finish (or a bot's, once no person is racing) | `pit_server.gd` |
| Unique bot names; roll loop stopped before a test quit | `pit_server.gd`, `pitline.gd` |
| How to Play and README describe the new feel | `pit_menu.gd`, `README.md` |
| `return` restored after Pitline's scene change (**shared file**, one line) | `scripts/ui/main_menu.gd` |

## Evidence (feel test, 12 runs each, jolts on)

Falls per run, then finishes out of 12. Before = 93a76a1, after = this branch.

| Maze | keys novice | keys casual | keys expert | pad casual |
| --- | --- | --- | --- | --- |
| Maple Run, before | 15.3 · 4/12 | 16.1 · 7/12 | 11.6 · 9/12 | 0.08 · 12/12 |
| Maple Run, after | 0.5 · 12/12 | 0.25 · 12/12 | 0.08 · 12/12 | 0.0 · 12/12 |
| Switchback, before | 22.2 · 0/12 | 22.3 · 1/12 | 20.1 · 5/12 | 0.6 · 12/12 |
| Switchback, after | 3.5 · 12/12 | 0.8 · 12/12 | 1.75 · 12/12 | 0.17 · 12/12 |
| Whirlpool, before | 21.7 · 0/12 | 24.0 · 0/12 | 24.7 · 1/12 | 6.0 · 11/12 |
| Whirlpool, after | 7.4 · 4/12 | 3.9 · 11/12 | 2.25 · 12/12 | 0.33 · 12/12 |

The curve now climbs (casual keys: 0.25 → 0.8 → 3.9 falls) instead of being a wall from the first
maze.

- Idle balls knocked in by jolts: 183/344 before, **0/304** after.
- With and without jolts, Whirlpool's fall counts are within noise of each other: jolts no longer
  add falls.
- Bots (`pitline_sim_test`, Maple / Switchback / Whirlpool):
  - easy 33.5 / 42.5 / 66 s
  - normal 21.5 / 26.6 / 34.5 s
  - hard 14.3 / 15.8 / 20.3 s
  - Easy and normal make no falls on the first two mazes. Easy falls a few times on Whirlpool.
- Input test: a 0.1 s tap leans the knob 0.07, a 0.7 s hold 0.49, a 1.5 s hold all the way. A
  0.8 s lean gives 0.047 m/s, and the ball stops 0.95 s after you let go.
- Runs: an 8-player host (7 bots) gets unique names, 0 rejects, and no exit errors. LAN host and
  join: ghosts and both finishes, 0 rejects, 145/131 fps. An idle host with 2 bots is still racing
  at 60 s after the bots finished at 14 s (before, the round ended 10 s after them).
- Screenshots: couch 2 now shows both knobs and the full frame. Couch 4 and solo are unchanged.
  The next ring reads clearly on maple.

## Trade-offs and open points

- **Pace.** In the feel model the drag slows a gentle pad player on Maple Run (25.6 → 45.8 s).
  That is mostly the model under-leaning: bots, which hold speed against the drag, are as fast as
  before. A good pad player might find the top speed (0.27 m/s) low. `PitSim.AIR` is the one knob
  to turn: 1.5 is a little looser, 2.5 stickier. The feel test takes `--air=`.
- **Keys might feel slow to get going.** A held key reaches half lean in 0.7 s. The models liked
  slow (0.6-0.75/s) better than fast, but they don't feel boredom.
- **Whirlpool is still a test.** Its holes sit in 3-cell corridors, where the line past them is
  about 4 mm wide. The models never use the wall as a guide, which people do, so the real numbers
  are probably better than the table.
- **Very low fps.** Under heavy machine load (4 fps), the sim's 24-step cap drops time. A guest's
  clock then falls behind the host's, and a checkpoint claim gets refused (seen once). It's
  harmless at normal frame rates.
- **Not tested.** Pad input end to end (needs a real pad), Steam, and audio levels.

## Needs a human hand-test

1. Keyboard, Maple Run, against one easy bot: is it approachable now? Does a held key feel too
   slow? Does letting go and seeing the ball settle feel natural, or like syrup?
2. Gamepad: is the top speed satisfying? Do the stick curve and dead zone feel right with the drag?
3. Jolts in a real race: still felt as a jolt, never as a cheap fall?
4. Couch duel with 2 players: framing and HUD size on a TV.
5. Whirlpool: hard but fair?

# Round 2: a fresh maze every round (2026-12-20)

The brief: the ball games must always generate new levels that a human can play and that are fun.
For Pitline, that means a seeded maze generator, on by default, with a fresh maze each round that
gets harder through a match. Every maze is validated with the human models, and the three
handmade mazes stay as an optional Classic pick. The host sends the seed and version, and a LAN
hash proves the geometry is identical.

## What was built

- **`PitGen`** (`scripts/pitline/pit_gen.gd`): (version, tier, seed) → rows. It runs five steps:
  1. A layout on a coarse block grid: lanes, columns, spiral, warren or garden.
  2. Walls opened along the route, fully or as doorways, with chicanes.
  3. Start and cup at the route's ends, and 3-4 checkpoints in doorways (the first at least 6
     cells from the start).
  4. Holes from features along the racing line.
  5. One-cell wall nubs trimmed, then the board mirrored or turned (four ways).
  
  Each board must pass `PitMaze`, then a quarter-cell route check: a route through every
  checkpoint that keeps a tier margin (6 / 3 / 1.2 mm) clear of every rim. A board that fails is
  retried with the next attempt.
- **`PitHuman`** (`pit_human.gd`): the feel test's model players, moved into the game.
- **The band check** (`PitGen.judge`, `PitGen.BAND`): casual keys race the board twice, pad and
  novice keys once each. The board is kept only if casual falls and average time land in the
  tier's band; on easy and medium the novice must finish too.
- **`PitPicker`** (`pit_picker.gd`): the host searches for the next board on a worker thread
  while the current round is raced, trying up to six seeds and keeping the first in band (else
  the nearest). Round 1's board is built at load and judged during the warm-up. Stopping a search
  waits at most a moment.
- **Difficulty through a match**: `PitMazes.tier_for(round, wins)`. With first to 3 rounds, that
  gives easy, medium, then hard. First to 1 is always easy.
- **Network**: setup carries the id (`g1-<tier>-<seed>`), the rows and their FNV hash (`geo`). A
  client races the host's rows at once, which costs a 5 ms parse and no hitch. It also rebuilds
  the board from the seed on a worker thread and logs `[pit-geo] client <id> host <h> rebuilt
  <h> match`; `geo_ok` and `geo_bad` appear in `[pit-summary]`. There is no PROTOCOL change:
  `setup` is a Dictionary that gained the keys `rows` and `geo`.
- **Look**: five wood themes by seed (maple, birch, cherry, oak, ash: floor, walls, frame and
  felt), with light floors so the holes read and walls a different tone from the floor.
- **Menus**:
  - Custom game has "Mazes: Fresh every round / Classic, from …", and `--pit-maze=fresh|<classic>`
    and `--pit-seed=` set the same from the command line. The config key moved to `mazes`, so an
    old classic pick doesn't hide fresh mazes.
  - Records are kept for classic mazes only.
  - The start-screen card has a `preview` script (`pit_preview.gd`) that shows real fresh boards
    with a ball rolling the line.

## Calibration: the bands

References are the classic mazes, played by the feel test's models (12 runs each, jolts on):
- Easy is **Maple Run**.
- Medium is **Switchback**.
- Hard sits between Switchback and **Whirlpool**. Whirlpool itself is too punishing for a match's
  closing rounds: novices finish it 4 times in 12.

| Model | Maple Run | Switchback | Whirlpool |
| --- | --- | --- | --- |
| keys casual | 0.25 falls · 31 s | 0.83 · 41 s | 3.92 · 70 s (11/12) |
| keys novice | 0.50 · 48 s | 3.50 · 78 s | 7.42 · 104 s (4/12) |
| pad casual | 0.00 · 46 s | 0.17 · 57 s | 0.33 · 78 s |

The first sweep, with tier 2 holes at 13-17, was too easy: casual 1.1 falls, 40 s. Raising the
holes to 16-21, tightening offsets to 0.8-1.3 cells and the margin to 1.2 mm, with more spirals and
warrens, brought it to 2.3 falls and 48 s. Trimming the wall nubs and adding hard gardens later
eased it a little again.

## Evidence

- **204 seeds a tier** (`pitline_gen_test --seeds=34 ×6 shards --models=novice,casual,pad --runs=2
  --bots`), 612 boards:
  - Every board built, with no classic fallback.
  - The same seed gives the same rows, and PitMaze accepts every board.
  - Build time averages 70-340 ms with the machine at load average 60-100. It runs on a worker
    thread in game, so it never shows.
  - Normal bots finished **612/612** boards and easy bots 611/612.
  - Host band check: easy 202/204 accepted, medium 198/204, hard 160/204 (33 rejected as too
    easy, 11 as too hard). A rejected board is replaced by the next seed.
  - What players get, the accepted boards, raced by the models (falls per run · median time):

| Model | Easy (202) | Medium (198) | Hard (160) |
| --- | --- | --- | --- |
| keys casual | 0.12 · 24 s | 0.57 · 33 s | 1.62 · 44 s (p90 3.0 falls) |
| keys novice | 0.17 · 35 s, 100 % finish | 0.71 · 49 s, 99 % | 2.37 · 69 s, 90 % |
| pad casual | 0.00 · 37 s | 0.00 · 49 s | 0.03 · 58 s |
  
  Each tier sits where it should: easy is a touch kinder than Maple Run, medium about
  Switchback, and hard between Switchback and Whirlpool.
  - By layout (casual falls on hard): gardens 0.9, spirals 1.4, columns 1.7, warrens 2.3.
- **LAN hash**:
  - Host and join on 127.0.0.1 over 7 rounds and 2 matches: 7/7 `[pit-geo] client … match`,
    `geo_ok 7 geo_bad 0`, 0 rejects, 0 dropped.
  - The bug hunter saw 0 mismatches in about 45 client checks, including late joiners.
- **Screenshots**: 18 generated boards (`test-output/gen/`, the `v2-` ones after the fixes), all
  five themes, solo and couch HUD (`test-output/r2/`), and the card preview.
- **Classic feel test**: the same numbers as round 1. The models moved into `PitHuman` without
  changing a run.

## Playtest (subagents and me)

A first-time player review, every screen:
- The countdown blurb ran off its line.
- Split-screen HUD text was about 8 px.
- The home page was clipped on the right.
- How to Play was a wall of text, and the Jolts stepper text overflowed.
- Easy boards were all the same 3-lane snake.
- One-cell wall nubs looked like bugs, and checkpoint 1 sat next to the start.
- Maple walls were pale on a pale floor, and ghosts were nearly invisible.
- The results footer said "next" twice.

All fixed (c24cca7): boards are mirrored or turned four ways, nubs are trimmed, checkpoint 1 is at
least 6 cells out, the countdown text has two lines, panes are sized by width, ghosts have a
glowing ring, the How to Play text leads with the goal and keys, and the wording is tightened.

A bug hunter covered late joiners, leavers, 1 and 8 players, and the party flow:
- **A peer joining in the last ~1.5 s of a countdown had every claim refused.** Its clock
  started after the GO. Fixed: the host notes when each ball was first reported rolling and
  allows that late start, up to 3 s. The same replay now gives 0 refusals (it had 3).
- **When the host stalled, guests were refused for being "ahead"**: 21 refusals in one round of
  an 8-player run under load. The host's physics clock lost time. Fixed: the ahead check also uses
  the wall clock. Refusals now log which check failed. The dead `Net.ping_ms()` allowance, which
  is always 0 on the host, is gone.
- **A party game came up in split screen** after the host had played a couch duel. Fixed:
  `PitConfig.couch` is cleared when the game ends and ignored in a party.
- Fine:
  - Late joiners in the race, the grace window and results, and just after a maze was announced.
  - A client quitting or killed mid-race. The host quitting mid-search, which stops in ≤ 303 ms.
  - A solo host, and 8 players, with a 9th refused.
  - The party test (`--party-games=pitline,…`): back to the party view every time.
  - `qa_run proto leave fuzz cycle`.

**Damping** (me, scripted real key presses):
- A 0.8 s hold gives 4.7 cm/s. Let go and the ball rolls 2.8 cm and stops in 0.9 s. A real board
  with no drag (rolling resistance only) rolls about 11 cm over 1.4 s or more.
- A 1.5 s hold gives 16 cm/s, and after letting go the ball rolls another 12 cm in 1.5 s.
- Taps feel like a real board. At speed it stops about 4× sooner than a real labyrinth, like a
  board with a felt top. That is the round-1 trade (`PitSim.AIR` 1.8) that made the game
  approachable. I'd keep it, but only hands can tell whether it reads as natural or as syrup.

## Open points

- The band is judged by models. The casual pad model almost never falls, so for the pad it
  measures time only. Real pad players will fall more.
- The ahead and late-start allowances let a cheating LAN peer shave up to ~3 s. That's fine for
  a party game; it was 1.5 s before.
- `PitGen.VERSION` stays 1 because nothing shipped. Bump it whenever the same seed would give
  other rows. Peers on another version race the host's rows, so nothing breaks.
- The `preview` key in `Games.LIST` is documented, but `GamePreview` on main doesn't load it
  yet. Pitline's built-in vignette shows until the start-screen session wires it in.

## Needs a human hand-test (round 2)

1. Play a full first-to-3 match against an easy bot on the keyboard. Does easy → medium → hard
   feel like a fair climb? Is hard too hard?
2. Damping: natural, or syrupy at speed? (`--air=1.4` in the feel test shows what a looser board
   costs.)
3. Do the five themes and the mirrored layouts make each round feel new?
4. Couch duel on a TV: is the HUD size right now?

## Round 2, part 2: the first-time audit of main (52b13fe)

The audit ranked Pitline 10th of 13. Its first point, three fixed mazes, is what the generator
fixes. The other points:

- **The "duel" played like a time trial: rivals were faint ghosts.** Fixed:
  - Rivals are now nearly solid coloured balls with a floor ring and their name floating over
    them. Names that would overlap stack one line apart, so a pack at the start stays readable.
  - The top-left panel shows your place ("1ST", "OF 4").
  - Every checkpoint gives you a split: "FIRST TO 2", or "+0.8 s · AMY WAS FIRST".
  - The feed tells you where each rival stands against you ("Pinion at 2, 6.8 s behind you").
  - "YOU TAKE THE LEAD" and "AMY TAKES THE LEAD" callouts, held 0.6 s against flicker and at
    most every 3 s.
  - Screenshots: `test-output/r3/before_*.png` and `after_*.png`.
- **Jargon.**
  - "CHECKPOINT 1 / 3" now reads "NEXT: CHECKPOINT 2 OF 3", then "NEXT: THE CUP!", then "IN
    THE CUP".
  - An unfinished row in the results says "reached 2 of 3".
  - The standings have a "HOW FAR" column head, a place number per row, and "FIRST TO 3 WINS"
    over the round pips.
- **The round panel covered the board.** The table now shows for 3.5 s, then shrinks to a strip
  along the bottom: who won, what's next and in how long.
- **`--menu-page=howto` did nothing.** The Pitline menu now opens any of its pages from the
  switch (home, custom, couch, join, howto).
- **The back-button label** is being fixed by the start-screen session.

Also this pass:
- **Steam ids.** Every player id in Pitline's messages, rosters, results and splits is a plain
  Variant int, which is 64-bit. There are no PackedInt32Arrays of ids. The only
  `PackedInt32Array`s hold maze cells and hole indexes.
- **Card preview.** Main's `GamePreview` now loads `preview` scripts, so Pitline's start card
  shows real fresh mazes. The preview reads the card's `hot` from its parent.
- **A bug caught in testing.** The rival name tags first used `UiTheme.bold_font()`. That pulled
  the UI, and with it the Audio autoload, into the board view. The headless input test then
  compiled `PitLocal` without its static knob speeds, and every key read 0. The board view now
  builds its own font.

Re-run after the merge with main (52830e3), at most two Godot processes at a time. All pass:
- `pitline_sim_test` and `pitline_input_test`.
- A LAN host and client on 127.0.0.1: 4/4 `[pit-geo] … match`, 0 refused, 0 resets, 0 dropped.
- `party_test --party-games=pitline,tilt,pitline --party-clients=1`.

# Round 3 (2026-12-20): quick play, the first seconds, robustness

Merged main a1086cb (PROTOCOL 16). Main's shorter card win line is kept: "Roll through 1, 2, 3,
then into the cup. First in wins." It fits on 2 lines.

## Changes

- **SkillLadder (QUICK PLAY only).**
  - PLAY hosts with `PitConfig.quick` set. Bots use `SkillLadder.quick_skill("pitline")`, where
    0/1/2 map to PitBot easy, normal and hard, and quick play always races at least one bot.
  - Under PLAY, the menu says "VS EASY BOTS · A FRESH MAZE EVERY ROUND".
  - At the match's end, `SkillLadder.report("pitline", won)` runs once. It never runs for a
    custom game, a couch race, a party, a joined game or a match with other people in it.
  - Check: `--pit-quick --pit-wins=1 --bot` printed "quick match won: next quick play uses
    normal", then "hard". `skill_ladder_test` passes.
- **The start-screen card.** "FRESH MAZE · EASY" sat on the bottom of the maze drawing. The tag
  now has a column of its own on the left (FRESH / MAZE / tier in gold), and the board is drawn
  full height on the right, about 40 % bigger than before. See `test-output/r3/hub_1.png`.
- **Name tags on split screen.** They are 1.8× larger on a split pane (`pitline.gd TAG_SPLIT`,
  one constant to tune on a TV). See `test-output/r3/couch2_1.png`.
- **You warm up on the board you race.**
  - Before, the first fresh board was built at load and judged during the 2.5 s warm-up. If it
    fell outside the band (it did in my first timing run: "hard"), the countdown swapped it.
  - Now the menu starts that search as soon as it opens (`PitServer.head_start`). The game takes
    it over and the swap no longer happens.
  - The search stops if you leave the menu for anything but a hosted Pitline game.
- **Round-2 leftovers.**
  - "N s LEFT" has a dark backing.
  - In a party, the results footer adds "ESC: back to the party". ESC on the results focuses the
    pause menu's BACK TO THE PARTY button, which is labelled by `Party.leave_label`.
  - Things to tune by hand, one constant each:
    - Damping: `PitSim.AIR` (1.8).
    - Difficulty bands: `PitGen.BAND`, with hole counts in `PitGen.HOLES`.
    - Late-start allowance: `PitServer.START_MAX` (3 s).
    - Split-screen tags: `TAG_SPLIT`.

## The first 30 seconds (measured)

`--quick-play` from the Pitline menu, on a private discovery port, `[pit-time]` lines:

| Step | Time |
| --- | --- |
| Card click to Pitline menu ready | ~0.3 s (menu built in 236-260 ms) |
| PLAY to board on screen | 1.36 s (mostly QUICK_WAIT 1.2 s, the LAN look for open games; only if PLAY comes in the menu's first 1.2 s) |
| Board on screen to ball under your control | 0 s: the warm-up is free rolling |
| Board on screen to the race's GO | 6.0 s (2.5 s solo warm-up + 3 s countdown) |

So the first fun moment, tilting the ball around the board, comes about 2 s after the card click
plus the human's PLAY click. The first race moment comes about 8 s after the click, well under
15 s. I kept the 3 s countdown: it shows the maze name and its one-line hint.

## Robustness

- **10 minutes solo**, a host with autopilot and 3 bots: 17 rounds over 6 matches, 0 refused
  claims, no ERROR, SCRIPT ERROR or leak lines.
- **3-player LAN** (host + bot + Leaver, then Late), at most 2 Godot processes:
  - Leaver quit mid-match at 85 s, and Late joined after.
  - 7/7 `[pit-geo] … match`, 0 refused claims, 0 resets, 0 dropped, no errors.
- **Party:** `party_test --party-games=pitline,tilt,pitline --party-clients=1` passed.
- `pitline_sim_test` and `pitline_input_test` pass.

## Still needs human hands

- Is `TAG_SPLIT` 1.8 right on a real TV from the couch?
- Damping feel, `PitSim.AIR`.
- Does the easy → hard climb feel fair over a full match (`PitGen.BAND`)?
- Does the ladder's step-up after one quick-match win feel right? (That's SkillLadder's shared
  rule.)

## Round 3, part 2: audit 2 of main (5bad114, ranked 9th)

- **Easy mazes looked alike.** Seeds 777 and 31337 both gave a mirrored "Cherry Switchback".
  The seed does change the layout, but easy drew from only three layouts, and the wood is
  `posmod(seed, 5)`, so 777 and 31337 both landed on cherry. Fixed in two ways:
  - **More easy layouts.** Easy now draws from lanes ×2, columns ×2, garden and warren.
    Spiral never passes the easy margin, so it stays out. `PitGen.VERSION` goes 1 → 2, because
    the same seed now gives other rows. Easy over 40 seeds: 39/40 accepted, with columns 15,
    garden 10, lanes 7 and warren 7. Before: lanes, columns and garden only. Novices finish
    100 % of them, median 35 s.
  - **No repeats round to round.** The next round's search skips seeds with the same wood
    before building, and boards with the same layout before judging, except on its last try.
  - LAN host and join, 4 rounds: Birch Switchback → Oak Whirl → Birch Garden → Oak Switchback,
    4/4 geo match.
  - The host's round line now names the board: "round 1 on g2-0-565456 (Birch Switchback)".
- **The intro, the countdown digit and the rival tags printed over each other.** Fixed:
  - The countdown is one panel low on the screen, off the board's play field: the maze name
    and its hint on the left, the count (60-78 px, not 96-146) on the right.
  - Callouts ("FIRST TO 2") sit higher, at 25 % of the height.
  - A pack of rivals shows one tag, "Gimbal +2", instead of a block of names (`PACK`, 2.2 cm).
  - See `test-output/r3/a2_1.png` and `a2_2.png`.
- **A winner who leaves voided the round.** `_winner` pointed at a player who was gone, so the
  log said "nobody finished". Now a finisher who leaves stays in that round's table as "Name
  (left)" with their time and their win. Nobody inherits it, and a match is never won by
  someone who is gone.
  - Replay: a client won in 8.72 s and was killed 8 s later. The host logged "round 1 on …:
    Winner wins in 8.72 s", and round 2 went on normally.
- **Rounds are short** (easy about 10 s for the autopilot). The autopilot is the expert model.
  The casual model takes 24 s on easy, 33 s on medium and 42 s on hard, so a first-to-3 match
  for people runs about 2-3 minutes. I left it; the band is the knob (`PitGen.BAND`).

Tests after all of this: `pitline_gen_test --seeds=16 --bots` on all tiers, plus sim and input:
all passed.
