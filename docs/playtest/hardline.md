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

## Still to check

- The long QA suites (`modes net phases full`) on HEAD 21c25bf, run at load average 45-150:
  ffa-arena, ffa-reactor, tdm-arena and tdm-blackout failed. Three of them got only one match
  or map change before the timeout, and ffa-arena hit an exit-time "resources still in use"
  error. tdm-chasm/yard/reactor passed. Earlier, KOTH on all maps passed rejected=0 on this
  code, and so did the quick suites (`proto leave overtime fuzz cycle`), arsenal, traversal
  and pad tests. **Rerun `modes net` on a quiet machine before merging.**
- By hand: movement/aim/dash feel; whether normal bots overwhelm real newcomers; overtime
  callout drama; the death card's "SO CLOSE"; chevron placement at other resolutions.
