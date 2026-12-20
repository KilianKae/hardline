# Edgeline (sumo marbles): audit 4

Shots: `shots/sumo_m_home_1.png`, `shots/sumo_m_howto_1.png`; `shots/sumo_q_1..10` (QUICK, `--sumo-quick --bot`, seed 11, 3 rounds); `shots/sumo_h_1..75` (QUICK, `--sumo-human=keys` newcomer model, seed 4242, a lost match plus the rematch); `shots/sumo_w_1..73` (QUICK, autopilot, seed 907, a won 3-2 match and the rematch). Logs: `logs/sumo_m_*.log`, `logs/sumo_q.log`, `logs/sumo_h.log`, `logs/sumo_w.log`. **Correction (parent check):** `logs/sumo_h.log:111` and `logs/sumo_w.log:113` both end with `WARNING: 2 ObjectDB instances were leaked at exit` (the two 175-205 s multi-round windowed runs). There are no ERROR or SCRIPT ERROR lines, and the shorter runs quit clean. The audit-2 exit leak is back for long runs (2 of 2 long runs).

The rings I saw, 14 in all:
- Dusk Octagon Plates (warm-up), Violet Halo, Glacier Halo, Frost Glaze (seed 11).
- Night Bays, Stone Bays Plates, Rime Halo, Sun Rosette Sweep (seed 4242).
- Pearl Flower Spin, Clover Rosette, Frost Rosette, Glacier Trefoil, Moss Hex, Frost Halo (seed 907).

The first ring differs on every launch I made.

## Newcomer read
- **The menu fits now.** There's no scroll box and no half-cut row. The rings key (Shapes, Middle, Field, Crumble) is a clean 4-row table (sumo_m_home_1). The QUICK PLAY subline says "vs EASY BOTS · or a match on your network".
- **How to Play** has 8 bullets and fits the panel. It says "the first to 5 round wins takes the match", but QUICK PLAY is first to 3. The HUD says FIRST TO 3, so it's harmless (cosmetic).
- **In game:**
  - The top plate reads "ROUND 1 · VIOLET HALO · FIRST TO 3 · 3/3 ON THE RING", with a crumble-progress bar under it.
  - The board top right says YOU, and there's a DASH meter.
  - A big salmon cone sits over your marble.
  - The countdown names the ring on a solid gold-edged plate ("STONE BAYS PLATES · 3 plates tilt in a wave round a fixed hub, the edge crumbles in.", sumo_h_30).
  - The goal is obvious.

## Audit-3 issues
1. **Slow first 40-60 s (first KO at 63.9 s):** mostly fixed. First outs by round clock, over three seeds and 10 rounds:
   - 9.7, 10.9, 11.6, 13.5, 15.2, 19.9, 23.4 and 25.7 s;
   - two slow rounds, at 33.9 and 41.5 s.

   Tiles start glowing and cracking about 6 s in (sumo_h_3), so the floor is already moving inside 10 s. Rounds run 12.6-25 s when someone gets shoved early. When it's down to a 1-on-1 the round can still drag to 52-74 s (round 1 on all three seeds: 51.8, 69.1 and 62.4 s). That's on a 3-marble QUICK ring.
2. **Home settings panel cut mid-row, text into the scrollbar:** fixed (sumo_m_home_1).
3. **Small marbles:** partly fixed. Rings are smaller (3-marble size), so marbles read a little bigger: about 45-50 px across on a 700-750 px ring (sumo_q_2, sumo_h_30). Each marble has a dark rim. Still small for a TV across a room, but the colours are clear.
4. **Italic ring subtitle white-on-white on pale rings:** fixed. The intro is now a solid dark plate with gold title and white text (sumo_h_30).
5. **Scoreboard used the generated name:** fixed. YOU on the board, the feed ("YOU ▸ Pebble"), the podium and the plates.

## Round-4 asks
- **YOU naming:** yes, everywhere.
- **Loud win moment:**
  - **YOU WIN THE ROUND!** is a gold-on-black plate with confetti, "1 / 3 rounds" and a KNOCKOUT! tag (sumo_w_26).
  - **YOU WIN THE MATCH!** has a podium, a ROUNDS / KNOCKOUTS / FALLS table and "Rematch in 10 · ENTER now" (sumo_w_60).
  - The loss is just as plain: "BASALT TAKES THE ROUND · 1/3 rounds · SO CLOSE: YOU WERE 2ND, out 0.0 s before the end" plus OUT! 2ND (sumo_h_28). The match loss reads "BASALT WINS THE MATCH · YOU: 3RD, 0 of 3 rounds" (sumo_h_62).
