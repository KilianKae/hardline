# Pitline (tilt-maze race): audit 4

Shots: `shots/pit_m_home_1.png`, `shots/pit_m_howto_1.png`, `shots/pit_q_1..9` (`--pit-quick`, seed 11, 3 easy bots, autopilot, first to 3: Birch Run → Cherry Switchback → Oak Warren → the next match's Maple Run), `shots/pit_s4242_1..5` (seed 4242, Cherry Garden, first to 1: match-win banner, then Maple Warren), `shots/pit_s907_1..4` (seed 907, Cherry Switchback, idle human). Logs: `logs/pit_*.log`, clean (rejects 0, geo_bad 0).

## Newcomer read
- The menu is still the best-looking in the set. "VS EASY BOTS · A FRESH MAZE EVERY ROUND" sits under PLAY. How to Play is 6 bullets and now explains jolts ("a rival's checkpoint nudges your ball a little, never straight into a hole"). It fits the panel.
- The intro plate ("MAPLE RUN · Easy · Long lanes, a doorway at each end." with the countdown digit) is on a solid dark plate below the board (pit_q_9).

## Audit-3 issues
1. No marker on your own ball: **fixed.** A gold "YOU" label with a heart pointer, plus a white ring, sits on your ball (pit_q_2, pit_q_3, pit_s907_4). The standings call you YOU.
2. Easy bots lose by 4-8 s (a solo time trial): **not fixed, arguably worse.** The autopilot won 3-0 by 8.4 s, 9.4 s and over 10 s (bots inside the 10 s grace or not at all, pit_q.log), and by 7.0 s on seed 4242. When the human is idle, the easy bots are very slow: at 0:34 none of them had passed checkpoint 1 (pit_s907_4). So the first match is still a solo time trial with ghosts far behind.
3. Easy-tier mazes repeat (the Switchback family): **partly fixed.** Easy boards seen: Birch Run, Cherry Garden, Cherry Switchback, Maple Run, Maple Warren. Warren and Garden are new shapes (rooms, a centre spine). But Birch Run and Maple Run are the same two-long-walls layout mirrored (pit_q_2 vs pit_q_9), and seed 907 still gives the audit-3 Cherry Switchback.
4. "Jolt" isn't explained in the HUD: **partly fixed.** How to Play explains it. The in-game feed still says "Gimbal at 1, 1.2 s behind you: jolt!" with no hint of what happened to your ball (pit_q_3).

## Round 4 asks
- YOU naming: yes, on the ball, the standings, the feed ("YOU finished 0:11.59") and the results.
- Win moment: the round win is a big plate ("YOU WIN THE ROUND! · You won by 8.4 s over Ratchet" with a table, pit_q_5). **The match win is only a bottom strip** ("YOU WIN THE MATCH! · BY 7.0 s", pit_s4242_3), smaller than the round win (low).
- Callouts on plates: mostly. But see new finding 1.
- Excitement within 10 s: the race starts at 9.2 s after launch, and the pack bumps at the start. Jolts come at about 8 s. With easy bots the race itself is not close.
- First look: fresh mazes vary by seed; the easy tier mixes 4 families.

## New findings
1. **A translucent "FIRST TO 2" callout fades over the top of the board** (low-medium; pit_q_3, crop `z_pit_first.png`). It's olive text on a see-through plate, over the maze. It means "first to checkpoint 2", but next to the HUD's "FIRST TO 3 WINS" it reads like the match target changed.
2. **The new match keeps last match's win pips**: at "ROUND 1 · MAPLE RUN" your row still shows 3 gold pips (pit_q_9) (low; it may reset at GO).
3. **Bots crowd your start**: the "Ratchet +2" / "Gimbal +2" pack tag sits directly under your YOU label at the start (pit_q_9, pit_s4242_4). It's readable, but busy (cosmetic).

## Fun check
Gorgeous and readable, and your ball is now unmistakable. The round-win panel is loud. But easy bots still trail by 7-10 s, so a newcomer's first match is a solo time trial. Alone with friends it's a tense, quick race; against bots it lacks a rival.

**Group fun: 7/10 (audit 3: 7).** The YOU marker and win panel are fixed, but easy bots are far behind and the mazes still partly repeat, so the excitement depends on bringing friends.

## Top 3 open issues
1. Easy bots finish 7-10 s behind the autopilot, and are very slow when you're idle; there's no real race in the first match (medium for "exciting first 30 s"; pit_q.log, pit_s907_4).
2. The translucent, ambiguous "FIRST TO 2" checkpoint callout over the board (low-medium; pit_q_3).
3. Easy-tier repetition (Birch Run vs Maple Run mirrored; seed 907 = Cherry Switchback again), and a match-win strip quieter than the round win (low; pit_q_2, pit_q_9, pit_s4242_3).
