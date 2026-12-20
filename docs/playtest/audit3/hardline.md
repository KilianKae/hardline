# Hardline (top-down arena shooter): audit 3

Shots: `shots/m_hard_1.png` (menu), `shots/hard_q_*` (host + 5 easy bots, autopilot, 33 s). Log: `logs/hard_q.log` (no ERROR, SCRIPT ERROR or leaks; 17 spawns, 0 spawns in sight, first blood, revenge and bounty events within 30 s).

## Newcomer read
- The menu is the most polished in the collection. "PLAY / QUICK MATCH", with "PLAY drops you into a game on your network, or starts a match against 5 bots in seconds." It shows your avatar and name with Edit profile, and match chips (Deathmatch · Random arena · 5 easy bots · Fog of war) plus a tip line.
- In game: a fight starts within 2 s (hard_q_1: an "!" alert, Echo engaging). The HUD shows mode, frags and place, power-up timers, timer and goal ("First to 25 frags · Rook leads with 2"), a kill feed, HP/armour, and the weapon bar. Pickups are labelled on pick-up ("SHOTGUN").

## Audit-2 issues
None open.

## New findings
1. **Two menu items look focused.** PLAY has the gold focus frame, and ALL GAMES has a teal highlight bar with "14 games" (m_hard_1). A newcomer can't tell which one Enter will press (low).
2. **The footer key hints overprint the panel's bottom border** ("↑↓ Navigate · Enter Select · Esc Back", m_hard_1) (cosmetic).
3. **The HUD is dense for a first-timer**: 2 power-up timers, a kill feed, and a weapon bar with 7 slots, all at once. Experienced shooter players will be fine (low).
4. Your own name shows above your character ("Player868") instead of YOU, like most games here (low).

## Fun check
This is instant action, with readable fog-of-war lighting, bots that fight back, and kill-feed drama (revenge, bounty). It's the reference the other games should match for menus and onboarding.

**Group fun: 9/10.**
