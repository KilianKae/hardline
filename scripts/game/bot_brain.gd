class_name BotBrain
extends RefCounted
## AI for one player: the host's bots (filling seats, solo practice) and the
## local player under `--bot` (network tests). It only produces the intent
## dictionary a human's controls produce (PlayerInput), so everything a bot
## does goes through the owner's prediction and the host's validation.
##
## Fair by design: it engages enemies only in its own line of sight (walls
## block sight, crates block shots) and range, reacts after a delay, aims
## with an error that shrinks while it tracks, and hears gunfire and
## explosions like a player does. It never reads the human's fog view.
## Skills: 0 easy, 1 normal, 2 hard (Settings.bot_skill).
##
## Game modes (ModeView): never targets teammates and drifts toward them in
## Team Deathmatch; in King of the Hill it heads for the live zone and holds
## or contests it, fighting on the way; in Gun Game it leaves guns on the
## floor and fights at its tier gun's range.

const EASY := 0
const NORMAL := 1
const HARD := 2

# Tuning per skill: [easy, normal, hard].
## Seconds before the first shot at a newly spotted enemy.
const REACTION := [0.45, 0.3, 0.18]
## Aim error in degrees (either side) when it starts tracking a target.
const AIM_ERROR := [12.0, 6.0, 3.0]
## Seconds of tracking for most of that error to go.
const AIM_SETTLE := [1.6, 1.1, 0.7]
## Share of the error that stays however long it tracks.
const AIM_FLOOR := [0.4, 0.3, 0.2]
## How fast the aim follows what it wants to look at (1/s).
const AIM_RATE := [6.0, 9.0, 14.0]
## Share of its own aim lag it leads a moving target by.
const LEAD := [0.3, 0.7, 1.0]
## Spotting range (px) across the screen; up and down it reaches VIEW_TALL
## of that (the screen is wider than tall: no bot sees further than a
## player's camera would show).
const VIEW := [680.0, 780.0, 880.0]
const VIEW_TALL := 0.62
## Trigger held / released (seconds, random between x and y).
const BURST := [Vector2(0.3, 0.7), Vector2(0.6, 1.3), Vector2(1.5, 3.0)]
const PAUSE := [Vector2(0.35, 0.8), Vector2(0.12, 0.35), Vector2(0.0, 0.1)]
## Seconds between strafe direction changes.
const STRAFE := [Vector2(1.0, 2.2), Vector2(0.5, 1.3), Vector2(0.3, 0.9)]
## Chance to dash aside when hit (easy bots never dash).
const DODGE := [0.0, 0.4, 0.6]
## Seconds before a grenade at its feet is noticed.
const GRENADE_NOTICE := [0.6, 0.25, 0.1]
## Grenade tries per second while a throw makes sense.
const GRENADE_RATE := [0.12, 0.45, 0.7]
const THROW_ERROR := [70.0, 40.0, 18.0]
## Below this health it heads for a health pack (or armor).
const LOW_HP := [25, 40, 50]
## Seconds between weapon changes.
const SWITCH_DELAY := [2.0, 1.2, 0.8]

const HEAR := 900.0
## It only walks toward gunfire it hears with at least this much health.
const HUNT_HP := [70, 60, 45]
## Seconds a lost target is still hunted.
const MEMORY := 3.0
## Per weapon (pistol, SMG, shotgun, sniper, burst, launcher, rocket): the
## range it likes to fight at, and the furthest it shoots from, px.
const PREFERRED_RANGE := [360.0, 260.0, 170.0, 650.0, 420.0, 380.0, 420.0]
## It only pulls the trigger inside this distance, per weapon.
const FIRE_RANGE := [820.0, 620.0, 430.0, 1400.0, 950.0, 560.0, 600.0]
## Seconds between rockets (a power weapon is aimed, not sprayed).
const ROCKET_GAP := [2.0, 1.4, 1.0]
## A gun pickup this close (px) is worth grabbing mid-fight when it only
## has the pistol.
const GRAB_GUN := [0.0, 380.0, 480.0]
## King of the Hill: seconds before the hill moves that it sets off for the
## next zone (unless it is on the live one).
const HILL_AHEAD := [0.0, 4.0, 7.0]
## Chance to dash aside from a rocket or launcher grenade coming its way.
const MISSILE_DODGE := [0.0, 0.35, 0.6]
## Chance (per incoming bullet) a hard bot times a dash so its i-frames take it.
const IFRAME_DODGE := [0.0, 0.0, 0.25]
## Power-ups and the power weapon: how much it wants them, and how far
## ahead of the spawn it sets off (hard bots time them).
const POWER_WANT := [1.5, 2.5, 3.5]
const POWER_EARLY := [-1.0, 0.0, 2.0]
const SIGHT_MASK := 1
const SHOOT_MASK := 1 | 2
const WAYPOINT_REACH := 22.0

## Test counters (BalanceStats, per match): unstick moves, and errands given
## up after several of them in a row.
static var stuck_moves := 0
static var stuck_give_ups := 0

var skill := NORMAL
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _life := -1
var _shape := CircleShape2D.new()
var _cast := PhysicsShapeQueryParameters2D.new()

# Navigation.
var _goal := Vector2.ZERO
var _goal_pickup := -1
var _goal_timer := 0.0
var _path := PackedVector2Array()
var _path_i := 0
var _path_goal := Vector2.INF
var _repath := 0.0
var _smooth := 0.0
var _followed := -100.0
var _check_pos := Vector2.ZERO
var _check_dir := Vector2.ZERO
var _check_timer := 0.0
var _stuck := 0
var _sidestep := Vector2.ZERO
var _sidestep_time := 0.0
var _last_move := Vector2.ZERO
var _noise_goal := Vector2.INF
var _noise_until := 0.0
var _noise_cd := 0.0

