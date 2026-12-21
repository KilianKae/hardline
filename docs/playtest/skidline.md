# Skidline playtest log

Review and playtest of the kart racer (`scripts/race/`), December 2026, Godot 4.8 rc1 on macOS.
All runs were automated (`--host --bot`, headless or windowed with `--screenshot`) plus headless
tool scripts that drive `CarPhysics`, `RaceCar` and `RaceBot` directly. Nothing here was played
by hand: see "Still needs a human" at the end.

## What was tried

- **Bot races:** 8 cars (7 bots plus the autopilot player) on every circuit, the daily track and
  `random:7`, several rounds as fixes went in, reading `[race-summary]`, `[race-host-summary]`,
  `[race-places]` and the new `[race-driving]` line.
- **Solo bot laps:** one car alone per skill (easy, normal, hard) per track, measuring lap time,
  seconds off the road, hard wall hits, drift starts and mini-turbos.
- **Physics probes:** acceleration, braking, top speed, off-road speed, wall glances, boost peaks,
  mini-turbo value per tier, oil and rocket spin cost.
- **Modes:** Race, Knockout (7 KOs), Time Trial (2 laps, ghost, medals), a 1-lap Cup (4 rounds
  into a new cup), couch Knockout with 3 local players plus 5 bots.
- **LAN:** host and joining client on localhost with `--net-sim=120,20,2`.
- **Screenshots** at 1600x900: live races on Greenhill, Frostbite, Neon and Magma; split screen
  with 2, 3 and 4 players and the warm-up; the home, custom, Time Trial, couch and garage pages;
  results and the track vote; Knockout before and after the first KO.
- **Tests:** `tests/race_tracks.gd` and the other repo tests, before and after.

## What was found and changed

| # | Finding | Evidence | Change |
|---|---|---|---|
| 1 | **Boosts ran away.** Nitro and mini-turbos added speed with no ceiling, so the soft cap let a boost reach 2.4x top speed (1420 px/s). A purple mini-turbo was worth a full second. | Peaks of 1.80x / 2.17x / 2.38x / 2.43x top speed for 0.35 / 0.7 / 1.1 / 1.3 s boosts. | A boost pushes up to `MAX_SPEED * BOOST_SPEED` and no further (peak 842 px/s = 1.43x of cruising). Tiers retuned to 0.4 / 0.85 / 1.4 s, so they gain +230 / +338 / +472 px over 3 s (before: +344 / +652 / +1011). `PHYSICS_VERSION` bumped to 2 so medal references are recomputed. |
| 2 | **Spin-outs dumped you facing anywhere.** The car rotated at a fixed rate until the timer ran out. | End headings scattered round the circle. | Oil spins exactly one turn and a rocket two, eased out, ending on the heading the car was travelling. |
| 3 | **Drifts had no slip angle.** The model rebuilds forward speed along the nose every step, so a drifting car looked identical to a gripping one. | Measured slip angle 0.0°. | The car is drawn yawed into the corner while drifting (owned cars from drift direction and steer, remote cars from the drift flag and turn rate); skid marks follow the drawn yaw. Physics unchanged. |
| 4 | **Bots did not really drift.** Drifts flickered on and off (up to 158 starts a lap), no mini-turbo ever fired, and hard bots cut apexes onto the grass (up to 2.8 s off-road per lap). | Lap traces; a drift's neutral yaw is about 1.9 rad/s against 0.94 needed on Greenhill. | Pure-pursuit steering onto the racing line with a shorter look-ahead (70 + 0.26 v), a drift that starts only where the road needs it and is steered by the same pursuit, held until the next spark level when close, with a 0.7 s cooldown. Hard bots now spend 0-1 s off-road a lap and fire mini-turbos; easy bots never drift. |
| 5 | **Bots drove straight over oil.** | 0 dodges in race logs. | Oil slicks remember their track position; bots shift lane round any slick 0-480 px ahead (easy bots notice only half of them). Closest approach in the test: 65 px against a 44 px hit radius. |
| 6 | **A rocket hit came out of nowhere.** No warning on the target's screen. | Screenshots of a rocket chase. | A quickening beep, a flashing ROCKET! with a pointer to the rocket and the shield key if one is held. |
| 7 | **The vote screen hint was unreadable** over the bright track. | Screenshot. | A dim band behind the cards and a lighter, outlined hint. |
| 8 | **A new cup could open on the track the last one ended on.** | 1-lap cup log. | The first track of a new cup avoids the last track. |
| 9 | **Grid cars read 1 km/h** during the countdown. | Screenshot. | Velocity zeroed while frozen. |
| 10 | **RESTART LAP showed in every mode's pause menu.** | Screenshot. | Shown in Time Trial only. |
| 11 | **Knockout gave no sense of danger.** You saw "KNOCKOUT IN 5" only 5 s before, and nothing said who would go. | Screenshot. | The clock panel counts down NEXT KNOCKOUT IN n the whole time, and the last running car's standings row pulses red with "KO". |
| 12 | **My own version bump hid earned medals** (and could re-lock the GOLD / AUTHOR paints) until that track's Time Trial was opened again. | `cached_medal` read only the current version's reference. | It falls back to the last older reference. |
| 13 | **Time Trial cards** had DRIVE buttons of different widths and promised medals they never showed. | Screenshot. | One button width; the medal is shown beside the best lap in its colour. |

