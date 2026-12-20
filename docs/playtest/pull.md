# Timberline playtest log (round 2)

Review of Timberline (`scripts/pull/`) after the merge into main at 62bc823 (Jolt on, PROTOCOL 15),
2026-12-20. Brief: make it fun, make it make sense, playable by a human; judge topples the way
players would.

## How it was tested

- `tests/pull_sim_test.gd`: the rules (one block off is not a topple, three are; cleared blocks
  leave their layer and don't count again), settling, loose vs pinched pulls, same-skill bot
  tables, and `--mixed=N` (one easy, one normal, one hard bot per table, rotating seats).
- `tests/pull_human_test.gd` (new): a modelled **person** plays through real input events
  (`InputEventKey`, `InputEventJoypadMotion` on the left stick, mouse button and motion) fed to
  `PullInput` and `Input.parse_input_event`. They react 0.25 s late, can't see which blocks are
  short (no x-ray), walk the cursor with the arrows, poke a block gently, and watch GRIP, SWAY and
  the layer above, as How to Play says. They sit at a table with one bot of each level, 6 rounds
  per hand.
- `tests/pull_input_test.gd`: keys through `PullInput` (now also checks Up goes up the tower).
- Windowed `--screenshot` runs at 1600×900: 4 and 8 seats, an easy table to catch a topple, the
  start screen, How to Play.
- Headless: an 8-seat host (7 bots), a LAN host with two clients (one at 120 ms ± 20, 2% loss).
- `tests/party_test.gd --party-games=stack,pull,pull,golf --party-clients=2`: Timberline started
  from the party view, from its own menu inside the party, with a late joiner, then back out.
- `tests/proto_test.gd`.
- A subagent checked Tiltline and Pitline under Jolt (their tests and headless bot runs).

## Findings and fixes

1. **One stray block counted as a topple.** A loose block nudged off the side, or the block you
   set down sliding off the top, ended the round. Players call it a topple when the tower comes
   down. Now three blocks down is the topple (`PullTower.TOPPLE_BLOCKS`). One or two are a scare:
   the HUD calls "ONE OFF!" / "TWO OFF!" with a clack, three DOWN pips under the meters fill, and
   at the end of the turn the strays are cleared away (parked under the stump, out of play) and
   the next player goes on. The host applies the same rule to the stream and the turn's end. The
   third block down drops the game into slow motion for 1.6 s, on the machine that simulates.
2. **Up on the keys moved the cursor down the tower.** `PullTurn._nav` subtracted the row step;
   the bot's navigation had the opposite sign, so bots never showed it. Fixed both; the input
   test now checks Up and Down.
3. **SWAY never read zero for a person.** It followed the tower's wobble energy, which a stray
   lying on the stump or an old lean kept high. A person who lets go "when SWAY rises" gave up on
   every block (7 tries a turn, 22 s turns, two topples in two rounds). SWAY is now how far the
   rest of the tower has moved since you took hold (full at 0.6 units). After the fix the person
   takes 12-16 s a turn and topples about as often as the easy bot:

   | hand  | clean turns | mean turn | person | easy | normal | hard |
   |-------|-------------|-----------|--------|------|--------|------|
   | keys  | 19          | 15.3 s    | 2      | 1    | 2      | 1    |
   | stick | 20          | 15.7 s    | 3      | 1    | 1      | 1    |
   | mouse | 18          | 17.8 s    | 4      | 2    | 0      | 0    |

   (6 rounds per hand at 4 seats, final bot settings.) The person still topples more than the
   bots, mostly while poking a block high in the tower that then drags the layer above. A fair
   share would be 1.5 of 6. The test now fails if a person loses more than half the rounds over all hands. With the
   35 s clock: keys 1, stick 3, mouse 4 of 6 each (8 of 18), 14-17 s a turn.

4. **The mouse pull was twitchy.** Speed came from the mouse's speed, so holding still stopped
   the block. It is now a rubber band: hold the button and draw down, and the distance from where
   you pressed sets the speed (10 px dead, full at 270 px). The HUD draws the band.
5. **Easy and normal bots lasted the same.** Both read a block's gap nearly perfectly and saw the
   tower move at once. Now each level has eye noise (0.045 / 0.03 / 0.012), a reaction time
   (0.4 / 0.3 / 0.13 s) and a drag it tolerates before letting go (0.28 / 0.2 / 0.1); easy eases
   off only a little when the block fights back. Mixed table, 18 rounds: easy toppled 12, normal 4,
   hard 2 (before: 3 / 5 / 4, easy no worse than hard). Same-skill tables are still close
   (9.7 / 9.3 / 14.7 pulls) because everyone at such a table shares the risk.
6. **The clock got harsh late in a round at a small table.** It shrank 1.5 s per turn, so a
   4-player table was at 21 s by turn 16, and most of the person's topples came there. It now
   shrinks 4 s per lap of the table, never under 20 s.
7. **Dead time at 6-8 players.** Bots now think, move the cursor and place up to twice as fast
   at a big table (`PullBot.brisk`); a block sliding free gets pulled briskly; the settle after the
   drop is 2 s (was 2.6) and the carry 0.9 s (was 1.15). An 8-seat game runs about 7.5 s a turn,
   so about 50 s between your own turns. The order panel now tags who is NEXT and "YOU · in N" on
   your row, and the feed says "You're up next" a turn ahead.
8. **Party.** The flow passed (everyone back in the party view, late joiner followed in). But the
   Timberline menu, opened by the party host to set up, would have dropped the party: quick PLAY
   could join another LAN game, and JOIN / Cancel called `Net.leave()`. In a party, PLAY and HOST
   now start Timberline on the party's connection, and JOIN is refused with a note. The pause
   menu's leave button uses `Party.leave_label`.
9. **Start-screen card.** It showed a placeholder letter. `scripts/pull/pull_preview.gd` draws a
   tower at dusk with a block easing out and going on top. `GamePreview` didn't load `preview`
   scripts at all; the same 6-line loader the president session added is applied here
   (byte-identical hunk).
10. **HUD.** Right-aligned text with no width wasn't right-aligned ("ROUND 1/3" ran past its
    panel); the results footer overlapped the last row; "(you)" was cut off on longer names.
    The menu's back button said "◂ HARDLINE (SHOOTER)"; it is "◂ ALL GAMES" now and opens the
    start screen.
