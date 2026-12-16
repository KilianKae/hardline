class_name BotBrain
extends RefCounted
## A simple AI that drives the local player through the same input path a
## human uses (`--bot`). Meant for testing the netcode with real traffic:
## wander, hunt visible enemies, strafe, dash, throw grenades, grab pickups.

const VIEW := 900.0
var _rng := RandomNumberGenerator.new()
var _goal := Vector2.ZERO
var _goal_timer := 0.0
var _strafe := 1.0
var _strafe_timer := 0.0
var _stuck := 0.0
var _last := Vector2.ZERO

func _init() -> void:
	_rng.randomize()

func think(me: Player, delta: float) -> Dictionary:
	var arena: Node = me.arena
	var out := {"move": Vector2.ZERO, "aim": me.global_position + Vector2.RIGHT.rotated(me.aim) * 100.0,
		"fire": false, "dash": false, "grenade": false, "slot": -1, "cycle": 0, "last": false, "reload": false}
	var target := _visible_enemy(me, arena)
	_goal_timer -= delta
	_strafe_timer -= delta
	if _strafe_timer <= 0.0:
		_strafe_timer = _rng.randf_range(0.5, 1.6)
		_strafe = -_strafe
	# Stuck detection: pick another goal.
	if me.global_position.distance_to(_last) < 40.0 * delta:
		_stuck += delta
	else:
		_stuck = 0.0
	_last = me.global_position
	if _goal_timer <= 0.0 or _stuck > 0.6 or me.global_position.distance_to(_goal) < 60.0:
		_goal = _pick_goal(me, arena)
		_goal_timer = _rng.randf_range(3.0, 7.0)
		_stuck = 0.0
	var move := _steer(me, (_goal - me.global_position).normalized())
	if target != null:
		var to := target.global_position - me.global_position
		var dist := to.length()
		out.aim = target.global_position + target.velocity * 0.1 + Vector2(_rng.randf_range(-20, 20), _rng.randf_range(-20, 20))
		var d := Weapons.def(me.weapon)
		out.fire = dist < float(d.range) * 0.85
		var side := to.normalized().orthogonal() * _strafe
		var keep := to.normalized() * (1.0 if dist > 420.0 else -0.6 if dist < 200.0 else 0.0)
		move = _steer(me, (side + keep).normalized())
		out.dash = _rng.randf() < 0.008
		out.grenade = me.grenades > 0 and dist > 220.0 and dist < 600.0 and _rng.randf() < 0.01
		_best_weapon(me, dist, out)
	elif me.clip[me.weapon] < int(Weapons.def(me.weapon).mag) / 2:
		out.reload = true  # top up while nobody is around
	out.move = move
	return out

func _best_weapon(me: Player, dist: float, out: Dictionary) -> void:
	var order := [Weapons.SHOTGUN, Weapons.SMG, Weapons.RIFLE, Weapons.PISTOL] if dist < 350.0 \
		else [Weapons.RIFLE, Weapons.SMG, Weapons.SHOTGUN, Weapons.PISTOL]
	for w: int in order:
		if me.owns(w):
			if w != me.weapon:
				out.slot = w
			return

func _visible_enemy(me: Player, arena: Node) -> Player:
	var best: Player = null
	var best_d := VIEW
	var space := me.get_world_2d().direct_space_state
	for p: Player in arena.call("all_players"):
		if p == me or not p.seen():
			continue  # fog of war: bots only shoot at what they can see
		var d := me.global_position.distance_to(p.global_position)
		if d >= best_d:
			continue
		var q := PhysicsRayQueryParameters2D.create(me.global_position, p.global_position, 1 | 2)
		if space.intersect_ray(q).is_empty():
			best = p
			best_d = d
	return best

func _pick_goal(me: Player, arena: Node) -> Vector2:
	var options: Array = arena.call("goal_points")
	if options.is_empty():
		return me.global_position
	return options[_rng.randi() % options.size()]

## Feelers: turn away from walls ahead.
func _steer(me: Player, desired: Vector2) -> Vector2:
	if desired.length() < 0.1:
		return Vector2.ZERO
	var space := me.get_world_2d().direct_space_state
	for turn in [0.0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9]:
		var d := desired.rotated(turn)
		var q := PhysicsRayQueryParameters2D.create(me.global_position, me.global_position + d * 56.0, 1 | 2)
		if space.intersect_ray(q).is_empty():
			return d
	return -desired
