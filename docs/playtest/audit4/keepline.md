# Keepline (four-keep paddle game): audit 4

Shots: `shots/keep_m_home_1.png`, `shots/keep_m_howto_1.png`, `shots/keep_q_1..11` (QUICK GAME ladder, `--keep --host --bot --keep-quick --keep-bots=3`, best of 3, 4-175 s: round 1, round 2, match won, match 2 starting), `shots/keep_w_1..8` (best of 1, autopilot: YOU WIN THE MATCH podium), `shots/keep_l_1..7` (best of 1, idle human: your keep falls, Quartz wins). Logs: `logs/keep_*.log`, clean. Round lengths: 63.0 s and 53.9 s (best of 3), 71.6 s and 56.6 s (best of 1). The first touch was 6.4 s after the scene opened.

Note: `--keep-quick` alone (with `--keep`) only opens the menu; you also need `--host` (my first run, keep_q from 0-10 s, stayed on the menu).

## Newcomer read
- **The QUICK GAME button's "vs EASY BOTS" tag is overprinted by the word GAME** (medium-low; keep_m_home_1, crop `z_keep_tag.png`). The "vs" sits under the "E". It's the first thing a newcomer reads, on the main button of every Keepline menu page.
- The home paragraph and the "Best of 3 rounds · power-ups on · easy bots" line are good. How to Play (keys table, BLOCK / CATCH / SURVIVE, a "round heats up" paragraph) fits and is clear.

## Audit-3 issues
1. Sparks (about 8 px) and wards are tiny: **fixed for sparks.** Sparks are now about 20 px with a dark rim and a coloured comet tail (keep_q_2, keep_q_5). They read at a distance. Wards are still thin arcs, but they're bright and have end caps.
2. An idle newcomer is breached by 0:25, and CATCH READY is small teal text: **partly fixed.** BREACH is still on the plate by 0:20 (keep_l_2). The promised "HOLD SPACE TO CATCH" hint at your keep didn't appear in my 0:05 or 0:20 shots of an idle player (unverified; it may show briefly from 0:06). CATCH READY is still small teal text in the plate.
3. Round-end and match-end feedback unverified: **verified, and good.** "YOU WIN THE MATCH!" with an animated podium (YOU on the gold block), rounds / keeps broken / bricks table, PLAY AGAIN / LEAVE GAME, and "next match in 11" (keep_w_6, keep_w_7). A loss shows "QUARTZ WINS THE MATCH · You came 4th · one round off the win" (keep_l_5).
4. Rounds run 70-100 s: **partly fixed.** I measured 54-72 s (4 rounds). That's shorter, but still about a minute per round.

## Round 4 asks
- YOU naming: the podium, the table and the feed say YOU ("YOU broke Basalt's keep"). The plate shows "Player341 · YOU" (name plus tag), which is fine.
- How close: "one round off the win" for a player who was knocked out first and broke 1 brick (keep_l_5) is technically true in best of 1, but it isn't a "how close" moment (low).
- Callouts on plates: the phase callouts and MEND pill are plated. The feed lines top-right ("Quartz's keep is breached", "YOU broke Basalt's keep") are bare coloured text, but on the dark backdrop they read (cosmetic).
- Excitement within 10 s: yes. Four sparks are in play at 0:04, one aimed at you (keep_q_2).
- Bigger sparks, shorter rounds: bigger sparks yes; shorter rounds only partly (54-72 s).

## New findings
1. **The QUICK GAME tag overlap** (above): medium-low, because it's on the main button.
2. **The power-up's description runs into the opposite ward and keep** ("a longer ward for 10 s: send a spark through it" runs to Quartz's ward at x≈1080, keep_q_6) (cosmetic).
3. **After you're knocked out, you watch 20-40 s of bots** with only a red footer line ("YOUR KEEP FELL · watching till the round ends", keep_l_3). Against easy bots an idle or new player is out by about 0:35 (low; the cost of a minute-long round).
4. The match podium briefly shows only the 2nd block and a red bar while it animates in (keep_w_6) (cosmetic, transient).

## Fun check
It's chaotic from second 1, sparks now read on a TV, the phase ladder keeps raising the stakes, and the podium gives a proper ending with an immediate next match. It's still a minute-plus per round, and a beginner who's out early watches bots, but it's a solid party game now.

**Group fun: 7/10 (audit 3: 6).** Bigger sparks and a loud podium fix its two worst problems; long rounds and early knockouts keep it mid-table.

## Top 3 open issues
1. The "vs EASY BOTS" tag is overprinted by "QUICK GAME" on the menu (medium-low; keep_m_home_1, z_keep_tag.png).
2. Rounds are still 54-72 s, and a knocked-out newcomer spectates for 20-40 s with no catch coaching visible (low-medium; keep_l_2, keep_l_3).
3. The "how close" line on a loss is generic ("one round off the win" for 4th place), and the power-up text runs into a keep (low; keep_l_5, keep_q_6).
