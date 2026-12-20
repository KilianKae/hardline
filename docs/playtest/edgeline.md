# Edgeline: round 2 playtest

## What changed
- **Generated rings by default** (`scripts/sumo/sumo_gen.gd`, VERSION 1). Each ring comes from a seed and is made of:
  - a shape, a middle, a field, a crumble pattern, a theme, and a name and blurb;
  - checks it must pass, or it is rejected and drawn again (up to 24 tries): fair starts for every player count, nothing unreadable or too fast, something left to stand on near the end.
  - The classic five are still there: Rings → Classic five, or `--sumo-rings=classic`.
- **Network.** SU_SETUP gained the dictionary keys `size`, `gen`, `attempt`, `hash` and `name`. There is no layout change and no PROTOCOL bump.
  - The client rebuilds the attempt the host sent and checks its geometry hash against the host's.
  - The host builds the next ring on a worker thread during the results.
- **Longer rounds.** Changes in SumoPhysics:
  - dash 9.6 → 8.4;
  - knocks -12% softer;
  - grip 0.9 → 1.4;
  - brace 0.35 → 0.5;
  - a landed ram counts for more (bonus 0.12 → 0.35).

  Crumble ends at 88/90/90 s. Duel rings are bigger (r 10.4).
- **Bots.**
  - They see rivals as they were up to a reaction time ago: easy 0.55 s, normal 0.28 s, hard 0.15 s.
  - Easy is slower and sloppier.
  - On Turntable they go round the post rather than pushing through it (the old 1v1 stall).
- **Menu and visuals.**
  - Rings picker with distinct colour squares; How to Play rewritten.
  - The camera fits big rings above the HUD bars.
  - Pale-theme bumpers are recoloured.
- **Party.**
  - In a party, the menu no longer runs QUICK PLAY's search or joins, and Cancel no longer calls `Net.leave()`.
  - When the host ends the session, clients land in the party view.
  - The leave button uses `Party.leave_label`.
- **Real-input autopilot.** `--sumo-human=keys|pad` drives the game through `Input.parse_input_event` and sees the ring 200 ms late.

## Evidence
**Generator** (`tests/sumo_sim_test.gd`, 600 rings: 200 seeds × 3 sizes):
- 184 different shape/middle/field/crumble mixes and 420 names;
- 0 fallbacks;
- build time median 11 ms, p95 79 ms, max 223 ms on an idle machine;
- every spawn stands for 700 sampled spawns;
- rebuilding from the host's attempt gives the same hash.

**LAN** (host + `--join` with `--net-sim=60,10,2`): 5 of 5 rings printed `hash ... ok`, the warm-up included.

**Human models** (`tests/sumo_playtest.gd`):
- A human model is a 200 ms delay, 8-way keys with feathering (or a shaky stick), greed and fumbled dashes.
- 200 seeds per config, before the last easy-bot and post changes:

| config | median round | rounds in 60-90 s | under 40 s |
|---|---|---|---|
| duel | 61.6 s | 50% | 30% |
| party (4 players) | 60.9 s | 48% | 22% |
| full (8 players) | 75.1 s | 63% | 7% |
| classic rings | 57.6 s | 40% | 26% |

- Round 1 was 25-60 s.
- Outs: 68-80% involve the crumble (knocked into a crumbled gap, or caught by it). In round 1 the crumble rarely decided anything. Rolling off alone is rare (≤0.04 per round).
- Skill now shows: a hard bot beats an easy one 21 of 32 times. Before the ram change it was 17 of 32.
- After the last tweaks (80 seeds):
  - a casual keyboard human wins 42% of duels against the easy bot (it was 25%);
  - a good pad player wins 27% of duels against the normal bot.

**Final 200-seed runs**, after all the bot and physics changes (5 processes in parallel, so build times are inflated):

| config | median round | rounds in 60-90 s | under 40 s | outs involving the crumble |
|---|---|---|---|---|
| duel | 63.2 s | 50% | 25% | 82% |
| party (4 players) | 64.7 s | 48% | 20% | 69% |
| full (8 players) | 74.8 s | 62% | 9% | 69% |

- Win rates:
  - duel: casual keys human 39% vs the easy bot;
  - party: normal bot 50%, good pad 20%, easy bot 19%, casual keys 12%;
  - full: the human models win 9% between them.

**Start-spot fairness** (`--fair`, 30 generated rings × 12 rounds of 4 identical normal bots):
- spot wins were [75, 90, 93, 102] against 90 each by chance (χ² ≈ 4.2, 3 df, not significant);
- no ring had a spot win 7 or more of 12.

**Real input:** `--sumo-human=keys` sent 568-648 key events and rolled 2.2 m/s; `--sumo-human=pad` rolled 2.5 m/s. Dashes reach the game.

**Screenshots** (`test-output/sumo_gen/`): 12 generated rings during the countdown, plus fixes checked for camera fit and bumper colour. All were readable: edge, hazards, name and blurb.

## First-time-player audit (docs/playtest/audit/edgeline.md), folded in
- **Overlapping name tags.**
  - Tags are smaller (font 19 → 17).
  - In the warm-up and countdown a tag that would overlap a nearer one hides, never your own, with a margin so names don't blink.
  - Once the fight starts only your own name stays, faint: the board's colour dots say who is who.
  - Checked: `test-output/sumo_gen/tags_1.png` (warm-up, 8 marbles) and `tags_2.png` (mid-fight).
- **Unlabelled red numbers.** The board has a header, ROUNDS over the pips and KO over the red knockout counts. Empty pips are brighter.
- **Solo bots.**
  - The saved default is "Fill the ring"; only automated runs start with none.
  - A player who picks None and plays alone now gets one bot, which leaves when a friend joins. Before, a round would end the moment it started.
- **HOST STEAM LOBBY** is greyed out, with a tooltip, when Steam isn't running (as in Tiltline).
- **Bots in glued pairs:** not changed. The pairs in the stills are two bots mid-shove; the crowd penalty spreads targets out. Worth a look live.
- **Back-button label:** left to the start-screen session.

## Still open, and what needs real hands
- **Human models vs bots.** Human models still lose to bots of the same tier more than people probably would. Real players should tell us whether easy is easy.
- **Short rings.** Ice rings (~40 s) and plate rings (~46 s) are the shortest. A knock into a gap decides most rounds, which may feel random; skill matters more now, but people need to judge that.
- **Low contrast.** A green marble on Garden's green floor is hard to see. "Clover" lobes can be subtle.
- **Generation spikes.** Under load a ring can take ~1 s to build. Only the first warm-up ring is built in place; the rest are built on a thread.
- **Results.** The results screen goes into a rematch inside Edgeline, not back to the party (the party leaves through the pause menu).
- **Hub** (may be fixed on main by now). `scripts/ui/games_hub.gd` `_card()` ignored the `preview` key (a shared file, left alone). The one-line fix:

  ```gdscript
  var pic: GamePreview = load(str(g.preview)).new() if g.has("preview") else GamePreview.new()
  ```
