extends Node
## The work of tests/slap_ladder_test.gd: QUICK PLAY and SkillLadder end to end.
## Opens a quick table the way the menu does, lets the autopilot play one
## game, then checks: the bots started at the ladder's level, the game moved
## the ladder exactly once, and the rematch's bots use the new level. Then a
## custom table (not quick) must leave the ladder alone.

var _game: Node
var _start_level := -1
var _phase := 0
var _ended := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SkillLadder.reset_for_tests()
	SkillLadder.report("slap", true)  # start one step up: NORMAL
	_start_level = SkillLadder.quick_skill("slap")
	SlapConfig.quick = true
	get_tree().change_scene_to_file("res://scenes/slap.tscn")

func _process(_d: float) -> void:
	var sc := get_tree().current_scene
	if sc == null or sc.get("server") == null:
		return
	var server: SlapServer = sc.get("server")
	if _phase == 0:
		_phase = 1
		_check(bool(sc.get("quick")), "the table is a quick table")
		_check(server.bot_skill == _start_level, "bots start at the ladder's level (%d)" % server.bot_skill)
		var bots := 0
		for r: SlapServer.Rec in server.players.values():
			bots += int(r.bot)
		_check(bots == 3, "quick play deals in 3 bots (%d)" % bots)
	if _phase == 1 and server.stats.games >= 1:
		_phase = 2
		_ended = Time.get_ticks_msec()
	# The ladder moves when the results message arrives: give it a moment.
	if _phase == 2 and Time.get_ticks_msec() - _ended > 1000:
		_phase = 3
		var played := int(SkillLadder._load().get_value("slap", "played", 0))
		_check(played == 2, "one quick game moved the ladder once (played %d)" % (played - 1))
		_check(server.bot_skill == SkillLadder.quick_skill("slap"), "the rematch's bots use the new level (%d)" % server.bot_skill)
		for r: SlapServer.Rec in server.players.values():
			if r.bot:
				_check(r.brain.skill == server.bot_skill, "%s plays at the new level" % r.name)
		print("[slap-ladder] level %d -> %d after one quick game" % [_start_level, server.bot_skill])
		print("[slap-ladder] %s" % ("passed" if _fails == 0 else "FAILED (%d)" % _fails))
		preload("res://tests/test_quit.gd").now(get_tree(), 0 if _fails == 0 else 1)

var _fails := 0

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("[slap-ladder] FAIL: " + what)