- **Solid plates:** yes for every banner, intro and podium. The KNOCKOUT! tag is a lighter grey and is seen fading out translucent over the turntable (sumo_w_5). The kill feed (bottom left) is outlined text with no plate, but it's thick and readable.
- **Exciting within 10 s:** usually. Crumble starts at about 6 s, and the first shove came 1.7-5.5 s after the scene opened (`[sumo] first shove`). A KO comes inside 12 s in 3 of 10 rounds.
- **First look differs:** yes (Violet Halo / Night Bays / Pearl Flower Spin on three launches; the warm-up ring differs too).
- **Smaller rings, early knockouts:** delivered (see issue 1).

## New findings
1. **"SO CLOSE: YOU WERE 2ND, out 0.0 s before the end"** (low-medium; sumo_h_28, sumo_h_35). When you lose the final duel, your fall is the end of the round, so the "how close" line always says 0.0 s. It reads like a bug. Better: "lost the final duel to Basalt".
2. **The round-end plates cover the middle of the ring** (low; sumo_h_28, sumo_w_26). Two stacked plates (the big headline, then OUT! 2ND or KNOCKOUT!) sit over the centre of the board. The winner's marble is often under them, so you don't see the winning shove settle. The plates appear after the final out, so no play is hidden, only the celebration.
3. **Shapes and palettes repeat inside one match** (low). Seed 11 went Violet **Halo** → Glacier **Halo** (both a ring round a cross-shaped hole) → Frost Glaze. Seed 907 had Clover **Rosette** → Frost **Rosette**. Six of the 14 rings were the pale-blue ice palette (Glacier, Frost, Rime, Pearl), all on a dark teal sea (sumo_q_7/10, sumo_w_*). Ten palettes are promised, but two dominate what I saw.
4. **A 1-on-1 endgame can still take 40-50 s** on a 3-marble ring (round 1 of all three seeds). Nothing pushes the last two together faster than the crumble does (low).
5. **QUICK PLAY is 3 marbles (you + 2 rookies)** on the first rung, so the "shove-fest" the card promises is a duel-plus-one. With friends the ring fills up, so this is a solo-only note (info).
7. **The exit leak is back after long multi-round runs** (medium for the team, invisible to players). `sumo_h.log` and `sumo_w.log` each report 2 ObjectDB instances leaked at exit. Audit 3 called this fixed after a 115 s run.
6. A newcomer (keys model) lost 0-3 to rookies and dropped back to "EASY BOTS (2 rookie bots)" (`sumo_h.log`). The match took about 2.5 min and the rematch started by itself (info).

## Fun check
This is now a game that's exciting from the first seconds: the ring starts crumbling at about 6 s, shoves come at once, and KOs often land at 10-20 s. The win and loss plates are loud and clear, the board says YOU, and the rematch runs itself. It loses points for the occasional 50-70 s duel endgame, the "0.0 s" loss line, ice palettes repeating, and marbles that are still smallish on a TV.

**Group fun: 8/10 (audit 3: 7).** Early crumble and quick KOs fixed the slow start, and the win/loss plates are among the clearest in the set.

## Top 3 open issues
1. "out 0.0 s before the end" on every final-duel loss (low-medium; `shots/sumo_h_28.png`).
2. Some rounds still end in a 50-70 s 1-on-1, and ice palettes and Halo/Rosette shapes repeat within a match (low; `logs/sumo_q.log`, `shots/sumo_q_7.png` vs `sumo_q_2.png`).
3. Round-end plates hide the winner's marble, and the KNOCKOUT! tag is lighter and fades translucent over the ring (low; `shots/sumo_w_26.png`, `shots/sumo_w_5.png`).
4. (Parent addition, audit check) The exit leak is back: 2 ObjectDB instances leaked after both long windowed runs (medium for the team; `logs/sumo_h.log`, `logs/sumo_w.log`).