# The enemy it fights or hunts.
var _target: Player
var _visible := false
var _shootable := false
var _shot_point := Vector2.ZERO
var _react := 0.0
var _track := 0.0
var _last_seen := -100.0
var _seen_pos := Vector2.ZERO
var _seen_vel := Vector2.ZERO
var _prev_pos := Vector2.ZERO
var _vel := Vector2.ZERO
var _barrel: Prop
var _barrel_timer := 0.0

# King of the Hill: the zone it holds and the spot it is heading for there.
var _hill_area := Rect2()
var _hill_goal := Vector2.INF
var _hill_until := 0.0

# Aim.
var _aim_want := Vector2.ZERO
var _aim_point := Vector2.ZERO
var _err := 0.0
var _err_goal := 0.0
var _err_timer := 0.0
var _flinch := 0.0

# Fight rhythm.
var _strafe := 1.0
var _strafe_timer := 0.0
var _trigger := 0.0
var _switch_cd := 0.0
var _throw_cd := 0.0
var _rocket_cd := 0.0
var _last_hp := Player.MAX_HP
var _dodge := false
var _dodged := {}  # missile instance id -> true (decided once)
var _bullet_cd := 0.0
var _threat := Vector2.INF
var _threat_time := -100.0

# Pickups it heard being taken: pickup id -> brain time it comes back.
var _pickup_was := {}
var _pickup_due := {}
var _pickup_timer := 0.0

func _init(bot_skill := NORMAL) -> void:
	skill = clampi(bot_skill, EASY, HARD)
	_rng.randomize()
	_shape.radius = Player.RADIUS - 3.0
	_cast.shape_rid = _shape.get_rid()  # the RID only: the query never holds the shape
	_cast.collision_mask = SHOOT_MASK | 8  # movement: low cover and pits block too

## One physics frame of intent for `me` (see PlayerInput.read).
func think(me: Player, delta: float) -> Dictionary:
	_time += delta
	if me.life != _life:
		_reset(me)
	var out := {"move": Vector2.ZERO, "aim": me.global_position + Vector2.RIGHT.rotated(me.aim) * 200.0,
		"fire": false, "dash": false, "grenade": false, "slot": -1, "cycle": 0, "last": false, "reload": false}
	_tick_timers(delta)
	_track_pickups(me, delta)
	_check_hurt(me)
	_perceive(me, delta)
	if _visible:
		_fight(me, delta, out)
	else:
		_roam(me, delta, out)
	if _dodge:
		_dodge_dash(me, out)
	_avoid_grenades(me, out)
	_avoid_missiles(me, out)
	_iframe_dash(me, out)
	_apply_aim(me, delta, out)
	_last_move = out.move
	return out

func _reset(me: Player) -> void:
	_life = me.life
	_path = PackedVector2Array()
	_path_goal = Vector2.INF
	_goal_timer = 0.0
	_goal_pickup = -1
	_target = null
	_visible = false
	_last_seen = -100.0
	_noise_goal = Vector2.INF
	_threat = Vector2.INF
	_last_hp = me.hp
	_check_pos = me.global_position
	_check_dir = Vector2.ZERO
	_check_timer = 0.5
	_last_move = Vector2.ZERO
	_sidestep_time = 0.0
	_stuck = 0
	_aim_point = me.global_position + Vector2.RIGHT.rotated(me.aim) * 200.0
	_aim_want = _aim_point
	_dodge = false

func _tick_timers(delta: float) -> void:
	_react = maxf(0.0, _react - delta)
	_switch_cd = maxf(0.0, _switch_cd - delta)
	_throw_cd = maxf(0.0, _throw_cd - delta)
	_rocket_cd = maxf(0.0, _rocket_cd - delta)
	_flinch = maxf(0.0, _flinch - delta)
	_bullet_cd = maxf(0.0, _bullet_cd - delta)
	_goal_timer -= delta
	_barrel_timer -= delta

func _range(v: Vector2) -> float:
	return _rng.randf_range(v.x, v.y)

# --- Senses --------------------------------------------------------------------

## Picks the enemy to fight among those in its own sight and range.
func _perceive(me: Player, delta: float) -> void:
	var space := me.get_world_2d().direct_space_state
	var eye := me.global_position
	var best: Player = null
	var best_score := INF
	for p: Player in me.arena.call("all_players"):
		if p == me or not p.alive or p.host_hidden or _ally(me, p):
			continue
		var d := eye.distance_to(p.global_position)
		var off := p.global_position - eye
		if Vector2(off.x, off.y / VIEW_TALL).length() > float(VIEW[skill]) or not _in_sight(space, eye, p.global_position):
			continue
		var score := d
		if p == _target:
			score -= 250.0  # keep fighting the same one
		if p.hp < 40:
			score -= 120.0
		if score < best_score:
			best_score = score
			best = p
	_visible = best != null
	if best == null:
		_shootable = false
		return
	if best != _target or _time - _last_seen > 0.6:
		# A new (or re-found) enemy: react before shooting, aim settles anew.
		_react = float(REACTION[skill]) * _rng.randf_range(0.85, 1.25)
		_track = 0.0
		_vel = Vector2.ZERO
		_prev_pos = best.global_position
		_err_goal = _rng.randf_range(-1.0, 1.0)
		_err = signf(_err_goal) * maxf(0.6, absf(_err_goal))
		_trigger = 0.0
	_target = best
	var pos := best.global_position
	if delta > 0.0:
		_vel = _vel.lerp(((pos - _prev_pos) / delta).limit_length(Player.DASH_SPEED), 0.2)
	_prev_pos = pos
	_track += delta
	_last_seen = _time
	_seen_pos = pos
	_seen_vel = _vel
	_shot_point = _clear_point(space, eye, pos)
	_shootable = _shot_point != Vector2.INF

## Walls block sight (crates do not): any of the target's centre or shoulders.
func _in_sight(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2) -> bool:
	var side := (to - from).orthogonal().normalized() * Player.RADIUS * 0.8
	for p: Vector2 in [to, to + side, to - side]:
		if space.intersect_ray(PhysicsRayQueryParameters2D.create(from, p, SIGHT_MASK)).is_empty():
			return true
	return false

