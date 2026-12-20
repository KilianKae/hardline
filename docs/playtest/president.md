# Crownline playtest log (round 2)

Review of Crownline (`scripts/president/`) after the merge into main (62bc823), 2026-12-20.
Goal from the brief: fun, makes sense, playable by a human. The machine ran 50-77 load average
through most of this (14 sessions in parallel), so wall-clock timings below come from the
host's own clock or the game clock, not from screenshots.

## How it was tested

- **Human model** (`tests/president_human.gd` + `_driver.gd`, new). It plays whole 5-round
  matches only through `Input.parse_input_event`: keys, pad buttons, D-pad and stick flicks.
  - It thinks for 1.2-3.5 s and holds keys 70-110 ms with 80-250 ms between them.
  - It plays a beginner's strategy: lowest play that beats the pile, holds aces and twos early,
    gives the pre-picked cards.
  - It logs every key that did not change the screen as expected.
  - 18 matches: easy / normal / hard bots × keyboard / pad × 3, 5 and 8 seats, at the 15 s clock.
  - Re-run on the fixes: keyboard with an Enter probe in the swap, and pad.
- **First-time player**: a fresh agent given only the start-screen card and How to Play read
  15 screenshots of a 2-round match and said what it understood and where it got lost.
- **Bot ladder** (`tests/president_ladder.gd`): alternating-seat matches between skill levels.
- **Snowball check**: 300 bot matches per setting (one easy bot among normals). It measured how
  often the Scum stays Scum, how a weak player scores, and how often the lead changes.
- **Party**: `tests/party_test.gd` on ports 24822/24828.
  - Crownline alone, and Crownline in a party with Keepline in both orders.
  - It checks that everyone follows the host in, back out to the party view, and that a member
    leaving through the hook drops out alone.
- **LAN**: host + `--bot` joiner on 24820/24829 (joiner President 3 times, gives gifts, leaves;
  a bot takes the seat; rejected 0, dropped 0).
- **Windowed screenshots** (all looked at):
  - menu pages (home, custom, join, how to play);
  - the start-screen card in the real hub;
  - play, swap, gift, dethroning, round end, results.

## Findings (before) and fixes

1. **The swap's Enter did the opposite of what you'd expect** (human model, 4 of 4 tries).
   - The hint said "ENTER pick, G give". Enter toggled the card under an invisible cursor (the
     lowest card, often a pre-pick), so the picks broke.
   - The GIVE button showed "Y / G" on a keyboard, and Y did nothing.
   - *Fix:* the cursor stays hidden until you move it, so Enter / A gives the pre-picked cards.
     Y works too. The hint says "Picked for you: ENTER gives them".
   - Re-test: "Enter sent the gift" in 3.2 s with 1 key, 0 anomalies.
2. **One stick flick moved the cursor 2-5 groups** (4 of 5 pad runs), because every motion sample
   counted as a press. *Fix:* the stick steps once per push, with hysteresis. Re-test: 1 group.
3. **Pad B did not close the pause menu.** Fixed.
4. **Snowball: a beginner who lands Scum stays Scum.**
   - Human model, places by round: 5,5,5,5,5 against normal bots; 3,3,3,3,3 at 3 seats against
     hard bots. Skill mattered less than round 1.
   - *Fix:* **dethroning**, a traditional rule, on by default. If anyone but the President goes
     out first, the President drops their cards and finishes last.

   | seats | Scum stays Scum | easy bot pts/round | easy bot bottom-two all match | lead changes/match |
   |---|---|---|---|---|
   | 4 classic → dethrone | 42% → 22% | 1.34 → 1.56 | 36% → 21% | 0.67 → 1.26 |
   | 5 classic → dethrone | 30% → 16% | 1.50 → 1.61 | 16% → 8% | 0.75 → 1.27 |
   | 8 classic → dethrone | 16% → 6% | 1.63 → 1.73 | 1% → 2% | 0.95 → 1.83 |

   - It also makes the best moment in the game: "ROSA IS DETHRONED!", the cards spill and the
     crown turns into a dunce cap. A rules test covers it (`_dethrone`).