### Numbers after the changes

Solo flying laps (s), easy / normal / hard:

| Track | easy | normal | hard | hard off-road |
|---|---|---|---|---|
| Greenhill Ring | 17.6 | 15.6 | 14.7 | 0.0 s |
| Dune Run | 24.7 | 21.8 | 21.6 | 0.7 s |
| Frostbite Pass | 35.3 | 31.1 | 29.0 | 0.3 s |
| Neon Eight | 22.9 | 20.5 | 19.0 | 0.0 s |
| Harbor Loop | 29.3 | 24.8 | 23.6 | 0.5 s |
| Magma Works | 26.3 | 24.0 | 22.7 | 0.9 s |

Other measurements: 0 to 500 px/s in 1.35 s, braking from top speed in 0.47 s, off-road settles
at 339 px/s, a 45° wall glance keeps 402 of 600 px/s, an oil spin costs about 1.1 s and a
rocket about 1.9 s. 8-car races: hard wall hits about 0, `rejected` 0, oil hits 0-7 a race. LAN
with 120 ms / 20 ms jitter / 2 % loss: 0 rejected, 0 dropped, the client finished 2nd.

### New test

`tests/race_sim_test.gd` (headless, about 4 s) locks in findings 1, 2, 4 and 5, plus the medal
reference lap: boosts stop at the cap, each tier pays more, spins end facing the road, every
skill laps every circuit plus two random seeds and today's daily track, hard bots stay on the
road and off the walls, normal and hard bots fire mini-turbos, harder is faster, a hard bot
misses an oil slick on its line. With oil dodging switched off it fails (closest 0 px).

## Seen, not changed

- **Greenhill Ring is flat out all the way round:** the racing line never asks for less than top
  speed. It is the friendly first track, so it is left as is; Frostbite and Harbor ask for
  braking on 11-12 % of the lap.
- On Neon Eight and the daily track bots drift but rarely hold long enough for a mini-turbo.
- Name tags overlap when cars bunch up.
- The countdown's track banner sits over the grid.
- Couch name tags show player names rather than P1 / P2.
- Trees on snow tracks read as flowers.
- In a Race, once every human is home and 8 s have passed, bots still running get DNF. That is
  by design (the grace timer), but it can look abrupt from the stands.

## Still needs a human

- How drifting and boosting **feel** on a keyboard and a pad, especially the drawn drift yaw and
  the smaller mini-turbos.
