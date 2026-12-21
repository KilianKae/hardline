# Hardline playtest log

Review and playtest of the arena shooter (branch `claude/review-hardline-34a07d`, from main at
93a76a1). Everything here was played by bots: headless matches for numbers, windowed runs with
`--screenshot` for the look, a LAN host with a lagged windowed client, and the QA suites.
Logs and PNGs are in `test-output/` (not committed).

## Round 1: survey

**Tried**
- Quick QA: `python3 tests/qa_run.py proto leave fuzz cycle` → all passed.
- Seven 330 s headless bot matches (8 players, normal bots): FFA on Foundry, Reactor, Blackout
  and Chasm, TDM on Freight Yard, KOTH on Chasm, Gun Game on Reactor. `[balance]` lines added up
  with `tools/balance_report.py`.
- Windowed: Foundry FFA (shots at 5/14/24/40 s), Chasm KOTH overview without fog, the UX tour on
  Blackout KOTH at 1920x1080 (every screen: countdown, play, scoreboard, pause, how to play,
  final minute, death, respawn, results, vote, next countdown).
- LAN: headless host (TDM, Reactor, 5 bots, 1 min) and a windowed client at
  `--net-sim=120,20,2`: same `[mode-end]` line on both, `rejected=0`, client fps_min 65 on a
  machine with ~28 other Godot processes running.
- `qa_run.py modes net` (every mode on every map, and 3 lagged clients per mode).

**Numbers** (one match each, normal bots, so ±noise)

| | FFA (3) | Gun Game | KOTH Chasm | TDM Yard |
|---|---|---|---|---|
| length | 4:50, all by score | 3:04, final weapon | 5:06, by score | 4:25, by score 50-44 |
| kills/min/player | 3.54 | 3.74 | 4.45 | 2.52 |
| life | 13.7 s | 13.5 s | 11.3 s | 19.5 s |
| spawn deaths | 0.2 % | 0 % | 0 % | 0 % |
| top weapon share | SMG 26 % | SMG 20 % | **pistol 37 %** | sniper 26 % |
| unarmed deaths | 10 % | 5 % | **26 %** | 4 % |

Pace, spawns, weapon spread and TDM closeness all match the targets in
`docs/research/balance_notes.md`. King of the Hill is the outlier: bots fight on the hill with
the pistol.

**Found**
1. **A tie at the top when time runs out crowned an arbitrary player.** `GameMode._winner()`
   breaks a score tie by frags and then by dictionary order, so a 28-28 King of the Hill (one is
   in the balance notes) or a level Deathmatch "won" for whoever joined first. The research brief
   asks for sudden death on a tie.
2. **Off-screen gunfire chevrons drew over the HUD panels** (bottom-right ammo, bottom-left
   health, the mode column, the kill feed): 2 of 4 Foundry shots had one on a panel.
3. KOTH bots looked stuck with the pistol (37 % of kills, 26 % unarmed deaths in one match):
   `BotBrain._roam` drops a gun errand that is farther than the hill. See round 2: not the cause.
