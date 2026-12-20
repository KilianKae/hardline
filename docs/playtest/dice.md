# Bluffline playtest log (round 2)

This reviews Bluffline (`scripts/dice/`) after it was merged into main at 62bc823, on 2026-12-20.
The brief said: make it fun, make it make sense, and make it playable by a human. It also asked
for match length, newcomer readability, the cup visuals, pass-the-pad names, the flat feel of
SPOT ON at full dice, other resolutions, a start-screen card, and the party flow.

## How it was tested

- **A model of a person at the table** (`scripts/dice/dice_human.gd`, `--dice-human=<0..2>`):
  - It plays the local seat only by sending key presses through `Input.parse_input_event`: arrow
    keys on the picker, then Enter, L or E.
  - It waits 2-7 s before a move (it is quicker when sharp) and 0.12-0.45 s between key presses.
  - It judges only what the screen shows: its own dice, the bid, and how many dice are in play.
  - Its maths is rough: one die in six shows a face, plus the ones it holds. Sharp players also
    give some weight to a rival's repeated face.
  - Levels: newcomer, casual, sharp. Every level was run for 3-4 matches against easy, normal and
    hard bots.
- **Balance** (`tests/dice_balance_test.gd`, new): the same judgement plays headless, 80 matches
  for each person level against 4 bots of each skill.
- **Match length**: every match prints `[dice-match]` with players, rounds and real minutes at
  the table. A sped-up test still counts real minutes, and a bots-only finish counts as the
  faster time it really takes. Runs used `--dice-think=6`, which is a person's pace, at
  `--dice-speed=8`.
- **`tests/dice_rules_test.gd`**: 571 checks before, 588 now. New: SPOT ON at full dice, auto
  dice, a leaver's seat going to a bot (warm-up, mid-round, podium), and joining during the
  podium.
- **Two subagents**:
  - A first-time player: screenshots of every screen, judged without reading the code.
  - A bug hunter: joins and leaves in every phase, takeover, party flow, pass-the-pad inside a
    party.
- **Windowed screenshots**:
  - 1280×720, 1920×1080, 2560×1080 (ultrawide with 8 seats) and 1024×768 with wild 1s.
  - Every menu page.
  - The hub card.
  - Reveal frames, verdict frames and the round banner.
- **Network and party**:
  - LAN host with a `--bot` joiner.
  - `tests/party_test.gd` with `--party-games=dice`, `race,dice`, `race,tilt,dice,keep` and
    `dice,race,dice`, 2 clients.

## Findings and fixes

1. **After the first match, Enter and A stopped bidding (the worst bug).**
   - The rematch's D_STATE reached the client before its D_FLOW. `_on_flow` closed the podium
     only on a RESULTS→WAIT step, so the podium flag stayed set.
   - In every match after the first, Enter / Space / A meant "continue" instead of BID. Players
     on keyboard or pad could raise only with the mouse, or by waiting 40 s for the clock.
   - The human model found it: 9 timeouts in match 2, and rounds of 46-57 s instead of 16-20 s.
   - Fix: the podium closes whenever the phase is not RESULTS, on either message. After the
     fix there were 0 timeouts over 15 matches.
2. **Match length.**
   - Before, with 5 dice each and a person's pace: 4 players took 6 min, 6 players 10-12 min,
     and 8 players 14 min over 39 rounds.
   - "Dice each" now defaults to **auto**: 5 each, or 4 each at a table of 7-8.
   - QUICK GAME now seats you with **5 bots**.
   - Measured after the change:

     | Table | Rounds | Real minutes |
     |---|---|---|
     | QUICK GAME (6 players) | 29-31 | 11.3-12.3 |
     | QUICK GAME, a quicker player knocked out early | — | 8-9 |
     | 8 players | 28-33 | 10.1-11.8 |

   - The match clock first counted the sped-up bots-only finish as full time. That is fixed.
3. **SPOT ON at full dice felt flat.** A dead-right call at full dice did nothing. Now the bidder
   pays a die instead, so a right call always costs someone. The rule appears in HOW TO PLAY,
   the verdict and the README.
