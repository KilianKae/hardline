# Skidline (kart racing): audit 3 (main @ ded3617)

Shots: `shots/m_race_1.png` (menu), `shots/h_race_1.png` (How to Drive), `shots/race_q_*` (Quick Race on the SkillLadder, 5 easy bots, 175 s: Greenhill Ring 5 laps, then Neon Eight 4 laps), `shots/race_r1_*`, `race_r2_*`, `race_r3_*` (generated seeds 11, 4242 and 907, 1 lap each, results screens). Logs: `logs/race_*.log`, no ERROR, SCRIPT ERROR or leak lines.

## Newcomer read
- The card ("Top-down kart racing with items and drift boosts", "First across the line after the last lap") and the menu are plain and obvious. The QUICK RACE button carries an "EASY BOTS" tag. The bots stepper now says "Auto (5 bots)".
- How to Drive is a clean keyboard and gamepad table plus 5 bullets (drift, slipstream, pads, items, bumping). It still never says how many laps or that items come from "?" boxes, but the card covers the goal.

## Audit-2 issues
1. Home panel cut off on the right at 1600x900: **fixed.** The whole home page, the records grid included, fits (m_race_1).
2. The bots stepper says "No bots" while 5 bots join: **fixed** ("Auto (5 bots)").
3. Quick Race picks a generated track only 25% of the time: **fixed in code** (`race_menu.gd:16 QUICK_FRESH := 0.75`). My one ladder Quick Race happened to draw Greenhill Ring, then auto-chained to Neon Eight.
4. GO! / GOTCHA! callouts cover your car: **fixed as far as I saw.** The light gantry and track name sit under the grid (race_r1_1), and no callout covered the car in 12 shots.
5. OIL SLICK item label purple on sand and clipped: **partly fixed.** It is no longer clipped by the bottom edge, but the purple-on-black label still sits under the item box on the bare track background with no backing (race_q_4, on grass).

## New findings
1. **Results say "Player231", not YOU or "YOU WIN"** (low). The results table highlights your row, but there is no headline, no "easy bots → normal next time" ladder line and no podium moment. After winning by 5-6 s nothing celebrates it (race_r1_3, race_r3_3).
2. **Easy bots get lapped.** The autopilot lapped all five easy bots by lap 4 of 5 on Greenhill (race_q_4, "+1L" for everyone). A real newcomer is slower than the autopilot, so this may be right for a first race, but the ladder has to step up quickly or the pack disappears after one lap (low, worth checking with the human model).
3. **Generated circuits read as similar blobs.** Seeds 11, 4242 and 907 gave a neon city ring, a grass kidney and a magma loop. The themes differ strongly, but all three are smooth single loops with no crossing and few tight hairpins (minimaps in race_r1_1, race_r2_2, race_r3_2) (low).
4. The oldest kill-feed line ("Player799 oiled Ziggy") is drawn without a backing and fades into the grass (cosmetic, race_q_4).
5. An item box sits half under the race-timer panel on Random #907 (cosmetic, race_r3_2).

## Fun check
Within 3 s you are in a tight six-car grid with a light gantry, and by second 6 you are trading paint for a place. Drift smoke, boost pads, items and a live gap ladder give constant feedback, and laps of about 13-17 s keep races near a minute. The "next race in 4" auto-chain gives an obvious reason to keep going. It is still the most "real game" of the collection. Weak spot: winning feels flat (no YOU WIN, no ladder message).

**Group fun: 8/10.**
