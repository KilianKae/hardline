# Start screen (games_hub): audit 3

Shots: `shots/hub_1.png`, `shots/hub_2.png` (default 1600x900), `shots/hubtall_1.png` (1600x2400, all 14 cards). Logs clean.

## Audit-2 issues
1. The Pitline picture printed "FRESH MAZE · EASY" over the maze: **fixed.** The tag now sits in its own column left of the maze.
2. The Dropline blurb wraps to 3 lines ("off." alone): **not fixed** (hubtall_1; the WIN line still runs to the card's bottom edge).
3. The Edgeline picture read as a chequered pixel blob: **fixed.** It's now a tilted stone ring with marbles and a rock side.
4. Only two rows visible at 1600x900: unchanged and fine; the scrollbar shows.

## New findings
1. **Every card now shows the bot level ("EASY BOTS")** in the picture's corner. It tells a newcomer that playing alone works. Good.
2. **The Skidline picture's track crosses its own caption**: the "TODAY'S DAILY TRACK" letters are overdrawn by the circuit line (hub_2, hubtall_1) (cosmetic).
3. **The Tiltline picture's caption is truncated** ("BOARD 2 RACEWA", hub_2) (cosmetic).
4. **The party panel says "Steam friends get an invite"** in step 1 of HOW A PARTY WORKS, right under "Steam isn't running, so parties are LAN / direct IP for now" (low; contradicts itself when Steam is absent).
5. The party panel has a large empty band between JOIN and HOW A PARTY WORKS at 1600x900 (cosmetic).
6. A new profile is named PlayerNNN (this machine's saved profile is "Player262"; test runs roll a new one each launch). Nothing asks a newcomer to pick a name, so in a friend group everyone shows up as PlayerNNN in every game's results (low; a "pick a name" nudge on first launch would help every game's feedback).

## Verdict
Clean, scannable, honest cards with a clear "play alone with bots, or bring a party" promise. Ready.
