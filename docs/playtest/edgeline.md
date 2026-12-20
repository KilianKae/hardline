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

# Round 3

## Merged
`git merge main` (a1086cb, PROTOCOL 16) went in clean.

## Leftovers from round 2
- **A green marble on a green floor.** Every marble now has a dark rim (an inverted hull), so it
  reads on all ten themes. Tune it with `SumoBall.RIM_COLOR` and `RIM_SCALE` (1.12). Checked in
  `test-output/sumo_gen/rim_1.png`: green on Clover Halo, white next to white ice. The rim hides
  while a marble falls or is a ghost.
- **Ice and plate rings ran shortest.**
  - Ice grips a little: `SumoPhysics.ICE_GRIP` 0.35 (stone is 1.4).
  - Ice fields are narrower (`SumoGen.ICE_WIDTH` 0.75), and a ring may be at most 28% ice
    (`ICE_MAX`, was 38%).
  - Plates tilt less and more slowly: `PLATE_AMP` 0.06-0.095, `PLATE_PERIOD` 9-12.5 s.
  - The generator is now version 2.

  Results with 4 marbles, 80 seeds (the round-2 numbers are from 200 seeds):

  | Measure | Round 2 | Round 3 |
  |---|---|---|
  | Ice rings, mean round | 44.7 s | 55.5 s |
  | Plate rings, mean round | 51.6 s | 61.4 s |
  | Plain rings, mean round | 71.5 s | 69.3 s |
  | Median round | 64.7 s | 68.9 s |
  | Rounds of 60-90 s | 48% | 62% |
  | Rounds under 40 s | 20% | 10% |

  Ring builds: p95 56 ms, max 188 ms. The 600-ring test passes: 0 fallbacks, p95 92 ms under load.
- **The party rematch.**
  - In a party, the host's podium shows two buttons: **REMATCH** and **BACK TO THE PARTY**
    (`Party.leave_game()`, which takes everyone to the party view). Everyone else sees "or the party
    host takes everyone back".
  - The automatic rematch waits twice as long in a party, so the host has time to choose.
  - Checked with two processes in a LAN party: the match ended, the choice appeared, and BACK TO THE
    PARTY put the host and the guest in the party view. `tests/party_test.gd --party-games=sumo,sumo`
    passes.

