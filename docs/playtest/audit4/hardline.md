# Hardline (top-down arena shooter): audit 4 (main @ b1f8d5c)

Shots: `shots/hard_m_1.png` (menu), `shots/hard_how_1.png` (How to Play), and these runs in `shots/hardq/`:
- `q_*`: host + 5 easy bots, autopilot, first to 8, a shot every 3-4 s to 140 s. Results at `q_17`, map vote at `q_18`.
- `l_*`: autopilot at skill 0 vs normal bots, a loss.
- `w_*`, `w2_*`: autopilot at skill 2 vs easy bots, first to 6, two wins. Results at `w_4`.

Logs: `logs/hard_*.log`, no ERROR / SCRIPT ERROR / leak / ObjectDB / RID lines, `rejected=0`. The match loop ran COUNTDOWN > PLAYING > RESULTS > VOTE > COUNTDOWN on every run.

## Newcomer read
- The menu is still the most polished in the collection: PLAY · QUICK MATCH, the "PLAY drops you into a game…" line, the avatar and name, and the chips (Deathmatch · Random arena · 5 easy bots · Fog of war).
- How to Play is keycaps for keyboard and pad, 4 mode cards and 3 tips. It fits.
- In game: you're shot within 3 s ("Bolt ⊗ Player719" in the kill feed at 6 s, hardq/q_2), and pickups and bounties are announced ("SHOTGUN", "BOUNTY ON TAZ", q_5, q_15).

## Audit-3 issues
1. PLAY and ALL GAMES both look focused: **not fixed.** ALL GAMES keeps its teal highlight bar with "14 games" while PLAY has the focus glow (hard_m_1). On the How to Play page, three items look selected: PLAY (red), HOW TO PLAY (the focus) and ALL GAMES (teal) (hard_how_1).
2. The footer key hints overprint the panel's bottom border: **not fixed** ("↑↓ Navigate · Enter Select · Esc Back" sits on the panel's bottom edge, hard_m_1 and hard_how_1).
3. The HUD is dense for a first-timer: **unchanged** (2 power-up timers, a kill feed, a 7-slot weapon bar, q_3) (low).
4. Your own name over your character instead of YOU: **not fixed** ("Player719" over your character and in the kill feed, q_3, q_5).

## Round 4 asks
- **YOU naming: only partly.** Hardline is now the one game that doesn't say YOU in play. The results podium, ranking and award cards show your profile name (Player719 / Player151). Your award card has a small yellow "YOU" tab and your ranking row is framed (q_17, w_4). With a real profile name this is less bad (the hub now asks for one), but every other game says YOU.
- **Loud win:** yes. A red "YOU WIN!" title over the podium, crown and award cards (w_4).
- **How close on a loss: no.** The loss screen is "TAZ WINS THE MATCH / Deathmatch · Foundry · first to 8 frags" (q_17). Nothing says "you were 2nd, 3 frags behind". Other games now do this.
- **Solid plates:** the in-game callouts (SHOTGUN, BOUNTY ON TAZ) are outlined text over the arena with no plate. They read well on the dark floors I saw, but they're the one exception to the plate rule (q_5, q_15) (low).
- **Exciting within 10 s:** yes. Shots are fired by about 3 s, and the first death happens before 6 s.
- **Varied first look:** the quick rules say "Random arena", and the maps differed between runs (Foundry, Reactor).

## New findings
1. **The winner can pass the frag limit**: "first to 6 frags" with the winner on 7 (w_4). Two frags in the same moment probably both count. It looks like a bug on the results screen (low).
2. **The map vote shows no "you voted" state** in the autopilot runs (all "no votes" with 10 s left, q_18). That's fine for a person, who presses 1-4. The vote cards are clear, with a minimap, players and theme (positive).
3. **The match-end screen is excellent otherwise:** a podium with player figures, a full ranking with BOT tags, and an award card for everyone ("TRIED · 1 frag · respect · And that's what counts"). It's the best results screen in the collection for "everyone gets a moment" (positive).

## Fun check
Still instant action with real drama (bounties, revenge, kill feed), and a 25 s results → vote → countdown loop that keeps a group playing. Round 4 passed it by: it's now the only game without YOU in play and without a how-close line on a loss. That's a small gap in feel, not in fun.

**Group fun: 9/10 (audit 3: 9, no change).**

## Top 3 open issues
1. No YOU in play (your name over your character and in the kill feed), and no how-close line on a loss: "TAZ WINS THE MATCH" says nothing about you (low-medium; q_5, q_17).
2. Two menu items still look focused (PLAY and ALL GAMES), three on How to Play (low; hard_m_1, hard_how_1).
3. The footer hints overprint the panel border, and the winner can end on more frags than the limit ("first to 6", 7 frags) (low; hard_m_1, w_4).
