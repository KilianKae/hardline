class_name Arsenal
extends Node2D
## The arsenal on every peer (presentation and prediction; the host's rules
## live in arsenal_server.gd):
##
## - `fire` is where an owned player's round leaves the gun: bullets this
##   machine flies and reports (Projectiles), or a predicted missile, plus the
##   muzzle flash, kick and sound. Others' rounds arrive as SHOT_FX.
## - Missiles (rockets, launcher grenades) keyed by the host's id, burst by
##   EXPLODE.
## - Player overlays above the fog: the sniper's charge laser and dot (and its
##   sound), power-up auras, the spawn-shield bubble and the dash i-frame
##   shimmer.
## - Power pads and holders (Powerups), the speed and dash scales owned
##   players move with.
##
## arena.gd hands every host event to `on_message`.

const LASER_RANGE := 2600.0
const LASER_MASK := 1 | 2 | 4
## The dash i-frames (Player owners and the host use the same window).
const IFRAME := ArsenalServer.IFRAME
const SPAWN_SHIELD := ArsenalServer.SPAWN_SHIELD

var arena: Node  # arena.gd
var projectiles: Projectiles
var powerups: Powerups
## Rounds the local player fired (test summary).
var shots_fired := 0
## Rounds and missiles seen per weapon (test summary).
var fired_by_weapon := PackedInt32Array()
var _missiles := {}   # gid -> Missile
var _predicted := {}  # Vector2i(shooter, shot) -> Missile not confirmed yet
var _shield_until := {}  # owned player id -> clock time (predicted spawn shield)
var _dash_rise := {}  # player id -> clock time FLAG_DASH rose
var _charge_rise := {}  # player id -> clock time FLAG_CHARGE rose
var _prev_flags := {}
var _overlay: Node2D
var _query := PhysicsRayQueryParameters2D.new()
var _tex_aura: Texture2D
var _tex_shield: Texture2D
var _tex_dot: Texture2D
var _tex_body: Texture2D
var _t := 0.0

func setup(arena_node: Node) -> Arsenal:
	arena = arena_node
	name = "Arsenal"
	fired_by_weapon.resize(Weapons.COUNT)
	projectiles = Projectiles.new().setup(arena)
	add_child(projectiles)
	powerups = Powerups.new().setup(arena)
	add_child(powerups)
	_overlay = Node2D.new()
	_overlay.z_index = 11
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_overlay.material = mat
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_tex_aura = Fx.tex("aura")
	_tex_shield = Fx.tex("spawn_shield")
	_tex_dot = Fx.tex("sniper_dot")
	_tex_body = Fx.tex("player_body")
	_query.collision_mask = LASER_MASK
	arena.connect("map_changed", map_changed)
	return self

## The map vote rebuilt the world (arena.change_map): bullets and missiles of
## the old map are gone, the pads are the new map's.
func map_changed() -> void:
	projectiles.clear()
	for table: Dictionary in [_missiles, _predicted]:
		for m: Missile in table.values():
			if is_instance_valid(m):
				m.queue_free()
		table.clear()
	powerups.map_changed()

func _now() -> float:
	return arena.call("clock_now")

## Two different players not on the same team (ModeView, team modes).
static func enemies(a: Player, b: Player) -> bool:
	if a == b:
		return false
	var modes: ModeView = a.arena.get("modes") if a.arena != null else null
	return modes == null or not modes.allies(a.id, b.id)

# --- Owned players ---------------------------------------------------------------

## An owned player's round leaves the gun (before its SHOT goes out).
func fire(p: Player, weapon: int, shot: int, origin: Vector2, angles: PackedFloat32Array) -> void:
	if p.is_local:
		shots_fired += 1
	fired_by_weapon[weapon] += 1
	_shield_until.erase(p.id)  # firing drops the spawn shield
	arena.call("noise", origin, p.id)
	if Weapons.is_missile(weapon):
		_predicted[Vector2i(p.id, shot)] = _spawn_missile(-1, p, shot, weapon, origin, angles[0])
	else:
		for i in range(angles.size()):
			projectiles.spawn(p, weapon, shot, i, origin, angles[i], true, p.life)
	_shot_fx(p, weapon, origin, angles[0])

## Movement speed scale of an owned player (Haste).
func speed_scale(p: Player) -> float:
	return Powerups.HASTE_SPEED if powerups.kind_of(p.id) == Powerups.Kind.HASTE else 1.0

## Dash cooldown scale of an owned player (Haste halves it).
func dash_scale(p: Player) -> float:
	return Powerups.HASTE_DASH if powerups.kind_of(p.id) == Powerups.Kind.HASTE else 1.0

