class_name FrontView
extends Control
## Frontline's table: a lit battlefield (front_ground.gdshader) with four lanes, the units
## standing on it, the hand in front of it. Holds the layout, the mouse, and keeps units and
## cards in step with `game.state`; FrontSpells acts out events, FrontHud draws the rest.
## One click plays a card with nothing to choose; others open aim mode or are dragged onto
## their target, with the real outcome shown on the board before you commit.

const DRAG_START := 14.0
const GROUNDS := ["suns", "tides", "leaves", "stars"]
const GLOWS := [Color(1.35, 0.32, 0.045), Color(0.08, 0.55, 0.92), Color(0.9, 1.5, 0.35), Color(1.3, 0.85, 0.25)]
## A campaign's light by act: an evening sun, a cold moon, the crown's own glow.
const SKIES := [Color(1.0, 0.62, 0.28, 0.35), Color(0.30, 0.52, 1.0, 0.5), Color(0.62, 0.20, 0.85, 0.6)]
const LEFT := 158.0
const RIGHT := 184.0
const TOP := 52.0
const HAND_H := 168.0
const HAND_SC := 0.86
const DIVE := 0.26            # a rival's card, held up to be read, drops in the last seconds

class HandCard:
	var id := 0
	var quad: FrontQuad
	var pos := Vector2.ZERO
	var sc := HAND_SC
	var turn := 0.0
	var flip := 0.0
	var wait := 0.0

var game: Node
var fx := FrontFx.new()
var spells: FrontSpells
var hud: FrontHud
var band: FrontWarHud           # only at a campaign's table
var coach: FrontCoach          # only in the tutorial
var units := {}               # uid -> FrontUnit on screen
var line_y := 300.0
var _t := 0.0
var _line := 0.0
var _surge := 0.0
var _surge_left := 0.0
var _dying: Array[FrontUnit] = []
var _ground := ColorRect.new()
var _ground_mat := ShaderMaterial.new()
var _post := ColorRect.new()
var _post_mat := ShaderMaterial.new()
var _table := Node2D.new()
var _weather: Array = []       # 4 lanes of {back, front, kind, amount}
var _units := Node2D.new()
var _ghosts: Array[FrontQuad] = []
var _arrow := Node2D.new()
var _cards := Node2D.new()
var _hand: Array[HandCard] = []
var _held: HandCard
var _gift := {}                # {id, rect}: a drafted card on its way from the choice screen
var _flights: Array = []       # {card, from, to, t, dur, solid, mine, burn}
var _grounds := [-1, -1]
var _lane_use := Vector4.ZERO  # per lane, 0 to 1: units stand on it, its frame wakes up
var _reserve := []             # [is_own, row]: a slot kept free for a landing unit
var _seen_rival := -1
var _could_act := false
var _last_sec := -1

# Hit-test rects, in the places things settle at.
var _hand_rects: Array[Rect2] = []
var _unit_rects: Array = []    # {rect, seat, uid, row, card_id}
var _unit_pos: Dictionary = {}
var _own_row_rects: Array[Rect2] = [Rect2(), Rect2()]
var _rival_row_rects: Array[Rect2] = [Rect2(), Rect2()]
var _pass_rect := Rect2()
var _confirm_rect := Rect2()
var _swap_rect := Rect2()
var _hover_hand := -1
var hover_uid := -1
var _press_hand := -1          # card under a held mouse button
var _press_at := Vector2.ZERO
var _dragging := false
var _mouse := Vector2(-1, -1)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_ground_mat.shader = preload("res://assets/shaders/front_ground.gdshader")
	_ground.material = _ground_mat
	_mark_lanes(_ground_mat)
	_post_mat.shader = preload("res://assets/shaders/front_post.gdshader")
	_post.material = _post_mat
	for r: ColorRect in [_ground, _post]:
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ground)
	add_child(_table)
	_table.add_child(fx.under)
	_table.add_child(fx.under_add)
	for i in range(4):
		_weather.append({"back": _weather_rect(0.0), "front": _weather_rect(1.0), "kind": 0, "amount": 0.0})
		_table.add_child(_weather[i].back)
	for i in range(3):
		var g := FrontQuad.new()
		g.alpha = 0.0
		_ghosts.append(g)
		_table.add_child(g)
	_table.add_child(_units)
	for i in range(4):
		_table.add_child(_weather[i].front)
	_table.add_child(fx)
	add_child(_post)
	hud = FrontHud.new()
	hud.view = self
	hud.game = game
	add_child(hud)
	if game.coop:
		band = FrontWarHud.new()
		band.view = self
		band.game = game
		add_child(band)
	_arrow.material = additive
	_arrow.draw.connect(_draw_arrow)
	add_child(_arrow)
	add_child(_cards)
	if game.lesson != null:
		coach = FrontCoach.new()
		coach.view = self
		coach.game = game
		add_child(coach)
	add_child(hud.over)
	if band != null:
		add_child(band.over)
	spells = FrontSpells.new(self)
	if DisplayServer.get_name() != "headless":
		# Bright effects bloom; text and cards stay below 1 and stay sharp.
		var env := WorldEnvironment.new()
		var e := Environment.new()
		e.background_mode = Environment.BG_CANVAS
		e.glow_enabled = true
		e.glow_intensity = 0.75
		e.glow_bloom = 0.0
		e.glow_hdr_threshold = 1.05
		e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
		for lv in range(7):
			e.set_glow_level(lv, [0.0, 0.7, 0.9, 0.7, 0.45, 0.2, 0.0][lv])
		env.environment = e
		add_child(env)
		get_viewport().use_hdr_2d = true
	FrontFaces.bake(self)

func _exit_tree() -> void:
	get_viewport().use_hdr_2d = false

func _weather_rect(front: float) -> ColorRect:
	var r := ColorRect.new()
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/front_weather.gdshader")
	m.set_shader_parameter("front", front)
	r.material = m
	r.visible = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

