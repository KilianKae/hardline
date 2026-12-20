# Arcline playtest log

## Round 2 (2026-12-20): fair maps, people-like bots, a human model

Goal: fun, sensible and playable by a person; every round a fresh, fair map.

### Fair maps

- Every round already had a fresh seeded map. The host now rerolls one (up to 12 tries) when
  `ArcSim.spawn_problem()` finds two cannons closer than 170 units, or a cannon so boxed in that
  fewer than 4 of 12 windless lobs toward a rival land 260+ units away. Over 240 maps (every style,
  2-8 cannons) 5 needed one reroll and none stayed unfair (`tests/artillery_balance_test.gd`).
- Each opening aim now faces the nearest rival at the first clear angle. Before this, about 45% of
  maps had at least one cannon whose default 45° aim would hit its own hillside.
- **No one-shot kills:** one shot (every bomblet, blast and fall of it) takes at most 80 off a
  cannon. Over 176 noiseless opening shots with every shell at every rival, the most was 80 and
  there were 0 kills.

### Bots that aim like people

- Old: a perfect solve plus fresh noise that shrank 31% per shot, so easy bots snapped in on
  shot 2 and the wind never fooled them.
- New: each turn a bot misreads the wind (σ 2.0 / 1.1 / 0.35). Its aim error at a target carries
  over and is corrected by 28% / 38% / 55% a shot, plus a little fresh jitter. Easy bots pick
  specials on a whim (30% of turns) instead of optimising.
- Hit rate by shot against a sitting target (12 duels each): easy 25, 25, 25, 25, 25, 33%;
  normal 25, 25, 42, 42, 42, 50%; hard 50, 75, 58, 42, 83, 75%.
- **SCATTER** was rarely chosen (it never beat a perfect standard hit). Bots now score every shell
  over a near miss either side (the misses they really make), and the bomblets are tighter
  (spread 58) and hit harder (25). The bot-duel shell mix went from 95/7/19/19 to 102/14/32/22
  (standard/scatter/auger/skipper).

### The human model (`tests/artillery_human_test.gd`)

- It plays through real `InputEventKey` events (or a pad: stick and trigger through
  `test_pad`, and real `InputEventJoypadButton` presses). It sees only what a player sees: the
  cannons, the wind number, the angle and power readouts and the LAST SHOT cross.
- Its plan is the usual one: pick an elevation, guess a power for the distance and wind, then
  correct the power from where the last shot landed. It raises the barrel when a hill was in the
  way, and fires an auger or scatter once its shots land close.
- Hands: 1.5 s to read the turn, holds of up to 1 s using the game's speed-up ramp, Shift taps to
  fine-tune, and 0.15-0.4 s pauses to re-read the readout. It aims in about 4 s of the 20 s turn
  (2.5-3 presses a turn), with no timeouts.
  - A finding: a person who assumes a steady key speed overshoots wildly, because holds speed up
    from 16 to 55 power/s. The model now learns the ramp. The HUD's fine-step hint (SHIFT) matters.
- Results (keys and pad):
  - **Against easy bots (24 matches): the model won 16 matches, and 61-42 in rounds.** It hit
    28-44% of its shots, with the first hit on shot 2.3-3.5.
  - Against normal bots it won about 30% of rounds, and against hard bots 0 of 12.
- The flood now waits 7 turns per cannon in a duel (it was 4). With a person's hit rate, the
  water decided duels before shells could.

### First-time-player audit fixes