11. **Jolt job-system warning.** Shows about once per headless `-s` test run (physics stepped
    flat out), never in any game run (8 seats, LAN, windowed, party). Jolt waits and goes on. Old
    blocks are now taken out of the physics space at once when a tower is rebuilt, which is
    cleaner but didn't remove it.
12. **Tiltline and Pitline under Jolt:** fine. Neither uses Godot's 3D physics (their own sims);
    their tests pass and headless bot runs are clean.

## Second batch: the first-time-player audit (main 52b13fe)

The audit ranked Timberline last of 13 for readiness. Its points and what changed:

1. **The selected block was nearly invisible** (a warm glow on pale wood). It now has a bright
   cyan rim round every face, a pulsing tint, and a HUD ring and arrow on its visible end, for
   the turn-taker and everyone watching.
2. **"ROUND 1/3" ran past the scoreboard panel.** Fixed in the first batch (right-aligned text
   with no width wasn't aligned); the panel is sized so it no longer runs under the build banner.
3. **Slow with 4+ players, 35 s turns.** Most of the audit's slowness was the frame rate (point 5:
   85 s of game took 373 s at 8 fps). Real pace: about 7.5 s a bot turn at 8 seats (first batch).
   The default clock is now 35 s (was 45), 3 s shorter per lap, never under 25 s. A 30 s default
   with a 20 s floor was tried: the modelled person then timed out in 3 of 12 rounds.
4. **Idling meant losing.** If time runs out before a person touches a block, the first time in a
   round is a pass, not a loss. The host checks the stream (no block taken hold of, nothing
   knocked off); bots never pass. Seen in a windowed run: `[pull-host] 1 passed (idle, once a
   round)`.
5. **240 Hz physics went into slow motion below 60 fps.** The project allows 4 physics steps a
   frame, so 240 Hz needed 60 fps. Timberline now allows 16 (restored on exit): real time down to
   15 fps. A step costs about 0.9 ms with a block being pulled, and only the turn-taker
   simulates (spectators replay the stream), so the extra steps don't run away.
6. Card art: done in the first batch. 7. (How to Play camera) not changed. 8. Back button: main's.

Player ids: every `PackedInt32Array` in `scripts/pull/` holds block indices (at most 54); player
ids are kept in `int`, `Array[int]` and dictionary keys (64-bit), and sent as Variant ints.

## What still needs real hands

- The feel of easing a pinched block with a real stick and a real mouse (the model shows it is
  playable, not whether it is satisfying).
- Whether "ONE OFF!" reads as a scare rather than a loss to a first-timer, and whether the 1.6 s
  slow motion on the topple feels good or sluggish.
- Long windowed runs here throttle after about 30 s (macOS stops drawing a window no one can
  see: 0.3% CPU, fps under 20), so the late-round look at 8 seats was checked headless only.

## Round 3 (main a1086cb)

1. **Quick play uses the SkillLadder.** PLAY hosts with 3 bots (`PullConfig.QUICK_BOTS`) at
   `SkillLadder.quick_skill("pull")`, and the button says so ("PLAY · EASY BOTS"). A solo quick
   match against bots reports `SkillLadder.report("pull", won)` once at the final results (won =
   first place, shared places count). Not in custom games, with other people, in a party or
   pass-the-pad. Seen: `--quick-play --bot --pull-rounds=1` reported two won matches, ladder 0→1→2.