# --- Places ------------------------------------------------------------------------------

func row_rect(is_own: bool, row: int) -> Rect2:
	return _own_row_rects[clampi(row, 0, 1)] if is_own else _rival_row_rects[clampi(row, 0, 1)]

func row_center(is_own: bool, row: int) -> Vector2:
	var r := row_rect(is_own, row)
	return Vector2(r.get_center().x + 20.0, r.get_center().y) if r.size.x > 0 else size * 0.5

func unit_pos_or_row(uid: int, is_own: bool, row: int) -> Vector2:
	return _unit_pos.get(uid, row_center(is_own, row))

func hand_card_center(idx: int) -> Vector2:
	if idx >= 0 and idx < _hand_rects.size():
		return _hand_rects[idx].get_center()
	return Vector2(size.x * 0.5, size.y - 100.0)

## Where a side's spells burst before they strike: beside the front line, on its side.
func cast_point(is_own: bool) -> Vector2:
	return Vector2(row_center(true, 0).x, line_y + (74.0 if is_own else -74.0))

func side_glow(is_own: bool) -> Color:
	var sd: Dictionary = game.seat_state(game.my_seat if is_own else game.target_seat)
	return [FrontFx.FIRE, FrontFx.ICE, FrontFx.LIFE, FrontFx.HOLY][clampi(int(sd.get("faction", 0)), 0, 3)]

func token_fit(is_own: bool, row: int) -> float:
	# Farther lanes are smaller: the table leans away.
	var r := row_rect(is_own, row)
	var full: float = (r.size.y - 7.0) / FrontFaces.TOKEN.y * ([1.0, 1.0][row] if is_own else [0.965, 0.93][row])
	# In a crowd they stand smaller, so that more of each can be seen.
	var n := _row_units(is_own, row).size()
	var room := (r.size.x - 96.0) / (FrontFaces.TOKEN.x * full * (1.0 + 0.74 * maxi(0, n - 1)))
	return full * clampf(room, 0.68, 1.0)

func _slots(is_own: bool, row: int, n: int) -> Array[Vector2]:
	var r := row_rect(is_own, row)
	var w := FrontFaces.TOKEN.x * token_fit(is_own, row)
	var room := r.size.x - 96.0
	var pitch := minf(w + 14.0, (room - w) / maxf(1.0, n - 1))
	var x := r.position.x + 74.0 + (room - pitch * (n - 1)) * 0.5 - 4.0
	var out: Array[Vector2] = []
	for i in range(n):
		out.append(Vector2(x + pitch * i, r.get_center().y))
	return out

## Where this lane's units begin and end, gems included; an empty lane begins at its end.
func lane_span(is_own: bool, row: int) -> Vector2:
	var r := row_rect(is_own, row)
	var n := _row_units(is_own, row).size()
	if n == 0:
		return Vector2(r.end.x, r.position.x)
	var at := _slots(is_own, row, n)
	var half := FrontFaces.TOKEN.x * token_fit(is_own, row) * 0.5 + 8.0
	return Vector2(at[0].x - half, at[n - 1].x + half)

## The slot the next unit in this lane takes; the others make room for it.
func landing_spot(is_own: bool, row: int) -> Vector2:
	_reserve = [is_own, clampi(row, 0, 1)]
	var n: int = _row_units(is_own, _reserve[1]).size() + 1
	return _slots(is_own, _reserve[1], n)[n - 1]

func _row_units(is_own: bool, row: int) -> Array:
	var sd: Dictionary = game.seat_state(game.my_seat if is_own else game.target_seat)
	return [] if sd.is_empty() else (sd.rows as Array)[row]

func newest(cid: int) -> FrontUnit:
	var best: FrontUnit = null
	for u: FrontUnit in units.values():
		if FrontCards.base(u.cid) == cid and (best == null or u.uid > best.uid):
			best = u
	return best

func _lay_out(delta: float) -> void:
	var s := size
	var mine := float(game.seat_state(game.my_seat).get("power", 0))
	var theirs := float(game.seat_state(game.target_seat).get("power", 0))
	var push := clampf((mine - theirs) / maxf(14.0, mine + theirs) * 1.6, -1.0, 1.0)
	_surge_left = maxf(0.0, _surge_left - delta)
	if _surge_left <= 0.0:
		_surge = lerpf(_surge, push * 0.6, minf(1.0, delta * 3.0))
	_line = lerpf(_line, push, minf(1.0, delta * 2.5))
	var slack := 9.0
	var mid_h := 46.0
	var gap := 5.0
	var row_h := (s.y - TOP - HAND_H - mid_h - gap * 2.0 - slack * 2.0) * 0.25
	var top := TOP + slack - _line * slack
	var ys := [top + row_h + gap, top]
	var mid := top + row_h * 2.0 + gap
	line_y = mid + mid_h * 0.5
	for r in range(2):
		var inset: float = [16.0, 32.0][r]
		_rival_row_rects[r] = Rect2(LEFT + inset, ys[r], s.x - LEFT - RIGHT - inset * 2.0, row_h)
		_own_row_rects[r] = Rect2(LEFT, mid + mid_h + r * (row_h + gap), s.x - LEFT - RIGHT, row_h)
	_pass_rect = Rect2(s.x - RIGHT + 14.0, line_y - 38.0, RIGHT - 28.0, 76.0)
	_swap_rect = Rect2(16.0, s.y - 74.0, 142.0, 58.0) if game.can_swap() else Rect2()

