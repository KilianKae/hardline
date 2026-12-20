# Tiltline playtest log

Review and playtest of Tiltline (`scripts/tilt/`), December 2026. Each entry says what was tried,
what was found, what changed, and the evidence. Pictures are in [`tiltline/`](tiltline/). Probe
scripts were throwaway (headless `SceneTree` scripts driving `TiltSim` + `TiltBot`); their
results are quoted here.

## How it was played

- `tests/tilt_sim_test.gd` (boards, physics, bots).
- Windowed bot rounds at 1600×900 in all three camera views (`--tilt-camera=0/1/2`, seed 4242),
  with screenshots at 5, 14 and 24 s, a 1-minute round for the results card, and the menu.
- LAN host + join with `--net-sim=120,20,2`: 40 s, 60 s and a 150 s run with two full rounds.
- Bot statistics: 12 seeds × 240-300 s per skill, and a difficulty curve (10 seeds × boards 1-6
  × 3 skills, until 10 stars).
- A "keyboard player" probe: the hard bot's wishes turned into on/off key presses at a 70 or
  100 ms rhythm. The bots steer proportionally, so they could not show what playing on keys feels
  like.

## Findings and fixes

### 1. The steel ball was a dim purple smudge, and the lit target looked like the ball

- **Found:** the chrome ball mirrored the room's purple mood sky, so it read as a lavender
  blob with two dot highlights. Meanwhile the lit target was a solid, white-hot, blooming disc.
  Its lamp sat 6 mm from a lit cup, and its LED ring had 5× energy. From the standing view the
  most ball-like thing on screen was the target (`before_standing.jpg`, `before_close.jpg`).
- **Changed:** the ball has its own shader (`assets/shaders/tilt_ball.gdshader`). It mirrors a
  small model of the machine: the lamp tube's streak, the lit arcade behind the player, the
  dark cabinet sides and the navy board, so it reads as polished steel at every machine. It
  darkens as it drops. The target's cup now only emits (dimmer, pulsing), and the LED ring is
  at 3×. The lit star reads as a lit hole (`after_close.jpg`).

### 2. A glare blob hid the upper holes

- **Found:** a bright bloomed spot sat over the holes near stars 8-9 on your own machine in the
  standing view. The room downlights and the cabinet's spot lamp both mirrored in the glossy
  clearcoat, exactly toward the standing camera.
- **Changed:** the downlights and the spot give no specular. The tube's mirror image lives on
  the ball instead (`after_standing.jpg`).

### 3. Bots could hang for ever (seed 505, star 1)

- **Found:** beside the left wall the hard bot rocked the ball ±6 mm for the rest of the game.
  It needed a 5 mm line-up before lifting, and the ball's stick-slip roll near a wall (where the
  far rod end does all the tilting) never settled that well. Retuning the gains did not help,
  because the cause is the stick-slip limit cycle and not the gains.
- **Changed:** the bot lifts whenever the column straight above the ball is clear of danger
  holes up to its next aim point (lifting keeps x). It re-plans after 3 s without progress, and
  the planner keeps off the side walls.
- **Evidence:** 0 stuck targets (no event for 45 s) in 36 games, where there had been 1-6 per
  batch.

### 4. The rim pull was wrong, and could hold a ball still on a slope

- **Found:** a bot froze with the rod tilted 3°. The ball sat 1.5 mm inside a 42 mm hole's
  rim, held there by the rim pull plus stiction. The model started pulling 1.9 mm *outside*
  the hole, and was about 4× stronger than the geometry gives.
- **Changed:** the pull is now physical. Nothing happens before the ball's centre is over the
  hole. Then the board's support moves to the rim edge, and the ball (pressed on by
  g·sin 14° = 2.37 m/s²) is pushed toward the hole's middle with g·sin(lean)·e/√(r²−e²), where
  e is how far its centre is inside the rim. The ball drops 1.9 mm inside the rim (was 3.8):
  tipping back, it rolls off the back of the rod.

### 5. Every board was the same difficulty

- **Found:** the bots' time per star and misses were flat from board 1 to board 3, so the
  "harder board" after a constellation was barely harder.
- **Changed:** holes now come in sizes, as on the real machines (a replica builder reports
  three sizes, targets the smallest). Targets are 32 mm, plain holes 34, 38 or 42 mm. Later
  boards add holes, tighten the rim-to-rim gap (32 → 18 mm), use more big holes (10 % → 40 %)
  and swing wider between stars (110 → 190 mm).
- **Evidence:** difficulty curve, misses per star (seconds per star), boards 1 → 6:

  | skill  | b1          | b2          | b3          | b4          | b5          | b6          |
  |--------|-------------|-------------|-------------|-------------|-------------|-------------|
  | hard   | 0.02 (12.8) | 0.01 (13.1) | 0.02 (13.1) | 0.09 (14.6) | 0.30 (16.7) | 0.37 (16.6) |
  | normal | 0.07 (17.6) | 0.10 (18.3) | 0.12 (18.4) | 0.32 (21.6) | 0.62 (23.6) | 0.72 (23.8) |
  | easy   | 0.09 (24.7) | 0.31 (28.4) | 0.30 (28.3) | 0.41 (30.1) | 0.73 (33.5) | 0.87 (31.8) |

### 6. Bot skills were too close together, and too good

- **Found:** normal and hard were nearly identical (14.2 vs 12.6 s a star, 5 vs 3 misses in
  about 200 stars). After the stuck fix, hard took 9.9 s a star with zero misses. A row of
  normal bots also finished within 1 % of each other (2,501-2,525), because they were clones.
- **Changed:** skills now differ in think time before each star, lift and roll speed, and hand
  drift. Each bot also has its own temperament (pace ±12 %, think 0.7-1.5×, drift 0.8-1.25×).
  Now easy takes about 25 s a star, normal 17-18 and hard 13 (see the table).

### 7. Keyboard control was very hard (motor lag)

- **Found:** the motors took 70 ms to spin up and coasted 70 ms to a stop. Keys are on/off, like
  the real machine's microswitch sticks. Driving the hard bot's wishes through on/off keys gave
  67 misses in 80 stars at a 70 ms rhythm, and 138 at 100 ms. A softer start was worse (175 at
  1.0 m/s²), because on/off control needs the slope to reverse quickly.
