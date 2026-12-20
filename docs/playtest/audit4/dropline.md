# Dropline (marble racing): audit 4

Shots: `shots/marble_m_home_1.png`, `shots/marble_m_howto_1.png`, `shots/marble_q_1..13` (seed 11, 5 adaptive easy bots, autopilot, 3 courses: Palm Inlet (lagoon), Thistle Run (meadow), Piston Works (copper), then the next match's Gear Plant), `shots/marble_s4242_1..13` (seed 4242: Willow Glen, Piston Shop, Frost Slide (glacier), course results, final standings, then Red Rock Gulch (canyon)). Logs: `logs/marble_*.log`, clean. `[marble-host-summary]`: **falls 3** over 5 courses (seed 11) and **falls 17** over 4 courses (seed 4242). Audit 3 had 0 in 5. The first knock with you was at 9.1 s, 0.3 s after GO.

## Newcomer read
- The menu is clear ("vs EASY BOTS · win a match to step up"). A decorative marble still rolls behind "HOST A RACE" (marble_m_home_1, cosmetic).
- How to Play is 9 bullets that fill the panel to its bottom edge. It's accurate (sweepers, pushers, shortcuts, points), but it's the longest wall of text in my set.
- Course intros now sit on a solid dark plate: "PISTON SHOP · A gap shortcut, a pusher, a shortcut, a post forest and a plank." (marble_s4242_5, marble_q_1).

## Audit-3 issues
1. 0 falls in 5 courses: **partly fixed.** Falls now happen (3 and 17 per run), and pushers, sweeper bars and piston blocks stand **on the main line** (marble_q_4: a red sweeper across the deck; marble_q_9: three piston blocks). I didn't catch a fall on screen, and the autopilot never fell, but the danger is now visible.
2. Course intro white-on-pale-sky: **fixed** (solid plate).
3. Name tag on the wrong marble: **fixed in my shots** ("Onyx" on green, "Shale" on purple, "Glint" on blue). The tags are still pale outlined text, faint on the pale lagoon and glacier skies (marble_q_2, low).
4. Bots DNF'd 5 s after you finish: **fixed.** Bots get a projected time (`~0:29.98`, full points) instead of a DNF (marble_s4242_4).
5. Standings sort by this race but show match points: **partly fixed.** The live panel is now labelled THIS RACE / PTS NOW. During a countdown it shows a grid order with points ("5 YOU +4" right after you won course 1, marble_q_6), which still reads oddly (low).

## Round 4 asks
- YOU naming: yes, everywhere (standings, the feed "YOU finished 1ST", results, the MATCH column).
- Win moment: "YOU WIN!" on a dark plate over the finish (marble_q_8), "YOU WON THIS COURSE · 7.50 s ahead of Opal" (marble_s4242_4), and "FINAL STANDINGS · YOU WIN THE MATCH!" with a big gold line (marble_s4242_11). Clear and loud.
- Callouts on plates: yes. CHECKPOINT n is a dark plate (marble_q_2). On the first frame of its fade-in, the YOU WIN! plate is see-through (marble_q_5), but solid once it's up.
- Excitement within 10 s: a pack of six collides off the pad (first knock at 0.3 s), and there are close calls ("close call 1 at 4.5 s").
- First look differs: each seed gives a different theme order (lagoon / meadow / copper vs meadow / copper / glacier / canyon), and themes look like their names.

## New findings
1. **Easy bots finish 7-10 s behind** (projected times, both runs), so with bots the race is a time trial after the first corner. The adaptive ladder only steps up after a won match (medium for "a reason for another round" solo; fine with friends).
2. Two of six courses in two seeds were copper "Piston" courses (Piston Works, Piston Shop); same theme, similar names (info).
3. The results panel is a big, slightly translucent card over the finish (marble_s4242_4). It's readable, and play is over, so this is fine.

## Fun check
The "no rails" promise now lands: pushers and pistons sit on the line you want, bots do fall, and every course has a named twist. The win feedback is loud and clear. Against easy bots you're alone after the first chute. With friends knocking each other into pistons, this is now a good party race.

**Group fun: 7/10 (audit 3: 6).** Main-line hazards and real falls finally deliver the drama, but easy bots trail by 7-10 s and How to Play is a wall of text.

## Top 3 open issues
1. Easy bots trail by 7-10 s; there's no race after the start (medium solo; marble_q.log, marble_s4242.log).
2. Falls are still rare for a decent player (the autopilot fell 0 times in 9 courses). Dramatic falls happen to bots out of view (low-medium).
3. How to Play is 9 dense bullets, the pre-race THIS RACE / PTS NOW order is confusing, and name tags are pale on pale skies (low; marble_m_howto_1, marble_q_6, marble_q_2).