2. **Time to first fun.** Alone with bots you now take the first turn (the order was shuffled:
   up to 3 bot turns, about 20 s, before your first pull). Measured: menu up at 1.4 s, your first
   turn at 7.5 s with `--quick-play` (LAN check 1.2 s, lobby 1.5 s, the fresh tower settling
   3.2 s). With the card click and a few seconds to pick and take hold, the first pull is about
   10 s from the start screen.
3. **The human model reads the gaps** (eye noise 0.04, between easy and normal bots, `EYE` in
   `tests/pull_human_test.gd`). It now loses **2 of 18** rounds at a 4-seat table (keys 0, stick
   2, mouse 0; a fair share is 4.5), 11-14 s a turn, no time-outs. The 8/18 before was a model
   that never looked.
4. **How to Play camera.** The menu's demo camera followed the bot's close-ups and could put the
   tower behind the title. `PullCam.frame_x` (0.36 in the menu) slides the image so the tower
   stays in the right half on every page.
5. **Calling it (6-8 players waiting).** While someone else pulls, a person can call W / ↑ "IT
   STANDS" (+1) or S / ↓ "IT FALLS" (+3) once a turn until the block is out. Kept on each
   machine (no protocol change); "CALLED IT!" and the tally in the prompt and under the podium.
   Point values: `CALL_STANDS`, `CALL_FALLS` in `pull.gd`. Needs hands: is it fun, and is +3 the
   right price for "falls" (towers fall about once in 11 pulls)?
