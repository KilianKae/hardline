# Teeterline playtest log

Round 2 review of Teeterline (`scripts/stack/`), 2026-12-20. The goal: fun, makes sense, and
playable by a person rather than only by bots.

## How it was tested

- **`tests/stack_feel_test.gd` (new): models of people.** They play through real key events
  (`Input.parse_input_event`) at human timing.
  - Three profiles. Novice: 0.42 s reaction, 0.55 s thinking, sloppy aim, no early release.
    Casual: 0.30 s, 0.40 s. Expert: 0.20 s, 0.25 s.
  - Taps last 60-160 ms. Long moves are held and let go a little early, the way people do.
  - Each profile plays next to an easy, a normal and a hard bot, all with the same deal.
  - Every lost block is classed as **own** (the block was never steady), **knocked** (a steady
    block fell within 3 s of a drop) or **creep** (a steady block fell on its own).
  - It also reports control quality: seconds from spawn to lined up, and overshoots per piece.
- **A stability bench** (scratch, not kept): bots of every skill on 5-10 towers for 90 s, one
  physics setting at a time.
- **Windowed `--screenshot` runs at 1600×900:**
  - race, survival, 8 players (1 + 7 bots), results, How to Play, the start-screen hub;
  - collapses frozen frame by frame (seed 3017).
- **Headless runs:**
  - an 8-player host over 4 rounds, with a new `[stack-round]` line per round (blocks, losses,
    hexes sent/got per player);
  - a LAN host plus a joining client on 127.0.0.1;
  - `tests/party_test.gd` with `--party-games=stack`: start screen → party → Teeterline →
    leave → party view.
- **Two first-time-player reads** of the screenshots: a subagent's, and the shared audit
  (`docs/playtest/audit/teeterline.md`).

## Findings and fixes

1. **Most lost blocks were not the player's fault.** The normal bot lost 0.48 blocks per block
   placed. Of those losses, 63 were knocked and 66 crept, against 38 that were its own: steady
   towers fell apart by themselves.
   - Cause: every tetromino was four square colliders. The seams caught on each other, and the
     solver let tall stacks buzz apart.
   - Fix 1: each piece is now one box per straight run of cells (`StackPieces.boxes`).
   - Fix 2: 48 solver iterations, up from 24.
   - Steady-block losses on the bench (10 towers each), before → after:

     | Bot | Before | After |
     |---|---|---|
     | Normal | 60 | 40 |
     | Hard | 74 | 43 |

   - Feel test, expert players: 0.12 blocks lost per block, 1 creep in 12 races.
   - Tried and dropped: mortar damping, contact bias, penetration and sleep changes (noisy or
     worse).
2. **Collapses were unreadable.** A tall tower falls over before you see why.
   - Fix: a steady block that starts sliding or tipping glows red (`F_SLIP`), so you see the
     weak spot before it goes.
   - The survival callout now says why a life went: "−1 ♥ knocked loose" or "−1 ♥ slid off".
     It shows only when the collapse actually cost one (one collapse = one life, on a 2.5 s
     window).
   - The in-game survival line now matches How to Play: "Each collapse (blocks falling off
     together) costs a life".
3. **Experts lost blocks to blind drops.** Their bad drops scored −15 to −19 on the bot's own
   scale: edge spots, taken because they couldn't see where the piece would land.
   - Fix: a faint landing ghost under your own falling piece.
4. **Survival rewarded slow play.** Blocks came 0.4 s after the last one landed and sped up per
   block placed, so a quick dropper built taller and died sooner. Casual players lived 73 s and
   the easy bot 121 s: FAIL.
   - Fix: survival now runs on **one shared beat**. Every tower gets a new block on the same beat,
     which quickens from 3.0 s to 1.6 s over 150 s, and blocks fall to match it. Dropping fast
     buys thinking time, not extra height.
   - A bar under NEXT, with "in 1.2 s", shows when the next block comes.
   - Bot taste: bots now weigh flatness more (`TASTE` [2.2, 0.9, 0.3]), because the old weights
     lost to people on the beat.
