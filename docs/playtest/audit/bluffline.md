# Bluffline (liar's dice) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/dice_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/dice_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/dice_game_1.png / _2.png (reveal and count), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/dice_game_3.png (new round), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/dice_human_1.png / _2.png (no --bot: a human's opening turn at 15 s and 35 s)
Runs: `--dice --host --bot --dice-bots=3` and `--dice --host --dice-bots=3`. Logs: no errors.

## Newcomer read
Strong. The card, the menu's "CALL THE BLUFF" paragraph (with the "four 5s" example) and How to Play (key table plus 4 bullets) teach liar's dice from zero. The human bid panel is excellent: a big quantity, a face picker, BID [ENTER], LIAR! [L], SPOT ON [E], and the line "you hold 2 of them · 20 dice in play", which does the maths for you.

## Findings
1. **Your opening turn isn't called "your turn"** (low-medium). The centre says "NO BID YET / Player017 opens" in red with your generated name. A newcomer may not realise Player017 is them. Say "YOUR TURN: open the bidding".
2. **Long idle opening** (low). The human screen is unchanged from 15 s to 35 s while the turn bar drains. That's fine for a human, but there's no nudge ("pick a number, press ENTER").
3. **The menu line "1s plain · SPOT ON on"** is unexplained jargon on the home page (low).
4. **The bid panel covers the bottom rim and your cup's dice** (cosmetic).
5. "Bid sent…" in red floats over the table rim after a bot-controlled bid (cosmetic, dice_game_3).
6. Back button labelled HARDLINE (SHOOTER).

## Fun check
It looks great: a 3D felt table, cups, dice lit up and counted one by one on reveal (the big counter ticks 0→5 as dice highlight, which builds tension), and a bid history. This is one of the most ready games for a group.

- Start-screen card uses the placeholder generic letter vignette (GamePreview only draws real art for shooter/race/tilt/keep/pitline/marble). See /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/hub_scene_1.png.