- **Sudden death is explained:** a warning a lap of turns ahead, a big SUDDEN DEATH title and a
  banner on a dark plate ("The water rises every turn. Low cannons go under first: stay high,
  dig rivals down."). It is also in How to Play.
- **Your own name in the panel:** between your shot going and the shell flying, the panel said
  "<YOUR NAME> IS AIMING". It now says YOUR SHOT IS AWAY.
- **Key footer:** the turn panel sits higher, so the key footer no longer overlaps its frame. Long
  shell descriptions were cut off; they are shorter now.
- **Exit leaks:** the menu built an unused `ColorRect` (1 CanvasItem RID and 2 ObjectDB instances
  leaked on every run, the game included, since it starts in the menu). The menu and a hosted game
  now exit clean under `--verbose`.
- **`--menu-page=<page>`** works.
- **Wind cues:** streaks in the sky (as many as the wind is strong, moving with it) and a pennant
  on the active cannon. The LAST SHOT cross is bigger, ringed and labelled.
- **Start-screen card:** `scripts/artillery/arc_preview.gd`, a lob that bends on the wind, blows a
  crater and knocks the far cannon down.
- **Party:** inside a party, the menu's PLAY button starts the game for the party, Back returns to
  the party, JOIN is hidden and Cancel never ends the party. `tests/party_test.gd` passes
  (host + 1 and + 2 clients).

### Screens looked at

Menu, start-screen card (4 moments), human-model matches (aim panel, LAST SHOT cross, pennant,
streaks), the flood warning, SUDDEN DEATH and the rising water.

### Audit 2 (main 5bad114)

- **The camera leaves no cannon on screen:** fixed (above). And when a shot climbs higher than the
  overview shows, the camera now stays on the ground instead of the sky, and the shell comes back
  down into view.
- **Clouds over the scoreboard:** clouds now start below the HUD band (17% of the sky height down,
  was 8%), wind streaks start at 13%, and the scoreboard and wind panels are a little more opaque.
- **YOUR TURN shows for only 1.2 s:** the title now stays above the aim panel all turn. It pops in
  at 30 px and settles to 22 px.

### Robustness

- **10 minutes solo** (`--host --bot --arc-bots=3 --quit-after=600 --verbose`): 7 rounds,
  118 shots, 137 blasts, 0 resyncs, 0 errors, no leak warnings at exit. The orphan StringName
  lines are the engine's normal `--verbose` exit listing.
- **3-player LAN** (a host with 2 hot-seat players plus a bot. Client A joins at 15 s and leaves at
  75 s: a bot takes its cannon. Client B joins late at 85 s and takes a seat): 0 errors and
  0 resyncs on all three processes, and no leak warnings.
- **Party:** `party_test --party-games=artillery`, with and without `--party-setup-all`: passes.
  On the results screen in a party, ESC / B goes back to the party view.
- `artillery_sim_test`, `artillery_balance_test` (240 maps, 5 rerolls, 0 unfair) and `proto_test`
  (1235 checks) pass.

### Still needs real hands

- Whether 4 s aiming and a 25-45% hit rate feel right to people, and whether the key speed-up
  ramp is too fast for a newcomer (the model had to learn it).
- **Normal is the default bot skill** and beats the model about 70% of rounds. A first-time
  player might want easy by default.
- The camera follows the shell, so for a moment your own cannon can be off screen.
- Hard bots win nearly everything against the model. That's fine for "hard", but there's no
  middle step between normal and hard.

## Round 3 (2026-12-20): newcomer aim, quick play ladder, first 30 seconds

### Aim keys for newcomers

The human model got a second pair of hands, `--human-hands=new`: a newcomer who holds a key
while watching the readout, lets go a reaction time (0.25 s) after it reaches the number, and
taps (up to 6 times) to fix the last few steps. It uses no SHIFT. On the round-2 curve
(`--human-old-aim`: no tap step, 22 → 85 °/s within 1 s), the same seeds against easy bots:

| hands, curve | aim time a turn | presses | overshoots | hit rate | rounds |
|---|---|---|---|---|---|
| newcomer keys, old | 16.8 s (of 20) | 13.8 | 12.4 | 5% | 1-6 |
| newcomer pad, old | 9.1 s | 8.6 | 4.9 | 29% | 6-2 |
| newcomer keys, new | 5.3 s | 5.7 | 0.8 | 64% | 6-2 |
| newcomer pad, new | 4.6 s | 4.8 | 0.5 | 50% | 6-1 |
| experienced keys, new (vs normal) | 3.9 s | 2.6 | 0.4 | 39% | 4-4 |
| experienced pad, new (vs normal) | 4.5 s | 3.0 | 0.4 | 30% | 3-5 |

The new curve: a tap moves exactly one step, a hold only starts moving after 0.3 s, at 12 °/s
(power 10/s), speeding up to 48 °/s (36/s) over 1.4 s. SHIFT / LT is a steady 7 °/s (6/s), with
no tap jump: the first try added the jump with SHIFT too, and the experienced model's slow fine
moves overshot 25 times a turn. **Tune it in one place**: `AIM_TAP`, `AIM_HOLD_DELAY`,
`AIM_RAMP`, `AIM_ANGLE_RATE`, `AIM_POWER_RATE` and `AIM_FINE` at the top of `_steer` in
`scripts/artillery/artillery.gd`.

### Quick play

`SkillLadder`: PLAY reads "PLAY · EASY BOTS" (the ladder's level). Only a quick game hosted here,
you alone against bots (no hot-seat, no party), reports its result at the match's end.
`ArcConfig.quick` is never saved. Custom, hot-seat, Steam and party games use the skill you pick.
A `--quick-play --bot` run with 1-round matches went easy → normal → hard on two wins, and stayed
on hard after a loss.

### First 30 seconds (`[arc-time]` lines, seconds after PLAY)

| | before | after |
|---|---|---|
| game scene opens (the LAN look for an open game) | 1.2 | 1.2 |
| intro card | 3.3 | 1.75 |
| first aim | 6.3 | 4.0 |
| first blast | 8.7-11.4 (13-15 when you fire first) | 7.7 |

The solo warm-up went from 2 s to 0.5 s (friends can still drop in and take a bot's cannon) and the
intro from 3 s to 2.2 s. A match's first round now opens with a bot's shot, so the first blast
comes sooner and a newcomer watches one shot before taking theirs. With opening the menu from the
card and pressing PLAY (about 2 s for a person), the first blast comes about 10 s after the card.
When a person clicks PLAY after reading the menu, the 1.2 s LAN look has usually already finished.

### Camera

While a shell flies, the camera frames the shell and the cannon that fired it together. It zooms
in as far as both still fit, never past the old follow zoom and never out past the overview. You
no longer lose your own cannon while watching your shot.

### Party results

On the results screen in a party, ESC / B takes everyone back to the party view (the hint says
so). The pause menu's leave button reads BACK TO THE PARTY / LEAVE THE PARTY.

### Still needs real hands

- The aim curve's feel (the constants above), and whether newcomers find SHIFT at all.
- There is still no level between normal and hard (optional; the ladder has 3 steps).

## Round 4 (2026-12-20, part 1; cut short by a usage limit)

- **The camera keeps your cannon on screen:** `_keep_in_view` runs every frame, after the smooth
  follow. It zooms out (never past the overview) and slides until your cannon, its name tag and
  the shooter are on screen, during the flight and the blast hold.
- **A random first terrain:** the style order starts at a random theme each launch. `--arc-seed`
  keeps it fixed, and the new `--arc-style=<0..3>` forces one. Three launches opened on Frost
  Valley, Twin Peaks, then Frost Valley.
- **Callouts on solid plates:** ROUND N with the theme name, round over, KNOCKED OUT / X IS OUT and
  the feed now sit on dark plates with a colored edge. Text outlines are at 0.9 opacity.
- **YOU:** your own cannon tag, the scoreboard, the feed, the warm-up roster and the results say
  YOU (pass-the-pad keeps the real names).
- **The win moment:** YOU TAKE THE ROUND! (with the HP left), or "X held on with only N HP: so
  close!". Winning the match shows YOU WIN THE MATCH! in gold, a 1ST line, confetti and a new
  `arc_match_win` fanfare (in `tools/gen_artillery_audio.py`). Losing shows "YOU CAME 2ND · one
  round short: so close!".
- **An exciting start:** alone against bots, the match's first (bot) shot is a deliberate near
  miss on you. Over 6 seeds it landed 58-94 units away, outside the 42-unit blast. Any blast just
  outside your cannon's blast radius shows CLOSE ONE! with an extra shake. The first blast still
  comes about 8 s after PLAY. `--arc-no-opener` turns the near miss off.
- **The LAST SHOT label** moves below the cross when the cross is on a cannon (the audit's X over
  "Drake").

### Round 4, part 2

- **An opener a peak can't block:** the bot now has two near-miss spots, one on each side of you.
  Each is the first ground point that is NEAR_MISS (58) from your cannon in a straight line, which
  is closer sideways on a steep slope. It judges each candidate by really firing it on a copy of
  the field, and it searches steeper lobs (up to 87°). Over 16 seeds across all four themes, with
  2 and 4 cannons: before, 61-139 units with 6 over 100. After, 47-77, all outside the 42-unit
  blast, and CLOSE ONE! fired every time. Seed 21 on Twin Peaks went from 127 (a peak in the way)
  to 69.
- **CLOSE ONE! never shows with a hit on you:** a shot that also hurts you (a bomblet, a fall)
  drops it. One cluster shot had shown DIRECT HIT! and CLOSE ONE! together.
- **Results text:** "one round short: so close!" only when the match needs more than one round
  (in a first-to-1 match everyone was "one round short"). The title moved up and the podium down,
  so the "YOU CAME 3RD" line no longer runs into the winner's name.
- **Twin Peaks looks like its name:** its rolling ground is at 45%, so both peaks stand out (before,
  one peak often swamped the other). Balance: 240 maps, 0 rerolls (was 5), 0 unfair.

**Screenshots checked** (1600x900):
- Round over, both ways: "SAKER TAKES THE ROUND · Saker held on with 100 HP" over the Red Mesa
  flood. "YOU TAKE THE ROUND! · Still standing with 77 HP" on Frost Valley, the darkest theme.
  "MORTIMER TAKES THE ROUND · only 20 HP: so close!" on Ochre Downs, the brightest.
- Results: "YOU WIN THE MATCH! · 1ST · 1 round · 1 knockout" with confetti on Frost Valley, and
  "MORTIMER WINS THE MATCH · YOU CAME 2ND".
- The ROUND 1 plate on all four themes. The CLOSE ONE! and DIRECT HIT! plates on the brightest and
  darkest themes. The feed ("YOU knocked out Drake") on its plate.
- The camera: 30 frames of a 4-cannon match on Red Mesa, 1.5 s apart, through 10 bot shots. Your
  tank is in frame in every one, including the zoomed blast frames next to a bot.
- The four themes: Ochre Downs (warm dusk, ochre dunes), Red Mesa (red stepped mesas), Frost Valley
  (a night valley with snow edges), Twin Peaks (green hills with two peaks).

**Tests:**
- `artillery_balance_test` and `artillery_sim_test` pass. `proto_test`: 1235 checks pass.
- `party_test --party-games=artillery`, with and without `--party-setup-all`: passes.
- A 90 s `--verbose` 4-cannon run: 0 errors, 0 leak warnings, 0 resyncs.
- Human model against easy bots, newcomer hands, rounds: keys 6-2 (34% hits), pad 6-3 (53%).
  Experienced hands against normal bots, over 4 runs: 9-25 in rounds, 18-42% hits. The round-3
  runs were 4-4 and 3-5. Twin Peaks (3-5) and Red Mesa (4-7) are alike, so it is map variance and
  normal being a real step up. The ladder starts quick play on easy.
- Quick play: the opener landed 72 from you, and the first blast came 9.4 s after PLAY. When
  another LAN game is open, quick play joins it instead, as designed.

## Round 5 (2026-12-20): pace, exit leak, plates off play

### Pace: shorter rounds, decided by shots

I measured with the human model's newcomer hands against 2 easy bots (3 cannons, 5x speed). The new
pace line covers intro to round over; the host line counts the rounds the flood ended. Each row is
two runs of 4 matches:

| | turns a round | s a round | match (default) | rounds the flood ended |
|---|---|---|---|---|
| start of round 5 (first to 3) | 20.0 | 146 | 900 s (15 min) | 22 of 24 sinkings in 24 rounds |
| +heat ×1.15/lap, flood after 4 laps, first to 2 | 14.8 | 96 | 290 s | most (not counted yet) |
| heat ×1.3/lap with wider craters, flood 4 laps | 13.6 | 96 | 314 s | 18 of 25 (72%) |
| heat ×1.45/lap, craters +80% of heat | 12.7 | 91 | 284 s | 12 of 24 (50%) |
| **final: the same, flood after 5 laps** | **14.0** | **96** | **315 s (5 min)** | **5 of 25 (20%)** |

In the final setting shots made 45 of the 52 eliminations. The newcomer won 10 of 25 rounds and
4 of 8 matches. What changed:

- **Heat** (`HEAT_FROM`, `HEAT_STEP`, `HEAT_MAX`, `HEAT_RADIUS` in `arc_sim.gd`): from the second lap,
  each lap adds 45% blast damage, up to ×2. The per-shot cap (80 in the first lap, so a full-health
  cannon still survives the first hit) grows with it, and so does the crater. The scoreboard shows
  ×DMG and the feed says "Shells hit harder now". Both sides work it out from the turn count;
  nothing new goes over the wire.
- **The flood** (`FLOOD_AFTER`): 6 laps in a duel (was 7), 5 with 3 cannons (was 7), 4 with 4
  (was 6), 3 for 5-8 (was 4-5). It starts 50 below the lowest cannon (was 70) and rises 34 a
  turn (was 22). A shorter flood (3-4 laps) made it end 63-73% of rounds, so it was not the way
  to shorten them.
- **Turns:** bots think half as long when 3+ cannons are alive (`CROWD_THINK`), and the pause
  after a shot is 0.9 s (was 1.1).
- **First to 2** by default (`ArcConfig.wins`); custom games go up to 5.
- The bot-only estimate (`artillery_balance_test --pace-only`) is quicker but read low on the
  flood in a middle setting (43% where the human model saw 72%), so the numbers above come from
  the human model. On the final setting it agrees, over 30 rounds each:

  | cannons | turns | s a round (est.) | flood ended |
  |---|---|---|---|
  | 2 | 6.7 | 49 | 7% |
  | 3 | 12.9 | 79 | 20% |
  | 4 | 15.5 | 87 | 20% |

### The exit leak

- **Reproduced:** a windowed 3-cannon run through the quiet launcher with `--verbose`, quit at
  260 s in a round-over: "8 ObjectDB instances leaked, 4 resources still in use". The leaked
  objects were all `AudioStreamWAV` / `AudioStreamPlaybackWAV`. A 1280x720 4-cannon run leaked 13
  (6 sounds, the music loop among them: everything playing at the quit). Short and headless runs
  never leaked.
- **Cause:** `Audio.release_all()` stopped every player and then waited a fixed 120 ms for the
  mixer to let go. A Godot window behind other apps (which the quiet launcher does on purpose) can
  be throttled by macOS, so the mixer may not run in that time, and every playing sound outlives
  the engine.
- **Fix** (`scripts/app/audio.gd`, a shared file: a small change inside `release_all`): wait until
  `AudioServer.get_time_since_last_mix()` shows the mixer has run twice since the stop, plus 8
  frames for the main loop to free the playbacks, at most 1.5 s. Under `--verbose` it prints
  `[audio] released for quit: <ms>, <frames>, <mixes>`. The two long windowed runs then needed
  289 and 347 ms (the old wait was 120). Arcline also stops blast captures at quit, so no
  screenshot readback stalls the wind-down.
- **After:** the same two long windowed runs (1600x900 3 cannons, quit at 260 s; 1280x720 4
  cannons, at 270 s; 4 rounds each, `--verbose`, blast captures on): 0 leaked, 0 still in use,
  0 errors. Quits now take about 200 ms headless and windowed.

### Nothing covers play

- Every callout (ROUND N, CLOSE ONE!, DIRECT HIT!, KNOCKED OUT, round over) now looks for the
  free height nearest where it wants to be. It must stay clear of every living cannon with its
  name tag, the shell in the air, the scoreboard, the feed, the wind panel, the turn panel and the
  plates already up. At most 2 stack; the newest replaces the oldest.
- Screenshots: YOU TAKE THE ROUND! now sits above your tank and its YOU tag (Frost Valley,
  1600x900), and the 1280x720 4-cannon run shows the stacked plates in the sky clear of every
  tank. The podium only shows after the round is over.
- **Rematch theme:** the theme follows a running count of rounds, so a rematch opens on the next
  theme, not the one the last round used. 3-cannon run: Frost Valley → Twin Peaks → Ochre Downs;
  4-cannon run: Red Mesa → Frost Valley.
- **Loss podium, how close:** with no round won it now says "YOU CAME 2ND · you outshot Basilisk:
  100 damage to 0" or "your shells did 36 damage, Saker's 127".

### No cut text

- At 1600x900 and 1280x720: the scoreboard header used to run "FIRST TO 1" into "×1.90 DMG". The
  board widens to 320 while the heat is on. No other plate, feed pill or podium line clipped or
  overlapped.

### Tests

- `artillery_sim_test` passes. `artillery_balance_test` passes: 240 maps, 0 unfair, 276 opening
  shots with no kill, most damage 80.
- `proto_test` passes 1235 checks. `party_test --party-games=artillery` passes with and without
  `--party-setup-all`.
- Human model, duel against an easy bot: 4-4 in rounds, 43% hits, aim 6.4 s a turn.
