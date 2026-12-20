# Teeterline (physics tower stacker): audit 4

Shots: `shots/stack_m_home_1.png`, `shots/stack_m_howto_1.png`, `shots/stack_q_1..13` (seed 11, 3 easy bots, autopilot, mixed: race round 1 → survival round 2 → race round 3, 4-170 s), `shots/stack_sv_1..5` (seed 4242, survival-only countdown), `shots/stack_w_1..6` (seed 907, race, first to 1 win: the finish and the match podium). Logs: `logs/stack_*.log`, clean (rejects 0). Race rounds took 25.4 s and 35.3 s, both won by an **easy bot** (Gable, Cornice). Survival took 110 s, and the autopilot was out first. There were 24 hexes in about 3 minutes.

## Newcomer read
- Menu: PLAY · EASY BOTS. How to Play is 6 bullets (about 190 words) and still a wall of text, but it fits and is accurate.
- The countdown now explains the round on two plated lines ("First to stand over the ribbon for 3 s wins" / "Hexes from rivals can knock you down", stack_q_1). The survival round is just as clear (stack_sv_2).

## Audit-3 issues
1. Survival intro clipped ("…standing wi"): **fixed.** It's two short plated lines: "Last tower standing wins: you have 3 lives" / "A collapse (blocks falling off close together) costs one" (stack_sv_2).
2. Key hint drawn over your plinth every countdown: **partly fixed.** It's now on a dark plate and only shows during the countdown, but it still sits across the plinth and the bottom of your tower (stack_q_1, stack_sv_2) (low).
3. No "why did my tower fall" cue: **fixed.** "-1 ♥ the GUST hex did it" appears on your pane after a hex-caused collapse (stack_q_8). The feed says "Gable hexed YOU: GUST", and a GUST 2 / RUSH ×2 tag sits under NEXT (stack_q_3, stack_q_7). The "-1 ♥" plate is translucent and was drawn over the bright moon in my shot, which made "it" hard to read (low).
4. No placing on your own pane: **fixed.** "1ST of 4" / "3RD of 4" plates under the hex meter (stack_q_2, stack_q_3).

## Round 4 asks
- YOU naming: yes (pane header, feed "Cornice hexed YOU", podium).
- Win / how close: excellent. "GABLE WINS ROUND 1 · YOU: 2ND, 4.2 m short of the ribbon" (stack_q_4), and "CORNICE WINS THE MATCH · YOU: 2ND, 0.1 m short of the ribbon · 0 of 1 round wins" (stack_w_6) on a podium. (Oddly, YOU shows 16.3 m on that podium while the ribbon is at 15 m and the line says "0.1 m short"; that may be the falling piece counted in the height, low.)
- Callouts on plates: yes, but see new finding 1.
- Excitement within 10 s: yes. Your first hex was sent at 4.5 s and you were hexed (RUSH) at 10.6 s (log).
- First look: the block deal is seeded. Rounds alternate a day sky (race) and night (survival); a third, dusk look appeared in survival-only mode (stack_sv_2).

## New findings
1. **Callouts stack over your own tower at the decisive moment** (medium; stack_w_3, stack_w_5). In the last seconds of a race, your pane carried "HEX READY: RUSH · press E / ENTER / Y", "RUSH drops a rival's next 3 pieces fast", "SENT RUSH → KEYSTONE" and a full-width "HOLD ON 0.6 s" band, all at once. Together they cover the top of your tower and the ribbon line, which is exactly what you need to watch. Each plate is solid, but four at once hide the play.
2. **"HEX READY … press E" stays up after you've sent the hex** (low-medium; stack_w_3: the meter is empty and "SENT FROST → CORNICE" sits right under "HEX READY: FROST · press E"). It's contradictory, and it's one of the plates in finding 1.
3. **The HEX READY banner spans the pane edge to edge** ("…ENTER / Y" touches the pane border at x≈970, stack_q_2) and covers the spawn area where the next piece appears (low).
4. After you're OUT in survival, your pane is a dimmed tower with a big OUT band for 30-60 s while the bots finish (stack_q_10 → stack_q_12) (low; there's no "watch who's left" prompt).
5. On the podium, "4. Gable" and "5.9 m · 9 pieces · 0 wins" sit far apart on one line and read as two unrelated items (stack_w_6) (cosmetic).

## Fun check
This is now one of the liveliest games: hexes start at second 4, towers really topple, every collapse says who did it, race rounds are 25-35 s, and the podium tells you exactly how close you were (0.1 m!). Easy bots can genuinely beat you, which keeps the start tense. The main problem is too many plates on your pane at the finish.

**Group fun: 8/10 (audit 3: 7).** The clipped intro, the "why did it fall" gap and the missing placing are all fixed, and the how-close feedback is excellent; stacked callouts at the finish keep it from a 9.

## Top 3 open issues
1. Up to four callouts stack over your tower and the ribbon in the final seconds (medium; stack_w_5, stack_w_3).
2. "HEX READY · press E" persists after the hex is sent, and the banner spans the whole pane over the spawn area (low-medium; stack_w_3, stack_q_2).
3. The "-1 ♥ the X hex did it" plate is translucent (unreadable over the moon), and the key hint still covers the plinth at the countdown (low; stack_q_8, stack_q_1).