## A point of the target a bullet can reach (crates block), or INF.
func _clear_point(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2) -> Vector2:
	var side := (to - from).orthogonal().normalized() * Player.RADIUS * 0.6
	for p: Vector2 in [to, to + side, to - side]:
		if space.intersect_ray(PhysicsRayQueryParameters2D.create(from, p, SHOOT_MASK)).is_empty():
			return p
	return Vector2.INF

## Health drops: flinch, remember where the shot was heard from, maybe dodge.
func _check_hurt(me: Player) -> void:
	if me.hp < _last_hp:
		_flinch = 0.3
		var heard := _heard_shooter(me)
		if heard != Vector2.INF:
			_threat = heard
			_threat_time = _time
		if _rng.randf() < float(DODGE[skill]):
			_dodge = true
	_last_hp = me.hp

## The latest gunfire by someone else close enough to be what hit us.
func _heard_shooter(me: Player) -> Vector2:
	var noises: Array = me.arena.call("recent_noises")
	var now := Net.now()
	for i in range(noises.size() - 1, -1, -1):
		var n: Array = noises[i]
		if now - float(n[0]) > 0.6:
			break
		if int(n[2]) != me.id and int(n[2]) >= 0 and me.global_position.distance_to(n[1]) < 1500.0 \
				and not _ally_id(me, int(n[2])):
			return n[1]
	return Vector2.INF

## Gunfire or an explosion worth walking to (latched for a few seconds).
func _heard(me: Player) -> Vector2:
	var eye := me.global_position
	if _noise_goal != Vector2.INF and _time < _noise_until and eye.distance_to(_noise_goal) > 60.0:
		return _noise_goal
	if _noise_goal != Vector2.INF:
		# Investigated (or gave up): mind its own errands for a while.
		_noise_goal = Vector2.INF
		_noise_cd = _time + _rng.randf_range(3.0, 6.0)
	if _time < _noise_cd or me.hp < int(HUNT_HP[skill]):
		return Vector2.INF  # hurt: patch up and pick things up before joining a fight
	var noises: Array = me.arena.call("recent_noises")
	var now := Net.now()
	var best_d := HEAR
	for n: Array in noises:
		var d := eye.distance_to(n[1])
		if int(n[2]) == me.id or now - float(n[0]) > 2.0 or d < 150.0 or d > best_d:
			continue
		best_d = d
		_noise_goal = n[1]
	if _noise_goal != Vector2.INF:
		_noise_until = _time + _rng.randf_range(3.0, 5.0)
	return _noise_goal

## Pickups taken within earshot: remember when they come back (hard bots
## time them like a seasoned player).
func _track_pickups(me: Player, delta: float) -> void:
	_pickup_timer -= delta
	if _pickup_timer > 0.0:
		return
	_pickup_timer = 0.2
	for k: Pickup in me.arena.get("pickups"):
		var was: bool = _pickup_was.get(k.id, k.available)
		if was and not k.available and me.global_position.distance_to(k.global_position) <= HEAR:
			_pickup_due[k.id] = _time + float(Pickup.RESPAWN[k.kind])
		elif k.available:
			_pickup_due.erase(k.id)
		_pickup_was[k.id] = k.available

# --- Fighting --------------------------------------------------------------------

func _fight(me: Player, delta: float, out: Dictionary) -> void:
	var eye := me.global_position
	var to := _target.global_position - eye
	var dist := maxf(1.0, to.length())
	_choose_weapon(me, dist, out)
	# Aim: the reachable part of the target, led by its own aim lag; or a
	# barrel next to it.
	# Projectiles take time: lead the target by the flight (skill-scaled).
	var w := me.weapon
	var flight := dist / float(Weapons.def(w).speed)
	var aim_at := (_shot_point if _shootable else _target.global_position) \
		+ _vel * (float(LEAD[skill]) / float(AIM_RATE[skill]) + flight * float(LEAD[skill]))
	if w == Weapons.ROCKET:
		aim_at = _target.global_position + _vel * flight * float(LEAD[skill])  # at its feet
	var barrel := _barrel_near(me)
	if barrel != null and not _shootable:
		aim_at = barrel.global_position
	_aim_want = aim_at
	_update_trigger(delta)
	var want_dir := (aim_at - eye).angle()
	var tolerance := atan2(Player.RADIUS * 1.6, dist) + deg_to_rad(float(AIM_ERROR[skill])) * _error_scale() + 0.04
	var on_target := absf(angle_difference(me.aim, want_dir)) < tolerance
	var in_range := dist < float(FIRE_RANGE[w])
	# A launcher grenade bounces round cover: no clear line needed.
	var line := _shootable or barrel != null or w == Weapons.LAUNCHER
	if Weapons.charge(w) > 0.0:
		# The sniper holds the trigger through its charge, no bursts.
		out.fire = _react <= 0.0 and line and in_range and (on_target or me.charge > 0.0)
	else:
		out.fire = _react <= 0.0 and line and in_range and on_target and _trigger > 0.0
	if out.fire and Weapons.is_missile(w) and not _blast_clear(me, dist):
		out.fire = false  # the blast would take us too
	if w == Weapons.ROCKET and out.fire:
		if _rocket_cd > 0.0:
			out.fire = false  # one rocket at a time, each one aimed
		else:
			_rocket_cd = float(ROCKET_GAP[skill]) * _rng.randf_range(0.8, 1.2)
	out.move = _fight_move(me, to, dist, delta)
	_hold_hill(me, delta, out)
	var power := _power_goal(me)
	if power != Vector2.INF and eye.distance_to(power) < 320.0:
		out.move = _follow(me, power, delta)  # grab it mid-fight
	elif _only_pistol(me) and dist > 220.0 and not _hill_area.has_point(eye):
		var gun := _nearest_pickup(me, ["m", "s", "r", "b", "n"], float(GRAB_GUN[skill]))
		if gun != null:
			out.move = _follow(me, gun.global_position, delta)  # a real gun first
	if me.hp <= int(LOW_HP[skill]):
		# King of the Hill: no long detours off a hill it is fighting for.
		var heal := _nearest_pickup(me, ["h", "a"], 1400.0 if _hill_area == Rect2() else 600.0)
		if heal != null:
			out.move = _follow(me, heal.global_position, delta)
			if skill > EASY and dist < 320.0 and me.dash_cooldown <= 0.0 and _rng.randf() < delta * 1.5:
				out.dash = true
	_grenade_at_target(me, dist, delta, out)

