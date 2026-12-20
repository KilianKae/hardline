# Keepline playtest log

Review of Keepline (`scripts/keep/`) after 93a76a1, 2026-12-19. Goal: find what keeps it from
being satisfying, fix it, and measure the result.

## How it was tested

- `tests/keep_sim_test.gd` (existing, extended): geometry, no tunnelling, knock-outs, catch,
  power-ups, 90 bot rounds. New cases: one-way wards, late catch, power-shot pierce, breach
  detection, remote ward grace (save, expiry, no grace).
- `tests/keep_balance.gd` (new): a balance report straight on `KeepSim`. For each layout and
  skill it gives round length, first brick and first knock-out, how many knock-outs come only
  after the crumble, bricks lost to sparks vs the crumble, catches and what a release does in the
  next 2 s, power-ups and whether their taker wins, and wins by seat. It also runs mixed skills
  and a lag model (below). `-- --rounds=N`.
- Event traces of single rounds (spark-by-spark logs of the shortest rounds, brick timelines).
- A lag model: a "player" who slides the ward toward where the spark is drawn, with no reading
  ahead, seeing the courtyard L seconds late. The bots can't show the problem because they
  predict where a spark will cross, which hides lag.
- Windowed `--screenshot` runs: 4 bots (shots at 20-92 s), a full match against an easy bot
  (round banner, podium), couch with 3 local devices plus a bot, the menu and How to Play.
- LAN: host + `--bot` client with 2 keeps; host + client at `--net-sim=150,10,0`; a client
  joining 20 s into a 4-keep round and leaving again.
- Every log was checked for script and engine errors. There were none apart from my own parse
  error, which I fixed.

## Findings (before)

1. **One miss killed a keep (the worst bug).**
   - A spark that slipped past a ward got trapped between the back of the ward and the bricks.
     It smashed a brick every 0.1-0.2 s until the heart broke, about a second later.
   - Traced rounds ended at **3.5 s** and **4.6 s**, with 5-8 bricks gone in one burst.
   - The bots made it worse: with nothing incoming, they shaded their ward over the nearest spark,
     which was the trapped one.
   - The knock-out was credited to the victim, because the spark's "last ward" became its own.
2. **The clock decided rounds, not play.**
   - With 3-4 keeps, 86-100 % of rounds were only settled once the keeps crumbled (80 s).
   - With hard bots, the crumble broke **4×** more bricks than sparks did (4 keeps: 1244 vs 338).
   - Skill barely mattered: after fixing (1) alone, a hard bot beat three easy ones only 8 of 20
     times.
3. **Faster sparks did not help.** Doubling the speed ramp barely changed brick losses: bots keep
   up at any speed. The levers that work are the number of sparks and what one miss costs.
4. **No health readout.** The plates showed name, round pips and OUT. How hurt a keep was could
   only be read from its bricks, and nothing warned that a heart was exposed.
5. **Remote players are ghosted through their ward.**
   - A client draws sparks 60 ms in the past, and its ward position reaches the host later still.
   - So a ward that is in place on the client's screen is not there yet on the host.
   - In the lag model, at 80 ms the player lost **2.5×** the bricks lost locally (48 vs 19).
     At 180 ms they lost **4.8×** (91 vs 19, 84 % blocked vs 97 %).
6. **Catch timing was strict.** It only worked if the button was already held at the moment of
   contact, which is tight for a person and tighter for a remote player.
7. **Colour identity.** The hub colour `#ff8a3d` sits next to Tiltline's yellow, and the new games
   crowd the same range (Stack, Artillery, Sumo, Dice). The Keepline menu also used its own amber
   (`#ffb347`), even closer to yellow.
8. Fine as they were:
   - Power-ups: the taker of either power wins somewhat more than even odds, neither dominates.
   - Seat fairness: all four rotations of the 3-keep layout show no role bias.
   - Mid-match join and leave, the podium, the couch layout, LAN snapshots (`rejected 0`,
     `dropped 0`).

## Changes

- **Wards block only from the front.** A spark moving away from a corner passes through its ward.
  A miss costs a brick and the spark flies back out, so the bricks are now real health.
  (Knock-outs now usually happen with 6-10 bricks still standing, once a path is open.)