5. **Key repeat made people overshoot.** Casual players overshot their target on 0.54 of all
   pieces.
   - Fix: repeat delay 0.17 s → 0.20 s and repeat rate 0.065 s → 0.09 s.
   - Casual overshoots dropped to 0.23 per piece. Experts were not slowed (0.97 s from spawn
     to lined up).
6. **Eight players means a hex every couple of seconds.** In the 8-player host each player sent
   and got 2-7 hexes per round, about 3-4 a minute. The fun is in the chaos, but the feed was
   unreadable.
   - Fix: with more than 4 players the feed lists only hexes you sent or got. Rival panes still
     flash when they are hit.
   - Fix: feed lines sit on a dark strip (they were orange on an orange sunset).
7. **Screen readability**, from the newcomer reads:
   - The ribbon ran through the HEX METER and NEXT panels. They are now opaque.
   - "HEX READY: RUSH" didn't say which key. It now says "· press E" (or ENTER or Y, per
     device).
   - The results screen didn't say why the round ended. It now does, e.g. "Keystone held the
     ribbon for 3 s", "Time up: nobody held the ribbon, the tallest tower wins", "X is the last
     tower standing".
   - The HOLD banner read "HOLD 2.6", which could mean held or left. It is now "HOLD ON 2.6 s",
     low in your own pane, clear of the ribbon and the callouts.
   - With 3 rivals the 2×2 grid left a black corner. A short last row now stretches to fill it.
   - The keyboard hint now names turn-back (Q / .).
8. **Party.**
   - QUICK GAME inside a party now hosts for the party, instead of looking for a LAN game to
     join.
   - Joining an address is refused in a party.
   - Cancel no longer calls `Net.leave()` in a party.
   - LEAVE GAME uses `Party.leave_label`.
   - The back button reads ALL GAMES.
9. **Start-screen card.** It is now its own picture (`stack_preview.gd`): blocks drop onto a stone
   plinth under a sunset, the tower sways, the ribbon flashes when it's reached, and the last block
   teeters and tumbles off.
   - `game_preview.gd` got the same small `preview` hook as the Dice branch, line for line, so the
     two merge cleanly.

## Numbers after the fixes

Feel test, 12 runs per profile and 18 per bot, `--fixed-fps 60 --frame-delay 0`:

| | Race finished | Median finish | Survival median alive | Lost per block (race) | Overshoots per piece |
|---|---|---|---|---|---|
| Novice | 10/12 | 100.5 s | 60.6 s | 0.32 | 0.70 |
| Casual | 12/12 | 66.3 s | 82.7 s | 0.12 | 0.28 |
| Expert | 12/12 | 49.9 s | 96.0 s | 0.16 | 0.15 |
| Easy bot | 18/18 | 84.5 s | 83.6 s | 0.16 | |
| Normal bot | 18/18 | 56.2 s | 99.4 s | 0.14 | |
| Hard bot | 18/18 | 47.6 s | 99.0 s | 0.13 | |

The feel test passes: experts finish every race, and casual players (82.7 s) now outlast the easy
bot (83.6 s) in survival, within its 0.8× bar.

- Before the fixes, survival: casual 73 s vs easy bot 121 s (FAIL).
- Before the fixes, race: novice 7/8 at 118 s, with 0.43 lost per block.
- Party test (`--party-games=stack`): everyone in after 0.2 s, and everyone back in the party
  view after leaving.

## What still needs real hands

- **Does the wobble feel fair to a person?** The red slip glow and the "knocked loose" callout
  explain a collapse, but only a human can say whether a collapse feels earned.
- **Novices against the normal bot.** A novice model needs about 100 s to reach the ribbon and
  the normal bot about 58 s. A race ends 2.5 s after someone holds the ribbon, so a beginner
  will lose race rounds to normal bots. Easy bots (87 s) are the fair choice for a first match.
  Consider whether QUICK GAME should pick easy bots.