- **Changed:** geared DC motors are up to speed in about 20 ms and stop in about 19 ms (8 and
  9 m/s²). The brake stays just under gravity along the board (9.52 m/s²); at 12 a stop would
  really throw the ball off the rod.
- **Evidence:** 5 misses in 80 stars at 70 ms, and 30 at 100 ms. The analog bots are unchanged.
  A 60 ms tap moves one rod end about 1 cm.

### 8. Scoring had little tension at the top of the board

- **Found:** every star's bonus started at 1,000, so star 10 (an 80 cm climb) paid barely more
  than star 1. The bonus also kept draining while the machine wound the rod down after a sink,
  which can take up to 5 s that the player can do nothing with.
- **Changed:**
  - Star n's bonus starts at 400 + 100·n (500 … 1,400) and drains 25 a second to 100.
  - Base points are n·100·board, so later constellations pay more.
  - The bonus only drains while the ball is on the rod. The host allows for the same wait
    (`TiltSim.hold_time`) and counts the claims it had to cut (`clamped` in
    `[tilt-host-summary]`).
  - The HUD shows your star, balls and a draining bonus bar, because the close view hides the
    machine's own display.
- **Evidence:** in a two-round LAN run under `--net-sim=120,20,2` the summary was
  `rejected=0 fixes=0 clamped=0`.

### 9. The close view lost sight of the target

- **Changed:** the close view now looks halfway toward the lit star, as far as it can while
  keeping the ball in frame (`after_close.jpg`: ball and star 4 both in view).

### Smaller things

- T-moldings are less neon, and HUD panels are more opaque so marquees don't show through.
- The results card (`results.jpg`), the menu, practice, the countdown and the watch rules were
  all checked and looked right.

## Not fixed / for a human

- One windowed run printed `4 ObjectDB instances were leaked at exit`. It did not happen again
  in two verbose windowed runs or a headless one. It is harmless at exit.
- **Needs a hand test:** whether keyboard play feels fair on boards 1-2 (taps, both-keys lift,
  stopping a rolling ball), and whether pad play is too easy compared with keys (sticks are
  proportional, keys are not). The keyboard probe is only a model of a person.
- **Needs a hand test:** whether the rim feels right: a ball that grazes a hole now survives
  unless its centre goes 1.9 mm past the rim.
- **Needs a hand test:** whether an easy bot is beatable by a first-timer, and a hard bot by a
  practised player.

# Round 2: a fresh board every game

Brief: a seeded board generator on by default, a fresh board each game, the hand-made boards kept
as a "classic" pick, every board checked with human keyboard and pad models (not only bots),
and the host's seed and generator version proven identical on LAN with a hash. Plus the open
items from round 1 (keyboard feel) and anything a first-time player would not get.

## How it was played

- **Generator statistics:** 200 seeds × boards 1-6 (1200 boards), each built twice; the classic
  set on its own.
- **Human models** (`TiltHuman`, new): a person's hands on keys or on a pad, driving the machine
  through the same input path a person uses. It sees the machine 0.2 s late (keys 0.22 s) and
  with some error, looks ten times a second, and plays on a picture in its head that it moves
  with its own inputs. Keys are on/off (taps of 80 ms, duty-cycled holds); the pad has a 0.12
  deadzone and tremor. Final runs: keys, pad and the easy bot on seeds 50-53 × boards 1-6, 400 s
  a board (24 boards each). Tuning runs before that used seeds 30-37.
- `--tilt-human=keys|pad` plays your own machine in a real windowed game with real InputEvents.
  It was used for screenshots and to check that the input path matches the sim runs.
- **LAN:** host + join with `--net-sim=120,20,2`, two rounds each, on fresh and on classic boards.
- **Windowed:** standing and close views on fresh boards; the start screen (`games_hub.tscn`) with
  the Tiltline card picture; an atlas of 12 generated boards.
- **Subagents:** a first-time player and a bug hunter (both in this round), and the parent
  session's independent first-time-player audit of main (`docs/playtest/audit/tiltline.md`).

## The generator (TiltBoard gen 2)

All in integer millimetres, from (seed, board number, generator):

- **Six styles**, one per board of a game in a seeded order, each in its own enamel colour:
  SCATTER; LANES (columns of holes with gates); SHELVES (sloping rows with staggered doors);
  MOATS (stars ringed by holes with one opening, mostly downward); CHEVRONS (slanted lines from
  the walls); CLUSTERS. Board 1 is never MOATS or CLUSTERS. Three star patterns (ZIGZAG, WANDER,
  SIDES) decide where the ten stars go.
- **Walls** are holes 10 mm apart rim to rim. The 25 mm ball can't pass between them, so they
  read and play as walls, and the styles look different from each other (in round 1 every board
  was "neat rows of identical holes", as the audit also said).
- **Route check:** a flood over a 6 mm grid makes sure the ball's centre can reach every star
  while keeping `room_mm(n)` clear of every other rim: 26, 23, 20, 18, 17 and 16 mm for boards 1
  to 6. Plain holes in the way are taken out until that holds. This is the "no sink-or-die spot"
  guarantee. Every star has a way through that a person can steer, and the route starts from
  where the ball comes up.
- **Difficulty band:** "tight" stars are those with no route at room + 4 mm. Each board must have
  between `band_for(n)` = 0-6, 0-7, 0-8, 1-9, 1-10, 2-10 of them. If it has too many, gaps are
  opened (at most 8); if it misses the band, the board is rebuilt from the next attempt, up to 4.
- **Network:** the host sends `seed` and `gen` in the setup dictionary (no message-layout
  change, no PROTOCOL bump). `geo_hash()` is FNV-1a over every hole's centre and radius.
- **Classic** = generator 1 on seed 1983: the round-1 code, untouched. All 240 test boards come
  out identical to round 1. Picked with BOARDS in SETUP (saved in `user://tilt_boards.cfg`) or
  `--tilt-classic`.
- **No hitch:** boards are cached, and built on a worker thread ahead of time: board 1 when the
  setup arrives (during practice and countdown), the next board at star 5. The menu card picture
  also builds on a worker.

