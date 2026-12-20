# First-time-player audit 2: SUMMARY (main @ a1086cb, 2026-12-20)

Method: for every game I captured the menu and How to Play (`--menu-page=howto` now works on all 13), then a solo-with-bots game (`--host --bot`) at 2-4 moments at the default 1600x900 window. Turn-based games were also captured with a human seat. For the ball games and Skidline I captured three or more generated levels (different seeds, or several rounds in one match). Per-game files are in this folder and shots are in shots/. Every first-audit issue was checked against screenshots or code, not commit messages.

Caveats:
- About 19 other Godot processes were running, so fps ranged from 7 to 120. Keepline (8 fps), Teeterline (12) and one Edgeline run (7) can't be judged for pace.
- Other sessions' Quick Play clients joined three of my early hosts over LAN (Player042, Player789, Player262). Drop-in works, but those runs had a stranger in them. Later runs used a private `--discovery-port`.

Logs: **no ERROR or SCRIPT ERROR during play in any run.** One new exit leak: Edgeline's long multi-round run (sumo_g1) ended with RID, ObjectDB and shader leak errors. **Arcline's old leaks are gone.**

## Ranking: most → least ready for a group of friends
1. **Bluffline**: (1) the bid panel and rules strip cover your spilled dice; (2) history shows your generated name, not "You"; (3) the top plate hides that player's cup.
   *Improved:* menu jargon gone; YOUR TURN / "open the bidding" opener; rules strip as a nudge; real card art.
2. **Crownline**: (1) played cards land on the seat and cover the face and name; (2) "TAXES!" is olive on felt; (3) How to Play overflows the panel at 1600x900.
   *Improved:* plain bot names; roomy rank-grouped hand; first turn is excellent.
3. **Skidline**: (1) the home panel is cut off on the right at the default window; (2) the Bots stepper says "No bots" while 5 bots join; (3) Quick Race picks a generated track only 25% of the time.
   *Improved:* solo Quick Race has bots; opaque minimap; generated circuits look and drive well.
4. **Slapline**: (1) How to Play overflows the panel; (2) the slap-result line is still unverified; (3) the sudden-death box is always on screen.
   *Improved:* picture examples (JACK, PAIR, SANDWICH, plus NOT A JACK and NOT A PAIR); a smaller clock.
5. **Arcline**: (1) the camera follows the shell and leaves no cannon on screen; (2) clouds draw over the scoreboard; (3) YOUR TURN only shows for 1.2 s.
   *Improved:* sudden death explained, clear water flood, YOUR TURN, leaks fixed, footer fixed.
6. **Puttline**: (1) the "YOU ▼" marker can point at a rival's ball on the tee; (2) the HURRY banner is dark red on dark and drawn over the scorecard; (3) gold callouts on the sand Dune theme.
   *Improved:* generated courses with varied routes, themes and great hole intro cards; tee markers fixed; score headers.
7. **Edgeline**: (1) huge translucent name tags sit on the marbles at round start; (2) exit render leaks after multi-round play; (3) low edge contrast on the Lava and Teal themes.
   *Improved:* the best generated variety (holed ring, bumper hex, sweep square, clover); KO header; Steam button greyed.
8. **Dropline**: (1) courses take 18-21 s and nobody fell in 3 courses (low tension); (2) name tags still mush in the pack, and the place label has no backing; (3) the start pad is chequered like the finish.
   *Improved:* fresh courses in 5 distinct themes; THIS RACE / MATCH PTS headers.
9. **Pitline**: (1) easy-tier mazes look alike (two seeds both gave a mirrored "Cherry Switchback"); (2) the round intro, countdown digit and rival tags overprint each other; (3) a winner who leaves voids the round ("nobody finished").
   *Improved:* a fresh maze every round with easy → hard tiers; named rival balls, place and HOW FAR bars; plain HUD words; `--menu-page`.
10. **Timberline**: (1) the turn banner covers the top of the tower; (2) How to Play still says idling loses, though the code grants one idle pass; (3) "IT STANDS" covers the tower.
    *Improved:* a cyan ring and arrow on the chosen block; ROUND 1/3 fits; about 9 s per turn with 4 players; GRIP/SWAY visible while spectating; real art.
11. **Teeterline**: (1) FROST callouts are low contrast and overprint the ribbon; (2) "together" vs "one after another" wording for collapses; (3) race rounds can run long.
    *Improved:* no black quadrant, opaque HUD, backed hex feed, hex key named.
12. **Tiltline**: (1) generated boards look the same to a newcomer (same zigzag of 10 rings, same palette); (2) the PRACTICE banner overprints STANDINGS; (3) side cabinets are cut off under the HUD.
    *Improved:* plain card and menu copy; 2 AI by default; a red ring on your ball.
13. **Keepline**: (1) the first ~15 s is still nearly empty (2 sparks at 0:13); (2) the power-up orb has an icon but no label; (3) name plates overlap the keeps.
    *Improved:* How to Play cut to 3 steps; a slightly faster spark ramp.

**Start screen:** all 14 cards have real art (fixed). Small issues: the Pitline picture prints text over the maze, the Dropline blurb wraps to 3 lines, and the Edgeline picture reads as a pixel grid.
**Hardline:** a quick look found no issues.

## Cross-cutting
- **Fixed everywhere:** "◂ ALL GAMES" back buttons, real card art, and `--menu-page=howto` on every menu.
- **Generated levels:**
  - Edgeline, Puttline and Dropline vary well.
  - Pitline varies in difficulty but looks samey at the easy tier.
  - Tiltline varies mostly on paper.
  - Skidline's generator is good but rarely picked.
  - Every generated level I saw was playable; the bots finished them all.
- **Name tags** are still the most common readability problem in the ball games (Edgeline, Dropline, Pitline).
- **Low-contrast callouts** sit right on the play area: Puttline HURRY and Dune callouts, Crownline TAXES!, Teeterline FROST.
- **Panels overflow the default 1600x900 window:**
  - Off the right edge: Skidline home.
  - Off the bottom: Dropline home, Edgeline home, Slapline How to Play, Crownline How to Play.
