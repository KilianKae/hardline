# Puttline playtest log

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
