# Dropline playtest log

## Round 5 (2026-12-20): bots keep a race, rival falls in view, a short How to Play

Audit 4 (`docs/playtest/audit4/dropline.md`, 7/10): easy bots finished 7-10 s behind, so a
solo race was a time trial after the first chute; the falls happened to bots out of view; How
to Play was 9 dense bullets; and the countdown panel showed a grid order with "points now".

### Bots keep a race (`MarbleBot.pace_for`)

The host sets each bot's `pace` every tick. A bot more than 6 m behind the leading human rolls
faster, by up to 30% (normal 15%) at 24 m behind; one more than 6 m ahead of every human eases
off, by up to 25% (normal 12%). Hard bots race flat out, and with no human in the race nothing
changes.

The harness measured this in fields with 7 easy bots: 12 generated courses (g3.1-12), 3 runs per
model, `--in-field=0`. "Gap" is the bots' median finish time minus the model's. The course
range runs to +25, the harness's stop, when bots were still out 25 s after the model finished.

| model | gap, round 4 (`--no-pace`) | gap, round 5 | bots within 3 s at the finish (of 7) |
|---|---|---|---|
| kid-mash | +2.7 s (-6.6..+25.0) | +1.6 s (-4.9..+3.9) | 2.3 -> 4.4 |
| casual-tap | +2.6 s (-2.5..+25.0) | +2.1 s (-0.5..+5.1) | 2.9 -> 3.8 |
| casual-stick | +3.4 s (-1.7..+25.0) | +2.4 s (-1.4..+4.3) | 3.1 -> 3.8 |
| good-stick | +3.1 s (-1.2..+25.0) | +2.1 s (-2.8..+4.7) | 3.8 -> 4.6 |

Falls barely moved (casual-tap 0.67 -> 0.53 a race). Place changes stayed at 7-8 a race.

In live matches the hard-skill autopilot raced easy bots:

- Seed 11 (the audit's seed), 5 bots: it won by 4.7 s, 2.5 s and 0.6 s. Audit 4 had 7-10 s.
- Seed 19, 7 bots, at 1600x900: it placed 1st, 5th and 2nd, losing course 3 by 0.11 s.
- Seed 19 at 1280x720: 1st (by 6.9 s), 2nd (0.13 s behind) and 1st (0.42 s ahead).

### Rival falls are visible

`marble.gd _watch_falls` catches a rival going over: either over the side and 0.8 m under the
deck, or 2 m under the line anywhere (a jump never dips that far).

- **Near you (within 14 m):** a "SHALE FELL!" callout and a feed line.
- **Out of view:** the fall cam, a picture-in-picture in the bottom-right corner (24% of the
  width) with a "SHALE GOES OVER!" plate. It frames the edge the marble left and the marble
  dropping, zooming out as it falls, for 2.6 s. A newer fall replaces it, and it closes when the
  race ends. It is single-view only; split screen has no room for it.
- **Test switch:** `--marble-shove=<s>` shoves the bot farthest from you off the side at that race
  time, for a screenshot.
- **Logged:** each fall prints `[marble] X went over (near you|fall cam) at T s`. The 1600x900
  match logged 9 rival falls in 3 courses, all near you, plus 1 on the fall cam as the next
  match began. The 720p match logged 7 (6 near you, 1 on the fall cam).

### Nothing covers play, no cut text

- **Callouts:** at most 2 at once (was 3), and the newest replaces the oldest. They sit in the
  upper third, above your marble. A plate is at full strength on its first frame: the fade-in
  is gone, which fixes audit 4's see-through first frame of YOU WIN!.
- **YOU WIN!:** sits above the finish pad, clear of the marble (m720/m_12).
- **Event feed:** no longer drawn over the results panel. At 1280x720 it ran into the panel's
  corner (m720/m_44, before the fix).
- **Side panel:** before a race it now shows MATCH SO FAR / PTS, and nothing before the first
  course. During a race it shows THIS RACE / PTS NOW.
- **Name tags:** a thicker, near-opaque dark outline (12 px, 0.95 alpha) for pale skies.
- **How to Play:** 5 short bullets at 18 px instead of 9 at 16 px; they fit at 1280x720 with
  room to spare.
- **Menu backdrop:** the marbles fade out behind the button column.
- **Checked at 1600x900 and 1280x720:** intro plate, countdown, callouts, fall-cam plate, YOU
  WIN!, results, final standings and How to Play. No clipped words, and no text over text after
  the feed fix.

### No exit leaks

A windowed 3-course `--verbose` match through `tools/godot_quiet.sh` ended with "2 ObjectDB
instances were leaked at exit": an AudioStreamWAV and an AudioStreamPlaybackWAV. The cause was
the race's own looping roll sound: `Audio.release_all()` stops only Audio's pool, so the
scene's roll players kept playing through the quit. Dropline now stops them (`_stop_roll`)
before the quit, on a window close, and on leaving the race. The same match at 1600x900 then
logged no "leaked" and no "resources still in use".

### Shots (test-output/r5, not committed)

- `fc_2.png`: the fall cam with Taw dropping into the void.
- `g3.19_33.png`: the "AGATE FELL!" callout.
- `m720/m_12.png` (YOU WIN!), `m_16.png` (countdown, MATCH SO FAR), `m_26.png` (callout plus
  fall cam at 720p) and `m_44.png` (the feed over the results, before the fix).
- `m900/m_1.png` and `m_10.png` (final standings).
- `howto_1600x900_1.png` and `howto_1280x720_1.png`.

### Left

- Two copper courses can still get similar names (Piston Works, Piston Shop).
- Casual players still fall about 0.5-0.7 times a course (the round 4 target was 1).

## Round 4 (2026-12-20): danger on the main line, the win moment, readable callouts

Audit 3 (`docs/playtest/audit3/dropline.md`, 6/10) found 0 falls in 5 courses: the shortcuts
were optional, so nothing put the safe line at risk. Bots were marked DNF 5 s after you
finished, and the course intro was translucent text on a pale sky.

### Main-line hazards (CourseGen version 3, ids `g3.<seed>`)

All of these are on the one way through. Taking them slowly and carefully is safe; taking them
fast is a gamble.

- **Sweepers** now reach past the side edges of an 8 m platform (arm 4.4 m; it was 1.5 m short
  of the edges), so meeting the arm near an edge shoves you off.
- **Pushers** (new, `MarbleCourse.pusher`): three red blocks slide from edge to edge across a
  5 m platform (2.2-2.6 rad/s), 0.35 m past each edge. Slip by behind one. Each is a
  `MarbleCourse.PushBlock`, a `Sweeper` subclass, so `MarblePhysics` handles it unchanged
  (it only asks `box_at(t)` and `velocity_at`).
- **Tilted decks** (new, `MarbleCourse.tilt_deck`): 12-15° sideways, 4.0-4.6 m wide and
  9-12 m long, with a 7.5 m wide run-out. You roll to the low edge unless you push uphill.
  (It isn't called `tilt` because Edgeline's `SumoArena` has a member of that name.)
- **Jumps** have 2.3-2.9 m gaps (were 1.6-2.2), so you need a run at them, and a 7.5 m landing.
- **Narrows** are 2.8-3.2 m wide (were 3.4-4.0).
- Pushers and sweepers are hazard red on every theme. A canyon pusher in the post colour read
  as part of the track.
- **Tried and backed out:**
  - 2.6 m narrows: the key-masher model fell 20 times a run on one course, and casual players
    no more often.
  - 14-17° decks: 32 masher falls on one course.

### Measured (24 seeds, 3 runs per model, `--in-field=0`: each model also races 7 easy bots)

| | Round 3 (v2) | Round 4 (v3) |
|---|---|---|
| Casual (tap) falls per course, solo | 0.03 | 0.43 |
| Casual (stick) falls per course, solo | 0.04 | 0.68 |
| Casual (tap / stick) falls per course in a field | not measured | 0.68 / 0.68 (median 0.67; none on 6-7 of 24 courses) |
| Close calls per course, casual in a field | not measured | 1.1-1.4 |
| Key masher falls in a field (worst course) | not measured | 1.08 (3.67), no DNFs |
| Good stick falls in a field | not measured | 0.60 |
| Bot field (8 normal bots) falls | 0.20 | 1.27 (29 of 48 fields had a fall) |
| First bot home | 27.8 s | 26.9 s (23.1-33.8) |
| All 8 bots finish inside the time limit | 100/100 | 24/24 |

- **Which hazards cause the falls:** sweepers and pushers carry most of them, about 0.4-0.8
  per course for a casual player. Jumps cause about 0.4 in a field, when a rival bumps you
  before the kicker. Tilted decks cause few falls but many close calls. Shortcuts stay optional.
- **The first 30 s:** the first thing that happens to a casual player (a hard knock after the
  start's jostle, a close call, a shove or a fall) comes at a median of 2.8 s.
- **Short of the target:** the brief asked for about 1 casual fall a course; I stopped at about
  0.7. A real player has more rivals about and less precision than the model, and the hazards'
  dials are listed above in `course_gen.gd`.
- **Close calls** (`MarbleCloseCall`, shared by the game and the harness): a rolling marble's
  centre comes within 0.3 m of a side edge, and it is back on safe ground 0.25 s later
  without falling.
- **Bump drama:** casual players take about 16 hard knocks (2.5 m/s or more) per course in a
  field.
- **LAN:** a host plus a client with `--net-sim=120,20,2`, on g3.22 (a pusher course) and the
  next course, built matching geometry with no errors. The host log showed 3 falls; audit 3
  saw 0.

### The finish, results and callouts

- **No more cheap DNFs.** Once every human is home the bots still get 5 s. Any still rolling
  then get the time their pace so far projects (`~0:33.94`, muted) and full points
  (`MarbleServer._project_bots`).
  - Host log: `2.Glint(bot) ~33.94 +8`.
  - MB_RESULTS rows gained an 11th field (projected). PROTOCOL is unchanged; older clients
    ignore the field.
- **YOU:** results, match standings, live standings, the feed and the win banner call the one
  local player YOU. Couch races keep everyone's names (`display_name`).
- **The win moment:** winning a course is a gold "YOU WIN!" on a plate, with a fanfare
  (`marble_win`, new in `tools/gen_marble_audio.py`), confetti and a camera kick. Otherwise it
  shows "4TH PLACE" and "4.87 s behind Jasper".
- **Results headline:** "YOU WON THIS COURSE · 9.79 s ahead of Glint" in gold, or "Agate won ·
  you were 4th, 2.45 s behind". The final standings say "YOU WIN THE MATCH!" or "X wins the
  match · you're 2nd, 3 points behind", and play the fanfare on a win.
- **CLOSE ONE!** comes with a swish (`marble_close`). Log: `[marble] close call 1 at 3.7 s`.
- **Plates:**
  - The course intro (name and blurb) is on one solid dark plate, and the name is gold.
  - Every callout (CHECKPOINT, FELL OFF!, CLOSE ONE!, places, YOU WIN!) has a plate.
  - Countdown numbers and GO! have a thicker, near-opaque outline.
  - Checked on the brightest theme (glacier) and the darkest (dusk).
- **Standings:** the right-hand column is now "PTS NOW", the points that place earns if the
  race ended now (+10, +8, ...). It used to be match totals beside a race order.
- **Name tags** fade when they would sit on another marble. Audit 3 saw "Glint" on the purple
  marble and "Cobalt" on your own.
- **How to Play** names pushers, tilted decks and shortcut planks.
- **First look:** QUICK RACE seeds each match afresh (`CourseGen.random_seed`), so a
  newcomer's first course differs between launches.
- **Screenshots** (`test-output/r4/shots/`):
  - `a_1`: the intro plate on canyon.
  - `a_6`: results after a loss.
  - `b_7`: YOU WIN.
  - `b_8`: projected bot times.
  - `d_1`: the intro on dusk.
  - `d_9`: pushers.
  - `e_6`: CLOSE ONE! on glacier.
  - `e_34`: 4TH PLACE and the margin.

### Still needs a human hand-test (round 4)

- Do pushers and edge-reaching sweepers feel fair? You should be able to see the gap and time
  it.
- Does one fall a course or so feel dramatic rather than punishing?
- Does a tilted deck read as tilted from the isometric camera?
- Do the projected "~" times read as estimates?

## Audit 2 (2026-12-20): tension, name tags, the start pad

Audit 2 of main (`docs/playtest/audit2/dropline.md`, main 5bad114) found the races low on
tension: courses took 18-21 s and nobody fell in three of them. It also found that name tags
still mushed together in the pack, the place label had no backing, and the start pad was
chequered like the finish.

### Longer courses with risk lines (CourseGen version 2, ids `g2.<seed>`)

- Courses are **215-275 m** (were 140-195), with 4-5 hazards (were 3-4). On 100 seeds the
  median is 232 m and the first bot home takes a median of 27.8 s (23.2-35.2), against 18-21 s
  before.
- Every course has one or two **risk lines**:
  - A **shortcut** (`MarbleCourse.corner_cut`): a corner with a plank 2.4-2.8 m wide, no
    rails, straight across the void inside it. It runs from 10-13 m before the corner to the
    same distance after it, and saves about 8 m.
  - A **gap shortcut**: the same plank, 3.0-3.4 m wide, with a 1.25-1.5 m gap halfway. The
    track after the corner (and the plank beyond the gap) is 0.3-0.45 m lower, so a marble
    lands on a lip and doesn't hit the far plank's end face.
  - Going round is an ordinary corner, and the centre line (bots, respawns) goes round.
- **What didn't work first.** A forked lane (a wide safe lane with posts beside a narrow fast
  one) had casual players falling 30-60 times a run:
  - The path's jog onto the safe lane overshot.
  - Two-post rows bounced marbles into the void.
  - A respawn just before the fork restarted them into it.
  - The corner shortcut has none of these problems.
  - Two smaller bugs were found and fixed along the way:
    - A 0.85 m gap wedged a 1 m marble for good (gaps now 1.25 m or more).
    - The player models were sharing the bots' "take a shortcut" dice (models now keep to
      their line: `MarbleBot.risk = 0`).
