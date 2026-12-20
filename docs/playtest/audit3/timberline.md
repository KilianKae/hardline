# Timberline (block-pull tower): audit 3

Shots: `shots/m_pull_1.png`, `shots/h_pull_1.png`, `shots/pull_q_*` (3 easy bots and the autopilot, 5-112 s), `shots/pull_h_*` (human seat, idle). Logs: `logs/pull_*.log` (clean).

## Newcomer read
- The card says "Topple it and you lose the round. Fewest topples wins". How to Play ends with "The rest score; most points wins", and the HUD shows points. Two framings of the same rule; pick one (low).
- How to Play is 8 bullets (GRIP, SWAY, short blocks, DOWN pips, the clock). It's thorough but long. The in-game key strip ("ARROWS / WASD or the MOUSE choose · Q E turn the tower · SPACE or CLICK take hold", pull_h_2) is what a newcomer will actually use, and it's good.

## Audit-2 issues
1. The turn banner covers the top of the tower: **fixed.** It's a top-right plate now ("HAZEL'S TURN · Setting it down", pull_q_3).
2. How to Play contradicts the idle-pass rule: **fixed** ("an untouched turn is a pass, once a round").
3. "IT STANDS" covers the tower: **fixed** (it's drawn left of the tower), but see new finding 2.

## New findings
1. **The human really does get the first turn.** YOUR TURN shows at about 7 s with a 35 s ring clock and the key strip (pull_h_2). Time to first action is excellent for a turn-based game.
2. **"IT STANDS" is dark translucent green with a dark outline on the dark forest** (low; pull_q_6). It's the one moment of relief after a tense pull, and it barely reads.
3. **Rounds are long with 4 players.** There were 13 turns in about 110 s (about 8.5 s per turn) with no topple yet (`turn 14, rounds played 0`, pull_q.log). A best-of-3 at this pace is probably 8-12 minutes (info; not measured to the end).
4. The "1 stray block cleared away" note and "You're up next, after Birch" sit bottom-left in small yellow/grey text (pull_q_5/6); fine, but easy to miss (cosmetic).

## Fun check
The most tactile game in the set: a real tower that leans, a cyan ring on your block, GRIP and SWAY meters. With friends watching someone pull, the tension is real. It's slow-burn rather than instant fun, and the payoff text (IT STANDS) is weak.

**Group fun: 7/10.**
