extends Node
## See frontline_look.gd.

var _t := 0.0
var _at: Array[float] = [3.0]
var _out := "/tmp/look"
var _page := ""
var _n := 0
var _press: Array[String] = []
var _march := false
var _end := ""      # win, loss or fall: how the battle is decided
var _ended := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var until := -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--step="):
			until = FrontWar.Step.keys().find(a.substr(7).to_upper())
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--at="):
			_at.clear()
			for s in a.substr(5).split(","):
				_at.append(float(s))
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--page="):
			_page = a.substr(7)
		elif a.begins_with("--war="):
			var w := a.substr(6).split_floats(",")
			FrontConfig.war = demo_war(int(w[0]), int(w[1]), int(w[2]), int(w[3]) if w.size() > 3 else 1, 7, until)
			_march = until >= 0
			FrontConfig.wars_won = int(w[4]) if w.size() > 4 else 0
			FrontConfig.war_best = 1 if FrontConfig.wars_won > 0 else -1
		elif a.begins_with("--end="):
			_end = a.substr(6)
		elif a.begins_with("--press="):
			_press.append(a.substr(8))

func _process(delta: float) -> void:
	_t += delta
	var s := get_tree().current_scene
	if _page != "" and _t > 1.0 and s != null and s.has_method("_open_page"):
		s._open_page(_page)
		_page = ""
		for text in _press:
			for b: Node in s.find_children("*", "Button", true, false):
				if (b as Button).text == text and (b as Button).is_visible_in_tree():
					(b as Button).pressed.emit()
	if _march and _t > 1.0 and s != null and s.has_method("send_ready") and s.phase == FrontServer.Phase.CAMP:
		s.send_ready()  # out of the warcamp, to what the war waits for
		_march = false
	if _end != "" and not _march and s != null and s.has_method("send_ready"):
		var srv: FrontWarServer = s.server
		if _ended == 0.0 and s.phase == FrontServer.Phase.PLAY and _t > 5.0:
			_ended = _t
			srv.war.lives = 1 if _end == "fall" else srv.war.lives
			for i in range(srv.band().heroes + 1):
				srv.band().seats[i].crowns = 2 if (i < srv.band().heroes) == (_end == "win") else 0
			srv.band().match_over = true
			srv._enter_results()
		elif _ended > 0.0 and _t > _ended + 6.0:
			s.send_ready()  # past the result, to what follows
			_end = ""
	draw_anyway()
	if _n < _at.size() and _t >= _at[_n]:
		save(get_viewport(), "%s_%02d.png" % [_out, _n])
		_n += 1
		if _n == _at.size():
			get_tree().quit()

## A war with this many stops of `act` behind it, played by its own rules. Every battle is
## won. With `until` it goes on to the next time the war waits for that step.
static func demo_war(act: int, stops: int, heroes: int, grade := 1, p_seed := 7, until := -1) -> FrontWar:
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var war := FrontWar.create(grade, p_seed)
	var who: Array = []
	for i in range(heroes):
		who.append(war.enlist(["Kestrel", "Corvin", "Wren", "Bram"][i], i, i > 0, who, rng))
	war.begun = true
	for _i in range(400):
		if until >= 0 and (war.over or war.act > act):
			return demo_war(act, stops, heroes, grade, p_seed + 1, until)  # it was not on that way
		if until >= 0 and war.act == act and war.trail.size() >= stops and war.todo(who) == until:
			break
		if until < 0 and war.act == act and war.trail.size() >= stops and (stops == 0 or war.cleared):
			break
		step(war, who, rng)
	return war

## Answers whatever the war waits for, in the simplest way.
static func step(war: FrontWar, who: Array, rng: RandomNumberGenerator, win := true) -> void:
	match war.todo(who):
		FrontWar.Step.SPOILS:
			for i: int in who:
				if not (war.heroes[i].run as FrontRun).reward.is_empty():
					war.take(i, 0)
		FrontWar.Step.SHRINE: war.take_relic(war.shrine[0])
		FrontWar.Step.REST:
			var rests := {}
			for i: int in who:
				rests[i] = FrontWar.Camp.REST
			war.rest(rests, rng)
		FrontWar.Step.EVENT:
			var options: Array = FrontCampaign.EVENTS[war.tale].options
			for i in range(options.size()):
				if war.can_choose(i, who):
					war.choose_event(i, who, rng)
					break
		FrontWar.Step.MARKET: war.finish_stop()
		FrontWar.Step.BATTLE:
			war.report(win, rng)
			if win and not war.over:
				war.make_rewards(who, rng)
			elif not win:
				war.learn(who, rng)
		FrontWar.Step.ROAD: war.travel(war.roads[0], who, rng)

static var _drawn := -1

## Call once per frame.
static func draw_anyway() -> void:
	if Engine.get_frames_drawn() == _drawn:
		RenderingServer.force_draw(false)
	_drawn = Engine.get_frames_drawn()

static func save(vp: Viewport, path: String) -> void:
	var img := vp.get_texture().get_image()
	if vp.use_hdr_2d:
		img.linear_to_srgb()
	img.convert(Image.FORMAT_RGB8)
	if path.ends_with(".jpg"):
		img.save_jpg(path, 0.88)
	else:
		img.save_png(path)
