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

## Seconds between a bot's looks, per skill (survival), and in a race: there
## easy bots look every 0.4 s, like a newcomer, so they are sometimes late
## lining a piece up. With that and narrower building they finish a race at
## the novice model's pace (stack_feel --profiles=idle,novice). In survival
## 0.4 s left them dying before a tower nobody touched, so it stays 0.2 there.
## (Static vars so the feel test can try others.)
static var react := [0.2, 0.11, 0.06]
static var race_react := [0.4, 0.11, 0.06]
const SLIP := [0.3, 0.12, 0.03]
## A bot's taste: a little noise on every spot's score, so two bots dealt the
## same pieces do not build the same tower.
static var taste := [2.2, 0.9, 0.3]
const DROP_ABOVE := [99.0, 3.2, 2.4]
## Race only, per skill: how much a spot's height counts against it (1: build
## low and wide) and a cost per cell for every cell out past NARROW_FROM of
## the centre. Easy bots build narrower (with `react` below, at a newcomer's
## pace), so a tower nobody touches can't outclimb them, and the novice beats
## them more often. Weighting height less too (0.7-0.85) made them too quick
## for the novice (89-94 s, about 2 races in 10).
## (Static vars, not consts, so the feel test can try other values.)
static var race_top_w := [1.0, 1.0, 1.0]
static var race_narrow := [0.25, 0.0, 0.0]
const NARROW_FROM := 1.5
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

func _react() -> float:
	return race_react[skill] if tower.mode == "race" else react[skill]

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
		_think = _rng.randf_range(0.5, 1.0) * _react()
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
	_think = _react() * _rng.randf_range(0.6, 1.3)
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
	var mass := tower_mass()
	var cands: Array = []
	var turns := StackPieces.distinct_turns(a.kind)
	var base_angle := tower.active_angle()
	for r in range(turns):
		if keep_turns and r != _target_turns - _turns_done:
			continue
		var ang := base_angle - r * PI * 0.5
		var x := -6.0
		while x <= 6.001:
			var race := tower.mode == "race"
			var sc := score(a.kind, a.flags, x, ang, surf, mass, race_top_w[skill] if race else 1.0, race_narrow[skill] if race else 0.0)
			if sc[0] > -INF:
				cands.append([float(sc[0]) + _rng.randf_range(-1.0, 1.0) * taste[skill], x, r, sc[1]])
			x += StackTower.STEP
	if cands.is_empty():
		_target_x = 0.0
		_target_turns = _turns_done
		return
	cands.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) > float(q[0]))
	# Check the best few with a real drop: the samples are a quarter cell
	# apart, so a neighbour poking a hair over the edge would snag the piece
	# high on its corner. Spots where the real landing differs are dropped.
	var good: Array = []
	var from_y := tower.height + 12.0
	for c in cands:
		if good.size() >= 5 or (good.size() > 0 and float(c[0]) < float(good[0][0]) - 2.5):
			break
		var ang := base_angle - int(c[2]) * PI * 0.5
		var pivot := tower.drop_pivot(float(c[1]), ang, from_y)
		if pivot == -INF:
			continue
		var low := INF
		for k in StackPieces.corners(a.kind, Vector2(float(c[1]), pivot), ang, a.flags):
			low = minf(low, k.y)
		if absf(low - float(c[3])) < 0.12:
			good.append(c)
	if good.is_empty():
		good.append(cands[0])
	var pick: Array = good[0]
	if _rng.randf() < SLIP[skill] and good.size() > 1:
		# A slip: some other spot that still looked fair.
		pick = good[_rng.randi_range(1, good.size() - 1)]
	last_score = float(pick[0])
	_target_x = float(pick[1])
	_target_turns = _turns_done + int(pick[2])
	_land_y = float(pick[3])

## The blocks on the tower now: [sum of cell x, cell count] (cells weigh the
## same; a bloated one counts its area).
func tower_mass() -> Vector2:
	var sx := 0.0
	var m := 0.0
	for p in tower.pieces:
		if p.lost:
			continue
		var k := StackPieces.scale_for(p.flags)
		for c in StackPieces.world_cells(p.kind, Vector2(p.body.position.x, -p.body.position.y) / StackTower.PX, -p.body.rotation, p.flags):
			sx += c.x * k * k
			m += k * k
	return Vector2(sx, m)

static func _surface_under(surf: PackedFloat32Array, x0: float, x1: float) -> float:
	var hi := -INF
	var i0 := int(ceil((x0 + SPAN - OFFSET) / SAMPLE))
	var i1 := int(floor((x1 + SPAN - OFFSET) / SAMPLE))
	for i in range(maxi(0, i0), mini(surf.size() - 1, i1) + 1):
		hi = maxf(hi, surf[i])
	return hi

## [score, landing bottom y] for the piece at x turned to `ang`, dropped onto
## the surface (score -INF where it would rest on nothing).
static func score(kind: int, flags: int, x: float, ang: float, surf: PackedFloat32Array, mass := Vector2.ZERO, top_w := 1.0, narrow := 0.0) -> Array:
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
	# The whole tower must stay over its plinth: lean costs, blocks out past
	# the edge cost (whatever holds them up is leaning out too).
	var edge := StackTower.BASE_W * 0.5
	var out_cells := 0
	for c in cells:
		if absf(c.x) > edge:
			out_cells += 1
	var w := s * s
	var total_com := (mass.x + com * cells.size() * w) / maxf(0.001, mass.y + cells.size() * w)
	sc -= maxf(0.0, absf(total_com) - 0.6) * 7.0
	sc -= out_cells * 1.4
	# Lying down beats standing up: a tall, narrow piece pivots on its foot.
	var lo_x := INF
	var hi_x := -INF
	for c in cells:
		lo_x = minf(lo_x, c.x - h)
		hi_x = maxf(hi_x, c.x + h)
	var tall := (top - bottom) - (hi_x - lo_x)
	if tall > 0.0:
		sc -= tall * 0.9
	sc -= top * top_w
	if narrow > 0.0:
		for c in cells:
			sc -= maxf(0.0, absf(c.x) - NARROW_FROM) * narrow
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
