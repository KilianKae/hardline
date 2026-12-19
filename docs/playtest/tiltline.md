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