- **Bots** take a shortcut by skill: easy never, normal 30%, hard 55%. After a fall they go
  round for the rest of that course. On a plank they don't brake for the corner they are
  cutting.

### Measured (`tests/marble_playtest.gd`, 2 Godot processes at most)

The safe line (going round), on 100 seeds, 2 runs per model, plus a field of 8 normal bots:

| model | falls/run | courses over 1 fall/run | DNF |
| --- | --- | --- | --- |
| casual-tap (keyboard taps) | 0.03 | 0 | 0 |
| casual-stick | 0.04 | 0 | 0 |
| kid-mash | 0.71 | 16 | 0 |

- **Bot fields: 100 of 100 had all 8 finish.** 16 of 100 fields had at least one fall (mostly
  a bot on a gap shortcut), 0.20 falls a field.

Always taking every shortcut (`--fast-lanes`), on 16 seeds, 2 runs:

| model | falls/run on shortcuts |
| --- | --- |
| good-stick | 0.00 |
| casual-tap | about 2.5 (worst course 19, 1 DNF in 16) |
| kid-mash | about 21 (DNF on 13 of 16) |

- So the shortcut rewards a steady hand and punishes a masher.
- **Fields of bots that always cut** (`--bot-risk=1`, against `--bot-risk=0`) on 32 fields:
  - The first finisher is **1.8 s faster** on average, and faster on every field (by 0.5 to
    4.6 s).
  - There are 0.25 falls a field (against 0.09), and all 8 finish on all 32.
  - Before a fix found in review, a bot left the plank about 3.7 m before its end and rolled
    off the side. It judged the plank's end from the centre line, not from where it was.
- `tests/marble_test.gd`:
  - 200 seeds build in the length band, with a checkpoint before every shortcut.
  - Seeds 0-5 race 8 normal bots home.
  - The golden seed 4242 is pinned again for version 2.
- **LAN**: host and client over `--net-sim=120,20,2` on g2.900-902. The geometry matched on all
  three courses, with 0 errors.

### HUD and look

- **Name tags** now draw over every marble (`render_priority`). Other balls in the pack had
  cut the names in half: that was most of the mush. The overlap test is also a bit roomier. A
  start grid now shows two or three whole names, not eight broken ones.
- **The place** ("3RD / OF 8") sits on a panel like the course box opposite. The panel is sized
  for "8TH", so it doesn't jitter.
- **The start pad** is striped in the theme's gate colour and cream. Only the finish is
  chequered.

### Not done

- The menu panel running off a 1600x900 window in the classic-course list, and decorative
  marbles behind the menu labels (low priority in the audit).

### Still needs a human hand-test

- Whether a shortcut feels worth it for a real player (about 1 s each at full tilt), and whether
  a casual player sees the plank as a choice and not as the track.
- Whether 25-35 s courses feel long enough, or now too long, for a 4-course match.

