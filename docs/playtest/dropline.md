# Dropline playtest log

Review of Dropline (`scripts/marble/`), 2026-12-19. What I tried, what I found, what I changed, and
the evidence. `MarblePhysics` is unchanged (its API and behaviour); see "Shared code" at the end.

## How I played it

- `tests/marble_test.gd` (all courses, physics, prediction, bot races).
- **A human-model harness, `tests/marble_playtest.gd`** (new). It runs "players" alone on every
  course: a `MarbleBot` seen through human hands. Each one acts on a state 8-14 ticks old (a
  reaction delay), uses keyboard keys (8 screen directions, all or nothing) or a stick, adds
  jitter, and rolls 5-25% faster than is safe. It reports falls per course piece, median and worst
  times, and DNFs, then runs fields of 8 normal bots with four seeds. The numbers are a proxy, not
  people. They are good for comparing pieces and courses, and for before/after, but not as
  absolute difficulty.
- Windowed bot races on all 4 courses with screenshots at 5/14/24 s, plus bursts around knocks.
- Split screen with 2 and 3 players, and the results screen.
- LAN host and join: `--net-sim=120,20,2`, `120,0,0` and `150,30,3`, with and without bots.

## Findings (most impactful first)

1. **Dusk Spires' sweeper was a deathtrap.** Its bar (9.4 m long, 1.6 rad/s) spans a 7 m pad with
   no rails. Anything on the bar's leading side gets bulldozed off the edge: the bar keeps
   contact, so braking against it does nothing. In a field of 8 bots, 4 fell there (seed 77). Bots
   that respawned at checkpoint 1 rolled back in at the same bar phase and looped, falling up to
   8 times in 40 s. In the human model, the good stick player fell there about once a run.
2. **Bots pinned each other on the post forests for about a minute.** When a post was dead
   ahead, the passing side flipped every few ticks, and two bots behind the same post pushed into
   each other (Copper samples 65, Dusk 88-90). On the host, the 4 s stuck reset hid this, but it
   still cost them the race. Solo hard bots were no faster than easy ones on Dusk (23.4 vs 23.1 s).
3. **The callouts sat on your own marble.** CHECKPOINT, FELL OFF! and 2ND PLACE! were drawn at 48%
   of the screen height, right where the camera keeps your marble. The results table also drew
   over the pane HUD (course panel and place).
4. **Knocks were felt but not seen.** A knock had a sound and a camera shake only, and only from
   4 m/s up. In an 8-bot race only 9-26 knocks a course reached that, while about 60 were at
   2.5 m/s or more. Online, a rival you hit only reacted a round trip later (the client's
   prediction treats other marbles as immovable).
5. **Checkpoints were badly placed on Meadow and Copper.** Meadow's checkpoints 1 and 2 were 21 m
   apart, and its plank was 41 m after checkpoint 2 (a long chute and a turn to roll again after
   every slip). On Copper, a fall at the second sweeper respawned you before the plank, so you
   had to cross the plank again.
6. **The 3-player split left a quarter of the screen empty** (sky). Two-player panes are tall and
   narrow, so you saw only about 12 m of the course across.
7. **Name tags piled up in a pack.**

Not problems, checked:
- Prediction is smooth: average error 1-2 cm at 120-150 ms. Without other marbles, the worst
  correction is 0.17 m. Big corrections come from knocks.
- No log errors or warnings in any run (one ObjectDB leak at exit came from my first spark
  timer, and is fixed).
