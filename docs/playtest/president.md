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

# Round 3 (2026-12-20, main a1086cb)

## Hard bots
The brief suggested card tracking that accounts for the swapped cards.
- **What changed:** the round keeps each swap (`PresRound.swapped`). `known_to(seat)` tells each
  side of a swap which of its cards the other still holds. The Scum knows the President has its
  best cards; the President knows what it gave back. A played card drops out (it is face up
  anyway). The Monte Carlo guesses place those cards first. A rules test covers it (`_known`).
- **What it measured:** nothing outside the noise.
  - 300 matches at 4 seats, hard vs normal: 2.05 with swap memory, 2.07 without (the noise is
    about ±0.05).
  - 400 matches on the tuned bot: 2.14 with, 2.11 without.
  - Two known cards, often played early, don't change a round.
- **The Monte Carlo look-ahead adds nothing either.** Heuristics alone (`rollouts:0`) score
  2.05, 30 rollouts 2.05-2.07, and 100 rollouts 2.09. It stays in (it costs a few ms a
  decision) but is not where the strength is.
- **What worked: tuning the hard bot's habits.**
  - Heuristic ladders take about 1 s per 300 matches, so I could search them: coordinate
    descent, 2000 matches per setting, 2 passes.
  - The search found three changes. Hard now (a) all but never breaks a set (`w_break` 3.5 → 7).
    (b) It holds a non-boss ace or two while it has more than 8 cards, not 6. (c) It no longer
    passes to keep a high set whole (`keep_rank` 8 → 13).
  - Tried and rejected: leading low sets before singles (2.13 → 2.05), and a reigning President
    who spends high cards sooner to avoid dethroning (2.11-2.13).

  | seats | hard vs normal, old habits | new habits |
  |---|---|---|
  | 3 | 2.05 - 1.95 | **2.28 - 1.72** |
  | 4 | 2.05 - 1.95 | **2.14 - 1.86** |
  | 5 | 2.00 - 2.00 | **2.04 - 1.96** |
  | 8 | 1.98 - 2.02 | 1.99 - 2.01 |

  Normal vs easy at 4 seats: 2.36 - 1.64. At 8 seats the four Citizens all score 2, so the
  points barely reward skill and hard and normal tie. The values are named in
  `pres_bot.gd` (w_break, hold_high, keep_rank) and can be tried with
  `tests/president_ladder.gd -- --pair=2,1 --set=rollouts:0,w_break:7`.

## The 8-seat wait after going out
Once every human is out (and someone is watching), the host plays the round out 2.5× faster:
bot thinking and the trick-clear and out pauses. The tuning constant is
`PresConfig.fast_finish`; `--pres-fast-finish=1` turns it off.
- Measured: 5 bots took 23.7 s to finish without it; 6 bots took 10.2 s with it. The worst wait
  drops from about 35 s to about 14 s.
- The YOU'RE OUT panel says "bots finish it, fast ▸▸".

## Quick play and SkillLadder
- QUICK GAME (not in a party) sets `PresConfig.quick`, and bots then take
  `SkillLadder.quick_skill("president")`. The menu line reads "QUICK GAME: EASY BOTS (they get
  tougher as you win)".
- A finished quick match against bots only calls `SkillLadder.report` once, for the local
  player: a win means 1st in the standings. It never reports in custom, LAN-with-people or
  party games.
- The results screen says "Quick play · next match against NORMAL BOTS". A rematch re-reads the
  level.
- Checked headless (`--pres-quick`, 1-round matches: one report per match, no reports without
  the flag) and in screenshots (`r3menu_1`, `r3res_1`).

## The first 30 seconds
Measured from the menu opening, with a 1.5 s pause as a person finds QUICK GAME:
- the table opens 0.15 s after the click;
- with a bot driving the local seat, your first play lands 4.9 s after the table opens; a
  person's 2.6 s average turn makes it about 6.5 s.
- Total from clicking the start-screen card: about 8-10 s.
- Before: 6.3-11.3 s at the table alone. After: 4.0-7.0 s (6 seeds).
- Cuts:
  - the solo warm-up 2.0 → 0.6 s;
  - the deal 2.4 → 1.8 s (the animation takes 1.63 s);
  - bots think at 0.55× until the first human play (`FIRST_TRICK_THINK`).