### Numbers (200 seeds, 1200 boards)

| board | room mm | plain holes | big holes | tight stars (avg) | band | outside band |
|---|---|---|---|---|---|---|
| 1 | 26 | 31.3 | 2.2 | 2.2 | 0-6 | 0 |
| 2 | 23 | 31.9 | 4.1 | 1.9 | 0-7 | 0 |
| 3 | 20 | 36.5 | 6.5 | 2.7 | 0-8 | 0 |
| 4 | 18 | 41.2 | 9.4 | 3.8 | 1-9 | 49 (all too easy) |
| 5 | 17 | 44.2 | 12.4 | 4.1 | 1-10 | 40 (all too easy) |
| 6 | 16 | 46.2 | 15.2 | 5.0 | 2-10 | 34 (all too easy) |

- Unreachable stars at the board's room: **0 of 12 000**. No board is over its band's top: the
  "too many tight squeezes" side never fails.
- **1200 distinct hashes of 1200**, each style exactly 200 times, and both builds match.
- Build time **17 ms average, 62 ms worst** (on an earlier, heavily loaded machine: 79 ms
  average, 424 ms worst; it is prefetched either way).
- Boards 4-6 miss the bottom of their band 20% of the time, nearly always LANES or CLUSTERS.
  Those styles get their difficulty from walls and long detours, not from tight gaps, so the
  "tight" measure calls them easy. The human models do not find them easy (below).

### Human models on the final generator (seeds 50-53, 400 s a board)

Balls lost per star, seconds per star, and boards cleared (of 4):

| board | pad | keys | easy bot |
|---|---|---|---|
| 1 | 0.50 · 25 s · 4 | 1.25 · 38 s · 2 | 0.38 · 31 s · 3 |
| 2 | 0.33 · 22 s · 4 | 1.00 · 28 s · 3 | 0.23 · 26 s · 4 |
| 3 | 0.12 · 19 s · 4 | 1.46 · 37 s · 2 | 0.40 · 30 s · 4 |
| 4 | 0.58 · 26 s · 3 | 1.97 · 45 s · 1 | 1.31 · 49 s · 1 |
| 5 | 0.57 · 28 s · 4 | 2.11 · 45 s · 2 | 0.28 · 31 s · 3 |
| 6 | 0.15 · 23 s · 4 | 0.50 · 28 s · 4 | 0.17 · 27 s · 4 |
| all | 0.37, 23 of 24 | 1.35, 14 of 24 | 0.42, 19 of 24 |

- The pad model clears nearly everything and edges out the easy bot. That is the band we want: a
  first-timer on a pad can beat an easy bot.
- The keyboard model loses about three times the balls. Its misses do not follow the gaps: on
  stars with 32 mm of room it still loses 0.8 balls a star, sometimes 12 on one star. Its
  problem is catching a rolling ball with on/off keys and a 0.22 s reaction, not the board.
- Board 6 measured easier than 4 and 5 for every player. Four seeds is a small sample, and
  board 6 has the most tight stars on paper. It needs more seeds and real hands before the
  curve is tuned on it.

## Findings and fixes (round 2)

### R1. A person needs far more room than a bot

The first generator kept 6-11 mm of room. With the human models, any star with 16 mm or less was
where a person lost five balls or more, and one star cost 21. Bots never showed this. Room now
runs from 26 mm on board 1 to 16 mm on board 6 (`room_mm`), and the band counts the squeezes.

### R2. Keyboard feel

Round 1 added a key ramp (a tap drives at 40%, a held key reaches full speed in 0.3 s). The
keyboard model with the ramp cleared **0 of 24** boards and lost 6.3 balls a star. Without it,
it cleared 8 of 8 first boards at 0.54 a star. The ramp is gone. A constant slower key drive was
tested too (seeds 30-37, boards 1 and 3):

| key drive | board 1 lost/star | board 3 lost/star | cleared |
|---|---|---|---|
| 1.0 | 0.57 | 1.65 | 11 of 16 |
| 0.75 | 0.59 | 1.82 | 11 of 16 |
| 0.6 | 2.24 | 2.02 | 4 of 14 |

Full speed stays. One more idea was tried: keep a lift (both keys the same way) at full speed,
and tilt slower (`TiltSim.key_tilt`) while one key is held or the two are opposed. At 0.75 it
looked better on seeds 50-53 (1.06 against 1.35 lost a star) and worse on seeds 60-63 (1.48
against 1.07). Over the 8 seeds that is 1.27 against 1.21 lost a star, and 27 against 28 of 48
boards cleared: no gain. `key_tilt` stays at 1.0, a knob for the hand test. On the keyboard,
the model's losses are noise around about 1.2 balls a star whatever the drive.

### R3. Your own ball was a 10 px dot

The first-timer and the audit both lost their ball on a busy board. Your machine now rings your
ball in your colour, at the ball's own depth so the camera angle can't shift it off
(`ring_close.jpg`, `ring_standing.jpg`).

### R4. Solo QUICK PLAY had nobody to beat

`Settings.tilt_bots` now defaults to 2 (a one-line shared edit in `settings.gd`). Automated runs
still get none unless asked.

### R5. Copy a newcomer could not read

"Raise the rod, sink the stars" became the card blurb "Two motors tilt a rod: roll a steel ball
up into the lit hole." and a matching menu tagline. The first-timer's other confusions were also
fixed:
- "C2" and "constellation" jargon;
- what ★N means (stars sunk);
- the scoring maths in the how-to;
- the practice banner ("nothing counts");
- the results' missing reason ("Time's up" / "Every ball is gone"), "(bot)" tags, and the clock
  colour;
- Q/E for watching, in the how-to;
- "View button: scores" for pads.

### R6. Bugs (bug hunter)

- Honest clients were clamped (clamped > 0) because the bonus check compared wall time with
  physics time. It now allows slack.
- A full arcade evicted a bot that was still in the round. A spare bot that is out or not in the
  round is evicted first, then the round end is checked.
- `WARMUP_SOLO` was never applied (a solo host waited 30 s, not 15 s).
- A player joining during the countdown sat the round out.
- Tab got stuck when the pause menu opened while it was held.
- You could not walk over to watch others during warm-up.