## Round 3 (2026-12-20): newcomer defaults, leftovers, robustness

### Adaptive quick play (SkillLadder)

- **Bot skill** on the QUICK RACE page now starts on **Adapts**, the new default: QUICK RACE
  follows `SkillLadder.quick_skill("marble")`. A newcomer's first quick race is against easy
  bots, a quick match won steps the next one up (to hard at most), and two lost in a row step
  it down. Easy, Normal or Hard can still be picked, and a picked level stays put. The level
  shows under the QUICK RACE button ("vs EASY BOTS · win a match to step up").
- `SkillLadder.report` is called once, on the final standings, only for a QUICK RACE match the
  player hosted alone against bots, with the skill on Adapts. Never for HOST A RACE, a couch
  race, a party, a race with anyone else in it, or a picked skill. When the level changes, the
  feed says "Next match: normal bots". At the next match the host swaps the bots' brains
  to the new level.
- Evidence: an automated quick match (`--quick-play --marble-skill=adapt --bot --marble-bots=-1`)
  logged "quick match won: bots now normal", then, at normal, "quick match lost: bots now
  normal" (one loss doesn't step down). `marble_test` checks the rule (easy first, win up, two
  losses down, a pick stays) through `MarbleBot.pick_level`.
- Dropline's skill setting is its own now (`user://dropline.cfg`, match/skill), not the
  shared `Settings.bot_skill`. Automated runs still use `--bot-skill`, unless `--marble-skill`
  says otherwise, so tests stay reproducible.

### Round-2 leftovers

- **Low contrast (audit)**: "OF 8" under the place now has an outline and near-white text
  (it was plain grey on the sky). Feed lines sit on a dark strip, with colours lifted a touch:
  a red name on canyon orange reads now (screenshot on g1.4). The feed is also drawn over the
  results panel, which used to cover it.
- **Plank length against the keyboard model**, re-measured with the fixed tap model (16
  runs, falls on the plank per run, rest / fast approach):

  | width | 7 m | 8.5 m | 10 m | 12 m |
  | --- | --- | --- | --- | --- |
  | 2.8 m, casual-tap | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 |
  | 2.8 m, kid-mash | 0.06 / 0.12 | 0.38 / 2.06 | 3.9 / 7.9 | 6.0 / 8.4 |
  | 3.0 m, kid-mash | 0.12 / 0.00 | 0.25 / 0.50 | 1.5 / 3.0 | 1.4 / 5.6 |
  | 3.2 m, kid-mash | 0.19 / 0.25 | 0.19 / 0.31 | 0.19 / 0.44 | 2.5 / 0.94 |

  A tapping keyboard player doesn't fall off any of them. The masher sets the cap, and the
  current cap `CourseGen.plank_max(w) = min(8.5, 7 + (w - 2.8) × 5)` (7 m at 2.8 m, 8.5 m at
  3.1 m and up) stops just before its falls take off. Unchanged. The dials are `PLANK_W`,
  `PLANK_LEN_MIN` and `plank_max` in `scripts/marble/course_gen.gd`.

### The first 30 seconds

Measured with `[marble-time]` log lines (process seconds), windowed, from the Dropline menu
opening (where the start-screen card leads) with QUICK RACE taken at once:

| Step | Before | Now |
| --- | --- | --- |
| menu open → race scene (LAN look ≤ 1.2 s, host, load) | 1.4 s | 1.4 s |
| race scene → GO (solo warm-up + 3.5 s countdown with the course's name) | 6.5 s | 5.5 s |
| GO → first knock with you (a full field of bots) | 0.3-1.0 s | 0.3-1.0 s |
| **menu open → first knock** | ~8.5 s | **7.2-7.9 s** |

The start screen loads the menu in a fraction of a second. Add a second or two for the click
on QUICK RACE (it has focus, so Enter works too), and it's about 9-10 s from the card to the
first shove. The cut: a solo warm-up of 2 s instead of 3 (`MarbleServer.WARMUP_SOLO`). The
countdown stays at 3.5 s because it names the course and what's on it.

### Robustness

- **10 minutes solo with 7 bots** (headless): 17 courses, 4 matches, 123 finishes, 8585 knocks,
  0 ERROR or SCRIPT ERROR lines, no leak lines.
- **LAN, 3 players** (host + 2 clients over `--net-sim=80,10,1`; the leaver goes before the late
  joiner arrives, to keep within 2 Godot processes): client A joins and takes a bot's seat,
  then leaves at 61 s, and a bot fills the seat again. Client B joins mid-race, watches, rolls
  in at the next course, and stays into a new match. The geometry hash matched on every course
  for both. 0 errors in all three logs.
- **Party return from results**: the final standings now carry a button. It reads BACK TO
  THE PARTY for a party host (focused, so Enter or the pad takes everyone back),
  LEAVE THE PARTY for a member, and LEAVE RACE alone. The pause menu's leave button uses the
  same wording. `tests/party_test.gd --party-games=marble` passes.
- **Found and fixed**:
  - After a match ended, the live standings at the next match's countdown still showed the
    old match's points (the host had reset them, the HUD hadn't). Now a round-1 setup zeroes
    them.
  - `--quit-after` in the menu waited for a session to end, so a test run left in the menu
    mid-join ran on for good (one did, for 12 minutes). It now quits at most 30 s late.
  - Test runs of QUICK RACE on the default discovery port joined other marble games running
    on this machine. Use `--discovery-port` for such runs (noted for the test commands).

### Still needs a human hand-test (round 3)

