class_name Projectiles
extends Node2D
## Visible, dodgeable bullets for every gun (rockets and launcher grenades
## are Missiles). One canvas item draws them all: a short trail in the
## shooter's colour behind a white-core slug (`bullet` sprite), additive and
## unshaded, above the fog (gunfire gives a shooter away).
##
## Every peer flies every bullet in fixed physics steps along
## `origin + dir * distance`, stopping at walls and props. A bullet fired on
## this machine (the local player's or a host bot's, `owned`) also stops at
## the players this machine renders and reports what it hit (Proto.HIT); the
## host checks the report against its record of the shot
## (scripts/game/arsenal_server.gd). Others' bullets stop at the players we
## see except ourselves (the host's DAMAGE says whether we were hit), and an
## enemy bullet passing close by whizzes.

const MASK_WORLD := 1 | 2
const MASK_PLAYERS := 4
## An enemy bullet passing this close to the local player whizzes.
const WHIZ_RADIUS := 70.0
const WHIZ_GAP := 0.06
const MAX_BULLETS := 700
## Seconds the trail takes to catch up with a stopped bullet.
const FADE_TIME := 0.07
const CORE := Color(1.0, 1.0, 1.0, 1.0)

class Bullet:
	var shooter_id := 0
	## Owned shooter node (reports hits); null for others' bullets.
	var reporter: Player
	var life := 0
	var shot := 0
	var pellet := 0
	var weapon := 0
	var origin := Vector2.ZERO
	var dir := Vector2.RIGHT
	var speed := 0.0
	## Distance flown from the origin; drawn only past `start` (the muzzle).
	var dist := 0.0
	var start := 0.0
	var reach := 0.0
	var trail := 0.0
	var size := 1.0
	var color := Color.WHITE
	var exclude: Array[RID] = []
	var whizzed := false
	var dead := false
	var fade := 0.0

var arena: Node  # arena.gd
## Hits this machine's bullets reported (test summary).
var hits_reported := 0
var _bullets: Array[Bullet] = []
var _query := PhysicsRayQueryParameters2D.new()
var _tex: Texture2D
var _tex_offset := Vector2.ZERO
var _last_whiz := -10.0
var _drawn := false

func setup(arena_node: Node) -> Projectiles:
	arena = arena_node
	name = "Projectiles"
	z_index = 11
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	_tex = Fx.tex("bullet")
	# The slug's tip is its right edge: draw it ending at the bullet's head.
	_tex_offset = Vector2(-_tex.get_width() + 1.0, -_tex.get_height() / 2.0)
	return self

## A new bullet of `shooter` (a Player node, possibly hidden in the fog).
## `owned`: this machine detects its hits and reports them.
func spawn(shooter: Player, weapon: int, shot: int, pellet: int, origin: Vector2, angle: float, owned: bool,
		life: int) -> void:
	if _bullets.size() >= MAX_BULLETS:
		_bullets.pop_front()
	var d := Weapons.def(weapon)
	var b := Bullet.new()
	b.shooter_id = shooter.id
	b.reporter = shooter if owned else null
	b.life = life
	b.shot = shot
	b.pellet = pellet
	b.weapon = weapon
	b.origin = origin
	b.dir = Vector2.RIGHT.rotated(angle)
	b.speed = float(d.speed)
	b.start = float(d.length) * 0.85
	b.reach = float(d.range)
	b.trail = b.speed * float(d.get("trail", 0.03))
	b.size = float(d.get("size", 1.0))
	b.color = shooter.color
	# Bullets pass through the shooter's teammates (friendly fire is off,
	# ModeView.shot_exclude). Others' bullets stop at the players we see but
	# never at us: the host's DAMAGE decides whether we were hit.
	var modes: ModeView = arena.get("modes")
	b.exclude = modes.shot_exclude(shooter) if modes != null else [shooter.get_rid()]
	var me: Player = arena.get("local_player")
	if not owned and me != null and me != shooter:
		b.exclude.append(me.get_rid())
	_bullets.append(b)

func count() -> int:
	return _bullets.size()

## Live bullets of others heading at `p` (bots dodge with a dash):
## [seconds until it reaches p, the bullet's direction] for the soonest
## one passing within `margin` px, or [] when none.
func threat(p: Player, margin: float, horizon: float) -> Array:
	var best := []
	var pos := p.global_position
	var modes: ModeView = arena.get("modes")
	for b: Bullet in _bullets:
		if b.dead or b.shooter_id == p.id or (modes != null and modes.allies(b.shooter_id, p.id)):
			continue
		var head := b.origin + b.dir * b.dist
		var to := pos - head
		var along := to.dot(b.dir)
		if along <= 0.0 or along > b.speed * horizon or along > b.reach - b.dist:
			continue
		if absf(to.cross(b.dir)) > margin:
			continue
		var eta := along / b.speed
		if best.is_empty() or eta < float(best[0]):
			best = [eta, b.dir]
	return best

