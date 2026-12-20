# Slapline (card slapping): audit 4 (main @ b1f8d5c)

Shots: `shots/slap_m_1.png` (menu), `shots/slap_how_1.png` (How to Play), `shots/slap_h_1..7` (newcomer model `--slap-human=0`, 3 easy bots, 1-minute clock, 5-100 s), `shots/slap_q_1..6` (autopilot, easy bots), `shots/slap_w_1..5`, `shots/slap_l_1..5` (110-170 s), `shots/slapr/w_*.png` (autopilot win, a shot every 3 s from 112 s; podium in `w_7`), `shots/slapr/l_*.png` (casual model vs normal bots, a 4th place; podium in `l_6`). Crop: `z_slap_final.png`.

Logs: `logs/slap_*.log`. **One exit leak:** `logs/slap_w.log` ends with "2 ObjectDB instances were leaked at exit" and "ERROR: 1 resources still in use at exit". It came from a windowed autopilot run that quit at 180 s during game 2. The same setup in `slap_w2.log` and the other five runs quit clean, so it's intermittent.

Pace: newcomer model, 89 flips → 17 takes and 9 wrong slaps (audit 3: 70 flips, 8 takes). A 1-minute game ends at about 123-132 s including sudden death. The podium shows for about 12 s, then a rematch.

## Newcomer read
- The menu paragraph says the whole game in three sentences. PLAY · EASY BOTS, and "they get harder when you win, easier after two losses".
- How to Play leads with five picture tiles (JACK!, PAIR!, SANDWICH!, NOT A JACK, NOT A PAIR) and four bullets. It fits (slap_how_1).
- In game the SLAP ON panel repeats the patterns with pictures. Your stack says YOU with a SPACE cap.

## Audit-3 issues
1. Easy bots let lots go (quiet first minute): **fixed.** Takes roughly doubled (17 in 89 flips). A JACK take and two wrong slaps happened before 20 s (slap_h_3), and the feed always has something ("Ziggy slapped wrong: a lone 10: no pattern", slap_h_2).
2. The take line covers NEXT, and the WRONG! hand is clipped at the top: **partly fixed.** The take line now sits below the pile, clear of NEXT. But the "+1" pop now lands on the next player's NEXT label ("+1" over "NEXT" at Ziggy, slap_h_3). The top seat's slap hand still runs off the top edge (slapr/w_6).

## Round 4 asks
- **YOU naming:** yes. The plate, the take line ("You take 8 · in 0.46 s · by 31 ms! · WINS THE GAME!"), the podium and the stats table (YOU in red) all use it.
- **Loud win / how-close:** the best in the collection. On a win: rays, a crown, "YOU WIN! · 1st of 4 · 15 piles · best 0.34 s" (slapr/w_7). On a loss: "HUGO WINS! · You were 4th of 4 · out 42 s before the end · 2 piles", plus a full stats table (slapr/l_6). On each take you lost: "Ziggy takes 1 · in 0.86 s · you: 11 ms behind" (slap_h_3).
- **Solid plates:** the take line, the feed and the sudden-death box are all on dark plates.
- **Exciting within 10 s:** cards flip from second 1. Wrong slaps start at about 5 s and the first take comes by 20 s.
- **Varied first look:** n/a (one table; bot names vary).

## New findings
1. **"NEXT PILE WINS" is clipped to "NEXT PILE WI"** in the FINAL SLAP box (medium-low; slap_w_2, crop `z_slap_final.png`). It's the most important line at the most tense moment of the game (`slap_hud.gd:171`; the text doesn't fit the 280 px box at that font).
2. **An intermittent exit leak** (2 ObjectDB, 1 resource) in one of seven runs (low, team-side only; `logs/slap_w.log`).
3. **Your own slap hand covers your plate and card count** for about half a second on every slap (slap_h_3: "YOU 32" hidden under the red hand; slapr/w_6: "YO…91"). The top seat's BEATEN stamp is under its own hand (low).
4. **The big callouts cover the pile.** SANDWICH! is about 780 px wide and sits over the pile and the left seat's CUT stamp (slap_h_6). The counted cards are re-drawn below it, so the pattern still reads. It's loud, and it's meant to be, but the pile itself is hidden for that beat (cosmetic).
5. The podium's dimmed table bleeds through: your face-down stack shows between the stats columns, and the ghost "Hugo 2nd" plate sits behind the YOU name (slapr/w_7) (cosmetic).

## Fun check
Still the fastest "get it" in the set: one key, rules always on screen, and every take tells you who won it and by how many ms. The podium is now a real event (YOU WIN! with rays, or "out 42 s before the end"), and it rolls into a rematch in 12 s. Easy bots now slap enough to keep the first minute lively.

**Group fun: 9/10 (audit 3: 9, no change).** It was already top; the quiet-start fix and the podium make it airtight, and only the clipped FINAL SLAP line stops a 10.

## Top 3 open issues
1. "NEXT PILE WINS" clipped to "NEXT PILE WI" (medium-low; slap_w_2, `z_slap_final.png`).
2. "+1" pop over the next player's NEXT label, and slap hands cover the plates and card counts (low; slap_h_3, slapr/w_6).
3. Intermittent exit leak, 2 ObjectDB / 1 resource (low; `logs/slap_w.log`).
