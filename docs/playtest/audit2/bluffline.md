# Bluffline (liar's dice): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/dice_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/dice_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/dice_g_1.png / _2 / _3 (--bot), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/dice_human_1.png / _2 (human, bots bidding)
Runs: `--dice --host --bot --dice-bots=3` and `--dice --host --dice-bots=3`. Logs: no errors.

## Newcomer read
Excellent. The menu explains the game with an example. The setup line is now plain ("no wild dice · SPOT ON allowed (call a bid exactly right)"). In game, the centre plate says "at least 3 sixes under ALL the cups · 20 dice in play", a rules strip sits above the bid panel, and the panel says "you hold 1 of them".

## First-audit issues
1. The opener saw "Player017 opens": **fixed in code** (dice_hud.gd:435, "YOUR TURN" / "open the bidding"; your opening turn wasn't captured).
2. No nudge on a long idle opening: **partly fixed.** The rules strip ("Raise: … LIAR: … SPOT ON: …") is a standing nudge.
3. "1s plain · SPOT ON on" jargon: **fixed.**
4. The bid panel covers the rim and your dice: **not fixed.** The rules strip and panel sit over your spilled dice (dice_human_1).
5. "Bid sent…" floating: **not seen.**
6. Back button and hub art: **fixed.**

## New findings
1. **The bid history shows your generated name** ("Player623 3×") rather than "You" (low; dice_g_1/2).
2. **The top seat's plate hides that player's cup** (cosmetic; dice_g_3).

## Fun check
The most polished table game: a 3D table, readable bids, clear counts. Ready for a group.
