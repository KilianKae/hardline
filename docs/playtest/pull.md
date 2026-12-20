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
   share would be 1.5 of 6. The test now fails if a person loses more than half the rounds.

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

## What still needs real hands

- The feel of easing a pinched block with a real stick and a real mouse (the model shows it is
  playable, not whether it is satisfying).
- Whether "ONE OFF!" reads as a scare rather than a loss to a first-timer, and whether the 1.6 s
  slow motion on the topple feels good or sluggish.
- Long windowed runs here throttle after about 30 s (macOS stops drawing a window no one can
  see: 0.3% CPU, fps under 20), so the late-round look at 8 seats was checked headless only.