# --- State of any player (owned: predicted; others: snapshot flags) -----------------

func shielded(p: Player) -> bool:
	if p.owned:
		return _now() < float(_shield_until.get(p.id, -1.0))
	return (p.flags & Proto.FLAG_SHIELD) != 0

func invulnerable(p: Player) -> bool:
	return (p.flags & Proto.FLAG_DASH) != 0 and _now() - float(_dash_rise.get(p.id, -10.0)) < IFRAME

## Sniper charge 0..1 (0 when not charging).
func charge_of(p: Player) -> float:
	if (p.flags & Proto.FLAG_CHARGE) == 0:
		return 0.0
	if p.owned:
		return clampf(p.charge / Weapons.CHARGE_TIME, 0.0, 1.0)
	return clampf((_now() - float(_charge_rise.get(p.id, _now()))) / Weapons.CHARGE_TIME, 0.0, 1.0)

## Live missiles (bots dodge them).
func missiles() -> Array:
	var out := []
	for m: Missile in _missiles.values():
		if is_instance_valid(m) and not m.stopped:
			out.append(m)
	for m: Missile in _predicted.values():
		if is_instance_valid(m) and not m.stopped:
			out.append(m)
	return out

# --- Events ------------------------------------------------------------------------

func on_message(kind: int, msg: Array) -> void:
	match kind:
		Proto.SHOT_FX: _on_shot_fx(msg)
		Proto.EXPLODE: _on_explode(msg)
		Proto.RESPAWN: _on_respawn(msg)
		Proto.KILL: _on_kill(msg)
		Proto.POWER: powerups.on_power(msg)
		Proto.PAD: powerups.on_pad(msg)
		Proto.MATCH:
			if int(msg[1]) != MatchServer.Phase.PLAYING:
				projectiles.clear()

func _on_shot_fx(msg: Array) -> void:
	var p: Player = arena.get("players").get(msg[1])
	var weapon: int = msg[2]
	if p == null or not Weapons.valid_id(weapon):
		return
	var shot: int = msg[3]
	var origin: Vector2 = msg[4]
	var angles: PackedFloat32Array = msg[5]
	var gid: int = msg[6]
	if angles.is_empty():
		return
	if Weapons.is_missile(weapon):
		if gid < 0 or _missiles.has(gid):
			return
		var key := Vector2i(p.id, shot)
		var m: Missile = _predicted.get(key)
		if m != null:
			_predicted.erase(key)
			if is_instance_valid(m):
				m.gid = gid
				_missiles[gid] = m
				return
		if p.owned:
			return  # a predicted missile that is gone already
		_missiles[gid] = _spawn_missile(gid, p, shot, weapon, origin, angles[0])
	elif p.owned:
		return  # our own bullets fly from `fire`
	else:
		for i in range(angles.size()):
			projectiles.spawn(p, weapon, shot, i, origin, angles[i], false, 0)
	fired_by_weapon[weapon] += 1
	arena.call("noise", origin, p.id)
	if not p.owned:
		p.aim = angles[0] if angles.size() == 1 else p.aim
	_shot_fx(p, weapon, origin, angles[0])

## Muzzle flash, kick, casing and sound; a shooter hidden in the fog still
## shows its flash where the host says the shot came from.
func _shot_fx(p: Player, weapon: int, origin: Vector2, angle: float) -> void:
	var juice: Juice = arena.get("juice")
	var sound := str(Weapons.def(weapon).sound)
	if p.seen():
		juice.shot(p, weapon)
		Audio.at(sound, p.global_position, 0.0 if p.is_local else -2.0)
	else:
		juice.shot_from(p, origin, weapon, angle)
		Audio.at(sound, origin, -2.0)

func _spawn_missile(gid: int, p: Player, shot: int, weapon: int, origin: Vector2, angle: float) -> Missile:
	var m := Missile.new().setup(gid, p.id, shot, weapon, origin, angle, p.color)
	m.tree_exiting.connect(_forget_missile.bind(m))
	arena.get("grenade_layer").add_child(m)
	return m

## A missile leaves (its EXPLODE, or its fuse ran out with none: a refused
## shot, a lost peer): no table keeps a freed instance.
func _forget_missile(m: Missile) -> void:
	for table: Dictionary in [_missiles, _predicted]:
		var key: Variant = table.find_key(m)
		if key != null:
			table.erase(key)

func _on_explode(msg: Array) -> void:
	var gid: int = msg[3]
	var m: Missile = _missiles.get(gid)
	if m == null:
		return
	_missiles.erase(gid)
	if is_instance_valid(m):
		m.queue_free()

func _on_respawn(msg: Array) -> void:
	var p: Player = arena.get("players").get(msg[1])
	if p != null and p.owned:
		_shield_until[p.id] = _now() + SPAWN_SHIELD