- Whether easy bots are a fair first match for a real newcomer, and whether one win per step
  is the right pace (`SkillLadder` is shared; Dropline's side is `MarbleConfig.bot_level`).
- The 2 s solo warm-up: enough to find your own marble before the countdown?

## Round 2 (2026-12-20): a fresh course every race

Goal: a new, human-playable, fun course for every race, from a seeded generator, on by default,
with the four hand-made courses kept as a "classic" pick.

### What was built

- **`scripts/marble/course_gen.gd`**: a seed becomes a course def in the same shape as the
  classic ones (start + track pieces), built by the same `MarbleCourse` cursor. The id carries the
  generator version and the seed (`g1.48213`), so the host sends only that string. Each attempt is
  built and measured, and the first one inside 140-195 m wins (16 attempts at most; all 200 test
  seeds fit). Generation takes 0.3-1.2 ms on an idle core (median 0.6 ms in the test; the worst
  under this session's machine load was 4-65 ms).
- **Six themes, each with a character**: its own palette, name words and hazard weights, plus
  one "favourite" hazard that every course of the theme has. Meadow is gentle (narrows,
  staircases), copper is machinery (sweepers, post forests), glacier has ice and jumps, dusk has
  planks, canyon has jumps and staircases, lagoon has island hops and posts. Canyon and lagoon
  have new palettes (`MarbleView.THEMES`). Consecutive seeds cycle the themes, so a match of 3 or 4
  courses shows 3 or 4 different ones.
- **Layout rules**: 3 or 4 hazards between easy connectors (ramps, banked chutes, staircases, a
  zigzag), with corners in between. Headings only alternate between -Z and +X (the classic
  staircase up the screen), so a course can never cross or hang over itself. Every hazard starts
  with a **checkpoint on a wide flat**. Corners get 3.5 m of flat ground first, and staircases end
  on 3 m of flat (to brake on).
- **Hazards and their measured caps**: plank (2.8-3.2 m wide, at most 7 + 5 × (width - 2.8) m
  long, up to 8.5 m), island hop (two 4-5.5 m planks 3.0-3.2 m wide, with a 4.8 m wide island
  between), sweeper (a 10 × 10 m platform with an arm of 3.5 m spinning at 0.75-1.0 rad/s, so
  the arm alone can't push you off, plus gentle funnels in and out), post forest (an 8 m
  platform with lanes of 1.4 m or more), ice sheet, jump (kicker, 1.6-2.2 m gap, 1.0-1.4 m drop,
  wide landing), narrows, staircase. At most two plank sections a course, never the same hazard
  twice in a row.
- **Readable at a glance**: the countdown shows the name and what's on it ("Two island hops and
  a sweeper."), above the number so it stays clear of the marbles' tags. With 3-4 on split
  screen it shows once, on a strip across the seam. How to Play and the menu say so.
- **Classic pick**: the menu's new **Tracks** row (Fresh every race / Classic four, saved),
  `--marble-tracks=fresh|classic`, and `--course=<classic id>` means a classic match. Personal
  bests are kept for classic courses only. A new match brings new seeds.
- **Network**: MB_SETUP's dictionary also carries `gen` (the version) and `geo`, the host's
  geometry hash (`MarbleCourse.geometry_hash()`: boxes, sweepers, gates and the centre line,
  rounded to the millimetre, md5). The client logs `geometry <mine>, host <theirs>: match`, and a
  mismatch puts a warning in the feed. The message layout is unchanged (one dictionary), and so
  is PROTOCOL.
- **Small `MarbleCourse` additions** (defaults keep the classic courses identical): `posts(...,
  inset := 0.12)`, `sweeper(..., arm := -1.0)`, `geometry_hash()`.

### How it was validated

`tests/marble_playtest.gd` grew a generated mode (`--gen=0..199`, a CSV, falls per *feature*),
a plank sweep (`--plank-sweep`) and a second keyboard model:

- **kid-mash**: holds a full push in one of 8 directions whenever it wants to steer at all, reacts
  14 ticks late and rolls 25% too fast. This was round 1's "keys" model. A worst case.
- **casual-tap**: taps the keys to steer (each press at least 100 ms), so on average it pushes as
  hard as it means to; it reacts 11 ticks late and rolls 12% too fast. This is the "casual
  keyboard player" the target is about. A first version of this model had a bug (it overshot and
  pressed the opposite key); the numbers here are with the fix.
- casual-stick and good-stick as in round 1, and fields of 8 normal bots (two seeds a course).

**Plank sweep** (falls per run on the plank, 16 runs; rest = from a standing checkpoint start,
fast = straight off a ramp):

| width × length | 6 m | 7 m | 8 m | 9 m | 10 m | 13 m |
| --- | --- | --- | --- | --- | --- | --- |
| 2.2 m, mash rest / fast | 11.2 / 5.9 | | 13.9 / 13.2 | | 16.8 / 13.2 | 17.9 / 14.3 |
| 2.6 m, mash | 0.31 / 0.19 | | 6.0 / 6.0 | | 8.9 / 8.4 | 12.6 / 10.9 |
| 2.8 m, mash | 0.06 / 0.12 | 0.06 / 0.12 | 0.19 / 1.12 | 0.81 / 5.81 | | |
| 3.0 m, mash | 0.12 / 0.00 | 0.12 / 0.00 | 0.12 / 0.12 | 0.31 / 1.06 | 1.50 / 3.00 | 3.0 / 6.4 |
| any width, tap or stick | 0-0.12 | | | | | 0.5 at 2.2 m fast |

A masher's zigzag grows along a plank. Under 3 m wide it falls off once the plank passes about
7-8 m. Hence the caps, which also bound Dusk-style long planks. A tapper or stick player hardly
ever falls off a plank at all.

**Fixes found by the generated runs** (60-seed samples, falls per run for casual-tap):

| Step | casual-tap mean | courses ≤ 0.5 falls/run | worst feature |
| --- | --- | --- | --- |
| first generator, old tap model | 0.78 | 38/60 | sweeper 0.98, jump 0.62 |
| tap model fixed, slower sweepers, short arm | 0.15 | 55/60 | sweeper 0.14, posts 0.10 |
| wider post forests and sweeper platforms, flat before corners | 0.08 | 57/60 | steps filler 0.10, sweeper 0.07 |

Then: gentler sweeper exits, a slower arm tip, flats after staircases, wider island hops.

**200 seeds (0-199), 3 runs per model, two 8-bot fields each** (final generator):

| Model | falls/run mean | median | p90 | worst course | courses ≤ 0.5 falls/run | courses with a DNF |
| --- | --- | --- | --- | --- | --- | --- |
| kid-mash | 0.83 | 0.33 | 2.00 | 11.7 | 104/200 | 2 |
| **casual-tap** | **0.03** | 0.00 | 0.00 | 1.0 | **198/200** | 0 |
| casual-stick | 0.03 | 0.00 | 0.00 | 0.67 | 196/200 | 0 |
| good-stick | 0.00 | 0.00 | 0.00 | 0.33 | 200/200 | 0 |

- **Bots**: on all 200 courses, both 8-bot fields finish inside the time limit; the last
  finisher is at most 30% of the way into it, and bots fall 0.02 times a race.
- **Falls per run on courses with the feature**, casual-tap / kid-mash: sweeper 0.04 / 0.07,
  staircase filler 0.08 / 0.22, posts 0.01 / 0.50, ice 0.00 / 0.42, island hops 0.00 / 0.56,
  plank 0.00 / 0.26, narrows 0.00 / 0.16, jump 0.00 / 0.06, everything else ≤ 0.02.
- **By theme** (casual-tap falls/run, mean length): meadow 0.00 / 162 m, glacier 0.00 / 166 m,
  lagoon 0.03 / 168 m, dusk 0.04 / 187 m, canyon 0.05 / 166 m, copper 0.07 / 168 m.
- **Variety** over the 200: 33-34 courses per theme. Hazards: posts 134, plank 100, narrows
  92, sweeper 85, jump 84, ice 81, staircase 50, island hops 41.
- The worst course for the tapper (g1.130, a sweeper first thing after the start) costs one fall
  a run.

For comparison, the classic Dusk Spires under the old mash model: 11 falls a run and 7/12 DNF for
casual keys.

Bot fields finish well inside the limit because par comes from length and hazards (length / 5.2
+ 1-3 s a hazard), and the limit is 2.5 × par.

**LAN**: a host with 5 bots (`--marble-courses=3`) and a client joining over `--net-sim=120,20,2`,
both headless, twice. The final run covered 7 different generated courses over three matches
(each new match drew new seeds). The client logged a geometry match on every one: 9 checks (the
welcome and each setup), 0 mismatches. The hashes agreed on the host's log too. An earlier run
under the previous generator matched on 6 of 6. Prediction is unchanged (average error 1.8 cm,
worst correction 1.15 m, dropped 0).

**Party**: `tests/party_test.gd --party-games=marble --party-clients=2` passes. Both clients
follow the host into a fresh course, report a geometry match, one leaves mid-race, and everyone
lands back in the party view. (Its "resources still in use at exit" lines also show with Tilt:
they come from the party harness, not Dropline.)

**Screenshots** (`test-output/gen/`, local): 10 generated courses (seeds 0-9: all six themes) at
the countdown, 10 s and 17 s, a 3-player split screen on a lagoon course, and the menu.
Things I checked: the countdown line is clear of the tags; copper's short sweeper arm is clear on
its wide platform; the lagoon's coral posts stand out against the sand; canyon and dusk read
well; checkpoint arches sit at every hazard.

### First-time-player audit (docs/playtest/audit/dropline.md)

- **Name tags mushed together on the start grid.** Before, a tag only faded (to 35%) when its
  marble sat within 1.6 m behind a rival's, and the black outline didn't fade at all. Now tags
  are laid out on the screen in order: your own marbles first, then tags already showing, then
  by place. A tag that would overprint one already drawn, with a small gap round it, fades out,
  outline and all. A hidden tag comes back only once it is clear by a margin, so a shuffling
  pack doesn't blink. Screenshots: on the grid the leaders' names show cleanly instead of
  "GlintShale…aw", and in a pack the front marble of each clump keeps its name.
- **Standings in race order with match points.** The panel now has two column heads: THIS
  RACE (the place numbers on the left) and MATCH PTS (the right-hand number). The
  split-screen leader panel has them too.
- **"Bots: None" in the menu shot.** Automated runs zero the bots so tests are reproducible,
  and a menu screenshot was zeroed as well. Now a run that only screenshots the menus (no
  --host, --join or --bot) keeps the player's default, "Fill the field". A real player always
  starts on "Fill the field": nothing but their own pick saves anything else. "None" now reads
  "None (race alone)", and the Quick Race text points at the Bots row.
- Low contrast (OF 8, red feed lines on orange) and the short courses: not changed here.
  Generated courses run 140-195 m (about 25-35 s) against Meadow's 18 s.

### Still needs a human hand-test (round 2)

- **Is a fresh course fun the first time?** The models say it's fair. Whether a first look at the
  countdown line plus the arches is enough to read a new course at speed needs people.
- **The masher's falls**: a player holding full pushes still falls about once a course (posts
  0.5, island hops 0.3-1, ice 0.4 a run). A real kid on a keyboard may well play like that.
  If they do, wider post forests or a further plank cap are the dials (`course_gen.gd`).
