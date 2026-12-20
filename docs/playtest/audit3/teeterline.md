# Teeterline (physics tower stacker): audit 3

Shots: `shots/m_stack_1.png`, `shots/h_stack_1.png`, `shots/stack_q_*` (3 easy bots, autopilot, warm-up → race round → survival round, 3-140 s), `shots/stack_h_*` (an idle human seat). Logs: `logs/stack_*.log` (clean).

## Newcomer read
- Menu: PLAY · EASY BOTS, and the panel explains "starts yours with 3 easy bots (they get harder as you win)". The home page itself has no rules line besides the tagline, so How to Play carries everything.
- How to Play is 6 long bullets (about 180 words, one of them the full key list). It's accurate and the collapse wording is now a single definition ("blocks falling off close together, within 2.5 s"), but it's a wall of text for a party.
- In game the first block falls at once during WARM-UP ("SPACE starts now"). The ghost outline shows where it lands, so the first 5 s are self-explanatory (stack_q_1, stack_h_2).

## Audit-2 issues
1. FROST callouts low contrast and overprinting the ribbon: **probably fixed** (callouts now sit on dark strips, e.g. the hex feed "Corbel hexed Player713: BLOAT" in stack_q_4). No FROST appeared in my run, so this is unverified for FROST itself.
2. "together" vs "one after another" wording: **fixed** (one definition in How to Play and in the survival intro).
3. Race rounds run long: **fixed.** Round 1 ended at 82.6 s, when the autopilot held the ribbon at 16.4 m. The race limit is now 2 minutes ("After 2 minutes the tallest tower wins").

## New findings
1. **The survival-round intro line runs off the left pane** (medium-low; stack_q_6). "A collapse (blocks falling off close together) costs a life. Last tower standing wi" is cut at the pane edge, right when a newcomer learns the new rules.
2. **The key hint is drawn across your plinth during warm-up and every countdown** ("A D / ← → move · W / ↑ turn · Q / . back · S / ↓ drop · E / ENTER hex", stack_q_1, stack_q_6). It's big white text over the red banner; useful once, but noisy (low).
3. **Hexes fly early and often** (15 hexes in about 2 minutes). BLOAT and GUST visibly wreck towers: Keystone collapsed from 4 m to a heap and the autopilot went from 11.9 m to 5.0 m (stack_q_4 → stack_q_5). That's great drama, but a newcomer won't know why their tower suddenly fell unless they read the feed (low).
4. The opponent panes are small (each about 310x420 px), and their heights are the only standings in race mode. There is no "1st / 2nd" placing on your own pane (low).

## Fun check
Lively, colourful, and physical: towers really wobble and topple, hexes create comebacks, and the switch from race to survival keeps round 2 fresh. Time to first action is about 3 s. Readable enough for a group; fix the clipped survival intro.

**Group fun: 7/10.**