- **Beat pace.** 3.0 s → 1.6 s over 150 s is tuned on models. People may want it gentler at the
  start.
- **Gamepad.** The pad was not tested beyond the help text: stick repeat and the turn buttons
  need a real pad.
- **Speed under load.** The shared audit saw fps 5 with about 90 Godot processes running. On a
  quiet machine an 8-player host ran at about 145 fps headless.

# Round 3 (2026-12-20)

Brief: `docs/playtest/ROUND3.md`. Main (a1086cb, PROTOCOL 16) merged in first.

## Changes

1. **Quick play follows the `SkillLadder`.**
   - PLAY starts the bots at `SkillLadder.quick_skill("stack")`, and the button shows the level
     ("EASY BOTS").
   - Quick play never runs without bots: with 0 picked in CUSTOM GAME it brings 3
     (`StackConfig.bot_count`).
   - The local player's match result is reported once per match, only for a quick game hosted
     here with nobody but this player and bots (no couch, no LAN guests, no party). It prints
     `[stack-ladder]`.
   - CUSTOM GAME keeps the picked skill.
   - `stack_sim_test` checks the ladder: easy first, a step up after a win, custom untouched.
   - This answers round 2's "beginners lose to normal bots": a newcomer's first quick match is
     against easy bots, whose race median is 84-98 s, against the novice model's 90-118 s.
2. **The survival beat was too fast early for beginners. Measured, then changed.**
   - The feel test now reports the share of pieces each model player lines up before the piece
     lands, for the first 60 s and after.
   - Before: the novice lined up **65%** in the first minute and 38% after (casual 95% / 79%).
     Early blocks fell from spawn in 2.7 s whatever the beat, because the fall speed is clamped
     at `FALL`.
   - Now: `FALL` 2.4 → 2.0 cells/s, `BEAT_START` 3.0 → 3.6 s, and `BEAT_FALL` 0.85 → 1.0, so a
     block falls for the whole beat.

     | Survival | Lined up in time, first 60 s / after | Median time alive |
     |---|---|---|
     | Novice | 88% / 67% | 85.6 s (was 60.6 s) |
     | Casual | 99% / 88% | 101.8 s (was 82.7 s) |
     | Expert | 100% / 97% | 105.7 s |
     | Easy bot | | 117.6 s |
     | Normal bot | | 122.9 s |
     | Hard bot | | 112.5 s |

   - The bar holds: casual is 0.87× the easy bot (the test fails below 0.8×).
   - Race is not hurt. Experts hold DROP, so on a fresh deal set (`--seed=9300`) they finish in
     55.6 s with `FALL` 2.0 against 58.3 s with 2.4, at 0.11 lost per block both.
   - Novices line up 88-93% of race pieces in time (72-80% before). A novice who never presses
     DROP builds a little slower on some deals (90-118 s across the two deal sets).
3. **The first 30 seconds.** `tests/stack_first30_test.gd` is new. On the real path it goes start
   screen → Teeterline card → menu → PLAY (quick) → game, then times your first block landing.
   - Before: the first block landed untouched at **10.3 s**.
     - The solo warm-up (3 s) was shorter than one fall from the 8-cell spawn (3.3 s).
     - The 3-2-1 then wiped the practice tower and left an empty plinth for 3 s.
   - Now:
     - Blocks spawn 6.5 cells above the top (`SPAWN_MIN` 8 → 6.5).
     - The practice tower keeps building through the 3-2-1, resetting to the round's deal at GO.
     - The controls line stays up through the count.
   - Result: the first landing comes **3.9 s** after the card press, untouched, or **1.9 s**
     holding DROP. The game scene is up at 1.4 s.
   - With a person's reading time on the menu, that is well under 15 s.
