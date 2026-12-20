class_name ModeView
extends Node2D
## The game mode as every peer (the host included) sees it: mirrors the
## host's mode state (Proto.MODE and the welcome's copy), team colours
## (TEAM), the bounty and leader flags of snapshot rows, and turns the
## host's KILL_EVENT and MODE_EVENT into callouts and sounds. Draws the live
## King of the Hill zone above the fog with the next one's preview, puts a
## crown / bounty marker (StatusMarker) on players, and hands an owner its
## Gun Game gun when a LOADOUT names one. Bots, the HUD (ModeHud) and the
## owner's shots ask it about teams, the hill and scores.
##
## Presentation and queries only; the rules are the host's GameMode. It
## listens to Net after the arena, so players, kills and loadouts are
## already applied when it sees a message.

const STREAKS := {3: ["ON FIRE", Color("#ff8a3a")], 5: ["RAMPAGE", Color("#ff4a3a")],
	8: ["UNSTOPPABLE", Color("#c46bff")], 12: ["LEGENDARY", Color("#ffd34a")]}
const FIRST_BLOOD := Color("#ff5a4a")
const BOUNTY_COLOR := Color("#ff8a2a")
const REVENGE_COLOR := Color("#ff5ad0")
const GOLD := Color("#ffd34a")
const LEVEL_COLOR := Color("#5ee06a")
const MINE_COLOR := Color("#5ee06a")
const CONTEST_COLOR := Color("#ff9a3a")
const HILL_COLOR := MapFeature.HILL_COLOR
const STATUS_FLAGS := Proto.FLAG_BOUNTY | Proto.FLAG_LEADER
## A gun held this long against its tier counts as a mismatch (tests).
const MISMATCH_GRACE := 1.5
const CONTEST_SOUND_EVERY := 2.0

var arena: Node  # arena.gd
var mode := "ffa"
var limit := 15
var leader := -1
var teams := {}  # id -> [team, shade]
var team_score := [0, 0]
var win_team := GameMode.NO_TEAM
var tiers := {}  # Gun Game: id -> tier
var tier_weapons := PackedInt32Array()
var zones: Array = []  # King of the Hill: {rect, center}
var hill := -1
var next_hill := -1
var points := {}
var holder := ModeKoth.EMPTY
## Sudden death after a tied finish (GameMode.overtime).
var overtime := false
## Test counters: DAMAGE between teammates (must stay 0), seconds an owned
## player held another gun than its tier's, kill events seen.
var ff_damage := 0
var wrong_gun_time := 0.0
var events_seen := {}
var _flags := {}  # id -> bounty / leader snapshot flags
var _move_at := 0.0  # Net.now() when the hill moves
var _t := 0.0
var _contest_cd := 0.0
var _mismatch := {}  # id -> seconds holding the wrong gun
var _features: Array = []
var _flag_tex: Texture2D
var _font: Font

func setup(arena_node: Node) -> void:
	arena = arena_node
	name = "Modes"
	mode = str(arena.get("mode"))
	z_index = 11  # above the fog (9) and the walls (10): the hill shows through
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	_flag_tex = Fx.tex("hill_flag")
	_font = ThemeDB.fallback_font
	map_changed()
	arena.connect("map_changed", map_changed)
	Net.message.connect(_on_message)
	Net.bot_message.connect(_on_bot_message)

## The map's part (again after the map vote rebuilt the world): hill zones
## and their pads, Gun Game's hidden gun pickups.
func map_changed() -> void:
	if mode == "koth":
		zones = ModeKoth.zones_for(arena.get("map"))
		_features = (arena.get("map_features") as Dictionary).get("hills", [])
		_light_features()
	if mode == "gun":
		tier_weapons = ModeGun.tier_weapons()
		limit = tier_weapons.size()
		for k: Pickup in arena.get("pickups"):
			if ModeGun.weapon_pickup(k.kind):
				k.visible = false

# --- Queries ---------------------------------------------------------------------

func team_of(pid: int) -> int:
	var row: Array = teams.get(pid, [])
	return int(row[0]) if not row.is_empty() else GameMode.NO_TEAM

## Same team (never true outside team modes).
func allies(a: int, b: int) -> bool:
	var t := team_of(a)
	return a != b and t != GameMode.NO_TEAM and t == team_of(b)

