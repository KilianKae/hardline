class_name PullBot
extends RefCounted
## A bot's hands for one turn (PullTurn intents), on the machine running
## its turn (the host). It plays like a careful person: it looks for loose
## blocks (a gap above a short block shows, if you look closely; worse
## eyes at lower skill), skips blocks whose layer would be left on one edge,
## tests the block with a slow push and backs off if it is pinched (high
## strain) or the tower moves with it, then pulls the rest of the way and
## sets the block where it evens out the tower's lean.
##
## Skill (0 easy, 1 normal, 2 hard) sets how well it reads gaps, how much
## strain and sway it puts up with, how fast and steady its hand is. The
## clock makes every bot less fussy as it runs down.

const NAMES := ["Birch", "Alder", "Rowan", "Hazel", "Aspen", "Larch", "Cedar", "Juniper", "Willow", "Spruce", "Maple", "Linden"]

var skill := 1
## 1 at a small table; less at a big one, so the others wait less (think
## times, cursor and placing shrink; the pull speeds up by half as much).
var brisk := 1.0

## How brisk bots are at a table of `seats` (1 heads-up, 0.76 at four, 0.5
## from six seats): the waiting is what makes a turn game feel long.
static func brisk_for(seats: int) -> float:
	return clampf(1.0 - 0.12 * float(seats - 2), 0.5, 1.0)
var rng := RandomNumberGenerator.new()
var _plan: Array = []
var _target := -1
var _think := 0.0
var _phase := "think"
var _tried := {}
var _moved_at_grab := PackedFloat32Array()
var _nav_cool := 0.0
var _hold := 0.0
var _wobble_seed := 0.0
var _placed_slot := -1
var _stuck := 0.0
## What it saw of the drag, for its reaction time: [time held, drag].
var _seen: Array = []
## What it tried this turn (tests read it): [block, outcome, strain, sway, pulled].
var log: Array = []

static func bot_name(n: int) -> String:
	return NAMES[posmod(n, NAMES.size())]

func _init(p_skill := 1, p_seed := 0) -> void:
	skill = clampi(p_skill, 0, 2)
	rng.seed = p_seed
	_wobble_seed = rng.randf() * 10.0

## Per skill (easy, normal, hard). Eyes: noise on reading the gap above a
## block (a gap is a pixel or two on screen, so a person mostly can't, and
## pokes instead). Reaction: how late it sees the tower move.
const EYE := [0.045, 0.03, 0.012]
const REACT := [0.4, 0.3, 0.13]
## How far the layer above may come along with the block before it lets go.
const DRAG_LIMIT := [0.28, 0.2, 0.1]

func _drag_limit(turn: PullTurn) -> float:
	return lerpf(DRAG_LIMIT[skill], 0.8, _hurry(turn))

func _hurry(turn: PullTurn) -> float:
	return clampf(1.0 - turn.time_left / 9.0, 0.0, 1.0)

func intent(turn: PullTurn, dt: float) -> Dictionary:
	_nav_cool -= dt
	match turn.stage:
		PullTurn.Stage.SELECT:
			return _select(turn, dt)
		PullTurn.Stage.PULL:
			return _pull(turn, dt)
		PullTurn.Stage.PLACE:
			return _place(turn, dt)
	return {}

# --- Choosing ----------------------------------------------------------------------

func _select(turn: PullTurn, dt: float) -> Dictionary:
	if _phase != "aim":
		_phase = "aim"
		# It sized the tower up while the last one settled: a short look, then go.
		_think = rng.randf_range(0.2, 0.6) * [0.8, 1.0, 1.15][skill] * brisk
		_target = _choose(turn)
	_think -= dt
	if _target < 0:
		_target = _choose(turn)
		if _target < 0:
			return {}
	# Walk the cursor there like a person would (it shows on every screen).
	if turn.sel != _target:
		if _nav_cool <= 0.0:
			# A quick sweep to the block (still visible, no slow walk-in).
			_nav_cool = rng.randf_range(0.035, 0.06)
			var step := _step_toward(turn, _target)
			if step == Vector2i.ZERO:
				return {"pick": _target}
			return {"nav": step}
		return {}
	if _think > 0.0:
		return {}
	_phase = "test"
	_moved_at_grab = turn.tower.state()
	_hold = 0.0
	_stuck = 0.0
	_seen.clear()
	return {"grab": true}