### R7. Smaller things

- The close view's key hints sat over the machine's score display. They now fade out after 20 s
  of play in that view.
- The start-screen card now draws a real generated board with the ball riding the rod to its
  star (`tilt_preview.gd`). It builds its boards on a worker thread, and `TiltBoard.peek()`
  never waits, so opening the start screen does not hitch.
- Every WorkerThreadPool task is now waited for once.
- A parse error in the hints fade (an untyped `scene`) showed only in a windowed run. The
  headless tests never load `tilt.gd`.
- Steam ids are 64-bit. Tiltline keeps player ids only as Dictionary keys and Variant ints
  (T_SNAP, T_SCORE, T_RESULTS rows); no packed 32-bit array or field holds one.

## Network proof

Host + joiner at 120 ms with 20 ms jitter and 2% loss, two 1-minute rounds, 2 bots. Both print:

```
[tilt-host] round 1 on seed 873189 gen 2 (4 players, 1 min) board1 fe5b3526
[tilt-host] round 2 on seed 712524 gen 2 (4 players, 1 min) board1 559fb276
[tilt-geo] seed 712524 gen 2 b1 LANES 559fb276, b2 SHELVES 644b169b, b3 MOATS 0e508c0e, mine b1 559fb276   (host)
[tilt-geo] seed 712524 gen 2 b1 LANES 559fb276, b2 SHELVES 644b169b, b3 MOATS 0e508c0e, mine b1 559fb276   (joiner)
[tilt-host-summary] rounds=2 targets=39 misses=0 clears=0 rejected=0 fixes=0 clamped=0
```

Classic, the same way: `seed 1983 gen 1 b1 d74ee73a, b2 b644083b, b3 10701cbe` on both, all zeros.
Each round has a new seed, so each round has new boards.

## Pictures

- `atlas.jpg`: 12 generated boards (seeds 201-202 × boards 1-6) from above, with the route to
  star 10, style, pattern, hole count, tight count and hash.
- `ring_close.jpg`, `ring_standing.jpg`: fresh boards in play, with your ball's ring.
- `card.jpg`: the start-screen card.

## Not fixed / for a human (round 2)

- **Keyboard play is the big unknown.** The model says keys are about three times harder than a
  pad, and that the gaps are not the cause. Only real hands can say whether that is a fair
  "skill machine" or just frustrating. A sticky key-repeat or a slower OS key-repeat does not
  matter (the game reads key state).
- **The difficulty curve flattens after board 3** for the models (board 6 measured easiest on
  four seeds). The band's lower edge misses LANES and CLUSTERS. Both need more seeds and a
  person's sense of "harder".
- **Styles fade on the open boards.** LANES and SHELVES read well, but on boards 1-2 the
  route check takes out enough wall holes that CHEVRONS and MOATS lose their shape
  (`atlas.jpg`, seed 201 b1 and seed 202 b6). The enamel colour and the style name still differ.
  A fix would be to open the route by moving a wall's gate rather than deleting holes from it.
- **Are the styles fun?** Whether a group asks for
  another round is the question only a group can answer.
- Still open from the first-timer and the audit (low):
  - the arcade view is small, and neighbour machines are cut off under the HUD panels;
  - the menu's attract cabinet sits right of centre;
  - SETUP vs "YOUR ARCADE" titles;
  - the cabinet shows "1079" while the HUD shows "1,079";
  - BONUS stays on the cabinet after the round.
- `apply_authority` never revives a ball that is OVER (no path reaches it today; low).

# Round 3: keyboard hands, the band, quick play

Brief (`docs/playtest/ROUND3.md`):
- fix the round-2 leftovers (keyboard play about 3× harder than pad; 20% of boards 4-6 under
  their band);
- SkillLadder for QUICK PLAY;
- the first 30 seconds;
- robustness.

## R3-1. Why the keyboard lost balls, and what changed

**Diagnosis.** A probe recorded the state at every wrong hole (keyboard model, seeds 50-53,
boards 1/3/5, 300 s each):

- 127 balls lost. 104 went while the keys were **tilting a rod that was not lifting**, and 23
  with no key held. None went during a lift.
- 101 rolled in **from the side**, and 83 at under 5 cm/s. The ball crept sideways into the
  next hole.
- The median rod slope at a loss was **1.73°** on keys against **1.09°** on the pad.
- The cause: even the shortest real tap (80 ms) at full motor speed moves an end about 10 mm, a
  step of about 1.2°. Keys cannot set the gentle slopes a stick does.