func _on_kill(msg: Array) -> void:
	var id: int = msg[1]
	_shield_until.erase(id)
	powerups.on_kill(id)

# --- Overlays ----------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	var now := _now()
	for p: Player in arena.get("players").values():
		var prev: int = _prev_flags.get(p.id, 0)
		var f := p.flags if p.alive else 0
		if f & Proto.FLAG_DASH and not (prev & Proto.FLAG_DASH):
			_dash_rise[p.id] = now
		if f & Proto.FLAG_CHARGE and not (prev & Proto.FLAG_CHARGE):
			_charge_rise[p.id] = now
			if p.is_local:
				Audio.flat("sniper_charge", -4.0)
			elif p.seen():
				Audio.at("sniper_charge", p.global_position, -2.0)
		_prev_flags[p.id] = f
	_overlay.queue_redraw()

func _draw_overlay() -> void:
	var juice: Juice = arena.get("juice")
	var space := get_world_2d().direct_space_state
	for p: Player in arena.get("players").values():
		if not p.alive or (p.host_hidden and not p.owned):
			continue
		var pos := p.global_position
		if juice != null and not juice.on_screen(pos, 220.0) and charge_of(p) <= 0.0:
			continue
		var seen := p.seen()
		var kind := powerups.kind_of(p.id)
		if kind >= 0:
			# Power-up holders glow through the fog.
			var c: Color = Powerups.DEFS[kind].color
			var pulse := 0.5 + 0.5 * sin(_t * 5.0 + p.id)
			var k := 0.9 + 0.08 * pulse
			_overlay.draw_set_transform(pos, _t * 0.8, Vector2(k, k))
			_overlay.draw_texture(_tex_aura, -_tex_aura.get_size() / 2.0, Color(c, 0.55 + 0.3 * pulse))
		if not seen:
			continue
		if shielded(p):
			var c2 := p.color.lerp(Color.WHITE, 0.55)
			var wob := 1.0 + 0.04 * sin(_t * 9.0)
			_overlay.draw_set_transform(pos, -_t * 0.6, Vector2(wob, wob))
			_overlay.draw_texture(_tex_shield, -_tex_shield.get_size() / 2.0, Color(c2, 0.55 + 0.15 * sin(_t * 12.0)))
		if invulnerable(p):
			var a := 0.35 + 0.25 * sin(_t * 60.0)
			_overlay.draw_set_transform(pos, p.aim, Vector2(0.95, 0.95))
			_overlay.draw_texture(_tex_body, -_tex_body.get_size() / 2.0, Color(0.75, 0.95, 1.0, a))
		var ch := charge_of(p)
		if ch > 0.0:
			_draw_laser(space, p, ch)
	_overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## The sniper's laser from the muzzle to whatever it meets, a dot there.
func _draw_laser(space: PhysicsDirectSpaceState2D, p: Player, ch: float) -> void:
	var from := p.muzzle_position()
	var dir := Vector2.RIGHT.rotated(p.aim)
	_query.from = from
	_query.to = from + dir * LASER_RANGE
	_query.exclude = [p.get_rid()]
	var hit := space.intersect_ray(_query)
	var to: Vector2 = hit.position if not hit.is_empty() else _query.to
	var flicker := 1.0 if ch < 0.75 else 0.6 + 0.4 * sin(_t * 70.0)
	var red := Color(1.0, 0.2, 0.18)
	_overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_overlay.draw_line(from, to, Color(p.color.lerp(red, 0.5), (0.12 + 0.25 * ch) * flicker), 6.0, true)
	_overlay.draw_line(from, to, Color(red.lerp(Color.WHITE, 0.3), (0.35 + 0.55 * ch) * flicker), 1.6, true)
	var s := 1.2 + 0.8 * ch + 0.2 * sin(_t * 30.0)
	_overlay.draw_set_transform(to, 0.0, Vector2(s, s))
	_overlay.draw_texture(_tex_dot, -_tex_dot.get_size() / 2.0, Color(1.0, 0.35, 0.3, 0.6 + 0.4 * ch))

# --- Test summary ------------------------------------------------------------------

func summary() -> String:
	var parts := []
	for w in range(Weapons.COUNT):
		parts.append("%s=%d" % [Weapons.def(w).short, fired_by_weapon[w]])
	return "fired %s hits_reported=%d bullets_live=%d weapon_pickups=%d powerup_pickups=%d" % [" ".join(parts),
		projectiles.hits_reported, projectiles.count(), powerups.taken[Powerups.SLOT_WEAPON],
		powerups.taken[Powerups.SLOT_POWERUP]]
