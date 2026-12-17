class_name MatchLoop
extends Node
## Every peer: the loop around matches as the player sees and hears it
## (the host decides it all in MatchFlow). Handles the match loop messages
## (60-69) the arena routes here:
##   FLOW     phase timer; vote screen, countdown 3-2-1-GO
##   RESULTS  ranking and award cards for the results screen
##   VOTES    vote options and live tallies
##   MAP      rebuild the world in place (arena.change_map)
##   LOOK_SET colour and hat of a player
##   EMOTED   a bubble above the player (or on the results screen)
## and sends LOOK after the welcome and VOTE from the vote screen. Also: the
## final minute (callout, stinger, final_loop music), a fresh arena track each
## match, and the soft fog's client side (who just fired, gunfire markers).

## Final minute: announced once per match at this many seconds left.
const FINAL_MINUTE := 60.0
const FINAL_COLOR := Color("#ff7a3a")

var arena: Node  # arena.gd
## Seconds left in the results / vote / countdown phase (real time: the
## match-end slow motion does not stretch it).
var phase_left: float:
	get:
		return maxf(0.0, _phase_end - Net.now())
	set(v):
		_phase_end = Net.now() + v
var _phase_end := 0.0
## The phase of the last FLOW (MATCH may move arena.phase first).
var _flow_phase := -1
## RESULTS rows (validated, MatchStats.results_rows): [id, name, color, hat,
## bot, kills, deaths, award, value, team, score].
var results: Array = []
var winner := -1
## Vote options (map ids, MatchFlow.RANDOM last) and player id -> option.
var options := PackedStringArray()
var votes := {}
var my_vote := -1
var _final := false
var _last_left := 0.0  # time_left last frame (the final minute is a crossing)
var _second := -1
## Soft fog: id -> Net.now() of that player's last shot we heard of.
var _fired := {}
var _revealing := {}  # id -> shown through the fog last time asked (visual test log)
## Test log: phases and maps seen, results received.
var _log_phases := PackedStringArray()
var _log_maps := PackedStringArray()
var _results_seen := 0

func setup(arena_node: Node) -> void:
	arena = arena_node
	name = "MatchLoop"
	_log_maps.append(str(arena.get("map_id")))
	arena.connect("map_changed", func() -> void: _log_maps.append(str(arena.get("map_id"))))

func _hud() -> Node:
	return arena.get("hud")

func _phase() -> int:
	return int(arena.get("phase"))

# --- Messages ----------------------------------------------------------------

func handle(msg: Array) -> void:
	match int(msg[0]):
		Proto.FLOW: _on_flow(int(msg[1]), float(msg[2]))
		Proto.RESULTS: _on_results(int(msg[1]), msg[2])
		Proto.VOTES: _on_votes(msg[1], msg[2])
		Proto.MAP: _on_map(str(msg[1]), str(msg[2]))
		Proto.LOOK_SET: _on_look_set(int(msg[1]), int(msg[2]), int(msg[3]))
		Proto.EMOTED: _on_emoted(int(msg[1]), int(msg[2]))

## The welcome: everyone's hats, the phase timer, results or a vote under
## way; then our own look goes to the host.
func welcome(state: Dictionary) -> void:
	var players: Dictionary = arena.get("players")
	for row: Variant in state.get("looks", []):
		if row is Array and (row as Array).size() == 3:
			var p: Player = players.get(int(row[0]))
			if p != null:
				p.set_look(int(row[1]), int(row[2]))
	var f: Variant = state.get("flow", {})
	if f is Dictionary:
		var flow: Dictionary = f
		phase_left = float(flow.get("left", 0.0))
		_on_results(int(flow.get("winner", -1)), flow.get("results", []))
		var opts: Variant = flow.get("options", PackedStringArray())
		var flat: Variant = flow.get("votes", PackedInt32Array())
		if opts is PackedStringArray and flat is PackedInt32Array:
			_on_votes(opts, flat)
	_log_phase(_phase())
	print("[loop] id=%d welcome looks %s" % [Net.local_id, _looks_text()])
	_flow_phase = _phase()
	match _phase():
		MatchServer.Phase.VOTE: _hud().call("show_vote")
		MatchServer.Phase.COUNTDOWN: _countdown().start(phase_left, _map_name())
	if Net.is_client():
		Net.send_to_host([Proto.LOOK, Settings.color_pref, Settings.hat])

