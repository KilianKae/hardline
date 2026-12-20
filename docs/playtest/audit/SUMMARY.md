# First-time-player audit — SUMMARY (main @ 62bc823, 2026-12-20)

Method: for each game, its start-screen card, menu and How to Play (screenshot via `--menu-page=howto`; Pitline and Arcline don't support it, so their text was read from source), plus 3 in-game captures of a solo-with-bots game (`--host --bot`). Turn-based games were also captured without `--bot` to see the human's turn UI. Logs: **no ERROR / SCRIPT ERROR in any run.** The only warnings are Arcline's exit leaks. Caveat: about 95 other Godot processes were running, so fps and timing numbers are not trustworthy. Per-game files are in this folder; shots are in shots/.

## Ranking: most → least ready for a group of friends
1. **Skidline**: (1) solo QUICK RACE defaults to 0 bots, so you drive an empty track; (2) world name tags bleed through the minimap; (3) the back button says "HARDLINE (SHOOTER)".
2. **Bluffline**: (1) the opener sees "Player017 opens", not YOUR TURN; (2) "1s plain · SPOT ON on" jargon on the menu; (3) placeholder hub art.
3. **Arcline**: (1) sudden death / rising flood appears without explanation, in low-contrast text; (2) CanvasItem RID and ObjectDB leaks at every exit; (3) the turn banner says "PLAYER052 IS AIMING", not YOUR TURN.
4. **Slapline**: (1) the "X takes 2 · 0.28 s" line is unreadable over the JACK! banner; (2) the HUD leads with a sudden-death countdown; (3) placeholder hub art.
5. **Crownline**: (1) "OUT FIRST" banner text overprints seat names and the pile; (2) bot names (Mayor, Count, Senator…) clash with the rank vocabulary ("Count to play"); (3) a heavy hand-fan overlap.
6. **Puttline**: (1) one fixed 9-hole course; (2) the yellow tee dots and cream posts look like balls; (3) the HURRY banner is unreadable on the felt.
7. **Edgeline**: (1) overlapping name tags everywhere; (2) unlabelled red numbers in the standings; (3) 5 fixed rings, no generation.
8. **Dropline**: (1) 4 fixed courses; (2) name-tag mush at the start; (3) the standings rows are in race order but show match points.
9. **Teeterline**: (1) the HEX READY banner doesn't name the key and covers the tower; (2) survival rule text contradicts How to Play; (3) the finish ribbon runs through the HUD boxes.
10. **Pitline**: (1) only 3 handcrafted mazes, cycled; (2) the "duel" is a ghost time trial, rivals barely visible; (3) "cp 2" jargon, and the round panel covers the board.
11. **Tiltline**: (1) the player's ball is a ~10 px dot on a busy board; (2) solo QUICK PLAY defaults to no AI; (3) the card and menu copy ("raise the rod, sink the stars", "steer a ball up the stars") are cryptic.
12. **Keepline**: (1) the first ~20 s of a round is one spark in an empty arena; (2) How to Play is a wall of timings; (3) the floating "Basalt: WIDE WARD" text.
13. **Timberline**: (1) the hovered/selected block is nearly invisible; (2) "ROUND 1/3" overflows the scoreboard panel; (3) very slow with 4+ players (35 s turns, idle = lose), plus a 240 Hz physics frame-rate risk (slow motion below 60 fps).

## Cross-cutting
- **Ball games mostly don't generate levels.** Only Tiltline (seeded boards) does. Pitline (3), Dropline (4), Edgeline (5) and Puttline (1 course × 9) are fixed handcrafted lists. Arcline terrain is seeded per round.
- All 13 menus label "back" as **"◂ HARDLINE (SHOOTER)"**, but it goes to the start screen and sets last_game="shooter".
- On the start screen, 8 newer cards (Teeterline → Arcline) use the **generic letter vignette**; the older 6 have real art.
- Automated menu captures show "Bots: None" for Dropline, Edgeline and Puttline (automated default). Real users get bots there, but not in Skidline or Tiltline.
