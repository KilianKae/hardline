# Bluffline (liar's dice): audit 4 (main @ b1f8d5c)

Shots: `shots/dice_m_1.png` (menu), `shots/dice_how_1.png` (How to Play), `shots/dice_q_*` (QUICK GAME, `--dice-quick`, newcomer model `--dice-human=0`, 3 easy bots, 5 dice: `dice_q_t_1..4` timed, `dice_q_turn_*`, `dice_q_callwin_*`, `dice_q_calllose_1`), `shots/dice_e_*` (QUICK GAME, casual model `--dice-human=1`, `--dice-start=2`, two full matches: a win then a 4th, `dice_e_podium_1..4`, `dice_e_history_1`, `dice_e_verdict_*`). Logs: `logs/dice_*.log`: no ERROR / SCRIPT ERROR / leak / ObjectDB / RID lines; `[dice-summary] … leaks 0 dropped 0`.

Timing (`[dice-first]`): your first move 6.2 s after the table opened, first reveal at 14.1 s, first verdict at 19.3 s ("you won the call"). Two short matches (2 dice each): 2.2 min and 1.4 min at the table.

## Newcomer read
- The menu paragraph explains the whole game with the "four 5s" example. QUICK GAME carries EASY BOTS, and the line under the bots stepper says they step up when you win.
- How to Play is a key table plus 7 bullets. It fits, but it's dense. The in-game coach line ("You open: how many of one face are under ALL the cups? Count yours, guess the rest.") is what a newcomer will actually read.
- In game: "YOUR TURN / open the bidding" in the centre ring, YOUR DICE tray with the matching faces framed, "you hold 2 of them · 20 dice in play", and a 40 s bar (dice_q_turn_1).

## Audit-3 issues
1. Bid-history die faces about 16 px: **fixed.** The THIS ROUND list now has about 36 px faces and big counts, one row per bid, with the latest framed in the bidder's colour (dice_e_history_1, dice_q_calllose_1).
2. "more than the 3 bid" for an exact count: **fixed in code, not seen on screen.** `dice_hud.gd:755` now says "exactly the N bid" when the count equals the bid. The verdicts I captured were all "more than" with a higher count, which is correct (dice_q_callwin_1).
3. Your dice count hidden while the cups shake: **fixed.** The YOUR DICE tray says "5 left" / "2 left" (dice_q_turn_1, dice_e_history_1).

## Round 4 asks
- **YOU naming:** yes. History says "You", your plate says YOU, and the podium puts YOU on the step and "4th YOU" under it.
- **Loud win / how-close:** yes. Every reveal has a solid headline plate in your terms: "YOU WIN THE CALL! YOUR BID HOLDS" (dice_q_callwin_1), "YOU LOSE A DIE" over "CAUGHT BLUFFING · only 1 two on the table, the bid was 5 · You bid too high" (dice_q_calllose_1). The match ends on a gold-framed "YOU WIN!" with "1ST of 4 · the last cup with dice under it · 2 dice left", confetti and a ladder line ("You beat the table: the next game has normal bots", dice_e_podium_2). A loss: "SAL WINS / YOU FINISHED 4TH · 3 cups outlasted yours" (dice_e_podium_4).
- **Solid plates:** every callout I saw is on a dark solid plate.
- **Exciting within 10 s:** you're bidding at 6 s and the first reveal is at 14 s. Yes.
- **Varied first look:** n/a (one table), but seat names and colours change.

## New findings
1. **The "how close" line on a loss is weak** (low). "3 cups outlasted yours" for 4th is just your place restated. Other games say *how* close ("0.17 s behind", "0.1 m short"). Something like "out in round 5 of 14" or "Sal had 1 die left" would sting more (dice_e_podium_4).
2. **The two-plate reveal stacks over the side cups** (low). "YOU WIN THE CALL! YOUR BID HOLDS" (top plate, about 850 px wide) plus "THE BID HOLDS" (centre) cover the tops of the left and right cups and crowd the top seat's counted dice, at the moment you want to see the counted dice. The two headlines also say the same thing twice (dice_q_callwin_1).
3. **"only 0 sixes on the table"** reads oddly; "no sixes" would be plain (cosmetic, dice_e_verdict_1).
4. **Easy bots make baffling calls**: Sal called LIAR on an opening bid of "1 one" with 20 dice in play (dice_q_callwin_1). It's a gift to the newcomer, but a group will laugh at the bot, not with it (low).
5. The "SAL BIDS" centre plate overprints the gold table ring through its bottom line ("8 dice in play", dice_e_history_1) (cosmetic).
6. The podium rises with names briefly floating over empty bars (dice_e_podium_3, a 0.35 s frame); fine in motion.

## Fun check
Still the best social game here: you're deciding something within 6 s, every reveal now shouts what it meant for YOU, and the podium has a real YOU WIN! moment and a ladder line that tells you why to play again. Matches with 5 dice and 4 players take 3-4 minutes, which suits a group.

**Group fun: 9/10 (audit 3: 9, no change).** The fixes were all polish on an already strong loop; the loss line is the one feedback beat that's still flat.

## Top 3 open issues
1. The loss line doesn't say how close you came (low; dice_e_podium_4).
2. The double reveal plates cover the side cups and say the same thing twice (low; dice_q_callwin_1).
3. Easy bots make silly LIAR calls on trivially true bids (low; dice_q_callwin_1).
