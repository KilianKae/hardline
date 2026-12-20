# Audit 4: summary (main @ b1f8d5c, 2026-12-20)

**What I checked.** The 14 games and the start screen, at 1600x900. For each game:
- the menu and How to Play;
- 3-6 solo runs against easy bots, with autopilot or human models;
- win AND loss results screens wherever I could force them;
- at least 3 seeds for generated levels;
- every log grepped;
- every audit-3 issue re-checked on screen.

There are about 990 screenshots in `shots/` (sub-folders `slapr/`, `presq/`, `hardq/`, `arcboom*/`) and zoom crops `z_*.png`. Per-run logs are in `logs/`.

**Setup notes.**
- Mid-audit, main moved to 35a9099. It only adds `tools/godot_quiet.sh` and muting for automated runs (README, `settings.gd`), and no game code changed. Every windowed run after that went through the quiet wrapper.
- Automated runs skip saved settings, so names are PlayerNNN. Every game except Hardline overrides that with YOU anyway.

**Logs.** There are no SCRIPT ERROR lines anywhere. **Exit leaks are back in 4 of about 130 runs, all long windowed multi-round runs** (see cross-game issue 5):
- `sumo_h.log` and `sumo_w.log`: 2 ObjectDB each;
- `arc_q.log`: 8 ObjectDB and 4 resources;
- `slap_w.log`: 2 ObjectDB and 1 resource.

Audit 3 had zero.

## Ranking (most → least ready for a group of friends)

| # | Game | Fun | Δ vs audit 3 | Why |
|---|------|:--:|:--:|-----|
| 1 | **Slapline** | 9 | 0 | One key, rules always on screen, "you: 11 ms behind" on every take. The podium now reads "YOU WIN!" or "out 42 s before the end", and the quiet first minute is fixed (takes doubled). |
| 2 | **Bluffline** | 9 | 0 | You bid at 6 s, see a reveal at 14 s, and every verdict now shouts what it meant for YOU. YOU WIN! has a ladder line. The loss line is the one flat beat. |
| 3 | **Skidline** | 9 | +1 | A tight grid with bumps in 2 s, and now the reference win/loss moment: YOU WIN!, "won by 4.93 s", "0.17 s behind Kilo". Fresh tracks include figure-eights. |
| 4 | **Puttline** | 9 | +1 | Simultaneous putting with a bump 0.4 s in, a full-screen ace, "YOU WIN! · won by 2 strokes". Jungle Ruins finally has ruins. Props now crowd the HUD. |
| 5 | **Hardline** | 9 | 0 | Still instant action with a great results/awards/vote loop. But it's now the only game with no YOU in play and no how-close line on a loss. |
| 6 | **Crownline** | 8 | 0 | All three audit-3 bugs are fixed and YOU WIN ROUND / THE MATCH ("by 2 points over Pip") is loud. It's still a 7-8 minute, turn-paced commitment. |
| 7 | **Edgeline** | 8 | +1 | The crumble starts at about 6 s and the first KO comes at 10-26 s (was 63.9 s), with loud YOU WIN THE ROUND plates. The loss line says "out 0.0 s before the end", and the exit leak is back. |
| 8 | **Teeterline** | 8 | +1 | Hexes from 4 s, "-1 ♥ the GUST hex did it" explains collapses, "0.1 m short of the ribbon". But up to four callouts stack over your tower at the climax. |
| 9 | **Arcline** | 8 | +1 | A deliberate bot near miss ("CLOSE ONE!") at about 8 s, solid banners, a random first theme, YOU everywhere. But 3-cannon rounds take about 110 s, and there's an exit leak. |
| 10 | **Keepline** | 7 | +1 | Sparks about 20 px with tails, a podium "YOU WIN THE MATCH!". Rounds are still 54-72 s, and a knocked-out newcomer watches for 20-40 s. |
| 11 | **Dropline** | 7 | +1 | Main-line pushers and pistons give real falls (0 → 3 and 17 per run), and bots get projected times instead of DNF. But easy bots trail by 7-10 s, so it's a time trial after the first chute. |
| 12 | **Pitline** | 7 | 0 | It has a YOU marker and a big round-win panel now. But easy bots finish 7-10 s behind, and easy mazes still repeat (mirrored). |
| 13 | **Timberline** | 7 | 0 | IT STANDS is readable and the rules are consistent. But the pace is unchanged: about 8 s a turn and a minute or more to the first topple. |
| 14 | **Tiltline** | 6 | +1 | Jolts, two live rival boards, JOLTED! and a YOU WIN plate add real interaction. The jolt's effect is subtle, and board 1 is still one of two styles. |