# --- Input -------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if game == null:
		return
	if event is InputEventMouseMotion:
		var mp: Vector2 = event.position
		_mouse = mp
		if _press_hand >= 0 and not _dragging and mp.distance_to(_press_at) > DRAG_START:
			game.begin_drag(_press_hand)
			_dragging = game.aiming or game.gifting
			if not _dragging:
				_press_hand = -1
		if game.aiming:
			var hit := _aim_at(mp)
			if hit >= 0:
				game.aim_idx = hit
		var was := _hover_hand
		_hover_hand = _hand_at(mp)
		if _hover_hand >= 0 and _hover_hand != was:
			FrontSound.play("hover", 0.0, 0.06)
		hover_uid = -1
		if _hover_hand < 0:
			for item: Dictionary in _unit_rects:
				if (item.rect as Rect2).has_point(mp):
					hover_uid = int(item.uid)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release(event.position)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_press_hand = -1
			_dragging = false
			game.gifting = false
			if band != null and not game.aiming:
				_ping_at(event.position)
			game.cancel_aim()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_press_hand = -1
			_dragging = false
			if coach != null and coach.click(event.position):
				return
			if game.phase == FrontServer.Phase.PLAY:
				_press_hand = _hand_at(event.position)
				_press_at = event.position
			if _press_hand < 0:
				_handle_click(event.position)

func _hand_at(mp: Vector2) -> int:
	for i in range(_hand_rects.size() - 1, -1, -1):
		if _hand_rects[i].has_point(mp):
			return i
	return -1

func _release(mp: Vector2) -> void:
	var idx := _press_hand
	var dragged := _dragging
	_press_hand = -1
	_dragging = false
	if idx < 0:
		return
	if not dragged:
		game.click_hand_card(idx)
		return
	if band != null:
		var to := band.plate_at(mp)
		if to >= 0 and game.can_give(to):
			game.give(idx, to)
			return
		if game.gifting:
			game.gifting = false
			FrontSound.play("back")
			return
	# A drop on a target aims there. With a single choice, anywhere on the table will do.
	var hit := _aim_at(mp)
	if hit < 0 and game.aim_opts.size() == 1 and mp.y < size.y - HAND_H:
		hit = 0
	if hit >= 0:
		game.fire_aim(hit)
	else:
		game.cancel_aim()

func _ping_at(mp: Vector2) -> void:
	for item: Dictionary in _unit_rects:
		if (item.rect as Rect2).has_point(mp):
			game.ping(int(item.seat) == int(game.my_seat), int(item.uid), int(item.row))
			return
	for r in range(2):
		if _own_row_rects[r].has_point(mp) or _rival_row_rects[r].has_point(mp):
			game.ping(_own_row_rects[r].has_point(mp), -1, r)
			return

## The aim choice under the mouse: a unit first, then its row.
func _aim_at(mp: Vector2) -> int:
	for item: Dictionary in _unit_rects:
		if (item.rect as Rect2).has_point(mp):
			var hit: int = game.aim_index(int(item.seat), int(item.uid), int(item.row))
			if hit >= 0:
				return hit
	for r in range(2):
		if _own_row_rects[r].has_point(mp):
			return game.aim_index(game.my_seat, -1, r)
		if _rival_row_rects[r].has_point(mp):
			return game.aim_index(game.target_seat, -1, r)
	return -1

func _handle_click(mp: Vector2) -> void:
	if game.phase in [FrontServer.Phase.WARMUP, FrontServer.Phase.ROUND_END, FrontServer.Phase.RESULTS]:
		if _confirm_rect.has_point(mp) or game.phase == FrontServer.Phase.WARMUP:
			game.send_ready()
		return
	if game.phase != FrontServer.Phase.PLAY:
		return
	if _pass_rect.has_point(mp):
		game.action_pass()
		return
	if band != null and band.cry_rect.has_point(mp):
		game.warcry()
		return
	if _swap_rect.has_point(mp):
		game.reroll_selected()
		return
	if game.aiming:
		var hit := _aim_at(mp)
		if hit >= 0:
			game.fire_aim(hit)
		else:
			game.cancel_aim()

# --- Every frame -------------------------------------------------------------------------

## The hand card whose outcome is shown: the aimed one, else the one under the mouse.
func focus_idx() -> int:
	if not game.can_act():
		return -1
	return int(game.cursor) if game.aiming else _hover_hand

func _process(delta: float) -> void:
	if game == null:
		return
	if game.paused:
		return
	delta *= FrontConfig.speed
	_t += delta
	_lay_out(delta)
	if int(game.target_seat) != _seen_rival:
		_seen_rival = int(game.target_seat)
	sync_units()
	fx.step(delta)
	_step_units(delta)
	_step_weather(delta)
	_step_hand(delta)
	_step_flights(delta)
	var off := Vector2(sin(_t * 71.0), cos(_t * 59.0)) * fx.shake
	var zoom := 1.0 + fx.punch
	_table.scale = Vector2.ONE * zoom
	_table.position = off + size * 0.5 * (1.0 - zoom)
	_ground.position = off
	_step_shaders()
	_arrow.queue_redraw()
	var act: bool = game.can_act()
	if act and not _could_act and game.phase == FrontServer.Phase.PLAY:
		hud.my_turn()
	_could_act = act
	# The last seconds of my turn, while the clock is red.
	var secs := int(ceilf(game.turn_left))
	if act and secs != _last_sec and secs >= 1 and secs <= 4 and not bool(game.state.get("no_timer", false)):
		FrontSound.play("tick", 4.0)
	_last_sec = secs

## Gives one half of the ground (0 near, 1 far) a faction's land.
static func dress(m: ShaderMaterial, half: int, f: int) -> void:
	var side: String = ["bot", "top"][half]
	m.set_shader_parameter(side + "_tex", load("res://assets/frontline/ground/%s.png" % GROUNDS[f]))
	m.set_shader_parameter(side + "_map", load("res://assets/frontline/ground/%s_n.png" % GROUNDS[f]))
	var c := FrontCards.faction_color(f)
	m.set_shader_parameter(side + "_col", Vector3(c.r, c.g, c.b))
	m.set_shader_parameter(side + "_glow", Vector3(GLOWS[f].r, GLOWS[f].g, GLOWS[f].b))

