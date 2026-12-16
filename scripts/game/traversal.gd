class_name Traversal
extends RefCounted
## Teleporters and jump pads for one player.
##
## The owner triggers them and moves itself (owner authority, like walking):
## a teleporter puts it beside its partner; a jump pad flies it along a fixed
## arc to the pad's landing (no steering, over pits, low cover and crates;
## walls never stand in the way, tools/gen_map.py checks every flight). While
## airborne the owner sets Proto.FLAG_AIR in its STATE. The host explains
## each reported move with `host_check` (MatchServer._on_state). Remote
## players only get the look: the arc height from FLAG_AIR and their
## position on the pad-to-landing line, and a flash when they hop between
## teleporters.

## Pads set off when the player's centre comes this close (px).
const TRIGGER := 24.0
## A teleport puts the player this far beside the partner pad (px).
const EXIT := 44.0
## Seconds before the same player can teleport again.
const COOLDOWN := 0.6
## Seconds from a jump pad to its landing.
const FLIGHT_TIME := 0.55
## Host slack: the last reported position may be this far from the pad it
## set off (state interval, dashes, lost packets; the move budget still
## applies), and the first one after a teleport this far from the partner.
const HOST_FROM := 140.0
const HOST_TO := 140.0
## Host slack: an airborne player may be this far off its flight line.
const HOST_LINE := TRIGGER + 16.0
## Remote players snap instead of sliding across a jump this long between
## two snapshots (teleports are always longer, dashes and flights shorter).
const SNAP := 250.0

var cooldown := 0.0
var flying := false
var _link := -1
var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _t := 0.0
var _height := 0.0
var _last := Vector2.INF

## Ends any flight and clears the height (respawn, death, host correction).
func reset(p: Player) -> void:
	flying = false
	_link = -1
	cooldown = 0.0
	_last = Vector2.INF
	p.flags &= ~Proto.FLAG_AIR
	_set_height(p, 0.0)

# --- Owner -----------------------------------------------------------------

## Advances a jump-pad flight; true while airborne (the flight owns the
## position, walking and dashing wait).
func fly(p: Player, delta: float) -> bool:
	cooldown = maxf(0.0, cooldown - delta)
	if not flying:
		return false
	_t += delta
	var k := clampf(_t / FLIGHT_TIME, 0.0, 1.0)
	p.global_position = _from.lerp(_to, k)
	p.velocity = (_to - _from) / FLIGHT_TIME
	_set_height(p, sin(k * PI))
	if k >= 1.0:
		_land(p)
	return true

## After walking: sets off a pad under the player.
func check_pads(p: Player) -> void:
	var map: MapData = p.arena.map
	var pos := p.global_position
	if cooldown <= 0.0:
		var i := map.teleporter_near(pos, TRIGGER)
		if i >= 0:
			_teleport(p, map, i)
			return
	var j := map.jump_near(pos, TRIGGER)
	if j >= 0:
		_launch(p, map, j)

func _teleport(p: Player, map: MapData, i: int) -> void:
	var src := p.global_position
	var dir := p.velocity.normalized() if p.velocity.length() > 20.0 else Vector2.RIGHT.rotated(p.aim)
	var dest := map.teleport_exit(i, dir, EXIT)
	var out := (dest - map.teleporters[map.teleport_partner(i)]).normalized()
	p.global_position = dest
	p.velocity = out * maxf(p.velocity.length(), Player.SPEED * 0.5)
	cooldown = COOLDOWN
	var cam: Camera2D = p.arena.camera
	if cam != null:
		cam.position += dest - src  # keep the look offset, no swoosh across the map
	teleport_fx(p.arena, src, dest, p.color)

func _launch(p: Player, map: MapData, j: int) -> void:
	flying = true
	_link = j
	_from = p.global_position
	_to = map.jumps[j][1]
	_t = 0.0
	p.flags |= Proto.FLAG_AIR
	Audio.at("jump_pad", _from, -2.0)
	dust_fx(p.arena.fx_layer, _from)

func _land(p: Player) -> void:
	flying = false
	_link = -1
	p.flags &= ~Proto.FLAG_AIR
	p.velocity = (_to - _from).normalized() * Player.SPEED * 0.5
	_set_height(p, 0.0)
	Audio.at("land", _to, -6.0)
	dust_fx(p.arena.fx_layer, _to)

# --- Remote ----------------------------------------------------------------

## Remote players, after interpolation: arc height while the snapshot says
## airborne, and a flash when they hopped between teleporters.
func remote(p: Player) -> void:
	var map: MapData = p.arena.map
	var pos := p.global_position
	if p.flags & Proto.FLAG_AIR:
		var j := map.jump_along(pos)
		_set_height(p, sin(map.jump_progress(j, pos) * PI) if j >= 0 else 0.0)
	elif _height > 0.0:
		_set_height(p, 0.0)
	if _last != Vector2.INF and _last.distance_to(pos) > SNAP and p.seen():
		var i := map.teleporter_near(_last, HOST_FROM)
		if i >= 0 and pos.distance_to(map.teleporters[map.teleport_partner(i)]) <= HOST_TO:
			teleport_fx(p.arena, _last, pos, p.color)
	_last = pos if p.alive else Vector2.INF