Two controls show what matters:
- with 30 ms taps, losses drop from 1.27 to 0.67 a star (people can't tap that fast);
- with a 0.12 s reaction, 0.63 (people can't react that fast either).

**Variants tried** (keyboard model, seeds 50-57, boards 1/3/5, 300 s each):

| keys | lost / star | boards cleared | s / star |
|---|---|---|---|
| as round 2 | 1.16 | 6 of 24 | 35 |
| fine tap 50% for 0.1 s | 0.93 | 8 | 34 |
| fine tap 65% for 0.1 s | 0.98 | 11 | 30 |
| **fine tap 50% for 0.1 s + level when let go (0.1)** | **0.87** | **16** | **29** |
| same, level 0.25 | 0.89 | 13 | 29 |
| same + key drive 0.8 | 1.59 | 6 | 37 |
| fine tap for 0.12 s + level 0.15 | 1.18 | 7 | 32 |
| level 0.1 + brake the roll on release | 0.94 | 11 | 29 |
| *pad model, same boards* | *0.49* | *19* | *25* |

Also tried on 4 seeds:
- a 40% fine tap for 0.15 s: 2.01 a star (it slows deliberate holds, then the planner overshoots);
- levelling alone: 1.40.

Neighbouring settings swing by about ±0.2, so that is the noise.

**Changed** (`TiltSim.keys_drive()`, keyboard only, one set of constants):
- `key_fine = 0.5`, `key_fine_t = 0.1`: a key's first 0.1 s drives its motor at half speed. A
  tap nudges about 5 mm; a hold drives at full speed.
- `key_level = 0.1`: with no key held, the rod eases itself level, at up to 10% motor speed per
  end. Letting go stops the push instead of leaving the rod tilted.
- `key_brake = 0` and `key_tilt = 1.0`: braking the roll on release, and slower tilting, gave
  no gain. Both are kept as knobs for the hand test.

The game and the keyboard model both turn keys into drive through this one function.

**Result** on fresh seeds 60-63, boards 1-6, 400 s each:

| | keys before | keys now | pad |
|---|---|---|---|
| lost / star | 1.07 | 0.99 | 0.37 |
| boards cleared | 14 of 24 | 18 of 24 | 24 of 24 |

In the test suite the keyboard model clears two first boards losing 4 balls instead of 11, in
405 s instead of 545 s.

The gap is smaller, not closed. What is left is reaction time with on/off keys while a key is
held, and only real hands can say how much of that a person really has.

**For the hand test:**
- `key_fine`, `key_fine_t` and `key_level` (all in `tilt_sim.gd`) are the keyboard feel. Try
  0.4-0.7, 0.08-0.12 and 0-0.2.
- If levelling feels like the machine fighting you, set `key_level = 0`.

## R3-2. Boards 4-6 under their band

Of the 123 under-band boards (of 600) in round 2, 83 were CLUSTERS: islands of holes in open
water, so every star had a wide approach. A star only counts as a squeeze when every way to its
rim is narrow: a ring with one door, as MOATS builds.

- `_moat()` is now one function. CLUSTERS on board 4 and later lays `d - 1` moats (2, 3, 4)
  before the islands, which fill in around them.
- A board still under its band after its attempts gets `_tighten()`: up to 14 tries at a moat
  round a still-open star. A try is kept only if it adds a squeeze and every star keeps its
  route at `room_mm`.
- Tried and dropped: single holes placed at random beside stars (worst build 1.8 s, under half
  the effect), and clusters hugging stars (no effect).

200 seeds, 1200 boards:

| board | 4 | 5 | 6 |
|---|---|---|---|
| under band, round 2 | 49 | 40 | 34 |
| under band, now | 7 | 10 | 12 |

- 29 of 600 boards are under their band (**4.8%**, from 20.5%). None is over its band, and no
  star is unreachable at its board's room.
- Still 1200 distinct hashes, every style 200 times, both builds equal.
- Builds take **17.6 ms average, 104 ms worst** (one run under heavy load from other sessions
  showed 1.3 s once; boards are prefetched either way).
- The test now allows at most 10% outside the band over 180 boards: 5 are.

## R3-3. Quick play on SkillLadder

- QUICK PLAY's own arcade sets `TiltServer.quick`. Its bots start at
  `SkillLadder.quick_skill("tilt")` (0 Easy, 1 Normal, 2 Hard, the SETUP names). The menu shows
  "vs EASY BOTS" under the button (hidden with no AI players).
- When the round's results come in, `SkillLadder.report("tilt", won)` is called once on the
  host, and the bots play the next round at the new level. It is called only for a QUICK PLAY
  arcade whose only other players are bots, and never in a party. "Won" means first place.
- HOST A LAN ARCADE, Steam, and a party game keep the SETUP skill. The flag clears when the game
  scene closes.

## R3-4. The first 30 seconds

Timed windowed with `--quick-play` and the human models, timestamps printed by the game
(`[tilt-time]`):

- Start-screen card → Tiltline menu: one scene change, with QUICK PLAY focused (Enter / A).
- QUICK PLAY pressed → the machine on screen: **1.2 s** (3.2 s on a cold first run). Of that,
  1.2 s is the LAN look-around when the menu has only just opened; a person who reads the menu
  first doesn't wait for it.
- The ball is on the rod and the keys work at once. Practice runs while the arcade warms up.
- First lift of the ball (5 cm up): pad model 2.5 s after the machine appears, keys model
  4.7 s.
- First star sunk: pad model 7.1 s, keys model 17.4 s after the machine appears.

From the card to the ball moving is about 3-4 s for a person who clicks straight through, and
about 10 s to the first star. There was no dead time to cut.

## R3-5. Robustness

- **10 minutes solo with bots** (headless QUICK PLAY, `--bot`, 2 AI, 1-minute rounds):
  - 8 rounds, 119 stars, 1 miss;
  - `rejected=0 fixes=0 clamped=0`;
  - no ERROR, SCRIPT ERROR or leak lines.
  - The ladder moved Easy → Normal → Hard → (lost) Hard → (lost) Normal → (won) Hard, as
    designed.
  - A second QUICK PLAY started during the run found that arcade on LAN and joined it, as quick
    play should. The ladder then stopped reporting, because another person was present.
- **3-player LAN with a leaver and a late joiner** (at most 2 Godot processes):
  - host + 2 AI;
  - joiner A at 120 ms, 20 ms jitter and 2% loss, leaving at 64 s;
  - joiner B at 80 ms and 1% loss, joining in round 3 after A left.
  - Results: three rounds, each on a new seed. Every joiner printed the same `[tilt-geo]` hashes
    as the host for its round (`d1c3aa01` and `b16be043`). The summary was
    `rejected=0 fixes=0 clamped=0`, with no errors in any log.
- **Party** (`tests/party_test.gd --party-games=tilt --party-clients=1`): passed. Everyone was
  in Tiltline 0.2 s after the start, and the host's leave brought both back to the party view.
  - The results card now has a **BACK TO THE PARTY** button for a party host
    (`Party.leave_label`). A pad gets focus on it. Members follow their host, so they have no
    button there.
  - The pause menu's leave button uses the same party-aware label.
  - `results_r3.jpg`: the results card with its leave button (outside a party).
  - Both party processes print `2 ObjectDB instances were leaked` at exit. `--verbose` names
    the start screen's music (`res://assets/music/menu_loop.wav`, an `AudioStreamPlaybackWAV`),
    not Tiltline. This is a follow-up for the start screen or audio owner.

## R3-6. Audit 2: every board looked the same

Audit 2 (main 5bad114) ranked Tiltline 12th of 13. To a newcomer every fresh board was the
same: a zigzag of ten rings on navy. The styles differed in the data but not to the eye.

- **Each style is now its own machine.** `tilt_board.gdshader` takes a `theme` and an `art`
  colour and paints each style's playfield: STARFIELD (SCATTER, navy and stars), RACEWAY (LANES,
  teal lanes with pinstripes and a chequered finish), TERRACES (SHELVES, wooden planks),
  LAGOON (MOATS, water with moving caustics), HERRINGBONE (CHEVRONS, wine chevrons pointing
  up) and ARCHIPELAGO (CLUSTERS, a sea chart with contour lines). The colours are in
  `TiltCabinet.THEMES`. The menu card picture uses the same colours. Classic boards stay
  STARFIELD.
- **Each board of a game has its own route shape.** There are three new star patterns:
  SNAKE (rows of three, across and back), TOWER (a narrow climb up the middle) and U-TURN (up
  the left half, down the right). There are now six patterns, dealt out in a seeded order so a
  game's six boards use all six. The pattern no longer changes between rebuild attempts.
  Board 1 is never U-TURN. This changes the generator-2 layouts; the classic hashes are the same.
- **The name is shown.** A callout names the board (RACEWAY, "board 1 · snake stars") when you
  walk up, at each round start and after each clear. The clear callout says "next: board 4,
  LAGOON". The HUD panel reads "RACEWAY · STAR 3 / 10" and "ROUND 1 · BOARD 1".
- **The PRACTICE banner** now fits between the two corner panels at 16 px over two lines
  (500 px wide, word-wrapped). It no longer runs under STANDINGS.
- **The side cabinets** were half cut off under the HUD panels. `SPACING` went from 0.8 to
  1.5 m, so the player and close views show only your own machine. The arcade view moved back
  (3.4 m, fov 50) and shows three whole machines.
- **Menu copy:** the setup frame said "AI players only play if you add them", which contradicts
  the default of 2. It now says "Two AI players join unless you set none". The Boards stepper
  reads "Fresh each round" / "Classic boards", which no longer get cut off.

Contact sheet: 12 boards, seeds 301 and 302, boards 1-6, drawn by the game's own shader
(`tests/tilt_board_sheet.tscn`):

![12 boards](tiltline/boards_r3.jpg)

Numbers after the change:

| check | result |
|---|---|
| 200 seeds × 6 boards | 1200 distinct hashes, 0 unreachable, 0 over band, 27 under (b4 6, b5 8, b6 13; 4.5%) |
| build | 17.2 ms average, worst 101 ms |
| keys model, seeds 60-63, boards 1-6, 400 s | 0.93 lost a star, 20 / 24 cleared |
| pad model, same | 0.26 lost a star, 23 / 24 cleared |
| lost a star by route (keys and pad) | ZIGZAG 0.97, WANDER 0.60, SNAKE 0.59, SIDES 0.57, TOWER 0.49, U-TURN 0.35 |
| tilt_sim_test | OK: 180 boards, 3 outside their band; keys 7 misses in 436 s, pad 1 in 366 s |

ZIGZAG is still the hardest shape. U-TURN is the easiest by the model, because the second half
rolls downhill; a person may find it the hardest.

## Not fixed / for a human (round 3)

- **Keyboard feel** is still the main question: in the model, keys now lose 0.9-1.0 balls a
  star against the pad's 0.4-0.5. The knobs are `key_fine`, `key_fine_t` and `key_level` in
  `tilt_sim.gd`; whether auto-levelling feels helpful or like the machine fighting back needs
  hands.
- 4.8% of boards 4-6 still come out under their band, all on the easy side.
- **Whether the six looks read as six machines** to a newcomer, and whether LAGOON's moving
  caustics distract from the holes, needs eyes. The strengths are the `art` colours in
  `TiltCabinet.THEMES` and the mix factors in each `theme` branch of `tilt_board.gdshader`.
- The arcade view now shows three whole machines out of four or more; with 6+ players the
  far ends are off screen (Q / E still visit them).
- The open items from round 2's list (the arcade view's size, the attract cabinet, "1079" vs
  "1,079", BONUS after the round) are unchanged.