- The first fun moment is your first cards slapping onto the pile.

## Robustness
- **Solo:** 10 minutes, 8 seats, `--verbose`. 7 rounds, 0 SCRIPT ERROR / ERROR lines,
  0 rejected, 0 timeouts, no leaked instances. The only noise is the engine's
  "Orphan StringName" lines at exit in verbose mode.
- **LAN:** a host, a joiner that leaves mid-round 2 (its seat goes to a bot) and a late joiner
  that takes a bot's seat mid-match and leaves in round 3. 0 errors, 0 rejected, 0 dropped.
  The two clients ran one after the other to keep to two Godot processes.
- **Party:** `party_test` with president + keep passed (everyone in after 0.2 s; the host
  leaves; client scenes ok). In a party, the results line says "ESC / START: back to the party"
  for the host, and the pause menu's button takes everyone back.
- **Also fixed:** the previous match's log carried over into a new match's deal; it is now
  cleared.

## Still needs real hands
- Whether the tuned hard bot *feels* harder to a person.
- Whether 2.5× bots-only play is readable or too fast to follow (`PresConfig.fast_finish`).
- Mouse play, real pads, and how dethroning feels.

## Audit 2 (main 5bad114): fixes
- **Played cards covered the player's face.**
  - Before: plays, the dethroned President's spilled cards and the swap showcases all started
    (or ended) at the seat's center, under its face and name.
  - Now they start and end off the plate's edge, toward the pile (`_launch_from`).
- **"TAXES!" was olive on felt.**
  - Now: a warm orange (`TAX_COL`).
  - Both swap captions sit on dark plates, like the banners (screenshot `r3sw_7`).
- **How to Play overflowed at 1600x900.**
  - The text is tighter and now fits with room to spare (`r3howto.png`).
  - The page scrolls if a smaller window can't fit it.
  - The swap row now matches the controls: ENTER / A gives the picked cards.
- **The play log faded into the room** (audit 1, still open).
  - It now has a backing panel sized to its lines.
  - Seat colours are lightened a quarter toward white.
- **Card lists say "two aces"** instead of "an A and an A".

## Round 4 (audit 3)

Fixed:
- The PLAY button no longer says "wait: your turn" in the pause before your own lead; it shows the keys.
- The swap captions (TAXES! / A GIFT) sit under the cards on solid plates, so the top seat's face and name stay clear. Callouts don't show while a swap showcase is up, and every callout plate is solid (alpha 0.97, thicker edge).
- Play log: each line has its own dark strip and keeps out of the seats (`_seat_zone` / `_feed_room`). It shrinks the text to 12 px, then shortens it ("5 passed", "…"). Before this, the log covered Mabel's plate at 8 seats.
- Speech bubbles: a bubble that would cover the scoreboard sits beside the face. Bubbles on the upper-left seats lean right, off the log.
- Win moment:
  - "YOU WIN THE ROUND!" with confetti and the fanfare (others: "X WINS THE ROUND").
  - The round-end panel opens with "YOU WIN ROUND n!" / "X WINS ROUND n" and a line on the match ("Match: 2 points behind Rosa · 1 round left").
  - Match results: confetti and an extra fanfare when you win. The line under the headline says "1ST · by N points over X" or "You finished 2nd · 1 point behind Greta · so close!".
- New host log lines measure how soon something happens to you: the first time a bot beats a person's play, and the first trick a person takes.

First 30 s against EASY bots (quick game: 5 seats, speed 1, autopilot seat, 6 seeds): first human play 3.3-5.1 s after the table opened. In 6 of 6 seeds a bot beat your play within 3.9-8.6 s. You took a trick at 6.0 / 20.0 / 23.4 s in 3 of 6 seeds. Easy bots are already active (they beat with the cheapest card 90% of the time), so they weren't changed.