4. Load artefacts, not bugs: under ~28 parallel Godot processes the QA modes/net runs failed on
   a few `shot expired` and `sniper fired without a charge` rejections from hosts that logged
   `fps_min=1` (a whole sniper charge or a bullet's flight fits in one stalled frame). Rerun on
   an idle machine: see round 2.
5. Minor, left alone: a bot shot a barrel next to itself once ("YOU BLEW YOURSELF UP", 0 in
   the seven balance matches); TDM had 2 suicides in 89 deaths; power-up kinds rolled Haste 14,
   Overshield 5, Double Damage 2 over six matches (uniform `randi() % 3`, seeded: just variance).

**Changed**
- **Sudden-death overtime** (`scripts/game/modes/mode.gd`, `tdm.gd`, `match_server.gd`,
  `mode_view.gd`, `scripts/ui/mode_hud.gd`, `hud.gd`). When the clock runs out with the top
  score shared (two players above zero, or the two teams), the match plays on for 30 s: an
  OVERTIME callout with the `final_minute` stinger, the goal line in gold ("OVERTIME · Next frag
  wins" / "Next hill point wins" / "Next tier up wins" / "Next team frag wins"), and the first
  score that breaks the tie ends it (end reason `overtime`). Still tied after 30 s: frags, then
  fewer deaths (TDM: a draw). The flag rides in the MODE state dictionary (`overtime`), so no
  wire change and PROTOCOL stays. New `tests/overtime_test.gd` (+ `_check`) and a `qa_run.py
  overtime` suite: 15/15 checks in each of FFA, TDM, Gun Game and KOTH. Seen on a joined
  windowed client: clock back to 0:30 and the gold line.
- **Chevrons keep off the HUD** (`scripts/ui/gunfire_indicator.gd`, `hud.gd`, `mode_hud.gd`,
  `hud_powerups.gd`): the ray from the player to the shooter now stops where it first meets a
  padded HUD panel, so the chevron sits beside the panel in the same direction. Checked in FFA
  (1280x720) and TDM with team bars (1600x900).

## Round 2: re-checks

**QA on current code.** `qa_run.py modes --only=koth`: all five maps ok, `rejected=0`, two cycles
each (so the overtime change runs in every KOTH map change too). `qa_run.py overtime`: 4/4.
The Gun Game `net` rerun could not finish: the machine went to load ~150 (about 90 Godot
processes from the sibling sessions) and every peer timed out at 240 s. Needs a rerun on a quiet
machine (see "Still to check").

**KOTH and the pistol: A/B.** Same load, side by side, 3 hosts each (Chasm, Foundry, Reactor
start, two matches each, so 6 matches per side): the committed brain against one that also takes
a gun up to 450 px (hard 550) farther than the hill.

| | before | with the detour |
|---|---|---|
| pistol share of kills | 29 % | 25 % |
| pistol held | 50 % | 49 % |
| unarmed deaths | 17 % | 16 % |
| hill held / empty | 48 % / 28 % | 47 % / 30 % |

Within noise, so the change was dropped. The pistol stays out because guns are scarce, not
because bots ignore them: with 2 s respawns and ~10 s lives the gun pads are taken about 65 % of
the time. Over 6 matches the pistol share (29 %) is inside the 35 % target; the 37 % in round 1
was one match.

**Gun Game HUD** (the balance notes' open question): at 1280x720 the 19 stars fit in the
top-left panel (about 440 px wide, "TIER 16 / 19 · SNIPER"). A hard self-bot among easy bots
went 16-3: easy bots are beatable.

**Death card: how close was it?** The card named the killer and the gun but not the fight's
outcome. It now adds the killer's health and armor at the kill ("95 HP left + 39 armor"), and
"SO CLOSE · 24 HP left" in red at 25 or less (`scripts/ui/hud.gd`, hidden for suicides and for
killers out of sight; the numbers are the same ones the bars over players' heads show). Checked
in a burst of 30 windowed shots on Blackout: four death cards, one of them SO CLOSE.

**A weak player against the default bots.** Quick Play hosts 5 bots at the profile's bot skill,
normal by default. Stand-in for a newcomer: the `--bot` player at easy skill
(`--self-skill=0`) among 5 normal bots, FFA, 4-minute matches, 6 matches on Foundry, Reactor,
Blackout and Chasm: last place every time, 35 kills and 114 deaths in all (K/D 0.31) against the
bots' 17 kills a match each.

Tried: host bots go easy on a *person* (never a bot) who died twice in a row without a kill
(reaction ×1.35, aim error ×1.5, until that player scores). Same 6-match setup, run side by
side with the unchanged brain: 33 / 105. A stronger version (×1.6, ×2.0): 29 / 104. Deaths
fell by under 10 % and kills not at all: the weak player loses fights with two or three
attackers and deals too little damage for slower bot aim to matter. Dropped.

Recommendation (main menu / settings, not this branch): a new profile's first Quick Play at
**easy** bots, or a one-line skill choice on the first PLAY. An easy bot is a pessimistic
stand-in for a person with a mouse, so this wants a human hand-test first.

**Host rejections are stalls, not cheats or bugs.** Across the 27 host logs of rounds 1-2,
every one with `rejected > 0` (10 hosts, 1-14 each, all `shot expired`) has `fps_min` 1-3;
all 17 hosts whose worst frame stayed at 6 fps or more have `rejected=0`. A frame stall longer
than a bullet's life (a physics catch-up is capped at 8 steps a frame) makes the shooter's
report arrive after the host's wall-clock expiry. On a normal machine that only happens on a
hitch of half a second or more, and it costs one hit. Left as is. Spawns: 6 of ~14,700 spawn
picks had no candidate out of enemy sight.

## Round 3

Main merged (PROTOCOL 16). On a quiet machine the parent's rerun of `modes` passed 18/18, so the
4 round-2 failures were load.

**High-ping rejections (net sim250): a tolerance edge that cost honest shots.** Both rejections
(tdm-sim250 "shot: origin too far from player", gun-sim250 "throw: no grenade, origin or
speed") came from hosts at a steady 144 fps. The host checked a shot's or throw's origin against
a fixed 120 px around the shooter's last state. At 250 ms with ±60 ms jitter a reliable shot can
overtake the unreliable states of a dash, and a dash alone covers 147 px in 0.14 s. The slack is
now 120 px plus the movement budget the state check allows anyway (`MatchServer.origin_slack`),
so a cheat gains nothing a forged state couldn't already give. Rejections now print the
distance, the slack and the state's age. A 2-process check (one client at 250 ms, ±120 ms,
15 % loss, gun and tdm on Blackout, 2 min each) had 0 rejections, but so did the old code: the
event is rare (1 in 3 clients x 3 min), so the 4-client `net` suite is the real check.

**SkillLadder for QUICK PLAY.** PLAY hosts against `SkillLadder.quick_skill("shooter")` (easy for
a new profile), and the chip says "5 easy bots". At the end of each match the host reports the
local player's result, but only for a quick bot match: not with another person in it (joined at
any time), and not in a party. The next match of the session already uses the new level (bots are
rebuilt at the map change). Custom games keep the picked skill: `bot_skill` joined
`Settings.SETUP_KEYS` and `Settings.save` keeps the saved value. A headless quick play
(`--quick-play --bot --self-skill=2`) logged `easy`, won, then `[ladder] shooter: won, bots 0 -> 1`.

**First 30 seconds.** Card click → Hardline menu (scene change, ~0.5 s) → PLAY (the player's own
1-2 s) → host (~0.1 s; PLAY waits for the LAN listen only if pressed within 1.2 s of the menu
opening) → 3 s countdown (the player can walk and grab a gun, but not shoot) → first contact on
average 5.6 s into a life (arena, 6 players, `contact` in `[baljson]`). That is about 10-11 s
to the first firefight, inside the 15 s goal, so nothing was cut. Headless, the process starts
and the countdown begins 2.9 s later.

**Round-2 leftovers.** Chevrons checked at 1280x720 and 1680x1050 (16:10): they stop clear of the
vitals and weapons panels. The hand-tuning knobs, one constant each:
- overtime length: `GameMode.OVERTIME` (30 s);
- the death card's "SO CLOSE" threshold: `DEATH_CLOSE` in `hud.gd` (25 HP + armor);
- chevron gap to the panels: `PANEL_GAP` in `gunfire_indicator.gd` (22 px);
- Gun Game star size and gap: `STAR_SIZE` and `STAR_GAP` in `mode_hud.gd` (20 px, 2 px);
- newcomer pace: `SkillLadder.STEP_DOWN_AFTER` (shared, 2 losses).

**Party.** The pause menu's leave button reads "BACK TO THE PARTY" for a party host and "LEAVE THE
PARTY" for a member, and the results screen shows `ESC · BACK TO THE PARTY` (START on a pad)
under the vote timer. `tests/party_test.gd --party-games=shooter --party-clients=1` passed.

**Robustness.**
- 10 minutes solo, 8 players, 3-minute matches: 3 matches (one decided in overtime), 0 rejected,
  no ERROR, SCRIPT ERROR or leak lines.
- LAN host plus a client that leaves at 55 s, then a late joiner (80 ms sim, never more than 2
  processes): a bot filled the free seat and left again for the late joiner. The late joiner's
  `[mode-end]` matched the host's. 0 rejected, no errors.

## Round 3b: teleport hops

The parent's quiet-machine `net --jobs=4` ran 7/8 ok. gun-sim150 refused one shot: `origin 2105
from the player (slack 539, state 0.02s old)`. That was not ping: the match was on Reactor, whose
teleporter pairs are 2112 px apart. A shot fired just after a hop reached the host before the
hop's state, so the host still had the player on the near pad.
- Old-life shots were never the cause: the host drops a shot whose life isn't the current one
  before any check.
- The host's movement check already charges a hop only the walking at both ends
  (`Traversal.host_check`). The origin check now does the same (`MatchServer.origin_anchor`):
  an origin beside the far pad of a teleporter next to the player's last position counts, and
  the wall check runs from that far pad. Throws use the same anchor.
- Far-origin cheats stay refused: an origin out of reach both directly and through a pad is
  refused. `arsenal_test --map=reactor` covers both: the hop shot is accepted (21/21), and a shot
  from the far pad's side with no pad in reach is refused. Arena stays 19/19.

`net --jobs=1`, run twice after the fix: no origin rejection in either pass.
- Pass 1: 7/8 ok. ffa-sim150 failed during a 1 fps host stall (load 15, from other sessions):
  shots expired after 2-4 s, plus sniper-charge rejections.
- Pass 2: 7/8 ok. koth-sim250 refused one `sniper fired without a charge` at a steady 141 fps.
  That was a real edge: the host timed the charge by when the charged states *arrived*. At
  250 ms with ±60 ms jitter the first ones come late or out of order (and get dropped), and the
  reliable shot overtakes the last ones, so a full 0.35 s charge could look shorter than the
  0.14 s the check wants. Fixed in round 3c.

## Round 3c: sniper charge at high ping

The host now times the charge in the client's time: the span of the charged STATEs' sequence
numbers (sent 30 a second). An out-of-order charged state can move the start back up to 4
states (`CHARGE_LATE_STATES`), and up to 0.12 s since the last charged state counts as still
in flight (`CHARGE_TAIL`). The cheat margin stays what it was: one charged state followed by an
instant shot is refused. An honest 0.35 s charge now fails only if more than 5 of its ~10
charging states never arrive. `arsenal_test` adds both cases: a jittery charge (0.03 s by
arrival) is accepted, a single charged state is refused. Arena 21/21, Reactor 23/23.

`net --jobs=1` on 4457e4e, three passes (load 4-19 from other sessions):
- Pass 1: 8/8 ok, rejected=0 everywhere.
- Pass 2: the first 6 runs were ok with rejected=0. Then the Mac slept (lid; `pmset` shows the
  wake at 16:43) during koth-sim150 and koth-sim250: all four processes froze together, and the
  240 s watchdog only woke after 542 s. Those two runs never ran, so this pass counts neither way.
- Pass 3: 8/8 ok, rejected=0 everywhere.
- Pass 4: 8/8 ok, rejected=0 everywhere. Passes 3 and 4 make two clean in a row.
`proto`, `fuzz` and `leave` passed on the same commit.

## Round 5: audit-4 polish

Merged main at e3c6c2b (PROTOCOL 17). Screenshots are in `test-output/r5/` (not committed).

- **Frag limit overshoot (fixed).** The winning kill could shut down a bounty and score its bonus
  frag too: "first to 6" ended on 7. The bonus now counts only while it can't pass the limit
  (`GameMode.bonus_room`, Deathmatch and Team Deathmatch), and that shutdown reads SHUTDOWN
  without "+1". New overtime_check case 4: before the fix `4 ends on the limit (16 of 15)`
  failed; after it all four modes pass (ffa 17/17, tdm 17/17, gun 15/15, koth 15/15).
- **YOU (fixed).** Your soldier's tag reads YOU in gold, and so do your kill feed rows; the
  goal line says "you lead with 2"; "DUNE SHUT DOWN YOU". (`loss1600_1`, `loss1600_2`,
  `callout_7`.)
- **How close on a loss (new).** The results subtitle ends with "you 4th · 4 frags short of
  Ziggy" (guns or hill points by mode, "your team lost by N frags" in TDM). It fits at 1280x720
  (`loss720_4`). Five matches in the long run logged: 5th/3 short, 4th/3 short, 3rd/2 short, a
  win (YOU WIN!, no line), 2nd/3 short.
- **Two focused menu items (fixed).** ALL GAMES lost its always-on teal bar, the open page keeps
  only a thin edge, and PLAY loses its fill away from Home. Before: `menu_home_before_1`,
  `menu_howto_before_1`. After: `menu_*_1600x900_1`, `menu_*_1280x720_1`, `menu_custom_1280x720_1`.
- **Footer hints on the panel border (fixed).** The left column was ~40 px taller than the
  640 px it gets, so every page ran under the hints. Nav rows are 44 high, the gaps 4, and the
  status line shows only while there is a status. The panels now end ~20 px above the hints.
- **Callouts over your soldier (fixed).** At 30 % of the screen height they could sit on you
  when the camera lead put you high on screen (YOU at y 224 of 720 in `loss1600_1`). They now
  drop to 68 % while you're in the top half, step away from you, sit on a dark plate, and stay
  at most 2 at once. Logged: `BOUNTY ON YOU band=low you_y=302/720` (`callout_8`).
- **Countdown (fixed, new find).** It read "First to 15 frags" (ModeView's default, before the
  first mode state) while the HUD said 25 (`play720_1`). It now refreshes with each number
  (`count720_2`), and it takes the lower band too when you're high on screen.
- **Exit leaks.** A 260 s windowed `--verbose` run (5 matches, the full loop 5 times) quit with
  0 "ObjectDB instances leaked" and 0 "resources still in use", and rejected=0. Only the engine's
  usual "48 unclaimed string names" line is left.

## Still to check

- By hand: movement/aim/dash feel; whether the ladder's pace suits real newcomers (easy start,
  a win up, two losses down); overtime callout drama; the death card's "SO CLOSE"; the party
  hint on the results screen; whether callouts dropping to the lower band read well in a real
  fight; the menu's open-page edge (thin) against keyboard and pad focus.
