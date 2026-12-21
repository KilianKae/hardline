class_name Powerups
extends Node2D
## Power weapon pad (P: the rocket launcher) and power-up pads (U: Double
## Damage, Haste, Overshield) on every peer, from the host's PAD and POWER
## events (scripts/game/arsenal_server.gd owns the timers and pickups):
## the item bobbing on its pad (which lights up, MapFeature.set_active),
## each holder's power-up and overshield, the 10 s warnings, spawn and
## pickup announcements. The HUD (scripts/ui/hud_powerups.gd) and the
## player overlays (arsenal.gd) read the state here.
##
## Rules (docs/research/arcade_design.md): one power-up on the map at a
## time, first at 0:45, then 60 s after each pickup; the rocket launcher
## first at 1:00, then 60 s after pickup, never while one is still held
## (the countdown starts once nobody has rockets left).

enum Kind { DAMAGE, HASTE, SHIELD }
const COUNT := 3
## `time`: seconds it lasts (Overshield: until it has decayed away).
const DEFS := [
	{"name": "DOUBLE DAMAGE", "icon": "pu_damage", "sound": "pu_damage", "color": Color("#ff4a3a"), "time": 15.0},
	{"name": "HASTE", "icon": "pu_speed", "sound": "pu_speed", "color": Color("#3ae6ff"), "time": 12.0},
	{"name": "OVERSHIELD", "icon": "pu_shield", "sound": "pu_shield", "color": Color("#5a7dff"), "time": 20.0},
]
const DAMAGE_MULT := 2.0
const HASTE_SPEED := 1.4
const HASTE_DASH := 0.5
const SHIELD_AMOUNT := 75.0
const SHIELD_DECAY := SHIELD_AMOUNT / 20.0
const FIRST_POWERUP := 45.0
const POWERUP_RESPAWN := 60.0
const FIRST_WEAPON := 60.0
const WEAPON_RESPAWN := 60.0
const WARNING := 10.0
const SLOT_WEAPON := 0
const SLOT_POWERUP := 1
const WEAPON_COLOR := Color("#ff6a3a")

## Scales initial spawn timers with match pace (shorter frag/score or time
## limits bring power-ups and the rocket launcher online sooner).
static func pace_scale(mode_id: String, limit: int, time_limit := 300.0) -> float:
	var ref_limit := 20.0
	match mode_id:
		"tdm": ref_limit = 40.0
		"koth": ref_limit = 100.0
		"gun": ref_limit = 12.0
	var limit_ratio := clampf(float(limit) / ref_limit, 0.35, 1.0) if limit > 0 else 1.0
	var time_ratio := clampf(time_limit / 300.0, 0.35, 1.0) if time_limit > 0.0 else 1.0
	return minf(limit_ratio, time_ratio)

## What one slot's pads show (client copy of the host's state).
class PadState:
	var pad := -1
	var item := -1
	var ready := false
	## Clock time it spawns, -1 while none is due (or held).
	var spawn_at := -1.0
	var waiting := false
	var warned := false

var arena: Node  # arena.gd
var slots: Array[PadState] = [PadState.new(), PadState.new()]
## Holders: player id -> [kind, until (clock), overshield, overshield at (clock)].
var holders := {}
## Pickups seen per slot (test summary).
var taken := PackedInt32Array([0, 0])
var _items: Array[Sprite2D] = [null, null]
var _lights: Array[PointLight2D] = [null, null]
var _t := 0.0

func setup(arena_node: Node) -> Powerups:
	arena = arena_node
	name = "Powerups"
	_make_items()
	return self

## The map vote rebuilt the world (arena.change_map freed the pickup layer):
## new item sprites, nothing on the pads until the host says so.
func map_changed() -> void:
	for slot in range(2):
		if is_instance_valid(_items[slot]):
			_items[slot].queue_free()
		slots[slot] = PadState.new()
	_make_items()

func _make_items() -> void:
	for slot in range(2):
		var s := Sprite2D.new()
		s.visible = false
		s.z_index = 2
		arena.get("pickup_layer").add_child(s)
		_items[slot] = s
		var l := PointLight2D.new()
		l.texture = Fx.tex("light")
		l.texture_scale = 1.3
		l.energy = 0.9
		l.enabled = false
		s.add_child(l)
		_lights[slot] = l

