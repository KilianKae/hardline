# Swerveline playtest log

Swerveline is the 15th game: 2-8 glowing lines that never stop. You steer left or right, touch no
trail, and slip through the gaps. Each cycle below is a build pass, then my own windowed play at
1600x900 (screenshots in `test-output/shots/`), the human models against every bot skill
(`tests/swerve_human_test.gd`), and a first-time-player audit by an independent subagent.

## Cycle 1 (2026-12-20): first build, fair starts, people-like models

### What I saw on screen

- **Callouts covered the floor.** SPEED UP! and the countdown card sat in the middle of the
  arena, right over the trails you have to read, and the countdown card hid one start marker.
  Now the countdown and GO! sit in the arena's middle, which is always empty because every
  start spot is out on a ring. While you steer, callouts are small and in a strip at the top.
  Big centred callouts come back once you're out.
- **The CLOSE! pop and the "+1" point had no plate.** Both now sit on solid plates; the point
  reads "+1 RIVAL OUT".
- **The menu panel hid the live round behind it.** The home page is now a short panel pinned to
  the bottom, so the bots' round shows above it.
- **The start-screen card** showed a small arena in the middle of the picture, and its caption ran
  into the EASY BOTS badge. The mini arena now fills the card (2.7 : 1) and the caption sits top
  left.

### Fair start spots

- At first, spawns sat on a ring at 56% of the arena's half-size. On an oval or a box those spots
  are at different distances from the wall. Of 98 generated arenas (2-8 heads, 14 each), 3, 5
  and 7 heads failed the fairness check on nearly every attempt (5 and 7 heads: 14 of 14 fell
  back to a plain oval, which wasn't even checked).
- Now the spots lie evenly along the curve that keeps the same distance from the wall
  (`Geometry2D.offset_polygon` of the outline), all heading the same way round. Each spot's
  heading is tuned a little (tilt steps up to ±0.4, or 0.7 inwards) so its straight run matches
  the others; runs over 300 units count as equal. Result: 0 fallbacks in 98 arenas, every one
  fair, the worst run-ahead spread 0.16. The check now rejects early, cheapest first, which
  roughly halved generation time (an 8-head arena averages 83 ms, on a worker thread between
  rounds).
- Four equal bots, start spots rotated between them: wins per spot 26 / 36 / 34 / 30 of 126
  rounds. (Without rotating, consecutive bot seeds made spots 1 and 3 look twice as strong;
  that was the seeds, not the spots.)

### The human model was broken, then fixed

- Alone in an empty arena, every model hit a wall within 6-15 s (novice/keys 5.4 s). It looked
  only 0.55-1.2 s ahead and planned from where its head was, so by the time its decision reached
  the keys (0.19-0.34 s later), the wall was too close.
- First fix: plan from where the head will be a reaction time from now. That made it worse. It
  oscillated: it reversed turns it had already decided but not yet applied, because the
  prediction assumed the keys it held now.
- Real fix: the prediction replays the decisions still waiting in the reaction queue, and the
  look-ahead is what a person sees (0.9 / 1.15 / 1.5 s; people see the whole floor, what they
  lack is speed). Solo life: novice 19-22 s, casual 16-26 s, expert 29-32 s.
- Pads were weaker than keys (10% vs 19% win share) because the model never pushed the stick to
  full lock. The game reads a stick at full turn from 70% deflection (`SwerveLocal.FULL`), and
  the model now goes through that same mapping.

### Pace and bots

- At 112 units/s, modelled people lasted 4-9 s in four-head rounds and rounds ran 8-13 s. At 96
  units/s (turn rate unchanged, so turns are tighter for the speed), people last 9-15 s and
  rounds run 12-27 s.
- Hard bots didn't beat normal ones (wins 10 vs 16 in 24 three-way rounds). They planned
  against the grid only, and their line-cutting bonus took them into rivals' fresh trails. Now a
  hard bot counts the road just ahead of every rival (its straight line over the plan's time) as
  trail already, and rewards a cut only when it's well in front. 24 three-way rounds: easy 2 /
  normal 7 / hard 15 wins, life 10.9 / 14.6 / 15.4 s.
- Easy bots wandered with full-lock turns and spun themselves into knots (own-trail deaths at
  3-4 s). Their drift bends are now gentle (±0.55) and checked over a longer stretch.

### Human models vs bots (16 rounds per pairing, 4 heads, the model's spot rotating)

| model | vs easy: wins / life | vs normal | vs hard | round length (easy / normal / hard) |
|---|---|---|---|---|
| novice keys | see final table in cycle 3 | | | |

(The full table is in cycle 3, after the last tuning.) All 14 balance checks pass: a novice wins
38% against easy bots, hard bots are out of a novice's reach (0%), an expert wins 66% against
easy and 16% / 22% against normal / hard, a casual player wins 12% against normal, keys and pad
are 18% vs 29%, and a casual player's rounds against normal bots last 16.3 s. Something happens
(a crash, an orb, a squeeze) within 4.2-5.7 s against easy bots.