# Round 4 (audit 3: "a solo-skill arcade toy with no interaction", 5/10)

## R4-1. Players against each other: jolts

Audit 3 put Tiltline last for group fun: everyone plays their own machine, and the only link
between players is the standings panel. Round 4 adds a link that fits an electromechanical
cabinet: a star you sink **jolts** a rival's machine.

- **Who:** your star jolts the player just ahead of you in the standings, and the leader's star
  jolts the one just behind. A board clear jolts everyone still playing. Each machine can be
  jolted at most once every 6 s (`TiltServer.JOLT_COOLDOWN`). So a chasing player can bump the
  leader, and the leader can bump back the one closing in.
- **What:** the ball is kicked along the rod at `TiltSim.jolt_speed` (0.06 m/s) in a random
  direction. You have to catch it before it rolls into a hole. On every peer the jolted machine's
  playfield shakes and its side rails flash red. The jolted player hears a solenoid knock
  (`tilt_jolt`), sees **JOLTED!** with who did it, and the camera shakes. The sender sees
  "YOU jolted Vega" in the feed.
- **Network:** the host decides who is jolted and sends a T_SCORE with event 5 (`EV_JOLT`). The
  points field carries the sender's id, negative for a kick to the left. There is no new message
  and no PROTOCOL change. Only the peer that owns the machine kicks its ball. The host's checks
  are unchanged: they cover the rod and the claims, not the ball.
- **Seeing your rivals:** the two players just ahead of you are drawn live on the left of your
  machine and the two just behind on the right (`TiltRivals`). Each shows its board in its
  style's colours, the lit star, the rod and the ball, with place, name and score. The one your
  stars jolt is tagged YOUR STARS JOLT. A machine flashes red when jolted, and gold when it
  jolted you. This also fills the black space beside the playfield.
- **Passing:** "YOU PASSED VEGA: now 2nd", "YOU TAKE THE LEAD!" and "VEGA PASSED YOU: now 3rd"
  banners appear as stars change the order. A "CLOSE ONE!" toast shows when your ball dips deep
  into a wrong hole's rim and rolls out again.

**Fair for keys?** The human models were jolted at random with one jolt about every 10 s
(seeds 50-57, boards 1/3/5, 300 s each):