## The owner's shot rays skip itself and its teammates (friendly fire off).
func shot_exclude(p: Player) -> Array[RID]:
	var out: Array[RID] = [p.get_rid()]
	if team_of(p.id) != GameMode.NO_TEAM:
		for other: Player in arena.call("all_players"):
			if other != p and allies(p.id, other.id):
				out.append(other.get_rid())
	return out

func flags_of(pid: int) -> int:
	return int(_flags.get(pid, 0))

## Bounty players show through the fog of war (the host sends them always).
func seen_through_fog(p: Player) -> bool:
	return p.alive and (flags_of(p.id) & Proto.FLAG_BOUNTY) != 0

func respawn_delay() -> float:
	return GameMode.respawn_delay_for(mode)

## May players take this pickup kind in this mode (bots ask)?
func allows_pickup(kind: String) -> bool:
	return mode != "gun" or not ModeGun.weapon_pickup(kind)

## The live hill zone (an empty rect outside King of the Hill).
func hill_rect() -> Rect2:
	if mode != "koth" or hill < 0 or hill >= zones.size():
		return Rect2()
	return zones[hill].rect

func next_rect() -> Rect2:
	if mode != "koth" or next_hill < 0 or next_hill >= zones.size():
		return Rect2()
	return zones[next_hill].rect

func hill_move_in() -> float:
	return maxf(0.0, _move_at - Net.now())

func tier_of(pid: int) -> int:
	return int(tiers.get(pid, 0))

func tier_weapon(tier: int) -> int:
	if tier_weapons.is_empty():
		return Weapons.PISTOL
	return tier_weapons[clampi(tier, 0, tier_weapons.size() - 1)]

## A player's score in this mode (frags, tier, hill points).
func score_of(p: Player) -> int:
	match mode:
		"gun": return tier_of(p.id)
		"koth": return int(points.get(p.id, 0))
	return p.kills

func team_players(team: int) -> Array:
	var out: Array = []
	for p: Player in arena.call("all_players"):
		if team_of(p.id) == team:
			out.append(p)
	return out

# --- Messages --------------------------------------------------------------------

