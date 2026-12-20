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
- 8 hard bots (autopilot host): rounds of 25.5, 25.5 and 31.6 s. The match ended 16-13 at a
  target of 7. No script errors, and every client hash check passed.

### Audit 2 (a fresh first-time player): 7/10

"Steering feels good, the YOU markers are clear, the wins are loud and the loss lines tell you
how close you were." What held it back, and what was done in cycle 3:

1. **The sidebar's rule line was stale and cut off on the podium** ("MATCH POINT · 2 ahead,
   or" clipped). It now says MATCH OVER at the end, the match-point line is shorter ("MATCH
   POINT · lead by 2 (or 1 at N)"), and the line shrinks its font until it fits.
2. **A leftover round plate showed through behind the couch podium.** Opening the podium now
   clears callouts, pops, the feed and the banner.
3. **The display font's lower-case "i" reads as an "l"** ("Gllnt", "Plxel"). Names on the
   sidebar and the podium are upper case.
4. **"+1 RIVAL OUT" popped, but the score stayed 0 until the round ended.** Each row now shows
   its points so far this round ("+3") next to the score. They are banked when the round ends.
5. **Long waits after you're out** (8 hard heads: a novice was out at 6 s, then watched for
   27 s). A plate says "YOU'RE OUT · N still going". Once every person is out, the host runs
   the round at double speed after 1.5 s, and the plate adds "ONLY BOTS LEFT: FAST FORWARD
   ×2". Clients work this out from the roster.
6. **"CLOSE SHAVE!" fired the moment you crashed and covered the YOU tag.** It now waits
   0.45 s and shows only if you're still alive, and pops sit higher, above the tag.
7. **Big banners covered the kill feed.** The feed keeps 3 lines.
8. **Trails matched the wall** (blue on Midnight, green on Toxic). Walls and obstacles now have
   a near-white core and small tick marks along the inside, so a wall never reads as a trail.
   Not changed: red sits close to pink and blue close to cyan. That is the collection's shared
   player palette (`Player.COLORS`), so it isn't Swerveline's to change.
9. **The countdown plate hid the centre obstacle.** The countdown is now just the number on a
   small see-through plate, and the steering hint moved to the bottom strip.
10. **Couch names differed** between the board, the feed and the podium. They are P1 / P2
    everywhere (`name_of`).
11. **Normal and hard bots hit walls at 8-17 s.** They now see walls 1.3 s and 1.6 s ahead.
12. **Smaller points:**
    - The sidebar says "first to 7 (1 × 7 rivals) · by 2", and the quick-game note says "first
      to 15 (5 per rival × 3)".
    - Orb names in the feed match the field labels.
    - The menu panels are opaque (0.97).

## Cycle 3

Screenshots:
- `test-output/shots/c3_1.png`: the countdown with its number only, the hint at the bottom
  and the ticked wall.
- `c3_2.png`: CRASHED!, "YOU'RE OUT · 7 still going" and the live +1 per row.
- `c3g_podium.png`: "you finished 8th · 18 points behind", MATCH OVER, upper-case names.
- `c3c_3.png` and `c3c_podium.png`: couch, with "P1 3rd, 4 behind · P2 4th, 6 behind".

The 8-head run (novice against 7 normal bots, target 1 per rival) ended 21-19 in round 4, with
rounds of 13.8-27.1 s.

### Final balance table (16 rounds per pairing, 4 heads, the model's spot rotating; re-run after cycle 4)

`swerve_human_test --rounds=16`: 14 checks, 0 failed. Columns: the share of rounds won, the
model's average life, points per round, time of the first crash, time to the first exciting
thing (a crash, an orb or a squeeze), and round length.

