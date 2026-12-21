extends Control
## The Teeterline scene, the same on every peer (scenes/stack.tscn). Each
## player builds their own tower: this peer simulates its own (its player,
## and on the host its couch guests and bots) in one physics world
## (StackWorld), reports each tower 10 times a second and sends its claims.
## The host's StackServer receives all of it through the Net loopback and
## relays every tower back out (S_TOWER), so rivals draw in their own panes
## beside yours. Local players get big panes (split side by side on a
## couch), rivals smaller ones in a grid.

const MENU := "res://scenes/stack_menu.tscn"
const STATE_INTERVAL := 0.1
const RIVAL_SHARE := [0.0, 0.42, 0.3, 0.26, 0.22]

var server: StackServer
var setup := {}
var phase := StackServer.Phase.WARMUP
var phase_left := 0.0
var roster := {}  # id -> {name, color, bot, wins}
## Host's latest board: id -> {height, lives, charge, curse, placed, flags}.
var board := {}
var locals: Array[StackLocal] = []
var bots := {}    # host: id -> StackBot (its tower is bot.tower)
## Relayed towers: id -> {prev, cur, t0, t1, flags}.
var remote := {}
var views := {}   # id -> StackView
var results: Array = []
var _ladder_match := -1  # the match last reported to the SkillLadder
var match_over := false
var paused := false
var hud: StackHud
var _world: SubViewport
var _panes: Control
var _state_in := 0.0
var _seq := 0
var _next_slot := 0
var _results_shown := 0
var _beeped := -1
var _rng := RandomNumberGenerator.new()
# Test-run counters (the --quit-after summary).
var _elapsed := 0.0
var _towers_seen := 0
var _hexes_seen := 0
var _finishes_seen := 0
var _rounds_seen := 0
var _rejects_seen := 0
var _outs_seen := 0
var _lost_seen := 0