- Whether the rocket beep is audible and not annoying, and whether the pointer reads at a glance.
- Couch play on real devices (several pads), and Steam lobbies.
- Records set before this change were driven with the 2.4x boost: the existing best lap on Dune
  Run (0:19.93) may now be very hard to beat. Records were not wiped.

# Round 2: deep playtest

## How it was played

- **A model human on real input** (`tests/race_human.gd`, run by `tests/race_human_test.gd`). It
  drives the real race scene through `Input.parse_input_event` key and joypad events. Each
  level (novice, casual, good) has its own reaction time (0.30, 0.24 and 0.19 s), a delayed and
  partly predicted view of the car, and pure-pursuit aiming. On keys it steers with duty-cycled
  holds; on a pad it has a thumb rate. It drifts at the turn-in and lets go when the road
  straightens or the edge comes up. It shields on a rocket warning after its reaction time, and
  resets when stuck. Each run reports laps, drifts, turbos per level, failed drifts, off-road
  time, wall hits, spins and the full finishing order with times. More than a hundred races
  were run across the 6 circuits, generated seeds and daily tracks, on keys and pad, against
  easy, normal and hard bots.
- Windowed screenshots (1600x900) of the grid, pack racing, Frostbite, Time Trial, rockets
  forced at the player, and the Time Trial menu with real records.
- Subagents: a first-time player (menus, HUD and readability), a bug hunter (Time Trial,
  resets, Knockout, lossy network, party), and offline balance numbers (corner needs, bot turbos,
  200-seed generator sweeps).
- LAN host and join on a generated track. The party flow from the start screen
  (`tests/party_test.gd --party-games=race`), both the plain start and the start from Skidline's
  own menu.

## Found and changed

1. **Drifting felt wrong at human timing.** Every drift by the good model failed (24 of 24 ran
   to the edge). The cause was the physics: the hands-off drift arc was 2-3x what the corners
   need, and full-in was tighter still. Now hands-off is 0.32, full-in 0.75 and full-out 0.08 of
   the drift yaw, and the lean follows the stick with a short lag. Holding the drift in charges
   the sparks slightly faster.
2. **Keyboard drivers weaved wall to wall.** A full-lock tap at speed overshoots. A held
   steering key now starts at half lock at speed and tightens over 0.45 s. Casual keyboard and
   pad models now finish within a few tenths of each other (before, the keyboard driver was last
   with 10.5 s off-road while the pad driver won).
3. **Bots barely mini-turboed.** Neon gave 0 turbos, the sim test 10 and 9. The drift aim now
   uses the new drift arc, a too-early abort was removed, and normal and hard bots drift sooner.
   The sim test now gives 18 and 22, Neon gives normal 2 and hard 4. Bot speeds moved too:
   normal 0.87, and easy 0.74 with more catch-up. Against seven easy bots, the novice model now
   places 1st-8th depending on the track (it was last on every twisty track) and casual players
   win. Against normal bots, places spread 1-8.
