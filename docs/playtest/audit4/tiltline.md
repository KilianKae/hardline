# Tiltline (3D ball-on-rod arcade): audit 4

Shots: `shots/tilt_m_home_1.png`, `shots/tilt_m_howto_1.png`, `shots/tilt_q_1..7` (seed 11, 3 easy bots, autopilot, a 2-minute round: practice, countdown, 1:53, 1:28, 0:05, results), `shots/tilt_s4242_1.png`, `shots/tilt_s907_1.png`, `shots/tilt_snone1_1.png`, `shots/tilt_snone2_1.png` (board 1 at the countdown on two fixed seeds and two unseeded launches). Logs: `logs/tilt_*.log`, clean. `tilt_q`: 17 jolts in the 2-minute round (the first at 9.3 s), 23 targets, 4 misses, rejected/fixes/clamped all 0.

## Newcomer read
- The menu copy and How to Play (7 bullets, keys at the bottom) are clear and fit. "No AI players" in the stepper is the automated-run default, not an issue.
- How to Play does **not** mention jolts or the rival boards, the round-4 feature that makes this a group game (low).
- In game: the left plate says "RACEWAY · STAR 1 / 10", with the timer and a bonus bar. The board intro plate ("RACEWAY · board 1 · zigzag stars") and the countdown digit are clear (tilt_q_2).

## Audit-3 issues
1. Footer key hint overprints SCORE/BONUS late in the round: **fixed.** The hints step aside after 20 s (tilt_q_4, tilt_q_6 have none), and at 0:05 the camera stays put. The score now lives in the left plate, which nothing overlaps.
2. Board 1 is TERRACES or STARFIELD 75% of the time: **partly fixed.** The first style changed: seeds 11, 4242 and 907 all opened on **LANES (RACEWAY)**, and two unseeded launches both opened on **CHEVRONS (HERRINGBONE)** (`[tilt-geo]` lines). So 5 launches gave only 2 styles. The two styles look clearly different (teal lanes vs pink chevrons, tilt_q_2 vs tilt_snone1_1), but three fixed seeds giving the same style is a 1-in-16 coincidence at "each as likely". The "differs from the last game" rule needs saved settings, which automated runs skip, so I couldn't verify it.
3. No player interaction: **fixed (in a light form).** Every star jolts the player just ahead of (or behind) you. "YOU jolted Comet" shows in the right-hand feed on a plate, and "JOLTED! · Comet's star bumped your machine" in a big left plate (tilt_q_4, tilt_q_6). Two live rival boards sit right of your machine ("2nd Comet 4,064 · 6★", with a YOUR STARS JOLT tag on the one you hit, tilt_q_3).
4. Narrow 360 px playfield on black: **partly fixed.** The playfield is now about 450 px wide, and the side areas hold the plates and rival boards, so the screen reads as used. The holes are still small at couch distance.

## Round 4 asks
- YOU naming: yes, in the standings, the feed and the results.
- Win moment: "YOU WIN! · Time's up · 6,395 ahead of Comet" on a big gold-framed plate (tilt_q_7). It covers the whole board, which is right at that point.
- Callouts on plates: yes, all of them.
- Excitement within 10 s: the first star and first jolt come around 9 s.
- First look: see issue 2 (two styles in 5 launches).

## New findings
1. **The jolt is a felt nudge, not a visible event on the rival board** (low). On the small rival boards, a jolt you send is only a colour flash. The kick itself (0.06 m/s) is small enough that a friend may not notice they lost a ball because of you. The feed and JOLTED! plate carry the drama.
2. **During practice the standings show only YOU, while the rival boards show "2nd Comet / 3rd Rigel"** (tilt_q_1) (cosmetic).
3. **The practice board differs from round board 1** (HERRINGBONE practice → RACEWAY round, tilt_q_1 vs tilt_q_2). That's fine, but a newcomer learns one board and then plays another (info).
4. In the last seconds the whole playfield is washed peach-red (tilt_q_6). It reads as "hurry", but it lowers hole contrast exactly when you're under pressure (low).
5. How to Play doesn't explain jolts (low; see Newcomer read).

## Fun check
It's still mainly a skill toy, but now you see two rivals' boards live, your stars visibly hurt the player above you, and "JOLTED!" gives a reason to shout at a friend. With a clear YOU WIN, it has gone from "solo with a standings panel" to "light party arcade".

**Group fun: 6/10 (audit 3: 5).** Jolts and rival boards add real interaction and the win screen is loud, but the effect is subtle and the core loop is still solo concentration.

## Top 3 open issues
1. The jolt's effect is subtle: you can't easily see what your jolt did to a rival (low-medium for "group fun"; tilt_q_4).
2. First-look variety: only 2 board-1 styles over 5 launches (RACEWAY ×3, HERRINGBONE ×2) (low; tilt_q_2, tilt_s907_1, tilt_snone1_1).
3. How to Play omits jolts and rival boards, and the practice standings omit the bots (low; tilt_m_howto_1, tilt_q_1).
