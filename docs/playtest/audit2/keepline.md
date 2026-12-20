# Keepline (four-keep paddle game): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/keep_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/keep_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/keep_g_1.png (countdown), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/keep_g_2.png (0:13), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/keep_g_3.png (0:38)
Run: `--keep --host --bot --keep-bots=3`. Log: no errors. **The run averaged 8 fps** (heavy machine load from other sessions), so feel and pace are unreliable.

## Newcomer read
Better. How to Play is now three numbered steps (BLOCK, CATCH, SURVIVE) plus one short paragraph. The card ("Paddle-ball: guard your heart, smash the other keeps open") is plain English. The menu tagline "FOUR KEEPS · ONE WARD EACH" and the word "ward" are still invented nouns.

## First-audit issues
1. Slow, empty start: **partly fixed.** 2 sparks by 0:13 ("3rd spark in 7") and 3 by 0:38, against 1 and then 2 at 0:45 before. The first 15 s is still mostly an empty diamond.
2. How to Play wall of text: **fixed.**
3. Floating "Basalt: WIDE WARD": **not seen in this run** (unverified).
5. Back button: **fixed.**

## New findings
1. **Name plates sit on the keeps' brick corners** (low). Player044's plate covers part of the red keep, and Basalt's touches the green one (keep_g_1..3).
2. **The power-up orb shows only a tiny icon** (↕) with no label, so a newcomer won't know what hitting it does (low; keep_g_3).
3. The wards are thin arcs and the sparks are small dots; this will be hard to follow on a TV (low).

## Fun check
Clean neon look and a clear CATCH READY state, but the opening is still slow and sparse. It's the weakest party pick.