6. **Robustness.**
   - 10 minutes solo with 3 bots: 60 turns, 4 rounds, 0 rejects, no errors. It ended with "4
     ObjectDB instances leaked" and "2 resources still in use": the scrape and creak loops were
     still playing at quit. They are stopped and released before quitting now; a verbose rerun
     shows no leaks (game and menu).
   - LAN: a host with 2 bots, client A (80 ms ± 15, 1% loss) left at 90 s, client B joined at
     100 s and played. 0 rejects, 0 dropped, no errors.
   - Party: `party_test --party-games=stack,pull,pull,golf` passed (from the party view, from
     Timberline's menu, late joiner, back out). The final podium now says "ESC: back to the party"
     in a party (the pause menu's button already did it).
7. **Clock check for bots.** The mixed bot table now runs on the game's 35 s clock: easy 6,
   normal 4, hard 2 topples over 12 rounds, no time-outs.

Still needs hands: the stick and mouse feel of easing a pinched block; whether calling it is fun;
whether 35 s (one constant, `PullConfig.turn_time`; floor `PullTurn.TURN_MIN`) is right.

### Audit 2 (main 5bad114) folded in

- **The turn banner covered the top of the tower**, where the block goes. It now sits top right
  (the order panel is top left, GRIP / SWAY below it on the right). During lift, place and "Will
  it stand?" the tower top is clear; only the pull close-up still runs under it.
- **"IT STANDS" (and every big callout) covered the tower.** Callouts now show left of the tower,
  under the order panel (below where 8 rows end), 64 pt instead of 72.
- **How to Play said idling loses.** The last bullet now says it: time out holding a block and
  you lose; an untouched turn is a pass, once a round. The same wording is in the README and in
  the server's comment.
- The How to Play camera point (the tower behind the title) was fixed in round 3 (`frame_x`).

## Round 4 (main ba033d4)

- **Pace.** Sim bot turn by stage, before → after: select 1.2 → 1.2, pull 4.2 → 4.0, carry 0.9 → 0.7,
  lower 0.6, settle 2.0 (9.6 → 9.2 s). The changes: `PullTurn.CARRY_TIME` 0.7, and
  `PullBot.brisk_for(seats)` (0.76 at four seats, 0.5 from six): it shortens think times and
  speeds bot pulls by half that. Tried and reverted: settle 1.5 s and a faster lower. Turns got
  about 0.6 s shorter, but the human model's losses went from 4 to 8 of 18. A tower still rocking
  after one turn then fell in the next player's turn, and that player got the blame. An early
  "it's still" settle doesn't work either: the summed block speed stays at 1-5 for the whole 2 s
  (Jolt jitter). Live 4-seat headless runs: 16-19 turns in 150 s (7-9 s a turn; audit 3: 8.5 s).
  A best-of-3 is about 6 minutes. Needs hands: is that too long for a group? `PullConfig.rounds`
  is the knob.
- **YOU.** The order panel, banner, results, podium and feeds call the local player YOU, in
  yellow (pass-the-pad keeps names). With the autopilot on your seat, the banner still says
  YOUR TURN.
- **Win and loss moment.** The round panel leads with YOU SURVIVED +1 or YOU TOPPLED IT, then how
  close you are ("Cedar toppled it. Level with Willow on points"). The podium leads with YOU WIN!
  (win sound and a camera kick), YOU SHARE 1ST!, or "2ND PLACE" with the gap. Checked in a
  windowed 2-round run.
- **Readable callouts.** Big callouts (IT STANDS, TIMBER!, ONE OFF!, ROUND 1) sit on a solid dark
  plate with a thick outline. They snap in and fade only in their last 0.2 s. IT STANDS is
  brighter (#b4f08a) and stays up for 1.6 s. Feed lines sit on plates at 17 pt. Timberline has
  one look, the dusk forest, and the plates read over its sky, trees and stump.
- **One framing.** How to Play ends "Fewest topples wins", like the card. It fits the panel.
- **First 30 s.** Quick play: menu up at 1.4 s, your first turn at 7.5 s (shot: YOUR TURN, ring on
  a block, key strip). The easy bots play the next three turns, with IT STANDS, ONE OFF! and the
  odd early topple.
- **Tests.** pull_input_test passed. pull_human_test: the person loses 4 of 18 (a fair share is
  4.5); keys 1, stick 2, mouse 1; 11-15 s a turn. Mixed bot table: 6 / 2 / 4 topples over
  12 rounds, no time-outs.

## Round 5 (main 8f66145)

Audit 4's top 3, and the round-5 asks.

1. **The slow loop.**
   - Bots size the tower up while the last one settles, then go. They take a 0.2-0.6 s look
     instead of 0.5-1.3 s, and sweep the cursor at 0.035-0.06 s a step instead of a slow walk-in.
     Placing is quicker too. The sim's bot turn by stage: select 1.2 → 0.6, place 0.7 → 0.4; with
     pull 4.0, carry 0.7, lower 0.6 and settle 2.0 (unchanged: it guards the blame), 9.2 → 8.3 s.
   - **A worn start** (`PullTower.WORN = 3`): every tower starts with the middle block gone from
     three low layers, stacked as a new top layer. It is the same on every machine (picked from
     the block sizes) and needs no protocol change. Taking edges instead was too harsh: the human
     model lost 8 of 18. With middles it loses 5 of 18 (a fair share is 4.5).
   - Towers fall sooner: the mixed bot table now lasts 10.6 pulls on average (was 12.3; topples
     easy / normal / hard 5 / 7 / 0). Same-skill towers: 9.7 / 8.3 / 13.7.
   - **Quick play is 2 rounds** (`PullConfig.QUICK_ROUNDS`). Custom games keep 1 / 3 / 5 / 7.
   - Live, headless, 4 seats: about 7 s a turn after phase overhead. A 3-round match played 37
     turns in 300 s, with the first topple 56 s in. Solo quick play: the first topple at 82 s
     (10 turns), match over at 211 s, so about 3.5 minutes. Audit 4 measured about 8 s a turn and
     95 s to the first topple, on 12 layers; a default match was 5-7 minutes.
   - Not done: letting the next *person* aim during the settle. Their turn starts with a fresh
     cursor. It would need a pre-aim that survives the turn hand-over.
2. **One framing: topples.** The order panel shows a red ✕ per topple (– for none), and the
   results have a TOPPLES column. The podium says "no topples · 4 pulls", the headlines say
   "Level with Hazel on topples" and "1 topple more than Hazel", and the build banner says
   "Topple it and that's one against you. Fewest topples wins." The ranking is fewest topples,
   then clean pulls. The round headline is now "YOU KEPT IT UP" (no "+1"). Points still go out in
   the results message for the layout's sake, but are not shown.
3. **IT STANDS covered the tower and lingered.** Callouts are now left-anchored in the margin
   under the order panel, on a plate sized to the words. They pop by 1.15 (was 1.35) and the
   plate grows with the pop, because the pop had cut "IT STANDS" to "IT STAND" at 1280x720. A
   callout goes within 0.15 s once the next player takes hold. Feed lines: at most 2 (the newest
   replaces the oldest).
4. **The results panel covered the scoreboard.** The order panel hides during results, since the
   table has the standings.

Checks:
- Shots, through `tools/godot_quiet.sh`: 1600x900 (a 3-round game, 48 shots) and 1280x720 (two
  2-round matches and a podium, 55 shots; plus 25 shots of early callouts). No cut text, no plate
  over the tower, and the podium and results fit at both sizes.
- Exit leaks: a windowed `--verbose` run on 10 layers played 3 rounds and into match 2, then quit.
  No "ObjectDB instances leaked" and no "resources still in use".
- pull_sim_test passed with the worn start. Its rule checks use a square tower
  (`initial_state(d, 0)`), and new checks cover the worn start: one more layer, a full top, the
  same every time. pull_input_test and pull_human_test passed.
