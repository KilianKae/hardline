# Audit 3: summary (main @ ded3617, 2026-12-20)

What I checked: 13 non-shooter games plus Hardline and the start screen, at 1600x900. For each: the hub card, home menu, How to Play, 2-7 in-game moments in solo play with autopilot or newcomer models, at least 3 generated levels for the ball games and Skidline, logs grepped, and audit-2 issues re-checked against what's on screen. There are 209 screenshots in `shots/` and per-run logs in `logs/`. Every log is clean: **no ERROR, SCRIPT ERROR, leak, ObjectDB or RID lines**, including Edgeline after a 115 s multi-round run (the audit-2 exit leak is gone). Test runs don't load saved settings, so "No bots" and "None" steppers in menu shots are test artifacts, not issues.

## Ranking (most → least ready for a group of friends)

| # | Game | Fun for a group | Why |
|---|------|:--:|-----|
| 1 | **Slapline** | 9 | You only press one key, the rules are always on screen, and the result line ("You take 4 · in 0.53 s · by 12 ms!") is loud and instant. Perfect party energy. |
| 2 | **Bluffline** | 9 | Real bluffing tension, a first move at 4 s, and the best reveal in the collection (counted dice glow and are numbered, with "Vic called LIAR and was wrong: loses a die"). |
| 3 | **Hardline** | 9 | A fight within 2 s, a polished menu, and kill-feed drama. It's the reference the others should match. |
| 4 | **Crownline** | 8 | The best in-turn coaching ("beat it: pair higher than 3", playable-rank dots), and the President/Scum roles plus the card swap give revenge between rounds. |
| 5 | **Puttline** | 8 | 15-30 s simultaneous holes with clear par and limit, and ball bumps; it's fair and quick. The holes look alike, though. |
| 6 | **Skidline** | 8 | Instant racing with items and strong themes; the only thing missing is a "YOU WIN" moment. |
| 7 | **Edgeline** | 7 | It's obvious what to do and every ring is visibly new and fair, but the first KO comes about 60 s in against easy bots and the marbles are small. |
| 8 | **Arcline** | 7 | Readable artillery with persistent YOUR TURN / "X IS AIMING" and nice terrain craters. Turn waits are fine for a couch, but it's slow with 4. |
| 9 | **Pitline** | 7 | A tense, short race on a fresh maze every round, but you have no marker on your own ball and easy bots trail far behind. |
| 10 | **Teeterline** | 7 | Hexes make big, funny collapses, but rules text is clipped and newcomers won't know why their tower fell. |
| 11 | **Timberline** | 7 | Tense pulls and you act at 7 s, but at about 8.5 s per turn a best-of-3 takes 8-12 min, and IT STANDS barely reads. |
| 12 | **Dropline** | 6 | Pretty courses with a real race, but still zero falls in 5 courses, so the drama the card promises never happens. Bots are DNF'd 5 s after you finish. |
| 13 | **Keepline** | 6 | The phase callouts are now great and it's busy from second 1, but sparks and wards are tiny and rounds run 70-100 s. |
| 14 | **Tiltline** | 5 | A solo-skill arcade toy with no interaction between players. Board 1 is usually one of two styles, and the key hint overprints the score late in the round. |

Start screen: **ready.** The cards are clear and every card says EASY BOTS.

## Top 3 open issues per game