## SkillLadder (QUICK PLAY only)
- **Hookup.**
  - QUICK PLAY's bots come from `SkillLadder.quick_skill("sumo")`. The menu says "vs EASY BOTS"
    (the button's tooltip says it too).
  - At the end of a quick match against bots only, the host calls `SkillLadder.report("sumo", won)`
    once for the local player, then rebuilds the bots for the rematch at the new level.
  - It never reports in custom games, in a party, or once another person has joined.
- **It wasn't fair.** The round-2 casual model wins 39% of duels against one easy bot, but QUICK
  PLAY filled all 7 seats. Rounds won by the human model, 60 seeds each:

  | Setup | Human's rounds | Fair share |
  |---|---|---|
  | casual vs 7 easy | 1/60 | 12.5% |
  | casual vs 3 easy | 6/60 | 25% |
  | casual vs 3 normal | 2/60 | 25% |
  | good pad vs 3 normal | 11/60 | 25% |
  | good pad vs 3 hard | 9/60 | 25% |

  So the ladder would never have left EASY: a newcomer would lose almost every match.
- **Fix:** each ladder level is a quick-play rung of its own, set in one table,
  `SumoConfig.QUICK_LADDER`:

  | Level | Rung |
  |---|---|
  | EASY | 2 **rookies** |
  | NORMAL | 3 easy bots |
  | HARD | 5 normal bots |

  Quick matches are first to 3 (`SumoConfig.QUICK_WINS`); custom games keep their own length.
  - A rookie (`SumoBot.ROOKIE`, skill 3) reacts 0.75 s late and is slower (4.6 m/s). It aims
    worse, waits longer between dashes, never dodges, and notices a crumbling tile late
    (`SKILL_FLOOR` 0.1, others 0.8).
  - The last one matters most. Before it, the rookies died to the floor at the same time as the
    human models, and still won 57 of 60 rounds.
  - Custom games' easy, normal and hard are unchanged.

  Rounds won by the human model on each rung, 60 seeds each:

  | Rung | Human's rounds | Fair share | Odds of the match (first to 3) |
  |---|---|---|---|
  | casual vs 2 rookies | 15/60 (25%) | 33% | about 18% |
  | kid vs 2 rookies | 10/60 (17%) | 33% | about 7% |
  | casual vs 3 easy | 6/60 (10%) | 25% | |
  | good pad vs 3 easy | 17/60 (28%) | 25% | |
  | good pad vs 5 normal | 8/60 (13%) | 17% | |

  The match odds come from round odds over a first-to-3 match.
- **Reading it.** The models are pessimistic: they don't learn, and they don't see a rival's dash
  coming. A real newcomer should reach the fair share on the first rung within a few matches, and
  a good player climbs. The casual model still finds rung 2 (3 easy) hard.
- **Needs hands:** does the first quick match feel winnable? To tune it, change the rookie row in
  `SumoBot.SKILL_*` (index 3) or the bot count in `QUICK_LADDER[0]`.

## Second first-time-player audit (`docs/playtest/audit2/edgeline.md`)
- **Name tags on the marbles at round start.**
  - Cause: the camera looks down at 62°, so a tag lifted 1 m in world space lands on the marble on
    screen. It was also about 27 px tall at 720 p, bigger than a marble.
  - Now `SumoBall.place_labels()` puts each tag (and your marker, and a couch P number) along the
    camera's up, a fixed share of the screen above the marble's rim. The gaps are
    `SumoBall.TAG_GAP` 0.022 and `MARKER_GAP` 0.03.
  - Tags are 20% smaller (about 22 px at 720 p). The declutter pass still hides any tag that would
    overlap another, and mid-fight only your own shows.
- **Exit render leaks after multi-round play.**
  - Godot's `--verbose` named one MeshInstance3D with a CylinderMesh and a StandardMaterial3D. It
    was the rock under the middle: `SumoView` built it for every ring but added it only when the
    ring had no hole, so each holed ring leaked one.
  - It is now built only when used. The marble outline and shadow materials are per marble, not
    static, so nothing outlives the scene.
- **Low edge contrast** (Lava's brown on red, Teal's mint on teal).
  - Every tile side that faces the drop now has a thin lip: light on dark floors, dark on light
    ones (`SumoView.LIP_WIDTH`, `LIP_LIGHT`, `LIP_DARK`).
  - It follows the crumble: when a tile goes, its neighbours' lips show.
- **The home panel ran past the bottom at 1600x900.**
  - Menu pages scroll now.
  - The network list sits above the ring explainer, and the intro says what QUICK PLAY and HOST A
    MATCH do.
- **The start-screen picture read as a pixel grid** (a flat 12×12 checkerboard seen from above).
  `scripts/sumo/sumo_preview.gd` now draws the ring as the game shows it: a stone disc seen at an
  angle on a thick rock side, circular seams, an outer band of stones with the light edge lip that
  glow and drop, and marbles with the dark rim. The marble choreography is unchanged.
- **Marbles are small** (low). Not changed: the camera frames the whole ring so you can see every
  edge, and closes in as the ring crumbles. To tune it, change `SumoCamera.MARGIN`.
- **Bots in glued pairs, hollow round dots** (low): not changed.

## The first 30 seconds
I timed from the start-screen card to the first shove (the first SU_BUMP with the local marble
in it; `sumo.gd` prints it as `[sumo] first shove …`).
- Headless, a scripted human model, from the scene opening: 1.3-1.9 s (2.9-3.5 s after the engine
  starts). It lands in the warm-up, which is a free-for-all you can shove in at once.
- Windowed, the sumo menu hosting at once: 2.6 s after launch.
- From a click on the card: about 0.5 s to the menu, then the QUICK PLAY click, then up to
  `QUICK_WAIT` 1.2 s of LAN look-up. So about 4-5 s with a person's click, well under the 15 s
  target. The warm-up already drops you in with bots, so there was no dead time to cut.

## Robustness
- **Ten minutes solo with bots** (`--sumo --host --bot --quit-after=600`, headless).
  - 10 rounds, 1 match, 0 SCRIPT ERRORs.
  - Memory: 383 MB at 1 min, 412 MB at 5 min, 414 MB at 8-10 min (peak 435 MB).
  - Ring builds: max 38 ms.
  - The only exit errors were the holed-ring core leak (two holed rings came up), which is fixed now.
- **QUICK PLAY path** (`--sumo-quick`, a test flag that hosts as the QUICK PLAY button does): 2
  rookies, first to 3, 0 SCRIPT ERRORs, and no leaks at exit under `--verbose`.
  Ten minutes on this path played a 6-round match (2-3 to a rookie). The host logged `quick play:
  lost` and kept the rung (one loss doesn't step down), with no leaks at exit.
- **A 3-player LAN session with a leaver and a late joiner.**
  - Setup: a host plus a bot. Client A joined with `--net-sim=80,15,2` and left at 64 s,
    mid-round. Client B joined 4 s later with `--net-sim=40,10,1` and stayed to the end.
  - 0 SCRIPT ERRORs in all three logs.
  - The host played 3 rounds (mean 55 s) and dropped A cleanly.
  - Every SU_SETUP geometry hash matched: A 2/2, B 4/4. B saw 3 rounds.
  - 2.3% of inputs were skipped, as the simulated loss predicts, and none were starved.
- **Party.**
  - `tests/party_test.gd --party-games=sumo,sumo --party-clients=1` passes.
  - A two-process LAN party driver played a match to the podium. The host's choice showed, and BACK
    TO THE PARTY put both players in the party view.
- **Logs.** Grepped every run for ERROR, SCRIPT ERROR and leaks. Apart from the core leak, the only
  ERRORs are the engine's exit lines for the dummy renderer, and with the core fixed they are gone
  too (`--verbose` runs list no leaked instances).
- **Port clash.** The Stack (24950-24969) and Pull (24940-24959) sessions use ports in Edgeline's
  24950-24959 range, so one podium run joined a Stack game. The final runs used 24951-24953, which
  were free at the time.

## What still needs real hands
- Whether the first rung (2 rookies) feels winnable and the climb feels fair:
  `SumoConfig.QUICK_LADDER`, rookie row index 3 in `SumoBot.SKILL_*`.
- Whether the rim reads well on a real screen, and isn't too heavy: `SumoBall.RIM_SCALE`.
- Whether ice with a little grip still feels like ice: `SumoPhysics.ICE_GRIP`.
- Whether 2× MATCH_END in a party gives the host enough time without making guests wait.