static func item_name(slot: int, item: int) -> String:
	if slot == SLOT_WEAPON:
		return str(Weapons.def(Weapons.ROCKET).name)
	return str(DEFS[item].name) if item >= 0 and item < COUNT else "POWER-UP"

static func item_icon(slot: int, item: int) -> String:
	if slot == SLOT_WEAPON:
		return str(Weapons.def(Weapons.ROCKET).item)
	return str(DEFS[item].icon) if item >= 0 and item < COUNT else "pu_damage"

static func item_color(slot: int, item: int) -> Color:
	if slot == SLOT_WEAPON:
		return WEAPON_COLOR
	return DEFS[item].color if item >= 0 and item < COUNT else Color.WHITE

func _now() -> float:
	return arena.call("clock_now")

func _pad_pos(slot: int, pad: int) -> Vector2:
	var map: MapData = arena.get("map")
	var list: Array[Vector2] = map.power_pads if slot == SLOT_WEAPON else map.powerup_pads
	return list[pad] if pad >= 0 and pad < list.size() else Vector2.INF

func _features(slot: int) -> Array:
	var f: Dictionary = arena.get("map_features")
	return f.get("power_pads" if slot == SLOT_WEAPON else "powerup_pads", [])

# --- Queries ---------------------------------------------------------------------

## Power-up kind `id` holds (-1 none).
func kind_of(id: int) -> int:
	var h: Array = holders.get(id, [])
	return int(h[0]) if not h.is_empty() else -1

## Seconds left of `id`'s power-up (Overshield: its share left, in seconds).
func left_of(id: int) -> float:
	var h: Array = holders.get(id, [])
	if h.is_empty():
		return 0.0
	if int(h[0]) == Kind.SHIELD:
		return shield_of(id) / SHIELD_DECAY
	return maxf(0.0, float(h[1]) - _now())

## Overshield left on `id` (decays locally between the host's updates).
func shield_of(id: int) -> float:
	var h: Array = holders.get(id, [])
	if h.is_empty() or int(h[0]) != Kind.SHIELD:
		return 0.0
	return maxf(0.0, float(h[2]) - SHIELD_DECAY * (_now() - float(h[3])))

## Seconds until slot's item spawns: 0 on the pad, -1 unknown or held.
func eta(slot: int) -> float:
	var s := slots[slot]
	if s.ready:
		return 0.0
	if s.spawn_at < 0.0:
		return -1.0
	return maxf(0.0, s.spawn_at - _now())

## Where slot's item is (or will be), INF without a pad.
func pad_position(slot: int) -> Vector2:
	return _pad_pos(slot, slots[slot].pad)

# --- Events ------------------------------------------------------------------------

func on_pad(msg: Array) -> void:
	var slot: int = msg[1]
	if slot < 0 or slot >= slots.size():
		return
	var s := slots[slot]
	var was_ready := s.ready
	s.pad = msg[2]
	s.item = msg[3]
	s.ready = msg[4]
	var eta_s: float = msg[5]
	s.spawn_at = _now() + eta_s if eta_s >= 0.0 else -1.0
	s.waiting = eta_s < 0.0 and not s.ready
	s.warned = eta_s >= 0.0 and eta_s <= WARNING and not s.ready and eta_s < WARNING - 1.0
	var feats := _features(slot)
	for i in range(feats.size()):
		(feats[i] as MapFeature).set_active(s.ready and i == s.pad)
	_show_item(slot)
	var by: int = msg[6]
	if by != 0 and was_ready and not s.ready:
		_taken(slot, by, msg)
	elif s.ready and not was_ready and arena.call("match_running"):
		_announce_spawn(slot)

