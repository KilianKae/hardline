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
