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

The full table is in cycle 3, after the last tuning. All 14 balance checks pass: a novice wins
38% against easy bots, hard bots are out of a novice's reach (0%), an expert wins 66% against
easy and 16% / 22% against normal / hard, a casual player wins 12% against normal, keys and pad
are 18% vs 29%, and a casual player's rounds against normal bots last 16.3 s. Something happens
(a crash, an orb, a squeeze) within 4.2-5.7 s against easy bots.

### Shared tests (end of cycle 1)

- `menu_fit_test --fit-games=swerve`: all five pages fit at scale 1.00.
- `start_screen_test` failed: the card's blurb wrapped to three lines and pushed the WIN line
  past the card's bottom. Both lines are shorter now ("Steer a line that never stops. Dodge
  every trail." / "A point per rival out before you. Reach the target."). It passes, and every
  card has two blurb lines.
- `party_test --party-games=swerve --party-clients=1`: everyone is in after 0.3 s, and the host
  leaving takes the party back. Passes.
- The in-game pad model moved the test stick by its plan, not by the stick it would really
  push (as it does in the balance test). Now it does both the same way. An expert on a pad
  against normal bots won rounds 3 and 4 of a match.
- Couch: the start markers said P1 / P2 / P3, but not which keys each player uses. Each marker
  now has its keys on a plate on the far side of the label from the head ("A · D", "← · →",
  "PAD 1"). Screenshot: `test-output/shots/sw_couch_1.png`.

### Audit 1 (independent first-time player): 7/10

"Easy to read and fast, with strong callouts. But easy-bot wins come cheap, the player gets
lost on screen, and colours collide." Problems found, and what was done:

1. **Win by 2 never ended big matches.** With 6 heads up to 5 points go out per round, so a
   2-point gap is rare: one match went 11-10 with "first to 5" already reached. Now the lead
   stops mattering once the leader is a full round's points past the target (at least 4) and
   still strictly ahead. Past the target, the sidebar says "MATCH POINT · 2 ahead, or any lead
   at N" in gold. Three new sim-test cases: 24-23 wins at target 20, 23-22 doesn't, a 24-24 tie
   never does.
2. **You got lost after GO.** Your head now keeps a white ring and a small YOU tag all round, and
   under GHOST it never fades (it flickers white instead). On the sidebar YOU is written in your
   own colour, no longer gold (which is a bot's colour).
3. **Orb colours clashed with player colours** (you are red, and red orbs hurt rivals). Shape now
   says who an orb is for: a round orb helps you, a spinning spiked diamond hits rivals, a
   hexagon wipes. Rival orbs are labelled "RIVALS FAST", "RIVALS FAT" and "RIVALS FLIP".
4. **Easy bots drove into walls.** All 3 were out by 7.2 s, so wins came cheap. Easy and normal
   bots now see walls and obstacles 1.1 s ahead (hard 1.3 s), while easy bots still see trails
   only 0.55 s ahead. They lose to people, not to the arena: in the next 6-head run every bot
   crash was into a trail.
5. **Couch waited 7 s on "WAITING FOR PLAYERS"** with every seat filled, and the sidebar said
   "first to 30" until the match began. Warmup now counts only people on other machines, so a
   couch starts at once, and the host shows the planned target from the first frame.
6. **The replay showed a stale DUEL! banner** behind the zoom, and a crash near an edge ended up
   under the sidebar. The replay now clears live callouts and pops. It puts the crash in the
   middle of the open screen and allows a little dark floor rather than a crash in a corner.
7. **The couch podium had no line per player.** It now says, for example, "P1 2nd, 3 behind ·
   P2 4th, 7 behind".
8. **Polish:**
   - "OUT" moved off the score bar.
   - Ordinals are lower case ("3rd of 4").
   - "CLOSE!" is now "CLOSE SHAVE!" and only shows while you're alive.
   - Obstacle pills have round glows.
   - Match lengths read "Short · 5 per rival".
   - The menu text matches the scoring.
   - How to Play is down from 8 bullets to 5, each led by a keyword (STEER, DON'T TOUCH, SCORE,
     ORBS, DUEL).
   - Not changed: the card title sits close to the player chip. That is the shared card layout,
     and Crownline is the same.
   - Not changed: the custom page showed "No bots" because automated runs start with no bots.
     A real launch defaults to 3.

## Cycle 2

### Measured

- `swerve_sim_test`: 43 passed (the match-cap cases added).
- Balance test (16 rounds per pairing): 14 checks, 0 failed.
  - A novice beats easy bots in 34% of rounds; hard bots stay out of a novice's reach (0%).
  - An expert wins 75% against easy bots and 19% / 22% against normal / hard.
  - A casual player wins 19% against normal bots.
  - Keys and pad are 27% vs 25%.
  - A casual player's rounds against normal bots last 16.1 s.
  - Wins per start spot are [28, 39, 35, 24] of 126.
  - Something happens within 4.6-6.1 s against easy bots.
  - Rounds against easy bots got shorter (11-13 s), because easy bots now die to trails early
    rather than wandering.
- 6-head run (casual model against 5 easy bots): rounds of 19.6 s and 12.3 s, first crash at
  4.3 s, every bot crash into a trail. Screenshots: `test-output/shots/c2_1.png` (YOU tag
  during play, round FAST orb) and `c2g_replay.png` (spiked RIVALS FAST orb, YOU WIN THE ROUND
  on a plate).
  - Found in those shots: "OUT" ran into the "+N" points at the round's end. The OUT label is
    now hidden at the round's end.
  - Also found: a crash by the arena's edge still sat near the screen edge. The replay framing
    now has 150 px of slack.
