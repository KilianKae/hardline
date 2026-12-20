# Keepline playtest log

Review of Keepline (`scripts/keep/`) after 93a76a1, 2026-12-19. Goal: find what keeps it from
being satisfying, fix it, and measure the result.

## How it was tested

- `tests/keep_sim_test.gd` (existing, extended): geometry, no tunnelling, knock-outs, catch,
  power-ups, 90 bot rounds. New cases: one-way wards, late catch, power-shot pierce, breach
  detection, remote ward grace (save, expiry, no grace).
- `tests/keep_balance.gd` (new): a balance report straight on `KeepSim`. For each layout and
  skill it gives round length, first brick and first knock-out, how many knock-outs come only
  after the crumble, bricks lost to sparks vs the crumble, catches and what a release does in the
  next 2 s, power-ups and whether their taker wins, and wins by seat. It also runs mixed skills
  and a lag model (below). `-- --rounds=N`.
- Event traces of single rounds (spark-by-spark logs of the shortest rounds, brick timelines).
- A lag model: a "player" who slides the ward toward where the spark is drawn, with no reading
  ahead, seeing the courtyard L seconds late. The bots can't show the problem because they
  predict where a spark will cross, which hides lag.
- Windowed `--screenshot` runs: 4 bots (shots at 20-92 s), a full match against an easy bot
  (round banner, podium), couch with 3 local devices plus a bot, the menu and How to Play.
- LAN: host + `--bot` client with 2 keeps; host + client at `--net-sim=150,10,0`; a client
  joining 20 s into a 4-keep round and leaving again.
- Every log was checked for script and engine errors. There were none apart from my own parse
  error, which I fixed.

## Findings (before)

1. **One miss killed a keep (the worst bug).**
   - A spark that slipped past a ward got trapped between the back of the ward and the bricks.
     It smashed a brick every 0.1-0.2 s until the heart broke, about a second later.
   - Traced rounds ended at **3.5 s** and **4.6 s**, with 5-8 bricks gone in one burst.
   - The bots made it worse: with nothing incoming, they shaded their ward over the nearest spark,
     which was the trapped one.
   - The knock-out was credited to the victim, because the spark's "last ward" became its own.
2. **The clock decided rounds, not play.**
   - With 3-4 keeps, 86-100 % of rounds were only settled once the keeps crumbled (80 s).
   - With hard bots, the crumble broke **4×** more bricks than sparks did (4 keeps: 1244 vs 338).
   - Skill barely mattered: after fixing (1) alone, a hard bot beat three easy ones only 8 of 20
     times.
3. **Faster sparks did not help.** Doubling the speed ramp barely changed brick losses: bots keep
   up at any speed. The levers that work are the number of sparks and what one miss costs.
4. **No health readout.** The plates showed name, round pips and OUT. How hurt a keep was could
   only be read from its bricks, and nothing warned that a heart was exposed.
5. **Remote players are ghosted through their ward.**
   - A client draws sparks 60 ms in the past, and its ward position reaches the host later still.
   - So a ward that is in place on the client's screen is not there yet on the host.
   - In the lag model, at 80 ms the player lost **2.5×** the bricks lost locally (48 vs 19).
     At 180 ms they lost **4.8×** (91 vs 19, 84 % blocked vs 97 %).
6. **Catch timing was strict.** It only worked if the button was already held at the moment of
   contact, which is tight for a person and tighter for a remote player.
7. **Colour identity.** The hub colour `#ff8a3d` sits next to Tiltline's yellow, and the new games
   crowd the same range (Stack, Artillery, Sumo, Dice). The Keepline menu also used its own amber
   (`#ffb347`), even closer to yellow.
8. Fine as they were:
   - Power-ups: the taker of either power wins somewhat more than even odds, neither dominates.
   - Seat fairness: all four rotations of the 3-keep layout show no role bias.
   - Mid-match join and leave, the podium, the couch layout, LAN snapshots (`rejected 0`,
     `dropped 0`).

## Changes

- **Wards block only from the front.** A spark moving away from a corner passes through its ward.
  A miss costs a brick and the spark flies back out, so the bricks are now real health.
  (Knock-outs now usually happen with 6-10 bricks still standing, once a path is open.)
