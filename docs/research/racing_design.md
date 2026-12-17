# Research: top-down multiplayer arcade racing mode ("like Mini Racer on Reddit")

Goal: a second game mode inside the shooter. Godot 4 / GDScript, 2D, up to 8 players over LAN plus bots.
Sources are linked inline. Numbers marked (start) are our own starting values for playtesting, not sourced.
Research date: December 2026.

---

## 1. What is "Mini Racer on Reddit"?

### Most likely candidate: Mini Racer, a Reddit (Devvit) daily time-trial game
- Reddit hosts interactive games inside posts through its Devvit developer platform (other racing examples: Delta-V Racing, Reddit Daily Race; https://devpost.com/software/delta-v-racing, https://devpost.com/software/racy98).
- **Mini Racer** has its own subreddit, **r/MiniRacerGame**, with pinned "Mini Racer Daily" and "Mini Racer Campaign" posts. Its companion site https://miniracer.club/ links every Play button to those Reddit posts.
- What the site says about the game (https://miniracer.club/):
  - Top-down **time attack** on short circuits. Its pitch is easy to play and hard to master.
  - A **new daily track at midnight UTC**, the same circuit for everyone, with a countdown to the next one.
  - A permanent **Campaign** of tracks.
  - **Four surfaces that drive differently:** Street, Dirt, Track, Snow.
  - **Four medals per track:** Bronze, Silver, Gold and the creator's **Author** time. On the example track "Sunlit Temple" they are Author 9.080 s, Gold 9.230 s, Silver 9.410 s, Bronze 9.800 s. So **one lap is about 9-10 s**, Gold is about 1.7% above Author, Silver about 3.6%, Bronze about 8%.
  - **Head to head means asynchronous play:** you share your best run as a **ghost link** and friends race it. The site describes no live racing.
- A GitHub project describing the Reddit app (github.com/shimrut/mini-racer, now 404; content seen only in a search-engine summary) adds:
  - it is a quick **one-lap** race;
  - daily track cards show your best time, your medals and how long the track stays available;
  - there is a daily leaderboard ("Standings");
  - results can be shared as comments in the post's pinned score thread;
  - a setting auto-posts a new race every day (UTC).
- An open-source clone, "Daily lap", says it was inspired by Reddit's Mini Racer (https://github.com/datakyle/miniracer). Its README likely mirrors the original's feel:
  - **The car accelerates by itself.** You only steer: hold the left or right half of the screen, the arrow keys, or A/D.
  - Steering reaches full rate in about 40 ms. Steering hard drops grip, so the car **slides about 40°**. Letting go snaps grip back in about 0.2 s.
  - **Wide slides cost a little speed**, so a clean line stays fastest.
  - Walls slow you down but never end a run.
  - 5 tries per day; your best lap counts.
  - Ghosts are stored as **steering inputs** and replayed by a **deterministic sim**. The server re-simulates uploaded laps rather than trusting the claimed time.

### Other candidates with the same name (less likely)
- Mini Racer by Noodle Games (itch.io): a top-down circuit racer prototype with arcade physics. One player complains the AI is very hard and shoves you off the line (https://noodlegames.itch.io/mini-racer, https://itch.io/post/4790051).
- Gamaverse "Mini Racer": a browser racer against up to 3 bots that can switch between top-down and chase views (https://gamaverse.com/mini-racer-game/).
- Driftin.io (2016): a top-down .io browser racer, 20 laps on one of two tracks (https://www.giantbomb.com/driftinio/3030-72806/).
- What they share: a top-down view, tiny cars, short laps, instant replays, browser-friendly controls.

### Reddit reception
- Reddit could not be fetched directly in this research, so these are **inferred** points, not quotes:
  - **Likely praise:** the daily ritual (a Wordle-style shared puzzle), the ~10 s lap with instant retry, medals as clear goals, beating a friend's ghost, and handling where each surface feels different.
  - **Likely complaints** in this genre: wanting more than one track a day, wanting live head-to-head, and leaderboard trust. The clone answers the trust problem with server re-simulation.
- **Takeaway:** the "Mini Racer feel" is short, readable laps, slidey but forgiving handling, instant restart, medals and ghosts. Our game adds what it lacks: **live 8-player races with bumping**.

---

## 2. Lessons from classic and modern top-down racers

| Game | What to take | What to avoid |
|---|---|---|
| Micro Machines (1991+) | Toy-scale tracks made of everyday objects. Head-to-head "push them off the screen" scoring: 4 points each, a point moves to the leader, first to 8 wins. In MM2 a car that drops off-screen is out (https://www.techradar.com/news/gaming/why-micro-machines-was-a-small-racer-with-a-big-heart-1288403/2, https://en.wikipedia.org/wiki/Micro_Machines_2) | Heading-relative steering is hard to read when the car drives down the screen |
| Micro Machines World Series (2017) | Party energy | Weapons that **destroy** cars in one hit. Reviewers report finishing 12th after repeated hits with no way back. Handling called "loose and floaty" (https://wccftech.com/review/micro-machines-world-series, https://www.gamegrin.com/reviews/micro-machines-world-series-review, https://www.thesixthaxis.com/2017/06/30/micro-machines-world-series-review/) |
| Super Sprint (1986) / Super Off Road (1989) | Whole track on one screen. Collect **wrenches** (3 = one upgrade: traction, acceleration or top speed). Super Off Road is "Super Sprint with dirt" and adds jumps and nitro (https://en.wikipedia.org/wiki/Super_Sprint, https://wikiwand.com/en/articles/Super_Off-Road) | Fixed screen limits track size |
| Circuit Superstars (2021) | Sits between arcade and sim. Each car class needs its own approach. Tracks built for **pack racing and slipstream duels**; hosts can tune slipstream strength (https://traxion.gg/circuit-superstars-review-the-stylised-simulator/, https://traxion.gg/how-the-upcoming-spring-patch-refines-circuit-superstars-unique-formula/) | AI difficulty set mainly by **lower straight-line speed**, which makes low difficulties feel unfair in corners (https://www.the-race.com/gaming/the-motorsport-loving-child-of-mario-kart-and-micro-machines/) |
| art of rally (2020) | Camera **rotates with the car** so you always see ahead; 8 selectable camera positions (https://traxion.gg/heres-why-so-many-rally-games-going-top-down/, https://gog.com/forum/art_of_rally/camera_angles) | The camera struggles in twisty sections; the top-down view is a common reason players quit (https://godisageek.com/reviews/art-of-rally-review/) |
| Absolute Drift (2015) | Drift-first handling with a **separate handbrake**; drift quality depends on speed and countersteer; minimal controls (https://www.nintendolife.com/reviews/switch-eshop/absolute_drift, https://traxion.gg/absolute-drift-zen-edition-nintendo-switch-review) | Steep learning curve. Feels like a tech demo without structure |
| Rush Rally Origins (2022) | Handling that rewards precision but leaves leeway. Time trial with **downloadable ghosts** and leaderboards (https://traxion.gg/rush-rally-origins-pc-review-essential-top-down-racing/) | Procedural stages feel repetitive (https://traxion.gg/rush-rally-origins-review/) |
| Death Rally (1996) | Weapons are an **option** (play with or without). Money and upgrades between races give long-term goals (https://en.wikipedia.org/wiki/Death_Rally, https://www.pocketgamer.com/death-rally/review/) | Few options at the start |
| Ultimate Racing 2D (2018) | Big fields: up to 8 local and 20 online players; aggressive AI (https://store.steampowered.com/app/808080, https://operationsports.com/ultimate-racing-2d-review-a-fantastic-retro-racer) | Sim-leaning handling that is hard for newcomers (https://www.nintendolife.com/reviews/switch-eshop/ultimate_racing_2d) |
| RC Pro-Am (1988) | Pickups mid-race, upgrade letters | Known as a rubber-band AI example (https://tvtropes.org/pmwiki/pmwiki.php/Main/RubberBandAI) |

### 2.1 Arcade top-down car physics: what feels good
- **Split velocity into forward and lateral parts and give each its own friction.** One friction value on the whole velocity feels like ice (https://eathealthy365.com/how-2d-car-physics-work-in-video-games/, https://asawicki.info/Mirror/Car%20Physics%20for%20Games/Car%20Physics%20for%20Games.html).
- **Don't remove all lateral velocity.** Killing it completely makes the car feel "on rails". Let the skid amount depend on the situation and the surface (https://phaser.io/tutorials/box2d-tutorials/top-down-car-physics).
- **Godot reference (KidsCanCode, CharacterBody2D):**
  - steering uses a bicycle model;
  - each frame, velocity is lerped toward the heading by `traction * delta`;
  - traction is 10 at low speed and 2.5 above a slip speed of 400 px/s, so the car grips when slow and slides when fast;
  - other values: steering 15°, engine 900, linear friction -55, quadratic drag -0.06 (top speed ends up near 600 px/s), brake -450, reverse cap 250;
  - source: https://kidscancode.org/godot_recipes/4.x/2d/car_steering/index.html
- **Drift recovery rate** is the key feel knob: how fast the travel direction catches up to where the car points. Lower means longer drifts (https://www.construct.net/en/forum/construct-3/how-do-i-8/create-realistic-drifting-159837).
- **Mini Racer-style traction lerp:** grip drops past a steering threshold and recovers in about 0.2 s; slides cost a little speed (https://github.com/datakyle/miniracer).
- **Drift boost (Mario Kart mini-turbo):**
  - holding a drift charges tiers shown by spark colour (blue, orange, purple);
  - **releasing** the drift fires a boost;
  - higher tiers last about 2-3x longer;
  - sources: https://www.mariowiki.com/Mini-Turbo, https://www.nintendolife.com/guides/mario-kart-8-deluxe-drift-boost-how-to-skid-and-get-a-boost
- **Handbrake:** Absolute Drift keeps a separate handbrake for starting drifts. The Mini Racer clone starts drifts with hard steering alone. Supporting both suits keyboard and gamepad.
- **Gotcha:** zeroing lateral velocity on a kinematic body makes the car shoot off walls like a bar of soap after a hit. Handle wall contact separately (https://itch.io/post/1915558).

### 2.2 Camera
- **Heading-up (rotating):**
  - easiest to steer, because left on the stick is always the car's left;
  - art of rally uses it so you always see ahead;
  - costs: possible motion sickness, a minimap that doesn't match the screen, and trouble in twisty sections;
  - source: https://gamedeveloper.com/game-platforms/let-s-talk-about-top-down-view-camera-system-for-a-racing-game
- **Fixed north-up (Super Sprint, Micro Machines, Death Rally):**
  - suits arcade play;
  - with heading-relative ("tank") steering, a car driving down the screen feels mirrored;
  - one developer found their early fixed-camera choice was wrong after playtests;
  - Death Rally doesn't need rotation because cars mostly drive sideways across the screen;
  - same source as above.
- **Look-ahead is the common middle ground.** Offset the camera toward the travel direction, or toward the inside of the turn, to show what is coming (https://construct.net/en/tutorials/race-car-cam-topdown-racing-143, https://forum.gdevelop.io/t/top-down-camera-for-a-driving-game/42138).
- **Speed feel comes mostly from the camera.** One developer saw no difference after doubling car speed until the camera was fixed. Wider view (zoom out) and shake help (https://www.itechguides.com/how-to-make-a-racing-game-feel-fast-and-responsive/).

### 2.3 Collisions and bumping
- Bumping is part of the Micro Machines and Super Sprint fun. But the Noodle Games Mini Racer AI was criticised for shoving the player out of the way at the start (https://itch.io/post/4790051).
- Keep contact **soft**: equal masses, low bounce, no damage.
- Walls should **scrub speed, not stop the car**. In Mini Racer, walls slow you but never end the run.

---

## 3. What makes multiplayer racing fun

### 3.1 Catch-up mechanics
- **Rubber-banding** (AI speeds up behind you and eases off ahead) keeps races close. It is resented when players can see it, and it makes skills like drafting matter less (https://gamedeveloper.com/design/rubber-banding-as-a-design-requirement, https://www.avclub.com/5-games-totally-ruined-by-rubberbanding-ai).
- **Pure's alternative, "Dynamic Competition Balancing"** (https://gamedeveloper.com/design/the-pure-advantage-advanced-racing-game-ai):
  - AI cars get a **skill offset**, not a speed hack, aimed at moving target points around the player;
  - the offset is bounded per difficulty;
  - it is turned **off in the last 20%** of the race, so the AI cannot recover from its own mistakes or punish the player's late ones;
  - the AI uses top skill for the first seconds after the start.
- **Position-weighted items (Mario Kart):** the strongest items, which hit players ahead, drop mostly for cars at the back (https://www.itechguides.com/why-mario-karts-rubber-band-ai-feels-rigged-not-just-hard/).
- **Slipstream:**
  - follow closely for a moment, a cue appears, then you get a short boost of about 3 s that ends early on any hit;
  - it can be chained from car to car;
  - it is skill-based catch-up that only helps cars **behind**;
  - sources: https://www.mariowiki.com/Slipstreaming, https://www.thegamer.com/mario-kart-tour-slipstream-guide/
- **Gate it to cars that are behind.** A pure proximity check also speeds up cars that are side by side, so require the follower to be behind within an angle (https://forum.reizastudios.com/posts/107314/).

### 3.2 Pickups and weapons vs pure racing
- World Series shows the failure case: one-hit-kill weapons lead to repeated wrecks and players who can't recover (see §2).
- Death Rally makes weapons optional.
- Super Sprint uses pickups (wrenches) as **upgrades**, not attacks.
- **Conclusion:** weapons should **slow or spin** a car for about 1 s, never destroy it. Make them a lobby toggle.

### 3.3 Formats
- **Short races.** Mini Racer laps are about 10 s. The shooter's own research uses ~3 min matches and under 30 s between matches (`docs/research/arcade_design.md`).
- **Elimination:**
  - Micro Machines 2 knocks out a car that falls off the shared screen unless it has travelled furthest; World Series' Elimination is the same idea;
  - over a LAN with separate screens, use **"last place out every N seconds or every lap"** instead;
  - source: https://www.stuff.tv/?p=351508
- **Cup:** points by finishing order over several races (classic Grand Prix structure).
- **Time trial with ghosts:** Mini Racer, Rush Rally Origins, Trackmania.
  - Trackmania online is effectively a live time trial: cars **don't collide** and appear as ghosts;
  - watching faster players teaches you lines;
  - sources: https://en.wikipedia.org/wiki/TrackMania_Nations, https://godisageek.com/reviews/trackmania-review/

---

## 4. Replayability

- **Medals:** four tiers per track (Mini Racer, Trackmania).
  - Mini Racer's spacing: Gold about 1.7%, Silver about 3.6%, Bronze about 8% slower than Author (https://miniracer.club/).
  - Trackmania examples are wider: on a 36 s map, Gold is +8%, Silver +23%, Bronze +52% (https://devtrackers.gg/trackmania/p/92351a6c-totd-20-05-2023-seasonal-sprint-by-evo-xlrb-discussion).
  - Our LAN game is more casual, so Trackmania-style spacing fits better.
- **Daily / seeded track:**
  - same circuit for everyone and a midnight reset (Mini Racer, Musclecar Online: https://store.steampowered.com/sub/59431);
  - the clone seeds a procedural generator from the date (https://github.com/datakyle/miniracer).
- **Procedural tracks:** random points, then convex hull (no self-crossing), then midpoint displacement for bends, then push close points apart and limit angles, then smooth with **centripetal Catmull-Rom** (no loops or cusps) (https://gamedeveloper.com/programming/generating-procedural-racetracks, https://gh.r-mj.com/lukelmg/procedural-tracks, https://en.wikipedia.com/wiki/Centripetal_Catmull%E2%80%93Rom_spline).
  - Weakness: Rush Rally's procedural stages get repetitive, so use a hand-made campaign plus a seeded daily.
- **Surface variety:** Mini Racer has Street, Dirt, Track and Snow, each driving differently. Super Off Road adds jumps and mud.
- **Distinct track features:** jumps, shortcuts with a risk (an AI branch decision weighs the shortcut's gain against its risk; https://www.gameaipro.com/GameAIPro/GameAIPro_Chapter38_An_Architecture_Overview_for_AI_in_Racing_Games.pdf), boost pads, oil, ice, sand, and crossover bridges (figure-8).
- **Long-term goals:** personal bests, medals per track, unlockable cosmetics.
  - Death Rally's unlocking is its best-liked part.
  - Absolute Drift's unlockable cars disappointed when they only changed handling.
  - So **cosmetic unlocks (colours, hats, trails)** are a safe choice; the shooter already has hats.
- **Track editor:** a big replay driver in Trackmania. Consider it later. A text or tile format keeps it feasible.

---

## 5. Netcode for multiplayer racing

### 5.1 Models
1. **Server-authoritative with client prediction.**
   - The server simulates every car. Each client predicts its own car, then rewinds and replays its inputs when corrections arrive. Positions are smoothed, velocities snapped (https://gafferongames.com/post/networked_physics_2004/).
   - Gaffer notes this works best when owned objects mostly interact with a **static world**. Car-to-car contact is the hard case.
   - Rocket League predicts everything, including remote cars, and re-simulates at 120 Hz (https://www.gdcvault.com/play/1024972/). That is heavy.
2. **Entity interpolation for remote cars.**
   - Remote cars are drawn from real snapshots about one interval in the past (around 100 ms on the internet).
   - Your own car lives in the present, so the two sit in **different time frames**. You see opponents slightly behind where they really are (https://www.gabrielgambetta.com/entity-interpolation.html).
3. **No car-to-car collisions (ghosts).**
   - Trackmania online and Mars Rally drop car contact. Latency stops mattering and times stay comparable (https://marsrallychampionship.com/blog/ghost-style-multiplayer-racing-netcode, summary from search).

### 5.2 Fit with our existing netcode
- `player.gd` already uses **owner authority over movement**. The local player or the host's bot simulates itself and reports STATE at 30 Hz; the host validates. Remote players are interpolated `INTERP_DELAY` behind the host clock.
- On a LAN the round trip is a few ms (more over Wi-Fi), so **cars can keep this model**:
  - the owner simulates its car and sends state at 30 Hz: position, rotation, velocity, steer, drift and boost flags;
  - the host validates, then broadcasts snapshots;
  - the host simulates bot cars.
- **Car-to-car bumps under latency.** Each owner sees others in the past, so two cars can each "see" a different overlap. Options:
  - (a) **Owner-resolved soft bumps:**
    - each client pushes only **its own** car out of a remote car's *extrapolated* position (snapshot plus velocity × delay);
    - the push is a small, capped impulse along the contact normal;
    - symmetric and cheap; a hit can feel slightly off but never teleports anyone.
  - (b) **Host-issued bumps:**
    - the host sees an overlap in its authoritative view and sends a BUMP event (impulse vector) to both owners, who apply it;
    - consistent for both players, but felt about RTT/2 later (invisible on a LAN).
  - (c) **Ghosting:** no contact. Use for time trial, for the first 2-3 s after the start (stops the pile-up at turn 1), and for 1.5 s after a reset to the track.
  - **Recommended:** (a) for immediate feel, plus (b) when (a) misses an overlap the host clearly sees, plus (c) in the cases listed.

### 5.3 Laps, anti-shortcut and ranking
- **Ordered checkpoints.** Gates across the track about every 1/8 of a lap. A gate counts only if it is the *next* expected one; a lap counts only once all gates are passed.
  - The host checks every gate crossing against the swept segment between two STATE updates.
  - Teleport check: reject a position jump greater than `max_speed × dt × 1.5`.
- **Single progress value.** Rank cars by `lap × N + checkpoint_index + fraction`, where the fraction is the projection onto the centerline between gates. Position = 1 + number of cars with higher progress (https://discussions.unity.com/t/logic-of-calculating-player-positions-in-a-race/389359, https://coddy.tech/learn/courses/godot_game_neon_circuit/race_position).
  - **Clamp how much progress can grow per tick**, so cutting a corner can't jump you ahead.
  - Main pitfalls: driving backward and shortcuts (https://forums.unrealengine.com/t/best-way-to-calculate-racer-position-in-a-looped-racing-game/448289).
- **Wrong-way warning:** the dot product of velocity and track tangent stays below -0.5 for 1 s.
- **Finish timing:** the host computes the exact crossing time inside the tick by interpolating along the segment, for ms precision. Ties go to the earlier interpolated time.
- **Ghosts and anti-cheat for records:**
  - Mini Racer's clone stores input sequences and re-simulates them on the server (needs a deterministic sim; https://github.com/datakyle/miniracer);
  - for us, recording **position samples at 20-30 Hz** for ghosts is simpler and enough on a LAN.

---

## 6. Racing bot AI

From Tomlinson & Melder, *Game AI Pro* ch. 38 (https://www.gameaipro.com/GameAIPro/GameAIPro_Chapter38_An_Architecture_Overview_for_AI_in_Racing_Games.pdf), unless noted:

- **Simple games can follow a predefined spline.**
  - Emulate cornering speed, acceleration and braking with formulas.
  - Check whether the spline ahead is blocked within braking distance.
  - Bots should still use the **same input interface as humans** (steer/throttle/brake), so they are interchangeable.
- **Layers:**
  - persona: skill, aggression, mistakes;
  - strategic: 1-10 Hz behaviour choice;
  - tactical: per frame;
  - control: inputs;
  - plus collision avoidance at short and long range.
- **Behaviours:** normal driving, overtake, defend/block, branch (shortcut), recover.
  - Choose by utility score with **hysteresis**, so bots don't flip between behaviours.
  - Wait a few seconds after an aborted overtake before trying another.
- **Skill as a grip multiplier**, not a speed cap.
  - It scales cornering speed and braking distance.
  - Small ranges have big effects: about 98-99% of grip for strong bots, about 80-82% for an easy race.
  - Add a **"biorhythm"**: skill drifts slowly (e.g. a 100 s sine) so bots sometimes become passable.
- **Recover:**
  - trigger when pointing the wrong way or off track;
  - build the trigger score up over a few seconds rather than reacting to one frame, so bots aren't reset too eagerly;
  - first stabilise and slow down, then rejoin while giving way to traffic.
- **Balance** for a spread of cars across the field, so the player always has someone close to race. Tune it by hand against human players.
- **Circuit Superstars lesson:** difficulty set only by straight-line speed feels unfair in corners. Scale corner grip, reaction and mistakes instead (https://www.the-race.com/gaming/the-motorsport-loving-child-of-mario-kart-and-micro-machines/).
- **Pure lesson:** keep any catch-up bounded and turn it off for the last 20% (§3.1).

---

## 7. Recommendations for our game (prioritised)

Units: px at the shooter's scale. Players move on foot at 290 px/s, radius 18. All values are (start) unless cited.

### P0: core feel and the race loop
1. **Car body:** about 44×24 px CharacterBody2D with a capsule collider, own physics layer. Same 8 colours and hats as players (hat on the roof).
2. **Controls:**
   - throttle (W / RT), brake-reverse (S / LT), steer (A/D / stick X), **handbrake / drift** (Space / A button), use-item (if items are on), reset-to-track (R, after a 1 s hold);
   - heading-relative steering;
   - optional **"auto-gas"** setting that copies Mini Racer: throttle is always on and you only steer (https://github.com/datakyle/miniracer).
3. **Handling parameters (start):**
   - **Top speed** 620 px/s (range 550-750, about 2.1× on foot). **Accel** 0 to top in about 1.4 s. **Brake** about 3× accel. **Reverse cap** 200.
   - **Coast drag:** quadratic drag plus linear friction tuned so coasting from top speed takes about 2.5 s (KidsCanCode pattern: drag overtakes friction near top speed).
   - **Steering rate:** 3.2 rad/s at low speed, down to 2.0 rad/s at top speed. Steering only when moving, scaled by speed (bicycle model). Input reaches full value in about 40-60 ms.
   - **Grip** = rate at which velocity is lerped toward the heading:
     - normal 10/s below 300 px/s and 6/s above;
     - drifting 2.0-3.0/s;
     - snap-back after a drift about 0.2 s (Mini Racer clone).
   - **Drift entry:** handbrake, or steering above 80% while above 55% of top speed. Slide angle limited to about 40-45°.
   - **Drift cost:** lose 0.5-1.5% of speed per second per 10° of slip angle, so clean lines stay faster.
   - **Drift boost:**
     - drift for 0.7 s for tier 1, 1.4 s for tier 2;
     - on release: +18% top speed for 0.5 s (tier 1), or +25% for 0.9 s (tier 2);
     - tyre sparks blue, then orange (Mario Kart mini-turbo pattern).
   - **Walls:** remove 70% of the speed component into the wall, keep 85% of the tangential speed, small spin away from the wall, no damage.
   - **Car-to-car:** equal mass, restitution 0.3, push impulse capped at 180 px/s.
4. **Surfaces** (multipliers on top speed / grip):

   | Surface | Top speed | Grip | Other |
   |---|---|---|---|
   | Asphalt | 1.0 | 1.0 | |
   | Kerb | 1.0 | 0.9 | rumble sound |
   | Dirt | 0.92 | 0.6 | dust |
   | Grass / off-track | 0.65 | 0.7 | |
   | Sand | 0.55 | 0.8 | extra drag |
   | Ice | 1.0 | 0.25 | |
   | Oil patch | 1.0 | 0.1 for 0.6 s after contact | |
   | Boost pad | +35% for 0.8 s | 1.0 | |
   | Mud / water | 0.7 | 1.0 | splash |

   Four of these (Street, Dirt, Track, Snow) mirror Mini Racer.
5. **Camera:**
   - **north-up**, consistent with the shooter;
   - **look-ahead** along velocity: 0.3 s of velocity, capped at 30% of the half-screen, smoothed;
   - **zoom out with speed**: 1.0 at rest to 0.85 at top speed, 0.8 while boosting;
   - shake only on big hits (0.15 s), with the existing settings toggle;
   - later, a heading-up camera option for players who want it (art of rally).
6. **Race format:**
   - **3 laps** of about 25-35 s, so races last **90-120 s**;
   - grid start in 2-wide rows, order reversed from the previous race's results in a cup;
   - **ghosting for the first 2.5 s**;
   - when the first car finishes, a **20 s timer** for the rest; unfinished cars are ranked by progress.
7. **Flow, reusing match_loop:**
   - lobby, then track vote (reuse vote_screen), then a 3 s countdown with **5 red lights then green**;
   - race, results (12 s), vote, next race. Under 30 s between races, like the shooter;
   - finished players **spectate**: cycle through cars, defaulting to the closest battle.
8. **Ranking and lap validation:**
   - checkpoint gates about every 1/8 lap; host-side progress value with a per-tick growth clamp; wrong-way warning;
   - **reset to the last gate** (R, or automatically after 3 s off track or stuck), with 1.5 s of ghosting.
9. **Netcode:** keep owner authority plus host validation (speed cap, ordered gates, teleport check). Interpolate remote cars. Soft owner-resolved bumps plus host-issued BUMP events. No contact in time trial (§5.2).

### P1: modes and catch-up
10. **Modes, in order:**
    1. **Race** (single, or a **Cup** of 4 tracks with points 10-8-6-5-4-3-2-1);
    2. **Time Trial**: one-lap hot laps, instant restart, PB ghost, medals (the Mini Racer loop);
    3. **Elimination**: from lap 2, last place is knocked out every 20 s; knocked-out players spectate;
    4. **Daily seeded track** with a local or LAN leaderboard.
    - Later: weapons on/off as a lobby toggle (Death Rally).
11. **Catch-up:**
    - **slipstream**: within 220 px behind and ±20° of the car ahead, charge for 0.8 s, then +12% top speed for 1.5 s, chainable;
    - pickups weighted by position, if items are on;
    - **no hidden speed boost for humans**;
    - bot-only bounded skill offset (Pure-style, ±4% grip, off in the last 20%).
12. **Items (optional, never destructive):**
    - Boost; Oil slick (spin, 0.8 s of low grip); Bouncy mine (spin plus 40% speed loss); Homing bumper (spin);
    - all recover within about 1 s;
    - reuse the pickup pad visuals.
13. **Bots:**
    - follow a racing-line polyline baked per track (an offset from the centerline at each apex);
    - **look-ahead target** at `90 + 0.35 × speed` px;
    - steer with a P controller on the heading error;
    - target speed from the curvature in the next 250-450 px: `sqrt(a_lat × R) × skill`; brake when above it;
    - skill: Easy 0.82 / Normal 0.92 / Hard 0.98 grip, plus a 100 s biorhythm of ±3%;
    - Easy bots also make random line errors and react later;
    - avoidance: if a car ahead within 120 px is slower, shift the lateral offset toward the wider side; let bots overtake under braking;
    - stuck (speed under 40 px/s for 1.5 s, or wrong way for 2 s): reverse with opposite steering for 0.8 s; if still stuck after 4 s, reset to the last gate;
    - bots drive through the same input interface as humans.

### P2: content and replayability
14. **Six launch tracks**, each with one signature feature. Laps of 25-35 s, track width about 6-8 car widths:
    1. **Grand Prix Park**: flowing asphalt, kerbs, 2 boost pads (the tutorial track);
    2. **Figure-8 Crossover**: a **bridge** with layer switching at ramp triggers; contact under the bridge is disabled;
    3. **Dust Bowl**: dirt with **2 jumps** (airborne 0.4-0.6 s, no steering in the air, squash on landing) and one risky shortcut through sand;
    4. **Frostbite**: snow and **ice** sections, wide run-off;
    5. **Downtown**: 90° street corners, an **oil** zone, a tight chicane;
    6. **Desert Dunes**: sand traps beside the racing line, long straight for slipstream (fits the shooter's desert look).
    - Reuse map data / world_builder for props and borders.
15. **Medals per track:**
    - store an Author time (set by the developer); Gold = Author × 1.05, Silver × 1.15, Bronze × 1.35;
    - spaced between Mini Racer and Trackmania, because our players are more casual;
    - save personal bests and the PB ghost locally.
16. **Cosmetic unlocks** from medals: paint patterns, tyre-trail colour, horn sound (Death Rally shows progression works; Absolute Drift shows stat unlocks disappoint).
17. Later: procedural track from a daily seed (hull, displacement, Catmull-Rom), and a track editor.

### UI (P0-P1)
- **Big position** ("3rd / 8", animated on change). **Lap 2/3**. Current lap time, best lap.
- **Split delta** at each gate against your PB (green or red, 1.5 s).
- **Minimap** in a corner: track outline with coloured dots, leader ringed, own dot larger.
- **Name tags** over cars (shrink with distance).
- **Wrong-way arrow** and banner.
- **FINAL LAP** banner with a music lift; finish card ("1st!") with time and gap.
- Results: position, name, total time, best lap, gap, cup points.

### Juice and audio (P0-P1)
- **Skid marks:**
  - two Line2D trails from the rear wheels whenever lateral slip exceeds about 60 px/s or the handbrake is on;
  - pooled, fade over 10 s, cap about 400 segments;
  - darker on asphalt, ruts on dirt or sand, white scratches on ice.
- **Particles:** tyre smoke while drifting, **surface dust** in the surface colour, **sparks** scraping walls, boost **exhaust flames**, landing dust after jumps, confetti on the finish line. Reuse particle_batch / glow_batch.
- **Camera:** speed zoom and look-ahead, small shake on a hard wall hit or bump (0.1-0.2 s, respects the settings toggle). **Speed lines** at screen edges while boosting.
- **Car feel:** body leans about 3-4° into turns; front wheels visibly steer; squash and stretch on landing; brief hit-flash on bumps.
- **Sound:**
  - engine loop with pitch 0.8 to 1.8 by speed (and a rev drop when braking);
  - tyre squeal with volume tied to slip;
  - surface roll loops (gravel, snow crunch);
  - bump thunk; wall scrape;
  - boost whoosh; drift-tier "ding" on each spark colour change;
  - countdown beeps (3 low, GO high), lap chime, final-lap stinger, finish horn and crowd;
  - can be generated like the existing `tools/gen_audio.py`.
- Keep the track **readable**: effects must not hide corners (https://www.itechguides.com/how-to-make-a-racing-game-feel-fast-and-responsive/).
