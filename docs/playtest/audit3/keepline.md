# Keepline (four-keep paddle game): audit 3

Shots: `shots/m_keep_1.png`, `shots/h_keep_1.png`, `shots/keep_q_*` (QUICK GAME on the ladder, `--keep-quick`, autopilot, 2-90 s), `shots/keep_h_*` (the same with an idle human seat, 3-30 s). Logs: `logs/keep_*.log` (clean).

## Newcomer read
- The card is plain. The menu home now explains the whole game in one paragraph and the line under the bots stepper ("Best of 3 rounds · power-ups on · easy bots: win a match and they get tougher").
- How to Play is a keys table plus BLOCK / CATCH / SURVIVE steps. "Ward" is still an invented word, but it's always paired with "slide your ward" and you can see the arc, so it's learnable.
- The QUICK GAME button has no EASY BOTS tag (most other games have one); the text below says it instead (cosmetic).

## Audit-2 issues
1. The first ~15 s nearly empty: **fixed.** There are 4 sparks in play at 0:05 (one per keep), and a first brick breaks by about 0:20 (keep_q_3, keep_h_4).
2. Power-up orb has an icon but no label: **fixed.** The tip names WIDE WARD and MEND, and a pickup shows a big green "MEND" callout at the keep (keep_q_6).
3. Name plates overlap the keeps: **fixed.** Plates sit beside the keeps (keep_q_1).
4. Wards are thin arcs and sparks are small dots: **not fixed** (low; still about 8 px sparks on a 1600x900 frame).

## New findings
1. **The phase ladder is a real improvement.** "sparks burn hot in 25" → SPARKS BURN HOT → "wards shrink in 25" → WARDS SHRINK → "keeps crumble in 40" (keep_q_2/5/6, keep_h_4). Each is a big, plain callout, and the BREACH tags on plates show who's in trouble.
2. **An idle newcomer is breached by 0:25 with no hint about the catch** (low). The footer line ("hold SPACE: catch, steer to aim, let go to fire") is always on, which helps, but CATCH READY is small teal text in the plate.
3. **The round-end and match-end screens weren't captured.** My 90 s run ended in round 2. In a second run (`shots/keep_end_*`), round 1 was still going at 1:12 with 3 keeps left and "keeps crumble in 23", so rounds run 70-100 s. The "you won the round" feedback is still unverified. The plate shows a filled pip for a round win (keep_q_7).
4. The bottom (your) keep is drawn under your plate's corner at the screen bottom; fine at 1600x900 but tight (cosmetic).

## Fun check
This is now busy from the first second, with a readable "what's next" clock and big phase callouts. Four keeps under fire at once is chaotic in a good way. Small sparks are the remaining readability problem for a TV. It went from the weakest pick to a solid mid-table one.

**Group fun: 6/10.**