- **Pacing, decided by play:**
  - The 2nd spark comes at 12 s and the 3rd at 28 s (were 25 s and 55 s).
  - From 35 s sparks **burn hot**: a miss breaks through a brick, so two are lost.
  - With 3-4 keeps a 4th spark joins at 48 s.
  - Wards shrink from 65 s (was 95 s).
  - The crumble is only a backstop, from 100 s (was 80 s).
  - The speed ramp is 0.012/s (was 0.008/s).
- **Power shot:** a released spark breaks through the first brick it meets (two when hot).
- **Late catch:** a catch pressed up to 0.15 s after the bounce still catches the spark.
- **Remote ward grace:** a spark that misses a remote player's ward waits at the ward line for
  that player's lag (RTT + 77 ms, capped at 0.22 s). If a late report covers it, it bounces.
  Local players and bots are unaffected.
- **Bots** aim at a breached keep (hard always, normal half the time).
- **Readability:**
  - Each plate has a brick bar that flashes on loss.
  - A breached keep flashes **BREACH** on its plate and a red ring on its heart. Its owner gets
    a callout and a chime, everyone else a feed line.
  - Hot sparks wear a flame halo. Power shots are bigger, with a long trail and a ring in their
    owner's colour.
  - New callouts: SPARKS BURN HOT, FOURTH SPARK, WARDS SHRINK. New sounds: `keep_hot`,
    `keep_breach`.
  - A light screen kick when your own power shot leaves.
- **Colour:** the menu and HUD title now read `Games.by_id("keep").color`. Proposed hub colour:
  **`#ff5cf0`** (crystal magenta). See the notes for the parent session; `games.gd` was not edited.

## After (`tests/keep_balance.gd -- --rounds=30`)

| layout, skill | round mean | decided only after the crumble | before (old rules) |
|---|---|---|---|
| 2 keeps easy / normal / hard | 81.5 / 71.8 / 88.5 s | 16 / 6 / 20 % | 53 / 66 / 86 % |
| 3 keeps easy / normal / hard | 80.7 / 83.9 / 88.6 s | 6 / 10 / 13 % | 80 / 86 / 90 % |
| 4 keeps easy / normal / hard | 88.1 / 89.2 / 95.5 s | 13 / 20 / 36 % | 93 / 96 / 100 % |

- Skill shows: a hard bot beats three easy ones in 26 of 30 rounds (was 24 of 30 with the old
  rules, and 8 of 20 with only the one-way fix). It beats three normal bots in 20 of 30 (was 17).
  Normal beats easy in 29 of 30 (was 21).
- No round under 18 s (before: 3.5 s). Longest 138 s, against a 180 s hard cap.
- Catch and release: 13-31 % of releases break a brick within 2 s.
- Power-ups: the taker wins 23-68 % against even odds of 25-50 %. In 4-keep games Mend is
  slightly stronger than Wide.
- Lag model (bricks lost in 30 × 60 s):

| view lag | no grace | with grace |
|---|---|---|
| 0 ms | 19 (97 % blocked) | — |
| 80 ms (LAN) | 48 (92 %) | 26 (95 %) |
| 180 ms (internet) | 91 (84 %) | 30 (94 %) |

- LAN at `--net-sim=150,10,0`: the host logged a save and no errors.

## Tests at the end

- `keep_sim_test` passes, and so do `proto_test`, `tilt_sim_test`, `pitline_sim_test` and
  `marble_test`.
- `qa_run.py proto cycle` pass. `leave fuzz` first failed with "Couldn't create an ENet host":
  another session was running the same suites on the default ports 24900-24909. Both pass on
  `--ports=25410-25419`.

## Still needs a human hand

- Does catching feel good with real hands? The 0.15 s late window and the 1.4 s hold are tuned
  for bots and reasoning, not fingers.
- Remote ward grace over a real internet link, Steam especially. Does a ward that saves a spark
  look sticky to the other players (the spark waits up to ~0.2 s at the ward line)?
- Whether three or four sparks plus hot sparks are too busy for a newcomer in a 4-keep couch
  game. And whether 35 s is the right moment for the hot phase.
- Mend vs Wide feel; Wide may want 12 s in 4-keep games.
- The hub colour proposal, once the hub session applies it.

# Round 2 (after the merge with main, PROTOCOL 15, magenta #ff5cf0)

## How it was tested

