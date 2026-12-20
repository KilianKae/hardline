# Arcline (artillery): audit 3

Shots: `shots/m_arc_1.png`, `shots/h_arc_1.png`, `shots/arc_q_*` (2 easy bots, autopilot, 95 s, round 1 → round 2), `shots/arc_h_*` (human seat idle, 1 bot), `shots/arc_s2_*` (seed 4242). Logs: `logs/arc_*.log` (clean; 17 shots, 14 booms, 2 kills, 8 falls, 0 timeouts). Round 1 (3 cannons) was won after 16 turns, about 80 s.

## Newcomer read
- The turn panel is clear: ANGLE / POWER / 4 shells with counts and a one-line description ("Standard round. Unlimited."), a ring turn timer (20 s), and keys in the footer.
- The wind box has an arrow and a number. An aim-preview dotted arc shows the first part of your shot.
- When it's not your turn, a bottom bar says "CULVER IS AIMING 19" (arc_q_5). You always know whose turn it is.

## Audit-2 issues
1. The camera follows the shell and leaves no cannon on screen: **partly fixed.** On wide shots both cannons stay framed during flight (arc_h_2). But in arc_q_4 the camera tracks a bot shell and your own tank is cut off at the right edge (only "Play…" is visible).
2. Clouds draw over the scoreboard: **fixed.** The scoreboard sits on top. But clouds now draw over the ROUND 2 / FROST VALLEY banner (arc_q_7).
3. YOUR TURN shows only 1.2 s: **fixed.** "YOUR TURN" stays above the panel for the whole turn (arc_h_3 and arc_h_4, 8 s apart).

## New findings
1. **The round banner is translucent grey on the night sky** ("ROUND 2", with an olive-translucent "FROST VALLEY", arc_q_7). It's the weakest announcement in the game, and clouds overlap it (low-medium).
2. **The theme order is fixed:** `style = (round - 1 + match_no) % 4` (`arc_server.gd:395`). Every first match opens on Red Mesa, then Frost Valley, and so on. All 3 runs started on Red Mesa. Terrain shapes do vary by seed (arc_h_2 vs arc_q_3 vs arc_s2_2), so it's fair and varied in shape but always the same first look (low).
3. **Your tank is labelled with your generated name** ("Player415"), not YOU. A red triangle marks it on your turn only (low).
4. On one hit tank, the name tag looks overprinted by an X/target glyph ("Drake", arc_q_5). I couldn't confirm what it is at this resolution (cosmetic).
5. Destructible terrain is satisfying: craters and caved-in ledges are visible after a few shots (arc_q_3/6) (positive).

## Fun check
This is classic, readable artillery with good turn coaching. It's turn-based, so with 4 friends there's 20 s of watching per turn, which is fine for a couch group shouting at each other. The first excitement (the first hit) comes about 20-30 s in.

**Group fun: 7/10.**