func _taken(slot: int, by: int, _msg: Array) -> void:
	taken[slot] += 1
	var p: Player = arena.get("players").get(by)
	if slot != SLOT_WEAPON:
		return  # the POWER event announces it
	if p != null and p.owned:
		p.take_weapon(Weapons.ROCKET)
	var hud: Node = arena.get("hud")
	if p == arena.get("local_player"):
		Audio.flat("pickup_weapon", -2.0)
		hud.call("callout", "ROCKET LAUNCHER", WEAPON_COLOR, true)
	elif p != null:
		Audio.at("pickup_weapon", p.global_position, -6.0)
		hud.call("notice", "%s took the ROCKET LAUNCHER" % p.player_name, WEAPON_COLOR)

func on_power(msg: Array) -> void:
	var id: int = msg[1]
	var kind: int = msg[2]
	var p: Player = arena.get("players").get(id)
	var mine: bool = p != null and p == arena.get("local_player")
	var had := kind_of(id)
	if kind < 0 or kind >= COUNT:
		holders.erase(id)
		if had >= 0 and float(msg[3]) > 0.0 and p != null:
			if mine:
				Audio.flat("powerup_expire", -3.0)
				arena.get("hud").call("notice", "%s wore off" % DEFS[had].name, UiTheme.MUTED)
			elif p.seen():
				Audio.at("powerup_expire", p.global_position, -10.0)
		return
	holders[id] = [kind, _now() + float(msg[3]), float(msg[4]), _now()]
	if had == kind:
		return  # an update (overshield took a hit)
	var d: Dictionary = DEFS[kind]
	var hud: Node = arena.get("hud")
	if mine:
		Audio.flat(str(d.sound), -1.0)
		hud.call("callout", str(d.name), d.color, true)
	elif p != null:
		Audio.at(str(d.sound), p.global_position, -4.0)
		hud.call("notice", "%s has %s" % [p.player_name, d.name], (d.color as Color).lerp(Color.WHITE, 0.3))

## A new match or a death clears holders the host will not mention again.
func on_kill(victim: int) -> void:
	holders.erase(victim)

func _announce_spawn(slot: int) -> void:
	var s := slots[slot]
	var hud: Node = arena.get("hud")
	var label := item_name(slot, s.item)
	if slot == SLOT_WEAPON:
		Audio.at("power_weapon_spawn", _pad_pos(slot, s.pad), -2.0)
		hud.call("callout", "%s SPAWNED" % label, WEAPON_COLOR, false)
	else:
		Audio.flat("powerup_spawn", -3.0)
		hud.call("callout", "%s SPAWNED" % label, item_color(slot, s.item), false)

func _warn(slot: int) -> void:
	var s := slots[slot]
	var hud: Node = arena.get("hud")
	if slot == SLOT_WEAPON:
		Audio.flat("power_weapon_spawn", -3.0)
		hud.call("callout", "ROCKET LAUNCHER IN 10", WEAPON_COLOR, false)
	else:
		Audio.flat("powerup_warning", -3.0)
		hud.call("callout", "%s IN 10" % item_name(slot, s.item), item_color(slot, s.item), false)

func _show_item(slot: int) -> void:
	var s := slots[slot]
	var item := _items[slot]
	var pos := _pad_pos(slot, s.pad)
	var on := s.ready and pos != Vector2.INF
	if on and not item.visible:
		item.texture = Fx.tex(item_icon(slot, s.item))
		item.position = pos
		item.scale = Vector2.ZERO
		item.create_tween().tween_property(item, "scale", Vector2.ONE * (1.35 if slot == SLOT_WEAPON else 1.25), 0.35) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_lights[slot].color = item_color(slot, s.item)
	item.visible = on
	_lights[slot].enabled = on

func _process(delta: float) -> void:
	_t += delta
	var running: bool = arena.call("match_running")
	for slot in range(slots.size()):
		var s := slots[slot]
		var item := _items[slot]
		if item.visible:
			var pos := _pad_pos(slot, s.pad)
			item.position = pos + Vector2(0, sin(_t * 2.6 + slot) * 4.0)
			item.rotation = sin(_t * 1.3) * 0.2 if slot == SLOT_POWERUP else _t * 0.8
			_lights[slot].energy = 0.8 + 0.3 * sin(_t * 4.0)
		if running and not s.ready and not s.warned and s.spawn_at > 0.0 and s.spawn_at - _now() <= WARNING:
			s.warned = true
			_warn(slot)