## Cursor step from the current selection toward `target`.
func _step_toward(turn: PullTurn, target: int) -> Vector2i:
	var rs := turn.rows()
	var at := Vector2i(-1, -1)
	var to := Vector2i(-1, -1)
	for r in range(rs.size()):
		var row: Array = rs[r]
		var a := row.find(turn.sel)
		if a >= 0:
			at = Vector2i(a, r)
		var b := row.find(target)
		if b >= 0:
			to = Vector2i(b, r)
	if at.x < 0 or to.x < 0:
		return Vector2i.ZERO
	if at.y != to.y:
		return Vector2i(0, 1 if to.y > at.y else -1)
	if at.x != to.x:
		return Vector2i(1 if to.x > at.x else -1, 0)
	return Vector2i.ZERO

## The block to try: best score among the candidates not tried yet.
func _choose(turn: PullTurn) -> int:
	var s := turn.tower.state()
	var layers := PullTower.layers_of(s)
	var best := -1
	var best_score := -1e9
	var n_layers := layers.size()
	for li in range(n_layers):
		var layer: PackedInt32Array = layers[li]
		for i in layer:
			if not turn.is_candidate(i) or _tried.has(i):
				continue
			var score := _score(turn, s, layers, i, li)
			if score > best_score:
				best_score = score
				best = i
	return best

func _score(turn: PullTurn, s: PackedFloat32Array, layers: Array, i: int, li: int) -> float:
	var d := turn.tower.dims
	var layer: PackedInt32Array = layers[li]
	var n_layers := layers.size()
	# Structure: what is left of the layer must still carry the one above.
	var rest: Array = []
	for j in layer:
		if j != i:
			rest.append(j)
	var ax := PullTower.along_x(PullTower.xf_of(s, i))
	var across := Vector3.BACK if ax else Vector3.RIGHT
	var score := 0.0
	var mid := _layer_mid(s, layers, li)
	if rest.size() == 0:
		score -= 500.0
	elif rest.size() == 1:
		var off := absf((PullTower.pos_of(s, int(rest[0])) - mid).dot(across))
		score -= 300.0 if off > PullTower.SLOT * 0.5 else 40.0
	# Loose: shorter than its neighbours (a gap you can see). Skill reads it better.
	var h := d[i].y
	var tallest := 0.0
	for j in rest:
		tallest = maxf(tallest, d[int(j)].y)
	var gap := tallest - h
	var eye: float = EYE[skill]
	gap += rng.randfn(0.0, eye)
	if layer.size() == 3 and gap > 0.02:
		score += 80.0 + gap * 400.0
	else:
		# Pinched: the more layers on top, the harder it holds.
		score -= 2.5 * float(n_layers - 1 - li)
	# An edge whose centre is loose carries half the layer above alone.
	if layer.size() == 3 and not _is_mid(s, i, mid, across) and skill > 0:
		for j in rest:
			if _is_mid(s, int(j), mid, across) and d[int(j)].y < h - 0.02 + rng.randfn(0.0, eye):
				score -= 150.0
	# A centre block of a full layer leaves both edges: steady.
	if layer.size() == 3 and _is_mid(s, i, mid, across):
		score += 6.0
	# Easy bots are fickle.
	score += rng.randf_range(0.0, [40.0, 12.0, 3.0][skill])
	return score

static func _is_mid(s: PackedFloat32Array, i: int, mid: Vector3, across: Vector3) -> bool:
	return absf((PullTower.pos_of(s, i) - mid).dot(across)) < PullTower.SLOT * 0.5

## The tower's middle line at a layer: the centre of the nearest full layer
## (a layer with a block gone cannot say where its middle was).
static func _layer_mid(s: PackedFloat32Array, layers: Array, li: int) -> Vector3:
	for d in range(layers.size()):
		for k in [li - d, li + d]:
			if k < 0 or k >= layers.size():
				continue
			var layer: PackedInt32Array = layers[k]
			if layer.size() == 3:
				var c := Vector3.ZERO
				for j in layer:
					c += PullTower.pos_of(s, j)
				return c / 3.0
	return Vector3.ZERO

# --- Pulling -----------------------------------------------------------------------

