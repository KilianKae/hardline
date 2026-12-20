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

# Round 3 (2026-12-20, main a1086cb, PROTOCOL 16)

Brief: `docs/playtest/ROUND3.md`. No message layout changed and no new message ids.

## Changes

1. **Quick play uses `SkillLadder`** (id `slap`, levels 0-2 = Slapline's easy/normal/hard).
   - PLAY reads "PLAY · EASY BOTS" (`SkillLadder.label`), and the home page says it deals you in
     with "3 easy bots (they get harder when you win, easier after two losses)".
   - A quick table's bots start at `SkillLadder.quick_skill("slap")`.
   - When a quick game ends, the host calls `SkillLadder.report("slap", won)` once, and only when
     every other result row is a bot. That rules out a LAN friend joining, couch games and
     parties. The rematch is then dealt at the new level (`SlapServer.set_bot_skill`).
   - Custom games keep their own skill.
   - `tests/slap_ladder_test.gd` checks: 3 bots at the ladder's level, one report per game, and
     the rematch's bots at the new level.
2. **Quick play always has 3 bots (`QUICK_BOTS`).** It used to take CUSTOM GAME's saved count, so
   anyone who had set 0 bots, for a couch game say, got a quick-play table that waited forever for
   a second player. Found by the time-to-first-fun test.
3. **The leftover "table full" refusal.** Joins were refused at 12 *players*, bots included.
   Seated bots can't give up their seat mid-game, so a full bot table refused the fifth person to
   arrive, and unseated bots kept counting after the next deal.
   - Only people count now (`MAX_PEOPLE` = 12).
   - Bots that lose their seat to people at a deal leave the table.
   - Test `_full_table`: 11 people join a full bot table mid-game, the 13th person is refused, and
     the next deal seats eight people with no bot left over.
4. **The first 30 seconds**, timed by `tests/slap_first_fun.gd` with real input: a mouse click
   on the start-screen card, then Enter on PLAY 0.8 s after the menu shows.
   - Before: menu 0.09 s, table 1.36 s, first card 6.74 s, **first slappable card 13.6 s**
     (flip 7, and luck-dependent; about 17% of flips can be slapped).
   - Cuts: solo lobby 2.0 → 0.8 s, deal 2.4 → 1.8 s (the deal animation scales with it), first
     flip 1.0 → 0.7 s. The first game at a table also always flips a jack third
     (`FIRST_JACK_AT` = 3, swapped in from someone's hand so the deck is unchanged, and no jack
     before it). Test `_early_jack` covers 2, 3, 4 and 8 players.
   - After: first card 4.62 s, **first slappable card 6.92 s**, in 3 of 3 runs.
5. **Party return from the results screen.** In a party, the podium shows **BACK TO THE PARTY
   (ESC)**. It's mouse only and never takes focus, because Space is the slap key. Esc or Start
   does the same, and the pause menu's leave button uses `Party.leave_label`.
   `tests/slap_party_results.gd` hosts a party, ends a game, checks the button, presses Esc (a
   real key event) and lands in the party view with the party still up.

## Robustness

- **10 minutes solo with 3 mixed bots** (`--quit-after=600`, headless): 0 ERROR or SCRIPT ERROR
  lines and no leak lines. 3 full games plus a 4th underway, 475 flips, 0 dropped messages.
- **3-player LAN with a leaver and a late joiner**, never more than 2 Godot processes at once
  (script in the session scratchpad):
  - The host had a person and a bot. Guest Ava joined with 160 ms simulated lag and was seated
    in game 1, then left mid-game at 49 s.
  - Guest Ben (80 ms) then joined during game 1, watched it end, was dealt into game 2 and
    slapped 7 times.
  - All three logs show 0 ERROR or SCRIPT ERROR lines, 0 dropped messages and no leak lines.
    The clock synced on both guests (52 and 121 samples).
- **Party:** `tests/party_test.gd` (`pitline,slap`, 2 clients) passes, and so does
  `tests/slap_party_results.gd`.

## Still needs human hands

- `BOT_SEE` (0.125 s, `slap_server.gd`) on real keyboards and displays.
- Whether the `SkillLadder` steps feel right: EASY should be winnable by a first-timer, HARD a
  challenge. Bot speeds are in `SlapBot.SKILL`, one row per level.
- `FIRST_JACK_AT` (3): whether an early free jack feels like a welcome or like a set-up. Set it to
  0 to turn it off.

## Audit 2 (main 5bad114), folded in

- **HOW TO PLAY overflowed** at 1600x900: the last bullet ran past the panel. The bullets are
  shorter now and fit with room to spare. New `tests/slap_menu_look.gd` screenshots every menu
  page and exits 1 if one reaches past the window ("all pages fit").
- **The take line, caught on purpose:** new `tests/slap_take_look.gd` screenshots 0.15 s and
  0.6 s after each take. In all six shots "You take 5 · in 0.45 s · by 44 ms!" reads cleanly on
  its pill under the pattern cards, with the hands landing beside them (`slap_take_1_a.png`,
  `slap_take_3_b.png`).
- **The sudden-death box was always on screen.** It's hidden for most of the main round now and
  appears only for its last 30 s (`CLOCK_SHOW` in `slap_hud.gd`): small and grey until the last
  10 s, then big, and red in sudden death. It still shows in the lobby, the deal, sudden death,
  the final slap and the rematch countdown.
- **Your stack read "Player647".** When you are the only player at this screen, your plate reads
  YOU. Couch games keep the names.

## Round 4 (audit 3 follow-up)
- Easy bots and tempo (`tests/slap_first30_test.gd`, 3 easy bots, 30 seeds). Tempo now goes from 1.15 to 0.92 s a card (0.85 s in sudden death; it was 0.78/0.62). Easy bots warm up: on a table's first 2 patterns they are 0.35 s slower and the card stays 0.35 s longer. They react a little quicker overall (0.74 s), slap wrong more often, and lean in during sudden death.
  - Unclaimed sudden-death patterns: 90% → 23% for a slow newcomer (0.78 s), and 82% → 8% for a 0.6 s player.
  - First take: 29.6 s → 11.3 s for the newcomer, and 10.2 s → 4.9 s for the player.
  - The first 30 s stay busy (≤1% of patterns unclaimed). Bot game lengths are 189–226 s.
- The take line no longer covers NEXT: the home seat's NEXT sits beside the turn ring, on a plate.
- The far seat's WRONG!/TOO LATE text sits beside its stack, so it no longer runs off the top of the screen. Every seat text is on a solid dark plate, and so are the feed lines. The take pill is now almost opaque.
- Win moment (`tests/slap_results_look.gd [--win]`): YOU WIN! in gold with rays, a "1st of 4 · piles · best" plate and the fanfare. A loss shows "<NAME> WINS!" with a line about you ("You were 4th of 4 · out 6 s before the end · 1 pile", or "You lost the final slap by N ms") and a new generated "so close" sting (`slap_close`).
- YOU everywhere: podium, results table, feed ("You were cut", "you keep the pile"). A take you lost by a hair says "you: N ms behind" with a small `slap_near` tick.
- Near miss caught (`slap_take_look.gd --near`, hard bots): "Otto takes 4 · in 0.49 s · you: 6 ms behind" reads on its pill under the JACK! callout. Reran `slap_sim_test` (all passed) and `slap_ladder_test` (passed) after the last edits.
- No themes check: Slapline has one table look.

## Round 5 (audit 4 follow-up)
All windowed runs went through `tools/godot_quiet.sh`, at most 2 Godot processes at once.
1. **"NEXT PILE WINS" was cut to "NEXT PILE WI".** The clock box now shrinks its big line until it fits. `tests/slap_final_look.gd` puts the host in the final slap; the line fits at 1280x720 (`test-output/slap_final_1280_a.png`).
2. **The "+1" pop landed on NEXT, and hands covered the plates.** Seats now draw in two passes. Stacks and turn glows come first, then the pile, the hands and the sparks. Last come the plates, counts, key caps, NEXT tags and stamps (BEATEN, CUT). A slap never hides a name or a count. The other seats' NEXT tag moved under their plate (+30 px on a couch seat with a key cap), so their +N pop above the stack no longer lands on it. Shots: `test-output/slap_hands_1..3.png` (`slap_take_look.gd --hands`; a hand and the swept pile pass under "Juno 23"), and `r5/big_4.png` (1600x900: "+3" beside the top stack, NEXT under Ziggy's plate).
3. **Exit leak.** After the merge (main's `Audio.release_all` on quit), a 430 s `--verbose` windowed run at 1600x900 played 3 games to the end, quit mid-play in game 4 (the same situation as the audit's leaking `slap_w.log`) and exited 0. The log has no "ObjectDB instances leaked" and no "resources still in use", only the engine's usual orphan StringName lines. No Slapline change was needed. The new look test quits through `tests/test_quit.gd`.
- Also from audit 4:
  - The results backdrop is near opaque (0.97), so the dimmed table no longer shows through the stats.
  - The hub card's slap hand now comes from the bottom left and the callout sits top right, clear of the hub's EASY BOTS tag (`test-output/slap_hub_2.png`).
- Kept as designed:
  - The top seat's hand enters from off the top edge (every hand comes from beyond its seat).
  - The big callout covers the pile for its beat (the proof cards are redrawn below it).
- Tests: `slap_sim_test` all passed, `slap_first30_test` all passed.
