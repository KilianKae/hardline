# Hardline 2.0 — design plan

Built from three research briefs in docs/research/ (game feel, casual arena design, map design).
Goal: the most fun casual arcade top-down shooter we can make: instantly playable (PLAY → bot match
in seconds), short punchy matches, readable chaos, dodgeable danger, every player gets moments.

## Pillars
1. **Instant fun** — one PLAY button, bots fill every lobby, humans replace bots, drop-in/drop-out,
   contextual hints instead of tutorials, gamepad or mouse.
2. **Feel** — every shot kicks, every hit flashes, every kill bursts (docs/research/game_feel.md).
3. **Dodge and outplay** — visible fast projectiles, a dash with i-frames, telegraphed power weapons.
4. **Everyone has moments** — short matches (5 min / 15 frags), modes where non-killers score
   (King of the Hill), anti-snowball (bounties, Gun Game, mercy respawn), awards for every player.
5. **Readable** — 8 players stay legible: outlines, feet rings, bright gameplay layer, dim cosmetics.

## Feature plan (waves of parallel work, merged by the lead)
Wave 1
- Host-side bots (3 skills, A* navigation, fog-fair perception, backfill) — scripts/game/bot_brain.gd, Net/Player/Arena/MatchServer hooks.
- Game feel: trauma camera, kicks, casings, hit flash, kill bursts, callouts, grenade telegraph, low-HP state, match-end slow-mo.
- Menus & onboarding: PLAY / Custom game / Join (LAN discovery + Steam) / Profile (colour, hat) / Settings; gamepad twin-stick with aim assist; contextual hints.
- Maps: 5 maps with themes and new tiles (low cover, pits, teleporters, jump pads, power pads, hill zones).
- Sprites and audio: weapons, projectiles, power-ups, hats, themes, awards; new sfx and music tracks.
Wave 2
- Arsenal: fast visible projectiles for all guns (shooter-side hit detection, host validates against the
  projectile path and position history), 7 weapons, dash i-frames, spawn shield, power weapon pads (rocket
  launcher, 60 s timer, 10 s warning), power-ups (Double Damage 15 s, Haste +40% 12 s, Overshield +75 decaying).
- Modes & meta: FFA, Team Deathmatch, Gun Game, King of the Hill (moving zone); streaks, bounty (visible
  through fog, +1 shutdown), revenge, mercy respawn, leader crown; soft fog rules (shooters revealed 1 s,
  enemies within 150 px visible, bounty/power-up holders visible); spawn selection out of enemy sight;
  results podium + awards for every player + map vote + automatic next match; final-minute music/callout;
  team colours, hats and colour preference sent to everyone.
Wave 3
- Integration playtests with bots on every map/mode, balance pass, bug fixes, performance, README.

## Shared contracts
### Weapons (ids are fixed; behaviour lands in wave 2)
| id | const | name | role | pickup letter |
|---|---|---|---|---|
| 0 | PISTOL | Pistol | spawn weapon, endless reserve | — |
| 1 | SMG | SMG | close spray | m |
| 2 | SHOTGUN | Shotgun | one-shot point blank | s |
| 3 | RIFLE | Sniper | 0.35 s laser charge, ~95 dmg | r |
| 4 | BURST | Burst rifle | 3-round burst, mid range | b |
| 5 | LAUNCHER | Grenade launcher | bouncing grenades, burst on players | n |
| 6 | ROCKET | Rocket launcher | power weapon, slow rocket, big splash | P (power pad) |
Sprites: `gun_<name>` (held, with hands, pointing +x) and `item_<name>` (pickup, no hands) for
pistol, smg, shotgun, rifle, burst, launcher, rocket. Projectiles: `bullet`, `rocket`, `launcher_grenade`.

### Map files (maps/<id>.txt)
Optional metadata lines first: `; name: Reactor`, `; players: 4-8`, `; modes: ffa,tdm,gun,koth`,
`; theme: lab`, `; ambient: #7b84a0`, `; lamp: #ffd89c`. Then the grid:
```
#  wall               .  floor             @  spawn (any team)    1/2  red/blue team spawn (also FFA)
C  crate              B  barrel            L  lamp
m  smg  s shotgun  r sniper  b burst  n grenade launcher   h health  a armor  g grenades
P  power weapon pad   U  power-up pad
_  low cover (blocks walking, not shots or sight)    ~  pit (blocks walking, not shots or sight)
T  teleporter (paired in reading order: 1st<->2nd, 3rd<->4th)
J  jump pad (launches to the nearest j)    j  jump landing
Z  hill zone tile (each 4-connected group of Z is one zone)
```
Themes (sprites `floor_<theme>`, `wall_<theme>`): foundry (default: `floor`, `wall`), lab, motel, yard, void.

### Hats
`hat_1` … `hat_12`, drawn top-down facing +x, centred on the head, ~40 px.

### Physics layers
1 walls (block move, shots, sight) · 2 props (block move and shots, not sight) · 4 players ·
8 low cover and pits (block move only).

### Protocol
Every message change bumps `Proto.PROTOCOL`. Wave 2 id ranges: arsenal 40–49, modes 50–59.

### Ports for parallel test runs
bots 24700–09 · maps 24710–19 · menu 24720–29 · juice 24730–39 · assets 24740–49 · arsenal 24750–59 · modes 24760–69 · lead 24800+.
