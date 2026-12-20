# Slapline playtest log (round 2)

Review of Slapline (`scripts/slap/`) after the round-1 merge (62bc823, PROTOCOL 15), 2026-12-20.
Focus from the brief: the abrupt 1-bot ending, hands covering the trigger card, the bot vs human
input-delay edge, the couch page by real key events, HOW TO PLAY, an 8-player LAN game, whether a
newcomer can tell why a slap was right or wrong, the start-screen picture and the party flow.

## How it was tested

- `tests/slap_sim_test.gd`: rules, verdicts, fairness clamps, sudden death, the new final slap and
  the alone-after-results case, plus 16 bot games per table size (2/3/4/6/8).
- **Human model** (new, `--slap-human=<skill>`): each local player presses its real key through
  `Input.parse_input_event`, a bot-like reaction after the flipped card's face reaches the screen
  (the frame after its flight passes half way, plus one display frame). All bots then get their
  skill's exact mean, so the human and the bots are equally fast "people". Run headless at
  `--max-fps 60` (windowed runs were throttled to ~3% CPU on this machine, which wrecks timing).
- A bug-hunting subagent: about 470 fuzzed server games (0-7 bots, fake remote slappers with
  0-300 ms round trips, random leaves and joins, card conservation every tick), a client model fed
  the broadcasts, LAN runs with `--net-sim` up to 300/40/5, late joiners, leavers, party code.
- `tests/slap_couch_look.gd` (new): the COUCH GAME page by real Z / M / pad-A / Backspace / Enter
  events, then the game opens with three local players. `tests/slap_wrong_look.gd` (new): Space at
  random moments, screenshots of what a wrong slap explains.
- `tests/party_test.gd` with 2 clients: `pitline,slap` and `slap,pitline`.
- 8-player LAN: a headless host with 4 bots, two headless guests (80 and 160 ms simulated), one
  windowed guest with screenshots.
- A "first-time player" subagent shown only the start card, HOW TO PLAY and screenshots.

## Findings and fixes

1. **Bots had a 125 ms head start on every human.** Bots reacted from the host's flip moment; a
   person can only react once the card is readable (its face shows half way through the 0.15 s
   flight), then a frame each to draw, display and read the key. Measured pipeline: **141 ms**
   from flip to key event (n = 24), 124 ms after the 1/60 s local credit.
   - Before: an equal-skill human model took **0 of 95** piles from three hard bots (3 runs).
   - Fix: bots react from `BOT_SEE` = 0.125 s after the flip (the `--bot` autopilot likewise).
   - After: **63 of 255** piles (24.7%; fair is 25%) over 9 runs.
2. **A 2-player game ended on a cut, with no slap.** Sudden death cut the lower stack every 20 s,
   so with two left the first cut simply ended the game ("abrupt"). Now, with two left, the cut
   becomes the **FINAL SLAP**: the next pile taken wins (`Phase.FINAL`, `Out.BEATEN`). Bot games:
   9-15 of 16 per table size end in a final slap, which lasts 3-5.5 s on average. The results
   podium now waits 1.6 s so the winning slap's callout is seen, and that callout says
   "WINS THE GAME!".
