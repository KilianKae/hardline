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