4. **Bugs (bug hunter, all fixed):**
   - A Time Trial restart from the line made the next lap count from the restart, and 161
     states were rejected; now 0 are.
   - A reset lost on a lossy link froze the car (150 of 150 rejected; the reset flag is now
     resent for 0.25 s).
   - Knockout with one car never ended (it now finishes at the track's laps).
   - Track votes packed player ids into 32 bits (Steam ids are 64-bit). R_VOTES now carries a
     PackedInt64Array (proto type only, no PROTOCOL change).
5. **Name tags overlapping, under other cars, and through the minimap.** Tags are now laid out
   together on one layer above every car, bridge and tree: an overlapping tag moves up a row,
   up to three rows, then fades. Your own car gets a chevron instead of a tag. The minimap panel
   is nearly solid.
6. **The countdown banner covered the grid.** The start lights and track title now sit on the
   half of the screen the field isn't on (the cars ahead lie along your heading).
7. **Snow trees looked like flowers.** They are firs from above now: three rings of short
   needle points and snow on the upper left.
8. **Rocket warning.** With rockets forced at the player: the pointer and "ROCKET!" read at a
   glance. The beep now quickens less (0.13-0.45 s apart) and is 2 dB quieter. A hit says
   "ROCKETED BY <name>".
9. **Readability (first-time player):**
   - The drift charge is a 3-segment meter with "DRIFT TURBO / DRIFTING / LET GO: TURBO n".
   - The clock says RACE or LAP.
   - Time Trial shows "LAP n / TIME TRIAL" instead of "1ST / 1".
   - Knockout says "LAST PLACE OUT IN n".
   - The oil item caption is readable, and the panels are solid.
   - A new best race time is announced at the finish.
   - The couch join line lost its stray comma.
   - Quick Race no longer starts an empty track (No bots means five bots there; Custom Race can
     still race nobody).
10. **Old records (the 0:19.93 Dune Run lap was set with the old boost).** Records now carry a
    physics version. Older bests become legacy: "Old best 0:19.93 (old handling)" shows on the
    cards, the HUD and the daily line until a new best beats it, while the current-physics best
    starts afresh. Old ghosts are not replayed, and earned medals and paints are kept. The
    migration is tested in race_sim_test.
11. **Generated tracks.** Random and daily circuits already existed (Random is always one of the
    four vote options). They were "potatoes": 0.2-3.7 s to build because most attempts failed on
    one tight corner, and one seed in 200 shipped with an overlap. Now:
    - Tight corners are eased instead of rejected.
    - There are three layout styles (rings, bays, peninsulas) with 2-6 real corners a lap
      (the hand-made tracks have 0-10).
    - Jumps go on the straightest stretch (landing in a bend put the hard bot into the
      barrier), and the road is 104 wide instead of 92.
    - Laps follow length (3-5).
    - If no attempt passes, a known-good layout is used.
    - The host sends a layout number and a client warns if its own build differs.
    Over 200 seeds: no problems, every lap clean for the hard bot (under 1.5 s off-road, at most
    one wall touch), median build 61 ms and the slowest 352 ms. The casual model wins against
    easy bots on all tested seeds; the novice model finishes every time.

## Numbers

| | before | after |
|---|---|---|
| good-model drifts that turbo | 0 / 24 | most; fails are now edge exits |
| bot turbos per lap, sim test | 10 / 9 | 18 / 22 |
| novice vs 7 easy, twisty tracks | 8th of 8 | 1st-8th |
| generated build, median | ~600 ms | 61 ms |
| generated seeds with a hard-bot wall problem | 2 / 200 | 0 / 200 |
| lossy reset rejected | 150 / 150 | 0 / 150 |

## Seen, not changed

- The event feed floats mid-right without a backing (readable on every theme we shot).
- Harbor is still hard for the novice model against easy bots (7th-8th): it is the twistiest
  hand-made circuit.
- Invalid daily ids (`daily:banana`) still build a circuit (hashing the text), which is harmless.
- The bot sometimes aborts a drift on daily:2026-12-19 (the aim point there turns the other way).
- The back button label is being changed by the start-screen session (Skidline's already says
  ALL GAMES).

## Still needs a human (round 2)

- The drift feel on a real keyboard and pad at the new arcs (0.32 / 0.75 / 0.08). The model
  says it works, but only hands can say it's fun.
- The rocket beep's volume and pace on real speakers.
- A real newcomer against easy bots on Harbor and Frostbite.
- Couch play with several pads, and LAN or Steam play between two machines on a generated track
  (the layout check logs `[race] track shape differs from host` if a build ever differs).

# Round 3: newcomer defaults, leftovers, first 30 seconds, robustness

## Changed

- **Quick Race on the SkillLadder.**
  - Bots start at `SkillLadder.quick_skill("race")`, and the level shows on the QUICK RACE button
    ("EASY BOTS ▸").
  - P1's result is reported once per race: 1st is a win; the race ending before you finish is a
    loss. The bots already racing take the new level at once, and the feed says "Next race:
    NORMAL BOTS".
  - The ladder runs only for solo quick races hosted on this machine outside a party
    (`RaceServer.ladder`, `race.ladder_on()`). Custom, LAN, couch, Time Trial and party races
    never move it.
  - In the 10-minute soak the level went 0→1→2, then two losses 2→1, a win 1→2.
- **Back to the party from the results.** The results and vote screens have a leave button: BACK
  TO THE PARTY for the host (everyone goes back), LEAVE THE PARTY for a member, LEAVE RACE
  otherwise. The pause menu uses the same words (`Party.leave_label`).
- **Start-screen card.** It shows a real generated circuit (today's daily first, then a fresh one
  every 9 s) in its theme's colours, with a pack of four racing round it. The circuit builds on a
  worker thread (`scripts/race/race_preview.gd`).
- **Round-2 leftovers fixed:**
  - The event feed sits on a dark strip.
  - `daily:<not a date>` builds today's daily, and `random:<not a number>` a fresh seed.
  - The suspected lap counter after the finish was already capped at the race's laps.
- **Round-2 leftovers that need hands,** one constant each to tune later:
  - Easy bot pace: `RaceBot.SKILL_SPEED[0]` (0.74).
  - Easy catch-up: `RaceBot.RUBBER_AHEAD[0]` (0.12).
  - Easy catch-up release: `RaceBot.RUBBER_RELEASE[0]` (0.9).
  - Generated road width: `TrackDefs.GEN_HW` (104).
  - Drift arcs: `CarPhysics.DRIFT_NEUTRAL / DRIFT_TIGHT / DRIFT_WIDE` (0.32 / 0.75 / 0.08).
  - Rocket beep pace and volume: `race_hud.gd`, the `rocket_beep` clamp (0.13-0.45 s) and -12 dB.

## The first 30 seconds (measured)

- Path: start-screen card → Skidline menu → QUICK RACE (it checks the LAN for at most 1.2 s, then
  hosts) → race.
- The race scene opens about 2 s after a cold launch. From a running app, the menu → race step
  takes under 1 s.
- **Before:** 10 s of warm-up and 4 s of lights, so lights out 14 s after the race opens, about
  17 s from the click.
- **Now:** a solo quick race warms up for 3.5 s (you can already drive and drift). Lights out comes
  7.6 s after the race opens, **about 10 s from clicking the card**, into a pack of five or more
  bots heading for the first corner. A friend joining stretches the warm-up as before
  (`RaceServer.JOIN_EXTEND`).
- The first mini-turbo by a driving bot came 12-17 s after the race opened. A human drifting in
  the warm-up gets one sooner.
- The log prints `[race] timing:` lines for this.

## Robustness

- **10 minutes solo** (7 bots, headless, `--race-ladder`): 6 races, 141 laps, 125 items, 0
  rejected states, 0 SCRIPT ERRORs, nothing leaked at exit. `[race-soak]` once a minute: nodes
  109 throughout, objects 2687-2708, orphans 0, memory 160.6 → 164.7 MB (flat after the first
  minute).
- **3 players on LAN, with a leaver and a late joiner:** a host with a couch guest, plus client A,
  who quits after 40 s mid-race. Client B joins 6 s later and races the next track (2nd place).
  0 rejected states, 0 dropped snapshots, no errors or leaks in any log. At most two Godot
  processes ran at once, so there were three people at once only through the couch guest.
- **Party:** `tests/party_test.gd --party-games=race` passes, both the plain start and the start
  from Skidline's menu.

## Audit 2 (folded into round 3)

- **Home page cut off at 1600x900:** the record cards' text wraps and their names trim, so the
  page fits the window (shot at 1600x900).
- **"No bots" while five bots join:** the Quick Race page's picker says "Auto (5 bots)" for 0,
  and the page text no longer has to explain it. Custom Race still says "No bots".
- **Fresh levels:**
  - Quick Race starts on a generated circuit 75 % of the time (`RaceMenu.QUICK_FRESH`, was 25 %).
  - The track vote offers two hand-made circuits and two fresh generated ones ("Random #n",
    "Fresh circuit, never raced"), each drawn by its real shape.
- **GO! and other callouts covered your car:** they now sit at 27 % of the screen height (was
  42 %), above the car and under the clock.
- **The item caption was clipped and dark on sand:** the item box moved up 22 px, and the caption
  is lightened and outlined.
- The audit's "event feed floats" and "tag over the minimap" items were on main before the
  round-3 fixes. The feed now has a backing strip, and the car seen at the minimap's corner was
  outside the panel.
- "1 laps" now reads "1 lap".

## Round 4 (audit 3: from "works" to "fun")

**The win moment.**
- Crossing the line 1st shows a huge **YOU WIN!** on a dark plate and plays `race_win`: the
  finish fanfare, then a held chord over a crowd cheer (new, from `tools/gen_race_audio.py`;
  the other race sounds came out byte-identical).
- Any other place shows "YOU FINISHED 6TH" with a smaller "0.13 s behind Dune" line under it.
  The finish clears earlier callouts, so NEW BEST LAP no longer piles on top. Callouts are
  hidden on the results and vote screens, where they had shown through the panel.
- The results headline was "RESULTS". It is now:
  - when you win: "YOU WIN!" and "Won by 5.63 s over Taz.";
  - otherwise: your place with "0.13 s behind Dune in 5TH. Ziggy won, 0.70 s ahead." (or
    DID NOT FINISH / KNOCKED OUT);
  - with nobody local, e.g. spectating: "<NAME> WINS!".
- A SkillLadder line says what comes next: "You beat them: NORMAL BOTS next race".
- The one local player is **YOU** in results, standings, the feed and cup lines. Couch races keep
  real names. Shots: win on Dune (the brightest theme), loss on Neon Eight (the darkest).

**Callouts you can read.**
- Every callout over the track sits on a solid dark plate (88 %): the GO/lap/finish callouts, the
  banner, the track name under the lights, WRONG WAY, ROCKET!, SHIELD UP, spectating, the item
  name, and the split/finish line under the clock.
- Text outlines fade with their text, and feed lines fade out in 0.35 s (was 1 s, with the
  outline left behind).

**An exciting first 30 s against easy bots.**
- Cars were ghosts for 2.5 s after lights out, so the player passed through the pack. Now it is
  1.0 s (`Race.START_GHOST`). Autopilot vs 5 easy bots: the first bump came 1.1-1.8 s after
  lights out (was 62-72 s), and the first place gained 1.2-1.8 s after. 0 walls and 0 resets
  from the extra contact.
- Easy bots alongside a human in the first 12 s lean into them (`RaceBot.ELBOWS` 60/45/30 px).
- Easy bots no longer get lapped. Behind the best human they speed up by up to 32 %
  (`RaceBot.RUBBER_BEHIND` [0.32, 0.1, 0.045], was 4.5 % for all), until the release near the
  end. Autopilot on Greenhill and Random #907, 5 laps:
  - before: 2-3 of 5 bots LAPPED, the rest 19-27 s behind;
  - after: none lapped, 7-21 s behind.
- The human models still win, by 3-7 s: keys:casual on Harbor 1st by 6.4 s, pad:novice on
  Random #77 1st by 3.0 s. The models start last and never touched the pack, so the start
  contact above is from autopilot runs.

**Variety on first look.**
- The start-screen card opens on a fresh circuit, different every launch; today's daily comes
  second. Its caption has its own strip at the top, so the track can't overdraw it.
- The first Quick Race of a launch is always a generated circuit (`QUICK_FRESH` 75 % after
  that).
- The generator has a fourth layout: a lopsided figure eight over its own bridge. Over 300
  seeds: 109 eights, 0 fallbacks, 0 problems, 91 ms each.
- `TrackDefs.GEN_VERSION` 2: generated layouts changed, so bests and ghosts saved on
  `random:`/`daily:` ids from older layouts are dropped. Medals and wins stay.

**Other audit-3 items.**
- How to Drive now opens with laps and how to win.
- The item name has a plate on every ground.
- "Item box under the race timer" on Random #907 was one camera position: boxes are in the
  world and the timer is screen-fixed, so any box can pass under it. Not changed.

**Still needs real hands.** Whether START_GHOST 1.0 s feels like a fair scrap or a pile-up with
a full grid of humans. Whether the `race_win` cheer is too long or too loud on speakers. Whether
easy bots at 32 % catch-up feel like they "cheat" to a newcomer watching the minimap.

## Round 5 (audit 4: polish the new layers)

**Easy bots keep a race.** Audit 4: they trailed by 4-5 s a lap, so a 5-lap race could put the
back of the pack a lap down.
- An easy or normal bot more than `RaceBot.CATCH_GAP` (480 px, about a second) behind the best
  human speeds up on the straights, by up to `CATCH_BOOST` (50 % easy, 32 % normal) at 4 s
  back, all the way to the line. Well behind, it also takes the racing line and corners at the
  grip limit, and an easy one drifts the big bends. Inside CATCH_GAP it gets no help, so
  catch-up never passes you. Hard bots are unchanged.
- Autopilot (hard) vs 5 easy bots, 5 laps, items on, 8 tracks (Greenhill, Harbor, Dunes, Neon,
  Random #907, #77, #1942, #4242), the bots' gap at its finish:
  - before: 9-31 s, median ~17 s, one bot LAPPED on Harbor;
  - after: median 4.6 s, 38 of 40 bots within 8 s (two item-hit outliers, 10.4 and 13.1 s).
- Normal bots: 2.6-9 s, median ~4 s (normal at full help stays quicker than easy).
- The human models still win, but now with the whole pack close (5 laps, 5 easy bots):
  keys:casual on Greenhill 2.8-4.6 s back, on Harbor 1.7-2.3 s; keys:novice on Dunes 2.0-2.6 s;
  pad:novice on Random #907 0.7-1.6 s.
- race_sim_test checks the catch-up (help to the line, none inside CATCH_GAP, hard unchanged).

**No more blobs.** Audit 4: some fresh circuits were plain blobs (#1942, #37878).
- A shape test: a blob has no bridge, no hairpin (120 degrees within 1000 px) and no bay 14 % of
  its short side deep inside its convex outline. By that test 48 % of seeds were blobs.
- `TrackDefs.has_character()` now requires 3+ real corners (60 degrees within 1000 px) and an
  eight, a hairpin or a deep bay; a layout without it is rolled again. Each seed keeps its own
  style across tries, so the mix stays a quarter each (redrawing it made 2/3 of them eights).
- The wobbly ring (8 % of tries passed) is now a ring with a bay and a tongue across from it. The
  peninsula is a tongue, two tip points close together on narrow sides (1 try in ~950 passed;
  its seam wrap pushed the wrong way).
- 1000 seeds (1-500, 37500-37999): blobs 48 % -> 0 %, 0 fallbacks, 24 % eights, 113 ms a
  build (was 78; worst ~0.6 s). The vote builds its fresh thumbnails on a worker thread.
  `GEN_VERSION` 3. race_tracks checks 60 seeds for blobs and the mix of eights.
- Bots race the new shapes with 0-4 wall taps and 0 resets.

**Nothing over the play.**
- The lap split and the finish pill were drawn at the same spot under the clock (the split
  showed through). They stack now: finish pill, then the split, and callouts start below both.
- YOU WIN! was a 4 s plate over a third of the track while the others raced the grace period. It
  is a 1.6 s pop at the line now (`RaceHud.FINISH_PLATE`); the pill under the clock keeps saying
  "YOU WIN! · 0:30.30". Loss plates ("YOU FINISHED 3RD", "0.17 s behind Kilo") stay 2.2 s.
- The results panel is opaque: car name tags showed through the YOU row.