func _on_flow(p: int, left: float) -> void:
	var old := _phase()
	phase_left = left
	if p == _flow_phase:
		return  # the same phase, a new end time (everyone has voted)
	_flow_phase = p
	arena.set("phase", p)
	_second = ceili(left)
	_log_phase(p)
	match p:
		MatchServer.Phase.ENDED:
			if Settings.bot and randf() < 0.5:
				_later(randf_range(2.0, 8.0), func() -> void: _hud().get("emote_picker").call("play", 2))
		MatchServer.Phase.VOTE:
			my_vote = -1
			_hud().call("show_vote")
			if Settings.bot:
				# An AI-driven test player votes like a host bot.
				_later(randf_range(1.0, 6.0), func() -> void:
					if not options.is_empty():
						vote(randi() % options.size()))
		MatchServer.Phase.COUNTDOWN:
			_hud().call("hide_results")
			_countdown().start(left, _map_name())
		MatchServer.Phase.PLAYING:
			if old == MatchServer.Phase.COUNTDOWN:
				_countdown().go()
				# A match of a minute or less never crosses the minute: it is all
				# final minute, announced just after GO.
				var t: float = arena.get("time_left")
				if not _final and t > 0.0 and t <= FINAL_MINUTE + 0.5:
					_final = true
					_later(1.0, _final_minute)
				if Settings.bot:
					# The AI-driven test player says hi at GO (emote coverage).
					_later(0.8, func() -> void: _hud().get("emote_picker").call("play", 1))

func _on_results(win: int, rows: Variant) -> void:
	if not rows is Array:
		return
	var clean := []
	for row: Variant in rows:
		if row is Array and _valid_row(row):
			clean.append(row)
	if clean.is_empty() and not (rows as Array).is_empty():
		return
	results = clean
	winner = win
	if clean.is_empty():
		return
	_results_seen += 1
	var lines := PackedStringArray()
	for r: Array in clean:
		lines.append("%s=%s" % [r[1], MatchStats.title(int(r[7]))])
	print("[loop] id=%d results winner=%d %s" % [Net.local_id, win, ", ".join(lines)])
	_hud().call("results_changed")

static func _valid_row(r: Array) -> bool:
	if r.size() != 11:
		return false
	var types := [TYPE_INT, TYPE_STRING, TYPE_INT, TYPE_INT, TYPE_BOOL, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_INT, TYPE_INT]
	for i in range(types.size()):
		if typeof(r[i]) != types[i]:
			return false
	return true

func _on_votes(opts: PackedStringArray, flat: PackedInt32Array) -> void:
	options = opts
	votes.clear()
	for i in range(0, flat.size() - 1, 2):
		if flat[i + 1] >= 0 and flat[i + 1] < options.size():
			votes[flat[i]] = flat[i + 1]
	if votes.has(Net.local_id):
		my_vote = int(votes[Net.local_id])
	_hud().call("votes_changed")

func _on_map(id: String, new_mode: String) -> void:
	arena.call("change_map", id, new_mode)

func _on_look_set(id: int, color: int, hat: int) -> void:
	var p: Player = (arena.get("players") as Dictionary).get(id)
	if p != null:
		p.set_look(color, hat)
		print("[loop] id=%d look %s color=%d hat=%d" % [Net.local_id, p.player_name, color, p.hat])

func _on_emoted(id: int, emote: int) -> void:
	var p: Player = (arena.get("players") as Dictionary).get(id)
	if p == null or emote < 1 or emote > Emotes.COUNT:
		return
	print("[loop] id=%d emote %s %s" % [Net.local_id, p.player_name, Emotes.label(emote)])
	if bool(_hud().call("emote_on_screens", id, emote)):
		Audio.flat(Emotes.sound(emote), -8.0, 0.04)
		return
	if p.alive:
		Emotes.show_on(p, emote)

## Sends our vote (the vote screen: click, 1-4, D-pad + A).
func vote(option: int) -> void:
	if _phase() != MatchServer.Phase.VOTE or option < 0 or option >= options.size():
		return
	my_vote = option
	Net.send_to_host([Proto.VOTE, option])
	_hud().call("votes_changed")

## MATCH: a fresh match begins (scores reset; the countdown follows).
func match_started() -> void:
	_final = false
	_last_left = 0.0
	var tracks: Array = Audio.ARENA_TRACKS.duplicate()
	tracks.erase(Audio.current_track())
	Audio.play_music(tracks.pick_random() if not tracks.is_empty() else Audio.DEFAULT_TRACK, 1.5)