func _pull(turn: PullTurn, dt: float) -> Dictionary:
	var tw := turn.tower
	_hold += dt
	_seen.append([_hold, _drag(turn)])
	while _seen.size() > 1 and float(_seen[1][0]) <= _hold - REACT[skill]:
		_seen.pop_front()
	var drag: float = _seen[0][1] if float(_seen[0][0]) <= _hold - REACT[skill] else 0.0
	var strain := tw.strain
	var s := absf(tw.pull_s)
	var careful := _phase == "test"
	# Stuck: the hand is at full stretch and the block is not coming.
	if strain > 0.97 and absf(tw.pull_v) < 0.05:
		_stuck += dt
	else:
		_stuck = maxf(0.0, _stuck - dt)
	# Back off: the tower is coming with it, or it will not budge.
	if drag > _drag_limit(turn) or _stuck > [0.6, 0.9, 1.1][skill] * (1.0 - _hurry(turn) * 0.5):
		_tried[turn.sel] = true
		_phase = "think"
		log.append([turn.sel, "drag" if drag > _drag_limit(turn) else "stuck", strain, drag, s])
		return {"release": true}
	if careful and s > [0.25, 0.4, 0.55][skill]:
		_phase = "pull"
	var speed: float
	if careful:
		speed = [0.55, 0.3, 0.22][skill]
	else:
		speed = [0.85, 0.65, 0.45][skill]
		# Ease off when it fights back (easy bots only a little).
		speed *= lerpf(1.0, [0.75, 0.5, 0.5][skill], clampf(strain, 0.0, 1.0))
		# Sliding free with nothing coming along: just pull it.
		if strain < 0.15 and drag < 0.03 and s > 0.8:
			speed = 1.0
	# A brisk table pulls a little quicker too (x1.14 at four seats).
	speed /= lerpf(1.0, brisk, 0.5)
	speed = lerpf(speed, 1.0, _hurry(turn) * 0.7)
	# An unsteady hand (worse at lower skill).
	var shake: float = [0.35, 0.18, 0.07][skill]
	speed *= 1.0 + shake * sin(_hold * 7.3 + _wobble_seed) * sin(_hold * 2.1)
	return {"pull": clampf(speed, 0.0, 1.0)}

## How far the blocks resting on the held one have come along its axis
## since the bot took hold (they drag when it is pinched), relative to the
## layer under it: the whole tower swaying is not a drag.
func _drag(turn: PullTurn) -> float:
	var tw := turn.tower
	var now := tw.state()
	if _moved_at_grab.size() != now.size() or turn.sel < 0:
		return 0.0
	var y := PullTower.pos_of(_moved_at_grab, turn.sel).y
	var above := 0.0
	var n_above := 0
	var below := 0.0
	var n_below := 0
	for j in range(tw.count()):
		if j == turn.sel:
			continue
		var p0 := PullTower.pos_of(_moved_at_grab, j)
		var dy := p0.y - y
		var along := (PullTower.pos_of(now, j) - p0).dot(tw.axis)
		if dy > 0.5 and dy < 1.6:
			above = maxf(above, along) if n_above > 0 else along
			n_above += 1
		elif dy < -0.5 and dy > -1.6:
			below += along
			n_below += 1
	if n_above == 0:
		return 0.0
	return above - (below / n_below if n_below > 0 else 0.0)

# --- Placing -----------------------------------------------------------------------

func _place(turn: PullTurn, dt: float) -> Dictionary:
	if _phase != "place":
		_phase = "place"
		_think = rng.randf_range(0.3, 0.7) * brisk
		_placed_slot = _best_slot(turn)
	_think -= dt
	if turn.slot_i != _placed_slot and _nav_cool <= 0.0:
		_nav_cool = 0.1
		return {"slot": 1 if _placed_slot > turn.slot_i else -1}
	if _think <= 0.0 and turn.slot_i == _placed_slot:
		return {"drop": true}
	return {}

## The slot that pulls the tower's top back over its base (easy bots guess).
func _best_slot(turn: PullTurn) -> int:
	var n := turn.slots.size()
	if n <= 1 or skill == 0 and rng.randf() < 0.5:
		return rng.randi_range(0, maxi(0, n - 1))
	var s := turn.tower.state()
	var base := Vector3.ZERO
	var top := Vector3.ZERO
	var nb := 0
	var nt := 0
	var h := PullTower.height_of(s, turn.tower.dims)
	for i in range(turn.tower.count()):
		if i == turn.taken or PullTower.is_out(s, i):
			continue
		var p := PullTower.pos_of(s, i)
		if p.y < 3.0:
			base += p
			nb += 1
		elif p.y > h - 4.0:
			top += p
			nt += 1
	var lean := Vector3.ZERO
	if nb > 0 and nt > 0:
		lean = top / nt - base / nb
	lean.y = 0.0
	var best := n / 2
	var best_d := 1e9
	for k in range(n):
		var t: Transform3D = turn.slots[k]
		var off := t.origin - (top / maxf(1, nt))
		off.y = 0.0
		# Put weight on the side away from the lean.
		var d := (off + lean * 2.0).length()
		if d < best_d:
			best_d = d
			best = k
	return best