5. **Whose turn is it, and can I act?** (first-time player's top complaint).
   - PLAY/PASS looked the same on your turn and on others'.
   - Going out yourself was invisible: no banner, and dead buttons stayed on screen.
   - *Fix:*
     - While you wait, PLAY reads "wait: Rosa's turn".
     - Going out gives "YOU'RE OUT 1ST! +4 points this round" and a YOU'RE OUT panel in place of
       the buttons ("DETHRONED · you finish last" if that's how).
     - Your own automatic pass says "Nothing in your hand beats that: passed for you". It used to
       show for 0.22 s.
6. **The log hid passes and faded fast**, so a pair of jacks followed by a lone 5 made no sense.
   *Fix:* passes merge into one grey line per trick ("Hugo, You, Moe passed"). Every swapped
   card is logged ("Otto gave you a K and an A", "You gave back a 3 and a 9"), plays read
   "You: …", and lines last 12 s.
7. **What beats what?**
   - *Fix:* a rank ladder under the pile, "low 3 4 … A 2 high". Ranks that beat the top card are
     gold, the top card is boxed, and green dots (with a legend) mark ranks you can play.
   - How to Play gains an example ("on a pair of 9s you need a pair of 10s or better").
   - The first ladder showed dots for every rank you held. The first-time player read them as
     "playable" (a 4 dotted on an 8), so the dots now mean "you can play this".
8. **Swap explanation.**
   - The banner now says "YOU give Otto back ANY 2 cards (your worst, usually)" over
     "CARD SWAP · 9 s".
   - Received cards glow blue for the whole swap.
   - The banner was moved off the showcase caption it overlapped.
9. **Screens.**
   - The Scum headline overlapped "X is out 4th" and the top name plates, and called you by your
     name. It now clears other callouts, says YOU, and is sized to fit between the plates.
   - The podium's 1st place was shorter than 2nd (heights indexed by rank, not podium spot).
   - Pile cards showed through the round-end panel and the results.
   - Countdowns lacked units ("first deal in 1"). Round end now says "Next round in 4 s ·
     ENTER: ready / then the Scum gives the President their 2 best cards, and gets 2 back".
   - Results say a new match deals itself and ESC leaves.
   - The score list says YOU, and the menu's back button says ALL GAMES.
10. **Hand of 13.** The set under the cursor fans out (50 px instead of 34) and the hand slides
    instead of jumping. Corner indexes stay readable at 3 seats (17-18 cards).
11. **Own play drawn twice; "You leads"**: fixed.
12. **Party.**
    - QUICK GAME in a party hosts for the party; it used to try to join another LAN table, which
      would have dropped the party.
    - Join and cancel refuse to drop a party.
    - The pause button reads BACK TO THE PARTY / LEAVE THE PARTY.
    - `party_test`: passed for president alone (everyone in after 0.2 s), president + keep
      (0.5 s) and keep + president (0.6 s).
    - The same game twice in a row fails the test for every game (Keepline too): a test quirk.
13. **Start-screen picture.**
    - `pres_preview.gd` shows a pair of 7s, then Ks, then 2s slapped down between a smug
      President and a sweating Scum, then swept.
    - `GamePreview` did not load a registry entry's `preview` script even though `games.gd`
      documents it. I added a 6-line loader there (the one shared-file change besides my own
      entries).

14. **First-time audit of main (docs/playtest/audit/crownline.md).**
    - The "X IS OUT FIRST!" banner overprinted the top seats' names and the pile card. Banners now
      sit on their own dark plate, sized to fit between the top name plates (400 px of text at
      most). One shows at a time; the "You lead" placeholder hides behind it.
    - The bot names were titles (Mayor, Count, Senator, Bishop…) in a game whose words are
      President / Vice / Scum, and "Count to play" read as an instruction. They are now plain
      first names: Rosa, Otto, Mabel, Hugo, Greta, Felix, Wanda, Bruno, Pip, Lola, Ingrid, Moe.
    - The hand fan overlapped even with room to spare. Spare width now pulls the sets apart
      (no overlap between sets) and then loosens cards within a set. At 4 seats (13 cards, 1600
      px) every card is fully seen; at 3 seats (17-18) the sets still overlap but every index
      reads (screenshots `fan4_2`, `fan3_2`).
    - On a bot-driven or held turn of my own seat, PLAY read "wait: Player714's turn". It now
      says "your turn".

## Pace and the turn timer

Human model, 5 rounds per match, default 15 s clock:

- **Turn time:** 2.4-2.8 s on average, 5.0 s at worst, so a third of the clock at most.
  0 timeouts in 20 matches. 1.0-1.3 key presses per turn, because the pre-picked play is
  usually right.
- **Round length:** 66-80 s at 3 seats, 85-100 s at 5 seats, 93-108 s at 8 seats.
- **Waiting:** at 5 seats you wait 34-56 s per round while holding cards against 22-28 s of your
  own turns. At 8 seats you also wait up to 35 s after going out.
- **Between rounds:** 23 s → about 19 s. Swap showcases 2.5 → 2.0 s each, bots hand back in
  0.8-1.8 s, round end 7.5 → 6.5 s and skippable once every human is ready.

The 15 s default stays: it is generous for a model at beginner speed and leaves room for a real
first-timer. 8 s ("Fast") suits players who know the game.

## Still rough / needs real hands

- Mouse play (click, double-click, wheel) was not driven by the human model.
- The model thinks at a fixed beginner speed; real first-timers will be slower and will misread
  things we didn't predict.
- At 8 seats, sitting out after going out early (up to 35 s) is the longest dead time. A
  spectator taunt row helps a little.
- **Hard vs normal bots: not fixed.** The hard bot still beats normal only 2.11-1.89 points per
  round (4 seats, 300 matches); the rules test gives hard 3048 vs easy 1752 and normal 2933 vs
  easy 1867.
  - A subagent tried retuning the Monte Carlo look-ahead (trust, slope, rollouts, a better
    opponent model). Heuristics alone reached 2.03-2.05 vs 1.95-1.97, and pure Monte Carlo at
    depth 0 did worse than normal (1.84).
  - The lever looks like the opponent model in the play-outs, not the search. The bots play
    from a hand guess that ignores the swaps, so the President "forgets" the 2 best cards the
    Scum gave.
  - The unfinished patch is in the shared notes folder (`crownline-hard-bot-wip.patch`), not
    on the branch.