- **Sweepers are tamer** (a shorter arm, slower). Check that they are still a thrill and not just
  scenery.
- **Variety over a long evening**: six themes and eight hazard kinds. Do courses start to feel
  samey after ten races?

## Round 1 (2026-12-19)

Review of Dropline (`scripts/marble/`), 2026-12-19. What I tried, what I found, what I changed, and
the evidence. `MarblePhysics` is unchanged (its API and behaviour); see "Shared code" at the end.

## How I played it

- `tests/marble_test.gd` (all courses, physics, prediction, bot races).
- **A human-model harness, `tests/marble_playtest.gd`** (new). It runs "players" alone on every
  course: a `MarbleBot` seen through human hands. Each one acts on a state 8-14 ticks old (a
  reaction delay), uses keyboard keys (8 screen directions, all or nothing) or a stick, adds
  jitter, and rolls 5-25% faster than is safe. It reports falls per course piece, median and worst
  times, and DNFs, then runs fields of 8 normal bots with four seeds. The numbers are a proxy, not
  people. They are good for comparing pieces and courses, and for before/after, but not as
  absolute difficulty.
- Windowed bot races on all 4 courses with screenshots at 5/14/24 s, plus bursts around knocks.
- Split screen with 2 and 3 players, and the results screen.
- LAN host and join: `--net-sim=120,20,2`, `120,0,0` and `150,30,3`, with and without bots.

