# Dropline (marble racing): audit 3

Shots: `shots/m_marble_1.png`, `shots/h_marble_1.png`, `shots/marble_q_*` (Quick Race with adaptive bots, seed 11: Tide Keys (lagoon), Daisy Run (meadow), Copper Drive (copper)), `shots/marble_s2_*` (seed 4242, Hazel Run, normal bots), `shots/marble_s3_*` (seed 907, Gear Shop). Logs: `logs/marble_*.log` (clean).

## Newcomer read
- The menu now fits 1600x900. The QUICK RACE subline says "vs EASY BOTS · win a match to step up". How to Play is 8 clear bullets. The new shortcut planks are not mentioned in How to Play, but each course intro names them ("a shortcut", "a gap shortcut").
- The decorative marbles still roll behind the menu labels ("HOST A RACE", "YOUR MARBLE", m_marble_1) (cosmetic).

## Audit-2 issues
1. Courses 18-21 s and nobody falls: **partly fixed.** Courses are now 24-31 s with planks, ice, post forests and shortcut lines (marble_s2_3 shows a raised shortcut plank). But **falls are still 0** in all 5 courses I ran (`falls 0` in every `[marble-host-summary]`, with 436-529 knocks per race). The "no rails" danger still never shows with bots.
2. Name tags mush in the pack, and the place label had no backing: **partly fixed.** The place label is now backed (top right). Tags still overlap in the pack, and one tag sat on the wrong marble: "Glint" (green) is drawn on the purple marble in marble_s3_3, and "Cobalt" sits on your own red marble.
3. The start pad was chequered like the finish: **fixed.** It's now a striped pad in the theme colour (marble_q_1, marble_s2_1).
4. The menu ran off the bottom: **fixed.**

## New findings
1. **The course intro is white outlined text on a pale sky** (medium-low; marble_q_1, marble_s2_1). "TIDE KEYS / An island hop, an ice sheet, a shortcut and a post forest" is half-transparent and hard to read. It's the one line that tells you what's coming.
2. **Bots are DNF'd 5 s after you finish** (`BOT_GRACE := 5.0`, marble_server.gd:33). On 2 of 3 Quick Race courses every bot is "DNF" (marble_q_5). That's efficient solo, but the results read as "everyone else crashed" and points are halved for all of them (low).
3. **Standings sort by this race but show match points** ("2 Player185 10" under "1 Pebble 2", marble_q_6). Labelled, but it reads oddly mid-race (low).
4. Easy bots: course 1 the autopilot won by over 5 s; course 2 the bots were within 4 s (marble_q.log). With normal bots (seed 907) the autopilot was 5th at 16 s and won by 1.8 s; that was a good race (info).

## Fun check
The generated courses are bright, varied by theme, and now long enough to have a middle. Six marbles jostling at the start pad is a fun first 5 seconds. But without anyone ever falling, the "no rails" promise doesn't land, and the moment of excitement is missing. A course feature that really punishes a bad line, or bots that take the shortcut risk, would fix it.

**Group fun: 6/10.**