- **Pacing, decided by play:**
  - The 2nd spark comes at 12 s and the 3rd at 28 s (were 25 s and 55 s).
  - From 35 s sparks **burn hot**: a miss breaks through a brick, so two are lost.
  - With 3-4 keeps a 4th spark joins at 48 s.
  - Wards shrink from 65 s (was 95 s).
  - The crumble is only a backstop, from 100 s (was 80 s).
  - The speed ramp is 0.012/s (was 0.008/s).
- **Power shot:** a released spark breaks through the first brick it meets (two when hot).
- **Late catch:** a catch pressed up to 0.15 s after the bounce still catches the spark.
- **Remote ward grace:** a spark that misses a remote player's ward waits at the ward line for
  that player's lag (RTT + 77 ms, capped at 0.22 s). If a late report covers it, it bounces.
  Local players and bots are unaffected.
- **Bots** aim at a breached keep (hard always, normal half the time).
- **Readability:**
  - Each plate has a brick bar that flashes on loss.
  - A breached keep flashes **BREACH** on its plate and a red ring on its heart. Its owner gets
    a callout and a chime, everyone else a feed line.
  - Hot sparks wear a flame halo. Power shots are bigger, with a long trail and a ring in their
    owner's colour.
  - New callouts: SPARKS BURN HOT, FOURTH SPARK, WARDS SHRINK. New sounds: `keep_hot`,
    `keep_breach`.
  - A light screen kick when your own power shot leaves.
- **Colour:** the menu and HUD title now read `Games.by_id("keep").color`. Proposed hub colour:
  **`#ff5cf0`** (crystal magenta). See the notes for the parent session; `games.gd` was not edited.

## After (`tests/keep_balance.gd -- --rounds=30`)

| layout, skill | round mean | decided only after the crumble | before (old rules) |
|---|---|---|---|
| 2 keeps easy / normal / hard | 81.5 / 71.8 / 88.5 s | 16 / 6 / 20 % | 53 / 66 / 86 % |
| 3 keeps easy / normal / hard | 80.7 / 83.9 / 88.6 s | 6 / 10 / 13 % | 80 / 86 / 90 % |
| 4 keeps easy / normal / hard | 88.1 / 89.2 / 95.5 s | 13 / 20 / 36 % | 93 / 96 / 100 % |

- Skill shows: a hard bot beats three easy ones in 26 of 30 rounds (was 24 of 30 with the old
  rules, and 8 of 20 with only the one-way fix). It beats three normal bots in 20 of 30 (was 17).
  Normal beats easy in 29 of 30 (was 21).
- No round under 18 s (before: 3.5 s). Longest 138 s, against a 180 s hard cap.
- Catch and release: 13-31 % of releases break a brick within 2 s.
- Power-ups: the taker wins 23-68 % against even odds of 25-50 %. In 4-keep games Mend is
  slightly stronger than Wide.
- Lag model (bricks lost in 30 × 60 s):

| view lag | no grace | with grace |
|---|---|---|
| 0 ms | 19 (97 % blocked) | — |
| 80 ms (LAN) | 48 (92 %) | 26 (95 %) |
| 180 ms (internet) | 91 (84 %) | 30 (94 %) |

- LAN at `--net-sim=150,10,0`: the host logged a save and no errors.

## Tests at the end

- `keep_sim_test` passes, and so do `proto_test`, `tilt_sim_test`, `pitline_sim_test` and
  `marble_test`.
- `qa_run.py proto cycle` pass. `leave fuzz` first failed with "Couldn't create an ENet host":
  another session was running the same suites on the default ports 24900-24909. Both pass on
  `--ports=25410-25419`.

## Still needs a human hand

- Does catching feel good with real hands? The 0.15 s late window and the 1.4 s hold are tuned
  for bots and reasoning, not fingers.
- Remote ward grace over a real internet link, Steam especially. Does a ward that saves a spark
  look sticky to the other players (the spark waits up to ~0.2 s at the ward line)?
- Whether three or four sparks plus hot sparks are too busy for a newcomer in a 4-keep couch
  game. And whether 35 s is the right moment for the hot phase.
- Mend vs Wide feel; Wide may want 12 s in 4-keep games.
- The hub colour proposal, once the hub session applies it.
