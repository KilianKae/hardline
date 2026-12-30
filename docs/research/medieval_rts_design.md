# Feudline (working title): a medieval Beyond All Reason

Research and design proposal, 2026-12-29. Nothing is built yet.

(src) marks a fact from a source at the end. "BAR data" means the game's own unit files, read on
this date. Everything else is a design proposal or a starting value for playtesting.

## 1. How Beyond All Reason works

### The loop

1. **Claim** metal spots. Extractors are the main metal income, and the side holding more of the
   map has the larger income (src).
2. **Power** it with energy, which can be scaled inside the base (src).
3. **Spend** through build power, the third resource: it sets how fast builders build, repair and
   reclaim, and it is local, not global (src). Costs drain gradually while something is built, so
   the goal is to neither run dry nor overflow.
4. **Fight** over the ground between the bases. Whoever holds the field afterwards reclaims it.
5. **Tech up** when it pays, and be weaker while doing it.

### The numbers that matter

| | Metal | Energy | What it gives |
|---|---|---|---|
| T1 extractor | 50 | 500 | base rate |
| T2 extractor | 640 | 9,000 | 4x the base rate |
| T1 bot lab | 500 | 950 | |
| T2 bot lab | 2,600 | 15,000 | |
| T3 gantry | 7,900 | 58,000 | |
| Titan (T3) | 13,500 | 286,000 | 69,000 HP |

BAR data, Armada faction. The official guide puts the whole first step to T2 (lab, builder, first
extractors) at about 4,000 metal and advises having +20 metal/s first (src). Community guides put
the T2 lab at 4-7 minutes (src).

**Higher tiers are not more health for the money.**

| Unit | Tier | Metal | HP per metal |
|---|---|---|---|
| Pawn | 1 | 54 | 6.9 |
| Mace | 1 | 130 | 7.7 |
| Welder | 2 | 350 | 10.0 |
| Bull | 2 | 1,000 | 5.1 |
| Fatboy | 2 | 1,400 | 5.6 |
| Razorback | 3 | 3,000 | 3.7 |
| Titan | 3 | 13,500 | 5.1 |

A higher tier buys *concentration* (all that strength in one place), range, splash damage and new
jobs. That is why T1 stays useful all game, and it is the main thing to copy.

### Reclaim

- A wreck is worth about 55-80% of the unit's metal (BAR data). Shot to rubble, it drops to roughly
  a quarter. It returns metal, never energy.
- Resurrecting a wreck costs 50% of its energy and no metal (src).
- A dead commander is worth 1,250 metal (src).
- The official guide warns that a badly planned attack can help the enemy more than it hurts (src).

Supreme Commander players quote 70-80% wreck value; Supreme Commander 2 cut it to about 20% (src,
player reports).

### What medieval games add

- *Age of Empires*: the blacksmith sells global attack and armour upgrades, gated by age (src).
- *Manor Lords*: soil fertility decides where fields are worth placing (src).
- *Northgard*: expansion costs food, and winter cuts food income (src).

## 2. The translation

| Beyond All Reason | Feudline |
|---|---|
| Metal | **Iron**, from mines on ore veins |
| Energy | **Food**, from farms on soil |
| Build power | **Labour**, from masons and the lord |
| Commander | **The Lord**: strongest builder early, good fighter; if he falls, you are out |
| Energy converter | **Market**: sells food for iron at a poor rate |
| Wreck / reclaim | **Spoils**: arms and armour left on the field |
| Resurrection bot | **Physician**: gets the wounded back up for 50% of their food, no iron |
| Radar | **Beacon tower**: shows movement, not what is moving |
| T1 / T2 / T3 factory | **Muster Yard / Castle / Great Yard** |

### Iron and food must feel different

If both were just points on a map, there would be one resource with two names.

- **Iron is points.** A mine works at full rate at once. Easy to raid, quick to rebuild.
- **Food is area and time.** A farm starts small and grows. Losing a mature one hurts for minutes.
- **Iron is paid once. Food is paid for ever**, because armies eat.

### Farms

Your idea works well, and does something BAR does not: it makes *time* a thing you can raid.

- Land is **rich**, **poor** or **barren**, and visible from the start.
- A farmhouse costs 100 iron and no food, so a starving player can always recover.
- It ploughs one field at once, then another every 20 s, taking the best free land nearby, up to 8.
- Rich fields give 1.6 food/s, poor ones 0.6.
- It looks its level: croft (1-3 fields), farmstead (4-7), village (8).
- Two farms share the land between them, so spacing is a real choice.
- **Raiding:** cavalry burns fields one by one. Burnt fields are ploughed again at the normal
  pace. The farmhouse is tougher, so a raid costs you growth, not the whole farm.
- **Castle upgrade, the Manor** (250 iron, 600 food): 12 fields, each giving 1.75x.

BAR's energy is the *safe* resource. Farms remove that safety, so a player who loses the map could
lose everything. Two things guard against it: every start has enough rich land for two farms, and
poor soil near home always works.

### Upkeep: the brake on snowballing

