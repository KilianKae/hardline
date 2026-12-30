# Frontline campaign: design and contract

One campaign for one to four heroes. It replaces the solo/co-op split: solo is simply a warband
of one, with boss powers, last stands, Warcry, relics, oaths and difficulties. The old six duels
(`FrontRun` played directly, `FrontConfig.conquest`) stay as **Classic Duels**.

## Shape
- 3 acts (`FrontCampaign.ACTS`), each a branching map from `FrontCampaign.act_map(seed, act)`: 7 layers,
  the last one the Warlord. The Hollow King always ends act 3. Beating him wins the war.
- The whole act's map is visible, so players plan. `EVENT` stops only show "Unknown".
- A run is about 9 to 12 battles. It is saved between battles and can be left at any time; a battle left half-way is dealt the same again (`deal_seed`).
- Lives (shared), grades (Story, Normal, Heroic), relics (shared), oath per battle: as before.
- Gold is per hero. A lost battle costs a life, teaches every hero an upgrade (`learn`), and the same stop waits again.

## Rules (FrontWar, host side, pure state)
State added: `seed:int`, `act:int`, `here:int` (stop id the warband stands on, -1 before the first),
`trail:Array[int]` (stops taken this act, in order), `cleared:bool` (the stop at `here` is done),
`tale:int` (event being decided, or -1), `last_act:bool` helper not stored. Heroes get `gold:int` and `stall` (below).
`at` stays: battles won so far (latecomers' catch-up). `path` and `Road`, `roads` as road types go away;
`roads:Array[int]` now holds the stop ids to vote on.

```
func stop() -> Dictionary                      # map entry at `here`, {} if -1
func open_roads() -> void                      # fills `roads` from here/act (layer 0 when here == -1)
func travel(id, who, rng) -> void              # goes there; prepares it: rewards for FORGE, `shrine` for SHRINE,
                                               # `stall` per hero for MERCHANT, `tale` for EVENT. Battles stay uncleared.
func finish_stop() -> void                     # cleared = true, open_roads()
func next_act() -> void                        # after a BOSS win that did not win the war: act += 1, here = -1, trail = [], +1 life (max)
func rival() -> Dictionary                     # FrontCampaign.foe_info of the current battle stop
func foe(n: int) -> Dictionary                 # what FrontWarband.muster takes, scaled by act, kind, n, grade, warpath
func report(victory, rng)                      # life or gold+progress. ELITE win also fills `shrine` with 2 relics.
                                               # BOSS win: `shrine` with 3, and next_act() once those are taken
func choose_event(option, who, rng) -> void
func can_choose(option, who) -> bool           # affordable for all
func rest(who_choice: Dictionary, rng)         # CAMP: hero index -> Camp. A life returns if at least half choose REST
func buy(hero, item, rng) -> bool              # MERCHANT: index into stall.items
func drop_card(hero, deck_index) -> bool       # uses up one `drops` (camp, merchant, event). Never below 12 cards
enum Camp { REST, TRAIN, PART }                # TRAIN: an upgrade reward (3 to choose from). PART: +1 drops
```
`heroes[i]` = `{name, bot, run, deeds, gold, drops, stall}`; `stall.items` =
`[{kind: "card"|"drop"|"relic"|"life", id, price, sold}]`. Relic and life serve everyone; first come, first served:
bought by one hero, it is sold in every stall.
`FrontRun.skip()` leaves a reward (the war pays `SKIP_GOLD` for it). Classic Duels may skip too, for nothing.
Old saves (no `seed`) are carried over: same heroes, relics, lives; act = at / 2.
FIGHT stops have no power (`power = -1`, `last = -1`): the rules must cope, rage included.

### As landed (front_war.gd; its doc comments are the reference)
- `todo(who) -> FrontWar.Step {SPOILS, SHRINE, REST, MARKET, EVENT, BATTLE, ROAD, OVER}` says what the war waits for, from saved state
  alone. `who` = indices of the heroes at the table. The server's `_onward` and a resumed war can both simply follow it.
- FORGE and SHRINE are `cleared` at once by `travel()`; what is left are the pending rewards / `shrine`. `rest()` and `choose_event()`
  finish their stop. Only a MERCHANT needs the caller's `finish_stop()`. `take_relic()` after a boss calls `next_act()`.
- `take(hero, i)`, `skip(hero) -> bool` (pays `SKIP_GOLD`), `can_buy(hero, item)`, `options()` (of the event), `foe_at(stop_id, n)`
  (`foe` for any stop of this act, for the map). `foe()`, `rival()`, `stop()` are `{}` when there is nobody / no stop.
- `choose_event()` returns a String: what chance decided ("You gain the War Drum."), or "". Worth telling everybody.
- `drops` stay until used, over any number of stops: `drop_card` works any time between battles.
- After a won battle the caller still calls `make_rewards(who, rng)` unless `war.over`. PAY and relics are done by `report()`, and
  `OATH_PAY` and `OATH_GOLD` by `record()`, so keep the order record, report, make_rewards.
- Prices: card 40, Ace or special 50, upgrade 45, removal 30, relic 75, life 60 (tuning may move them: read `price`). Start 40 gold;
  battles pay `PAY` = 40 / 10 / 40: a lieutenant leaves a relic and little gold, so gentle roads can buy what hard ones win.
  A stall's `id` is -1 for "drop" and "life"; for a card use `run.badge(id)`: it says how many copies. A life is only for sale while one is missing.
- `foe(n, who = [])`: `need` depends on the heroes' factions (`REACH`), so Leaves and Stars can break powers too.
- Foes grow through hand (`ACT_HAND`, `HAND`, `KIND_HAND`, `SIZE_HAND`) and veterans (`ACT_VETERANS`: that share of their deck is upgraded, "+" cards);
  `edge` stays at 2 or less on Normal without a warpath. No skirmish holds more cards than the Hollow King.
- Alone, a Warcry also fills by boosting or shielding another unit of your own, and a broken power gives 1 instead of 2.
  Warcries: Tides alone draws 2; Leaves +4 to 3 + n units; Stars Shield and +3. `cry_text` says it all.
- A hero alone is never offered Twin Rings or Carrier Pigeon.
- For bots and timeouts, static in FrontWarBot: `pick_road(war, policy)`, `pick_relic(war)`, `pick_camp(war, hero)`, `pick_buy(war, hero)` (-1: done),
  `pick_drop(war, hero)` (-1: none), `pick_event(war, who)`; `FrontWar.best_reward(run)` as before.
- Relics are 17 now (append only). `FrontWar.CAMPS` has name, icon and text of the three camp choices.
- `power` is -1 in FR_STATE's `war` for a foe without powers, and `rage` is then always false.
- `Road` / `ROADS` are gone. Icons of stops: `FrontCampaign.STOPS[kind].icon`, the same as FrontMap's.

## Server (FrontWarServer)
Phase adds, after SHRINE: `REST, MARKET, EVENT` (append only). Flow:
CAMP (gather; also the entry when a war is resumed) -> ROAD -> [battle | SPOILS | SHRINE | REST | MARKET | EVENT] -> ROAD ...
Battle won -> RESULTS -> SPOILS -> SHRINE (elite, boss) -> ROAD (or next act's ROAD). Lost -> RESULTS -> SPOILS (an upgrade) -> same battle again.
Always show the map, even with a single road ahead: one road is one click.
Ask adds, append only: `SKIP` (reward), `REST` (a = Camp), `BUY` (a = item), `DROP` (a = deck index), `LEAVE` (done at the market / with dropping).
Votes: ROAD index into `roads`, SHRINE index into `shrine`, EVENT index into options.
Everybody's timers, bots, timeouts, disconnects and latecomers must work in every phase.
Every number a client sends is untrusted.

### Wire: FR_WAR dictionary (as today, plus / changed)
```
seed, act, here, trail, cleared, roads (stop ids), tale (-1 or event id), at, battles
foe:   {name, title, faction, face, line, kind (Stop), plays, edge, hand, power, last, need} of the battle ahead or on; {} if none
who[]: + gold, drops, chose (bool: decided in REST / MARKET)
private: reward, badges, deck, gold, drops, stall ({items}), camp (own Camp choice or -1), skip_gold
can:   Array[bool], event options that are possible
```
Removed: `warpath`/`supplies` stay as they are; `path` is gone.

## Screens
- **War map** (ROAD, and on Tab / a button from other between-battle screens): painted parchment map, roads as inked
  dashes, stops as seals, the trail in gold, the ways ahead glowing, the Warlord large at the end, who voted what,
  a side panel with the stop under the cursor (foe: name, face, faction, tip, power). Hovering a stop lights the ways it leads to.
- **Campfire, Merchant, Event**: a scene each. **Deck**: grid of every card, for looking (any time between battles) and for removing one.
- All of it by mouse, keys and pad; 1280x720 up to 4K, no text cut off; every wait says who is being waited for.

## Balance targets
Hard bot heroes, whole campaign won: Story about 90% (these bots play better than newcomers, and no foe on
Story may look stronger than on Normal), Normal 35-50%, Heroic 12-25%, the four sizes within 12 points of each other
on Normal, the four factions (solo) within 15. Single battles on Normal: skirmishes 80-92%, lieutenants 65-80%, Warlords
75, 65, 55% by act (+-8). No road type should be always right: compare win rates of greedy (elites) and safe paths.

Measured on 2026-12-30, greedy path, one to four heroes: Normal 45 / 46 / 44 / 47% (+-3 to 6), Story 93 / 92 / 93 / 89%
and Heroic 16 / 22 / 16 / 24% (+-6 to 22).