- **Slapline:** (1) Easy bots let lots go (70 flips, 8 takes, 3 "Nobody slapped" in a row), so the first minute can be quiet. (2) The take line covers the NEXT label, and the WRONG! hand is clipped at the top edge. (3) None of note beyond those.
- **Bluffline:** (1) The bid-history die faces are about 16 px, unreadable from a couch. (2) The reveal says "more than the 3 bid" (it should say "at least" for an exact count). (3) Your dice count is hidden while the cups shake.
- **Hardline:** (1) PLAY and ALL GAMES both look focused. (2) The footer key hints overprint the panel border. (3) The HUD is dense for a first-timer.
- **Crownline:** (1) The "A GIFT" swap callout sits on the President's face and name. (2) The PLAY button reads "wait: your turn" under YOUR LEAD (`pres_view.gd:962`). (3) PASS bubbles overprint the feed.
- **Puttline:** (1) The Jungle Ruins theme still shows no ruins (it's a dark green course). (2) Hole footprints are mostly L, Z or straight, the same template with different props. (3) The blue player's name on its navy callout pill has low contrast; the scoreboard uses PlayerNNN.
- **Skidline:** (1) No YOU / WIN headline or podium on results. (2) Easy bots get lapped. (3) Generated circuits are similar smooth blobs, and the OIL SLICK label has no backing.
- **Edgeline:** (1) Slow first 40-60 s (first KO at 63.9 s, round 88.5 s). (2) Home settings panel is cut mid-row with text against the scrollbar. (3) Small marbles, and the italic ring subtitle is white-on-white on pale rings.
- **Arcline:** (1) The camera can still drop your tank off-screen while following a bot's shell (arc_q_4). (2) The ROUND/theme banner is translucent grey with clouds over it. (3) The theme order is fixed (every match opens on Red Mesa).
- **Pitline:** (1) Your own ball has no YOU marker or ring. (2) Easy bots lose by 4-8 s (a solo time trial). (3) Easy-tier mazes still repeat across games (Switchback family), and "jolt" isn't explained in the HUD.
- **Teeterline:** (1) The survival-round intro line is clipped ("…standing wi"). (2) The key hint is drawn over your plinth every countdown. (3) Hexes fire 15 times in 2 min with no "why did my tower fall" cue.
- **Timberline:** (1) IT STANDS is dark green on dark forest. (2) Long matches (about 8.5 s per turn, 13 turns without a topple). (3) The card says "fewest topples wins" while How to Play says "most points wins".
- **Dropline:** (1) Still 0 falls in all 5 courses (436-529 knocks each). (2) The course intro text is white-outline on a pale sky, and a name tag was on the wrong marble ("Glint" on purple). (3) Bots are DNF'd 5 s after you finish, so results read "everyone crashed".
- **Keepline:** (1) Sparks (about 8 px) and wards are tiny. (2) An idle newcomer is breached at 0:25, and CATCH READY is small teal text. (3) Round-end and match-end feedback is still unverified (rounds run 70-100 s).
- **Tiltline:** (1) The footer key hint overprints SCORE/BONUS late in the round. (2) Board 1 is TERRACES or STARFIELD 75% of the time (24-seed probe), so most variety goes unseen. (3) No player interaction, and the playfield is a 360 px column on a black screen.
- **Start screen:** (1) The Dropline blurb still wraps to 3 lines. (2) The Skidline caption is overdrawn by its track, and the Tiltline caption is cut ("RACEWA"). (3) "Steam friends get an invite" appears while Steam isn't running, and nothing prompts a name, so everyone is PlayerNNN.

## What improved since audit 2 (verified on screen)
- **Text fits:** Slapline, Crownline and Pitline How to Play; the Skidline home; the Dropline menu; the Tiltline stepper.
- **Overlaps cleared:**
  - Bluffline: the bid panel, plate and cup are clear, and the history says "You".
  - Crownline: cards land mid-table.
  - Keepline: plates are clear of the keeps.
  - Pitline: the intro is in its own panel, and packs share a tag.
  - Timberline: the turn banner and IT STANDS are off the tower.
  - Tiltline: the PRACTICE banner is moved.
  - Skidline: callouts are off the car.
  - Arcline: the scoreboard sits above clouds.
  - Puttline: HURRY is now a gold pill off the scorecard.
- **Feedback:**
  - Slapline's result line ("You take 4 · in 0.53 s · by 12 ms!") and its sudden-death box, which shows only when it matters.
  - Arcline's persistent YOUR TURN and "X IS AIMING".
  - Keepline's phase callouts, labelled power-ups, and sparks from second 1.
  - The Puttline YOU marker is now on the right ball.
- **Levels:**
  - Skidline Quick Race is 75% fresh tracks.
  - Dropline courses are longer (24-31 s) with shortcuts.
  - Teeterline race rounds are capped at 2 min.
  - Edgeline rings are varied, with clear rims and crumble warnings, and big name tags are gone.
  - The Edgeline exit leak is gone.
  - The Pitline winner-leaves bug is fixed in code.

## Cross-cutting
1. **Nobody is "YOU" in the results.** Skidline, Edgeline, Puttline, Arcline and Hardline show the generated PlayerNNN, and there's no first-launch name prompt. In a friend group every result screen reads "Player262 / Player731". A name prompt in the hub, plus "YOU" or a "YOU WIN" headline on results, would lift 6+ games at once.
2. **Translucent or dark callouts on dark or pale scenes** are the most common readability bug left: IT STANDS (Timberline), A GIFT (Crownline), ROUND 2 (Arcline), course and ring intros (Dropline, Edgeline).
3. **The slow-start ball games** (Edgeline, Dropline with no falls, Keepline rounds) miss the "excitement in the first 30 s" bar against easy bots. The fast ones (Slapline, Bluffline, Hardline, Puttline) clear it easily.
4. Seeded generation is fair everywhere I looked, but first impressions skew to a few looks: Tiltline board 1, Arcline's fixed theme order, Pitline's easy tier, and Puttline's footprints.
