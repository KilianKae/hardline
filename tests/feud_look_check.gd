extends RefCounted
## See feud_look_test.gd.

const D = preload("res://scripts/feud/feud_data.gd")
var _failed := 0

func ok(what: String, good: bool) -> void:
	print(("ok    " if good else "FAIL  ") + what)
	if not good:
		_failed += 1

func run(tree: SceneTree) -> int:
	FeudConfig.ensure()
	var vp := tree.root
	var plain := [vp.msaa_3d, vp.scaling_3d_scale]
	var sim := FeudSim.new()
	sim.start(5, 0)
	var view := FeudView.new()
	FeudConfig.quality = 1
	tree.root.add_child(view)
	view.setup(sim)
	ok("Balanced smooths edges", vp.msaa_3d == Viewport.MSAA_2X)
	ok("Balanced grows grass", not view._lawn.is_empty())
	# Every tree and stone is where its tile is, in a square that reaches round it.
	var lost := 0
	var things := 0
	for t: Vector2i in view._growth:
		for e: Array in view._growth[t]:
			things += 1
			var place := (e[0] as MultiMesh).get_instance_transform(e[1])
			var at := place.origin
			if not place.is_equal_approx(e[2]) or Vector2(at.x, at.z).distance_to(FeudMap.center(t)) > 2.0 or not (e[0] as MultiMesh).custom_aabb.has_point(at):
				lost += 1
	ok("%d trees and stones stand on their own tiles (%d do not)" % [things, lost], things > 500 and lost == 0)
	# A felled tree goes, and only that one.
	var tile: Vector2i = view._growth.keys()[0]
	var gone: Array = (view._growth[tile] as Array).duplicate()
	view._uproot(tile, sim.map.at(tile))
	for i in 80:
		view._draw_falling(0.05)
	ok("what is cleared disappears", gone.all(func(e: Array) -> bool: return (e[0] as MultiMesh).get_instance_transform(e[1]).basis.x.length() < 0.001))
	for q in FeudLook.LEVELS.size():
		FeudConfig.quality = q
		view.redress()
		ok("%s: grass %s, smoothing %d" % [FeudLook.NAMES[q], not view._lawn.is_empty(), vp.msaa_3d],
			view._lawn.is_empty() == (int(FeudLook.LEVELS[q].grass) == 0) and vp.msaa_3d == FeudLook.LEVELS[q].msaa and view._env.ssao_enabled == FeudLook.LEVELS[q].ssao)
	# The models keep the figure shader's rules.
	for m: Array in [["spearman", FeudMeshes.soldier(D.Unit.SPEARS), [0, 1, 2, 3]], ["spearman far off", FeudMeshes.soldier(D.Unit.SPEARS, true), [0, 1, 2, 3]],
			["farm", FeudMeshes.building(D.Build.FARM, 0), [0, 4]], ["farm with barn", FeudMeshes.building(D.Build.FARM, 1), [0, 4]], ["farm with mill", FeudMeshes.building(D.Build.FARM, 2), [0, 4]]]:
		var a := (m[1] as Mesh).surface_get_arrays(0)
		var parts := {}
		var cloth := 0
		for i in (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
			parts[roundi((a[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[i].x)] = true
			cloth += int((a[Mesh.ARRAY_COLOR] as PackedColorArray)[i].a < 0.5)
		var have := parts.keys()
		have.sort()
		ok("%s: moving parts %s, cloth in the side's colour" % [m[0], have], have == m[2] and cloth > 0 and (m[1] as Mesh).get_aabb().position.y > -0.3)
	view.seen_from(120.0, 1.0)
	ok("plainer soldiers from high above", (view._men[D.Unit.SPEARS] as MultiMesh).mesh == FeudMeshes.soldier(D.Unit.SPEARS, true))
	view.seen_from(30.0)
	ok("and the fine ones again close by", (view._men[D.Unit.SPEARS] as MultiMesh).mesh == FeudMeshes.soldier(D.Unit.SPEARS))
	view.queue_free()
	await tree.process_frame
	await tree.process_frame
	ok("the window is as the other games know it", [vp.msaa_3d, vp.scaling_3d_scale] == plain)
	print("feud_look: %s" % ("ALL OK" if _failed == 0 else "%d FAILED" % _failed))
	return 0 if _failed == 0 else 1
