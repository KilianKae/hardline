# Balance notes

How the numbers in `scripts/game/weapons.gd`, the mode constants, the bot tables and the item
placement were tuned, and what bot matches measured before and after. Every host prints a
`[baljson]` line at the end of each match (`scripts/game/balance_stats.gd`); the tables below add
up those lines with `tools/balance_report.py`.

```sh
# 8 normal bots (the host's own player is a bot too), two matches in ~11 minutes
$GODOT --headless --path . -- --host --bot --port=24920 --bots=7 --bot-skill=1 --mode=ffa --map=arena --quit-after=680 > test-output/bal_x_arena.log
# one player of another skill among the bots
$GODOT --headless --path . -- --host --bot --port=24921 --bots=7 --bot-skill=2 --self-skill=1 --mode=ffa --map=arena --quit-after=680 > test-output/bal_x_self.log
python3 tools/balance_report.py test-output/bal_x_*.log --by=mode,map
```

All numbers are bot-only matches (8 players unless noted, normal skill unless noted), 10 matches
in parallel on one machine. They are a worst case for pace: eight bots never hesitate, so lives
are shorter than with people in the match. "Life" is the time from a spawn to the next death;
"first gun" the time from a spawn to holding anything but the pistol; "TTK" the time from the
killer's first hit to the kill (it includes misses and starts late when someone else opened the
fight); "crossfire" the deaths where two or more players hit the victim in the last 3.5 s.

## Targets

- Deathmatch, 8 players: ends by the frag limit in about 4-5 minutes (or by time with a close
  race); no weapon above ~35 % of kills on any map; every weapon has a role and gets kills.
- Gun Game 2.5-4 minutes, won by a kill with the last gun. King of the Hill 4-5 minutes, usually
  won by points. Team Deathmatch close (final margin under 25 % of the limit).
- Spawn kills (death within 2 s of spawning) rare; mercy and bounties keep scores spread.
- Easy bots beatable by a newcomer, normal fair, hard strong without aimbot accuracy.
- The rocket launcher a short power spike, not a two-minute rampage.

## Before (main at c3c6d25)

| | Deathmatch | Gun Game | King of the Hill | Team Deathmatch |
|---|---|---|---|---|
| matches | 27 | 9 | 2 | 4 |
| length | 2:26, all by score (limit 15) | 0:55 (7 tiers) | 5:00, all by time | 2:12, all by score (30) |
| kills/min/player | 3.76 | 4.52 | 4.91 | 3.08 |
| life | 12.1 s | 10.0 s | 9.0 s | 15.6 s |
| first gun | 3.8 s | – | 2.2 s | 2.8 s |
| unarmed deaths | 26 % | – | 21 % | 4 % |
| spawn deaths | 0.7 % | 1.4 % | 0.5 % | 0.5 % |
| other | margin 2.3, 4.5 lead changes | | winner 38 of 100 points, hill empty 34 % | margins 1-4 (9 % of limit) |

Deathmatch kills by weapon (27 matches): pistol **47 %** (held 62 % of the time; 65 % on Foundry),
SMG 18, shotgun 15 (28-35 % on Reactor), burst 7, sniper 6, barrel 3, launcher 2, rocket 1,
grenade 0. Rocket: 0.4 kills per pickup. Grenades: 0 kills, pickups 73-97 % idle.

What that meant: guns were too far from spawns (Foundry had the open centre and four shotguns),
bots left the pistol only when a gun was on their way, and the burst rifle killed in two bursts
(0.59 s). Matches were short because the limit was low for eight players, and Gun Game's seven
tiers were over in under a minute. King of the Hill could not reach 100 points in five minutes.

## Changes

**Weapons** (ideal TTK: 100 health, no armor, every round hits)

| Weapon | Before | After | Why |
|---|---|---|---|
| Pistol | 20 dmg, 0.30 s, 3°, 1200 px (1.20 s) | 20 dmg, 0.32 s, 4°, 1000 px (1.28 s) | the fallback, weaker at range |
| SMG | 11 dmg, no falloff (0.75 s) | 9 dmg, 1000 px, falls to 60 % from 300 to 600 px (0.83 s) | close-range shredder, not a mid-range laser |
| Shotgun | 0.85 s, falloff 200-450 px | 0.9 s, falloff 150-400 px | one shot point-blank, two at mid range (research) |
| Burst rifle | 3 × 17 (2 bursts, 0.59 s) | 3 × 16 (3 bursts, 1.04 s) | was the fastest killer at any range |
| Rocket launcher | 100 → 40 at r 150, 700 px/s, bursts within 14 px of a player | 120 → 50 at r 160, 950 px/s, bursts within 60 px (`contact`) | near misses count; a real power spike |
| Hand grenade | 1.8 s fuse | 1.5 s fuse | everyone walked out of it |
| Sniper, launcher | unchanged | | |