func clear() -> void:
	_bullets.clear()
	queue_redraw()

# --- Flight --------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _bullets.is_empty():
		return
	var space := get_world_2d().direct_space_state
	var me: Player = arena.get("local_player")
	var i := 0
	while i < _bullets.size():
		var b := _bullets[i]
		if b.dead:
			b.fade += delta
			if b.fade >= FADE_TIME:
				_bullets.remove_at(i)
				continue
		else:
			_step(b, delta, space, me)
		i += 1

func _step(b: Bullet, delta: float, space: PhysicsDirectSpaceState2D, me: Player) -> void:
	var from := b.origin + b.dir * b.dist
	var end_d := minf(b.dist + b.speed * delta, b.reach)
	var to := b.origin + b.dir * end_d
	_query.from = from
	_query.to = to
	_query.collision_mask = MASK_WORLD | MASK_PLAYERS
	_query.exclude = b.exclude
	var hit := space.intersect_ray(_query)
	if hit.is_empty():
		b.dist = end_d
		if end_d >= b.reach:
			b.dead = true
	else:
		var at: Vector2 = hit.position
		to = at
		b.dist = maxf(b.dist, (at - b.origin).dot(b.dir))
		b.dead = true
		_impact(b, hit)
	if me != null and not b.whizzed and me.alive and b.shooter_id != me.id:
		_whiz(b, from, to, me)

## What a bullet stopped on: owned bullets report players and props hit.
func _impact(b: Bullet, hit: Dictionary) -> void:
	var at: Vector2 = hit.position
	var normal: Vector2 = hit.normal
	var col: Object = hit.collider
	var juice: Juice = arena.get("juice")
	if col is Player:
		if b.reporter != null:
			_report(b, 0, (col as Player).id, at)
			juice.impacts([[at, b.dir.angle(), 1]])
	elif col is Prop:
		if b.reporter != null:
			_report(b, 1, (col as Prop).id, at)
		juice.impacts([[at, normal.angle(), 2]])
	else:
		juice.impacts([[at, normal.angle(), 0]])

func _report(b: Bullet, kind: int, target: int, at: Vector2) -> void:
	if not is_instance_valid(b.reporter):
		return
	hits_reported += 1
	b.reporter.report([Proto.HIT, b.life, b.shot, b.pellet, kind, target, at])

func _whiz(b: Bullet, from: Vector2, to: Vector2, me: Player) -> void:
	var shooter: Player = arena.get("players").get(b.shooter_id)
	if shooter != null and not Arsenal.enemies(me, shooter):
		return
	var pos := me.global_position
	var close := Geometry2D.get_closest_point_to_segment(pos, from, to)
	if close.distance_to(pos) > WHIZ_RADIUS:
		return
	b.whizzed = true
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_whiz < WHIZ_GAP:
		return
	_last_whiz = now
	Audio.at("bullet_whiz", close, -4.0, 0.1)

# --- Drawing -------------------------------------------------------------------

func _process(_delta: float) -> void:
	if _bullets.is_empty():
		if _drawn:
			_drawn = false
			queue_redraw()
		return
	_drawn = true
	queue_redraw()

func _draw() -> void:
	var juice: Juice = arena.get("juice")
	# Between physics steps the heads run on, so fast bullets stay smooth.
	var ahead := Engine.get_physics_interpolation_fraction() / float(Engine.physics_ticks_per_second)
	for b: Bullet in _bullets:
		var head_d := b.dist if b.dead else minf(b.reach, b.dist + b.speed * ahead)
		if head_d <= b.start:
			continue
		var tail_d := maxf(b.start, head_d - b.trail)
		var k := 0.0
		if b.dead:
			k = clampf(b.fade / FADE_TIME, 0.0, 1.0)
			tail_d = lerpf(tail_d, head_d, k)
		var head := b.origin + b.dir * head_d
		var tail := b.origin + b.dir * tail_d
		if juice != null and not juice.on_screen(head, 60.0) and not juice.on_screen(tail, 60.0):
			continue
		var w := 5.0 * b.size
		var n := b.dir.orthogonal() * w * 0.5
		var col := Color(b.color.lerp(Color.WHITE, 0.2), 0.85 * (1.0 - k))
		var clear := Color(b.color, 0.0)
		if head.distance_squared_to(tail) > 1.0:
			draw_primitive(PackedVector2Array([tail + n * 0.2, head + n, head - n, tail - n * 0.2]),
				PackedColorArray([clear, col, col, clear]), PackedVector2Array())
		if b.dead:
			continue
		# Glow in the shooter's colour, then the white core on top.
		draw_set_transform(head, b.dir.angle(), Vector2(1.5, 2.2) * b.size)
		draw_texture(_tex, _tex_offset, Color(b.color.lerp(Color.WHITE, 0.3), 0.75))
		draw_set_transform(head, b.dir.angle(), Vector2(1.1, 1.1) * b.size)
		draw_texture(_tex, _tex_offset, CORE)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