4. **Newcomers could not read a bid.**
   - The plate in the middle now spells the bid out: "JUNO BIDS 3 × die, at least 3 threes under
     ALL the cups, 25 dice in play".
   - With wild 1s on, a blue pill reads "1s WILD: every 1 counts as a 3".
   - A strip above the picker explains raise, LIAR and SPOT ON. On an opening bid it says how
     to guess.
   - HOW TO PLAY covers SPOT ON, wild 1s and a rule of thumb.
   - The verdict says who called what and who pays: "Hettie called LIAR and was wrong: loses a
     die", or "only 2 fives on the table, the bid was 4". Its panel now sizes to that line,
     which overflowed at 1080p.
   - HUD text below 13 px was raised to 13 px.
5. **The ROUND / SHAKE banner was almost invisible.** It now pops in, holds through the shake
   on a dark panel, and then fades.
6. **Toppled cups.** An out player's cup now lies on its side with its mouth away from the
   camera and its colour band dark. It used to fade to half transparent.
7. **Pass-the-pad names.** The PASS THE PAD page has a name field for each of players 2-6. Names
   are kept in `user://dice.cfg`; a blank field shows as "Player 2" and so on.
8. **Party flow.**
   - Cancel on the Bluffline menu called `Net.leave()` and ended the whole party. It no longer
     does inside a party.
   - QUICK GAME inside a party now hosts Bluffline for the whole party.
   - Pass-the-pad refuses a count that would push the table past 8.
   - Every party_test run passed, and each player came back to the party view.