| jolt speed | keys lost/star | pad lost/star |
|---|---|---|
| none | 1.14 | 0.52 |
| 0.06 m/s (chosen) | 1.36 (+0.22) | 0.71 (+0.19) |
| 0.08 m/s | 1.53 (+0.39) | 0.86 (+0.34) |

A jolt at 0.06 m/s costs a ball about 8% of the time, for keys and pad alike. In the real game
a player is jolted about every 10-15 s (the rule and the cooldown keep it down). The bots catch
almost every jolt: a 10-minute QUICK PLAY run had 94 jolts and 2 misses in 122 stars.

**EASY bots, the first 10 s** (3 EASY bots, the keys model at your machine, 3-minute rounds,
seeds 411 and 412): the first jolt on your machine came 7.1 s and 10.4 s into the round. There
were 25 and 20 jolts per round. With jolts off on the same seeds, the keys model scored 2140 and
722; with them on it scored 1617 and 422. That is two runs of a weak model, so the gap may be
noise. A person will see the jolt and can react sooner.

![Jolted on STARFIELD, the darkest style](tiltline/r4_jolted_starfield.jpg)

## R4-2. Board 1 shows every starting style

Audit 3's 24-seed probe opened on TERRACES or STARFIELD three times in four. The style order
was seeded straight from small seeds, so neighbouring seeds started their shuffles alike. Board
1's style is now drawn from a scrambled seed (`TiltBoard._mix`), each of the four allowed styles
as likely: 111 / 91 / 101 / 97 over 400 seeds. The host also picks a seed whose board 1 differs
from the last game's (`last_first_style` in `user://tilt_boards.cfg`). This changes the gen-2
layouts again; the classic boards are unchanged.

## R4-3. The screen

- **The playfield fills the screen's height.** It was a narrow column on black, 360 of 1600 px.
  The standing view's field of view went from 47 to 37 (`PLAYER_FOV`), and the camera barely
  follows the ball. The board is now about 450 px wide and 880 px tall at 1600×900. The rival
  boards use the sides.
- **The footer key hint** no longer sits over SCORE / BONUS late in the round. The camera no
  longer rises with the ball, and the hint steps aside after 20 s of play in every view (it
  used to do that only in the close view). It sits on a dark plate.
- **Callouts you can read:** the centre callout, banner, toast, feed lines and hint each sit
  on a dark plate. Checked on TERRACES (the brightest) and STARFIELD (the darkest).
- **YOU and the win moment:** the standings and results call you YOU. The results card says
  **YOU WIN!** with "3,958 ahead of Deneb" and a new fanfare (`tilt_win`). If you lost it says
  **YOU: 2ND** with "4,640 behind Rigel", plus "so close!" under 600 points.
- **The card caption** on the start screen shrinks to fit (ARCHIPELAGO, HERRINGBONE). It was
  cut off as "RACEWA".

| | |
|---|---|
| ![Practice on TERRACES](tiltline/r4_practice_terraces.jpg) | ![Play on TERRACES](tiltline/r4_play_terraces.jpg) |
| ![YOU WIN](tiltline/r4_you_win.jpg) | ![YOU: 2ND](tiltline/r4_second.jpg) |

Two players (one rival, on the left): `tiltline/r4_two_players.jpg`.

## R4-4. Robustness

- `tilt_sim_test`: OK. A new check covers the jolt and the spread of board-1 styles. The
  bonus-drain check now holds the ball at the bottom of the rod, because the new seed-3 board
  put it over a hole.
- **10 minutes solo** (headless QUICK PLAY, `--bot`, 2 AI, 1-minute rounds): 8 rounds,
  122 stars, 2 misses, 94 jolts. The summary was `rejected=0 fixes=0 clamped=0`, with no ERROR,
  SCRIPT ERROR or leak lines. The ladder went Easy → Normal → Hard → Hard → Normal → Hard →
  Hard → Normal.
- **LAN with a leaver and a late joiner** (at most 2 Godot processes): host + 2 AI. Joiner A
  had 120 ms, 20 ms jitter and 2% loss, and left at 64 s. Joiner B had 80 ms and 1% loss, and
  joined in round 3. Each joiner's `[tilt-geo]` hashes matched the host's for its round
  (`c71fd80e`, `1b38edfa`). There were 42 jolts: 10 to the joiners and 9 from them. The summary
  was `rejected=0 fixes=0 clamped=0`, with no errors.
- **Party** (`party_test --party-games=tilt --party-clients=1`): passed. Everyone was in after
  0.2 s, and the host's leave brought both back to the party view.

## R4-5. Nothing over the star you're aiming for

A review of `r4_jolted_starfield.jpg` found that the JOLTED! plate sat in the middle of your
own playfield. It covered the next stars just as your ball was being kicked. Now no callout,
banner or toast is drawn over the board in the standing view:

- **Left side area**, under the clock panel: the callouts (JOLTED!, STAR n, BALL LOST, BOARD
  CLEAR, GAME OVER, the board's name) and the toasts (CLOSE ONE!, the camera's name).
- **Right side area**, under the standings: the banners (PRACTICE, YOU PASSED / PASSED YOU,
  YOU TAKE THE LEAD) and the feed (3 lines).
- The rival boards are at most 0.36 of the screen tall, at the bottom of both sides, so the
  side areas above them are free for the callouts and banners.
- On the board itself only the jolt's red rail flash and shake remain. The countdown digits stay
  in the middle, because nothing is being aimed at during the countdown.
- The columns are as wide as the space beside the board (`TiltHud.side_width`). At 4:3
  (1024×768) the left column ends at x 265 and the board starts at about 300.

![JOLTED! and PASSED YOU beside the board, the rails flashing](tiltline/r4_jolted_side.jpg)

The close view still puts the board under the side columns; it is a zoomed view by choice.

# Round 5

Audit 4 (`docs/playtest/audit4/tiltline.md`) gave 6/10 for group fun, up from 5. Its top 3: a
jolt is hard to see from your own machine, board 1 showed 2 styles in 5 launches, and How to
Play doesn't mention jolts or rival boards. All three are fixed, plus a frenzy to end each round.

## R5-1. A jolt you can see

