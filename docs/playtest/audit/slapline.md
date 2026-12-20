# Slapline (card slapping) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/slap_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/slap_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/slap_game_1.png (t≈12 s), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/slap_game_2.png (t≈35 s), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/slap_game_3.png (JACK! slap, t≈62 s)
Run: `--slap --host --bot --slap-bots=3`. Log: no errors.

## Newcomer read
Very good. The card and menu blurb name the three patterns, How to Play explains auto-flipping, what to slap, the wrong-slap penalty, slapping back in, and sudden death. In game the left column permanently shows SLAP ON: JACK / PAIR / SANDWICH with mini card examples, and "Wrong slap: 1 card under the pile". A newcomer knows what to look for at all times. The red SPACE key cap under your stack is a nice touch.

## Findings
1. **The slap result line is unreadable** (medium). "Player076 takes 2 · 0.28 s" is red on top of the yellow JACK! banner and the red hand (slap_game_3). Put it below the banner on a dark backing.
2. **Sudden death clock framing** (low). The HUD's biggest number is "TIME TO SUDDEN DEATH 2:52", which makes the game feel like a countdown, but sudden death only changes penalties.
3. **The SANDWICH label nearly touches its box edge** (cosmetic). "same rank, one between" runs to the panel border.
4. Fine: card art and readability are strong (the queen card, rank indices), and stack counts sit next to each name.
5. Back button labelled HARDLINE (SHOOTER).

## Fun check
Fast and readable, with good party energy. The bot playing the local seat dropped from 24 to 8 cards in 60 s, so bots are competitive.

- Start-screen card uses the placeholder generic letter vignette (GamePreview only draws real art for shooter/race/tilt/keep/pitline/marble). See /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/hub_scene_1.png.
