# Bluffline (liar's dice): audit 3

Shots: `shots/m_dice_1.png`, `shots/h_dice_1.png`, `shots/dice_h_*` (QUICK GAME, a newcomer model plays your seat, `--dice-human=0`), `shots/dice_q_*` (QUICK GAME, autopilot at a 3 s pace). Logs: `logs/dice_*.log` (clean). `[dice-first]`: your first move 3.7 s after the table opened, first reveal at 20.3 s (newcomer) / 13.4 s (autopilot).

## Newcomer read
- The menu explains the game in one paragraph, including the "four 5s" example. The QUICK GAME button carries EASY BOTS. How to Play is a key table plus 7 short bullets, ending in a rule of thumb ("one die in six shows any face").
- In game, the opener is ideal: "YOUR TURN / open the bidding", a one-line coach above the bid panel ("You open: how many of one face are under ALL the cups? Count yours, guess the rest."), and "you hold 2 of them · 20 dice in play" (dice_h_2).

## Audit-2 issues
1. The bid panel and rules strip cover your spilled dice: **fixed.** Your dice spill above the panel, and YOUR DICE is its own tray with the bid face highlighted ("2 of 4s", dice_h_2).
2. History shows your generated name, not "You": **fixed** ("You 2 ×", "You 3 ×", dice_h_4).
3. The top plate hides that player's cup: **fixed.** Amos's plate sits beside the top cup (dice_h_2).

## New findings
1. **The reveal is the best feedback in the collection.** "THE BID HOLDS · 4 ones on the table: more than the 3 bid · Vic called LIAR and was wrong: loses a die", with the counted dice numbered 1-4 and glowing on the felt (dice_h_4). "LIAR! · Mags calls LIAR on Old Tam's four 3s" (dice_q_6) is just as clear.
2. **The bid history uses about 16 px die faces** (THIS ROUND list, top left). They're readable at a desk but not across a room (low).
3. "more than the 3 bid" should read "at least the 3 bid" when the count equals the bid (wording, low; I didn't see that case).
4. Your own plate disappears while the cups shake (dice_h_5); you only see YOUR DICE. Fine, but your remaining dice count shows only on the plate (cosmetic).

## Fun check
The first move is 4 s in and the first reveal is about 20 s in, with a clear win/lose line every round and dice counts that go down in front of everyone. Real bluffing tension among friends. Ready.

**Group fun: 9/10.**