- **Rival boards:** a spark flies from the sender to the machine it hits (0.28 s), gold from the
  edge of your own board when it is your star. Sparks never cross your board. On landing, the
  mini board shakes, JOLT! is stamped across it (gold for yours, red for others'), and an arrow
  and a ring at the ball show the kick.
- **Your moment:** "YOU JOLTED PULSAR!" in the left area and a new slap sound (`tilt_hit`) when
  the spark lands. A ball lost within 3 s of a jolt (`KO_WINDOW`) is a **knockout**: a gold
  KNOCKOUT! callout ("your jolt cost Pulsar a ball"), a ka-ching (`tilt_ko`), and BALL LOST
  stamped on their board. The victim sees "BALL LOST · 2 left · Atlas's jolt did it". The
  results say "Your jolts: 3 landed · 1 KNOCKOUT". The log line is `[tilt-ko]`.
- **Your own board:** a red shock ring spreads from the ball as it is kicked. The rails flash
  red as before, but only a narrow band (5 cm) now. The red wash audit 4 saw over the whole
  board in the last seconds (tilt_q_6) was this flash, which also flooded the middle at a
  quarter strength. That flood is gone, so the holes keep their contrast.
- Over 3 one-minute rounds with 3 EASY bots, 31 jolts gave 1 knockout (in 11 misses). A
  2-minute round gave 1 in 3. It is meant to be rare.

![your jolt lands: the gold spark on Pulsar's board](tiltline/r5_you_jolted.jpg)
![KNOCKOUT! and BALL LOST (forced once for the picture)](tiltline/r5_knockout.jpg)
![jolted: the shock ring at your ball, a red spark from Lyra's board](tiltline/r5_jolted_you.jpg)
![JOLT! stamps on two rivals](tiltline/r5_jolt_stamps.jpg)

## R5-2. Board 1 variety, checked in real launches

The avoidance worked, but two things hid it. Fixed seeds are never rerolled (seeds 11, 4242
and 907 all open on RACEWAY, a 1-in-16 chance). And automated runs never saved the last style,
so they couldn't avoid it. Now the host avoids the last **two** games' board-1 styles (2 of the
4 that open). Automated runs keep their own list (`user://tilt_boards_auto.cfg`), so the rule
runs and is logged there too, without touching the player's file. Eight unseeded launches in a
row opened on RACEWAY, STARFIELD, RACEWAY, HERRINGBONE, STARFIELD, RACEWAY, TERRACES,
STARFIELD: all 4 styles, and no style within two launches of itself. Each round's board 1
follows the same rule.

## R5-3. How to Play, practice standings

- How to Play has a JOLTS bullet (rival boards, the kick, knockouts) and FRENZY. The page was
  tightened so it fits at 1280×720 with the key lines (the first try cut the last bullet off).
- The standings now list the bots as soon as they join (`hud.rebuild()` on JOINED and LEFT).
  Before, during practice the standings showed only YOU while the rival boards showed the bots.

![How to Play at 1280×720](tiltline/r5_howto_720.jpg)

## R5-4. FRENZY: the last 30 s

The cheap 7-8 idea: in a round's last 30 s every star and its bonus count double. It gives a
comeback window and a loud finish. A FRENZY! callout and an alarm (`tilt_frenzy`) start it, gold
lights chase up every machine's rails, the clock plate reads "FRENZY · STARS ×2", and a star's
callout says "+1,200 · ×2 FRENZY". No new message: every peer runs the round clock and sets
`TiltSim.mult`, and the host doubles on its own clock (`TiltServer.in_frenzy`). Around the 30 s
boundary the host's count wins, as for any score. `frenzy_stars` is in the host summary: 15 of
36 stars over 3 rounds.

![FRENZY at 1280×720](tiltline/r5_frenzy.jpg)

## R5-5. Nothing covers play, no cut text, no exit leaks

- **Results:** audit 4's tilt_q_7 and my own 1600×900 run showed the results card covering
  half of the "PASSED YOU" banner. While the results show, the side columns step aside, and the
  next countdown clears them. The duplicate YOU WIN callout is gone; the card says it.
- **1600×900 and 1280×720:** JOLTED!, KNOCKOUT!, FRENZY!, YOU JOLTED, the stamps and the
  results card are all clear of the board and uncut.
- **Exit leak:** a windowed `--verbose` run of 3 rounds leaked 6 ObjectDB instances (the motor
  and roll loops, plus the music playback) and left `tilt_loop.wav` in use. Tiltline's own loop
  players kept playing through `Audio.quit_game`'s wait. They now stop before it (`_stop_loops`,
  also on a window close). The same 3-round run at 1280×720 then showed no leaked instances and
  nothing still in use.

![results at 1280×720, side areas clear](tiltline/r5_results_720.jpg)

Checks: `tilt_sim_test` OK; party test passed; the 3-round windowed runs had rejected, fixes
and clamped all 0, with no SCRIPT ERROR.

## Not fixed / for a human (round 5)

- **Does a knockout feel earned?** Any ball lost within 3 s of a jolt counts, even if the
  player was going to miss anyway. `KO_WINDOW` is the knob.
- **Does FRENZY swing too much?** Doubling the last 30 s of a 3-minute round lets the trailer
  catch up by about one good board. A human should say whether that is exciting or unfair.
- The practice board still differs from round board 1 (practice uses `seed + 7777`), as audit 4
  noted. Left as it is, so practice doesn't give board 1 away.
- The jolted-you picture is from before the rail band narrowed from 7 to 5 cm.

## Not fixed / for a human (round 4)

- **Does a jolt feel fair, and does it make people shout?** The knobs are `TiltSim.jolt_speed`
  (0.06 m/s), `TiltServer.JOLT_COOLDOWN` (6 s) and the rule in `TiltServer._jolt_from`.
  Directions are random. A warning before the kick, or a kick away from the nearest hole, would
  make it gentler.
- The keys model still loses about twice as many balls as the pad model. Jolts add the same
  absolute amount to both, so keyboard players lose relatively less from them.
- The rival boards are small (about 210 × 430 px). With 3 or more rivals on each side, only the
  nearest two show.
- With 6 or more players, the arcade view still leaves the far machines off screen.