- The courses have no holes in their floors (I probed a 0.25 m grid along every course; the only
  hits were my probe's interpolation at turns).
- Respawn pacing (1.1 s fall, 1.25 s ghost, the camera holding while you drop and then cutting
  to the checkpoint) reads well. Each course takes a good player about 17-23 s.

## Changes

| Change | Where |
| --- | --- |
| Bots time the sweepers. Near one, a few times a second, a bot plays each plan ahead with `MarblePhysics` on a copy of its marble (roll on, dash, crawl, and before the arms' reach, stop), using its own steering. It keeps the plan that gets furthest without going over the edge. `think()` takes the course clock as a new optional last argument (-1 keeps the old behaviour). | `marble_bot.gd`, `marble_server.gd`, `marble.gd` (autopilot) |
| A bot's passing side sticks to each post. A stalled bot backs off to one side. | `marble_bot.gd` |
| Dusk sweeper: 1.6 to 1.2 rad/s, pad 7 to 8 m wide. | `course_defs.gd` |
| Meadow checkpoint 2 moves to just before the plank section. Copper gets a 4th checkpoint before its second sweeper. | `course_defs.gd` |
| Knocks from 2.5 m/s up are announced (was 4). Each one adds a shock ring and sparks at the contact, plus a white flash and a quick squash on both marbles. | `marble_server.gd`, `marble_view.gd`, `marble_ball.gd`, `marble.gd` |
| Clients spark their own predicted knocks at once. They kick the rival they hit (its drawn and predicted position) until a snapshot that includes the knock arrives. | `marble.gd` |
| Callouts and the countdown move to the upper third. The pane HUD hides under the results table. Checkpoint pips fit 4 checkpoints. | `marble_hud.gd` |
| 3-player split: the fourth quarter follows the leader and shows the standings. 2-player panes zoom out a little (1.15), and quarters zoom in less (0.8, was 0.75). | `marble.gd`, `marble_hud.gd` |
| Tags fade on marbles packed right behind a rival. | `marble.gd`, `marble_ball.gd` |

Tried and rejected:
- **Bots waiting for a clear gap in the sweeper.** A full-width bar always crosses your line, so
  they stalled or got hit standing still: 42 falls in a Dusk field.
- **Bots judging the sideways shove of a hit analytically.** Better, but it missed the bulldozing.
- **Ramping keyboard keys** (0.12 s to a full push, like a virtual stick) to soften corrections on
  planks. In the model it made every key player much worse: Meadow casual keys went from 0 to
  4.75 falls a run, because it adds lag to the control loop.

## Evidence

Human model, 12 runs per row. Before the changes, then after:

| Course | Player | Falls/run before | Falls/run after | Median before | Median after |
| --- | --- | --- | --- | --- | --- |
| Copper | good stick | 0.58 | 0.25 | 23.5 s | 18.7 s |
| Copper | casual stick | 4.58 | 3.33 | 24.6 s | 25.2 s |
| Dusk | good stick | 1.67 (sweeper ×13) | 0.50 (sweeper ×0) | 28.0 s | 23.0 s |
| Dusk | casual stick | 4.25 (sweeper ×18) | 1.83 (sweeper ×0) | 44.4 s | 32.4 s |
| Dusk | casual keys | 7.92 | 7.25 | 76.1 s | 60.4 s |
| Meadow, Glacier | casual / good | 0 | 0 | about 17-20 s | unchanged |

Fields of 8 normal bots (4 seeds each), after the changes: all 8 finish on every course and seed,
and the last one is home by 28.5 s. Falls per field: Meadow 0, Copper 0-2, Glacier 0-2, Dusk 1-3.

Before, with the original code (seed 77): on Copper, only 7 of 8 finished inside the 120 s limit
(the last at 49.5 s); on Dusk, 4 bots fell at the sweeper. With the post code still original
(seeds 77 and 13), a bot sat still for 58-60 s at Copper sample 65 and at Dusk sample 90, wedged
behind a post.

`marble_test.gd`, solo hard bot: Dusk 23.4 s before, 19.1 s after; Copper 17.2 s before, 19.0 s
after (it now waits for the sweepers rather than barging through and being lucky). PASS.

LAN prediction, with the client racing an autopilot against the host's bots:

| Link | Runs | Average error | Worst correction |
| --- | --- | --- | --- |
| 120 ms ±20, 2% loss, 5 bots, before | 1 | 2.2 cm | 1.86 m |
| 150 ms ±30, 3% loss, 6 bots, before | 2 | 2.0, 2.4 cm | 1.93, 1.36 m |
| same links, after (Meadow, Copper, Dusk) | 7 | 1.3-2.4 cm | 0.45-2.47 m |
| 120 ms ±20, no bots, after | 1 | 1.0 cm | 0.82 m |

At 0.4 m or more, almost every correction happens with another marble within 1.6 m: they are
knocks the client couldn't foresee. The worst correction swings from run to run, so the kick
change shows no measurable effect on it either way. Its point is what you see: a rival you hit
moves at once. The average error is unchanged. In one windowed client run (Dusk, 6 bots), the
client's autopilot was still at the sweeper at 14 s, in 8th place. Three headless reruns of the
same setup finished normally (2nd-6th), so it was probably a run of falls, but it's worth a
look in a real game.

Screenshots: `test-output/` (local, not committed). The callouts sit above the marble, the
3-player leader quarter has its standings, and knock rings show at the start pack and at the
Copper sweeper.

Host cost of the bots' sweeper planning (8 bots, 25 s, physics plus bots per 60 Hz tick):
playing every plan out each replan cost up to 14 ms in a tick (p99 about 9 ms). Now a bot plays
out only rolling on and a dash, and the crawl and stop only when both of those go over the
edge: average 0.8-1.0 ms, p99 5-6 ms, worst 10-11 ms. A coarser 3-tick rollout step was
cheaper still (worst 5-8 ms) but made bots misjudge Copper's second sweeper (one field took
115 s), so it was dropped. Staggering the replans didn't help on its own.

## Still needs a human hand-test

- **Planks with a keyboard.** In the model they are by far the top fall spot for key players
  (the 8 directions give all-or-nothing pushes). Dusk's first plank (13 m × 2.2 m), 20 m after
  the start, is the harshest: casual key players fell about 1.2 times a run there. Check whether
  people find it a fair test or a wall. If it's a wall, shorten it to about 10 m.
- **Copper's and Dusk's post forests**: whether bounces off the posts throw you off too often
  (the outer posts leave no lane to the edge).
- **Knock feel at the start**: eight marbles jostle off the grid and every contact separates at
  2.2 m/s or more (`KNOCK_MIN`). It's lively, but check that it doesn't read as popcorn. Bots
  now pile up waiting at Copper's first sweeper, which looks like a fun jam in screenshots.
- **The online kick**, on a real laggy link: does a rival you hit now feel immediate, and does
  it ever visibly snap back when the host disagrees?
- **Split screen with real pads** (the automated runs only drive P1).

## Shared code

- `MarblePhysics`: untouched (no API or behaviour change).
- `MarbleBot.think(st, course, others, dt, t := -1.0)`: a new optional last argument. Without
  it, a bot ignores the sweepers as before. Its post passing and stall escape changed for every
  caller.
- `MarbleServer.BUMP_LOUD` 4.0 to 2.5 (Dropline's own constant).
- No shared files touched (`proto.gd`, `settings.gd`, `audio.gd`, `ui_theme.gd`). PROTOCOL
  unchanged.