**Modes.** Deathmatch 25 frags (15 with 4 players or fewer). Team Deathmatch 50. King of the Hill
30 points and 2 s respawns. Gun Game: three laps of SMG → burst → shotgun → sniper → launcher →
pistol, then the rocket launcher (19 tiers; `ModeGun.LAP`, `LAPS`, `FINAL`); a kill with the
rocket wins as before. The custom game's score pickers offer the new defaults.

**Bots.** Sight about a screen (680/780/880 px across, 62 % of that up and down) instead of
800-1100 px all round; hearing 900 px instead of 1200; they only walk toward gunfire when healthy
(70/60/45 health) and wait 3-6 s between investigations. Nobody sidesteps a rocket before their
reaction time has passed since it was fired. Rockets one aimed shot at a time (2.0/1.4/1.0 s
apart). With only the pistol they fetch a gun within 380 px (normal) or 480 px (hard) even in a
fight, and they finish a reload of a better gun instead of falling back to the pistol. King of the
Hill: they set off for the next zone 4 s (normal) or 7 s (hard) before it goes live, don't leave
the hill for a gun, and take health only within 600 px while fighting there. More grenades
(normal 0.45, hard 0.7 tries a second while a throw makes sense) and more interest in grenade
pickups.

**Foundry (`arena`).** The two diagonal grenade pickups became grenade launchers, and the north
and south halls got a burst rifle each between their spawns (`tools/gen_map.py`).

## After (final numbers, merged with main at 803d673)

| | Deathmatch | Gun Game | King of the Hill | Team Deathmatch |
|---|---|---|---|---|
| matches | 8 | 6 | 4 | 4 |
| length | 4:47: 4 by score (25); 4 at 5:00 (Chasm, and Blackout with 6 players) with the top two 0-2 frags apart | 2:51, all by a rocket kill (19 tiers) | 4:33: 2 by score (30), 2 at 5:00 at 26-24 and 28-28 | 3:56, all by score (50) |
| kills/min/player | 3.56 | 4.43 | 5.32 | 2.84 |
| life | 13.4 s | 11.2 s | 9.0 s | 17.2 s |
| first gun | 2.5 s | – | 2.8 s | 2.8 s |
| unarmed deaths | 9 % | – | 17 % | 2 % |
| spawn deaths | 0.8 % | 0.7 % | 0.8 % | 0 % |
| other | margin 2.0, 5.1 lead changes, 11 bounties and 12 mercy spawns a match | leader reaches tier 10 at ~1:20 | hill held 56 %, contested 12 %, empty 32 % (empty was 43 % before the hill fixes) | finals 48-51, 50-46, 49-50, 44-50 (margin 7 % of the limit) |

Deathmatch kills by weapon, 19 normal matches on Foundry, Reactor, Chasm and Blackout:

| Pistol | SMG | Shotgun | Burst | Sniper | Launcher | Rocket | Barrel | Grenade |
|---|---|---|---|---|---|---|---|---|
| 23 % (was 47) | 21 % (18) | 20 % (15) | 20 % (7) | 7 % (6) | 4 % (2) | 3 % (1) | 1 % (3) | 1 % (0) |

The highest share on any one map is 30 % (burst rifle on Blackout); Foundry's pistol share fell
from 65 % to 27 %, Reactor's shotgun from 28-35 % to 27 %. The rocket launcher makes 1.0 kills per
pickup (was 0.4) and is held about 7 s: four rockets, one or two frags, then it is gone.

**Skills.** All-easy matches: lives of 17-18 s, 2.7 kills a minute each. One normal bot among
seven easy ones won with 20 kills against the others' 7.6; one easy bot among normal ones scored
0 (both measured with the earlier, longer sight and hearing). One normal bot among seven hard ones came last (13 kills against 20.3) but was never shut out.
Accuracy is about 30 % at every skill (targets strafe); the skills differ in reaction, aim settle,
leading and dodging. Bots rarely get stuck: at most one gave up on a path in a match (0.1 per match on Foundry and
Chasm, none elsewhere).

**Pace.** Lives are shorter than the 15-30 s aimed for in eight-bot Deathmatch (13.4 s); with
easy bots or in Team Deathmatch they are 17-18 s. Most of the time between deaths is spent
finding a fight (first damage 5 s after a spawn) and half the deaths involve a third player, so
the levers were the bots' senses (screen-sized sight, quieter hearing, no gunfire-hunting when
hurt) rather than slower guns: cutting damage by 15 % (iteration 2) lengthened lives by under
half a second and made fights spongy, so the guns went back to the research's times to kill.

## Open questions

- Lives in eight-bot Deathmatch stay around 13 s. Humans hesitate more than bots, so real
  matches should run longer; worth measuring with people before slowing the guns again.
- Gun Game's 19 stars make a long row in the HUD panel (fits at 1280x720, about 520 px at
  1600x900). UX may want smaller stars or two rows past 12 tiers.
- King of the Hill ends at 5:00 about half the time, always with a close race; 25 points would end
  more matches by score but under four minutes.
- Grenades still make about 1 % of kills: bots walk out of a 1.5 s fuse easily, so a grenade is a
  way to flush someone out of cover. People may get caught more often.