3. **Nobody could see why a pile went.** Hands covered the card that triggered the slap, and the
   pile was swept 0.32 s after the take.
   - Every callout now lifts the cards that made the pattern above the hands (JACK! with the
     jack, PAIR! with both 3s).
   - Hands land on their own side of the pile.
   - Your own wrong slap shows **NO SLAP** with the top cards and a reason ("9 on 7 is not a
     pair · 1 card under the pile", "a queen is not a jack").
   - Others' wrong slaps go to the feed ("Cass slapped wrong: 7 on 8 is not a pair"), and so do
     patterns nobody slapped ("Nobody slapped: pair (8 8)").
4. **HOW TO PLAY was a wall of text.** It now shows the patterns and two look-alikes as real
   cards, in shorter lines, and explains the final slap.
5. **Bugs from the hunt:**
   - **Rematch of one:** if every opponent left, the host was dealt solo games and won them
     (each one saved as a win). It now goes back to the lobby.
   - **Couch leak:** a couch setup leaked into later party games (Z/M/Q/P guests online). It is
     now cleared on leaving the scene and ignored in a party.
   - **Lobby too short:** the full 9 s lobby was dead code, so friends joining a LAN/Steam table
     missed the first game. HOST LAN / HOST STEAM / a party now get it; solo and quick play keep
     2 s.
   - **Joiners and leavers:**
     - A late joiner now sees "WATCHING · you are dealt in at the next game".
     - A joiner during results gets the podium.
     - A leaver's seat keeps its name, where it used to read "?".
   - **Contested count:** one player's two claims on the same pile could count as "contested"
     and give a fake "by N ms" margin. It now keeps one claim per player.
   - **Kept pile in FINAL:** a kept pile (nobody can flip) no longer decides the final slap.
   - **Menu inside a party:** PLAY now starts Slapline for the party. JOIN and CANCEL can no
     longer drop the party's session, and the port probe stays off a port the party holds.
   - **Busy port:** opened directly with a busy port, the scene sat at "0 at the table"
     forever. It now tries the next 9 ports, then returns to the menu with a notice.
6. **Smaller fixes:** the lobby card names everyone, with couch keys ("Player 2 [M]"). The home
   seat's TOO LATE text no longer runs into the callout. A knocked-out plate reads "2nd" (it was
   "2n"). The BEATEN stamp fits. Feed lines no longer get cut off.
7. **Start-screen picture:** `scripts/slap/slap_preview.gd` (`extends GamePreview`, `preview` in
   the Games.LIST entry): cards flip, a hand slams JACK / PAIR / SANDWICH, the callout pops.
   Since the hub change on main (52830e3), `GamePreview` adds the entry's script as a full-size
   child. `tests/slap_hub_look.gd` opens `games_hub.tscn`, scrolls to the card and checks that
   the picture is there (`slap_hub_1-3.png`). The picture now follows the card's hover speed-up,
   and the callout sits clear of the strip's top edge.

8. **From the independent audit on main** (`docs/playtest/audit/slapline.md`):
   - The take line ("X takes 2 · 0.28 s") was unreadable over the banner. It now sits under the
     lifted cards on a dark pill (`slap_hud_24.png`, `slap_hud_32.png`).
   - The HUD led with "TIME TO SUDDEN DEATH". SLAP ON now leads the left column. The clock sits
     under it as a small grey "SUDDEN DEATH IN" until the last 10 s, then grows (red in sudden
     death).
   - The SANDWICH chip is wider.

9. **Follow-up on main 52830e3:**
   - **64-bit Steam ids:** Slapline's messages carry seat indices (0-7). Ids only travel in the
     SETUP seats, RESULTS rows and the welcome, all plain `Array`s or `Dictionary`s. There's no
     `PackedInt32Array`, and `var_to_bytes` writes 64-bit ints. New test `_steam_ids`: a seat
     with id 76561198012345678 plays a whole game, every message survives
     `Proto.encode`/`decode`, and the id comes back intact in the setup, the results and the
     welcome (table, roster, `you`).
   - **Seat ring explained:** it marks whose stack flips next. It reads "NEXT" for a game's first
     12 flips (`slap_next_3.png`), and HOW TO PLAY says nobody plays a card.
   - **Units:** the take line reads "takes 5 · in 0.69 s", and the results headers read "BEST s"
     and "AVG s".

## Evidence (screenshots looked at)

`test-output/`:
- `slap_preview.png`, `slap_howto_1.png`, `slap_couch_1-5.png`, `slap_lob_1.png`
- `slap_h_4.png`, `slap_h_41.png` (JACK! with proof), `slap_h_42.png` (PAIR! with proof, OUT)
- `slap_h_44.png` (podium), `slap_wrong_3.png` (NO SLAP)
- `slap_fin_2.png`, `slap_fin_4.png` (final slap won, BEATEN)
- `slap_l8_2.png`, `slap_l8_6.png` (8 seats over LAN, wrong slap in the feed)
- `slap_d_2.png` (8 seats, Wild rules)

## Still needs real hands

- Real keyboards, pads and displays add latency the model doesn't (about 5-30 ms), so `BOT_SEE`
  may want a few ms more after a session with people. A game against easy bots should be won by a
  casual player; the model says yes at equal skill, but nobody has tried it.
- Steam lobbies were not tested (no Steam here).
- Couch play with four people on one keyboard (Z, M, Q, P): key rollover on cheap keyboards.