- **People through real input** — `tests/keep_human_test.tscn` (new). Model players push
  `InputEventKey`, `InputEventJoypadMotion` and `InputEventJoypadButton` into Godot's `Input`.
  `KeepLocal` reads them, and `KeepLocal.track_move` (now shared with the scene) turns the
  screen direction into the ward's move, with the view turned so your keep is at the bottom.
  - Each model sees sparks one reaction time late (0.26 / 0.21 / 0.16 s), feels its own ward
    60 ms late, and misjudges where a spark lands.
  - Keys are held at least 70 ms; the stick moves in proportion.
  - On some sparks it presses CATCH at the expected contact, give or take 50-90 ms, steers the
    aim at the opponent's heart, then lets go.
  - A perfect-reaction "oracle" (`--oracle`) blocks 93-95 % of sparks, which shows the model
    itself isn't the bottleneck.
- **Party** (subagent) — `tests/party_test.gd --party-games=keep,keep,keep,race --party-clients=2`,
  plus a driver pressing real ESC / arrow / ENTER keys from the hub: host and 2 clients, START,
  ESC → pause, LEAVE, the host quitting mid-match, a stranger's Keepline host on the LAN.
- **First-time player** (subagent) — windowed screenshots of the start screen, menu, How to
  Play, a 2-keep match and a 4-keep match through every phase, judged as a newcomer.

## Findings

