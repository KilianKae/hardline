# Puttline playtest log

## Round 5: nothing over the play (audit 4, ROUND5.md)

Audit 4 gave 9/10. Its top 3, and what changed:

1. **Props over the HUD** (golf_r_44, golf_ace_1): snowmen, trees and idols stood under the
   clock, the SCORES board and the stroke bar. Props now go only inside the play area
   (`GolfView.StaticLayer._vis` maps `golf.play_rect()` back into hole space, and the scatter
   keeps one prop radius inside it). Proof: test-output/r5_frost_1.png, r5_kidney_1.png,
   r5_funnel_1.png at 1600x900 have no prop under any panel. The HUD panels are also more
   solid (0.78 to 0.94 alpha).
2. **One-scale corridors; "Straight Shot" was a Z**: generator v4 adds two footprints: a
   *kidney* (4 or 5 round pools in a hard-bent chain, test-output/r5_kidney_1.png "Meander")
   and a *funnel / trumpet* (wide at one end, narrow at the other, r5_funnel_1.png "The
   Shutters"). Par-2 straights can be shorter (420 px, was 560). The view no longer zooms a
   small hole up to fill the screen (`GolfConfig.ZOOM_CAP` 1.12 of the whole frame), so a
   compact hole looks compact and balls are one size on every hole. A plain hole (no defining
   piece) is named after its shape (`GolfGen.SHAPE_NAMES`), so a Z can't be "Straight Shot".
   golf_gen_test: 540 holes, 97% pass the static checks, 12 shapes. Kidney holes first got
   judged par 2 too often (21 of 30 "par 2, the course wants 3"); bending the chain hard
   each way fixed it (14 of 30 accepted on the first try, 0 of 24 seeds before).
3. **A tie settled with no reason**: ties on strokes are broken by more holes holed, then
   countback from the last hole (was: lowest player id). The podium says which, e.g.
   `[golf-tie] Level on 8 strokes: countback, hole 2 decides (BOGEY 2, TEE 3)` (golf_sim_test).
   Level on every hole: "X AND Y TIE" / "YOU TIE FOR 1ST!". The host log prints
   `[golf-host] tie on N strokes: ...`.

Also from ROUND5.md and the audit:

- **Nothing covers live play.** One callout stack, at most 2 (the newest replaces the oldest;
  the rival shout and the sub line joined it). It sits at the top or bottom edge of the play,
  whichever has no live ball and no cup under it (test-output/r5_ace_1.png: HOLE IN ONE! at
  the bottom edge, clear of all four balls and the cup). While anyone else still putts, a
  birdie or ace gets rings at the cup and a lighter flash, no confetti. YOU WIN! shows only on
  the podium.
- **Podium side notes not dimmed**: the feed ("Next match: normal bots", "New best round")
  draws above the podium's dark layer.
- **No cut text**: scorecard and podium at 1280x720 (test-output/r5_720_4.png, r5_720_5.png)
  and 1600x900 (r5_long_*.png).
- **No exit leaks**: a 3-match windowed `--verbose` run through tools/godot_quiet.sh, quit by
  `--quit-after`, logs no "ObjectDB instances leaked" and no "resources still in use"
  (before the round-5 changes and after them).

## Round 4: from "works" to "fun" (audit 3, ROUND4.md)

Commits 0b24f00 (set dressing) and the round 4 finish after it. Logs clean (no ERROR or SCRIPT
ERROR in any run below); `golf_sim_test`, `golf_gen_test` and `proto_test` (1235 checks) pass.

**Themes look like their names** (`scripts/golf/golf_decor.gd`, looks only: no physics, hole data
or hash change; props are scattered from the hole id, so every machine shows the same ones).
Each theme dresses the backdrop, the deck, the rails, the blocks and the felt:

| Theme | Round the green | Deck, rails, blocks |
|---|---|---|
| Sunset Pier | pilings under the deck, rope floats, rowboats, gulls | planks, lamps on the corners, crates |
| Neon Arcade | arcade cabinets, neon signs and stars, a moving floor grid | glowing tile grid, glowing rails, neon-edged blocks |
| Dune Gardens | saguaros, barrel cacti, palms, pots, rocks, wind ripples | terracotta tiles, pots on the corners, adobe blocks |
| Frost Hollow | snowy pines, snowmen, drifts, ice, falling snow | snowbank deck, snow lumps on the rails, lanterns, ice blocks |
| Jungle Ruins | broken pillars on plinths, fallen columns, stone idols, ferns, lily pads, rubble, drifting leaves | mossy flagstones, stone rail joints, vines over the rails, torches, carved stone blocks, leaves on the felt |

The ruins pool is lighter (#102a20 -> #17402f). The first pier buoys were red discs that read as a
red ball, so they became long rope floats. Shots: `test-output/r4_{pier,neon,dunes,frost,ruins}_1.png`
(seeds 5, 1, 3, 2, 7), `r4b_*` (ruins course), `r4_stairs_1.png`, `r4_ace_*.png` (neon bowl).

**Audit 3 findings**
- Footprints all L, Z or straight at one scale: GolfGen VERSION 3 adds a **staircase** (two or three
  steps of short legs) and a **round bowl** (a stretched 24-sided green), narrow **alleys** (30% of
  straights, 100-120 wide) and a wider dogleg range (120-230). The 540-layout test sees all 10 shapes;
  98% pass the static checks (97% before). LAN: client `geo_ok 3 geo_bad 0` on v3 holes.
- Blue "Fairway" text on the navy strip: feed lines are light text on a solid strip with the
  player's colour as a bar at the left (shot: `r4_end_2.png`, `r4w_1.png`).
- Generated name in the board and callouts: `golf.label_of()` says YOU for this machine's player in
  the board, feed, shouts, scorecard and podium; couch seats keep real names (`r4b_1.png`).
- YOU text lost at the wall: the marker now skips any side where the tag would leave the play area
  (the scoreboard column is outside it), with two more diagonal sides to choose from.
- "--:--" on the clock in the intro: it shows the hole's time, greyed, until PUTT! (`r4b_1.png`: 1:10).
- An ace got the same small pill as a bogey: the callout's size goes with the score (ace 1.6x,
  eagle 1.35x, birdie 1.15x, bogey 0.8x), a birdie or better adds rings, 45-90 confetti, a flash and
  a shake, and a rival's birdie or better is shouted too (`r4_ace_1.png`). `tests/golf_moment_shot.tscn`
  fires a moment on cue for screenshots.

**The win moment.** The scorecard names who took the hole ("HOLE 3 TO YOU · 4" in gold, or "SHARED
BY 2"). The podium says **YOU WIN!** in gold with confetti, a cheer and a flash, plus the margin ("won
by 1 stroke"); if you lost it says your place and the gap ("YOU: 2ND · 1 stroke behind",
`r4_end_3.png`; win: `r4w_3.png`).

**Callouts you can read.** PUTT!, every big callout, the shout and the sub line sit on solid dark
plates edged in their colour (0.92 opaque), text outlines are near-opaque, the intro card is 0.94.
Checked on the brightest theme (dunes, LIPPED OUT! in `r4s_5.png`) and the darkest (neon, `r4_ace_1.png`).

**First 30 s against easy bots.** New `[golf-moment]` line: the first thing that happens to your ball
on hole 1 (knock, near miss, splash, bumper, pipe, jump, sink), timed from PUTT!. Quick play, 3 easy
bots, casual human model, headless:

| | launches | first moment after PUTT! | within 10 s |
|---|---|---|---|
| before | 6 | 4.0, 4.4, 6.2, 8.6, 9.3, 13.0 s (median 7.4) | 5/6 |
| after | 8 | 0.8, 1.4, 1.8, 2.4, 3.3, 3.5, 4.2, 18.1 s (median 2.9) | 7/8 |

The change: every bot tees off 0.4-1.3 s after PUTT! (`GolfBot.TEE_DELAY`); easy bots waited up to
3 s. Aim and power noise are unchanged, so easy bots are no stronger. The 18 s case was a two-pad pipe
hole where the player's ball went down the pipe alone. Add ~3.4 s from the game scene to PUTT!
(1 s warm-up, 2.4 s intro).

**Variety on first look.** New `[golf-first]` line per launch: 14 quick-play launches gave 14
different seeds over all five themes (neon 4, pier 4, ruins 3, dunes 2, frost 1; e.g. `seed
404763757, neon, hole 1 "Kickback"`; `seed 1070530715, ruins, hole 1 "Kickback"`).

**Needs human hands.** Whether the dressing is too busy next to the balls in a real group (tunable:
the scatter density, `0.62` in `GolfDecor.scatter`); whether all-at-once tee-offs feel chaotic
(`GolfBot.TEE_DELAY`); the loudness of the ace/podium cheer.

## Round 3 (2026-12-21): newcomer defaults, the first seconds, robustness

### SkillLadder in quick play

- QUICK GAME sets `GolfConfig.quick_play`. A hosted quick game then takes its bots' level from
  `SkillLadder.quick_skill("golf")` (`GolfConfig.bot_skill()`); custom games keep the picked level.
  The level shows under the QUICK GAME button ("vs EASY BOTS · they step up when you win").
- `SkillLadder.report("golf", won)` is called once per match from the podium. It only fires for a
  quick game this machine hosts, with no other person in it, no couch guests and no party. A tie
  for first counts as a win.
- **EASY bots were too strong for a newcomer.** In 4 live quick games the good human model never
  beat three easy bots. So I measured each bot level against the human models over 45 generated
  holes (`tests/golf_ladder_probe.tscn`):

| strokes vs par per hole | before | after |
|---|---|---|
| easy bot | +0.45 | **+0.79** |
| normal bot | -0.12 | -0.12 |
| hard bot | -0.47 | -0.47 |
| casual human model | +0.52 | |
| good human model | -0.10 | |

| wins a 3-hole quick game against 3 bots | easy before | easy after | normal |
|---|---|---|---|
| casual player | 32% | **49%** | 12% |
| good player | 66% | **80%** | 38% |

  Easy noise went from 0.06 rad / 11% power to 0.085 rad / 16%. A casual player now hovers on
  easy and a good one on normal. This is the one tuning knob for later: `GolfBot.ANGLE_NOISE` and
  `GolfBot.POWER_NOISE` (index 0 is easy).
- **Live check:** a good human model played quick games through real key presses. Match 1 was
  lost (`[golf-ladder] match 1 lost: easy -> easy`), match 2 won (`match 2 won: easy -> normal`).
  Custom and LAN runs printed no ladder line.

### The first seconds

`tests/golf_first_fun.tscn` plays it like a person, with real mouse events:
1. On the start screen it scrolls to the Puttline card with the wheel (3-14 notches at
   1280×720) and clicks it.
2. It looks at the menu for `--fun-read` seconds and clicks QUICK GAME.
3. The casual human model putts with keys.

The timings below are from the card click.

| | before | after |
|---|---|---|
| menu shown | 0.1 s | 0.1 s |
| QUICK GAME clicked (1.0 s to find it) | 1.1 s | 1.1 s |
| game scene | 1.5 s | 1.5 s |
| hole 1 playable | 7.6-8.5 s | **4.8 s** |
| first putt rolls (casual player, keys) | 12.1-13.7 s | **7.9 s** |
| same with 2.5 s to find QUICK GAME | | 10.1-10.8 s (hole 1 at 6.1 s) |

The cuts:
- While the menu is open, the first hole of the next generated course is judged in the
  background (`GolfConfig.warm_up_course`, `GolfPlan.just_first`), and the host takes that course
  over. Judging takes a median of 1.2 s, so the hole is usually ready before the click. It used
  to be judged after the click, behind the practice green.
- Solo warm-up dropped from 3.0 s to 1.0 s (`GolfServer.WARMUP_SOLO`); it is only a glimpse of the
  green now. The intro card dropped from 3.2 s to 2.4 s (`INTRO_TIME`).
- What remains after "hole 1 playable" is the player looking, aiming and charging (about 3-4 s for
  a casual player). Nothing stands in the way.
- For the start-screen session: Puttline's card sits below the fold at 1280×720.

### Round-2 leftovers

- **The 2-client party with a late joiner** (sumo, golf from its own menu, golf, golf) passed.
  Everyone was in after 0.4 / 1.3 / 0.1 / 0.1 s, the late joiner followed into golf, and client 0
  went through 9 scenes and client 1 through 5, all as expected.
- **Couch gamepads without hardware:** GolfHands now drives a pad seat with
  `InputEventJoypadMotion` / `InputEventJoypadButton` events through `Input.parse_input_event`.
  Run: `--couch=keys_a,pad:0,pad:1` with casual hands. Both pad guests putted: 14 putts each,
  aim error 0.010 / 0.013 rad, power error 0.022 / 0.035. P1 kept working beside them, so the
  round-2 fix (a guest's pad no longer takes P1's mouse) holds. Real thumbs on real pads are
  still for humans.
- **Fixed from screenshots:**
  - the intro card cut long hints off (it wraps to two lines now and the card grows);
  - the warm-up line ran past its panel and lost "tee off in N" (the panel now fits the line);
  - on the tee, each "P1 / P2" marker sat on the next ball (on the tee they now stand behind each
    ball).
- **Clients' podium** says "the party host picks" in a party.
- **The client podium while the host lays out the next course** still reads "Rematch in 0" for a
  moment; the host's own podium says "Laying out the next course". Left as is: it would need a
  G_FLOW change, so it isn't worth a protocol change.

### Robustness

- **Solo, 10 minutes** (headless, quick games, a good human model and 3 bots): 7 matches, 21
  holes, 270 putts, 82 knocks, `geo_ok 21 geo_bad 0`. No ERROR, SCRIPT ERROR or leak line.
- **LAN, 3 people:**
  - Setup: a host with a casual human model, client A with casual hands (leaves at 100 s), and
    client B with good hands (joins 60 s in).
  - B took over a bot's ball and card. A's ball went to a bot that kept A's name and card.
  - The 9-hole match finished and the rematch started.
  - `geo_bad 0` on every process, no errors, `dropped 0`.
  - No `[golf-ladder]` line, because other people were in the game.
- **Party:** `party_test` with sumo + golf + 2 clients + a late joiner passed (see above).
- **Party podium:** the host sees a **BACK TO THE PARTY** button under the podium, which calls
  the game's leave hook (`Party.leave_game()`). The pause menu's leave button now reads BACK TO THE
  PARTY (host) or LEAVE THE PARTY (member). Screenshot: `test-output/partypod_4.png`. If the
  session ends under a client, golf now sends it to the party view instead of the golf menu.
- **"1 resources still in use at exit":** every process, every game (sumo too). It isn't Puttline's.

### Second first-time-player audit (docs/playtest/audit2/puttline.md, main a1086cb)

- **"YOU ▼" pointed at a rival's ball on a crowded tee:** fixed. The marker goes over the ball
  when that is clear of other balls, else to the clearest side (`LiveLayer._clear_side`). Checked
  with 6 balls in two tee rows (`test-output/dunes_1.png`).
- **The HURRY banner showed through the scorecard:** fixed. The callouts (HURRY, PAR!, shouts)
  are no longer drawn during the scorecard or podium. The pill itself reads on the felt
  (`test-output/couch2_1.png`).
- **Gold callouts on the sand-coloured Dune theme:** fixed. The side feed lines and the top shout
  now sit on dark strips (`test-output/dunes_2.png`).
- **"Bumper Cars" with one bumper:** fixed. Holes with only 1-2 bumpers take singular names (Boing,
  Kickback, The Bumper, Ricochet). Names come from the host, so geometry and hashes are unchanged
  (the LAN check matched every hole after the change).
- **Jungle Ruins barely showed:** jade felt, sandstone rails and a dark pool now
  (`test-output/ruins_1.png`). These are colours only, so the generator is still v2.
- "Sandbar" for a single bunker: left as is.

### Still needs real hands

- Whether 49% wins against easy feels right to a real newcomer. Tune with `GolfBot.ANGLE_NOISE[0]`
  and `POWER_NOISE[0]`, then re-measure with `tests/golf_ladder_probe.tscn`.
- Real gamepads on the couch: the events path is now tested; thumbs and feel are not.
- Fun over many rematches.

## Round 2 (2026-12-20/21): a fresh course every match

Goal (from the user, via ROUND2.md): the ball games always generate new levels that a human can
play and that are fun. For Puttline that means:
- a seeded hole generator, on by default;
- par set from measured play;
- no ace-fests and no stuck holes;
- a par 2-4 spread with a few aces per match at most;
- the hand-made course kept as a classic pick;
- the seed and version sent by the host, with a LAN hash proof.

Round 1 left two open items: too many aces on 3 holes, and the Lighthouse far too hard.

### What was built

- **`GolfGen`** (`scripts/golf/golf_gen.gd`, VERSION 2) lays a hole out from (course seed, hole
  index, attempt, theme, wanted par).
  - It picks one of 8 route shapes: straight, dogleg, zigzag, hairpin with an optional pipe
    shortcut, split lane with an island, open octagon, diagonal, or two pads joined by pipes.
  - Each route is mirrored at random, so holes come in all four turns.
  - It places set pieces in free stretches of each leg: pinwheel, tide gates, slalom, bumpers,
    island, bunker, pond, lagoon + kicker + plank, hump, ramp, sidehill.
  - The extras: corner bunkers, water behind the cup, and cup guards on straight holes, so a
    straight hole is never a tap-in.
  - Each bend's square is kept clear of set pieces (v2), so two legs' slopes never pile up in one
    corner. In v1 a ramp and a sidehill overlapped in a bend and read as a muddle.
  - Five themes, each with its own palette and its own mix of pieces and shapes: Sunset Pier,
    Neon Arcade, Dune Gardens, Frost Hollow, Jungle Ruins.
  - Holes are named after their main piece ("Drawbridge" has gates, "Wormhole" a pipe), and the
    intro card's hint comes from the pieces.
- **`GolfJudge`** checks every layout:
  - Static checks:
    - the hole fits the frame;
    - all 8 tee spots are clear;
    - the cup is on open felt;
    - the tee is at least 260 from the cup;
    - pinwheels keep off the tee and the cup;
    - a dry route reaches the cup from every tee spot (water counts as a wall).
  - Test play: CASUAL and GOOD human models (GolfBot with a person's aim and power error), 4
    solo runs each.
  - The ace probe: the good player's best tee line, putted 24 times with casual and 24 times
    with good hands.
  - It rejects:
    - holes where casual players get stuck or picked up (any pickup above 13%);
    - casual players over par by more than 2.4;
    - an ace chance above 12% (casual) or 30% (good);
    - tap-ins (a good mean under 1.6);
    - holes too long (a good mean over 4.6);
    - holes whose measured par misses the plan. Par must match the plan for the first 6
      attempts, may be off by 1 up to attempt 14, and is open after that.
  - Par = the good mean, rounded and clamped to 2-4; limit = par + 3; clock = 35 s + 10 s × par
    (+5 s with moving pieces).
  - After 24 tries it falls back to the hand-made hole of that par.
- **`GolfPlan`**: the host judges the holes one by one on a WorkerThreadPool task.
  - Everyone warms up on a Practice Green meanwhile.
  - The warm-up waits for hole 1, and each scorecard waits for the next hole (it is always ready
    long before).
  - The next match's course is laid out during the podium.
  - G_SETUP carries the plan: seed, version, theme, wanted pars, and per hole the attempt, par,
    limit, clock, name and a geometry hash. The G_SETUP layout changed inside its Dictionary;
    there is no schema or PROTOCOL change.
  - Clients lay each hole out themselves and compare hashes. A client with a different generator
    version leaves with a message.
- **Classic**: Sunset Pier (9 hand-made holes) under CUSTOM GAME > Course. The setting moved to
  a new key, so round-1 saves (which stored `pier`) don't pin players to it.
- **Couch game** (`GolfSeat`, menu page COUCH GAME, `--couch=`): 2-4 golfers at one screen on the
  one table, with no split screen.
  - P1 has the mouse and W A S D; the others take the arrows (↑ putts), I J K L (I putts) or a
    pad each.
  - Each guest's power arc shows on their own ball, and the help bar lists everyone's keys.
- **Human-input driver** (`GolfHands`, `--golf-human=casual|good`, `--golf-hands=keys|mouse`).
  - It sees like a person (the judge's model picks a line with a person's misjudgement), waits a
    0.35-1.1 s reaction beat, then holds A/D (Shift near the line) or moves the mouse.
  - It holds Space or the mouse button and lets go when the meter looks right, give or take a
    reaction's jitter.
  - Everything goes through `Input.parse_input_event`, so it exercises the real input path. It
    drives couch guests on their own keys too.
- **Audit fixes** (docs/playtest/audit/puttline.md):
  - the tee markers are flat pegs, not yellow dots;
  - posts have a dark ring and a cross-head bolt, not a ball-like shine;
  - the HURRY line sits on a dark pill in bold;
  - the scoreboard columns read PUTTS and VS PAR;
  - "No bots (just you)" is now "No bots". Real solo players default to 3 bots; only
    automated runs start with 0.
- **Card picture** (`scripts/golf/golf_preview.gd`): a Z-shaped hole on the pier, four balls
  putting at once, a pinwheel, one ball dropping in each lap.

### Evidence

**200 seeds, judged headless** (seeds 1000-1199, one hole each, v2 bands; machine moderately
loaded):

| | |
|---|---|
| fallbacks to a classic hole | 0 |
| pars 2 / 3 / 4 | 45 / 121 / 34 (wanted 44 / 112 / 44: 12 want-4 holes measured 3, 2 want-3 holes 4, 1 want-3 hole 2) |
| tries per hole | mean 3.1, median 2, p90 7, max 10 |
| judge time per hole | median 1.2 s, p90 3.8 s, max 7.0 s (background thread) |
| layout + static checks | 7.7 ms per hole (540 layouts in golf_gen_test) |
| tee-ace chance | casual mean 0.4%, max 8%; good mean 0.5%, max 21%; 16 of 200 holes above zero |
| expected tee aces per 9 holes, 4 casual + 4 good players | about 0.3 |
| casual pickups | 0; casual over par: mean +0.37, worst +2.0 |
| shapes | zigzag 46, dogleg 40, hairpin 27, diagonal 26, split 21, straight 19, open 12, pipes 9 |
| features | bunker 107, bumpers 46, gates 45, hump 40, ramp 38, water behind 29, pipe 29, slalom 26, sidehill 25, split 21, pond 20, pinwheel 15, island 9, lagoon 8 |

An earlier v1 run of the same 200 seeds (looser ace bands 22% / 45%) gave pars 50 / 116 / 34,
also with 0 fallbacks and 0 pickups.

**LAN proof**:
- A 9-hole generated course (seed 9001) with a host, a bot client, and a client joining 30 s late
  driven by the `good` human model.
- Both clients: `[golf-geo] ... matches the host` on all 9 holes, `geo_ok 9 geo_bad 0`.
- The late joiner took over a bot's ball and card. The human model putted 23 times (aim error
  0.008 rad, power error 0.014) for 3, 3, 2, 2, 3, 2, 3, 5 on the 8 holes it finished.

**Couch**: a 3-player couch game (WASD, arrows, IJKL), each driven by a casual human model
through its own keys, plus a bot.
- It played 2 matches.
- Before the fix, the guests' power error was 0.13 against P1's 0.03. The cause was a race in the
  test driver: it read the guest's meter a frame before the guest saw the press. Fixed in
  GolfHands, and the meter now resets on release.

**Party** (tests/party_test.gd):
- sumo, golf from its own menu, golf again, with 1 client: passed. Everyone was in after 0.4 /
  1.4 / 0.1 s, and the client went through 7 scenes, all correct.
- golf only, 2 clients, host leaves mid-game: passed.
- One run under heavy load (sumo + golf × 3, 2 clients + a late joiner) lost a client. It could
  not be re-run within the 2-process cap; the same paths pass with 1 client.

**Screenshots looked at**:
- about 20 generated holes, v1 and v2, across all 5 themes;
- every menu page (home, custom, couch, join, how to play);
- the couch help bar, the hole intro, the scorecard, the start-screen card.
Files: `test-output/gen_s*`, `v2_s*`, `menu_*`, `couch_*`, `fix_tee_*`, `golf_card.png`.

**Tests**: `golf_gen_test` (determinism, client rebuild hash, wire and var_to_bytes round-trip,
par mix, themes, 540 layouts, a judged quick course), `golf_sim_test` and `proto_test` all pass.

### Bug hunt (a subagent, read-only, 5 runs + code reading), and what was fixed

- **Fixed: a guest's gamepad took over P1's mouse on the couch.** `Pad.using_pad` is global, so
  a guest's stick froze P1's mouse aim, hid the cursor and switched the hints. P1 now counts as
  "on a pad" only off the couch (`golf.p1_pad()`).
- **Fixed: a shared table could be half-built across threads.** GolfPhysics' speed table was
  filled lazily from the judge's worker thread and from main-thread bots. It is now built in
  `_static_init`.
- **Fixed:** the LAN browser now shows the new course's name after a rematch.
- **Fixed:** a paused player's charging line no longer stays up on others' screens.
- **Fixed:** the podium says "Laying out the next course ..." rather than "Rematch in 0".
- **Fixed:** the menu's best-round line follows the course and match settings.
- **Fixed:** leaving while a hole is being judged no longer blocks for up to a second; the judge
  checks the stop flag between test runs.
- **Checked fine:**
  - the worker touches no Nodes or autoloads;
  - `taken` names never change geometry (the name is drawn after all of it, and clients take the
    host's name);
  - no global randomness in layout, build or hash;
  - the practice-green-to-hole-1 switch on clients;
  - guests across rematches;
  - classic mode end to end;
  - record keys.

### Round-1 items

- Ace-fests: fixed for generated courses. The judge rejects any hole with a tee ace chance above
  12% (casual) or 30% (good). Expected tee aces are about 0.3 per 9-hole match of 8 players;
  aces from knocks and rebounds come on top.
- The Lighthouse: the classic course is unchanged and optional. Generated par 4s must not leave
  casual players more than 2.4 over par, and none may be picked up.

### Still needs real hands

- Whether the generated holes are *fun* round after round: variety reads well in screenshots,
  but nothing beats friends on a couch.
- Couch with real gamepads (none were connected here). The pad path in GolfSeat mirrors P1's
  pad code but is untested.
- A long session of many rematches, to see if the names or shapes start to feel same-y.