func _fight_move(me: Player, to: Vector2, dist: float, delta: float) -> Vector2:
	var dir := to / dist
	_strafe_timer -= delta
	if _strafe_timer <= 0.0:
		_strafe_timer = _range(STRAFE[skill])
		if _rng.randf() < 0.75:
			_strafe = -_strafe
	var keep := clampf((dist - float(PREFERRED_RANGE[me.weapon])) / 160.0, -1.0, 1.0)
	var side := 0.5 if skill == EASY else 0.9
	var want := dir * keep + dir.orthogonal() * _strafe * side
	if not _shootable:
		# Behind a crate: circle round it for a clear line.
		want = dir * maxf(keep, 0.25) + dir.orthogonal() * _strafe
	if want.length() < 0.1:
		return Vector2.ZERO
	var move := _steer(me, want.normalized())
	if move.dot(want.normalized()) < 0.2:
		_strafe = -_strafe
		_strafe_timer = _range(STRAFE[skill])
	return move * (0.8 if skill == EASY else 1.0)

## Holds the trigger in bursts (easy bots pause longer).
func _update_trigger(delta: float) -> void:
	if _trigger > 0.0:
		_trigger -= delta
		if _trigger <= 0.0:
			_trigger = -maxf(0.001, _range(PAUSE[skill]))
	else:
		_trigger += delta
		if _trigger >= 0.0:
			_trigger = _range(BURST[skill])

## The gun for this distance, loaded ones first.
func _choose_weapon(me: Player, dist: float, out: Dictionary) -> void:
	if _switch_cd > 0.0:
		return
	var order: Array
	if dist < 230.0:
		order = [Weapons.SHOTGUN, Weapons.SMG, Weapons.BURST, Weapons.PISTOL, Weapons.LAUNCHER, Weapons.RIFLE]
	elif dist < 500.0:
		if not _shootable and dist > 250.0:
			order = [Weapons.LAUNCHER, Weapons.ROCKET, Weapons.BURST, Weapons.SMG, Weapons.PISTOL]
		elif dist > 340.0:
			order = [Weapons.ROCKET, Weapons.BURST, Weapons.SMG, Weapons.RIFLE, Weapons.LAUNCHER, Weapons.PISTOL, Weapons.SHOTGUN]
		else:
			order = [Weapons.ROCKET, Weapons.SMG, Weapons.SHOTGUN, Weapons.BURST, Weapons.LAUNCHER, Weapons.RIFLE, Weapons.PISTOL]
	elif dist < 720.0:
		order = [Weapons.RIFLE, Weapons.ROCKET, Weapons.BURST, Weapons.SMG, Weapons.PISTOL]
	else:
		order = [Weapons.RIFLE, Weapons.ROCKET, Weapons.BURST, Weapons.PISTOL, Weapons.SMG]
	var cur := me.weapon
	if cur != Weapons.PISTOL and me.clip[cur] <= 0 and me.ammo[cur] != 0 and order.has(cur) \
			and (not order.has(Weapons.PISTOL) or order.find(cur) < order.find(Weapons.PISTOL)):
		# Its magazine is changing (auto reload): a real gun is worth the wait
		# more than the pistol.
		if not me.reloading():
			out.reload = true
		return
	var pick := -1
	for w: int in order:
		if me.clip[w] > 0:
			pick = w
			break
	if pick < 0:
		for w: int in order:
			if me.owns(w):
				pick = w
				break
	if pick >= 0 and pick != me.weapon and not (me.clip[me.weapon] > 0 and me.clip[pick] <= 0):
		out.slot = pick
		_switch_cd = float(SWITCH_DELAY[skill])

## A rocket or launcher grenade fired now would burst far enough away: the
## target is out of the blast and no wall or crate stands close in front.
func _blast_clear(me: Player, dist: float) -> bool:
	var safe := float(Weapons.def(me.weapon).radius) + Player.RADIUS + 30.0
	if dist < safe:
		return false
	var eye := me.global_position
	var ahead := eye + Vector2.RIGHT.rotated(me.aim) * safe
	var space := me.get_world_2d().direct_space_state
	return space.intersect_ray(PhysicsRayQueryParameters2D.create(eye, ahead, SHOOT_MASK)).is_empty()

## A standing barrel by the target, clear to shoot from here and far enough
## from us (checked a few times a second).
func _barrel_near(me: Player) -> Prop:
	if skill == EASY:
		return null
	if _barrel_timer > 0.0:
		return _barrel if _barrel != null and _barrel.alive else null
	_barrel_timer = 0.25
	_barrel = null
	var eye := me.global_position
	var space := me.get_world_2d().direct_space_state
	for pr: Prop in me.arena.get("props"):
		if pr.kind != Prop.BARREL or not pr.alive:
			continue
		if pr.global_position.distance_to(_target.global_position) > 120.0 or eye.distance_to(pr.global_position) < 280.0:
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters2D.create(eye, pr.global_position, SHOOT_MASK))
		if not hit.is_empty() and hit.collider == pr:
			_barrel = pr
			break
	return _barrel

## Grenades at targets in grenade range, mostly at ones behind cover.
func _grenade_at_target(me: Player, dist: float, delta: float, out: Dictionary) -> void:
	if me.grenades <= 0 or _throw_cd > 0.0 or _react > 0.0 or dist < 220.0 or dist > 600.0:
		return
	var rate := float(GRENADE_RATE[skill]) * (1.0 if not _shootable else 0.35)
	if _rng.randf() >= rate * delta:
		return
	var at := _target.global_position + _vel * (0.5 if skill == HARD else 0.2)
	_throw(me, at, out)

