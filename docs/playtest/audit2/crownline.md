# Crownline (President / climbing cards): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/president_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/president_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/president_g_1.png / _2 / _3 (--bot; _3 is the TAXES card swap), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/president_human_1.png / _2 (YOUR TURN)
Runs: `--president --host --bot` and `--president --host` (private discovery ports). Logs: no errors.

## Newcomer read
Clear. On your turn: the YOUR TURN bar, "beat it: a single higher than 8", a rank strip with dots for the ranks you can play, PLAY 9 / PASS with keys, and "TAB next legal". It's one of the best first-turn experiences in the collection.

## First-audit issues
1. The "OUT FIRST" banner overprinted seats: **not verified** (not captured; the commit adds a banner plate).
2. Bot names clashed with ranks: **fixed** (Otto, Moe, Greta, Pip, Felix, Hugo…).
3. Heavy hand-fan overlap: **fixed** (cards grouped by rank, roomier; president_g_3).
4. The play log fades to near-invisible: **not fixed** (older lines go dark green, president_g_3).
5. Back button and hub art: **fixed.**

## New findings
1. **Played cards land on the player's seat** and cover their face and name (Otto's pair of fours, president_g_2) (low-medium).
2. **The "TAXES!" callout** is olive on green felt, with low contrast (low; president_g_3).
3. **How to Play overflows** the panel bottom at 1600x900 (low).

## Fun check
Polished and characterful (crowns, dunce cap, role badges). Ready.