func _on_message(_from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.JOINED: decorate(arena.players.get(int(msg[1])))
		Proto.LEFT: _forget(int(msg[1]))
		Proto.SNAP: _read_flags(msg[3])
		Proto.DAMAGE:
			if allies(int(msg[1]), int(msg[2])):
				ff_damage += 1
		Proto.KILL: _flags.erase(int(msg[1]))
		Proto.LOADOUT: _hold(arena.get("local_player"), int(msg[4]))
		Proto.MATCH: _on_match(int(msg[1]))
		Proto.MODE: apply_state(msg[1])
		Proto.TEAM: set_team(int(msg[1]), int(msg[2]), int(msg[3]))
		Proto.KILL_EVENT: _on_kill_event(msg)
		Proto.MODE_EVENT: _on_mode_event(int(msg[1]), int(msg[2]), int(msg[3]))

## Host: the authority's messages to one of its bots.
func _on_bot_message(id: int, msg: Array) -> void:
	if int(msg[0]) == Proto.LOADOUT:
		_hold(arena.players.get(id), int(msg[4]))

func _on_welcome(state: Dictionary) -> void:
	var ms: Variant = state.get("mode_state", {})
	if ms is Dictionary:
		var roster: Variant = (ms as Dictionary).get("teams", {})
		if roster is Dictionary:
			for pid: Variant in roster:
				var row: Variant = roster[pid]
				if typeof(pid) == TYPE_INT and row is Array and (row as Array).size() == 2:
					teams[pid] = [int(row[0]), int(row[1])]
		apply_state(ms)
	for p: Player in arena.call("all_players"):
		decorate(p)

## The host's mode state (GameMode.state()).
func apply_state(d: Dictionary) -> void:
	limit = int(d.get("limit", limit))
	leader = int(d.get("leader", -1))
	var ot := bool(d.get("overtime", false))
	if ot and not overtime:
		_callout("OVERTIME", GOLD, true)
		_callout(overtime_rule(), GOLD, false)
		Audio.flat("final_minute", 0.0)
	overtime = ot
	match mode:
		"tdm":
			var ts: Variant = d.get("team_score")
			if ts is Array and (ts as Array).size() == 2:
				team_score = [int(ts[0]), int(ts[1])]
			win_team = int(d.get("win_team", GameMode.NO_TEAM))
		"gun":
			tiers = _int_dict(d.get("tiers"))
			var w: Variant = d.get("weapons")
			if w is PackedInt32Array and not (w as PackedInt32Array).is_empty():
				tier_weapons = w
		"koth":
			var fresh := _int_dict(d.get("points"))
			var me: Player = arena.get("local_player")
			if me != null and int(fresh.get(me.id, 0)) > int(points.get(me.id, 0)):
				Audio.flat("hill_capture", -9.0)
			points = fresh
			var was := holder
			holder = int(d.get("holder", ModeKoth.EMPTY))
			if holder == ModeKoth.CONTESTED and was != ModeKoth.CONTESTED and _local_on_hill():
				_contest_cd = 0.0
			hill = int(d.get("hill", hill))
			next_hill = int(d.get("next", -1))
			_move_at = Net.now() + float(d.get("move_in", 0.0))
			_light_features()

## What breaks the tie in overtime, for the callout and the HUD's goal line.
func overtime_rule() -> String:
	match mode:
		"tdm": return "Next team frag wins"
		"gun": return "Next tier up wins"
		"koth": return "Next hill point wins"
	return "Next frag wins"

func set_team(pid: int, team: int, shade: int) -> void:
	var before := team_of(pid)
	teams[pid] = [team, shade]
	var p: Player = arena.players.get(pid)
	if p != null:
		_apply_team(p)
	if p != null and p == arena.get("local_player") and team != before and team > 0:
		arena.hud.call("callout", "%s TEAM" % GameMode.TEAM_NAMES[team], GameMode.TEAM_TINT[team], false)

func decorate(p: Player) -> void:
	if p == null:
		return
	if not p.has_meta("mode_marker"):
		var m := StatusMarker.new()
		m.setup(p, self)
		p.add_child(m)
		p.set_meta("mode_marker", m)
	_apply_team(p)

func _apply_team(p: Player) -> void:
	var team := team_of(p.id)
	if team != GameMode.NO_TEAM:
		p.recolor(GameMode.team_color(team, int(teams[p.id][1])), GameMode.TEAM_TINT[team])

func _forget(pid: int) -> void:
	teams.erase(pid)
	_flags.erase(pid)
	_mismatch.erase(pid)

func _read_flags(rows: Array) -> void:
	if rows.size() % Proto.ROW_SIZE != 0:
		return
	for i in range(0, rows.size(), Proto.ROW_SIZE):
		if typeof(rows[i]) == TYPE_INT and typeof(rows[i + 4]) == TYPE_INT:
			_flags[rows[i]] = int(rows[i + 4]) & STATUS_FLAGS

## Gun Game: the host handed this owner a gun; hold it now.
func _hold(p: Player, w: int) -> void:
	if p != null and p.owned and p.alive and Weapons.valid_id(w) and p.owns(w):
		p.switch_weapon(w)

func _on_match(phase: int) -> void:
	if phase != MatchServer.Phase.ENDED:
		# A new match (it opens with the countdown, MatchFlow).
		_flags.clear()
		_mismatch.clear()
		events_seen.clear()
	elif Settings.automated():
		# Every peer's final standings, to compare with the host's (tests).
		print("[mode-end] id=%d %s" % [Net.local_id, summary()])

# --- Callouts --------------------------------------------------------------------

func _callout(text: String, color: Color, big: bool) -> void:
	arena.hud.call("callout", text, color, big)

## A shutdown's bonus frag is dropped when it would pass the Deathmatch
## limit (GameMode.bonus_room), so the winning shutdown says no "+1".
func _bonus_counted(frags: int) -> bool:
	return mode != "ffa" or frags < limit

func _on_kill_event(msg: Array) -> void:
	var victim: Player = arena.players.get(int(msg[1]))
	var killer: Player = arena.players.get(int(msg[2]))
	var ev := int(msg[3])
	var streak := int(msg[4])
	if killer != null:
		killer.kills = int(msg[6])
	for bit: int in [GameMode.EV_FIRST_BLOOD, GameMode.EV_REVENGE, GameMode.EV_SHUTDOWN, GameMode.EV_BOUNTY_ON,
			GameMode.EV_STREAK, GameMode.EV_MERCY]:
		if ev & bit:
			events_seen[bit] = int(events_seen.get(bit, 0)) + 1
	var me: Player = arena.get("local_player")
	if me == null or killer == null:
		return
	var mine := killer == me and victim != me
	var kname := killer.player_name.to_upper()
	var vname := victim.shown_name().to_upper() if victim != null else "?"
	var kcolor := killer.color.lerp(Color.WHITE, 0.3)
	if ev & GameMode.EV_FIRST_BLOOD:
		if mine:
			_callout("FIRST BLOOD", FIRST_BLOOD, true)
		else:
			_callout("FIRST BLOOD · %s" % kname, kcolor, false)
	if ev & GameMode.EV_REVENGE:
		if mine:
			_callout("REVENGE", REVENGE_COLOR, true)
			Audio.flat("revenge", -3.0)
		elif victim == me:
			arena.hud.call("notice", "%s took revenge" % killer.player_name, REVENGE_COLOR)
	if ev & GameMode.EV_SHUTDOWN:
		if mine:
			_callout("SHUTDOWN  +1" if _bonus_counted(int(msg[6])) else "SHUTDOWN", BOUNTY_COLOR, true)
			Audio.flat("shutdown", -2.0)
		else:
			_callout("%s SHUT DOWN %s" % [kname, vname], BOUNTY_COLOR, false)
			Audio.flat("shutdown", -12.0)
	if ev & GameMode.EV_STREAK and STREAKS.has(streak):
		var s: Array = STREAKS[streak]
		if mine:
			_callout(s[0], s[1], true)
		elif streak >= 5:
			_callout("%s · %s" % [kname, s[0]], s[1], false)
	if ev & GameMode.EV_BOUNTY_ON:
		if mine:
			_callout("BOUNTY ON YOU", BOUNTY_COLOR, true)
			Audio.flat("bounty_on", -3.0)
		else:
			_callout("BOUNTY ON %s" % kname, BOUNTY_COLOR, false)
			Audio.flat("bounty_on", -12.0)
	if ev & GameMode.EV_MERCY and victim == me:
		arena.hud.call("notice", "Comeback: +%d armor on respawn" % GameMode.MERCY_ARMOR, Color("#4aa8ff"))

func _on_mode_event(kind: int, pid: int, value: int) -> void:
	var me: Player = arena.get("local_player")
	var p: Player = arena.players.get(pid)
	match kind:
		GameMode.ME_LEVEL_UP:
			tiers[pid] = value
			var last := value >= tier_weapons.size() - 1
			var gun := str(Weapons.def(tier_weapon(value)).name)
			if p != null and p == me:
				if last:
					_callout("FINAL WEAPON", GOLD, true)
					Audio.flat("final_tier", -2.0)
				else:
					_callout("LEVEL UP", LEVEL_COLOR, true)
					Audio.flat("levelup", -3.0)
				arena.hud.call("notice", "Tier %d · %s" % [value + 1, gun], GOLD)
			elif last and p != null:
				_callout("%s HAS THE %s" % [p.player_name.to_upper(), gun], GOLD, false)
				Audio.flat("final_tier", -12.0)
		GameMode.ME_DEMOTED:
			tiers[pid] = value
			if p != null and p == me:
				_callout("DEMOTED", Color("#ff5a4a"), true)
				Audio.flat("demoted", -3.0)
		GameMode.ME_HILL_MOVED:
			hill = pid
			next_hill = -1
			holder = ModeKoth.EMPTY
			_move_at = Net.now() + ModeKoth.MOVE_EVERY
			_light_features()
			_callout("HILL MOVED", HILL_COLOR, true)
			Audio.flat("hill_moved", -3.0)
		GameMode.ME_LEAD:
			if pid > 0 and pid < GameMode.TEAM_NAMES.size():
				_callout("%s TEAM TAKES THE LEAD" % GameMode.TEAM_NAMES[pid], GameMode.TEAM_TINT[pid], false)
				Audio.flat("team_point", -5.0)

# --- Frame -------------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	if mode == "koth":
		queue_redraw()
		_contest_cd -= delta
		if holder == ModeKoth.CONTESTED and _contest_cd <= 0.0 and _local_on_hill():
			_contest_cd = CONTEST_SOUND_EVERY
			Audio.flat("hill_contested", -6.0)
	elif mode == "gun":
		_check_guns(delta)

## Gun Game test check: owned players hold their tier's gun.
func _check_guns(delta: float) -> void:
	for p: Player in arena.call("all_players"):
		if not p.owned or not p.alive:
			continue
		var wrong := p.weapon != tier_weapon(tier_of(p.id))
		var run := float(_mismatch.get(p.id, 0.0)) + delta if wrong else 0.0
		_mismatch[p.id] = run
		if run > MISMATCH_GRACE:
			wrong_gun_time += delta

func _local_on_hill() -> bool:
	var me: Player = arena.get("local_player")
	return me != null and me.alive and hill_rect().has_point(me.global_position)

func _light_features() -> void:
	for i in range(_features.size()):
		(_features[i] as MapFeature).set_active(i == hill)

## The live hill (pulsing outline, flag, colour by who holds it) and the
## next one (blinking dashes and a countdown), above the fog.
func _draw() -> void:
	if mode != "koth":
		return
	if next_hill >= 0 and next_hill < zones.size() and next_hill != hill:
		_draw_next(zones[next_hill].rect)
	if hill >= 0 and hill < zones.size():
		_draw_hill(zones[hill].rect, zones[hill].center)

func _hill_color() -> Color:
	var me: Player = arena.get("local_player")
	if holder == ModeKoth.CONTESTED:
		return CONTEST_COLOR.lerp(Color.WHITE, 0.5 + 0.5 * sin(_t * 14.0))
	if holder >= 0 and me != null and holder == me.id:
		return MINE_COLOR
	var p: Player = arena.players.get(holder) if holder >= 0 else null
	return p.color.lerp(Color.WHITE, 0.2) if p != null else HILL_COLOR

func _draw_hill(r: Rect2, center: Vector2) -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	var c := _hill_color()
	draw_rect(r, Color(c, 0.07 + 0.06 * pulse))
	draw_rect(r.grow(-3.0), Color(c, 0.55 + 0.4 * pulse), false, 4.0)
	draw_rect(r.grow(6.0 + 6.0 * pulse), Color(c, 0.35 * (1.0 - pulse)), false, 2.0)
	var bob := sin(_t * 2.2) * 4.0
	var size := _flag_tex.get_size() * 1.25
	draw_texture_rect(_flag_tex, Rect2(center - Vector2(size.x * 0.35, size.y * 0.85 - bob), size), false)

func _draw_next(r: Rect2) -> void:
	var on := fmod(_t, 0.8) < 0.55
	var c := Color(HILL_COLOR, 0.75 if on else 0.3)
	var dash := 14.0
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in range(4):
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var length := a.distance_to(b)
		var d := (b - a) / length
		var s := 0.0
		while s < length:
			draw_line(a + d * s, a + d * minf(length, s + dash), c, 3.0)
			s += dash * 2.0
	var text := "NEXT HILL · %d" % ceili(hill_move_in())
	var w := 220.0
	draw_string(_font, Vector2(r.get_center().x - w / 2.0, r.position.y - 10.0), text, HORIZONTAL_ALIGNMENT_CENTER, w,
		18, Color(HILL_COLOR, 0.95))

# --- Test summary -------------------------------------------------------------------

## One line per peer, laid out like the host's GameMode.summary() fields.
func summary() -> String:
	var lead: Player = arena.players.get(leader)
	var head := "%s limit=%d leader=%s" % [mode, limit, lead.player_name if lead != null else "-"]
	var frags := _scores(func(p: Player) -> int: return p.kills)
	var ev := "events fb=%d revenge=%d shutdown=%d bounty=%d streak=%d mercy=%d" % [
		events_seen.get(GameMode.EV_FIRST_BLOOD, 0), events_seen.get(GameMode.EV_REVENGE, 0),
		events_seen.get(GameMode.EV_SHUTDOWN, 0), events_seen.get(GameMode.EV_BOUNTY_ON, 0),
		events_seen.get(GameMode.EV_STREAK, 0), events_seen.get(GameMode.EV_MERCY, 0)]
	match mode:
		"tdm":
			return "%s red=%d blue=%d teams=%s frags=%s ff_damage=%d %s" % [head, team_score[0], team_score[1],
				_scores(func(p: Player) -> int: return team_of(p.id)), frags, ff_damage, ev]
		"gun":
			return "%s tiers=%s frags=%s wrong_gun_s=%.1f %s" % [head, _scores(func(p: Player) -> int: return tier_of(p.id)),
				frags, wrong_gun_time, ev]
		"koth":
			return "%s hill=%d points=%s frags=%s %s" % [head, hill,
				_scores(func(p: Player) -> int: return int(points.get(p.id, 0))), frags, ev]
	return "%s frags=%s %s" % [head, frags, ev]

func _scores(value: Callable) -> String:
	var rows: Array = []
	for p: Player in arena.call("all_players"):
		rows.append("%s:%d" % [p.player_name, int(value.call(p))])
	rows.sort()
	return ",".join(rows)

static func _int_dict(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for k: Variant in v:
			if typeof(k) == TYPE_INT:
				out[k] = int(v[k])
	return out
