# Keepline (four-keep paddle game) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/keep_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/keep_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/keep_game_1.png (0:05), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/keep_game_2.png (0:23), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/keep_game_3.png (0:45)
Run: `--keep --host --bot --keep-bots=3`. Log: no errors. 19 catches and 18 bricks broken in about 50 s. No KO yet at 0:45, so round 1 runs long.

## Newcomer read
The card ("Four keeps, one ward each: catch the spark, fire it back") is all invented nouns. The menu text is better ("Slide your ward to bounce the sparks away from your heart"), and the in-game footer gives the two controls. HOW TO PLAY is complete but the densest wall of text in the collection: seven bullets with exact second timings (0:12, 0:28, 0:35, 0:48, 1:05, 1:40). A newcomer will skim it. It does explain the win condition.

## Findings
1. **Rounds start slowly and the board looks empty** (medium, fun). At 0:05 there's one spark in a huge dark diamond, and at 0:45 still only 2 sparks are visible ("4th spark in 3"). The wards are thin arcs far from the centre. For the first ~20 s little happens, and a group of friends will feel it.
2. **HOW TO PLAY is too long** (low-medium). Cut it to 3 bullets (move, catch/fire, last heart standing) and move the timings to an "advanced" line.
3. **Pop-up text floats in empty space** (low). "Basalt: WIDE WARD" sits in the top-right corner, detached from Basalt's plate.
4. Fine: player plates, BREACH warning, CATCH READY and the keyboard hint are readable, and colours are distinct.
5. Back button labelled HARDLINE (SHOOTER).

## Fun check
Clean, readable neon look. It's competent but sparse at the start. The menu defaults to "Fill every keep", so solo works.
