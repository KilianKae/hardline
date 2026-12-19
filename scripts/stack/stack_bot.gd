class_name StackBot
extends RefCounted
## An AI builder on its own tower. It works the piece with the same steps,
## turns and soft drop a player has. For each new piece it reads the top of
## its tower with rays, tries every turn and every half-cell position, drops
## each one onto that surface on paper and scores where it would rest:
## low, flat, fully supported, centred over what holds it, no gaps under it
## and nothing hanging off the base. Then it turns, slides and drops there,
## easing off the soft drop just above the landing so the piece sets down
## gently. With a hex ready it waits a moment and sends it at the leader.
## Skill sets its reaction time, how often it picks a worse spot and how
## much it soft-drops.

const REACT := [0.2, 0.11, 0.06]
const SLIP := [0.3, 0.12, 0.03]
const DROP_ABOVE := [99.0, 3.2, 2.4]
const CURSE_WAIT := [Vector2(2.0, 6.0), Vector2(0.8, 3.0), Vector2(0.3, 1.2)]
const NAMES := ["Mortar", "Plinth", "Corbel", "Lintel", "Keystone", "Buttress", "Gable", "Cornice"]
const SAMPLE := 0.25
const SPAN := 8.0
const OFFSET := 0.125

var tower: StackTower
var skill := 1
var _rng := RandomNumberGenerator.new()
var _think := 0.0
var _plan_n := -1
var _replan := 0.0
var _plan_falls := 0
var _target_x := 0.0
var _target_turns := 0
var _turns_done := 0
var _land_y := 0.0
var _curse_wait := -1.0
## The last plan's score (tests).
var last_score := 0.0

func _init(p_tower: StackTower, p_skill := 1, p_seed := 7) -> void:
	tower = p_tower
	skill = clampi(p_skill, 0, 2)
	_rng.seed = p_seed

static func bot_name(i: int) -> String:
	return NAMES[posmod(i, NAMES.size())]

## Sets the tower's inputs for this tick.
func drive(dt: float) -> void:
	tower.in_drop = false
	var a := tower.active
	if a == null:
		_plan_n = -1
		return
	if a.n != _plan_n:
		_plan_n = a.n
		_turns_done = 0
		_plan()
		_think = _rng.randf_range(0.5, 1.0) * REACT[skill]
		_replan = 1.0
	# Something fell since the plan: look again once the tower has calmed.
	if tower.falls != _plan_falls and _replan > 0.4:
		_replan = 0.4
	if tower.falls != _plan_falls:
		_replan -= dt
		if _replan <= 0.0 and _turns_done >= _target_turns:
			var keep := _turns_done
			_plan(true)
			_turns_done = keep
	_think -= dt
	var pos := tower.active_cells()
	var aligned := _turns_done >= _target_turns and absf(pos.x - _target_x) < 0.01
	if aligned:
		# Soft drop down to just above the landing, then let it settle in.
		var bottom := _bottom_y(a, pos)
		tower.in_drop = bottom - _land_y > DROP_ABOVE[skill]
		return
	if _think > 0.0:
		return
	_think = REACT[skill] * _rng.randf_range(0.6, 1.3)
	if _turns_done < _target_turns:
		tower.in_turn = 1
		_turns_done += 1
	elif pos.x < _target_x - 0.01:
		tower.in_move = 1
	elif pos.x > _target_x + 0.01:
		tower.in_move = -1

## Whether to send a ready hex now (called while one is ready).
func wants_curse(dt: float) -> bool:
	if _curse_wait < 0.0:
		var w: Vector2 = CURSE_WAIT[skill]
		_curse_wait = _rng.randf_range(w.x, w.y)
	_curse_wait -= dt
	if _curse_wait <= 0.0:
		_curse_wait = -1.0
		return true
	return false

func _bottom_y(a: StackTower.Piece, pos: Vector2) -> float:
	var low := INF
	for c in StackPieces.corners(a.kind, pos, tower.active_angle(), a.flags):
		low = minf(low, c.y)
	return low

# --- Planning ------------------------------------------------------------------------

## The tower's surface, one sample every SAMPLE cells across ±SPAN, off the
## half-cell grid (a ray down a seam between two cells would miss both).
func read_surface() -> PackedFloat32Array:
	var s := PackedFloat32Array()
	var from := tower.height + 12.0
	var x := -SPAN + OFFSET
	while x <= SPAN:
		s.append(tower.surface_at(x, from))
		x += SAMPLE
	return s

