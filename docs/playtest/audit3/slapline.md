# Slapline (card slapping): audit 3

Shots: `shots/m_slap_1.png`, `shots/h_slap_1.png`, `shots/slap_q_*` (3 easy bots, autopilot, 1-minute clock), `shots/slap_h_*` (3 easy bots and the newcomer human model, `--slap-human=0`). Logs: `logs/slap_*.log` (clean).

## Newcomer read
- The card and menu say exactly what to do. PLAY · EASY BOTS, and "they get harder when you win, easier after two losses".
- How to Play leads with picture examples (JACK, PAIR, SANDWICH, NOT A JACK, NOT A PAIR) and then 4 bullets. It now fits the panel.
- In game, the SLAP ON panel (top left) repeats the three patterns with pictures, the line under it says what a wrong slap costs, and your stack is labelled YOU with a SPACE cap (slap_h_2).

## Audit-2 issues
1. How to Play overflows the panel: **fixed** (h_slap_1).
2. The slap-result line was unverified: **verified, and it's good.** "You take 4 · in 0.53 s · by 12 ms!" under a big JACK!, with a "+4" pop by your stack (slap_q_2/3). Wrong slaps get a WRONG! and a reason in the feed ("Bodhi slapped wrong: a queen is not a jack").
3. The sudden-death box is always on screen: **fixed.** It appears only in sudden death ("SUDDEN DEATH · NEXT CUT 13 · PILE 20"), and the wrong-slap line turns red ("2 cards under the pile", slap_h_5).
4. Your stack labelled with your generated name: **fixed** ("YOU").

## New findings
1. **Easy bots let a lot go.** With the newcomer model at the table there were 70 flips but only 8 takes, with 19 late slaps (`slap_h.log`), and the feed shows three "Nobody slapped" in a row (pair 10 10, sandwich J 3 J, sandwich 3 J 3; slap_h_5). Piles grow to 20 cards, so the first take is a big swing. That's fine for learning, but the early minute can feel quiet if nobody at the table is quick (low).
2. **The take line covers the NEXT label** over your stack, and the WRONG! hand at the top seat is cut by the screen edge (slap_q_2) (cosmetic).
3. The pile is about 220 px tall at 1600x900, and the top card's rank is large. It reads well even from a distance (positive).

## Fun check
This is the fastest "get it" in the collection: cards flip on their own, you only press one key, and the first take or wrong slap comes within seconds with a loud, clear result line. Perfect party energy, and the rules are always on screen. Ready.

**Group fun: 9/10.**