## Throws at `at` (with the skill's error) if the way there is clear.
func _throw(me: Player, at: Vector2, out: Dictionary) -> bool:
	var eye := me.global_position
	at += Vector2.RIGHT.rotated(_rng.randf() * TAU) * _rng.randf() * float(THROW_ERROR[skill])
	var dist := eye.distance_to(at)
	if dist < 220.0:
		return false
	var space := me.get_world_2d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters2D.create(eye, at, SHOOT_MASK))
	if not hit.is_empty() and eye.distance_to(hit.position) < minf(dist - 110.0, dist * 0.75):
		return false  # it would bounce back at us
	out.grenade = true
	out.fire = false
	out.aim = at
	_throw_cd = _rng.randf_range(2.5, 5.0)
	return true

# --- Roaming -------------------------------------------------------------------

func _roam(me: Player, delta: float, out: Dictionary) -> void:
	var eye := me.global_position
	var look := Vector2.INF
	var goal: Vector2
	var lost := _time - _last_seen
	var errand := _urgent_pickup(me)
	var power := _power_goal(me)
	var hill := _hill_spot(me)
	if errand != null and hill != Vector2.INF and me.hp > int(LOW_HP[skill]) \
			and eye.distance_to(errand.global_position) > eye.distance_to(hill):
		errand = null  # King of the Hill: a gun on the way, not a detour
	if errand != null:
		goal = errand.global_position  # patch up or arm up before hunting anyone
	elif hill != Vector2.INF:
		goal = hill  # King of the Hill: the zone first, watching where enemies were
		if _target != null and lost < MEMORY and _target.alive:
			look = _seen_pos
		elif _threat != Vector2.INF and _time - _threat_time < 2.5:
			look = _threat
	elif power != Vector2.INF:
		goal = power  # a power-up or the rocket launcher is (about to be) up
	elif _target != null and lost < MEMORY and _target.alive:
		# Hunt: where it was last seen, a little further along its way.
		goal = _seen_pos + _seen_vel * clampf(lost, 0.0, 0.8)
		look = _seen_pos
		if eye.distance_to(goal) < 50.0:
			_last_seen = -100.0
		if lost > 0.3 and lost < 1.5 and me.grenades > 0 and _throw_cd <= 0.0 \
				and _rng.randf() < float(GRENADE_RATE[skill]) * 0.8 * delta:
			_throw(me, _seen_pos + _seen_vel * 0.5, out)
	elif _threat != Vector2.INF and _time - _threat_time < 2.5:
		goal = _threat  # shot from out of sight: go and see
		look = _threat
	else:
		var heard := _heard(me)
		if heard != Vector2.INF:
			goal = heard
			look = heard
		else:
			goal = _wander_goal(me)
	var move := _follow(me, goal, delta)
	out.move = move
	if out.grenade:
		return
	if look != Vector2.INF:
		_aim_want = look
	elif move.length() > 0.1:
		_aim_want = eye + move.normalized() * 300.0
	_roam_weapons(me, out)

## Reload what needs it, then carry the best all-round gun.
func _roam_weapons(me: Player, out: Dictionary) -> void:
	if _time - _last_seen < 0.6 or me.reloading():
		return
	var w := me.weapon
	if me.clip[w] < int(Weapons.def(w).mag) / 2 and me.ammo[w] != 0:
		out.reload = true
		return
	if _switch_cd > 0.0 or _time - _last_seen < 1.5:
		return
	for other in range(Weapons.COUNT):
		if other != w and me.owns(other) and me.ammo[other] != 0 and me.clip[other] < int(Weapons.def(other).mag) / 2:
			out.slot = other
			_switch_cd = float(SWITCH_DELAY[skill])
			return
	for best: int in [Weapons.ROCKET, Weapons.BURST, Weapons.SMG, Weapons.RIFLE, Weapons.SHOTGUN, Weapons.LAUNCHER,
			Weapons.PISTOL]:
		if me.clip[best] > 0:
			if best != w:
				out.slot = best
				_switch_cd = float(SWITCH_DELAY[skill])
			return

## The current errand: a pickup it wants, a timed one coming back (hard), or
## a hot spot to sweep.
func _wander_goal(me: Player) -> Vector2:
	var eye := me.global_position
	var pickups: Array = me.arena.get("pickups")
	var reached := eye.distance_to(_goal) < 40.0
	if _goal_pickup >= 0 and _goal_pickup < pickups.size():
		var k: Pickup = pickups[_goal_pickup]
		var due := _due_in(k)
		if not k.available and due > 6.0:
			_goal_timer = 0.0  # someone took it
		elif reached and not k.available and due < 6.0:
			_goal_timer = maxf(_goal_timer, 0.5)  # wait for it to come back
		elif reached:
			_goal_timer = 0.0
	elif reached:
		_goal_timer = 0.0
	if _goal_timer <= 0.0:
		_pick_goal(me)
	return _goal

## Seconds until a pickup comes back (INF when unknown or not tracked).
func _due_in(k: Pickup) -> float:
	if k.available:
		return 0.0
	if skill == HARD and _pickup_due.has(k.id):
		var left := float(_pickup_due[k.id]) - _time
		if left > -1.5:
			return left
		_pickup_due.erase(k.id)  # it came back and went again unseen
	return INF