func _set_height(p: Player, h: float) -> void:
	if h == _height:
		return
	_height = h
	p.set_air_height(h)

# --- Effects -------------------------------------------------------------------

static func teleport_fx(arena: Node, src: Vector2, dest: Vector2, color: Color) -> void:
	_flash(arena.fx_layer, src, color)
	_flash(arena.fx_layer, dest, color)
	Audio.at("teleport", src, -2.0)
	Audio.at("teleport", dest, -2.0)

## Expanding ring, light pop and a puff of motes in the player's colour.
static func _flash(layer: Node2D, pos: Vector2, color: Color) -> void:
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	var ring := Sprite2D.new()
	ring.texture = Fx.tex("ring")
	ring.material = mat
	ring.position = pos
	ring.scale = Vector2.ONE * 0.15
	ring.modulate = color.lerp(Color.WHITE, 0.5)
	layer.add_child(ring)
	var light := PointLight2D.new()
	light.texture = Fx.tex("light")
	light.texture_scale = 1.8
	light.color = color.lerp(Color.WHITE, 0.4)
	light.energy = 2.0
	light.position = pos
	layer.add_child(light)
	var motes := CPUParticles2D.new()
	motes.position = pos
	motes.texture = Fx.tex("soft_dot")
	motes.material = mat
	motes.one_shot = true
	motes.explosiveness = 0.9
	motes.amount = 14
	motes.lifetime = 0.45
	motes.spread = 180.0
	motes.initial_velocity_min = 60.0
	motes.initial_velocity_max = 220.0
	motes.damping_min = 200.0
	motes.damping_max = 300.0
	motes.scale_amount_min = 0.2
	motes.scale_amount_max = 0.45
	var ramp := Gradient.new()
	ramp.set_color(0, color.lerp(Color.WHITE, 0.6))
	ramp.set_color(1, Color(color, 0.0))
	motes.color_ramp = ramp
	motes.emitting = true
	layer.add_child(motes)
	var tw := ring.create_tween()
	tw.tween_property(ring, "scale", Vector2.ONE * 0.9, 0.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(ring, "modulate:a", 0.0, 0.32)
	tw.parallel().tween_property(light, "energy", 0.0, 0.4)
	tw.tween_interval(0.2)
	tw.tween_callback(ring.queue_free)
	tw.tween_callback(light.queue_free)
	tw.tween_callback(motes.queue_free)

## A low ring of dust where a jump takes off or lands.
static func dust_fx(layer: Node2D, pos: Vector2) -> void:
	var ring := Sprite2D.new()
	ring.texture = Fx.tex("ring")
	ring.position = pos
	ring.scale = Vector2.ONE * 0.25
	ring.modulate = Color(0.85, 0.8, 0.7, 0.6)
	layer.add_child(ring)
	var tw := ring.create_tween()
	tw.tween_property(ring, "scale", Vector2.ONE * 0.75, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(ring, "modulate:a", 0.0, 0.35)
	tw.tween_callback(ring.queue_free)

# --- Host --------------------------------------------------------------------

## Host: explains a reported move from `from` (last accepted position) to
## `to`. Returns [distance to charge to the move budget, jump link flown or
## -1], or [] when the move is impossible: inside a wall; on a pit or low
## cover without flying; airborne without a pad, or off the flight line.
## A teleport hop is charged only the walking at both ends.
static func host_check(map: MapData, from: Vector2, to: Vector2, air: bool, link: int) -> Array:
	var tile := map.tile_of(to)
	if map.is_wall(tile.x, tile.y):
		return []
	if air:
		if link < 0:
			# Take-off: the last ground position stood on (or right before) a
			# pad whose flight line the new position is on.
			var best := INF
			for i in range(map.jumps.size()):
				var d := map.jump_line_distance(i, to)
				if from.distance_to(map.jumps[i][0]) <= HOST_FROM and d <= HOST_LINE and d < best:
					best = d
					link = i
		if link < 0 or map.jump_line_distance(link, to) > HOST_LINE:
			return []
		return [from.distance_to(to), link]
	if not map.walkable(tile.x, tile.y):
		return []
	var i := map.teleporter_near(from, HOST_FROM)
	if i >= 0:
		var partner := map.teleporters[map.teleport_partner(i)]
		if to.distance_to(partner) <= HOST_TO:
			var walked := maxf(0.0, from.distance_to(map.teleporters[i]) - TRIGGER) \
				+ maxf(0.0, to.distance_to(partner) - EXIT)
			return [walked, -1]
	return [from.distance_to(to), -1]

## Host: move budget refill rate and cap while flying jump `link`.
static func air_rate(map: MapData, link: int) -> float:
	return map.jump_length(link) / FLIGHT_TIME * 1.3 + 110.0

static func air_cap(map: MapData, link: int) -> float:
	return map.jump_length(link) + 60.0