| model | bots | wins | life s | pts | 1st out s | 1st fun s | round s |
|---|---|---|---|---|---|---|---|
| novice keys | easy | 31% | 9.7 | 1.8 | 7.2 | 7.2 | 11.3 |
| novice keys | normal | 0% | 8.6 | 0.2 | 8.1 | 6.5 | 15.9 |
| novice keys | hard | 0% | 8.9 | 0.4 | 8.4 | 5.5 | 19.2 |
| novice pad | easy | 44% | 9.4 | 1.8 | 6.6 | 6.1 | 11.4 |
| novice pad | normal | 6% | 9.2 | 0.7 | 6.6 | 4.8 | 14.6 |
| novice pad | hard | 0% | 9.6 | 0.4 | 9.5 | 4.2 | 21.1 |
| casual keys | easy | 56% | 11.4 | 2.1 | 4.8 | 4.6 | 12.5 |
| casual keys | normal | 12% | 12.4 | 1.1 | 8.8 | 5.5 | 18.4 |
| casual keys | hard | 0% | 12.0 | 0.5 | 11.4 | 7.3 | 20.5 |
| casual pad | easy | 50% | 12.9 | 2.1 | 5.3 | 5.1 | 14.1 |
| casual pad | normal | 12% | 10.7 | 1.0 | 8.4 | 6.2 | 15.2 |
| casual pad | hard | 25% | 14.4 | 1.3 | 10.2 | 5.8 | 19.9 |
| expert keys | easy | 75% | 12.2 | 2.6 | 6.8 | 6.0 | 12.5 |
| expert keys | normal | 19% | 12.4 | 1.2 | 6.7 | 4.9 | 15.5 |
| expert keys | hard | 19% | 13.2 | 1.3 | 9.1 | 6.0 | 19.2 |
| expert pad | easy | 69% | 10.9 | 2.2 | 7.0 | 5.0 | 12.4 |
| expert pad | normal | 19% | 11.0 | 1.3 | 8.1 | 5.9 | 14.6 |
| expert pad | hard | 12% | 13.1 | 0.8 | 8.1 | 4.1 | 21.8 |

What it shows:
- **Skill:** a novice gets 38% of rounds against easy bots (a fair share is 25%) and none
  against hard ones. An expert wins 72% against easy bots and 19% / 16% against normal / hard.
  A casual player wins 12% against normal bots.
- **Keys and pad:** 24% vs 26% average win share.
- **Bots:** rounds against easy bots run 11-13 s, against normal 15-18 s and against hard
  19-23 s. The skills differ in how long the round survives, and in who wins it.
- **Start spots:** wins per spot are [30, 39, 37, 22] of 128 rounds, with spawns rotated. That
  is within the test's 20% spread.
- **Pace:** something exciting happens within 4-7 s against easy bots.

### Audit 3 (a fresh first-time player): 7/10

"It reads well and plays fast: the start is clear and YOU is easy to spot." What held it back,
and what was done in cycle 4:

1. **Scoreboard text ran together** (the alive dot on the "+1", "OUT+3", "+2 … 0"). The total now
   counts up live (this round's points so far go straight onto it, in green until banked), and
   OUT has its own column. The dot went in the next cycle.
2. **The 1v1 loss line was false comfort** ("so close: you were the last one out" with two
   players). It now says "Zap outlasted you this time".
3. **The rival-orb badge overflowed and read backwards** ("RIVALS FAST" on you). Effect badges
   now size to their label and say what the effect does to you: SPED UP, FAT TRAIL, REVERSED.
4. **Colours:**
   - Every orb has a white rim.
   - Posts and bars are hatched solid, so a post never reads as an empty orb.
5. **The round card hid the replayed crash.** The replay now frames the crash above the card.
6. **8-player defaults dragged** ("first to 70"). Targets count rivals past the third at half,
   so 8 heads at the standard length play to 50, not 70.
   - Fast-forward starts 0.8 s after the last person is out (it was 1.5 s), and runs at ×3
     while 4 or more are left.
   - The podium counts down to the rematch.
7. **Hard bots spiralled.** Bots remember how much they've turned in the last ~4 s, and a plan
   that keeps circling the same way scores lower when a straighter one is safe. It fires on
   about 2.4% of bot ticks, only while circling.
8. **"Easy doesn't feel easy"** (the expert model lost 3 matches against easy bots). Not
   changed, because the balance test says otherwise over 32 rounds per pairing: an expert wins
   72% of rounds against easy bots and a novice 38%.
9. **Smaller points:**
   - The "(2 × 3 rivals)" jargon is gone: the sidebar says "first to N · win by 2".
   - The podium's dim is darker.
   - Not changed: two callouts stack, and that is intended.

### Audit 4 (a fresh first-time player): 7/10

"It's readable, fast, juicy and clearly yours, but one serious bug spoils every match after the
first."

1. **Bug: the podium never cleared on the automatic rematch.** The rematch goes straight to a
   countdown, and the podium was cleared only on WARMUP. It now clears on every countdown,
   together with the last round's feed. Checked: `test-output/shots/c5_2.png` shows match 2
   in live play.
2. **Stacked callouts touched.** They now have more room between them.
3. **The sidebar showed obstacles through it.** It is opaque now, and the unexplained alive dot
   is gone.
4. **The YOU tag lay over the floor ahead.** It sits behind your head now, on your own fresh
   trail.
5. **A duel podium said "so close: 2nd, only 2 behind" after losing 1-3.** A duel now shows the
   score ("1 to 3"). "So close" appears only at a 1-point gap.
6. **Smaller points:**
   - The feed reads "Strobe grabbed FAST".
   - How to Play's scoring line now reads "Reach the target 2 points clear of everyone to win
     the match."
   - Not changed: bots still coil when boxed in. There it is the right move.
   - Not changed: the custom page's "No bots" comes from automated runs; real launches default
     to 3.
7. **Tried and reverted.** In the duel shots the casual model hit a wall 1.5 s in, so every
   start was made to need 200 units straight ahead (over 2 s). It measured worse for people:
   novice vs easy 38% → 25%, expert vs easy 72% → 60%, casual vs normal 12% → 6%. The bots
   used the extra open floor better than the people did, so the floor is back at 150.

## Final checks (end of cycle 4)

All after `git merge main`. Windowed runs went through `tools/godot_quiet.sh`; the rest ran
headless.

| check | result |
|---|---|
| `swerve_sim_test` | 43 passed. 3-way bot rounds: easy 3 / normal 6 / hard 15 wins, life 11.3 / 17.4 / 17.7 s. Arena generation max 273 ms |
| `swerve_human_test --rounds=16` | 14 checks, 0 failed (see the table below) |
| `proto_test` | 1245 checked, passed |
| `party_test --party-games=swerve --party-clients=1` | passed, everyone in after 0.3 s |
| `start_screen_test` | 15 cards, passed, all blurbs on 2 lines |
| `menu_fit_test --fit-games=swerve` (1600x900) | all 5 pages at 1.00 |
| LAN: host + Alice + Bob, `--net-sim=150,30,3` | passed (details below) |
| Arena probe (14 seeds per player count) | 0 fallbacks, 13-101 ms on average |
| Logs | no SCRIPT ERROR, no ObjectDB leaks or "still in use" |

LAN run details:
- Alice left mid-match at 52 s.
- Bob joined during round 2, watched, and played from round 3.
- Hash checks: 5/4/3 ok, 0 bad.
- Dropped messages: 0.
- Client err_avg 0.15-0.17, err_max 10-14 units.
- Host: avg_round 18.7, 16 inputs skipped, 0 rejected.

### Audit 5 (a fresh first-time player, quiet runs only): 7/10

"It reads instantly, the first crash comes in 4-8 s, and wins and losses get loud, clear
feedback." What held it back, and what was done in cycle 5:

1. **Callouts covered live play while you were still alive** (plates in the top strip over
   heads, and CRASHED with DUEL stacked over the duel). While you steer, callouts now go in the
   empty column under the scoreboard, where "+1 RIVAL OUT" already sits, and never over the
   arena. They shrink to fit the column. DUEL drops a CRASHED plate instead of stacking under
   it. Screenshot: `test-output/shots/c6_2.png` ("RIFT MADE YOU FAT!" under the board).
2. **Match-length wording disagreed.**
   - The quick-game note says "first to 15".
   - Custom lengths read "Short · to 15 for 4", "Normal · to 30 for 4" and "Long · to 45 for 4".
   - Match point reads "2 clear wins · any lead at N".
3. **ROUNDS WON looked wrong** (a champion with 0). That is real: a head can win the match on
   points without being last alive in any round. The column is now called LAST ALIVE, and the
   dimmed side scoreboard no longer repeats the table behind the podium.
4. **The replay cropped the survivor.** The replay now zooms only as far as keeps both the
   crash and the nearest survivor (within 520 units) in view, with a margin. Screenshot:
   `c6g_replay.png`.
5. **The YOU tag sat on your own trail.** It now sits beside your head on the upper side: off
   the floor ahead and off the trail behind.
6. **Not changed:**
   - "Hard bots may be too hard" (the expert model lost a duel 1-6). Over 32 four-head rounds
     an expert takes 16-19% from hard bots (a fair share is 25%), which is what hard should
     feel like.
   - Crowd pacing at `--swerve-target=2`: the auditor's own short target made those matches
     short. The default plays to 50 with 8 heads.
   - The couch "idle P2" is the test setup: P2 had no driver in those runs.

### Audit 6 (a fresh first-time player, quiet runs only): 7/10

The sixth 7 in a row. What it saw:

- **What held it back:** the second match's start markers were faint (`audit-swerve6/g_9.png`), and the replay framing and plates covered play. Being out in 8-head games meant 10-25 s of watching. Hard bots coiled.
- **What worked:** a loud YOU, loud wins and losses, a first crash at about 5 s, clear orb shapes, and a different first look on every launch.

Five audits of UI polish had not moved the score, so the approach changed. I asked the same auditor only this: *what would have to change for this to be a 9/10 group game? Name the one or two biggest changes, not small fixes.* Its answer:

1. **Make cutting someone off the main way to score, and play it back for everyone.** Today a rival dying in your trail goes uncredited, so the game plays like solo survival. A bonus point, a shared callout and a kill-cam would make players hunt each other. They would also make every kill a who-did-it-to-whom moment, the way a slap is in Slapline.
2. **Keep players in the game after they crash:** ghosts that can drop short walls, so losers take revenge and nobody waits with nothing to do.

This matches what makes Slapline and Bluffline 9s in `docs/playtest/audit3/SUMMARY.md`: loud shared moments and real interaction.

## Cycle 6: the design swing (cut-offs and spirits)

- **CUT OFF!** A rival who runs into your trail is cut off. You get +1 on top of the survival points.
  - Everyone sees it at once: a beam from the cutter's head to the crash, a shake, sparks, and a callout that pops in the column under the scoreboard: "STROBE CUT OFF NOVA!", "YOU CUT OFF NOVA!" or "NOVA CUT YOU OFF!", with the bonus underneath.
  - The feed says "X cut off Y". A CRASHED plate is never stacked over the callout.
  - A head-on meeting (both out on the same tick) is a draw, not a cut.
  - The round's replay shows its last cut-off when there was one ("REPLAY · QUASAR CUT OFF NOVA"), framed on the cutter and the victim, with the beam played again.
  - The podium has ROUNDS WON and CUT OFFS columns; the most cut-offs is in gold.
- **Spirits.** One second after you crash, your head comes back as a pale SPIRIT you keep steering.
  - It passes through everything and wraps at the walls.
  - 1.2 s later, and then every 3.5 s, it drops 0.5 s of real trail.
  - A charging arc fills round it and pulses red in the last 0.8 s, so the live heads see each wall coming. A spirit never lays trail within 60 units of a live head.
  - A rival who hits a spirit's wall is cut off by it: +1 to the spirit.
  - The bottom plate reads "YOU'RE A SPIRIT · steer across their path: your walls still cut them off".
  - Bots and the human models steer spirits across the nearest rival's road (hard bots go for the points leader). A player who leaves gets no spirit.
  - The host doesn't fast-forward while a person's spirit plays.
  - Clients predict their own spirit like their head.
- **Bots hunt a little more:** cut-across weights went from [0, 0.25, 1.0] to [0.15, 0.6, 1.2].
- **Words:**
  - Card: "Steer a line that never stops. Cut your rivals off." and "A point per rival out first, +1 if they hit your trail."
  - The home subtitle and How to Play gained the SCORE (+1 CUT OFF) and SPIRIT lines.
- **From audit 6:** the countdown markers are full strength from the countdown's first frame, so match 2 no longer opens faint. While a round runs, every callout uses the side column, including after you're out, which keeps CRASHED and DUEL off the arena.
- **Tests:**
  - `swerve_sim_test` gained 8 checks: cut-off scoring, wall and own trail are nobody's cut, the spirit returns after 1 s, steers on, lays walls, never next to a live head, a spirit's wall cuts off and scores, and a leaver leaves no spirit. All 51 pass.
  - `swerve_human_test` now drives spirits and prints the crash split and cut-offs. `--no-spirits` keeps the old rules for comparison.

### Measured (16 rounds per pairing, 4 heads; same seeds as cycle 5)

| | old rules (`--no-spirits`, old hunting) | cycle 6 |
|---|---|---|
| crashes into a rival's trail / own trail / wall | 53% / 34% / 13% | 54% / 34% / 12% |
| cut-offs a round (each now scores and plays loud) | 1.48 (uncredited, silent) | 1.50 |
| cut-offs by spirits | 0 | 65 of 432 |
| the modelled person's own cut-offs (as a spirit) | 90 (0) | 96 (24) |
| time a round the model spends as a spirit, not watching | 0 | 4.5 s |
| novice vs easy / novice vs hard | 38% / 0% | 38% / 0% |
| expert vs easy / normal / hard | 72% / 19% / 16% | 75% / 19% / 12% |
| casual vs normal, round length | 12%, 16.8 s | 22%, 17.0 s |
| keys vs pad | 24% vs 26% | 22% vs 29% |
| start spots (wins of 128) | [29, 41, 35, 23] | [37, 36, 32, 22] |

- More than half of all crashes were already into a rival's trail. The old game simply never credited or showed them, so the swing turns about 1.5 silent events a round into shared moments. Rival-trail crashes did not rise; the bots' wider hunting weights barely changed where they steer.
- **In windowed play:** 6 heads vs easy bots gave about 3 cut-offs a round, a third of them by spirits (`c7a` log). 8 heads vs hard gave 4 a round.
- **Screenshots:**
  - `c7g_cut.png`: "STROBE CUT YOU OFF!" in the column, with the beam.
  - `c7h_spirit.png`: your SPIRIT tag with the bottom plate.
  - `c8g_replay.png`: "REPLAY · QUASAR CUT OFF NOVA".
  - `c8g_podium.png`: the CUT OFFS column.
- **LAN** (host + 2 bots, Alice at 150 ms ± 30, 3% loss, 90 s):
  - Alice cut a bot off as a spirit. hash_bad 0, rejected 0, no SCRIPT ERROR.
  - Before spirit prediction, the client's error rose to avg 0.39 / max 18. With it, the error is avg 0.18 / max 8, back at the cycle-5 level.
- **Other tests:** `proto_test` 1245 checked, passed. `start_screen_test`: 15 cards, all blurbs 2 lines. `party_test` (swerve): everyone in after 0.3 s. `menu_fit_test` (quiet windowed): all 5 pages at 1.00.

### Audit 7, the final one (a fresh first-time player, quiet runs only): 7/10

It ran 6 windowed runs: casual vs 3 easy, expert vs 5 normal, a novice duel vs hard, couch with 2 bots, and expert vs 7 easy. Screenshots are in `test-output/audit-swerve7/`.

- **The swing worked as design:**
  - It now names cut-offs, spirits, rival-hitting orbs and the DUEL as "real shared moments".
  - "Being out isn't boring: you come back as a spirit that can still score."
  - Bot levels differ visibly ("normal bots cut each other off").
- **It still scored 7 because of presentation, ranked:**
  1. The cut-off plate's sub line runs off the right edge, and with 8 heads the plate sits over the arena (`g5_duel.png`, `g4_cut.png`).
  2. The feed's 2nd and 3rd lines sit inside the arena's corner (`g1_cut.png`).
  3. The bottom plates (the SPIRIT line, the REVERSED badge) cover the arena's bottom edge (`g1_8.png`).
  4. The cut beam reads like a trail. In replays it appears before the cut and starts away from the replayed head (`g3_6.png`).
  5. The round banner covers the replay's key spot (`g1_replay.png`).
  6. Spirit walls drop on a timer, so an idle couch P2 spirit scored 2 cut-offs. The walls look like live trails (`g4_cut.png`).
  7. The target wording differs between How to Play, home and custom.
- **Minor issues:**
  - The YOU tag overlaps orb labels.
  - Pink sits close to your red.
  - The menu highlight stays on QUICK GAME.
  - One spawn about 1.5 s from a wall.
  - gen_ms_max 106 with 8 heads.

## Cycle 7: the presentation round (after merging main at e3c6c2b)

The top four items from "what I'd still change":

1. **One home for the HUD, off the arena.** The arena fills a play rect (`SwerveHud.play_rect`).
   The scoreboard, at most 2 callouts (the newest replaces the oldest; CLOSE SHAVE never pushes
   out a fresh cut-off) and the feed share the right column. Callouts shrink their title and
   wrap their sub to fit it. The countdown hint, the round's name, your effect chips and the
   YOU'RE OUT / SPIRIT / banner plates sit in a strip under the arena. "+1" for a rival out
   pops next to your score.
2. **Spirit walls are a choice.** A spirit with no turn input for 1 s (`SPIRIT_IDLE`) is idle:
   no charge, no wall, and a dim dotted ring. Every spirit starts idle. Spirit strokes are
   marked (SW_TRAIL piece element 7, PROTOCOL 18) and drawn pale and dashed. The cut beam is
   marching chevrons from the cutter's live head (or its replayed spot) to a burning cross.
   The replay clears the live beams and draws its own only from the cut tick on.
3. **Replay framing.** The crash and the cutter are kept in `SwerveHud.replay_rect`, between
   the REPLAY plate and the round card (which moved lower).
4. **Wording and colour.** One target wording everywhere ("first to N · win by 2": the
   scoreboard, quick-play note, How to Play, the custom stepper and the LAN name). The pink is a
   chartreuse here (`SwerveView.PALETTE`). The podium gained a MOST CUT-OFFS title.

### Measured

- `swerve_sim_test`: 54 passed. That includes 3 new checks: an idle spirit lays nothing and
  shows idle; steered again, it lays its walls; the mark reaches a client.
- `swerve_human_test --rounds=16`: 16/16.
  - Balance is unchanged: novice vs easy 38%, novice vs hard 0%, expert vs easy 75%, expert vs
    normal/hard 19%/12%, casual vs normal 22% (17.0 s rounds), keys vs pad 22% vs 29%.
  - Cut-offs: 1.50 a round, 62 of them by spirits (65 before). The models made 23 of their cuts
    as spirits (24 before): people who steer barely lose anything.
- Couch with an idle P2 (1280x720): P2's spirit laid no walls and scored nothing over 3 rounds.
- LAN: host + 2 bots, Alice at `--net-sim=150,30,3`. hash_bad 0, client error avg 0.11 / max
  8.0, and a spirit cut Alice off.
- `proto_test` 1245 checked, passed. `start_screen_test`: 15 cards, all blurbs 2 lines.
  `party_test` (swerve) passed. `menu_fit_test`: 5/5 pages at 1.00.
- A 200 s `--verbose` windowed run (expert pad vs 5 bots, 8 rounds) quit with no ObjectDB or
  RID leaks. Only the engine's "orphan StringName" lines appear at exit.
- Screenshots in `test-output/c9/`:
  - `a_cut.png`, `a_spirit.png`, `a_duel.png`: 8 heads at 1600x900; the column, the strip, the
    chevron beam, a dashed spirit wall.
  - `a_replay.png`, `b_replay.png`: the replay at 1600x900 and 1280x720.
  - `a_podium.png`: MOST CUT-OFFS.
  - `b_2.png`, `b_4.png`: couch at 1280x720, with the idle P2 spirit.
  - `a_1.png`: the countdown strip.
  - `menu_custom2_1.png`, `menu_howto_1.png`: the menus at 1280x720.

### Audit 8 (a fresh auditor that hadn't seen the earlier ones): 7/10

It ran 13 quiet windowed runs (8 games) at 1600x900 and 1280x720. Screenshots are in
`test-output/audit-swerve8/`.

- **Now works:**
  - "Live arena is clear at both sizes, even with 8 heads."
  - YOU is unmistakable before GO.
  - A loud win, and good how-close lines.
  - Spirit mode with dashed walls gives being out a job.
- **Kept at 7 by, ranked:**
  1. The replay still zooms too far. Trails run under the scoreboard, the arena edge is cut
     off, and in one case your crash sat at the card's top edge (`g2_replay`, `g4_round`,
     `c1_spirit`). "THE FINAL CRASH" doesn't say whose crash it was.
  2. The match-winning moment cuts straight to the podium (`g5_cut`).
  3. Couch says "you" on a shared screen ("SLOW! for you"), and an idle couch seat drives
     into the wall every round.
  4. Wording slips: "GLINT CUT OFF YOU", "CUT OFFS" vs "MOST CUT-OFFS", "run into".
     **Fixed after the audit** (one-line string changes).
  5. Small issues: the DUEL! sub leaves one word on its last line; YOU/SPIRIT tags are tiny at
     1280 with 8 heads; "MADE YOU FAT!" fires while you're a spirit; the countdown plate
     overlaps the Pinwheel.
  6. Very early crashes in some rounds, quiet duels.
  7. The default length grows with the table ("first to 50" with 8), which reads as
     inconsistent with the menu's "first to 30".