func _pick_goal(me: Player) -> void:
	var eye := me.global_position
	var best_score := -1.0
	_goal_pickup = -1
	_goal = eye
	for k: Pickup in me.arena.get("pickups"):
		var want := _want(me, k.kind)
		if want <= 0.0:
			continue
		var d := eye.distance_to(k.global_position)
		# Hard bots set off for a timed pickup so they arrive as it returns.
		if _due_in(k) > d / Player.SPEED + 2.5:
			continue
		var score := want * 1000.0 / (d + 250.0) * _rng.randf_range(0.7, 1.3)
		if score > best_score:
			best_score = score
			_goal = k.global_position
			_goal_pickup = k.id
	for i in range(3):
		var spot := _hot_spot(me)
		var score := 0.3 * 1000.0 / (eye.distance_to(spot) + 250.0) * _rng.randf_range(0.5, 1.5)
		if score > best_score and eye.distance_to(spot) > 200.0:
			best_score = score
			_goal = spot
			_goal_pickup = -1
	var mate := _teammate_spot(me)
	if mate != Vector2.INF and eye.distance_to(mate) > 220.0:
		var score := 1000.0 / (eye.distance_to(mate) + 250.0) * _rng.randf_range(0.6, 1.4)
		if score > best_score:
			_goal = mate
			_goal_pickup = -1
	_goal_timer = _rng.randf_range(6.0, 11.0)

## How much it wants a pickup kind right now (0 = not at all).
func _want(me: Player, kind: String) -> float:
	var modes := _modes(me)
	if modes != null and not modes.allows_pickup(kind):
		return 0.0  # Gun Game: guns stay on the floor
	match kind:
		"h":
			if me.hp >= Player.MAX_HP:
				return 0.0
			return 3.0 if me.hp <= int(LOW_HP[skill]) else (1.0 - me.hp / float(Player.MAX_HP)) * 2.0
		"a":
			return (1.0 - me.armor / float(Player.MAX_ARMOR)) * 1.0
		"g":
			return 0.5 * (Weapons.GRENADE_MAX - me.grenades)
	if not Pickup.WEAPON.has(kind):
		return 0.0
	var w: int = Pickup.WEAPON[kind]
	if not me.owns(w):
		return 2.5 if _only_pistol(me) else 1.0
	var cap := int(Weapons.def(w).max)
	if me.ammo[w] < 0 or me.ammo[w] >= cap:
		return 0.0
	return 0.4 * (1.0 - me.ammo[w] / float(cap))

func _only_pistol(me: Player) -> bool:
	for w in range(Weapons.COUNT):
		if w != Weapons.PISTOL and me.owns(w):
			return false
	return true

## A spot worth sweeping: spawns, pickup pads, the middle.
func _hot_spot(me: Player) -> Vector2:
	var map: MapData = me.arena.get("map")
	var pickups: Array = me.arena.get("pickups")
	var roll := _rng.randf()
	if roll < 0.2:
		return map.pixel_size() / 2.0
	if roll < 0.6 and not pickups.is_empty():
		return (pickups[_rng.randi() % pickups.size()] as Pickup).global_position
	if map.spawns.is_empty():
		return map.pixel_size() / 2.0
	return map.spawns[_rng.randi() % map.spawns.size()]

## Health when low, a real gun when it only has the pistol (if one is near).
func _urgent_pickup(me: Player) -> Pickup:
	if me.hp <= int(LOW_HP[skill]):
		var heal := _nearest_pickup(me, ["h", "a"], 1600.0)
		if heal != null:
			return heal
	if _only_pistol(me):
		return _nearest_pickup(me, ["m", "s", "r", "b", "n"], 1800.0)
	return null

## Where a power-up or the rocket launcher is worth going now: on its pad
## and near enough (easy bots only when close), or (hard bots) about to
## spawn by the time it gets there. INF when none.
func _power_goal(me: Player) -> Vector2:
	var arsenal: Arsenal = me.arena.get("arsenal")
	if arsenal == null or not me.arena.call("match_running"):
		return Vector2.INF
	var pu := arsenal.powerups
	var eye := me.global_position
	var best := Vector2.INF
	var best_score := 0.0
	for slot: int in [Powerups.SLOT_WEAPON, Powerups.SLOT_POWERUP]:
		var pos := pu.pad_position(slot)
		if pos == Vector2.INF:
			continue
		if slot == Powerups.SLOT_WEAPON and me.clip[Weapons.ROCKET] > 0:
			continue
		if slot == Powerups.SLOT_POWERUP and pu.kind_of(me.id) >= 0:
			continue
		var d := eye.distance_to(pos)
		var eta := pu.eta(slot)
		var reach := 900.0 if skill == EASY else 2400.0
		if eta < 0.0 or d > reach:
			continue
		if eta > 0.0 and eta > d / Player.SPEED + float(POWER_EARLY[skill]):
			continue
		var score := float(POWER_WANT[skill]) * 1000.0 / (d + 250.0)
		if score > best_score:
			best_score = score
			best = pos
	return best

func _nearest_pickup(me: Player, kinds: Array, max_d: float) -> Pickup:
	var best: Pickup = null
	var best_d := max_d
	for k: Pickup in me.arena.get("pickups"):
		if k.available and kinds.has(k.kind) and _want(me, k.kind) > 0.0:
			var d := me.global_position.distance_to(k.global_position)
			if d < best_d:
				best_d = d
				best = k
	return best

# --- Game modes ------------------------------------------------------------------

func _modes(me: Player) -> ModeView:
	return me.arena.get("modes") as ModeView

func _ally(me: Player, p: Player) -> bool:
	return _ally_id(me, p.id)

func _ally_id(me: Player, pid: int) -> bool:
	var modes := _modes(me)
	return modes != null and modes.allies(me.id, pid)

## King of the Hill: a spot inside the live zone (a new one every few
## seconds, so it keeps moving on it); INF in other modes.
func _hill_spot(me: Player) -> Vector2:
	var modes := _modes(me)
	var r := modes.hill_rect() if modes != null else Rect2()
	if r.has_area() and not r.has_point(me.global_position) and modes.hill_move_in() < float(HILL_AHEAD[skill]):
		var ahead := modes.next_rect()
		if ahead.has_area():
			r = ahead  # be there when it goes live
	if not r.has_area():
		_hill_area = Rect2()
		return Vector2.INF
	if r != _hill_area or _time > _hill_until or _hill_goal == Vector2.INF:
		_hill_area = r
		_hill_until = _time + _rng.randf_range(1.5, 3.5)
		var nav: BotNav = me.arena.call("bot_nav")
		var inner := r.grow(-24.0)
		_hill_goal = r.get_center()
		for _i in range(6):
			var spot := inner.position + Vector2(_rng.randf() * inner.size.x, _rng.randf() * inner.size.y)
			if nav.walkable(BotNav.tile_of(spot)):
				_hill_goal = spot
				break
	return _hill_goal