1. **Catching works at human timing.**
   - Almost no tried catch fails because the press came too late (0-3 per 6 rounds per model).
   - The 0.15 s late-press grace saves 15-25 % of all catches.
   - Failed catches are positioning misses (the ward wasn't there), not timing.
   - A press any time before contact counts, so "hold early" is a safe habit.
2. **The difficulty ladder makes sense for people** (2 keeps, 10 rounds each):

   | model | vs easy | vs normal | vs hard | blocked |
   |---|---|---|---|---|
   | novice keys | 10/10 | 4/10 | 1/10 | 73-80 % |
   | casual keys | 9/10 | 3/10 | 3/10 | 75-81 % |
   | expert keys | 9/10 | 5/10 | 2/10 | 78-88 % |
   | casual pad | 9/10 | 6/10 | 5/10 | 82-86 % |

   - With 4 keeps against 3 easy bots, a novice wins 8/10 and a casual player 8/10 (even odds
     2.5). Against 3 normal bots they win 3/10 and 6/10.
   - Rounds last 60-100 s.
   - The pad is a little easier than keys, because the stick can stop the ward gently.
3. **Pressing right moves the ward right on screen, and steers a held shot right.** This is
   checked through the real input path for keys and stick.
4. **Party bugs, both in `keep_menu.gd`:**
   - ESC (or Cancel) during QUICK GAME's LAN search called `Net.leave()` and ended the party
     for everyone.
   - In a party, QUICK GAME joined a stranger's Keepline game when one was on the LAN, which
     also broke the party.
   - Otherwise every peer landed back in the party view together on every path.
5. **Newcomer readability:**
   - Two callouts at your keep drew over each other ("KEEP FALLEN" over "BREACH!" read as
     "KEEREFAULLEN").
   - After 0:35 your keep could fall with no warning: hot sparks smash through a brick, but
     BREACH only lit when a path was already open.
   - Once your keep fell, nothing said you were out; the hint still said "slide your ward".
   - "A miss now breaks through a brick" sat alone in the corner feed, far from the banner.
   - "WARDS SHRINK" was red, so it read as news about the red player.
   - The start-screen card and the menu picture showed a square with corner keeps, but the
     match is a diamond with keeps at the tips. The card's picture was a narrow brown square.
   - Praised: your keep is always at the bottom, plates and brick bars are clear, and the pace
     line ("sparks burn hot in 6", "4th spark in 13") is easy to follow.
6. **Magenta:**
   - The title, card name, WIN label and HUD title are #ff5cf0.
   - The QUICK GAME button and the card frame use a darker plum of it (the shared theme
     darkens accent fills). It reads as the same family, so I left it.

## Changes

- `keep_menu.gd`:
  - In a party, QUICK GAME goes straight to hosting, which `Net.host_lan` hands to
    `Party.host_from_menu`.
  - Cancel no longer calls `Net.leave()` while `Party.active()`.
- `keep_hud.gd`:
  - The pause menu's leave button uses `Party.leave_label("LEAVE GAME")`, so it says BACK TO
    THE PARTY or LEAVE THE PARTY in a party.
  - One callout per keep: a new one replaces the old.
  - Big callouts can carry a subtitle: SPARKS BURN HOT gets "every spark now smashes through a
    brick", and WARDS SHRINK (now white) gets "every ward gets shorter from now on".
  - Once sparks burn hot, BREACH lights when a single brick stands between a spark and the
    heart, using `KeepSim.breached(bricks, depth)`, now with a depth.
  - When your keep is out, the hint line says so ("YOUR KEEP FELL · watching till the round
    ends"); on the couch, that player's line says OUT.
- `game_preview.gd` `_keep()` (Keepline's own card picture): redrawn as the diamond. It fills
  the card, shows the keep colours at the tips, and the wards slide to meet one spark passed
  keep to keep.
- `keep_menu.gd` KeepPreview: turned to the same diamond. How to Play and the tips now describe
  hot sparks and BREACH correctly.
- `keep_local.gd`: `track_move` shares the screen-to-track projection between the scene and
  the test.

## Evidence after the fixes

- **Screenshots** (windowed):
  - The start-screen card shows the diamond.
  - The menu picture is the diamond.
  - 4 keeps at 0:40: Shale's plate says BREACH with 10 of 13 bricks, one hot hit from its heart.
  - 2 keeps at 0:35: "SPARKS BURN HOT" with the subtitle under it, readable over play.
- **Party re-test** (subagent):
  - ESC after QUICK GAME in the host's setup only opens pause; the party stays up.
  - With a stranger's Keepline host on the LAN, QUICK GAME still starts the party's own game
    on the party's port, and both clients follow.
  - The pause button reads BACK TO THE PARTY or LEAVE THE PARTY.
  - `party_test.gd --party-games=keep,keep,keep,race --party-clients=2` passes.
- **`keep_human_test.tscn -- --rounds=8`:** all checks pass.
  - Casual keys beats easy bots 7/8.
  - A novice beats easy bots 8/8.
  - At most 1 too-late press per model and opponent.
- **Other tests:**
  - `keep_sim_test` passes, with a new check: a line with one brick left is a breach only once
    sparks burn hot.
  - `proto_test` passes.
  - `qa_run.py proto cycle leave --ports=25414-25419` passes.
- **Gotcha:** game flags only work after `--` (`Godot --path . -- --keep --host ...`).
  Without it the default scene runs and never quits.

## Still needs a human hand (round 2)

- The human model stands in for hands but isn't hands. Play a few rounds on a real pad and keys:
  does the 0.15 s late-catch grace ever feel like a catch you didn't mean?
- Wards shrinking is announced but hard to see (5 % a few seconds in). A short outline flash
  while they shrink may help; I didn't add one.
- The party view with real mouse clicks and gamepad Start/B, windowed. The subagent's party
  runs were headless, with keyboard events only.
- When the host quits mid-match, clients land in Keepline's menu with "The party is over".
  This matches race, tilt, golf and sumo.

## Round 2b: the independent audit (docs/playtest/audit/keepline.md, ranked 12th of 13)

| Audit point | Change |
|---|---|
| The first ~20 s is one spark in an empty arena | The 2nd spark joins at 0:05 (was 0:12), the 3rd at 0:20 (was 0:28), and with 3-4 keeps the 4th at 0:40 (was 0:48). The hot (0:35), shrink (1:05) and crumble (1:40) times are unchanged. |
| How to Play is a wall of timings | Now three numbered rules (BLOCK, CATCH, SURVIVE) under the controls, plus one grey line: "the round heats up… the line under the clock says what comes next". No timings. |
| "Basalt: WIDE WARD" floats in the corner | Power-ups are named at the keep that got them: 30 px for you, 20 px for others. The corner feed line is gone. |
| The card is all invented nouns | The blurb is now "Paddle-ball: guard your heart, smash the other keeps open." (own Games.LIST entry; `win` unchanged) |

Balance after the change (`keep_balance.gd -- --rounds=20`):

- Rounds average 68-90 s.
- The first brick falls at 8-30 s, so it's busy from the start.
- Crumble-decided rounds: 0-15 % with normal bots, 25-30 % with hard bots (13-36 % before).
- Seat wins are even.

`keep_human_test`: all checks pass.

- Casual keys: 8/8 vs easy, 5/8 vs normal.
- Novice: 8/8 vs easy.
- Pad: 8/8 vs easy and normal.

`keep_sim_test` passes. Screenshots:

- Two sparks in play at 0:07.
- The new How to Play fits the panel.
- The card shows the new blurb.

# Round 3 (main a1086cb, PROTOCOL 16)

## Adaptive quick play (SkillLadder)

- QUICK GAME (solo hosting, not in a party) sets `KeepServer.quick`.
  - The bots then use `SkillLadder.quick_skill("keep")`, read at every round start, so a new
    level applies from the next match.
  - At the match's end `_report_ladder` calls `SkillLadder.report("keep", won)` once. It only
    does this when the only human is the local player.
- Custom games, joins, parties and couch games keep `Settings.bot_skill`; the menu's `_ready`
  clears the flag.
- The home page names the level: "easy bots: win a match and they get tougher".
- Measured with `--keep-quick --keep-best-of=1` (new test flags): match won → "next quick game
  on normal bots", won again → "on hard bots". Over 10 minutes with 4 keeps, a won match stepped
  up and one loss held the level.

## Time to the first fun (the first touch of your ward)

The path is:

1. Click the card.
2. Keepline's menu opens with QUICK GAME focused.
3. Press QUICK GAME. It searches the LAN for up to 1.2 s, then hosts.
4. Warm-up.
5. 3-2-1 countdown.
6. The first spark launches and reaches a ward.

| | warm-up | countdown | first spark | scene → first touch | card → first touch |
|---|---|---|---|---|---|
| before | 2.5 s | 4 s | at a random keep | 8.7-14.2 s | ~12-18 s |
| now | 1.2 s | 3 s (solo) | straight at you (quick game) | **6.4 s** in every run | **~9-10 s** |

- The "scene → first touch" column is the new `[keep] first touch` log line, over 3 runs with a
  random target and 3 runs aimed at you. "Before" adds back the old 1.3 s of warm-up and 1 s of
  countdown.
- The card → menu step (~0.5 s), the press itself (~1 s) and the LAN wait (1.2 s) are timed by
  hand from the code, not measured.

## Leftovers from round 2

- **Wards shrinking was hard to see.**
  - Now a faint ghost outline of the full ward shows how much is gone.
  - The wards also flash white for `KeepView.SHRINK_FLASH` (2.5 s) when the shrink starts.
  - Seen at 1:11 in a screenshot.
- **Catch grace feel** needs real hands. It is one constant: `KeepSim.CATCH_GRACE` (0.15 s).
- **Results screen in a party.**
  - New PLAY AGAIN button (host), plus the `Party.leave_label` leave button: BACK TO THE PARTY
    for the host, LEAVE THE PARTY for a member.
  - Both stay disabled for `KeepHud.RESULTS_ARM` (1.5 s), so a catch press held from the last
    rally doesn't skip the podium.
  - The leave button calls `keep.leave_game()`, the same hook `party_test` covers.

## Robustness

- **10 min solo, 4 keeps, quick:** 2 matches, 5 rounds, 17 KOs, 215 bricks, 115 catches.
  - It logged `Lambda capture at index 0 was freed` twice. The cause was my results-button
    timers on buttons the next results screen had freed.
  - Fixed by arming the buttons from `_process` and using `remove_child` before `queue_free`.
  - Re-run, 2 results screens back to back: clean.
- **3-player LAN** (host with a couch guest, plus a client):
  - The client left at 40 s and a bot took its keep. A late client joined and got a keep.
  - No ERROR, SCRIPT ERROR or leak lines on any of the 3 logs.
  - Kept to 2 Godot processes at a time.
- **Tests:** `keep_human_test` passes (novice and casual keys 6/6 against easy bots), and so
  does `keep_sim_test`.

## Still needs a human hand

- Catch grace feel (`KeepSim.CATCH_GRACE`).
- The results buttons clicked with a mouse and a pad, in a real party.
- Whether a 1.2 s solo warm-up is too short to find your keep on the very first game. The pace
  line and the YOU plate help; `KeepServer.WARMUP_SOLO` is the knob.

## Audit 2 (main 5bad114): Keepline ranked last of 13

### 1. Empty first 15 s → busy from second 1

- A round now **opens with one spark per keep**.
  - Each spark launches nearly straight at its own keep, 0.35 s apart (`KeepSim.OPENING_STAGGER`).
  - In a quick game you go first (`first_at`).
- With 2-3 keeps one more spark joins at 0:30 (`EXTRA_AT`). The old schedule was 2nd spark at
  0:05, 3rd at 0:20, 4th at 0:40.
- The pace moved forward to keep round length the same with more sparks:

  | | before | now |
  |---|---|---|
  | hot | 0:35 | 0:25 |
  | ward shrink | 1:05 | 0:55 |
  | crumble | 1:40 | 1:35 |

- Screenshots: 4 sparks in flight at 0:02, and the HUD says "sparks burn hot in 23".
  - 0:02: `/private/tmp/claude-501/s/286317961315/scratchpad/r8/s_2.png`
  - 0:18: `/private/tmp/claude-501/s/286317961315/scratchpad/r8/s_3.png`
- First crumble try (crumble 1:20, shrink 0:50): the crumble decided 30-70 % of rounds, so I
  moved it back to 1:35.

`keep_balance` (20 rounds each), before → now:

| | first brick | round mean | decided by the crumble |
|---|---|---|---|
| 2 keeps easy / normal / hard | (was 8-30 s) → 3 / 12 / 37 s | 69 / 67 / 78 s | 5 / 5 / 15 % |
| 3 keeps easy / normal / hard | → 3 / 6 / 12 s | 70 / 73 / 77 s | 0 / 10 / 10 % |
| 4 keeps easy / normal / hard | → 3 / 4 / 6 s | 75 / 76 / 88 s | 10 / 5 / 20 % |

Skill still decides:
- hard vs 3 easy: 18/20 wins;
- hard vs 3 normal: 10/20 (even odds 5);
- normal vs easy 1v1: 20/20.

`keep_human_test` (8 rounds each):

| | vs easy | vs normal | vs hard |
|---|---|---|---|
| novice keys | 8/8 | 4/8 | 1/8 |
| casual keys | 7/8 | 5/8 | 3/8 |
| expert keys | 7/8 | 6/8 | 3/8 |
| casual pad | 7/8 | 7/8 | 5/8 |

- Against 3 bots: novice wins 6/8 vs easy, 4/8 vs normal (even odds 2).
- Human rounds last 59-97 s.
- First touch is still 6.4 s after the scene opens.

`keep_sim_test`'s tunnelling check now runs just before the shrink (it had pinned 90 s, which
is now past it).

### 2. Power-up orb had only an icon

- The HUD writes the name in its colour under the orb, plus what it does: "a longer ward for
  10 s" or "4 bricks back", then ": send a spark through it".
- It blinks with the orb in its last 3 s.
- Screenshot: `/private/tmp/claude-501/s/286317961315/scratchpad/r9/o_2.png`.

### 3. Name plates on the keeps

- The top and bottom plates now start past the outer brick ring's reach, not at a fixed +40 px.
- In the screenshots they no longer touch the bricks. The left and right plates were already
  clear.

# Round 4 (main ba033d4): audit 3 scored 6/10

Screenshots are in `/private/tmp/claude-501/s/286317961315/scratchpad/`:
- `r10/` (autopilot wins): 0:01 opening `s_2`, WARDS SHRINK plate `s_4`, YOU WIN ROUND 1! `s_9`,
  YOU WIN THE MATCH! podium `s_12`;
- `r11/s_1.png`: HOLD SPACE TO CATCH;
- `r12/`: an idle player losing.

## Sparks you can follow

- Before: about 8 px dots, with trails of 10 frames (shorter the higher the fps).
- Now:
  - sparks are drawn 1.75× their hit size (`KeepView.SPARK_DRAW`; collisions are unchanged);
  - a bright glow and a dark rim, so a spark shows against a ward of its own colour;
  - a thick comet tail with a white core in the sender's colour, lasting 0.26 s (0.4 s for
    a power shot, `TRAIL_TIME` / `TRAIL_POWER`) at any fps.
- In the screenshots each of the 4-5 sparks reads at a glance.

## Rounds of 45-70 s

| | before | now |
|---|---|---|
| hot | 0:25 | 0:15 |
| extra spark (2-3 keeps) | 0:30 | 0:20 |
| shrink start | 0:55 | 0:30 |
| shrink speed | 2 %/s, to 45 % | 3.2 %/s, to 40 % |
| crumble | 1:35 | 1:15 |
| speed ramp | 0.012 | 0.016 |

- A first try (crumble at 1:05) gave 48-67 s rounds, but the clock decided up to 75 % of them.
  Shrinking the wards faster and crumbling later lets play end the rounds.

`keep_balance` (16 rounds each):

| keeps | round mean easy / normal / hard | decided by the crumble |
|---|---|---|
| 2 | 53 / 46 / 61 s | 0 / 0 / 12 % |
| 3 | 55 / 60 / 66 s | 0 / 12 / 18 % |
| 4 | 52 / 60 / 63 s | 0 / 6 / 12 % |

- Round 3 had 67-88 s rounds.
- Skill still decides:
  - hard vs 3 easy: 16/16;
  - hard vs 3 normal: 6/16 (even odds 4);
  - normal vs easy 1v1: 15/16.

`keep_human_test` (8 rounds each):

| | vs easy | vs normal | vs hard |
|---|---|---|---|
| novice keys | 7/8 | 2/8 | 2/8 |
| casual keys | 6/8 | 5/8 | 3/8 |
| expert keys | 8/8 | 5/8 | 4/8 |
| casual pad | 8/8 | 5/8 | 0/8 |

- Human rounds last 38-68 s.
- Against 3 bots, a novice wins 5/8 vs easy and 3/8 vs normal.

## YOU, and the win moment

- Alone at the screen, the local player is "YOU" on the round banner, the score line, the
  leader line ("YOU LEAD 1-0"), the podium, the table and the feed ("YOU broke Basalt's
  keep", "YOUR keep fell"). Couch games keep real names.
- Your round win:
  - a gold full-width band "YOU WIN ROUND 1!" at 58 px, with a pop;
  - a gold screen flash and three expanding rings;
  - the round-win sound louder, with the match-win cheer on top, and a shake;
  - the line "your keep stood with 13 bricks left".
- Your match win: a gold flash, "YOU WIN THE MATCH!", "1ST · 1 round won", YOU in gold on
  the top step, plus the cheer.
- A loss says how close it was: "So close: you were the last keep to fall · Ember had 2 bricks
  left", or "Your keep fell 1st of 4 · …". At the match end: "You came 2nd · one round off the
  win".
- The round-end screen, which the auditor never captured: `r10/s_9.png` (won) and `r12`
  (lost).

## Callouts you can read

- Every centre and keep callout (SPARKS BURN HOT, WARDS SHRINK, THE KEEPS CRUMBLE, KEEP
  BROKEN!, MEND, HOLD SPACE TO CATCH) now sits on a solid dark plate (92 %) edged in its
  colour.
- The round banner is a 90 % dark band with coloured edges (it was 45 % black).
- Keepline has one theme (dark courtyard), so there is no bright theme to check.

## The first 30 s against easy bots

| time | what happens |
|---|---|
| ~1.2 s after GO | your opening spark arrives (first touch 6.4 s after the scene opens) |
| 3 s | the first brick falls |
| 0:06 | HOLD SPACE TO CATCH at your keep, if you haven't caught yet (`keep.gd` `CATCH_HINT_AT`) |
| 0:15 | SPARKS BURN HOT |
| 0:30 | WARDS SHRINK |
| ~0:35 | first KO, in 4-keep rounds |

- An idle seat against 3 easy bots wins 5/40 rounds (even odds 10), with a mean place of 3.0.
  The easy bots are active: they break each other's keeps.

## Audit-3 small items

- QUICK GAME now has a "vs EASY BOTS" tag on the button (it follows the ladder).
- The catch hint covers "an idle newcomer is breached with no hint about the catch".

## Follow-up checks

- **Lost round, on screen** (`r12/s_11.png`): "QUARTZ TAKES ROUND 1" on the solid band, then
  "Your keep fell 2nd of 4 · Quartz had 1 brick left". "Fell 2nd" read like a 2nd place, so
  the line now says "You placed 3rd of 4 · …". The match screen (`r12/s_14.png`) reads "You
  came 2nd · one round off the win", with YOU on the podium and in the table.
- **Casual pad vs a hard bot, 0/8:** not a regression, just a short sample. Over 24 rounds
  (`keep_human_test --hard-only --rounds=24`, a new quick flag) casual pad wins 10/24 and
  casual keys 6/24. The test is seeded, so the default 8 rounds always give the same 0/8.

## Still needs a human hand

- Whether 1.75× sparks and their tails feel right on a real TV. `SPARK_DRAW` is the knob.
- Whether the YOU WIN flash is too much on repeat wins.

# Round 5 (main 8f66145): audit 4 scored 7/10

Every windowed run went through `tools/godot_quiet.sh`, on Keepline's ports 24781-24783.
Screenshots are in `/private/tmp/claude-501/s/286317961315/scratchpad/`:
- `r13/` and `r14/`: 1600x900 and the 1280x720 menu;
- `r15/`: 1280x720, autopilot, best of 5;
- `r16/`: 1280x720, idle player.

## Audit-4 top 3

1. **"vs EASY BOTS" overprinted by QUICK GAME.** The tag is now a line of its own under the
   button: "vs EASY BOTS · win a match to step up" (`r14/m_1.png`).
2. **20-40 s of watching after you're out.**
   - **Ghost ward.** A person's ward stays on their track once their keep falls: see-through,
     with a pulsing outline. It bounces sparks but can't catch them, and the bounce is theirs
     (`b.last`), so a fallen player can still break a keep. In `r13` an idle player's ghost
     ward got a KO.
     - `KeepSim.Seat.ghost` is set by the host for people, not bots.
     - It shows on clients through a new seat flag bit, `S_GHOST`. The message format is
       unchanged.
   - **Rush.** When every person is out and bots are still fighting, the host sets
     `KeepSim.rush`. The keeps crumble at once, at twice the rate (`RUSH_CRUMBLE` 0.5), and
     the callout reads "THE KEEPS CRUMBLE · everyone's out: fast finish".
   - Measured with an idle player:
     - out at 31.2 s, round over at 40.6 s;
     - out at 31.8 s, over at 34.6 s;
     - out at 46.5 s, over at 49.5 s.

     Before, the same kind of round ran on for 20-40 s.
   - The footer now says "YOUR KEEP FELL · your ghost ward still bounces sparks".
   - **HOLD SPACE TO CATCH never seen.** It now shows at 0:04 and again every 12 s in the first
     two rounds until you catch (it was once, at 0:06-0:09.5). It sits beside your plate,
     clear of the courtyard (`r16/s_1.png`). CATCH READY on the plate is bigger (14 px bold,
     was 11).
3. **Generic loss line.**
   - "one round off the win" now only shows when a match needs more than one round win.
   - Otherwise the line says what you did: "You came 3rd of 4 · you smashed 6 bricks"
     (`r16/s_9.png`) or "you broke 1 keep" (`r13/s_8.png`).
   - The round banner says "You placed 4th of 4 · Slate had 4 bricks left" (`r16/s_6.png`).

## Smaller audit-4 items

- **Power-up text running into a ward:** now three short lines (MEND / "4 bricks back" / "hit
  it with a spark") about 150 px wide (`r15/s_2.png`).
- **Podium animating in:** not changed. It's transient and the auditor rated it cosmetic.

## Nothing covers live play

- Round callouts (SPARKS BURN HOT, WARDS SHRINK, THE KEEPS CRUMBLE, the extra spark) moved
  from the middle of the courtyard into the left margin under the clock.
  - Two at most, newest on top; a third pushes the oldest out.
  - Each sits on a solid plate, and both lines shrink to fit the margin, so they fit at
    1280x720 too (`r16/s_5.png`).
- A keep's own callouts (KEEP BROKEN!, KEEP FALLEN, MEND, HOLD SPACE TO CATCH) sit beside its
  name plate: right of a top or bottom plate, under a side plate.
- The YOU WIN / TAKES ROUND band only shows at round over, once play has stopped.

## No cut text

I checked the menu, the plates, callouts, the orb label, the round band and the results at
1600x900 and 1280x720.
- The first 1600 shot cut HOLD SPACE TO CATCH at the right edge. The keep callouts are now
  22 px and kept 28 px clear of the screen edge.
- The first 1280 shot had the WARDS SHRINK plate run off the left edge; both lines now shrink
  to fit.

## No exit leaks

- `r15`: windowed 1280x720 run, `--verbose`, best of 5 with the autopilot. 3 rounds (52.7 /
  48.3 / 52.8 s), a match won, then quit at 215 s.
- No "ObjectDB instances leaked", no "resources still in use", no ERROR or SCRIPT ERROR. At
  exit there is only the engine's own "Orphan StringName" list.

## Tests

- `keep_sim_test`: all passed. It has a new ghost-and-rush check:
  - a ghost ward bounces a spark as its own and can't catch it;
  - a fallen bot's corner has no ghost;
  - `rush` crumbles bricks long before `CRUMBLE_AT`.

  The check fails when the ghost flag is off.
- `keep_human_test`: all passed with the same numbers. Its models play `KeepSim` directly,
  where ghost wards are off.