## Findings (most impactful first)

1. **Dusk Spires' sweeper was a deathtrap.** Its bar (9.4 m long, 1.6 rad/s) spans a 7 m pad with
   no rails. Anything on the bar's leading side gets bulldozed off the edge: the bar keeps
   contact, so braking against it does nothing. In a field of 8 bots, 4 fell there (seed 77). Bots
   that respawned at checkpoint 1 rolled back in at the same bar phase and looped, falling up to
   8 times in 40 s. In the human model, the good stick player fell there about once a run.
2. **Bots pinned each other on the post forests for about a minute.** When a post was dead
   ahead, the passing side flipped every few ticks, and two bots behind the same post pushed into
   each other (Copper samples 65, Dusk 88-90). On the host, the 4 s stuck reset hid this, but it
   still cost them the race. Solo hard bots were no faster than easy ones on Dusk (23.4 vs 23.1 s).
3. **The callouts sat on your own marble.** CHECKPOINT, FELL OFF! and 2ND PLACE! were drawn at 48%
   of the screen height, right where the camera keeps your marble. The results table also drew
   over the pane HUD (course panel and place).
4. **Knocks were felt but not seen.** A knock had a sound and a camera shake only, and only from
   4 m/s up. In an 8-bot race only 9-26 knocks a course reached that, while about 60 were at
   2.5 m/s or more. Online, a rival you hit only reacted a round trip later (the client's
   prediction treats other marbles as immovable).
5. **Checkpoints were badly placed on Meadow and Copper.** Meadow's checkpoints 1 and 2 were 21 m
   apart, and its plank was 41 m after checkpoint 2 (a long chute and a turn to roll again after
   every slip). On Copper, a fall at the second sweeper respawned you before the plank, so you
   had to cross the plank again.
6. **The 3-player split left a quarter of the screen empty** (sky). Two-player panes are tall and
   narrow, so you saw only about 12 m of the course across.
7. **Name tags piled up in a pack.**

Not problems, checked:
- Prediction is smooth: average error 1-2 cm at 120-150 ms. Without other marbles, the worst
  correction is 0.17 m. Big corrections come from knocks.
- No log errors or warnings in any run (one ObjectDB leak at exit came from my first spark
  timer, and is fixed).