## While fighting in King of the Hill: off the hill, fight on the way to it;
## on it, keep strafing without stepping off.
func _hold_hill(me: Player, delta: float, out: Dictionary) -> void:
	var spot := _hill_spot(me)
	if spot == Vector2.INF:
		return
	var eye := me.global_position
	if not _hill_area.has_point(eye):
		out.move = _follow(me, spot, delta)
	elif not _hill_area.grow(-16.0).has_point(eye + (out.move as Vector2) * 48.0):
		out.move = _steer(me, (spot - eye).normalized())

## Team Deathmatch: a spot next to a teammate it can see (it drifts toward
## its team between fights); INF without one.
func _teammate_spot(me: Player) -> Vector2:
	var modes := _modes(me)
	if modes == null or modes.team_of(me.id) == GameMode.NO_TEAM:
		return Vector2.INF
	var mates: Array[Player] = []
	for p: Player in me.arena.call("all_players"):
		if p != me and p.alive and not p.host_hidden and modes.allies(me.id, p.id):
			mates.append(p)
	if mates.is_empty():
		return Vector2.INF
	var mate := mates[_rng.randi() % mates.size()]
	return mate.global_position + Vector2.RIGHT.rotated(_rng.randf() * TAU) * 110.0

# --- Moving ----------------------------------------------------------------------

## Direction along a grid path to `goal`, re-planned now and then, cutting
## corners only where the body fits, with unstick moves.
func _follow(me: Player, goal: Vector2, delta: float) -> Vector2:
	var eye := me.global_position
	_repath -= delta
	# Re-plan now and then (props break and come back), and for a goal that
	# moved, at most a few times a second.
	var moved_goal := goal.distance_to(_path_goal) > 48.0
	var stale := _time - _followed > 0.25
	_followed = _time
	if _path.is_empty() or stale or _repath <= 0.0 or (moved_goal and _repath < 0.9):
		var nav: BotNav = me.arena.call("bot_nav")
		_path = nav.find_path(eye, goal, me.arena.get("props"))
		_path_goal = goal
		_repath = _rng.randf_range(1.1, 1.5)
		_smooth = 0.0
		# The path starts at our own tile's centre: skip it once past it.
		_path_i = 0
		if _path.size() > 1 and eye.distance_to(_path[1]) <= _path[0].distance_to(_path[1]):
			_path_i = 1
	if _path.is_empty():
		return _unstick(me, _steer(me, (goal - eye).normalized()), delta)
	while _path_i < _path.size() - 1 and eye.distance_to(_path[_path_i]) < WAYPOINT_REACH:
		_path_i += 1
	_smooth -= delta
	if _smooth <= 0.0:
		_smooth = 0.12
		var space := me.get_world_2d().direct_space_state
		for j in range(mini(_path.size() - 1, _path_i + 4), _path_i, -1):
			if _free_motion(space, eye, _path[j] - eye):
				_path_i = j
				break
	var to := _path[_path_i] - eye
	if _path_i == _path.size() - 1 and to.length() < 10.0:
		return Vector2.ZERO
	var speed := 1.0 if _path_i < _path.size() - 1 else clampf(to.length() / 40.0, 0.3, 1.0)
	return _unstick(me, to.normalized(), delta) * speed

## True when the body can move straight by `motion` (walls and props).
func _free_motion(space: PhysicsDirectSpaceState2D, from: Vector2, motion: Vector2) -> bool:
	_cast.transform = Transform2D(0.0, from)
	_cast.motion = motion
	var r := space.cast_motion(_cast)
	return r.size() > 0 and r[0] >= 1.0

## Feelers: the closest direction to `desired` with room to move.
func _steer(me: Player, desired: Vector2) -> Vector2:
	if desired.length() < 0.1:
		return Vector2.ZERO
	var space := me.get_world_2d().direct_space_state
	for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6]:
		var d := desired.rotated(turn)
		if _free_motion(space, me.global_position, d * 44.0):
			return d
	return Vector2.ZERO

## Twice a second: if it kept wanting to move one way but barely did,
## re-plan and step aside; after a few tries give up on the errand.
func _unstick(me: Player, dir: Vector2, delta: float) -> Vector2:
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = 0.5
		var moved := me.global_position.distance_to(_check_pos)
		var steady := _last_move.length() > 0.5 and _check_dir.dot(_last_move.normalized()) > 0.7
		_check_pos = me.global_position
		_check_dir = _last_move.normalized()
		if steady and moved < 30.0:
			_stuck += 1
			stuck_moves += 1
			_repath = 0.0
			_sidestep = dir.orthogonal() * (1.0 if _rng.randf() < 0.5 else -1.0)
			_sidestep_time = 0.35
			if _stuck >= 3:
				_stuck = 0
				stuck_give_ups += 1
				_goal_timer = 0.0
				_noise_goal = Vector2.INF
				_last_seen = -100.0
		else:
			_stuck = 0
	if _sidestep_time > 0.0:
		_sidestep_time -= delta
		return (dir + _sidestep).normalized()
	return dir

## A dash aside from where the shot came from (normal and hard bots).
func _dodge_dash(me: Player, out: Dictionary) -> void:
	_dodge = false
	if skill == EASY or me.dash_cooldown > 0.0:
		return
	var from := _target.global_position if _visible else _threat
	var away := Vector2.RIGHT.rotated(_rng.randf() * TAU)
	if from != Vector2.INF:
		away = (me.global_position - from).normalized().orthogonal() * (1.0 if _rng.randf() < 0.5 else -1.0)
	var dir := _steer(me, away)
	if dir != Vector2.ZERO:
		out.move = dir
		out.dash = true