func _ready() -> void:
	StackConfig.ensure()
	Settings.last_game = "stack"
	_rng.randomize()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if not Net.active():
		Net.host_lan(Settings.port)
	if Net.is_host():
		server = StackServer.new(self)
		setup = server.setup
		phase = server.phase
		phase_left = server.left
	else:
		_take_welcome(Net.welcome_state)
	_world = StackWorld.make()
	add_child(_world)
	_panes = Control.new()
	_panes.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panes)
	_make_locals()
	hud = StackHud.new()
	hud.game = self
	add_child(hud)
	Audio.play_music("stack_loop")
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Net.message.connect(_on_message)
	Net.bot_message.connect(_on_bot_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if server != null:
		var names := PackedStringArray()
		for i in range(1, locals.size()):
			names.append("Player %d" % (i + 1))
		var ids: Array = server.add_local(Net.local_id, Settings.player_name, names)
		for i in range(ids.size()):
			locals[i + 1].id = int(ids[i])
		while locals.size() > ids.size() + 1:
			var lv: StackLocal = locals.pop_back()
			lv.tower.queue_free()
		_lan_tag()
	if Settings.bot:
		for lv in locals:
			lv.autopilot = StackBot.new(lv.tower, 2, 900 + lv.slot)
	Net.set_dispatch(true)
	_enter_phase(phase)
	get_viewport().size_changed.connect(_layout)
	print("[stack] %s (%d local player%s)" % ["hosting" if Net.is_host() else "joined", locals.size(), "" if locals.size() == 1 else "s"])

func _exit_tree() -> void:
	Lan.game_tag = ""
	Lan.game_map = ""
	Net.set_dispatch(false)

func _lan_tag() -> void:
	if Net.is_host():
		Lan.game_tag = "stack"
		Lan.game_map = str(setup.get("mode", "race"))

func _make_locals() -> void:
	locals.clear()
	var devices := StackConfig.couch
	if Net.is_host() and devices.size() >= 2:
		for i in range(mini(devices.size(), 4)):
			locals.append(StackLocal.new(i, devices[i]))
	else:
		locals.append(StackLocal.new(0, ""))
	locals[0].id = Net.local_id
	for lv in locals:
		lv.tower = _new_tower()

func _new_tower() -> StackTower:
	var t := StackTower.new(_next_slot)
	_next_slot += 1
	_world.add_child(t)
	return t

func is_split() -> bool:
	return locals.size() > 1

func local_by_id(id: int) -> StackLocal:
	for lv in locals:
		if lv.id == id:
			return lv
	return null

func is_local(id: int) -> bool:
	return local_by_id(id) != null

## The tower simulated here for this id (a local player's or a bot's).
func tower_of(id: int) -> StackTower:
	var lv := local_by_id(id)
	if lv != null:
		return lv.tower
	if bots.has(id):
		return (bots[id] as StackBot).tower
	return null

func color_of(id: int) -> Color:
	var r: Dictionary = roster.get(id, {})
	return Player.COLORS[clampi(int(r.get("color", 0)), 0, Player.COLORS.size() - 1)]

func name_of(id: int) -> String:
	return str(roster.get(id, {}).get("name", "?"))

## The name the screen shows: "YOU" for this machine's one player (couch
## keeps everyone's real names).
func shown_name(id: int, fallback := "") -> String:
	if locals.size() == 1 and is_local(id):
		return "YOU"
	if fallback != "" and not roster.has(id):
		return fallback
	return name_of(id)

## A hex that hit this tower lately, to say why blocks fell ("" if none).
const HEX_BLAME := 12.0
func _hex_blame(lv: StackLocal) -> String:
	if lv == null or lv.hex_kind < 0 or hud.now() - lv.hex_t > HEX_BLAME:
		return ""
	return StackCurses.name_of(lv.hex_kind)

func mode() -> String:
	return str(setup.get("mode", "race"))

## This round's sky, from its deal (so it differs between launches and rounds,
## and everyone at the table sees the same one).
func sky_theme() -> int:
	return posmod(hash(int(setup.get("seed", 0))), StackArt.SKIES.size())

func finish_height() -> float:
	return float(setup.get("finish", StackServer.FINISH))

# --- Simulation ------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var building := phase == StackServer.Phase.BUILD
	for lv in locals:
		var hex := false
		if lv.autopilot != null:
			lv.autopilot.drive(delta)
			hex = _curse_of(lv.id) >= 0 and lv.autopilot.wants_curse(delta)
		elif paused or hud.blocks_input():
			lv.tower.in_move = 0
			lv.tower.in_turn = 0
			lv.tower.in_drop = false
			lv.tower.in_micro = false
		else:
			hex = lv.read(delta)
		if hex and building:
			_send_hex(lv.id)
		lv.tower.step(delta)
		_events(lv.id, lv.tower, lv)
	for id: int in bots:
		var b: StackBot = bots[id]
		b.drive(delta)
		if building and _curse_of(id) >= 0 and bool(setup.get("hexes", true)) and b.wants_curse(delta):
			_send_hex(id)
		b.tower.step(delta)
		_events(id, b.tower, null)
	_state_in -= delta
	if _state_in <= 0.0:
		_state_in += STATE_INTERVAL
		_seq += 1
		for lv in locals:
			_send(lv.id, _state_msg(lv.tower), false)
		for id: int in bots:
			_send(id, _state_msg((bots[id] as StackBot).tower), false)
	if server != null:
		server.tick(delta)
		_sync_bots()

func _state_msg(t: StackTower) -> Array:
	var flags := (1 if t.gust_left > 0.0 else 0) | (2 if t.out else 0) | (int(clampf(t.hold_t, 0.0, 9.9) * 10.0) << 4)
	return [Proto.S_STATE, _seq, t.rows(), t.height, flags]

func _send(id: int, msg: Array, reliable := true) -> void:
	if id == Net.local_id:
		Net.send_to_host(msg, reliable)
	else:
		Net.send_from(id, msg, reliable)

func _curse_of(id: int) -> int:
	return int(board.get(id, {}).get("curse", -1))

## The rival a hex from `id` goes to: the tallest still building (race), or
## the one with the most lives, then height (survival).
func hex_target(id: int) -> int:
	var best := -1
	var best_score := -INF
	for oid: int in roster:
		if oid == id:
			continue
		var b: Dictionary = board.get(oid, {})
		var f := int(b.get("flags", 0))
		if f & (StackServer.BF_OUT | StackServer.BF_FINISHED | StackServer.BF_IMMUNE):
			continue
		var sc := float(b.get("height", 0.0))
		if mode() == "survival":
			sc += float(b.get("lives", 0)) * 100.0
		sc += _rng.randf() * 0.01
		if sc > best_score:
			best_score = sc
			best = oid
	return best

func _send_hex(id: int) -> void:
	var kind := _curse_of(id)
	var target := id if StackCurses.is_self(kind) else hex_target(id)
	if target < 0:
		return
	if board.has(id):
		board[id]["curse"] = -1  # until the host's next board says otherwise
	_send(id, [Proto.S_CURSE, target])

## Claims, sounds and effects from a tower's events.
func _events(id: int, t: StackTower, lv: StackLocal) -> void:
	var counting := phase == StackServer.Phase.BUILD and not t.practice
	var v: StackView = views.get(id)
	var loud := lv != null
	for e: Array in t.events:
		match e[0]:
			"drop":
				if counting:
					_send(id, [Proto.S_PLACED, int(e[1])])
				var p := t.pieces[t.pieces.size() - 1]
				if v != null:
					v.puff(Vector2(p.body.position.x, -p.body.position.y) / StackTower.PX, clampf(float(e[2]) / 6.0, 0.3, 1.2))
				if loud:
					Audio.flat("stack_land", clampf(-14.0 + float(e[2]) * 2.0, -14.0, -2.0), 0.08)
			"settled":
				if v != null:
					v.settle_flash(int(e[1]))
			"clean":
				if counting:
					_send(id, [Proto.S_CLEAN, int(e[1])])
				if loud:
					Audio.flat("stack_clean", -10.0, 0.0, 1.0 + 0.08 * mini(2, int(board.get(id, {}).get("charge", 0))))
			"lost":
				if counting:
					_send(id, [Proto.S_FALL, t.falls])
				_lost_seen += 1
				if v != null:
					v.debris(e[2], Color(1, 1, 1, 0.8))
				if loud:
					Audio.flat("stack_lost", -4.0, 0.06)
					# One life per collapse: the rest of the same collapse is free.
					var blame := _hex_blame(lv)
					if mode() == "survival" and counting and e.size() > 3 and bool(e[3]):
						var why := "knocked loose" if e.size() > 4 and bool(e[4]) else "slid off"
						if blame != "":
							why = "the %s hex did it" % blame
							lv.hex_blamed = true
						hud.big_for(lv, "-1 ♥" if t.lives > 0 else "NO LIVES LEFT", Color("#ff6b6b"), 1.8, why, "life")
					elif counting and blame != "" and not lv.hex_blamed:
						# Race: once per hex, so a newcomer knows why the tower fell.
						lv.hex_blamed = true
						hud.big_for(lv, "%s HEX" % blame, StackCurses.color_of(lv.hex_kind), 2.2, "knocked blocks off your tower")
			"finish":
				if counting:
					_send(id, [Proto.S_FINISH, float(e[1])])
			"hold":
				if loud and counting:
					Audio.flat("stack_hold", -8.0, 0.0, 1.0 + 0.15 * floorf(float(e[1])))
			"hold_lost":
				if loud and counting:
					hud.big_for(lv, "SLIPPED UNDER", Color("#ffb36b"), 1.0)
			"move":
				if loud:
					Audio.flat("stack_move", -16.0, 0.05)
					lv.moves += 1
			"turn":
				if loud:
					Audio.flat("stack_turn", -12.0, 0.05)
					lv.turns += 1
			"cursed":
				if v != null:
					v.hexed(int(e[1]))
			"out":
				if loud:
					Audio.flat("stack_out", -4.0)
	t.events.clear()

## Host: bot towers follow the roster.
func _sync_bots() -> void:
	for r: StackServer.Rec in server.players.values():
		if r.bot and not bots.has(r.id):
			var t := _new_tower()
			var b := StackBot.new(t, StackConfig.bot_skill(), r.id * 7 + 1)
			bots[r.id] = b
			_prime(t, r.id)
	for id: int in bots.keys():
		if not server.players.has(id):
			(bots[id] as StackBot).tower.queue_free()
			bots.erase(id)
			_drop_view(id)

## A new tower joins whatever phase it is.
func _prime(t: StackTower, id: int) -> void:
	match phase:
		StackServer.Phase.WARMUP:
			t.reset(_practice_seed(id), mode(), finish_height())
			t.practice = true
			t.start()
		_:
			t.reset(int(setup.get("seed", 1)), mode(), finish_height())
			if phase == StackServer.Phase.BUILD:
				t.practice = server == null or not server.players.has(id) or not (server.players[id] as StackServer.Rec).in_round
				t.start()

func _practice_seed(id: int) -> int:
	return int(setup.get("seed", 1)) * 31 + id

func all_towers() -> Array:
	var out: Array = []
	for lv in locals:
		out.append([lv.id, lv.tower])
	for id: int in bots:
		out.append([id, (bots[id] as StackBot).tower])
	return out

func _enter_phase(p: int) -> void:
	var old := phase
	phase = p as StackServer.Phase
	match phase:
		StackServer.Phase.WARMUP:
			for row: Array in all_towers():
				var t: StackTower = row[1]
				if not t.running:
					t.reset(_practice_seed(int(row[0])), mode(), finish_height())
					t.practice = true
					t.start()
		StackServer.Phase.COUNTDOWN:
			results.clear()
			_beeped = -1
			# Warm-up towers keep building through the count (no dead, empty
			# plinth); everything is reset to the round's deal at GO.
			for row: Array in all_towers():
				var t: StackTower = row[1]
				if not (t.running and t.practice):
					t.reset(int(setup.get("seed", 1)), mode(), finish_height())
			for id: int in views:
				var v: StackView = views[id]
				v.finished = false
				v.place = 0
				v.out = false
			hud.round_starting()
		StackServer.Phase.BUILD:
			for row: Array in all_towers():
				var t: StackTower = row[1]
				if old == StackServer.Phase.COUNTDOWN and t.practice:
					t.reset(int(setup.get("seed", 1)), mode(), finish_height())
				if not t.running:
					t.start()
			if old != StackServer.Phase.BUILD:
				Audio.flat("go", -4.0)
				for lv in locals:
					lv.hint_done = true
					hud.big_for(lv, "BUILD!" if mode() == "race" else "SURVIVE!", UiTheme.ACCENT_2, 0.9)
		StackServer.Phase.RESULTS:
			for row: Array in all_towers():
				(row[1] as StackTower).stop()
	_lan_tag()

# --- Views ------------------------------------------------------------------------------

func _view_for(id: int) -> StackView:
	if views.has(id):
		return views[id]
	var v := StackView.new()
	_panes.add_child(v)
	views[id] = v
	_layout()
	return v

func _drop_view(id: int) -> void:
	if views.has(id):
		(views[id] as StackView).queue_free()
		views.erase(id)
		_layout()

## Ids in pane order: local players, then everyone else by id.
func pane_ids() -> Array:
	var out: Array = []
	for lv in locals:
		out.append(lv.id)
	var others: Array = []
	for id: int in roster:
		if not is_local(id):
			others.append(id)
	others.sort()
	out.append_array(others)
	return out

static func pane_rects(n_local: int, n_rivals: int, sz: Vector2) -> Array[Rect2]:
	var g := 4.0
	var out: Array[Rect2] = []
	var share: float = RIVAL_SHARE[clampi(n_local, 1, 4)] if n_rivals > 0 else 0.0
	if n_rivals > 0 and n_local == 1:
		share = clampf(0.3 + 0.03 * n_rivals, 0.33, 0.52)
	var main_w := sz.x * (1.0 - share)
	var lw := (main_w - g * (n_local - 1)) / maxf(1.0, n_local)
	for i in range(n_local):
		out.append(Rect2(i * (lw + g), 0, lw, sz.y))
	if n_rivals > 0:
		var ax := main_w + g
		var aw := sz.x - ax
		var best_cols := 1
		var best := -1.0
		for cols in range(1, n_rivals + 1):
			var rows := int(ceil(float(n_rivals) / cols))
			var w := (aw - g * (cols - 1)) / cols
			var h := (sz.y - g * (rows - 1)) / rows
			var s := minf(w / 0.62, h)
			if s > best:
				best = s
				best_cols = cols
		var rows2 := int(ceil(float(n_rivals) / best_cols))
		var w2 := (aw - g * (best_cols - 1)) / best_cols
		var h2 := (sz.y - g * (rows2 - 1)) / rows2
		# A short last row widens its panes to fill it (no black corner).
		var last_n := n_rivals - (rows2 - 1) * best_cols
		var w_last := (aw - g * (last_n - 1)) / last_n
		for i in range(n_rivals):
			var row := i / best_cols
			var w := w_last if row == rows2 - 1 else w2
			out.append(Rect2(ax + (i % best_cols) * (w + g), row * (h2 + g), w, h2))
	return out

func _layout() -> void:
	var ids := pane_ids()
	var rects := pane_rects(locals.size(), ids.size() - locals.size(), get_viewport_rect().size)
	for i in range(ids.size()):
		var v: StackView = views.get(ids[i])
		if v != null and i < rects.size():
			v.position = rects[i].position
			v.size = rects[i].size
			v.big = i < locals.size()

func pane_rect(id: int) -> Rect2:
	var v: StackView = views.get(id)
	return Rect2(v.position, v.size) if v != null else Rect2()

func _process(delta: float) -> void:
	_elapsed += delta
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		_quit_summary()
		return
	phase_left = maxf(0.0, phase_left - delta)
	if phase == StackServer.Phase.COUNTDOWN:
		var n := int(ceil(phase_left))
		if n != _beeped and n >= 1 and n <= 3:
			_beeped = n
			Audio.flat("countdown", -5.0)
	var known := {}
	for id: int in pane_ids():
		known[id] = true
		var v := _view_for(id)
		_feed_view(id, v)
	for id: int in views.keys():
		if not known.has(id):
			_drop_view(id)

func _feed_view(id: int, v: StackView) -> void:
	var b: Dictionary = board.get(id, {})
	v.player_name = shown_name(id)
	v.sky = sky_theme()
	v.color = color_of(id)
	v.mode = mode()
	v.finish = finish_height()
	var f := int(b.get("flags", 0))
	v.charge = int(b.get("charge", 0))
	v.curse_ready = int(b.get("curse", -1))
	v.immune = (f & StackServer.BF_IMMUNE) != 0
	var t := tower_of(id)
	if t != null:
		v.mine = is_local(id)
		v.rows = t.rows()
		v.ghost = t.ghost() if v.mine else Vector2.INF
		v.height = t.height
		v.hold = t.hold_t if not t.practice else 0.0
		v.gust = t.gust_left
		v.gust_dir = t.gust_dir
		v.lives = t.lives if t.mode == "survival" else int(b.get("lives", 3))
		v.out = t.out
		if t.mode == "survival" and server == null and b.has("lives"):
			v.lives = mini(t.lives, int(b.lives))
	elif remote.has(id):
		var r: Dictionary = remote[id]
		v.mine = false
		v.rows = _interp(r)
		v.height = float(b.get("height", StackPieces.tower_height(r.cur)))
		var rf := int(r.flags)
		v.hold = float(rf >> 4) / 10.0
		v.gust = 1.0 if rf & 1 else 0.0
		v.lives = int(b.get("lives", 3))
		v.out = (f & StackServer.BF_OUT) != 0 or (rf & 2) != 0
	else:
		v.rows = PackedFloat32Array()
		v.height = 0.0
	if phase != StackServer.Phase.BUILD:
		v.hold = 0.0
	v.banner_sub = ""
	if v.out and is_local(id) and mode() == "survival" and phase == StackServer.Phase.BUILD:
		var left := 0
		for row: Array in standings():
			if not (int(row[3]) & StackServer.BF_OUT) and int(row[0]) != id:
				left += 1
		if left > 0:
			v.banner_sub = "%d %s still standing: watch who lasts" % [left, "tower" if left == 1 else "towers"]

## A relayed tower between its last two reports.
func _interp(r: Dictionary) -> PackedFloat32Array:
	var cur: PackedFloat32Array = r.cur
	var prev: PackedFloat32Array = r.prev
	var span := maxf(0.02, float(r.t1) - float(r.t0))
	var k := clampf((Net.now() - float(r.t1)) / span, 0.0, 1.0)
	if k >= 1.0 or prev.is_empty():
		return cur
	var idx := {}
	var i := 0
	while i + StackPieces.ROW <= prev.size():
		idx[int(prev[i])] = i
		i += StackPieces.ROW
	var out := cur.duplicate()
	i = 0
	while i + StackPieces.ROW <= cur.size():
		var j: int = idx.get(int(cur[i]), -1)
		if j >= 0:
			out[i + 2] = lerpf(prev[j + 2], cur[i + 2], k)
			out[i + 3] = lerpf(prev[j + 3], cur[i + 3], k)
			out[i + 4] = lerp_angle(prev[j + 4], cur[i + 4], k)
		i += StackPieces.ROW
	return out

## Standings for the HUD: [id, height, lives, flags], best first.
func standings() -> Array:
	var out: Array = []
	for id: int in roster:
		var b: Dictionary = board.get(id, {})
		var t := tower_of(id)
		var h := t.height if t != null else float(b.get("height", 0.0))
		out.append([id, h, int(b.get("lives", 3)), int(b.get("flags", 0))])
	var surv := mode() == "survival"
	out.sort_custom(func(a: Array, c: Array) -> bool:
		if surv and int(a[2]) != int(c[2]):
			return int(a[2]) > int(c[2])
		var fa := (int(a[3]) & StackServer.BF_FINISHED) != 0
		if not surv and fa != ((int(c[3]) & StackServer.BF_FINISHED) != 0):
			return fa
		return float(a[1]) > float(c[1]))
	return out

## 1 for the leader in standings().
func place_of(id: int) -> int:
	var st := standings()
	for i in range(st.size()):
		if int(st[i][0]) == id:
			return i + 1
	return st.size()

# --- Messages ----------------------------------------------------------------------------

func _take_welcome(state: Dictionary) -> void:
	setup = state.get("setup", setup)
	phase = int(state.get("phase", 0)) as StackServer.Phase
	phase_left = float(state.get("left", 0.0))
	for row: Array in state.get("roster", []):
		roster[int(row[0])] = {"name": str(row[1]), "color": int(row[2]), "bot": bool(row[3]), "wins": int(row[4])}

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if server != null and kind in Proto.FROM_CLIENT:
		server.handle(from, msg)
		return
	match kind:
		Proto.WELCOME:
			_take_welcome(msg[3])
			_enter_phase(phase)
			Net.send_to_host([Proto.S_LOOK, Settings.color_pref])
		Proto.JOINED:
			var id := int(msg[1])
			roster[id] = {"name": str(msg[2]), "color": int(msg[3]), "bot": bool(msg[4]), "wins": 0}
			if not bool(msg[4]) and not is_local(id):
				hud.feed("%s joined" % str(msg[2]), color_of(id))
		Proto.LEFT:
			var id := int(msg[1])
			if roster.has(id) and not bool(roster[id].bot):
				hud.feed("%s left" % name_of(id), UiTheme.MUTED)
			roster.erase(id)
			remote.erase(id)
			board.erase(id)
		Proto.S_COLOR:
			var id := int(msg[1])
			if roster.has(id):
				roster[id].color = int(msg[2])
		Proto.S_TOWER: _on_tower(msg)
		Proto.S_FLOW:
			phase_left = float(msg[2])
			if int(msg[1]) != int(phase) or int(msg[1]) == StackServer.Phase.COUNTDOWN:
				_enter_phase(int(msg[1]))
		Proto.S_SETUP:
			setup = msg[1]
			hud.setup_changed()
		Proto.S_BOARD: _on_board(msg[1])
		Proto.S_CURSED: _on_cursed(int(msg[1]), int(msg[2]), int(msg[3]))
		Proto.S_FINISHED:
			var id := int(msg[1])
			_finishes_seen += 1
			var v: StackView = views.get(id)
			if v != null:
				v.finished = true
				v.place = int(msg[2])
			var t := tower_of(id)
			if t != null:
				t.stop()
			var lv := local_by_id(id)
			if lv != null:
				lv.bigs.clear()
				hud.big_for(lv, "YOU HOLD THE RIBBON!" if int(msg[2]) == 1 else "FINISHED %s" % StackView._ordinal(int(msg[2])), StackArt.GOLD, 2.4)
				Audio.flat("stack_finish", -2.0)
			else:
				Audio.flat("stack_round", -8.0)
			var who := shown_name(id)
			hud.feed(("%s hold the ribbon!" if who == "YOU" else "%s holds the ribbon!") % who, color_of(id))
		Proto.S_OUT:
			var id := int(msg[1])
			_outs_seen += 1
			var t := tower_of(id)
			if t != null:
				t.knock_out()
			var v: StackView = views.get(id)
			if v != null:
				v.out = true
			var who_out := shown_name(id)
			hud.feed(("%s are out!" if who_out == "YOU" else "%s is out!") % who_out, UiTheme.MUTED)
			var lv := local_by_id(id)
			if lv != null:
				lv.bigs.clear()
				hud.big_for(lv, "OUT OF LIVES", Color("#ff6b6b"), 2.0)
		Proto.S_REJECT: _on_reject(int(msg[1]), int(msg[2]))
		Proto.S_RESULTS:
			results = msg[1]
			match_over = bool(msg[2])
			_rounds_seen += 1
			for row: Array in results:
				if roster.has(int(row[0])):
					roster[int(row[0])].wins = int(row[7])
			hud.show_results()
			_results_shown = Time.get_ticks_msec()
			if not results.is_empty():
				var win_id := int(results[0][0])
				Audio.flat("stack_win" if is_local(win_id) else "stack_round", -3.0)
				if is_local(win_id) and match_over and not Settings.bot:
					StackConfig.match_wins += 1
					StackConfig.save()
				if match_over:
					_report_ladder()
			for lv in locals:
				var t := lv.tower
				if not Settings.bot:
					StackConfig.record_height(t.height)

## A quick match against bots is over: tell the SkillLadder whether the
## local player won it. Only a quick game hosted here, with nobody in it but
## this machine's player and bots (not couch, LAN guests or a party).
func _report_ladder() -> void:
	if not StackConfig.quick or server == null or Party.active() or locals.size() != 1:
		return
	if int(setup.get("match", 1)) == _ladder_match:
		return  # once per match
	_ladder_match = int(setup.get("match", 1))
	for r: StackServer.Rec in server.players.values():
		if not r.bot and not is_local(r.id):
			return
	var need := int(setup.get("wins", 3))
	var won := false
	for row: Array in results:
		if is_local(int(row[0])) and int(row[7]) >= need:
			won = true
	var level := SkillLadder.report("stack", won)
	print("[stack-ladder] quick match %s, next level %d" % ["won" if won else "lost", level])

func _on_bot_message(id: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.S_REJECT: _on_reject(int(msg[1]), int(msg[2]))

func _on_reject(id: int, what: int) -> void:
	_rejects_seen += 1
	var t := tower_of(id)
	if t == null:
		return
	if what == StackServer.R_FINISH:
		t.finished = false
		t.hold_t = 0.0
		var lv := local_by_id(id)
		if lv != null:
			hud.big_for(lv, "NOT YET: HOLD IT!", Color("#ffb36b"), 1.4)

func _on_tower(msg: Array) -> void:
	var id := int(msg[1])
	if is_local(id) or bots.has(id):
		return
	_towers_seen += 1
	var rows: PackedFloat32Array = msg[3]
	var r: Dictionary = remote.get(id, {})
	var t := Net.now()
	if r.is_empty():
		r = {"prev": PackedFloat32Array(), "cur": rows, "t0": t - STATE_INTERVAL, "t1": t, "flags": int(msg[4])}
	else:
		r.prev = r.cur
		r.cur = rows
		r.t0 = r.t1
		r.t1 = t
		r.flags = int(msg[4])
	remote[id] = r

func _on_board(rows: Array) -> void:
	for row: Array in rows:
		var id := int(row[StackServer.B_ID])
		var old: Dictionary = board.get(id, {})
		var b := {"height": float(row[StackServer.B_HEIGHT]), "lives": int(row[StackServer.B_LIVES]), "charge": int(row[StackServer.B_CHARGE]),
			"curse": int(row[StackServer.B_CURSE]), "placed": int(row[StackServer.B_PLACED]), "flags": int(row[StackServer.B_FLAGS])}
		board[id] = b
		var lv := local_by_id(id)
		if lv != null and int(old.get("curse", -1)) < 0 and int(b.curse) >= 0:
			Audio.flat("stack_charged", -6.0)
			var kind := int(b.curse)
			var first := not lv.told_kinds.has(kind)
			# The first time a newcomer holds each hex, what sending it does.
			var how := "press %s" % StackLocal.hex_key(lv.device)
			if first:
				lv.told_kinds[kind] = true
				how += ": " + StackCurses.SEND_BLURBS[kind]
			hud.big_for(lv, "HEX READY: %s" % StackCurses.name_of(kind), StackCurses.color_of(kind), 3.2 if first else 1.6, how, "ready")
		elif lv != null and int(old.get("curse", -1)) >= 0 and int(b.curse) < 0:
			lv.drop_big("ready")
		var t := tower_of(id)
		if t != null and mode() == "survival" and phase == StackServer.Phase.BUILD and int(b.flags) & StackServer.BF_OUT:
			t.knock_out()

func _on_cursed(from: int, to: int, kind: int) -> void:
	_hexes_seen += 1
	var t := tower_of(to)
	if t != null:
		t.curse(kind)
	var v: StackView = views.get(to)
	if v != null and t == null:
		v.hexed(kind)
	if from == to:
		var self_lv := local_by_id(to)
		if self_lv != null:
			Audio.flat("stack_hex_send", -5.0)
			self_lv.drop_big("ready")
			hud.big_for(self_lv, "CAST %s!" % StackCurses.name_of(kind), StackCurses.color_of(kind), 1.8, StackCurses.BLURBS[kind], "sent")
		if is_local(from) or standings().size() <= 4:
			hud.feed("%s cast %s" % [shown_name(from), StackCurses.name_of(kind)], StackCurses.color_of(kind))
		return
	var lv := local_by_id(to)
	if lv != null:
		Audio.flat("stack_hex_hit", -3.0)
		lv.hex_kind = kind
		lv.hex_t = hud.now()
		lv.hex_blamed = false
		var what: String = StackCurses.BLURBS[kind]
		if not lv.told_got:
			# The first hex a newcomer gets: where they come from.
			lv.told_got = true
			what += ". Rivals earn hexes with clean drops, and so do you"
		hud.big_for(lv, "%s FROM %s!" % [StackCurses.name_of(kind), name_of(from).to_upper()], StackCurses.color_of(kind), 3.6 if what.length() > 30 else 2.6, what, "hit")
		if kind == StackCurses.GUST:
			Audio.flat("stack_gust", -6.0)
	var by := local_by_id(from)
	if by != null:
		Audio.flat("stack_hex_send", -5.0)
		by.drop_big("ready")
		hud.big_for(by, "SENT %s → %s" % [StackCurses.name_of(kind), name_of(to).to_upper()], StackCurses.color_of(kind), 1.6, "", "sent")
	# A big table sends a hex every couple of seconds: the feed keeps to the
	# ones you sent or got (rival panes still flash when they are hit).
	if is_local(from) or is_local(to) or standings().size() <= 4:
		hud.feed("%s hexed %s: %s" % [shown_name(from), shown_name(to), StackCurses.name_of(kind)], StackCurses.color_of(kind))

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred(MENU)

func leave_game() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred(MENU)

## A party host on the match results: ESC / B takes everyone back to the
## party view (instead of the pause menu).
func party_host_back() -> bool:
	return match_over and phase == StackServer.Phase.RESULTS and server != null and Party.active()

func _unhandled_input(event: InputEvent) -> void:
	if party_host_back() and (event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel")) \
			and Time.get_ticks_msec() - _results_shown > 900:
		get_viewport().set_input_as_handled()
		leave_game()
		return
	if event.is_action_pressed("pause"):
		hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if phase == StackServer.Phase.RESULTS and not results.is_empty() and _is_continue(event) \
			and Time.get_ticks_msec() - _results_shown > 900:
		get_viewport().set_input_as_handled()
		if server != null:
			server.skip_results()
		else:
			results.clear()
	elif server != null and phase == StackServer.Phase.WARMUP and _is_start(event):
		server.skip_warmup()

static func _is_continue(event: InputEvent) -> bool:
	if event.is_echo():
		return false
	var k := event as InputEventKey
	if k != null and k.pressed and k.physical_keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		return true
	var j := event as InputEventJoypadButton
	return j != null and j.pressed and j.button_index in [JOY_BUTTON_A, JOY_BUTTON_START]

## Space, or START on a pad, ends the warm-up (Enter is a couch hex key).
static func _is_start(event: InputEvent) -> bool:
	if event.is_echo():
		return false
	var k := event as InputEventKey
	if k != null and k.pressed and k.physical_keycode == KEY_SPACE:
		return true
	var j := event as InputEventJoypadButton
	return j != null and j.pressed and j.button_index == JOY_BUTTON_BACK

func _quit_summary() -> void:
	Settings.quit_after = 0.0
	print("[stack-summary] id %d mode %s phase %d towers_seen %d remote %d hexes %d finishes %d rounds %d outs %d rejects %d lost %d roster %d locals %d bots %d dropped %d fps %d" % [
		Net.local_id, mode(), phase, _towers_seen, remote.size(), _hexes_seen, _finishes_seen, _rounds_seen, _outs_seen,
		_rejects_seen, _lost_seen, roster.size(), locals.size(), bots.size(), Net.dropped_messages, Engine.get_frames_per_second()])
	for lv in locals:
		var t := lv.tower
		print("[stack-local] P%d %s id %d height %.2f placed %d falls %d lives %d out %s" % [lv.slot + 1, lv.device, lv.id, t.height, t.placed, t.falls, t.lives, str(t.out)])
	if server != null:
		print("[stack-host-summary] " + server.summary())
	Audio.quit_game()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and server != null:
		print("[stack-host] ", server.summary())