func _plan(keep_turns := false) -> void:
	var a := tower.active
	_plan_falls = tower.falls
	_replan = 1.0
	var surf := read_surface()
	var cands: Array = []
	var turns := StackPieces.distinct_turns(a.kind)
	var base_angle := tower.active_angle()
	for r in range(turns):
		if keep_turns and r != _target_turns - _turns_done:
			continue
		var ang := base_angle - r * PI * 0.5
		var x := -6.0
		while x <= 6.001:
			var sc := score(a.kind, a.flags, x, ang, surf)
			if sc[0] > -INF:
				cands.append([sc[0], x, r, sc[1]])
			x += StackTower.STEP
	if cands.is_empty():
		_target_x = 0.0
		_target_turns = _turns_done
		return
	cands.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) > float(q[0]))
	var pick: Array = cands[0]
	if _rng.randf() < SLIP[skill] and cands.size() > 2:
		pick = cands[_rng.randi_range(1, mini(4, cands.size() - 1))]
	last_score = float(pick[0])
	_target_x = float(pick[1])
	_target_turns = _turns_done + int(pick[2])
	_land_y = float(pick[3])

static func _surface_under(surf: PackedFloat32Array, x0: float, x1: float) -> float:
	var hi := -INF
	var i0 := int(ceil((x0 + SPAN - OFFSET) / SAMPLE))
	var i1 := int(floor((x1 + SPAN - OFFSET) / SAMPLE))
	for i in range(maxi(0, i0), mini(surf.size() - 1, i1) + 1):
		hi = maxf(hi, surf[i])
	return hi

## [score, landing bottom y] for the piece at x turned to `ang`, dropped onto
## the surface (score -INF where it would rest on nothing).
static func score(kind: int, flags: int, x: float, ang: float, surf: PackedFloat32Array) -> Array:
	var s := StackPieces.scale_for(flags)
	var h := 0.5 * s
	var cells := StackPieces.world_cells(kind, Vector2(x, 0.0), ang, flags)
	# Drop: the piece rests where its first cell meets the surface.
	var lift := -INF
	var under := PackedFloat32Array()
	for c in cells:
		var su := _surface_under(surf, c.x - h + 0.05, c.x + h - 0.05)
		under.append(su)
		if su > -INF:
			lift = maxf(lift, su - (c.y - h))
	if lift == -INF:
		return [-INF, 0.0]
	var top := -INF
	var bottom := INF
	var supported := 0
	var gaps := 0.0
	var overhang := 0
	var sup_lo := INF
	var sup_hi := -INF
	var com := 0.0
	var rest_heights := PackedFloat32Array()
	for i in range(cells.size()):
		var c := cells[i] + Vector2(0, lift)
		top = maxf(top, c.y + h)
		bottom = minf(bottom, c.y - h)
		com += c.x
		# Covered from below by its own piece?
		var own_below := false
		for j in range(cells.size()):
			if j != i and absf(cells[j].x - cells[i].x) < 0.1 and cells[j].y < cells[i].y - 0.1:
				own_below = true
		if own_below:
			continue
		var su := under[i]
		if su == -INF or su < -0.5:
			overhang += 1
			continue
		var gap := (c.y - h) - su
		if gap < 0.15:
			supported += 1
			rest_heights.append(su)
			# Where under this cell the surface really holds it.
			var i0 := int(ceil((c.x - h + 0.02 + SPAN - OFFSET) / SAMPLE))
			var i1 := int(floor((c.x + h - 0.02 + SPAN - OFFSET) / SAMPLE))
			for k in range(maxi(0, i0), mini(surf.size() - 1, i1) + 1):
				if surf[k] > -INF and absf((c.y - h) - surf[k]) < 0.2:
					var sx := -SPAN + OFFSET + k * SAMPLE
					sup_lo = minf(sup_lo, sx - SAMPLE * 0.5)
					sup_hi = maxf(sup_hi, sx + SAMPLE * 0.5)
		else:
			gaps += gap
	com /= cells.size()
	var sc := 0.0
	sc -= top * 1.0
	sc -= gaps * 2.2
	sc -= overhang * 2.6
	sc += supported * 0.9
	sc -= absf(com) * 0.35
	if supported == 0:
		sc -= 6.0
	elif com < sup_lo + 0.25 or com > sup_hi - 0.25:
		sc -= 14.0  # tips over its support
	else:
		# The wider the footing either side of the centre of mass, the better.
		sc += minf(com - sup_lo, sup_hi - com) * 0.4
	# A rocky seat (supports at different heights) slides.
	if rest_heights.size() >= 2:
		var lo := INF
		var hi := -INF
		for v in rest_heights:
			lo = minf(lo, v)
			hi = maxf(hi, v)
		sc -= (hi - lo) * 3.0
	# Flatness of the new top across the tower.
	sc -= _bumpiness(surf, cells, lift, h) * 0.25
	return [sc, bottom]

static func _bumpiness(surf: PackedFloat32Array, cells: PackedVector2Array, lift: float, h: float) -> float:
	var col := PackedFloat32Array()
	var x := -3.5
	while x <= 3.501:
		var v := _surface_under(surf, x - 0.2, x + 0.2)
		for c in cells:
			if absf(c.x - x) < h:
				v = maxf(v, c.y + lift + h)
		col.append(v if v > -INF else -1.0)
		x += 0.5
	var b := 0.0
	for i in range(1, col.size()):
		b += absf(col[i] - col[i - 1])
	return b