## The rows' marks, cut into the lanes, come from the icon sheet (the design without outline).
static func _mark_lanes(m: ShaderMaterial) -> void:
	var sheet: Texture2D = load("res://assets/frontline/icons/fine_128.png")
	m.set_shader_parameter("marks", sheet)
	var px := sheet.get_size() / 128.0
	for row in range(2):
		var at := FrontArt.ICONS.find(["blades", "bow"][row]) * 2 + 1
		m.set_shader_parameter(["mark_front", "mark_back"][row], Vector4(at % FrontArt.ICON_COLS / px.x, floorf(float(at) / FrontArt.ICON_COLS) / px.y, 1.0 / px.x, 1.0 / px.y))

func _step_shaders() -> void:
	for r: ColorRect in [_ground, _post]:
		r.size = size
	var m := _ground_mat
	for i in range(2):
		var sd: Dictionary = game.seat_state(game.my_seat if i == 0 else game.target_seat)
		var f := int(sd.get("faction", FrontConfig.deck if i == 0 else 1))
		if band != null and int(game.phase) >= FrontServer.Phase.CAMP and i == 1 and not (game.war as Dictionary).is_empty():
			# Between battles: the land of whoever comes next, at the latest the Warlord.
			f = int(game.war_foe().get("faction", FrontRun.RIVALS[FrontCampaign.boss_of(int(game.war.seed), int(game.war.act))].faction))
		if _grounds[i] != f:
			_grounds[i] = f
			dress(m, i, f)
	m.set_shader_parameter("px", size)
	m.set_shader_parameter("line_y", line_y)
	m.set_shader_parameter("surge", _surge)
	m.set_shader_parameter("quiet", hud.labels())
	var lanes := PackedVector4Array()
	var hots := PackedVector4Array()
	var heat := PackedVector4Array()
	var focus := focus_idx()
	var opt: Dictionary = game.shown_option(focus) if focus >= 0 else {}
	for i in range(4):
		var own := i >= 2
		var row: int = [1, 0, 0, 1][i]
		var r := row_rect(own, row)
		lanes.append(Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
		heat.append(lanes[i] if int(_weather[i].kind) == FrontCards.Hex.NAPALM else Vector4.ZERO)
		var seat: int = int(game.my_seat) if own else int(game.target_seat)
		var hot := Vector4.ZERO
		if not opt.is_empty() and option_row(focus, opt) == [seat, row]:
			hot = Vector4(1.7, 1.15, 0.35, 1.0) if own else Vector4(2.2, 0.32, 0.22, 1.0)
		elif game.aim_index(seat, -1, row) >= 0:
			hot = Vector4(1.1, 0.8, 0.3, 0.5) if own else Vector4(1.5, 0.25, 0.18, 0.5)
		hots.append(hot)
		_lane_use[i] = move_toward(_lane_use[i], 0.0 if _row_units(own, row).is_empty() else 1.0, get_process_delta_time() * 2.5)
	m.set_shader_parameter("lanes", lanes)
	m.set_shader_parameter("lane_hot", hots)
	m.set_shader_parameter("lane_use", _lane_use)
	var at := PackedVector4Array()
	var cols := PackedVector4Array()
	var list := fx.lights
	for i in range(8):
		if i < list.size():
			var l: Array = list[list.size() - 1 - i]
			var k: float = l[3] * (1.0 - l[4] / l[5])
			at.append(Vector4(l[0].x, l[0].y, l[1], 0))
			cols.append(Vector4(l[2].r, l[2].g, l[2].b, k))
		else:
			at.append(Vector4.ZERO)
			cols.append(Vector4.ZERO)
	if band != null and list.size() < 8:
		# The act's own sky, over the enemy's end of the field.
		var sky: Color = SKIES[clampi(int(game.war_act()), 0, SKIES.size() - 1)]
		at[7] = Vector4(size.x * 0.5, 40.0, size.x * 0.62, 0)
		cols[7] = Vector4(sky.r, sky.g, sky.b, sky.a * (0.92 + 0.08 * sin(_t * 0.7)))
	m.set_shader_parameter("lights", at)
	m.set_shader_parameter("light_col", cols)
	var waves := PackedVector4Array()
	for i in range(4):
		if i < fx.shocks.size():
			var w: Array = fx.shocks[fx.shocks.size() - 1 - i]
			waves.append(Vector4(w[0].x, w[0].y, w[2] / w[3], w[1]))
		else:
			waves.append(Vector4.ZERO)
	_post_mat.set_shader_parameter("px", size)
	_post_mat.set_shader_parameter("shocks", waves)
	_post_mat.set_shader_parameter("heat", heat)
	_post_mat.set_shader_parameter("split", fx.split)
	_post_mat.set_shader_parameter("act", int(game.war_act()) if band != null else -1)
	_post_mat.set_shader_parameter("flash", Vector4(fx.flash.r, fx.flash.g, fx.flash.b, fx.flash.a))

## The front line leaps towards the loser and stays there a while.
func surge_to(v: float) -> void:
	_surge = v * 2.4
	_surge_left = 2.4

func _step_weather(delta: float) -> void:
	for i in range(4):
		var w: Dictionary = _weather[i]
		var own := i >= 2
		var row: int = [1, 0, 0, 1][i]
		var sd: Dictionary = game.seat_state(game.my_seat if own else game.target_seat)
		var want := int((sd.hexes as Array)[row]) if not sd.is_empty() else 0
		if want != int(w.kind) and float(w.amount) > 0.0:
			w.amount = maxf(0.0, float(w.amount) - delta * 3.0)
		else:
			w.kind = want
			w.amount = move_toward(float(w.amount), 1.0 if want != 0 else 0.0, delta * 1.5)
		var r := row_rect(own, row).grow(26.0)
		for c: ColorRect in [w.back, w.front]:
			c.visible = float(w.amount) > 0.0 and int(w.kind) != 0
			if c.visible:
				c.position = r.position
				c.size = r.size
				var m: ShaderMaterial = c.material
				m.set_shader_parameter("kind", int(w.kind))
				m.set_shader_parameter("amount", float(w.amount))
				m.set_shader_parameter("px", r.size)

## Creates, moves and retires tokens so the table matches `game.state`.
func sync_units() -> void:
	_unit_rects.clear()
	_unit_pos.clear()
	fx.hushed.clear()
	var here := {}
	var focus := focus_idx()
	var opt: Dictionary = game.shown_option(focus) if focus >= 0 else {}
	var plan: Dictionary = game.forecast(focus, opt) if not opt.is_empty() else {}
	_show_ghosts(plan)
	var tags: Dictionary = plan.get("tags", {})
	for i in range(4):
		var own := i >= 2
		var row: int = [1, 0, 0, 1][i]
		var seat: int = int(game.my_seat) if own else int(game.target_seat)
		var sd: Dictionary = game.seat_state(seat)
		if sd.is_empty():
			continue
		var list: Array = (sd.rows as Array)[row]
		var hold: int = 1 if _reserve == [own, row] else 0
		var spots := _slots(own, row, list.size() + maxi(hold, _ghost_count(plan, seat, row)))
		var hex := int((sd.hexes as Array)[row])
		var top_uid := -1
		if hex == FrontCards.Hex.NAPALM:
			var best := -1
			for u: Dictionary in list:
				if int(u.power) > best:
					best = int(u.power)
					top_uid = int(u.uid)
		for k in range(list.size()):
			var d: Dictionary = list[k]
			var uid := int(d.uid)
			var fit := token_fit(own, row)
			here[uid] = true
			_unit_pos[uid] = spots[k]
			var half := FrontFaces.TOKEN * fit * 0.5
			_unit_rects.append({"rect": Rect2(spots[k] - half, half * 2.0), "seat": seat, "uid": uid, "row": row, "card_id": int(d.id)})
			var u: FrontUnit = units.get(uid)
			if u == null:
				u = FrontUnit.new(d)
				u.position = spots[k]
				units[uid] = u
				_units.add_child(u)
			if u.cid != int(d.id):
				u.become(int(d.id))
			u.data = d
			u.home = spots[k]
			u.fit = fit
			u.mine = own
			u.flag = game.hero_color(int(d.owner)) if band != null and own and band.heroes() > 1 else Color.TRANSPARENT
			u.mouse = _mouse if uid == hover_uid else Vector2.INF
			u.chilled = 1.0 if hex == FrontCards.Hex.EMP else 0.0
			u.next_burn = uid == top_uid
			u.threat = band.threat(uid) if band != null and own else 0
			u.hint = tags.get(uid, {})
			if not u.hint.is_empty():
				fx.hushed.append(_unit_rects[-1].rect)
			var aimed: bool = not opt.is_empty() and int(opt.uid) == uid
			var col := Color(1.5, 1.1, 0.4) if own else Color(2.4, 0.35, 0.25)
			if aimed:
				u.lit = Color(col, 1.0)
			elif game.aim_index(seat, uid, row) >= 0:
				u.lit = Color(col, 0.40 + 0.18 * sin(_t * 6.0))
			elif not u.hint.is_empty():
				var hc: Color = u.hint.col
				u.lit = Color(hc.r * 1.6, hc.g * 1.6, hc.b * 1.6, 0.8)
			else:
				u.lit = Color(1, 1, 1, 0)
	for uid: int in units.keys():
		if not here.has(uid):
			# Left without a death: the round is over or another rival is on screen.
			var u: FrontUnit = units[uid]
			units.erase(uid)
			u.die(Color(1.2, 1.0, 0.7))
			_dying.append(u)

func _step_units(delta: float) -> void:
	for u: FrontUnit in units.values():
		u.step(delta)
	for i in range(_dying.size() - 1, -1, -1):
		if not _dying[i].step(delta):
			_dying[i].queue_free()
			_dying.remove_at(i)

func kill(uid: int, burn: Color) -> void:
	var u: FrontUnit = units.get(uid)
	if u != null:
		units.erase(uid)
		u.die(burn)
		_dying.append(u)

# --- Previews ----------------------------------------------------------------------------

func _ghost_count(plan: Dictionary, seat: int, row: int) -> int:
	var n := 0
	for s: Dictionary in plan.get("arrive", []):
		if int(s.seat) == seat and int(s.row) == row:
			n += 1
	return n

## Faint tokens where the shown card would put its units.
func _show_ghosts(plan: Dictionary) -> void:
	var list: Array = plan.get("arrive", [])
	for i in range(_ghosts.size()):
		var g := _ghosts[i]
		if i >= list.size() or not (int(list[i].seat) in [int(game.my_seat), int(game.target_seat)]):
			g.alpha = 0.0
			continue
		var s: Dictionary = list[i]
		var own := int(s.seat) == int(game.my_seat)
		var row := int(s.row)
		var have := _row_units(own, row).size()
		var n := _ghost_count(plan, int(s.seat), row)
		var before := 0
		for k in range(i):
			if int(list[k].seat) == int(s.seat) and int(list[k].row) == row:
				before += 1
		if int(g.get_meta("id", -1)) != int(s.id):
			g.set_meta("id", int(s.id))
			g.set_card(int(s.id), true)
		g.position = _slots(own, row, have + n)[have + before]
		g.scale = Vector2.ONE * token_fit(own, row)
		g.alpha = 0.55 + 0.12 * sin(_t * 5.0)
		g.put("glow", Color(1.5, 1.15, 0.4, 0.9) if own else Color(2.2, 0.4, 0.3, 0.9))

## The [seat, row] an option lights up: the row it is cast on, or the one the unit joins.
func option_row(hand_idx: int, opt: Dictionary) -> Array:
	if hand_idx < 0 or hand_idx >= game.hand.size():
		return [-1, 0]
	var d := FrontCards.get_card(int(game.hand[hand_idx]))
	if int(d.kind) == FrontCards.Kind.UNIT:
		return [int(opt.seat) if int(d.target) == FrontCards.Tgt.RIVAL_SEAT else int(game.my_seat), int(d.row)]
	if int(d.target) == FrontCards.Tgt.NONE and int((d.ops as Array)[0].op) in [FrontCards.Op.BOUNTY, FrontCards.Op.BELL]:
		return [-1, 0]
	if int(d.target) == FrontCards.Tgt.NONE:
		return [int(game.my_seat), int(opt.row)]
	return [int(opt.seat), int(opt.row)] if int(opt.uid) < 0 else [-1, 0]

## A stream of light from the card to what it will do: the aimed or default choice, or the
## mouse while a card is dragged with no target under it.
func _draw_arrow() -> void:
	var idx := focus_idx()
	if idx < 0 or idx >= _hand.size() or idx >= game.hand.size():
		return
	var opt: Dictionary = game.shown_option(idx)
	if opt.is_empty():
		return
	var own: bool = int(opt.seat) == int(game.my_seat)
	var dst := Vector2.ZERO
	var col := Color(1.0, 2.0, 0.6) if own else Color(2.6, 0.42, 0.26)
	if _dragging and _aim_at(_mouse) < 0:
		dst = _mouse
		col = Color(1.0, 0.9, 0.7)
	elif int(opt.uid) >= 0:
		dst = unit_pos_or_row(int(opt.uid), own, int(opt.row))
	else:
		var where := option_row(idx, opt)
		if int(where[0]) < 0:
			return
		own = int(where[0]) == int(game.my_seat)
		var arrive: Array = game.forecast(idx, opt).get("arrive", [])
		dst = _ghosts[0].position if not arrive.is_empty() else row_center(own, int(where[1]))
		if own:
			col = Color(1.9, 1.35, 0.4)
	var start := _hand[idx].pos + Vector2(0, -FrontArt.CARD_H * _hand[idx].sc * 0.5)
	var ctl := Vector2(lerpf(start.x, dst.x, 0.25), minf(start.y, dst.y) - 30.0 + (start.y - dst.y) * 0.25)
	var length := start.distance_to(dst)
	var n := clampi(int(length / 21.0), 3, 34)
	var glow := FrontArt.fx("glow")
	for i in range(n):
		var u := (i + fmod(_t * 2.4, 1.0)) / n
		var p := start.lerp(ctl, u).lerp(ctl.lerp(dst, u), u)
		var d := (ctl - start).lerp(dst - ctl, u).normalized()
		var k := smoothstep(0.0, 0.18, u) * smoothstep(1.0, 0.90, u) * smoothstep(46.0, 72.0, p.distance_to(dst))
		var w := lerpf(7.0, 13.0, u)
		var side := d.orthogonal()
		_arrow.draw_texture_rect(glow, Rect2(p - Vector2.ONE * w * 1.7, Vector2.ONE * w * 3.4), false, Color(col, 0.22 * k))
		_arrow.draw_colored_polygon(PackedVector2Array([p + d * w * 0.75, p - d * w * 0.35 + side * w * 0.85, p - d * w * 0.02, p - d * w * 0.35 - side * w * 0.85]), Color(col, 0.95 * k))
	if int(opt.uid) >= 0 or _dragging:
		# A slowly turning mark: four arcs, with a claw between them pointing in.
		var r := 58.0 + 4.0 * sin(_t * 6.0)
		for i in range(4):
			var a := _t * 0.9 + PI * 0.5 * i
			_arrow.draw_arc(dst, r, a + 0.24, a + PI * 0.5 - 0.24, 12, Color(col, 0.95), 3.5, true)
			_arrow.draw_arc(dst, r + 6.0, a + 0.46, a + PI * 0.5 - 0.46, 8, Color(col, 0.5), 1.5, true)
			var d := Vector2.from_angle(a)
			var side := d.orthogonal() * 7.0
			_arrow.draw_colored_polygon(PackedVector2Array([dst + d * (r - 17.0), dst + d * (r + 5.0) + side, dst + d * (r + 1.0), dst + d * (r + 5.0) - side]), Color(col, 0.95))

# --- Hand and cards in the air ------------------------------------------------------------

func deck_spot() -> Vector2:
	return Vector2(size.x - 62.0, size.y - 66.0)

## My deck, as thick as it is, with its count on a gem in the corner like a card's Power.
func draw_deck(on: CanvasItem) -> void:
	var f := int(game.seat_state(game.my_seat).get("faction", 0))
	var back := FrontFaces.back(f)
	if back == null:
		return
	var left := int(game.deck_left)
	var c := deck_spot() + Vector2(8, 8)
	var n := clampi(ceili(left / 2.0), 1, 5)
	FrontArt.draw_round_rect(on, Rect2(c + Vector2(-32, -42), Vector2(70, 96)), Color(0, 0, 0, 0.42), 9)
	for i in range(n):
		var at := c + Vector2(-33 - i * 1.5, -46 - i * 2.5)
		var tone := 1.0 if i == n - 1 else (0.42 if i % 2 == 0 else 0.62)
		on.draw_texture_rect(back, Rect2(at, Vector2(66, 91)), false, Color(tone, tone, tone, 1.0 if left > 0 else 0.35))
	var top := c + Vector2(-33 - (n - 1) * 1.5, -46 - (n - 1) * 2.5)
	var hub := top + Vector2(10, 11)
	var gem := FrontFaces.gem(FrontCards.faction_color(f))
	if gem != null:
		on.draw_texture_rect(gem, Rect2(hub - Vector2.ONE * 23, Vector2.ONE * 46), false)
	FrontArt.text(on, FrontArt.title_font(), hub + Vector2(-23, 8), str(left), HORIZONTAL_ALIGNMENT_CENTER, 46, 25, Color.WHITE, 6)
	var used := "Used %d" % game.discard.size()
	var w := FrontArt.title_font().get_string_size(used, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var end := c + Vector2(-46, 36)
	FrontArt.icon(on, "cards", end + Vector2(-w - 12, -5), 7.5, FrontArt.PAPER_WARM)
	FrontArt.text(on, FrontArt.title_font(), end + Vector2(-w, 0), used, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, FrontArt.PAPER_WARM, 4)

func _new_card(id: int, at: Vector2) -> HandCard:
	var c := HandCard.new()
	c.id = id
	c.quad = FrontQuad.new(Vector2(FrontArt.CARD_W, FrontArt.CARD_H))
	c.quad.set_card(id, false)
	c.pos = at
	_cards.add_child(c.quad)
	return c

## Matches the cards on screen to the hand; new ones are dealt from the deck.
func _sync_hand() -> void:
	var want: Array = game.hand
	var same := want.size() == _hand.size()
	for i in range(_hand.size()):
		same = same and _hand[i].id == int(want[i])
	if same:
		return
	var pool := _hand.duplicate()
	var next: Array[HandCard] = []
	var fresh := 0
	for id in want:
		var got: HandCard = null
		for c: HandCard in pool:
			if c.id == int(id):
				got = c
				break
		if got != null:
			pool.erase(got)
		else:
			if int(_gift.get("id", -1)) == int(id):
				got = _new_card(int(id), (_gift.rect as Rect2).get_center())
				got.sc = (_gift.rect as Rect2).size.x / FrontArt.CARD_W
				_gift = {}
				next.append(got)
				continue
			got = _new_card(int(id), deck_spot())
			got.flip = PI
			got.sc = 0.45
			got.wait = 0.01 + fresh * 0.09
			fresh += 1
		next.append(got)
	for c: HandCard in pool:
		_flights.append({"card": c, "from": c.pos, "to": deck_spot(), "t": 0.0, "dur": 0.3, "solid": true, "mine": true, "burn": -1.0, "back": true})
	_hand = next

func _step_hand(delta: float) -> void:
	if not FrontFaces.ready() and DisplayServer.get_name() != "headless":
		return
	_sync_hand()
	_hand_rects.clear()
	var n := _hand.size()
	var act: bool = game.can_act()
	var room := size.x - 2.0 * 176.0
	var cw := FrontArt.CARD_W * HAND_SC
	var pitch := minf(cw + 8.0, (room - cw) / maxf(1.0, n - 1))
	var show: bool = game.phase != FrontServer.Phase.WARMUP
	for i in range(n):
		var c := _hand[i]
		var off := i - (n - 1) * 0.5
		var rest := Vector2(size.x * 0.5 + off * pitch, size.y - 85.0 + absf(off) * absf(off) * 0.5)
		_hand_rects.append(Rect2(rest - Vector2(minf(pitch, cw) if i < n - 1 else cw, FrontArt.CARD_H * HAND_SC) * 0.5 - Vector2((cw - pitch) * 0.5 if i < n - 1 and pitch < cw else 0.0, 0), Vector2(minf(pitch, cw) if i < n - 1 else cw, FrontArt.CARD_H * HAND_SC)))
		if c.wait > 0.0:
			c.wait -= delta
			c.quad.alpha = 0.0
			if c.wait <= 0.0 and show:
				FrontSound.play("card", 0.0, 0.05)
			continue
		var open: bool = act and game.lesson_allows(c.id)
		var picked: bool = i == (int(game.cursor) if game.aiming else _hover_hand)
		var keyed: bool = _hover_hand < 0 and i == int(game.cursor) and act
		var to := rest
		var sc := HAND_SC
		var turn := off * 0.022
		if picked:
			# Stays off the lanes, where its outcome is being shown.
			sc = 0.92 if game.aiming else 1.02
			to = Vector2(rest.x, size.y - HAND_H + 5.0 + FrontArt.CARD_H * sc * 0.5) if game.aiming else Vector2(rest.x, size.y - FrontArt.CARD_H * sc * 0.5 - 2.0)
			turn = 0.0
		elif keyed:
			to.y -= 12.0
		elif not act:
			to.y += 16.0
		if _dragging and band != null and i == int(game.cursor) and (game.gifting or _mouse.x > size.x - RIGHT):
			to = _mouse
			sc = 0.6
		elif _dragging and i == int(game.cursor):
			to = Vector2(lerpf(to.x, _mouse.x, 0.25), minf(to.y, lerpf(to.y, _mouse.y, 0.12)))
		var k := 1.0 - exp(-delta * (17.0 if picked else 11.0))
		var was := c.pos
		c.pos = c.pos.lerp(to, k)
		c.sc = lerpf(c.sc, sc, k)
		c.turn = lerpf(c.turn, turn, k)
		c.flip = lerpf(c.flip, 0.0, 1.0 - exp(-delta * 7.5))
		var q := c.quad
		q.position = c.pos
		q.scale = Vector2.ONE * c.sc
		q.rotation = c.turn
		q.alpha = 1.0 if show else 0.0
		q.z_index = 5 if picked else 0
		var tilt := Vector2(sin(_t * 0.8 + i) * 0.02, c.flip + cos(_t * 0.7 + i) * 0.025 + clampf((c.pos.x - was.x) / maxf(delta, 0.001) * 0.0004, -0.4, 0.4))
		if picked and i == _hover_hand:
			var d := (_mouse - c.pos) / Vector2(FrontArt.CARD_W, FrontArt.CARD_H) / c.sc
			tilt += Vector2(-d.y, d.x) * 0.42
		q.rot = tilt
		q.lift = 26.0 if picked else 7.0
		q.put("shade", lerpf(1.0, 0.62, float(not open)))
		q.put("glow", Color(1.6, 1.15, 0.4, 0.85) if picked and open else (Color(1.5, 1.1, 0.45, 0.42 + 0.12 * sin(_t * 3.0 + i * 0.5)) if open else Color(0, 0, 0, 0)))

## A card taken on the choice screen comes to the hand from there.
func deal_from(id: int, at: Rect2) -> void:
	_gift = {"id": id, "rect": at}

## My card leaves the hand at once and waits over the table for the host's answer.
func hold_card(idx: int) -> void:
	if idx < 0 or idx >= _hand.size():
		return
	if _held != null:
		_held.quad.queue_free()
	_held = _hand[idx]
	_hand.remove_at(idx)

## Carries a card to `to`, landing in `sec`. A rival's is held up first, to be read.
func fly(id: int, is_mine: bool, to: Vector2, sec: float, solid: bool, origin := Vector2.INF) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var c: HandCard
	if origin != Vector2.INF:
		c = _new_card(id, origin)
		c.sc = 0.4
	elif is_mine and _held != null and _held.id == id:
		c = _held
		_held = null
	else:
		c = _new_card(id, Vector2(size.x * 0.5, size.y - 60.0) if is_mine else hud.rival_hand())
		c.sc = HAND_SC if is_mine else 0.3
	_flights.append({"card": c, "from": c.pos, "sc": c.sc, "to": to, "t": 0.0, "dur": maxf(sec, 0.05), "solid": solid, "mine": is_mine, "burn": -1.0, "back": false})

func _step_flights(delta: float) -> void:
	if _held != null:
		_held.pos = _held.pos.lerp(Vector2(_held.pos.x, size.y - 250.0), minf(1.0, delta * 9.0))
		_held.quad.position = _held.pos
		_held.quad.put("shade", 1.0)
		_held.quad.lift = 40.0
		if not game.is_playing_back() and game.can_act():
			_held.quad.queue_free()  # refused: the hand has it again
			_held = null
	for i in range(_flights.size() - 1, -1, -1):
		var f: Dictionary = _flights[i]
		var c: HandCard = f.card
		var q := c.quad
		q.alpha = 1.0
		q.z_index = 8
		if float(f.burn) >= 0.0:
			f.burn = float(f.burn) + delta * 2.6
			q.put("dissolve", clampf(float(f.burn), 0.0, 1.0))
			q.scale = Vector2.ONE * c.sc * (1.0 + 0.16 * float(f.burn))
			if float(f.burn) >= 1.0:
				q.queue_free()
				_flights.remove_at(i)
			continue
		f.t = float(f.t) + delta
		var u := clampf(float(f.t) / float(f.dur), 0.0, 1.0)
		var from: Vector2 = f.from
		var to: Vector2 = f.to
		q.put("shade", 1.0)
		if bool(f.back):
			q.position = from.lerp(to, u * u)
			q.scale = Vector2.ONE * lerpf(HAND_SC, 0.4, u)
			q.rot = Vector2(0, PI * u)
			if u >= 1.0:
				q.queue_free()
				_flights.remove_at(i)
			continue
		var end_sc := token_fit(true, 0) * 0.72 if bool(f.solid) else 0.62
		if bool(f.mine):
			# Lifts, then dives.
			var dive := pow(u, 2.6)
			q.position = from.lerp(to, dive) + Vector2(0, -70.0 * sin(u * PI))
			c.sc = lerpf(float(f.sc), end_sc, dive) + 0.18 * sin(u * PI)
			q.rot = Vector2(-0.55 * sin(u * PI), 0.0)
			q.rotation = lerpf(c.turn, 0.0, u)
			q.lift = 10.0 + 70.0 * sin(u * PI)
		else:
			var show_at := Vector2(row_center(true, 0).x, size.y * 0.40)
			var rise := clampf(float(f.t) / 0.34, 0.0, 1.0)
			rise = 1.0 - pow(1.0 - rise, 3.0)
			var dive := pow(clampf((float(f.t) - (float(f.dur) - DIVE)) / DIVE, 0.0, 1.0), 2.4)
			q.position = from.lerp(show_at, rise).lerp(to, dive)
			c.sc = lerpf(lerpf(0.3, 1.42, rise), end_sc, dive)
			q.rot = Vector2(0.06 * sin(_t * 2.0) - 0.5 * sin(dive * PI), PI * (1.0 - rise) + 0.10 * sin(_t * 1.7))
			q.lift = lerpf(90.0, 8.0, dive)
			q.put("glow", Color(1.5, 0.45, 0.3, 0.55 * rise))
		q.scale = Vector2.ONE * c.sc
		c.pos = q.position

## The flying card arrives: a unit becomes its token, a spell burns up.
func land() -> void:
	for f: Dictionary in _flights:
		if bool(f.back) or float(f.burn) >= 0.0:
			continue
		var c: HandCard = f.card
		if bool(f.solid):
			f.back = true
			f.t = f.dur
			c.quad.visible = false
		else:
			f.burn = 0.0
			var tint: Color = FrontSpells.TINTS[spells.faction_look(c.id)]
			c.quad.put("burn", tint * 1.3)
			fx.glow(f.to, tint, 320, 0.4)
			fx.sparks(f.to, tint, 24, 420)
			fx.motes(f.to, tint, 18, 60, 80)
			fx.light(f.to, tint, 420, 1.4, 0.8)
			fx.shock(f.to, 0.5)
	_reserve = []

## The foe has its back to the wall.
func last_stand(text: String) -> void:
	hud.announce("%s's last stand" % str(game.seat_name(game.target_seat)), text, Color("#ff7a5a"), 3.2)
	FrontSound.play("rival")
	FrontSound.play("cast_void")
	spells.fx.kick(8)
	spells.fx.ring(cast_point(false), FrontFx.BLOOD, 760, 0.8)

func show_round_announce(title: String, sub: String, dur := 2.1) -> void:
	hud.announce(title, sub, FrontArt.GOLD_BRIGHT, dur)
	FrontSound.play("round")

