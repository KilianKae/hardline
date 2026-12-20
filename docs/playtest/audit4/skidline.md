# Skidline (kart racing): audit 4 (main @ b1f8d5c)

Shots: `shots/race_m_home_1.png`, `shots/race_m_howto_1.png`, `shots/race_q_1..6` (ladder Quick Race, autopilot, 5 easy bots, Random #11, 2 laps → results → track vote), `shots/race_s4242_1..3` (Random #4242, volcano), `shots/race_s907_1..3` (Random #907, meadow figure-eight), `shots/race_lose_1..3` (hard bots, `--self-skill=0`, Random #77, a 3rd-place finish). Logs: `logs/race_*.log`, no ERROR / SCRIPT ERROR / leak / ObjectDB / RID lines. `[race] timing`: lights out 7.7 s after the scene opened, first bump 1.7 s and first place gained 1.2 s after lights out.

## Newcomer read
- The menu is unchanged and clear: QUICK RACE · EASY BOTS, "Auto (5 bots)", the daily track, records. How to Drive now opens with "RACE: 3 to 5 laps, about a minute. First across the line after the last lap wins" and says items come from "ITEM BOXES (?)". Both audit-3 gaps are closed.
- In the race the standings call you **YOU** (race_q_1), and the warm-up plate lists every key on a solid dark plate.

## Audit-3 issues
1. No YOU / WIN headline or podium on results: **fixed.** A big "YOU WIN!" plate drops over the track at the line (race_q_4, race_s907_3), with "YOU finished 1ST" and "Next race: NORMAL BOTS" in the feed. The results say "YOU WIN! Won by 4.93 s over Pip" with "You beat them: NORMAL BOTS next race" (race_q_5). A loss reads "YOU FINISHED 3RD · 0.17 s behind Kilo in 2ND. Ziggy won, 0.90 s ahead." (race_lose_2). That's the best "how close" line in my seven games.
2. Easy bots get lapped: **partly fixed.** Over 1-2 laps the easy pack finished 3-10 s behind the autopilot (race_q, race_s4242, race_s907 logs). At about 4-5 s a lap, a 5-lap Quick Race would still put the back of the pack close to a lap down. The ladder now steps up after one win, which limits it to the first race.
3. Generated circuits are similar blobs: **mostly fixed.** Random #907 and the vote options #95497 / #22814 are figure-eights (race_q_6, race_s907_1). Random #77 is a crossing X-flyover (race_lose_2), and #4242 is a volcano S-bend. Some fresh options are still plain blobs (#1942 and #37878, race_lose_3).
4. OIL SLICK label had no backing: **not seen** (no oil was held in my shots).
5. Kill-feed line without backing: **fixed.** "Mako rocketed Kilo" sits on a dark pill (race_q_3).
6. Item box under the race-timer panel: not seen on these seeds.

## Round 4 asks
- YOU naming: yes, in the standings, the feed, the results and the line banner.
- Loud win / how-close: yes (see above). It's the best implementation in my set.
- Callouts on solid plates: yes, every one I saw.
- Excitement within 10 s: the first bump is 1.7 s after lights out, and 6 cars start in a tight grid.
- First look differs: Quick Race picked Greenhill (handmade) on one launch, and fresh circuits otherwise. Themes look like their names (neon city, volcano with lava pools, meadow with trees).

## New findings
1. **The lap-split pill shows through the finish pill** (cosmetic; race_q_4, crop `z_race_pill.png`). A green "-2.0…" split is drawn under "1ST · 0:30.10", and both are legible as overlapping text.
2. **The YOU WIN! plate covers about a third of the track** above your car for its whole display (race_q_4, race_s907_3). The car isn't covered, and the race is over for you, but cars behind you drive under it during the 20 s grace (low).
3. On the results, a faint duplicate of the best-lap value shows behind the YOU row's BEST LAP cell (race_lose_2) (cosmetic).

## Fun check
Instant grid racing with bumps in the first two seconds, items and drift sparks, and now a proper payoff: a big YOU WIN!, the margin, and a ladder line that tells you what's next. Losing by 0.17 s is spelled out, which makes you want the rematch. Fresh circuits now include figure-eights and crossings.

**Group fun: 9/10 (audit 3: 8).** The missing win moment was its one weakness, and it's now the reference implementation for the collection.

## Top 3 open issues
1. Easy bots can still fall about a lap behind over a 5-lap race (low; logs show 4-10 s gaps after 1-2 laps).
2. Some fresh circuits are still plain blobs (race_lose_3 vote: #1942, #37878) (low).
3. The finish pill overprints the lap split (race_q_4), and the YOU WIN! plate sits over the track during the grace period (cosmetic).
