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
