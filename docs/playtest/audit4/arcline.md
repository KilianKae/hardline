# Arcline (artillery): audit 4

Shots:
- `shots/arc_m_home_1.png`, `shots/arc_m_howto_1.png`.
- `shots/arc_q_1..13` plus `shots/arcboom/q_01..153`: autopilot vs 2 easy bots, first to 2, unseeded. Red Mesa → Frost Valley; lost 0-2; the rematch opened.
- `shots/arc_w_1..4` plus `shots/arcboom_w/w_01..89`: a hard autopilot (`--self-skill=2`) vs 1 easy bot, first to 1. Frost Valley, then Twin Peaks, then Ochre Downs; won twice.

Logs: `logs/arc_q.log`, `logs/arc_w.log`, `logs/arc_m_*.log`, `logs/arc_style_probe.log` (5 headless launches), `logs/arc_leak_repro.log`.

**Log hit:** `arc_q.log` ends with `WARNING: 8 ObjectDB instances were leaked at exit` and `ERROR: 4 resources still in use at exit`. That was a windowed run quit at 260 s, a few turns into the rematch. Two other runs exited clean: the windowed duel quit mid-match 3, and a headless repro of the same 3-cannon setup quit at 230 s. So the leak is intermittent and probably tied to what is in flight at quit.

## Newcomer read
- **The menu is clear.** It has a one-paragraph pitch, "PLAY · EASY BOTS" on the button, and a 3-bullet THE RANGE panel. The background differs between launches (a night ridge vs a daytime green hill; arc_m_home_1 vs arc_m_howto_1).
  - Cosmetic: a background cannon is half hidden behind the PLAY button.
- **How to Play** has 9 dense bullets: keys, preview line, 4 shells, craters, LAST SHOT, clock, the 80-HP cap, sudden death and the win rule. It's accurate, but it's a wall for a party (low).
- **In game:**
  - The scoreboard is top left ("ROUND 1 · FIRST TO 2", YOU / bots with HP bars and round pips), with WIND (a number plus arrows) top centre.
  - On your turn there's a big YOUR TURN and an ANGLE / POWER / 4-shell panel with a 20 s ring clock and the keys (arc_q_12).
  - Off-turn, a "CULVER IS AIMING 19" bar shows (arc_q_4).

## Audit-3 issues
1. **The camera drops your tank off-screen while following a bot's shell:** fixed as far as I saw. In about 25 frames reviewed (timed shots plus blast frames), YOU stayed on screen during bot shots, even zoomed in on a far blast (arcboom/q_100, q_81). The camera may drop the *other* bot instead (Culver is off-screen in q_81), which is fine.
2. **Round banner translucent grey, clouds over it:** fixed. "ROUND 1 / RED MESA" is a solid black plate with a white headline and gold theme name, above the clouds (arc_q_1). But it sits on Bombard's name tag (new finding 3).
3. **Fixed theme order (always Red Mesa first):** fixed. First rounds over 7 launches were Red Mesa, Frost Valley, Twin Peaks, Ochre Downs ×3 and Frost Valley (`arc_style_probe.log`, `arc_q.log`, `arc_w.log`). The order after the first round is still a fixed rotation (new finding 4).
4. **Your tank labelled with the generated name:** fixed. YOU on the tank, on the board, in the feed ("YOU went under", "YOU knocked out Robinet") and on the podium.
5. **An X glyph over a name tag:** explained. It's the LAST SHOT marker, now captioned "LAST SHOT" (arc_q_6, arc_q_12).

## Round-4 asks
- **Exciting within 10 s:** yes. A bot's deliberate near miss lands next to you with a big "CLOSE ONE!" plate about 8 s after the scene opens (arc_q_3; log: "opening near miss landed 61 from the player"). It fired in all 5 matches.
- **Win and loss moments:**
  - **Round won:** "YOU TAKE THE ROUND! · Still standing with 100 HP" (arcboom_w/w_38).
  - **Match won:** "YOU WIN THE MATCH! · 1ST · 1 round · 1 knockout", with confetti and a podium (w_40).
  - **Round lost:** "CULVER TAKES THE ROUND · Culver held on with only 20 HP: so close!", the best how-close line in the game (arcboom/q_79).
  - **Match lost:** "CULVER WINS THE MATCH · YOU CAME 3RD" (q_141).
- **Solid plates:** yes for ROUND, CLOSE ONE!, DIRECT HIT!, the round result, the feed pills and the aiming bar.
- **First look differs:** yes (see issue 3).

## New findings
1. **The exit leak**, intermittent (medium for the team, invisible to players). See the log hit above.
2. **Rounds with 3 cannons are long** (medium for a group). There were 22 turns in round 1 (about 110 s) and 19 in round 2 in `arc_q.log`, and 22 and 15 in the repro. First to 2 took about 3.5 min, so the default first to 3 with 3-4 friends is a 5-8 min match of mostly watching. The flood ends rounds that stall, but late: "the flood took Player223" ended round 1 after 22 turns. A duel is brisk: 10-12 turns, about 60 s.
3. **Big plates sit on cannons** (low):
   - The ROUND 1 plate covers Bombard's name tag (arc_q_1).
   - "YOU TAKE THE ROUND!" covers your own cannon and its YOU tag at the moment you won (arcboom_w/w_38).
   - The plates should sit higher, in the sky band.
4. **A theme repeats across the rematch** (low). The next match opens on the theme the last round used: Frost Valley → Frost Valley in both `arc_q.log` and `arc_leak_repro.log`. The style is `(_style_base + round - 1 + match_no - 1) % 4` (`arc_server.gd:410`), so match 2 round 1 always equals match 1 round 2.
5. **The match-loss podium has no "how close"** (low). It only says "YOU CAME 3RD" (q_141), while the round plate gave the great "held on with only 20 HP" line.
6. **Easy bots beat the default autopilot 2-0 twice** (info). The flood sank it once. A newcomer is not guaranteed a first win; the ladder steps down after two losses.

## Fun check
Arcline now nails the moment-to-moment drama. CLOSE ONE! at 8 s, DIRECT HIT!, "-32" damage numbers, caving terrain and rising water. The win, loss and how-close lines are loud and specific, and every first match looks different. It's still turn-based, and with 3-4 people a round is 20 turns of watching, so the fun depends on the room heckling.

**Group fun: 8/10 (audit 3: 7).** The near-miss opener, solid banners, YOU everywhere and the random first theme fix every audit-3 complaint. The 3+ player pace is the remaining drag.

## Top 3 open issues
1. 3-4 cannon rounds take about 20 turns (about 110 s), and a first-to-3 match is 5-8 min (medium; `logs/arc_q.log`).
2. An intermittent exit leak (8 ObjectDB, 4 resources) after a long windowed run (medium for the team; `logs/arc_q.log`).
3. Plates cover cannons (YOU TAKE THE ROUND! over your own tank, ROUND 1 over a name tag), and the rematch repeats the last theme (low; `shots/arcboom_w/w_38.png`, `shots/arc_q_1.png`, `arc_server.gd:410`).
