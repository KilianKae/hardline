# Pitline (tilt-maze race): audit 3

Shots: `shots/m_pit_1.png`, `shots/pit_q1_*` (`--pit-quick`, seed 11, three rounds: Birch Switchback easy, Cherry Run medium, a tier-2 maze), `shots/pit_s2_*` (seed 4242, Cherry Garden), `shots/pit_s3_*` (seed 907, Cherry Switchback). Logs: `logs/pit_*.log` (clean). Note: `--menu-page=howto` didn't produce a shot in my first batch; see the How to Play rerun note below.

## Newcomer read
- The menu is the best-looking in the set: a 3D board behind, "HOW IT WORKS" in two sentences, and "VS EASY BOTS · A FRESH MAZE EVERY ROUND" under PLAY.
- In game the HUD is plain: "NEXT: CHECKPOINT 1 OF 3", "IN THE CUP", "8 s LEFT", HOW FAR bars and "FIRST TO 3 WINS".
- The feed line "Ratchet at 2, 7.4 s behind you: jolt!" uses "jolt" without the HUD ever saying what a jolt is. How to Play does explain it ("a rival's checkpoint nudges your ball a little", h_pit3_2), but a newcomer who skipped it won't know (low).

## Audit-2 issues
1. Easy-tier mazes look alike: **partly fixed.** The host now skips "columns again" mazes within one match (`fresh maze search, tier 1: ... skipped (columns again)`, pit_q1.log), and wood changes round to round (birch → cherry). But across games the Switchback family still dominates easy: seeds 11 and 907 both gave a "Switchback" with S bottom-right, checkpoint 1 top-right and the cup bottom-left (pit_q1_1 vs pit_s3_2). Seed 4242 gave a different Garden.
2. Round intro, countdown and rival tags overprint: **fixed.** The name, tier, one-line description and digit now sit in one panel below the board (pit_q1_1, pit_q1_5).
3. Rival name tags stack into one block: **fixed.** A pack shares one tag ("Ratchet +2").
4. A winner who leaves voids the round: **fixed in code** (read, not re-tested over LAN). `pit_server.gd` now keeps finishers who left in `_this_round()`, lists them as "Name (left)" and decides the winner over that table. A leaver can't win the match ("A match is not won by someone who has gone").
5. Rounds very short: **still true** (11.7 s easy and 15.6 s medium for the autopilot). The full first-to-3 match took about 90 s, including about 25 s between rounds (info).

## New findings
1. **Your own ball has no marker** (low-medium). Bots have coloured rings, and your steel ball is the plain one (pit_s3_2: Player950's ball at checkpoint 1 is unmarked). On a busy start it's easy to steer the wrong ball in your head. Every other ball game has a YOU cone or ring.
2. **The autopilot won 3-0 against easy bots, finishing 4-8 s ahead** (pit_q1.log). The ladder will step up, but a first match is a solo time trial with ghosts far behind (low, expected for easy).
3. The "jolt" mechanic is in the feed and How to Play (`shots/h_pit3_2.png`, which fits the panel), but no HUD line explains it (low).

## Fun check
Gorgeous and readable, with a clear goal and a tense 8-second "last chance" after the first finisher. Mazes now vary within a match. Rounds are short, so it's a good quick opener. It needs a YOU marker, and the easy tier needs more than one family of layouts.

**Group fun: 7/10.**