## Where it stands

- **Score history:** audits 1-6: 7, 7, 7, 7, 7, 7; after the design swing: 7; after the
  presentation round (a fresh auditor): 7.
- **Done in cycle 7:** items 1-3 and 5 of the list below, plus the MOST CUT-OFFS title from item 4.
- **Next, from audit 8:** a replay zoom cap that keeps the whole arena outline in view and
  names the crash ("FLUX HIT THE WALL"); a replay of the match-deciding moment before the
  podium; couch plates that say P1/P2 and a bot (or a press-to-join) for an idle seat.
- **What I'd still change, biggest first:**
  1. **Give the HUD one home off the arena.** Wrap and clamp every column plate to the column right of the arena, move the feed under the scoreboard, and move the bottom plates below the arena. Every audit's top issue has been some plate over play.
  2. **Make spirit walls a choice.** Lay a wall only while the spirit's player holds a turn (or on a key press, with a cooldown), so an idle spirit never scores. Draw spirit walls dashed or dimmer, and give the cut beam an animated dashed style tied to the replayed head and shown only from the cut tick.
  3. **Frame the replay clear of the result banner**, or shrink the banner while the replay runs.
  4. **Give cut-offs the spotlight at the table.** Show a "most cut-offs" title on the podium and allow a short kill-cam mid-round when you are the victim.
  5. Use the same target wording everywhere ("first to N · win by 2"), and pick a colour for rivals that is further from your red.
