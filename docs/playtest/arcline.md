# Arcline playtest log

## Round 2 (2026-12-20): fair maps, people-like bots, a human model

Goal: fun, sensible and playable by a person; every round a fresh, fair map.

### Fair maps

- Every round already had a fresh seeded map. The host now rerolls one (up to 12 tries) when
  `ArcSim.spawn_problem()` finds two cannons closer than 170 units, or a cannon so boxed in that
  fewer than 4 of 12 windless lobs toward a rival land 260+ units away. Over 240 maps (every style,
  2-8 cannons) 5 needed one reroll and none stayed unfair (`tests/artillery_balance_test.gd`).
- Each opening aim now faces the nearest rival at the first clear angle. Before this, about 45% of
  maps had at least one cannon whose default 45° aim would hit its own hillside.
- **No one-shot kills:** one shot (every bomblet, blast and fall of it) takes at most 80 off a
  cannon. Over 176 noiseless opening shots with every shell at every rival, the most was 80 and
  there were 0 kills.

### Bots that aim like people

- Old: a perfect solve plus fresh noise that shrank 31% per shot, so easy bots snapped in on
  shot 2 and the wind never fooled them.
- New: each turn a bot misreads the wind (σ 2.0 / 1.1 / 0.35). Its aim error at a target carries
  over and is corrected by 28% / 38% / 55% a shot, plus a little fresh jitter. Easy bots pick
  specials on a whim (30% of turns) instead of optimising.
- Hit rate by shot against a sitting target (12 duels each): easy 25, 25, 25, 25, 25, 33%;
  normal 25, 25, 42, 42, 42, 50%; hard 50, 75, 58, 42, 83, 75%.
- **SCATTER** was rarely chosen (it never beat a perfect standard hit). Bots now score every shell
  over a near miss either side (the misses they really make), and the bomblets are tighter
  (spread 58) and hit harder (25). The bot-duel shell mix went from 95/7/19/19 to 102/14/32/22
  (standard/scatter/auger/skipper).

### The human model (`tests/artillery_human_test.gd`)

- It plays through real `InputEventKey` events (or a pad: stick and trigger through
  `test_pad`, and real `InputEventJoypadButton` presses). It sees only what a player sees: the
  cannons, the wind number, the angle and power readouts and the LAST SHOT cross.
- Its plan is the usual one: pick an elevation, guess a power for the distance and wind, then
  correct the power from where the last shot landed. It raises the barrel when a hill was in the
  way, and fires an auger or scatter once its shots land close.
- Hands: 1.5 s to read the turn, holds of up to 1 s using the game's speed-up ramp, Shift taps to
  fine-tune, and 0.15-0.4 s pauses to re-read the readout. It aims in about 4 s of the 20 s turn
  (2.5-3 presses a turn), with no timeouts.
  - A finding: a person who assumes a steady key speed overshoots wildly, because holds speed up
    from 16 to 55 power/s. The model now learns the ramp. The HUD's fine-step hint (SHIFT) matters.
- Results (keys and pad):
  - **Against easy bots (24 matches): the model won 16 matches, and 61-42 in rounds.** It hit
    28-44% of its shots, with the first hit on shot 2.3-3.5.
  - Against normal bots it won about 30% of rounds, and against hard bots 0 of 12.
- The flood now waits 7 turns per cannon in a duel (it was 4). With a person's hit rate, the
  water decided duels before shells could.

### First-time-player audit fixes

- **Sudden death is explained:** a warning a lap of turns ahead, a big SUDDEN DEATH title and a
  banner on a dark plate ("The water rises every turn. Low cannons go under first: stay high,
  dig rivals down."). It is also in How to Play.
- **Your own name in the panel:** between your shot going and the shell flying, the panel said
  "<YOUR NAME> IS AIMING". It now says YOUR SHOT IS AWAY.
- **Key footer:** the turn panel sits higher, so the key footer no longer overlaps its frame. Long
  shell descriptions were cut off; they are shorter now.
- **Exit leaks:** the menu built an unused `ColorRect` (1 CanvasItem RID and 2 ObjectDB instances
  leaked on every run, the game included, since it starts in the menu). The menu and a hosted game
  now exit clean under `--verbose`.
- **`--menu-page=<page>`** works.
- **Wind cues:** streaks in the sky (as many as the wind is strong, moving with it) and a pennant
  on the active cannon. The LAST SHOT cross is bigger, ringed and labelled.
- **Start-screen card:** `scripts/artillery/arc_preview.gd`, a lob that bends on the wind, blows a
  crater and knocks the far cannon down.
- **Party:** inside a party, the menu's PLAY button starts the game for the party, Back returns to
  the party, JOIN is hidden and Cancel never ends the party. `tests/party_test.gd` passes
  (host + 1 and + 2 clients).

### Screens looked at

Menu, start-screen card (4 moments), human-model matches (aim panel, LAST SHOT cross, pennant,
streaks), the flood warning, SUDDEN DEATH and the rising water.

### Still needs real hands

- Whether 4 s aiming and a 25-45% hit rate feel right to people, and whether the key speed-up
  ramp is too fast for a newcomer (the model had to learn it).
- **Normal is the default bot skill** and beats the model about 70% of rounds. A first-time
  player might want easy by default.
- The camera follows the shell, so for a moment your own cannon can be off screen.
- Hard bots win nearly everything against the model. That's fine for "hard", but there's no
  middle step between normal and hard.