# --- Soft fog ------------------------------------------------------------------

## SHOT_FX of another player: it shows through the fog for a moment, and a
## shot we cannot see (or off screen) within range gets an edge marker.
func shot_heard(p: Player, origin: Vector2) -> void:
	_fired[p.id] = Net.now()
	var me: Player = arena.get("local_player")
	if me == null or not me.alive or p == me:
		return
	if me.global_position.distance_to(origin) > SoftFog.GUNFIRE_RANGE:
		return
	var gunfire: Control = _hud().get("gunfire")
	if gunfire != null:
		gunfire.call("add", origin, p.color, p.seen())
		_shot_log("gunfire %s seen=%s" % [p.player_name, p.seen()])

## Is `p` shown through the fog from `eye` (fired just now, or very close)?
func revealed(p: Player, eye: Vector2) -> bool:
	var r := SoftFog.client_reveals(eye, p.global_position, float(_fired.get(p.id, -100.0)), Net.now())
	if r != bool(_revealing.get(p.id, false)):
		_revealing[p.id] = r
		var at := p.get_global_transform_with_canvas().origin
		var on_screen := get_viewport().get_visible_rect().has_point(at)
		_shot_log("reveal %s %s at %s" % [p.player_name, "on" if r else "off", "screen" if on_screen else "edge"])
	return r

## Event log for visual test runs (--screenshot), to pick the right shots.
static func _shot_log(text: String) -> void:
	if Settings.screenshot_path != "":
		print("[loop] t=%.2f %s" % [Time.get_ticks_msec() / 1000.0, text])

# --- Frame -------------------------------------------------------------------

## Runs `f` after `seconds` of real time (dropped with the arena).
func _later(seconds: float, f: Callable) -> void:
	var t := Timer.new()
	t.one_shot = true
	t.wait_time = seconds
	t.ignore_time_scale = true
	add_child(t)
	t.timeout.connect(func() -> void:
		t.queue_free()
		f.call())
	t.start()

func _process(_delta: float) -> void:
	var p := _phase()
	if p == MatchServer.Phase.VOTE:
		var s := ceili(phase_left)
		if s != _second and s > 0:
			_second = s
			Audio.flat("vote_tick", -8.0 if s > 3 else -3.0, 0.0, 1.0 if s > 3 else 1.12)
	if p == MatchServer.Phase.PLAYING:
		# Announced when the clock crosses a minute (a 1-minute match at GO,
		# see _on_flow; not when joining with less than a minute left).
		var t: float = arena.get("time_left")
		if not _final and _last_left > FINAL_MINUTE and t <= FINAL_MINUTE and t > 0.0:
			_final = true
			_final_minute()
		_last_left = t

## The final minute was announced this match (the HUD clock turns orange).
func in_final_minute() -> bool:
	return _final and _phase() == MatchServer.Phase.PLAYING

func _final_minute() -> void:
	_hud().call("callout", "1 MINUTE LEFT", FINAL_COLOR, true)
	Audio.flat("final_minute", 0.0)
	Audio.play_music("final_loop", 2.0)
	print("[loop] id=%d final minute" % Net.local_id)

func _countdown() -> Node:
	return _hud().get("countdown")

func _map_name() -> String:
	var m: MapData = arena.get("map")
	return m.name if m != null else ""

func _log_phase(p: int) -> void:
	var text := MatchFlow.phase_name(p)
	if _log_phases.is_empty() or _log_phases[-1] != text:
		_log_phases.append(text)
		print("[loop] id=%d phase %s %.0fs at %.1fs" % [Net.local_id, text, phase_left, Time.get_ticks_msec() / 1000.0])

## One line for the test summary (--quit-after).
func print_summary() -> void:
	print("[loop] id=%d phases=%s maps=%s results=%d" % [Net.local_id, ">".join(_log_phases), ">".join(_log_maps), _results_seen])
	print("[loop] id=%d looks %s" % [Net.local_id, _looks_text()])

func _looks_text() -> String:
	var looks := PackedStringArray()
	for p: Player in (arena.get("players") as Dictionary).values():
		looks.append("%s:c%d/h%d" % [p.player_name, p.color_index, p.hat])
	looks.sort()
	return " ".join(looks)
