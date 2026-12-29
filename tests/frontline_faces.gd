extends SceneTree
## Card faces must finish painting even when the scene that asked for them goes away halfway.
## Needs a real renderer: tools/godot_quiet.sh --path . -s res://tests/frontline_faces.gd

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var fails := 0
	await process_frame
	# Loaded here, not by name: the autoloads they use do not exist when this file compiles.
	var faces: GDScript = load("res://scripts/frontline/front_faces.gd")
	var cards: GDScript = load("res://scripts/frontline/front_cards.gd")
	var ids: Array = [cards.UP + cards.C_ROCKET_TROOPER, cards.UP + cards.C_AEGIS_CORE]
	var menu := Node.new()
	root.add_child(menu)
	faces.bake(menu)
	await process_frame
	menu.free()
	fails += await _expect("the standard set", func() -> bool: return faces.ready() and faces.cards.has(cards.C_AEGIS_CORE))
	var game := Node.new()
	root.add_child(game)
	faces.need(game, ids)
	await process_frame
	game.free()
	fails += await _expect("upgraded cards", func() -> bool:
		return ids.all(func(id: int) -> bool: return faces.cards.has(id) and faces.tokens.has(id)))
	print("[frontline_faces] %s" % ("ALL PASSED" if fails == 0 else "%d FAILURES" % fails))
	quit(mini(fails, 1))

func _expect(what: String, done: Callable) -> int:
	for _i in range(300):
		if done.call():
			return 0
		await process_frame
	print("[FAIL] %s should be painted after the scene is gone" % what)
	return 1