Start screen: **ready.**
- The first-launch WHO'S PLAYING? prompt works: pre-filled, four quick picks, PLAY AS / SKIP FOR NOW.
- The Dropline blurb and the Skidline / Tiltline captions are fixed.

Average score: 7.9 (audit 3: 7.2). The biggest movers are Skidline, Puttline, Edgeline, Arcline, Teeterline, Keepline, Dropline and Tiltline (+1 each).

## Top 3 open issues per game

- **Slapline:**
  1. "NEXT PILE WINS" is clipped to "NEXT PILE WI" in the FINAL SLAP box (medium-low; `shots/slap_w_2.png`, `z_slap_final.png`).
  2. The "+1" pop lands on the next player's NEXT label, and slap hands cover the plates and card counts (low; `slap_h_3`, `slapr/w_6`).
  3. Intermittent exit leak (`logs/slap_w.log`).
- **Bluffline:**
  1. The loss line only restates place ("3 cups outlasted yours", `dice_e_podium_4`).
  2. The double reveal plates cover the side cups and repeat each other (`dice_q_callwin_1`).
  3. Easy bots call LIAR on "1 one" with 20 dice in play (low).
- **Skidline:**
  1. Easy bots trail by 4-5 s a lap, so they can be lapped over 5 laps (low).
  2. Some fresh circuits are still plain blobs (`race_lose_3`).
  3. The finish pill overprints the lap split, and the YOU WIN! plate sits over the track during the grace period (cosmetic; `race_q_4`).
- **Puttline:**
  1. **Theme props (snowmen, trees, idols) draw over the clock, the SCORES board and the stroke bar** (medium-low; `golf_r_44`, `golf_ace_1`).
  2. Holes are still mostly one-scale corridors, and "Straight Shot" is a Z (low).
  3. A stroke tie is settled on the podium with no reason given (`golf_h_55`).
- **Hardline:**
  1. No YOU in play (Player719 over your character and in the kill feed), and the loss screen ("TAZ WINS THE MATCH") has no how-close line (low-medium; `hardq/q_5`, `hardq/q_17`).
  2. Two menu items look focused, and three on How to Play (`hard_m_1`, `hard_how_1`).
  3. The footer hints overprint the panel border, and the winner can pass the frag limit ("first to 6", 7 frags, `hardq/w_4`).
