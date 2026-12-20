# Puttline (mini golf, everyone at once): audit 4

Shots:
- `shots/golf_m_home_1.png`, `shots/golf_m_howto_1.png`.
- `shots/golf_r_1..55`: autopilot alone, quick 3 holes, seed 7 (Jungle Ruins), then an auto-rolled Ruins course and a Frost Hollow course. The test default gave 0 bots here.
- `shots/golf_h_1..65`: the `--golf-human=casual` newcomer model vs 3 easy bots on the quick ladder, seed 4 (Neon Arcade), then an auto-rolled Sunset Pier course on normal bots.
- `shots/golf_ace_1..4`: `tests/golf_moment_shot.tscn --moment=ace`, seed 3 (Dune Gardens), 3 bots.

Logs: `logs/golf_*.log`. They're clean: the only "rid" matches are the hole name "Drawbridge". Every `[golf-geo]` line says the hash matches the host. Holes generated in 0.4-3.4 s while the warm-up or the earlier holes ran.

## Newcomer read
- **The menu is clear.** "MINI GOLF, ALL AT ONCE", a 2-sentence explainer, QUICK GAME with "vs EASY BOTS · they step up when you win", and a tip line (golf_m_home_1).
- **How to Play** is a key table plus 7 bullets. It fits, but it's dense (golf_m_howto_1).
- **In game:**
  - The top bar reads "HOLE 1/3 · SPEED BUMP · PAR 3 · LIMIT 6 · 1:00".
  - A SCORES board says YOU.
  - The footer has STROKE 2/6, a power bar and the keys.
  - YOU ▼ sits over your ball, and the warm-up plate says what's happening ("Practice putts · Jungle Ruins: a new 3-hole course · laying out hole 1 …", golf_r_1).

## Audit-3 issues
1. **Jungle Ruins shows no ruins:** fixed. The water around the course is dressed with stone idols, broken pillars, fallen columns, fern clumps, lily pads and torches on the rail corners, and vines hang on the walls (golf_r_1/3/9). It now reads as ruins. The felt is still the same dark green as before, so the dressing is only off-course.
2. **Footprints are mostly L, Z or straight:** partly fixed. In 15 generated holes I saw a hairpin/U (Boing, Speed Bump), a dogleg (Turnstile), stairs/Z (Straight Shot, Last Chance), an open octagon with bumper posts (The Picket Fence), a bowl (The Shutters), and a straight lane with a brick block and a sand island (High Road, Low Road). That's real variety, but most are still corridors at one scale. "Straight Shot" is a Z-shaped staircase, so the name is wrong for the shape (cosmetic).
3. **Blue name on a navy pill; the scoreboard used PlayerNNN:** fixed. Callouts are now gold text on black pills ("Tee: HOLE IN ONE! (1)", "YOU: Birdie (2)"), and the board, scorecard and podium say YOU (golf_h_12, golf_r_16).
4. **YOU text lost at the wall:** mostly fixed. YOU ▼ is drawn over the ball in a crowd. Alone, only the ▼ shows (golf_r_44), which is fine.
5. **"--:--" clock during the intro:** fixed; the clock reads 1:03 (golf_r_3).
6. **Hole-in-one gets the same small pill as a bogey:** fixed.
   - Your ace fills the screen: "HOLE IN ONE! · 1 stroke · 1st in", with rings and confetti at the cup (golf_ace_2).
   - A bot's ace gets a gold "TEE: HOLE IN ONE!" banner over the green (golf_h_12).

## Round-4 asks
- **YOU naming:** yes (board, scorecard "HOLE 3 TO YOU · 2", podium, feed pills).
- **Win and loss moments:**
  - A win reads "YOU WIN! · 10 strokes · won by 2 strokes · Neon Arcade", with a podium and confetti, plus "Next match: normal bots" and "New best round against par: +1" (golf_h_29).
  - A loss reads "BOGEY WINS · YOU: 4TH · 4 strokes behind" (golf_h_55).
  - Both are loud and honest.
- **Solid plates:** yes for callouts, the scorecard and banners. But see new finding 1.
- **Exciting within 10 s:** yes. `[golf-moment]` says "first thing to your ball 0.4 s after PUTT!: knock" on hole 1 vs 3 easy bots. The bots' balls are all over the first green with you.
- **First look differs:** yes. Unseeded courses roll a random seed (`golf_server.gd:105`), the 5 themes come from the seed, and auto-rolled courses in my runs were Ruins, Frost and Pier.
- **Themed set dressing:** delivered. Each theme looks like its name:
  - pier: rowboats and pilings (golf_h_55);
  - neon: cabinets, stars and zigzags (golf_h_3);
  - dunes: palms, cacti and rocks (golf_ace_1);
  - frost: snowy pines, snowmen and ice (golf_r_44);
  - ruins (golf_r_3).

## New findings
1. **The set dressing draws over the HUD** (medium-low). Props are scattered right up to the screen edges and show over the top bar, the SCORES panel and the stroke bar:
   - a snowy pine sits on the clock "1:03" and a snowman on your "-1" (golf_r_44);
   - palm fronds cross the clock and SCORES on Dunes (golf_ace_1);
   - a stone idol sits behind "PUTTLINE" and over SCORES on Ruins (golf_r_1/3);
   - neon cabinets sit under PAR / LIMIT (golf_h_14).

   Either the panels are translucent or the decor is on a higher layer. It's the one place round 4's dressing works against round 4's "solid plates" rule.
2. **A tie on strokes is ordered without explanation** (low). Bogey and Tee both had 7 (-1). Bogey got the gold podium and "BOGEY WINS", and nothing says why (golf_h_55).
3. **Podium side notes are dimmed under the overlay** (cosmetic). "Next match: normal bots" and "New best round against par" sit under the darkening layer, top right, and read grey-on-grey (golf_r_17, golf_h_29).
4. **Callouts stack:** "CHIP: BIRDIE!" sits directly above "HOLE IN ONE!" when two balls sink together (golf_ace_2). It's readable, just busy (cosmetic).
5. **Easy bots are competitive with a casual newcomer.** The casual model won match 1 by 2 strokes (10 vs 12/12/13), then lost on normal by 4 (11 vs 7). It's a real contest both ways (positive).

## Fun check
Simultaneous putting, bumps from the first putt, big hole-in-one and birdie moments, a podium that says YOU WIN / how far behind, and five themes that now look like their names. This is the most complete party game among the physics titles. What's left is cosmetic: decor crowding the HUD, corridor-shaped holes, and a tie with no reason given.

**Group fun: 9/10 (audit 3: 8).** Instant, no waiting, bumps in the first second, and now the win, ace and theme feedback match the gameplay.

## Top 3 open issues
1. Decor props draw over the clock, SCORES and stroke bar (medium-low; `shots/golf_r_44.png`, `shots/golf_ace_1.png`).
2. Hole footprints are still mostly one-scale corridors (Z, L, U), and some names don't fit the shape ("Straight Shot" is a staircase) (low; `shots/golf_r_16.png`).
3. Stroke ties are decided silently on the podium, and the podium side notes are dimmed under the overlay (low; `shots/golf_h_55.png`, `shots/golf_r_17.png`).