9. **A player who left mid-round re-rolled the round for everyone.** A bot now sits down with
   their dice, count, place and colour, and the round goes on (D_NOTE "X left: bot plays on
   with their dice").
   - A leaver in the warm-up gets one bot back, not two.
   - A leaver at the podium gets one bot back for the rematch. This one came from the LAN
     regression: the host's table had shrunk from 3 seats to 2.
10. **Other bugs from the bug hunt**, all fixed:
    - Puff particles spammed errors after a scene change.
    - The loser's die count dropped twice during the reveal.
    - The round counter was not reset per match.
    - A takeover lost the player's stats.
    - A joiner during RESULTS could take a seat at the podium.
    - The rematch never seated watchers once most bots were out.
    - The podium "caught" column showed right calls.
11. **Other readability fixes:**
    - The "38s left" timer overlapped the LIAR button.
    - At 4:3, the wild pill overflowed the bid plate.
    - On home and JOIN, the LAN list could run off the page; it is now capped with "+N more".
    - The bid tag clipped at the top edge.
    - The LIAR subtitle had no backing.
12. **Start-screen card.** `scripts/dice/dice_preview.gd` loops through the game in 5 s: three
    cups shake, a bid pops up, someone calls LIAR, the cups lift, the matching dice glow, and
    "IT HOLDS" or "CAUGHT!" shows.
    - This needed a small loader in the shared `scripts/ui/game_preview.gd`. The registry
      documented a `preview` key, but nothing read it.
13. **Balance.** The person model against 4 bots, 80 matches each. A fair place is 3.0, and a
    fair win rate is 20 %:

    | | vs easy | vs normal | vs hard |
    |---|---|---|---|
    | newcomer | place 2.6, wins 28 % | place 3.5, wins 10 % | place 4.0, wins 1 % |
    | casual | place 2.2, wins 41 % | place 3.1, wins 22 % | place 3.9, wins 1 % |
    | sharp | place 1.9, wins 58 % | place 3.0, wins 22 % | place 3.3, wins 9 % |

    - Normal bots were made a little less precise (noise 0.04 → 0.1, table read 0.2 → 0.1), so a
      casual player now wins about their fair share.
    - Easy bots give a newcomer a winnable table.
    - Hard stays hard; it still beats easy 73 % of the time heads-up.

14. **Independent audit** (`docs/playtest/audit/bluffline.md`, run on main before this round):
    - Your opening turn showed "Player017 opens" with your own generated name. It now shows a
      pulsing gold YOUR TURN and "open the bidding" (in pass the pad: "YOUR TURN, NAME").
    - The menu line "1s plain · SPOT ON on" was jargon. It now reads "no wild dice · SPOT ON
      allowed (call a bid exactly right)", and the custom stepper says "1s are just 1s".
    - "Bid sent…" floated over the rim when a local seat had no picker, although nothing had been
      sent. A pass-the-pad player now sees "NAME's turn: take the pad", and the autopilot shows
      nothing.
    - Already fixed on this branch: the idle opening (the hint strip over the picker) and the
      placeholder card (dice_preview.gd).
    - Not changed: the bid panel covers your cup's dice, but the same dice show in the YOUR DICE
      strip.

15. **3D dice pips merged into shapes** (the 6 read as two bars and the 4 as an X). This was a
    layout bug, not blur: the pip spots are laid out on a ±1 square, but the atlas scaled them
    by 0.62 around the centre. The 6's columns were 22 px apart with 33 px pips, so they
    overlapped. The pips now spread over the face (35 px apart, 29 px wide). Compare
    `test-output/pips_3.png` with `test-output/r_1920x1080_4.png`.
16. **Steam ids (64-bit):** every `PackedInt32Array` in Bluffline holds dice faces; ids travel as
    plain ints. `_steam_ids` in the rules test seats id 76561198012345679 and follows it through
    the state, its own dice, a bid and the bot takeover.

## Evidence looked at

- `test-output/r7_3.png`: a 1280×720 reveal with the count running.
- `test-output/r7_5.png` and `test-output/r7_6.png`: the new bid plate and the opening prompt.
- `test-output/r_1920x1080_4.png`: the verdict before its panel was resized.
- `test-output/r_2560x1080_4.png`: 8 seats, auto 4 dice.
- `test-output/r_1024x768_3.png`: 4:3 with wild 1s.
- `test-output/shake_3.png`: the new round banner.
- `test-output/a_open_1.png`: YOUR TURN on the opening bid; `test-output/a_home_1.png`: the menu rules line.
- `test-output/m_hotseat_1.png`: the name fields on the PASS THE PAD page.
- `test-output/m_howto_1.png`: HOW TO PLAY.
- `test-output/hub_*.png`: the hub card.
- Logs of every run were checked for SCRIPT ERROR, and none showed one after the fixes.

## Still open (needs real hands)

- **Is it fun across the table?** The model plays sensibly, but bluffing is a social game. It
  needs a couch session with 3-4 people to judge reading faces, the 40 s clock and the pace of
  the reveal.
- **Pass the pad with a real controller:** the dark screen between turns, peeking with A, and
  whether players can find the name fields.
- **Ultrawide:** a seat plate sits close to its cup. It is readable but tight.
- **Steam lobby:** not tested this round, only LAN and party over loopback.

## Round 3 (2026-12-20)

Brief: `docs/playtest/ROUND3.md`. Main merged at a1086cb (PROTOCOL 16, unchanged by Bluffline).

- **SkillLadder for QUICK GAME.**
  - Bots start at `SkillLadder.quick_skill("dice")`, re-read at every match, so a rematch picks
    up a new level.
  - The level shows on the QUICK GAME button ("EASY BOTS") and in the rules line under it. The
    podium feed says when it moves.
  - `SkillLadder.report` runs once a match. Only a quick table counts, with only you against
    bots: never a custom table, pass the pad, a table someone joined, or a party.
  - Measured with the sharp human model over 4 matches: easy (won), normal (won), hard (5th),
    hard (6th), then back to normal.
  - Rules-test checks: easy first, a win steps up, a custom table keeps its skill.
- **Ultrawide seat plates (round-2 leftover).**
  - Far-side plates now sit above their cups instead of on them. The constant is
    `DiceHud.PLATE_LIFT`.
  - At 8 seats the bid picker hid the two near-side plates. They now step aside, or above the
    picker when there is no room.
  - Checked at 2560×1080 (`test-output/uw_2.png`) and 1280×720 (`test-output/w8_1.png`).
- **The first 30 seconds.** `tests/dice_first_fun_test.gd` drives the real menus with key
  presses: start screen, BLUFFLINE card, QUICK GAME, then the human model at the table.
  - What I changed: a solo warm-up of 1 s (was 2 s), and you open a quick game's first round.
    Before, a random seat opened, so your first move could wait behind up to 5 bot turns.
  - Measured: the menu is up 0.1 s after the card. QUICK GAME is pressed at 0.9 s (a 0.8 s
    reaction). **Your first move is offered 5.0 s after the card** (3.5 s after the table opens:
    1 s warm-up, then the 2.4 s shake), in all 3 runs. The first reveal came at 10.9, 15.4 and
    25.4 s, depending on how long the first round goes around the table.
  - `[dice-first]` logs both moments in every game.
- **Robustness.**
  - **Solo, 10 real minutes**, human model on a quick table: 34 rounds, 0 ERROR lines, 0 leaks,
    0 bad moves.
  - **LAN**: host plus 3 bots. A joiner left mid-match after 49 s and a bot took their seat, dice
    and all. A late joiner came in mid-match and took that bot's seat. All three logs show
    0 ERROR lines and 0 leaks.
  - Because of the two-process limit, the two joiners were never at the table together.
- **Party return from the podium.**
  - The podium now has BACK TO THE PARTY for the host (B / Backspace), and LEAVE THE PARTY for
    members. The pause menu's last item uses the same label.
  - `party_test` with the table held on the podium (`--dice-podium=600 --dice-start=1
    --dice-speed=20`): the match ended, the host left from the podium, and the client came back
    to the party view. It passed; see `test-output/party_podium_1.png`.
- **Tests:** `dice_rules_test` 600 checks, all passed.

- **Audit 2** (`docs/playtest/audit2/bluffline.md`, run on main before round 3):
  - *The bid panel and rules strip covered your spilled dice.* While you bid, the YOUR DICE strip
    now sits beside the picker instead of under it. The picker and its rules line are about 66
    px lower, clear of the pile by your cup (`test-output/a2_1.png`).
  - *The history showed your generated name.* It now says "You", and the bid plate says "YOU
    BID". Pass the pad keeps the names.
  - *The top plate hid its cup.* A far-side plate pinned to the top edge now steps beside its
    cup, including during the reveal's camera push. It stops short of a neighbour's plate at 8
    seats (`test-output/a2_1.png` from the reveal run, `test-output/a8_1.png`).

### Still needs real hands

- Whether the ladder's steps feel right: do people who win once at easy enjoy normal?
- A couch session with 3-4 people: reading faces, the 40 s clock, the reveal's pace.
- Pass the pad with a real controller.
- A Steam lobby.

## Round 4 (audit 3, ROUND4.md)

- Reveal: "exactly the 3 bid" when the count equals the bid; "You"/"your" in the call and verdict lines.
- A loud stamp above the verdict when it was your call: YOU WIN THE CALL! (sting `dice_callwin`) or YOU LOSE A DIE / YOU'RE OUT.
- Podium: YOU WIN! on a gold plate with confetti and a room cheer (`dice_cheer`); a loss says how close (2nd: "SO CLOSE", the final duel's margin; 3rd+: cups outlasted). "YOU" on the podium, plates and history (pass the pad keeps names).
- History die faces 19 → 32 px, rows stop above the left plates; YOUR DICE tray shows "N left".
- Every callout (feed, hints, "is thinking", fast-forward) on a solid dark plate. One table theme (green felt), so there is no theme variety to check.
- First 30 s: in a quick game the easy bot after you calls LIAR on your opening bid 75% of the time, whatever the odds (a newcomer's opening is nearly always safe, so a cut-off at 0.92 fired only 1 game in 5). `dice_first_fun_test` × 6: your first move 4.0-4.1 s after QUICK GAME every time; first reveal 10.4-11.0 s when the bot calls (5 of 6), 22.6 s when it doesn't (before: 10-25 s, audit 3 13-20 s). `[dice-jolt]` logs each decision.
- Checked on screen (1280×720, `--dice-shots`): YOU WIN! podium with confetti (heads-up vs an easy bot, `--dice-human=2`), SO CLOSE! 2ND "won the final duel by a single die", YOU FINISHED 3RD "2 cups outlasted yours", call stamps both ways. The podium's banner is solid from its first frame, and the stats sit on two short lines so they no longer run into the next block. At 4 seats with 5 bids the history shows 4 rows, stopping above the left plate (`[dice-hud] history shows 4 of 5 bids`), and that plate's bid bubble moves below it.
- `dice_balance_test`: unchanged (newcomer/casual/sharp vs easy 28/41/58 % wins, vs normal 10/22/22 %, vs hard 1/1/9 %). Rules test 617 checks.
- `--dice-shots=<prefix>` saves screenshots at your turn, each verdict and the podium.

## Round 5 (audit 4, ROUND5.md)

- **How close, on a loss** (audit-4 #1): the podium plate says when you went out and by how much, and which call cost you it. "YOU FINISHED 3RD / out in round 10 of 11 · Pike, in 2nd, lasted just one round more / lost it on your LIAR on Pike's one 2: there was 1" (`test-output/r5/l720_podium_1.png`); 4th at 1600x900: "Nell, in 3rd, lasted just one round more / lost it on your bid of two 3s: there was only 1" (`l900_podium_4.png`). 2nd: "one die from the win: Sal had 1 left". The client notes each knock-out round and the reveal that put you out (no protocol change); a late joiner falls back to the old line.
- **One reveal plate, clear of the cups** (#2): the YOU stamp and the table's verdict are one plate. Your result is the headline ("YOU WIN THE CALL!" / "YOU LOSE A DIE"), the table's verdict its second line ("THE BID HOLDS · 3 fives on the table: exactly the 3 bid"). It is placed by a scan up the table's centre line from the bottom margin, avoiding every cup, die on the felt and seat plate: `s720_callwin_1.png` (6 seats), `e720_callwin_1.png` (8 seats), `s900_calllose_1.png`, `v900_calllose_2.png`.
- **Easy bots stop calling sure bids** (#3): an easy bot never calls LIAR on a bid that holds at least 85% from its own seat (odds without its noise); it raises. The quick game's opening call only happens when your opening holds under 70%. `dice_balance_test -- --bot-stats`, 240 matches of a person model vs 4 easy bots:

  | easy bot | LIAR calls | on bids holding ≥ 85 % | ≥ 95 % | newcomer / casual / sharp wins |
  |---|---|---|---|---|
  | before | 4410 | 1.6 % | 0.4 % | 28 / 41 / 58 % |
  | after | 4392 | 0.0 % | 0.0 % | 24 / 40 / 52 % |

  `dice_first_fun_test` ×5: first move 4.0-4.1 s, every opening safe (holds 0.81-0.99), none called, first reveal 11.7-21.6 s (audit 4: 14.1 s).
- Also from audit 4: "no threes on the table" for a count of 0 (#3 there); the centre bid plate is solid, so the table ring no longer shows through it (#5).
- Layout at 1280x720 and 1600x900: a plate under the bid history steps right of it (6+ seats at 720p, `l720_history_1.png`), and plates avoid the picker's full rules line (`e720_turn_2.png`). On the podium the ladder line moved from the top-right corner, where it clipped YOU WIN!, to the right below it (`f720_podium_2.png`, `v900_podium_2.png`).
- Exit: a `--verbose` quiet run of 19 rounds to the podium (`v900.log`) and an 8-seat run (`e720.log`) show no "ObjectDB instances leaked" and no "resources still in use"; only the engine's 48 "Orphan StringName" lines.
- Still for a human: whether the reveal plate in the bottom margin reads as the moment (it is lower than before), and whether the easy bots now feel too tame in the first minute.

