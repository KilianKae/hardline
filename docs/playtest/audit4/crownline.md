# Crownline (President / climbing cards): audit 4 (main @ b1f8d5c)

Shots:
- Menus: `shots/pres_m_1.png` (menu), `shots/pres_how_1.png` (How to Play).
- `shots/pres_h_1..3`: QUICK GAME with an idle human seat, your first turn at about 5-14 s.
- `shots/presq/q_1..34`: QUICK GAME, autopilot, `--pres-rounds=2`, a shot every 6 s over 2 rounds, the swap, the match podium and the rematch. Key frames: `q_5` (a trick clearing), `q_9` (round end), `q_10` (round table), `q_11`/`q_12` (the swap), `q_22` (round 2 table), `q_23` (the match podium).
- Crop: `z_pres_footer.png`.

Logs: `logs/pres_*.log`, no ERROR / SCRIPT ERROR / leak lines. `[pres-host-summary] … timeouts 0 … rejected 0`. A 5-seat round takes 55-75 s. Once you're out, the bots finish the round quickly.

## Newcomer read
- The menu explains the loop in three sentences, and the line under the table stepper says "QUICK GAME: EASY BOTS (they get tougher as you win)". The QUICK GAME button itself has no EASY BOTS tag, unlike Bluffline and Slapline (cosmetic).
- How to Play is a key table plus 6 bullets and fits. DETHRONED is explained.
- In game the coaching is still the best in the collection:
  - "Mabel · a pair of fives / beat it: pair higher than 5";
  - a low-to-high rank strip with "you can play" dots;
  - YOUR TURN with a time bar;
  - "PLAY Q Q" on the button (pres_h_2).

## Audit-3 issues
1. "A GIFT" swap callout on the President's face: **fixed.** The swap now shows as feed lines ("Wanda gave you a K and a 2", "You gave Wanda back a 6 and a 7", presq/q_11, q_12) and a card flying to the seat. No callout covered any seat in the 34 frames.
2. PLAY button reads "wait: your turn": **fixed.** The string is gone from the code, and between tricks the button reads "wait: Mabel's turn" when it's Mabel's lead (presq/q_5).
3. PASS bubbles overprint the feed: **fixed.** The bubbles sit over the seats, and the feed sits clear in the top-left corner (presq/q_5).

## Round 4 asks
- **YOU naming:** yes, everywhere: the score list, the feed ("You: a lone 9"), the seat, the round table and the podium.
- **Loud win / how-close:**
  - Round end: a solid plate, "YOU WIN ROUND 1!", with a ranked table (roles, +4/+3/... points) and "Match: you lead by 1 point · 1 round left" (q_10). Before it, "WANDA IS THE SCUM · stuck with a 4, an 8 and a 9" (q_9).
  - Match end: "YOU WIN THE MATCH! · 1ST · by 2 points over Pip", a podium with faces and a crown, "Quick play · next match against NORMAL BOTS", and a REMATCH button with a 14 s clock (q_23).
  - The loss lines exist in code ("You finished 3rd · 2 points behind Pip · so close!", `pres_view.gd:1178`), but **I didn't see a loss on screen**: the autopilot won both rounds.
- **Solid plates:** every callout I saw is on a dark plate.
- **Exciting within 10 s:** your first decision comes at about 5 s.
- **Varied first look:** n/a (one table).

## New findings
1. **When a trick clears, the card backs slide over the "Mabel leads" text** for a moment, and the rank strip still shows "you can play" dots while the footer says "Nothing in your hand beats that: passed for you" (cosmetic; presq/q_5). It's a transitional frame, but it's the moment a newcomer looks to see who leads.
2. **The round table fills row by row**, so a shot 3 s in shows 4 of 5 rows and no match line (q_22). That's fine in motion. The SCUM row comes last, which is a nice beat.
3. **The podium footer sits about 8 px from the bottom edge** ("A new match deals itself when the clock runs out · ESC / START: leave", `z_pres_footer.png`) (cosmetic).
4. **A full match is still long**: 5 rounds at 55-75 s, plus the swaps and tables, is about 7-8 minutes. QUICK GAME uses 5 rounds by default (info).

## Fun check
A characterful card game with the best coaching in the set. Round 4 added what it lacked: a loud YOU WIN ROUND / YOU WIN THE MATCH with a margin, and a ladder line. The role swap gives every round a revenge story. It's slower than Slapline or Bluffline and asks for a 7-8 minute commitment.

**Group fun: 8/10 (audit 3: 8, no change).** Every audit-3 bug is fixed and the win moment is now loud, but the length and pace keep it below the two instant party games.

## Top 3 open issues
1. The loss feedback is unverified on screen (code has "N points behind · so close!") (info).
2. Card backs cover "X leads" and the rank strip contradicts the footer while a trick clears (cosmetic; presq/q_5).
3. A 5-round QUICK GAME runs 7-8 minutes; a 3-round quick default would suit a party better (low).
