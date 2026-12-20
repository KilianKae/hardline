# Pitline (tilt-maze race): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pitline_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pitline_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pit_g1_1.png (round 1, Maple Garden, countdown), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pit_g1_2.png (in the cup, 7 s left), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pit_g1_3.png (round 2, Maple Switchback, medium), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pit_g1_4.png (round 3, Maple Whirl, hard), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pit_g2_1.png / _2 (seed 777), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/pit_g3_1.png / _2 (seed 31337)
Runs: `--pitline --host --bot --pit-bots=2 --pit-seed=<n>`. Logs: no errors. Mazes: g1-0-5, g1-1-848045, g1-2-602835 (one "easy" reject first), g1-0-777, g1-0-31337, all "100% finished" by the judge.

## Newcomer read
Good. The card ("Roll through 1, 2, 3, then into the cup. First in wins"), the HOW IT WORKS box and How to Play all agree, and the HUD says "NEXT: CHECKPOINT 1 OF 3" / "NEXT: THE CUP!".

## First-audit issues
1. Only 3 handmade mazes: **fixed.** There's a fresh maze every round with easy → medium → hard tiers. **Variety is only partial**: seeds 777 and 31337 both produced "Cherry Switchback", with near-mirror layouts (three vertical walls, a serpentine, start and cup swapped; pit_g2_2 vs pit_g3_2). All three rounds of the seed-5 match were Maple wood.
2. "Duel" was a ghost time trial: **partly fixed.** Rivals are now coloured named balls with a place ("1ST OF 3"), HOW FAR bars and jolt lines, but there is still no physical contact.
3. "cp 2" jargon: **fixed in the HUD.** The results table wasn't captured.
4. The round panel covers the board: **not verified.**
5. `--menu-page`: **fixed.**
6. Back button: **fixed.**

## New findings
1. **The round intro piles up**: the maze title, its subtitle and the giant countdown digit overprint each other, and the digit hides checkpoint 2 (low-medium; pit_g1_1, "FIRST TO 3" over checkpoints in pit_g3_2).
2. **Rival name tags stack into one block** at the start ("Player042 / Gimbal / Dowel", pit_g1_1; "Dowel / Gimbal", pit_g1_3/4) (low).
3. **Rounds are very short.** Easy took about 10.7 s and medium about 15 s for the autopilot, so a first-to-3 match is about 2 minutes (low).
4. **A winner who leaves voids the round** (low-medium, LAN edge case). A drop-in client won round 1 and left. The host logged "round 1 … nobody finished", and nobody got the win, although Player748 finished second at 10.80 s (pit_g1.log; everyone still has 0 wins in pit_g1_3). The likely cause is that `_winner` stays the leaver's id.

## Fun check
Still the best-looking game: warm wood, depth, a dotted route. Fresh mazes work and scale in difficulty, but easy-tier mazes look alike.