- The courses have no holes in their floors (I probed a 0.25 m grid along every course; the only
  hits were my probe's interpolation at turns).
- Respawn pacing (1.1 s fall, 1.25 s ghost, the camera holding while you drop and then cutting
  to the checkpoint) reads well. Each course takes a good player about 17-23 s.

## Changes

| Change | Where |
| --- | --- |
| Bots time the sweepers. Near one, a few times a second, a bot plays each plan ahead with `MarblePhysics` on a copy of its marble (roll on, dash, crawl, and before the arms' reach, stop), using its own steering. It keeps the plan that gets furthest without going over the edge. `think()` takes the course clock as a new optional last argument (-1 keeps the old behaviour). | `marble_bot.gd`, `marble_server.gd`, `marble.gd` (autopilot) |
| A bot's passing side sticks to each post. A stalled bot backs off to one side. | `marble_bot.gd` |
| Dusk sweeper: 1.6 to 1.2 rad/s, pad 7 to 8 m wide. | `course_defs.gd` |
| Meadow checkpoint 2 moves to just before the plank section. Copper gets a 4th checkpoint before its second sweeper. | `course_defs.gd` |
| Knocks from 2.5 m/s up are announced (was 4). Each one adds a shock ring and sparks at the contact, plus a white flash and a quick squash on both marbles. | `marble_server.gd`, `marble_view.gd`, `marble_ball.gd`, `marble.gd` |
| Clients spark their own predicted knocks at once. They kick the rival they hit (its drawn and predicted position) until a snapshot that includes the knock arrives. | `marble.gd` |
| Callouts and the countdown move to the upper third. The pane HUD hides under the results table. Checkpoint pips fit 4 checkpoints. | `marble_hud.gd` |
| 3-player split: the fourth quarter follows the leader and shows the standings. 2-player panes zoom out a little (1.15), and quarters zoom in less (0.8, was 0.75). | `marble.gd`, `marble_hud.gd` |
| Tags fade on marbles packed right behind a rival. | `marble.gd`, `marble_ball.gd` |

Tried and rejected:
- **Bots waiting for a clear gap in the sweeper.** A full-width bar always crosses your line, so
  they stalled or got hit standing still: 42 falls in a Dusk field.
- **Bots judging the sideways shove of a hit analytically.** Better, but it missed the bulldozing.
- **Ramping keyboard keys** (0.12 s to a full push, like a virtual stick) to soften corrections on
  planks. In the model it made every key player much worse: Meadow casual keys went from 0 to
  4.75 falls a run, because it adds lag to the control loop.

## Evidence

Human model, 12 runs per row. Before the changes, then after:

| Course | Player | Falls/run before | Falls/run after | Median before | Median after |
| --- | --- | --- | --- | --- | --- |
| Copper | good stick | 0.58 | 0.25 | 23.5 s | 18.7 s |
| Copper | casual stick | 4.58 | 3.33 | 24.6 s | 25.2 s |
| Dusk | good stick | 1.67 (sweeper ×13) | 0.50 (sweeper ×0) | 28.0 s | 23.0 s |
| Dusk | casual stick | 4.25 (sweeper ×18) | 1.83 (sweeper ×0) | 44.4 s | 32.4 s |
| Dusk | casual keys | 7.92 | 7.25 | 76.1 s | 60.4 s |
| Meadow, Glacier | casual / good | 0 | 0 | about 17-20 s | unchanged |

Fields of 8 normal bots (4 seeds each), after the changes: all 8 finish on every course and seed,
and the last one is home by 28.5 s. Falls per field: Meadow 0, Copper 0-2, Glacier 0-2, Dusk 1-3.

Before, with the original code (seed 77): on Copper, only 7 of 8 finished inside the 120 s limit
(the last at 49.5 s); on Dusk, 4 bots fell at the sweeper. With the post code still original
(seeds 77 and 13), a bot sat still for 58-60 s at Copper sample 65 and at Dusk sample 90, wedged
behind a post.

`marble_test.gd`, solo hard bot: Dusk 23.4 s before, 19.1 s after; Copper 17.2 s before, 19.0 s
after (it now waits for the sweepers rather than barging through and being lucky). PASS.

LAN prediction, with the client racing an autopilot against the host's bots:

| Link | Runs | Average error | Worst correction |
| --- | --- | --- | --- |
| 120 ms ±20, 2% loss, 5 bots, before | 1 | 2.2 cm | 1.86 m |
| 150 ms ±30, 3% loss, 6 bots, before | 2 | 2.0, 2.4 cm | 1.93, 1.36 m |
| same links, after (Meadow, Copper, Dusk) | 7 | 1.3-2.4 cm | 0.45-2.47 m |
| 120 ms ±20, no bots, after | 1 | 1.0 cm | 0.82 m |

At 0.4 m or more, almost every correction happens with another marble within 1.6 m: they are
knocks the client couldn't foresee. The worst correction swings from run to run, so the kick
change shows no measurable effect on it either way. Its point is what you see: a rival you hit
moves at once. The average error is unchanged. In one windowed client run (Dusk, 6 bots), the
client's autopilot was still at the sweeper at 14 s, in 8th place. Three headless reruns of the
same setup finished normally (2nd-6th), so it was probably a run of falls, but it's worth a
look in a real game.

Screenshots: `test-output/` (local, not committed). The callouts sit above the marble, the
3-player leader quarter has its standings, and knock rings show at the start pack and at the
Copper sweeper.

Host cost of the bots' sweeper planning (8 bots, 25 s, physics plus bots per 60 Hz tick):
playing every plan out each replan cost up to 14 ms in a tick (p99 about 9 ms). Now a bot plays
out only rolling on and a dash, and the crawl and stop only when both of those go over the
edge: average 0.8-1.0 ms, p99 5-6 ms, worst 10-11 ms. A coarser 3-tick rollout step was
cheaper still (worst 5-8 ms) but made bots misjudge Copper's second sweeper (one field took
115 s), so it was dropped. Staggering the replans didn't help on its own.

## Still needs a human hand-test

- **Planks with a keyboard.** In the model they are by far the top fall spot for key players
  (the 8 directions give all-or-nothing pushes). Dusk's first plank (13 m × 2.2 m), 20 m after
  the start, is the harshest: casual key players fell about 1.2 times a run there. Check whether
  people find it a fair test or a wall. If it's a wall, shorten it to about 10 m.
- **Copper's and Dusk's post forests**: whether bounces off the posts throw you off too often
  (the outer posts leave no lane to the edge).
- **Knock feel at the start**: eight marbles jostle off the grid and every contact separates at
  2.2 m/s or more (`KNOCK_MIN`). It's lively, but check that it doesn't read as popcorn. Bots
  now pile up waiting at Copper's first sweeper, which looks like a fun jam in screenshots.
- **The online kick**, on a real laggy link: does a rival you hit now feel immediate, and does
  it ever visibly snap back when the host disagrees?
- **Split screen with real pads** (the automated runs only drive P1).

## Shared code

- `MarblePhysics`: untouched (no API or behaviour change).
- `MarbleBot.think(st, course, others, dt, t := -1.0)`: a new optional last argument. Without
  it, a bot ignores the sweepers as before. Its post passing and stall escape changed for every
  caller.
- `MarbleServer.BUMP_LOUD` 4.0 to 2.5 (Dropline's own constant).
- No shared files touched (`proto.gd`, `settings.gd`, `audio.gd`, `ui_theme.gd`). PROTOCOL
  unchanged.

Round 2:

- `MarblePhysics`: untouched again (API and behaviour).
- `MarbleCourse` (Dropline's own, but Edgeline may read it): only additions with defaults that
  keep current behaviour (`posts(..., inset := 0.12)`, `sweeper(..., arm := -1.0)`,
  `geometry_hash()`). The four classic courses build the same as before.
- `scripts/app/games.gd`: Dropline's own entry, blurb only ("on a new course every race").
- MB_SETUP: its dictionary has two more keys (`gen`, `geo`). The message layout and PROTOCOL
  are unchanged; an older client ignores them.
