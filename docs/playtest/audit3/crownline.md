# Crownline (President / climbing cards): audit 3

Shots: `shots/m_pres_1.png`, `shots/h_pres_1.png`, `shots/pres_h_*` (QUICK GAME, human seat, `--pres-quick`), `shots/pres_q_*` (QUICK GAME, autopilot, round 1 → swap → round 2). Logs: `logs/pres_*.log` (clean). First human play 4.3 s after the table opened. Round 1 ended at 56 s; "bots finish it, fast ▸▸" once you're out.

## Newcomer read
- The menu explains the whole loop in three sentences. "QUICK GAME: EASY BOTS (they get tougher as you win)" is shown under the table stepper.
- How to Play now fits. It's a key table plus 6 dense bullets; DETHRONED is the one rule a newcomer will trip on, and it's explained.
- In game the guidance is excellent: "Pip · a pair of threes / beat it: pair higher than 3", a rank strip from low to high with dots on the ranks you can play, YOUR TURN with a time bar, and a PLAY J J button that names the play (pres_h_2).

## Audit-2 issues
1. Played cards land on the seat and cover the face and name: **fixed.** Plays land mid-table (pres_h_2, pres_q_5).
2. "TAXES!" olive on felt: **partly fixed.** I didn't see TAXES!, but the swap callout "A GIFT" is the same dark translucent olive and sits over Moe's face and name at the top seat (pres_q_5).
3. How to Play overflows: **fixed** (h_pres_1).

## New findings
1. **"A GIFT" (swap phase) is drawn over the President's seat** (low-medium; pres_q_5). The face, "Moe" and the 13-card badge are all under the translucent callout, at the moment the game wants you to notice who's President.
2. **The PLAY button reads "wait: your turn"** under a big "YOUR LEAD / play anything" (pres_q_6). In the pause after a trick clears, `is_my_turn()` is false while the turn seat is already yours, so `pres_view.gd:962` prints "wait: your turn". It's contradictory for a second (low).
3. A PASS bubble on the left seat overprints the last feed line ("Felix, Moe, Rosa passed", pres_q_6) (cosmetic).
4. Roles read well after round 1: a crown and PRESIDENT badge, a dunce cap and SCUM badge, VICE / VICE-SCUM tags, and a swap feed ("Felix gave Moe two twos", "Rosa gave back a 4 to you", pres_q_5). This is the clearest "what happened between rounds" in the set (positive).

## Fun check
A polished, characterful card game with the best in-turn coaching in the collection. Roles and the swap give a reason to play the next round (revenge on the President). A full 5-round match is a 6-8 minute commitment. Ready.

**Group fun: 8/10.**
