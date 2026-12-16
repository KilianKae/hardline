# Research: what makes casual arcade top-down multiplayer fun

Numbers marked (src) come from a source; others are starting values for playtesting.

## Match structure
- 5:00 or 15 frags (10 frags with 2-4 players). Brawl Stars ~3 min (src), Turf War 3 min, surviv.io 5-6 min. Short matches reset bad players (skill death spiral) (src).
- Respawn 3 s (2 s in Gun Game). 1.5 s spawn shield, cancelled by firing. Spawn far from enemies and out of their line of sight.
- Between matches: results 12 s -> map vote 10 s -> next match starts automatically; under 30 s total (surviv.io cut waits) (src).
- Final minute: announcer call, music change, power weapon drop. Tie: 30 s sudden death.
- Drop-in: joiners spawn immediately, replacing a bot. No joins in the last 45 s (spectate, queue). Leaver -> bot takes the slot (Halo Infinite backfill).

## Modes (build first)
1. FFA (retuned as above).
2. Gun Game: ~10 tiers, each kill moves you up, melee kill demotes the victim (src). Anti-snowball by design. End on a flashy usable weapon (e.g. one rocket), not fists (Cold War complaint) (src).
3. King of the Hill with a moving zone: zone moves every 45 s, holding alone 1 pt/s, contested = 0, first to 100. Lets non-killers contribute (Splatoon) (src).
Later: Team Deathmatch, then Bounty/Headhunter. Skip CTF.

## Weapons
- Pickups not loadouts: spawn with pistol + 1 grenade; guns on pads (15 s respawn). Characters cosmetic only (TowerFall) (src).
- TTK (100 HP, +50 armor): SMG 0.5-0.7 s close; pistol ~1.0 s (4 hits); shotgun one-shot only point-blank, two at mid; sniper 0.35 s visible laser charge then ~95 dmg. Time-to-death >= 0.4 s so dash is an answer.
- Dodgeable bullets for twin-stick + dash (src). Pistol/SMG/sniper as very fast projectiles (>= 2000 px/s) with bright tracers; power weapons slow: rocket ~700 px/s, 100 splash centre / 40 edge, 4 rockets per pickup. Visible projectiles give near-misses (TowerFall trails) (src).
- Power weapons: 1-2 pads per map, first spawn at 1:00, respawn 60 s after pickup, never while one is held (Halo) (src). Announce 10 s ahead.

## Power-ups (Quake Quad 30 s, scaled down)
- Double Damage 15 s; Speed +40% 12 s; Overshield +75 decaying over 20 s.
- One on the map at a time; first at 0:45, then 60 s after pickup, 10 s warning. Holder glows and is visible through fog. Quietly better crate loot for the bottom half (Runbow) (src).

## Comebacks / anti-snowball
- Streaks earn fame, not firepower (no airstrikes).
- Bounty: 3-kill streak -> flaming marker visible through fog; killing them = +1 frag + SHUTDOWN (Brawl Stars bounty stars) (src). Leader crown.
- Mercy: after 3 deaths without a kill, respawn with 25 armor + 2 s speed (Splatoon Quick Respawn-like) (src).
- Revenge: killing your last killer -> callout (+1 bonus).

## Bots (most important for retention)
- Fill lobbies to ~6; clearly labelled; humans replace bots (src).
- Easy 450 ms / +-12 deg / never dashes; Normal 300 ms / +-6 deg / dashes away from rockets; Hard 180 ms / +-3 deg / tracks pickup timers. Same fog as players.

## Onboarding / Quick Play
- One big PLAY button -> bot match within 10 s; random name/colour; no menus first.
- Contextual prompts: move/aim/shoot at start; dash first time shot at; grenade after 30 s. Auto-reload on empty, R for manual.

## Social
- End screen: top-3 podium + an award card for every player (Sharpshooter, Barrel Bomber, Longest Life, Crate Smasher, Fearless (most deaths), Revenge...). Joke awards get talked about (XDefiant "Tried") (src). No auto replays.
- Map vote: 3 maps + Random, 10 s.
- Cosmetics: 8 colours, 10-20 hats, an emote key with a silly sound.
- Announcer: First Blood, Double Kill (3 s), Killing Spree (5), Shutdown, "1 minute left"; short, toggleable.

## Fog of war: keep it, soften it
- Firing reveals the shooter for 1.0 s. Enemies within ~150 px always visible. Bounty targets and power-up holders always visible. Directional indicators for gunfire/footsteps. Lobby option On/Off, default soft fog on; off in Gun Game and the first tutorial match.