## Runs from live grenades close by (dashing when skilled and very close).
func _avoid_grenades(me: Player, out: Dictionary) -> void:
	var eye := me.global_position
	var layer: Node = me.arena.get("grenade_layer")
	var space := me.get_world_2d().direct_space_state
	for g: Node in layer.get_children():
		var gr := g as Grenade
		if gr == null or gr.exploded or gr.age < float(GRENADE_NOTICE[skill]):
			continue
		var d := eye.distance_to(gr.global_position)
		if d > Weapons.GRENADE_RADIUS + 60.0:
			continue
		if not space.intersect_ray(PhysicsRayQueryParameters2D.create(gr.global_position, eye, SIGHT_MASK)).is_empty():
			continue  # a wall shields us
		var away := (eye - gr.global_position).normalized() if d > 1.0 else Vector2.RIGHT.rotated(_rng.randf() * TAU)
		var dir := _steer(me, away)
		if dir == Vector2.ZERO:
			dir = _steer(me, away.orthogonal())
		out.move = dir
		if skill > EASY and d < 150.0 and me.dash_cooldown <= 0.0 and dir != Vector2.ZERO:
			out.dash = true
		return

## Rockets and launcher grenades coming its way: a sideways dash (normal and
## hard bots, decided once per missile), or running from a grenade nearby.
func _avoid_missiles(me: Player, out: Dictionary) -> void:
	if skill == EASY:
		return
	var arsenal: Arsenal = me.arena.get("arsenal")
	if arsenal == null:
		return
	var eye := me.global_position
	for m: Missile in arsenal.missiles():
		if (m.shooter == me.id and m.weapon == Weapons.ROCKET) or _ally_id(me, m.shooter):
			continue  # teammates' blasts spare us
		var radius := float(Weapons.def(m.weapon).radius)
		var to := eye - m.position
		var v := m.velocity
		var speed := v.length()
		var danger := false
		var side := Vector2.ZERO
		if m.weapon == Weapons.ROCKET and speed > 1.0:
			var dir := v / speed
			var along := to.dot(dir)
			var off := to.cross(dir)
			danger = along > 0.0 and along / speed < 0.55 and absf(off) < radius * 0.8
			# Away from the line, on the side it already is.
			var sgn := signf(off) if absf(off) > 1.0 else (1.0 if _rng.randf() < 0.5 else -1.0)
			side = dir.orthogonal() * sgn
		elif m.weapon == Weapons.LAUNCHER:
			danger = to.length() < radius + 40.0
			side = to.normalized() if to.length() > 1.0 else Vector2.RIGHT.rotated(_rng.randf() * TAU)
		if not danger or m.age < float(REACTION[skill]):
			continue  # nobody sidesteps a shot before they could have seen it
		var key := m.get_instance_id()
		if not _dodged.has(key):
			_dodged[key] = _rng.randf() < float(MISSILE_DODGE[skill])
			if _dodged.size() > 32:
				_dodged.erase(_dodged.keys()[0])
		var dir2 := _steer(me, side)
		if dir2 == Vector2.ZERO:
			dir2 = _steer(me, -side)
		if dir2 == Vector2.ZERO:
			return
		out.move = dir2
		if _dodged[key] and me.dash_cooldown <= 0.0:
			out.dash = true
		return

## Hard bots now and then dash just as a bullet arrives, so their dash
## i-frames take it.
func _iframe_dash(me: Player, out: Dictionary) -> void:
	if IFRAME_DODGE[skill] <= 0.0 or me.dash_cooldown > 0.0 or _bullet_cd > 0.0 or out.dash:
		return
	var arsenal: Arsenal = me.arena.get("arsenal")
	if arsenal == null:
		return
	var t := arsenal.projectiles.threat(me, Player.RADIUS + 6.0, 0.12)
	if t.is_empty():
		return
	_bullet_cd = 0.5
	if _rng.randf() >= float(IFRAME_DODGE[skill]):
		return
	var dir: Vector2 = t[1]
	var aside := _steer(me, dir.orthogonal() * (1.0 if _rng.randf() < 0.5 else -1.0))
	if aside != Vector2.ZERO:
		out.move = aside
		out.dash = true

# --- Aim -------------------------------------------------------------------------

## Error share left after tracking for a while (more when hurt or when the
## target moves fast).
func _error_scale() -> float:
	var floor_k := float(AIM_FLOOR[skill])
	var k := floor_k + (1.0 - floor_k) * exp(-_track / float(AIM_SETTLE[skill]))
	if _flinch > 0.0:
		k += 0.5
	k += 0.25 * clampf(_vel.length() / Player.SPEED, 0.0, 1.0) * (0.5 if skill == HARD else 1.0)
	return k

## Moves the aim smoothly towards what it wants to look at, plus a wandering
## error (a throw aims directly).
func _apply_aim(me: Player, delta: float, out: Dictionary) -> void:
	if out.grenade:
		_aim_point = out.aim
		return
	var eye := me.global_position
	var rate := float(AIM_RATE[skill]) if _visible else 5.0
	_aim_point = _aim_point.lerp(_aim_want, 1.0 - exp(-rate * delta))
	_err_timer -= delta
	if _err_timer <= 0.0:
		_err_timer = _rng.randf_range(0.15, 0.35)
		_err_goal = _rng.randf_range(-1.0, 1.0)
	_err = lerpf(_err, _err_goal, 1.0 - exp(-6.0 * delta))
	var v := _aim_point - eye
	if v.length() < 60.0:
		v = (v.normalized() if v.length() > 0.01 else Vector2.RIGHT.rotated(me.aim)) * 60.0
	var amp := deg_to_rad(float(AIM_ERROR[skill])) * _error_scale() if _visible else 0.0
	out.aim = eye + v.rotated(_err * amp)
