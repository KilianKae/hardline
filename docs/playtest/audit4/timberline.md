# Timberline (block-pull tower): audit 4

Shots: `shots/pull_m_home_1.png`, `shots/pull_m_howto_1.png`, `shots/pull_q_1..12` (3 easy bots, autopilot, `--pull-rounds=1 --pull-layers=12`, 5-184 s: your turns, bot turns, IT STANDS, a topple, the match podium, then match 2). Logs: `logs/pull_*.log`, clean (rejects 0, passes 0). Topples: Juniper after 11 turns (about 95 s), then Aspen after 6 turns in the next match. Note: `--pull --menu-page=home` saved no screenshot (`logs/pull_m_home.log`). Plain `--pull` works; that's a test-switch quirk, not a player issue.

## Newcomer read
- The menu is clean: "One tower, everyone's turn… Whoever topples it loses the round." PLAY · EASY BOTS fills the button.
- How to Play is 8 bullets, thorough but long. It now ends "Fewest topples wins", which matches the card.
- In game you get the first turn at about 6 s ("YOUR TURN · Sliding it out…", a 31 s ring clock, GRIP/SWAY meters, pull_q_2). The order panel says NEXT and "YOU · in 3".

## Audit-3 issues
1. IT STANDS dark green on dark forest: **fixed.** It's bright green on a solid dark plate (pull_q_6). The plate overlaps the left edge of the tower by about 80 px, and it was still up as the next player's turn ("JUNIPER'S TURN · Sliding it out…") began (low).
2. Long matches (about 8.5 s a turn, no topple in 13 turns): **partly fixed / not measured at defaults.** On 12 layers the tower fell after 11 turns (about 95 s) and after 6 turns. At about 8 s a turn, a default 3-round match on 15 layers is probably 5-7 minutes. That's still the slowest loop in my set.
3. Card "fewest topples" vs How to Play "most points": **partly fixed.** How to Play now says "Fewest topples wins", but the HUD and podium still count points ("1 pts · 3 pulls", "Level on points and clean pulls", pull_q_8) without saying a point means "you didn't topple" (low).
4. "Stray block cleared" and "You're up next" in small text: **fixed.** "You're up next, after Juniper" is a plated gold line (pull_q_6).

## Round 4 asks
- YOU naming: yes (the order panel, the podium "YOU 1 pts · 3 pulls", the turn banner).
- Win moment: "MATCH OVER · YOU SHARE 1ST! · Level on points and clean pulls" with a podium (pull_q_8). That's clear, though three podium blocks all labelled "1" look odd (they're correct for a 3-way tie).
- Callouts on plates: yes. The turn banner, IT STANDS and the feed are all plated.
- Excitement within 10 s: your first pull starts at about 6 s. Tension builds, but the first topple is about 1-1.5 minutes in.
- First look: the tower is the same every launch (seeded block lengths only). There's one scene, a dusk forest; the brief's "varied first look" doesn't really apply (info).

## New findings
1. **The results panel covers the scoreboard's points column** (the "1"s are half hidden under the panel's left edge, pull_q_8) (cosmetic).
2. **The IT STANDS plate overlaps the tower and outlives its turn** (pull_q_6) (low).
3. The podium shows "pts" while the rules say "fewest topples" (see issue 3) (low).

## Fun check
It's still the most tactile game here: a real wobbling tower, GRIP/SWAY meters, and the whole table watching one pull. The payoff text is fixed, and matches seem shorter, but it's slow-burn: about 8 s a turn and a minute or more to the first topple. It's great with friends who like tension, weak for a "something happens in 10 s" party.

**Group fun: 7/10 (audit 3: 7).** The readability fixes landed (IT STANDS, rule wording, "you're up next"), but the turn-based pace is unchanged.

## Top 3 open issues
1. The slow loop: about 8 s a turn, and a minute or more to the first topple (medium for a party; pull_q.log).
2. Points vs "fewest topples" framing on the HUD and podium (low; pull_q_8).
3. The IT STANDS plate overlaps the tower and lingers into the next turn, and the results panel clips the scoreboard (low/cosmetic; pull_q_6, pull_q_8).