- An army eats **1 food/s for every 100 iron of soldiers**.
- With no food left, nobody starves. Production stops and soldiers hit 25% weaker.
- Big armies must be used or fed, so sitting on a winning lead costs something.

### Spoils: the push back

- Fallen soldiers leave **60%** of their iron on the spot where they fell. The food is gone.
- Any mason, the Lord or a cheap **scavenger cart** collects it; labour sets the speed.
- Siege shots and fire ruin spoils down to 25%: deny them if you cannot hold the ground.

Example: two armies of 2,000 iron meet at your wall. The attacker loses everything, you lose half.
The field holds 1,800 iron. You go from 1,000 to 2,800 iron of army, 40% more than you began with.
Your counter-push is real, but it now eats 28 food/s, and if it fails at *their* wall, the iron
goes back to them.

### The blacksmith

BAR has no direct equivalent: its units gain strength from combat experience. Global upgrades are
risky, because they help the leader most and can blur the tiers. So:

- Three lines: **Blades** (melee), **Fletching** (ranged), **Mail** (health), three levels each,
  +8% per level.
- Level I at the village, II with a Castle, III with a Great Yard. One upgrade at a time.
- Costs in iron/food: 150/500, 500/1,500, 1,200/4,000.
- **Every level makes soldiers cost 5% more iron.** Better armour leaves richer spoils, so an
  upgraded army that loses feeds the enemy more.

Two maxed lines give about 1.54x the fighting strength for 1.30x the iron: an advantage of about
18%, worth having but never a replacement for the next tier.

## 3. The tiers

One rule each, so a new player can tell them apart at a glance:

- **Tier 1, the Levy: many and cheap.** Food-heavy, so they leave little behind.
- **Tier 2, the Castle: specialists.** Each does one job no levy can.
- **Tier 3, Great Works: one of a kind.** Everyone sees it coming, and it changes the battle.

**A unit is a company, not one man.** A company is 6-12 soldiers under one banner, ordered as one.
Men fall one at a time as it loses health and drop their spoils there. You get big medieval
battles with few orders, and the computer simulates far fewer units.

> **Changed in the game (December 2026):** companies were tried and dropped. In Feudline every
> soldier is a unit of his own, with facing, bracing and one skill for each kind; the prices are in
> `scripts/feud/feud_data.gd`.

### Tier 1: Muster Yard (250 iron, 300 food)

| Company | Iron | Food | Job |
|---|---|---|---|
| Spearmen | 50 | 260 | Hold the line; stop cavalry |
| Archers | 60 | 240 | Range; weak up close |
| Riders | 80 | 300 | Scout, burn farms, chase archers |
| Axemen | 90 | 280 | Beat spearmen; break gates and palisades |
| Masons | 60 | 250 | Build, repair, collect spoils |

Spears beat horses, horses beat archers, archers beat axes, axes beat spears.

### Tier 2: Castle (1,200 iron, 4,000 food)

| Company | Iron | Food | Job |
|---|---|---|---|
| Men-at-arms | 220 | 900 | Heavy line; shrug off arrows |
| Crossbowmen | 240 | 900 | Pierce armour; slow |
| Knights | 400 | 1,500 | The charge; wasted in woods and on spears |
| Trebuchet | 500 | 1,200 | Outranges towers; helpless up close |
| Physicians | 150 | 900 | Raise the fallen, heal |
| Master masons | 200 | 900 | Deep mines, manors, stone walls |

**Deep mine** (400 iron, 1,600 food): 4x a mine's iron, the same jump as BAR.

### Tier 3: options

**A. Great Works (recommended).** Real medieval marvels, pushed a little past belief. The
inspirations are historical: the Warwolf trebuchet at Stirling, the giant Ottoman bombards, siege
towers, war elephants. It keeps your medieval style and fills the same roles as experimentals.

**B. Legends.** A dragon, a giant, a stone golem. Instantly exciting, but it becomes fantasy, and
Frontline already covers fantasy in this collection.

**C. Royal companies.** Elite versions of normal soldiers. Easiest to build, but it reads as "tier
2 with more health", which is the blur you want to avoid.

Under A, a **Great Yard** (2,000 iron, 7,000 food) unlocks four works. Masons raise them in the
open, scaffolding and all, near the front if you dare.

| Great Work | Iron | Role | How to beat it |
|---|---|---|---|
| **The Walking Keep** | 4,000 | Rolling fortress: archers on top, companies inside, unloads over walls | Slow and flammable; kill the oxen |
| **The Warwolf** | 3,500 | Hits a castle from across the map | Must be set up; cavalry reaches it |
| **The Great Bombard** | 3,000 | One shot, one hole in any wall | Very long reload; loud, always revealed |
| **War Elephants** | 2,500 | Tramples whole companies | Fire and spears: at low health they stampede, through anyone |

Food is 4x the iron. Three rules make them fair:

1. **Everyone hears it.** Starting one rings a bell and marks the site on every map. Everyone gets
   minutes to answer.
2. **They need an army.** Each is weak to something cheap, so alone it dies to Tier 1.
3. **They can be captured.** Kill the crew and the engine stands empty. Whoever brings a company
   first takes it, damaged. Otherwise it breaks into about 2,000 iron of spoils. This is the
   medieval version of fighting over a dead Titan. (Elephants cannot be captured.)

