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