4. **Party.** On the match results, the party host's ESC / B takes everyone back to the party
   view, and the footer says so ("Rematch in 11 · ENTER / A: rematch now · ESC / B: back to the
   party"). The pause menu's BACK TO THE PARTY works there too.
   - `party_test --party-games=stack`: everyone in after 0.2 s, and everyone back after leaving.

## Robustness

- **10 minutes solo**, host with 5 bots, `--verbose`, real time:
  - 7 rounds over 2 matches; 0 ERROR or SCRIPT ERROR lines; no ObjectDB leaks (only the engine's
    usual orphan-StringName lines at exit); 145 fps.
  - A stranger's client from another session found the game on the shared LAN beacon and joined
    mid-match. It was a real late joiner and played on fine.
  - 3 hex or finish claims were refused over the run. They were races with targets going out,
    not bugs.
- **LAN host + a leaver + a late joiner**, on a private discovery port, never more than 2
  processes:
  - Alice played round 1 and left. Bob joined between rounds and played the survival round.
  - 0 errors, 0 rejects, and every peer reported `rejects 0`.
- `stack_sim_test` (now with the ladder checks), `proto_test` and `skill_ladder_test` all pass.

## Still needs real hands (and the knob to turn)

- **Collapse fairness:** the slip glow's thresholds `SLIP_V` / `SLIP_W` and the one-life window
  `COLLAPSE` (2.5 s), in `stack_tower.gd`.
- **Beat pace:** `BEAT_START` 3.6, `BEAT_END` 1.6, `BEAT_RAMP` 150 and the base fall `FALL` 2.0,
  in `stack_tower.gd`.
- **Gamepad stick feel:** `REPEAT_DELAY` 0.20 and `REPEAT` 0.09 in `stack_local.gd`, shared with
  the keys.
- **Ladder steps:** whether one match win is the right step up. That's SkillLadder's
  `STEP_DOWN_AFTER`, shared by all games.

## Audit 2 (main 5bad114)

- **FROST callouts were low contrast and printed over the ribbon.**
  - Hex callouts now sit on a dark strip in a lighter tint of the hex's colour.
  - The "ICY PIECE NEXT" / "RUSH ×n" / "GUST" note moved off the ribbon onto its own dark tab
    under the NEXT box it describes.
  - Checked by forcing FROST and RUSH onto the local tower in a windowed race.
- **The collapse rule's wording differed between screens.** The round intro, How to Play and the
  README now all say "blocks falling off close together" (How to Play adds "within 2.5 s").
- **Race rounds could run long.** `RACE_LIMIT` 150 → 120 s: after 2 minutes the tallest tower
  wins (How to Play and the README say so).
  - The models: easy bots finish in 84-98 s and novices in 90-118 s, so a slow table now ends a
    little sooner and is ranked by height.

# Round 4 (audit 3, main ba033d4)

Done (cut short by the usage limit):
- The survival countdown rule is two short lines on solid plates, shrunk to fit the pane (it used to run off the left edge).
- The key hint shows only until you have moved twice and turned once, never after round 1 starts, on a plate above the bottom bar.
- Hexes are explained. The first time you hold each kind, a line says what sending it does. A hex you get names who sent it ("GUST FROM GABLE!"). The first one you get adds "Rivals earn hexes with clean drops, and so do you". A collapse within 12 s of a hex is blamed on it ("GUST HEX KNOCKED BLOCKS OFF", or "-1 ♥ the BLOAT hex did it"). Sending one shows "SENT X → NAME".
- Something happens within 10 s: meters start each round at `OPENING_CHARGE` = 3 pips. Before: the first hex reached the player at 19-23 s. After: HEX READY at about 4 s, and bots' first hexes at 10-12 s (3 easy-bot seeds).
- YOU: own pane, feed ("Gable hexed YOU: GUST"), podium and why-won line. Results title "YOU WIN ROUND n!" / "YOU WIN THE MATCH!" in gold with confetti and the win sound. A loss says how close: "YOU: 2ND, 1.4 m short of the ribbon", "the last tower to fall", round wins so far.
- Race place tab under the hex meter ("1ST of 4").
- Callouts, feed, bottom bar, FINISH label and HOLD banner all sit on solid dark plates.
- Four skies (DUSK, DAWN, NOON, NIGHT), picked from the round's deal, so the first look differs between launches. The menu backdrop is random too.
- Evidence: test-output/r4noon_1..9.png (NOON, the brightest sky).

## Round 4, finish (screenshots and tests)

- Night (darkest) and noon (brightest) skies, fresh shots after the layout fixes:
  - test-output/r4night_2.png: the survival countdown's two plates, which fit.
  - r4night_4.png: "-1 ♥ slid off" on its plate.
  - r4noon_1.png: the key hint above the bottom bar.
  - r4noon_4.png and r4loss_2 (first run): the "1ST/4TH of 4" tab under the meter, and the FINISH plate on both skies.
  - r4explain_3.png: "HEX READY: RUSH" with "RUSH drops a rival's next 3 pieces fast" under it, then "SENT RUSH → KEYSTONE".
  - r4explain_8.png: "RUSH FROM KEYSTONE!" with "Rivals earn hexes with clean drops, and so do you".
- Fixed after the shots: explaining lines overlapped the callout above them. Callouts now stack oldest first, each plate below the last, so the explanation sits under its headline. The first hex's headline stays up as long as its explanation (3.6 s).
- Loss lines on screen:
  - Survival, r4night_6.png: "PLINTH WINS ROUND 1" / "YOU: 3RD, 2 towers outlasted you".
  - Match end, r4loss_2.png (second run): "PLINTH WINS THE MATCH" / "YOU: 3RD, 4.6 m short of the ribbon · 0 of 1 round wins".
  - Win, from the earlier noon run: "YOU WIN ROUND 1!" with confetti.
- Tests:
  - `stack_sim_test`: all passed, including the new opening-charge check.
  - `stack_first30`: 4.6 s to the first landing untouched (3.9 s in round 3, measured while a windowed run was going), 1.9 s with drop. Both pass.
  - `stack_feel` race and survival: the same numbers as round 3. The feel test has no hexes, so the opening charge doesn't reach it.
    - Race: novice 89.9 s, casual 69.9 s, easy bot 98.2 s.
    - Survival alive: novice 85.6 s, casual 101.8 s, easy bot 117.6 s.
  - The "Identifier not found: Audio" compile errors at the top of the feel test are an old first pass (SceneTree scripts compile before autoloads). The run itself is fine.
- Hexes against hard bots: they send their first hexes 4 s into the build (wait 0.3-1.2 s), so a race opens with a burst of 3.
- Finding, not fixed: **an idle player sometimes beats easy bots in a race.** With no input, each piece lands dead centre, and the narrow tower can reach the ribbon quickly. Over 6 idle-vs-3-easy rounds the idle player won 3: two windowed seed-8 rounds (33.5 s, 50.5 s) and 1 of 4 headless seeds. Easy bots build wide and low (median finish 98 s). This predates round 4. Possible knobs: easy bots' REACT/plan width, or a slight random sideways nudge for an idle spawn.
- The fast-run audio leak is left to the parent session (shared Audio code).

## Round 4 follow-up: idle must not beat easy bots; test exits (main 70c7850)

**Idle vs easy bots.** There's a new `idle` profile in `stack_feel_test`: a player who never presses a key. Each run also counts, per profile, how often that player beats the easy bot dealt the same blocks. In a race that means reaching the ribbon first; in survival, outlasting it.

| Race, head to head with one easy bot | idle beats easy | novice beats easy | easy median finish | novice lined up in time (first 60 s / after) |
|---|---|---|---|---|
| Before (main) | 6/16 | 4/16 | 89.7 s | 93% / 88% (round 3) |
| Nudge 0.5-1 cell only | 2/16 | 5/16 | 98.9 s | |
| + easy bots taller (height weight 0.7) and narrower | 1/16 | 2/16 | 89.6 s | |
| Height weight 0.85 + narrow 0.25 | 2/24, 3/24 (two seed sets) | 10/24, 7/24 | 95-100 s | |
| Nudge 0.5-2.5 cells + narrow 0.25 | 3/40, 4/40 | 17/40, 11/40 | 86-99 s | 81% / 79% |
| **Shipped:** nudge 0.5-1.5 cells, race only; easy narrow 0.25; easy race reaction 0.4 s | **3/40, 4/40** | **16/40, 8/40** | 89-101 s | 85% / 83% |

- **Real games** (idle human against 3 easy bots, race rounds, hexes on, 8 seeds): idle won 2 rounds of 34 (6%). Before, it won 4 of the 10 rounds I logged.
- **Survival is untouched.** The nudge and the easy-bot changes are race only. The round 3 survival numbers come out identical (easy 117.6 s alive, novice 85.6 s). An easy reaction of 0.4 s in survival had left easy bots dying before an idle tower (idle beat easy 3/12).
- **Not monotonic.** Always nudging 1.5-2 cells let the idle tower stack two side columns: idle won 10/40. Wider random offsets are what break it up.
- **Taller didn't work.** Building easy bots taller (height weight 0.7-0.85) made them too quick for the novice (about 2 races in 10), so only the narrowing stayed.
- **Cost to newcomers.** In a race the novice now lines up in time 85% of the time early (93% before), because every piece needs a move.
- **Noise.** The head-to-head numbers swing ±3/40 between identical settings, because all towers share one physics world. The feel test fails if idle beats easy in more than 15% of runs (`IDLE_WIN_MAX`).
- **sim test:** a new check that race spawns are nudged 0.5-1.5 cells either way, the same for the same deal. The landing check spawns centred.

**Test exits.** `stack_feel_test`, `stack_sim_test`, `stack_first30_test` and `stack_look` quit through `_quit()`, which awaits `Audio.release_all()`. Per-frame callbacks stop while that runs; first30 no longer returns true from `_process`, which would quit at once. The sim test also frees its host `Node`. Fast fixed-fps runs of all four now end with no leaked instance and no resource still in use.

**SCRIPT ERRORs in `-s` runs** (parent's report, main 70c7850):
- **Cause.** `stack_feel_test` logged "Identifier not found: Audio" (ui_theme.gd:182) and "Failed to compile depended scripts" before its first line, yet still exited 0. The chain was `StackLocal` (an unused `var view: StackView`) → `StackView` (fonts from `UiTheme`) → `UiTheme` (`Audio` in a button callback). A `-s` script compiles before the autoloads are registered.
- **Fix.** The unused field is gone, and `StackView` loads `ui_theme.gd` by path at run time for its fonts. `ui_theme.gd` itself is shared, so I left it alone. The feel test now logs no SCRIPT ERROR.
- **Catching them.** `tests/stack_error_watch.gd` is a `Logger` added by all four Teeterline test scripts; `_quit()` fails the test, exit 1 with a FAIL line, when a script or engine error was logged. Checked with a scratch test that raised a script error mid-run: "FAIL: 1 script error(s) ...", exit 1.
- **Errors the logger can't see.** A test script's own compile errors come before the logger exists. `tests/stack_tests.sh` greps the whole output for SCRIPT ERROR, Compile Error, Parse Error, Failed to load script and leaks, and fails on any of them. Checked with a scratch script that named `StackHud`: it prints "Identifier not found: Net".
- **Result.** `tests/stack_tests.sh --quick` passes: sim, feel race (idle, novice, casual, expert), feel survival, first30 and first30 --drop, with no error lines.


## Round 5 (audit 4: 8/10)

Shots (quiet launcher, git-ignored `test-output/`): `r5/q_*` (1600x900, seed 11, mixed, 240 s, `--verbose`), `r5c/s_*` (1280x720, seed 11, 175 s), `r5d/v_*` (1600x900, seed 4242, survival), `r5g/c_2` (countdown), `r5g/howto_1`, `r5h/h_26` (rival holding). Each callout is now logged as `[stack-callout] <s> P<n> <text>` so a shot can be matched to what was on screen.

- **Up to four callouts over your tower at the finish (top 1): fixed.**
  - Callouts now sit in a column beside the tower, on whichever side has more room. The column keeps clear of every piece at those heights, with the edge eased, and it moves below the ribbon when the ribbon crosses it.
  - At most 2 show at once, and the newest replaces the oldest. Each explanation is on the same plate as its headline, so HEX READY and its blurb are one plate.
  - HOLD ON is one of those plates now; the full-width band across your tower is gone.
  - `r5c/s_64` is the decisive moment: HOLD ON 2.4 s plus SENT BLOAT → GABLE, both left of the tower and under the ribbon, and nothing else on the pane.
- **The "1ST" plate over a rival's pane: fixed.** Rival state (OUT, HOLD, place) is a small solid tab under the name, top right. Your own pane gets a band only once your round is over. Shots: `r5d/v_79` (two OUT tabs) and `r5h/h_26` ("HOLD 1.0 s" on Gable, whose tower stays clear).
- **HEX READY lingered after sending (top 2): fixed.** It carries a tag and comes down when the hex is sent, or when the meter's hex goes away. SENT takes its place (`r5c/s_63` → `s_64`). The sim test checks the cap, tag replacement and the drop.
- **HEX READY spanning the pane over the spawn area: fixed.** The column has a width limit, and text wraps to it.
- **Translucent "-1 ♥" (top 3): fixed.** Every plate is opaque and fades only in its last 0.25 s. The "-1 ♥" plate now reads "-1 ♥" with "slid off" under it (`r5d/v_79`).
- **Key hint over the plinth at the countdown: fixed.** It's a KEYS plate in the column (`r5g/c_2`).
- **After you're OUT, nothing to do.** The OUT band now says "3 towers still standing: watch who lasts" (`r5c/s_156`).
- **Podium "4. Gable" far from its numbers: fixed.** It's one centred row: "4. Plinth 5.0 m · 17 pieces · 0 wins" (`r5c/s_71`).
- **"0.1 m short" while showing 16.3 m: fixed.** That tower was over the 15 m ribbon without holding it for 3 s, and the line clamped to 0.1. It now reads "YOU: 2ND, over the ribbon but not for 3 s".
- **How to Play wall:** cut from about 190 to about 110 words (6 short bullets, `r5g/howto_1`).
- **Cut text:** I checked at 1600x900 and 1280x720. Headlines take one line if they fit at three quarters size, otherwise two. No clipped words; "HOLD ON 2.4 s" keeps its "s" with a no-break space.
- **Also:** I removed a stray Timberline "Calling it" bullet from the Teeterline README section.
- **Exit leaks (brief item 6).**
  - **Long run: clean.** A 240 s windowed run of 3 full rounds plus a 4th countdown (`--verbose`, quiet launcher, 1600x900, seed 11) logged no "ObjectDB instances leaked" and no "resources still in use".
  - **The one leak.** One run of six windowed ones leaked "2 ObjectDB instances" and "1 resources still in use": `r5d`, seed 4242, survival-only, quit 3 s into round 2, 2.7 s after a hex was sent. That run had no `--verbose`, so there are no details.
  - **No repeat.** The same config again plus 7 more quit times (116-124 s) were all clean: 9 windowed `--verbose` runs, 8 of them with `--disable-vsync --fixed-fps 60`. So were 12 headless `--verbose` runs (quit at 112-130 s). That's 1 leak in about 26 exits.
  - **Likely cause: shared audio, not Teeterline code.** Teeterline makes no players, tweens, threads or timers of its own, and its quit goes through `Audio.quit_game()` → `release_all()`. The count matches the Tiltline note (party_test: "2 ObjectDB instances leaked", an `AudioStreamPlaybackWAV`). My best guess is that `release_all()`'s 120 ms wall-clock wait is sometimes too short for the Dummy mixer to let go of a stopped playback on a busy machine. `scripts/app/audio.gd` is shared, so I left it for its owner.