- **Crownline:**
  1. Loss feedback is unverified on screen (it's in code, `pres_view.gd:1178`).
  2. Card backs cover "X leads" while a trick clears, and the rank strip contradicts "passed for you" (`presq/q_5`).
  3. A 5-round QUICK GAME is 7-8 minutes (low).
- **Edgeline:**
  1. "out 0.0 s before the end" on every final-duel loss (low-medium; `sumo_h_28`).
  2. The exit leak is back after long runs (`sumo_h.log`, `sumo_w.log`).
  3. 50-70 s 1-on-1 endgames, and ice palettes and Halo/Rosette shapes repeat within a match. Round-end plates also hide the winner (`sumo_w_26`).
- **Teeterline:**
  1. **Up to four callouts stack over your tower and the ribbon in the final seconds**: HEX READY, its explainer, SENT RUSH → KEYSTONE, HOLD ON 0.6 s. A "1ST" plate also covers a rival's pane (medium; `stack_w_5`).
  2. HEX READY lingers after the hex is sent.
  3. The "-1 ♥" plate is translucent (`stack_q_8`).
- **Arcline:**
  1. 3-cannon rounds take 19-22 turns (about 110 s), so a first-to-3 match runs 5-8 min (medium).
  2. Exit leak, 8 ObjectDB and 4 resources (`logs/arc_q.log`).
  3. YOU TAKE THE ROUND! covers your own tank, and a rematch reuses the last theme (`arc_server.gd:410`).
- **Keepline:**
  1. **"QUICK GAME" overprints its own "vs EASY BOTS" tag** on the menu button (medium-low; `keep_m_home_1`, `z_keep_tag.png`).
  2. 54-72 s rounds with 20-40 s of watching after you're out. The HOLD SPACE TO CATCH hint never appeared for an idle player.
  3. The generic loss line ("one round off the win" for 4th).
- **Dropline:**
  1. Easy bots 7-10 s behind (medium solo).
  2. The autopilot never fell in 9 courses; falls happen to bots out of view.
  3. How to Play is 9 dense bullets, and the pre-race THIS RACE / PTS NOW order is confusing.
- **Pitline:**
  1. Easy bots 7-10 s behind, and very slow when you're idle (medium).
  2. A translucent "FIRST TO 2" (meaning checkpoint 2) fades over the board next to "FIRST TO 3 WINS" (low-medium; `pit_q_3`, `z_pit_first.png`).
  3. Easy mazes repeat (Birch Run = Maple Run mirrored), and the match-win strip is quieter than the round-win panel.
- **Timberline:**
  1. The slow loop (about 8 s a turn, 95 s to the first topple) (medium).
  2. The HUD and podium count "pts" while the rules say "fewest topples".
  3. The IT STANDS plate overlaps the tower and lingers into the next turn.
- **Tiltline:**
  1. A jolt's effect on a rival is hard to see (low-medium).
  2. Board 1 had 2 styles over 5 launches (RACEWAY ×3, HERRINGBONE ×2).
  3. How to Play doesn't mention jolts or rival boards.
- **Start screen:**
  1. The Bluffline and Slapline pictures run under their EASY BOTS tags (`z_hub_bluff.png`, `z_hub_slap.png`).
  2. The ↻ "other names" glyph is tiny (`z_hub_refresh.png`).
  3. Empty band in the party panel at 1600x900 (cosmetic).

## Round-4 goals: where they landed

| Goal | Status |
|---|---|
| YOU naming | 13 of 14. Hardline still shows the profile name over your character, in the kill feed and on the podium (only a small YOU tab on your award card). |
| Loud YOU WIN / how close | Wins: all 14 now have a big plate or podium. How-close on a loss: excellent in Skidline, Slapline, Teeterline, Dropline, Arcline and Puttline. Weak or broken in Bluffline (place restated), Keepline (generic), Edgeline ("0.0 s") and Hardline (none). |
| Callouts on solid plates | Mostly done. Leftovers are translucent: Pitline FIRST TO 2, Teeterline -1 ♥, Edgeline KNOCKOUT!. Hardline's in-arena callouts are outline-only. |
| Exciting within 10 s vs easy bots | Yes in 12 of 14 (bumps, shoves, near misses, slaps, bids). Timberline is turn-paced (your turn at about 7 s, but no event). In Dropline and Pitline the pack is gone after the first chute or corner. |
| First look differs between launches | Yes for Arcline (random first theme), Edgeline, Skidline, Puttline and Dropline. Weak for Tiltline (board 1: 2 styles) and Pitline (mirrored easy mazes). |
| First-launch name prompt | Done, and good. |

## Cross-game issues

1. **Round-4 plates now sit on the play at the climax.** It's the most common new problem, and it's the flip side of "make the win loud":
   - Teeterline stacks up to four callouts over your tower in the last seconds of a race (medium).
   - Edgeline's two round-end plates hide the winner's marble.
   - Arcline's YOU TAKE THE ROUND! covers your own tank.
   - Skidline's YOU WIN! plate covers a third of the track while the others are still racing.
   - Bluffline's double reveal plates cover the side cups.
   - Slapline's SANDWICH! hides the pile.

   A rule like "one plate at a time, docked to the edge nearest the action, never over the local player" would fix all six.
2. **Text that doesn't fit is back**, all in round-4 additions: Slapline "NEXT PILE WI", Keepline "QUICK GAME" over "vs EASY BOTS", Puttline props drawn above the HUD. These are the cheapest fixes on the list.
3. **"How close" lines need a sanity pass.** "out 0.0 s before the end" (Edgeline), "3 cups outlasted yours" (Bluffline), "one round off the win" for 4th (Keepline), and nothing at all in Hardline. Skidline's "0.17 s behind Kilo in 2ND" is the model.
4. **Easy bots in the race games are too slow to race** (Pitline and Dropline 7-10 s behind, Skidline over 5 laps). The ladder fixes it after one win, but a first-timer's first race is a time trial. Make easy bots finish close behind a decent run, rather than "beatable by miles".
5. **Exit leaks are back** (4 runs: Edgeline ×2, Arcline, Slapline). All came from long (175-260 s) windowed multi-round runs, and short runs are clean. Audit 3 had none. It's invisible to players, but it suggests something round-to-round (confetti / podium / plate nodes?) is not freed when quit lands mid-celebration.
6. **How to Play is a wall of 8-9 bullets** in Dropline, Teeterline, Timberline, Edgeline, Puttline and Arcline, and Tiltline's doesn't mention its new jolts. The in-game coaching carries newcomers better than these pages do.
7. **Long matches for a party:** Timberline (8-12 min), Arcline with 3+ (5-8 min) and Crownline (7-8 min). These are the three slowest in the set.