## 4. Does the economy hold up?

I ran a simple second-by-second model of one undisturbed player: 6 mines (5 made deep), 5 farms, costs as
above, units simplified to one average per tier. The rush skips the blacksmith and puts 10% of its
labour into soldiers instead of 40%.

| | Standard | Economy rush | Poor soil |
|---|---|---|---|
| Castle finished | 8:26 | 5:43 | 8:27 |
| Army at 9:00 (iron) | 1,500 | 520 | 780 |
| Great Yard finished | 16:36 | 11:24 | 17:46 |
| First Great Work | 21:22 | 14:35 | 22:32 |

What it showed:

- **Greed is punishable.** The rush reaches the Castle almost three minutes sooner with a third of
  the army, so attacking it at 6-9 minutes should work.
- **Soil matters.** Poor land halves the early army without delaying the Castle.
- **My first food numbers were wrong.** Farms at 2.0 food/s left food overflowing all game. At 1.6
  it is a constraint.
- **Still open:** after about 15 minutes, five deep mines produce more iron than the food can use.
  Late farms, the Market running in reverse or dearer deep mines could fix that.

The model has no enemy, raids, spoils or map. It checks timings, not whether a fight is fair.

## 5. A match

Target: **25 minutes**, 2-4 players or teams, bots in empty seats. BAR's large team games run
longer, which is too long for a party.

| Minutes | What happens |
|---|---|
| 0-3 | Two mines, a farm, the Muster Yard; riders scout |
| 3-8 | Fights over the middle veins; the first spoils; the first burnt fields |
| 6-9 | The Castle gamble |
| 9-15 | Knights and trebuchets; walls matter; manors and deep mines |
| 15-25 | The bell rings: stop the Great Work or bring your own |

**Winning:** kill the enemy Lord. He can shelter in his Keep, where only siege can reach him, so
nobody loses to one lucky raid and every match ends in a siege.

**The map** carries the design: safe veins and soil at home, the *best* soil in the open middle,
woods that hide companies and stop charges, hills that add range, fords and bridges as the places
where spoils pile up.

## 6. Fitting it into this project

- It follows the collection's pattern: its own `scripts/feud/` folder, an entry in `Games.LIST`,
  and message ids 400-419 (the next free block).
- **Host decides everything**, as in the other games. Clients send orders; the host sends unit
  positions. Companies are what makes this affordable: 4 players with 60 companies is 240 things
  to simulate, while the screen shows about 2,000 soldiers.
- **New work, not reusable from the other games:** group pathfinding, selection and orders,
  building placement, camera and minimap, and a bot that can run an economy.
- **Biggest risks:** pathfinding many companies in GDScript, and the bot. Both should be tested
  before any art is made.
- **Controls:** mouse and keyboard first. A pad version of a strategy game is its own project.

### Build order

1. **Playable core:** one map, one human against one simple bot. Mines, growing farms, labour,
   spearmen, archers, riders, spoils. Question: *is winning a fight and pushing back with the
   spoils fun?* If not, nothing later saves it.
2. **Tier 2:** Castle, walls, knights, trebuchet, blacksmith, physician.
3. **Multiplayer:** 2-4 players, fog of war, teams.
4. **Tier 3:** the Walking Keep first, then the others.
5. **Balance:** bot-against-bot matches in bulk, as `tools/frontline_balance.py` does for cards.

## Sources

- BAR, [In Depth Look at Economy](https://www.beyondallreason.info/guide/in-depth-look-at-economy)
- BAR, [Reclaim, Resurrect, Repair](https://www.beyondallreason.info/guide/reclaim-resurrect-repair)
- BAR, [How to start and manage your economy](https://www.beyondallreason.info/guide/how-to-start-manage-your-economy)
- BAR data: [unit files and modrules](https://github.com/beyond-all-reason/Beyond-All-Reason) (`units/`, `gamedata/modrules.lua`)
- T2 timings, community guide: [Standard Economic Playbook](https://bar-for-new-players.pages.dev/standard-playbook.html)
- Supreme Commander wreck values, players: [about 70%](https://steamcommunity.com/app/9420/discussions/0/2132869574260766634/),
  [about 80%, and SupCom 2 at 20%](https://steamcommunity.com/app/40100/discussions/0/3106892150608413948)
- Blacksmiths: [AoE2](https://liquipedia.net/ageofempires/Blacksmith),
  [AoE4](https://ageofempires.fandom.com/wiki/Blacksmith_(Age_of_Empires_IV))
- [Manor Lords farming](https://www.gamespot.com/articles/manor-lords-farming-harvest-crops/1100-6523012/)
- Northgard: [food](https://northgard.fandom.com/wiki/Food), [review](https://www.pcgamer.com/uk/northgard-review/)

For Age of Empires, Manor Lords, Northgard, Supreme Commander and the T2 timings I read search
summaries of these pages, not the full pages. The historical inspirations in Tier 3 are from
general knowledge.