Finished after the usage limit (screenshots at 1600x900, all looked at):
- **PLAY button in the lead pause:** shows "ENTER / SPACE / click" (dimmed) under YOUR LEAD, not "wait: your turn" (`r4p_1`, `r4p_2`; seed 31, 4 seats).
- **Round-end panel:** "YOU WIN ROUND 1!" over the standings, with "Match: you lead by 1 point · 1 round left" in gold (`r4p_8`).
- **YOU WIN match:** "YOU WIN THE MATCH!", "1ST · by 1 point over Wanda", confetti (`r4w_28`). A loss reads "You finished 2nd · 1 point behind Greta · so close!" (`r4a6_7`).
- **YOU WIN THE ROUND!:** with the bots-only fast finish, the next "X is out" pushed it off the table in under 2 s (`r4p_6`). Callouts now take a priority, and the round win outranks the minor ones. It is still up 1.6 s later while play goes on (`r4win_round`).
- **6-seat play log:** after the margin change, all 7 lines are readable at 12-15 px with nothing cut off. Otto's PASS bubble leans off the log, Ingrid's LAST CARD! is clear of it, and Lola's bubble sits beside her face, off the scoreboard (`r4l6_4`, `r4l6_7`).
- **"You …" in the play log:** kept as a sentence start; seats, scoreboard, results and banners say YOU.
- **Variety on first look:** the deal and the bots' names change every launch. There is one table theme (felt), and every callout sits on a solid plate on it.
- `president_rules_test`: all passed. A 2-round solo quick game: 0 ERROR lines.

## Round 5 (audit 4)

Main merged at e3c6c2b (PROTOCOL 17). Every windowed run went through `tools/godot_quiet.sh`.

1. **Loss feedback on screen** (audit-4 top issue 1): the auditor's autopilot won every match, so they never saw it. Seed 3 loses:
   - 1600x900, 6 seats: "GRETA WINS THE MATCH · You finished 2nd · 1 point behind Greta · so close!" (`test-output/r5loss_2.png`).
   - 1280x720, 8 seats: "FELIX WINS THE MATCH · You finished 6th · 2 points behind Felix · so close!" (`test-output/r5_720_6.png`).
   - The round-end table shows how the match stands either way ("Match: N points behind X").
2. **Trick clear** (top issue 2): while a trick's cards sweep to the winner, the "X leads" text and the rank strip are hidden. The "Nothing in your hand beats that: passed for you" hint ends when the trick clears. Screenshots 0.18 s into a clear: `r5clear_1.png` / `r5clear_2.png` (8 seats, 1280x720); the same at 1600x900, 6 seats, was looked at too.
3. **Match length** (top issue 3): QUICK GAME (solo or a party) now plays `PresConfig.QUICK_ROUNDS` = 3. CUSTOM GAME keeps its 3/5/7 stepper, and an explicit `--pres-rounds` wins. Menu text and README updated.
   - Before, 5 rounds: 357 s and 361 s from the table opening (5 seats, autopilot, real speed).
   - After, 3 rounds: 195 s (seed 41) and 235 s (seed 42, windowed `--verbose`).
   - With a person's slower turns, that is about 4-4.5 minutes; audit 4 measured 7-8 for 5 rounds.
   - Bot think time and trick clears are unchanged: faster bots would be harder to follow.

Also from audit 4:
- The QUICK GAME button now carries its bot level ("EASY BOTS", from the SkillLadder) (`r5m720_1.png`).
- The podium footer sits 24 px above the bottom edge (it was 8). Seats 4-8 show in two columns, with YOU in gold, so 8 seats clear the REMATCH button.
- Play-log lines that don't fit beside the seats switch to a short form ("Wanda: Q Q", "Lola → you: 3 8 back") before shrinking. No more "a pair of quee…".

Checks:
- 1600x900 and 1280x720 at 6 and 8 seats: no cut text, and no plate over a live seat or the pile.
- `president_rules_test` all passed.
- The `--verbose` windowed run (`r5verbose42.log`, a 3-round match plus a rematch round, 300 s) quit with 0 "leaked", 0 "still in use", 0 ERROR and 0 rejected. Only the engine's usual "Orphan StringName" lines at exit.
