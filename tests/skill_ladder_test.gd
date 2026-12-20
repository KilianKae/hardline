extends SceneTree
## SkillLadder: easy first, a win steps up, two losses step down.
##   $GODOT --headless --path . -s res://tests/skill_ladder_test.gd

func _init() -> void:
	var fails := []
	SkillLadder.reset_for_tests()
	var g := "test_game"
	if SkillLadder.quick_skill(g) != SkillLadder.EASY: fails.append("starts easy")
	SkillLadder.report(g, true)
	if SkillLadder.quick_skill(g) != SkillLadder.NORMAL: fails.append("win steps up")
	SkillLadder.report(g, true)
	SkillLadder.report(g, true)
	if SkillLadder.quick_skill(g) != SkillLadder.HARD: fails.append("caps at hard")
	SkillLadder.report(g, false)
	if SkillLadder.quick_skill(g) != SkillLadder.HARD: fails.append("one loss keeps the level")
	SkillLadder.report(g, false)
	if SkillLadder.quick_skill(g) != SkillLadder.NORMAL: fails.append("two losses step down")
	SkillLadder.report(g, false)
	SkillLadder.report(g, true)
	if SkillLadder.quick_skill(g) != SkillLadder.HARD: fails.append("a win resets the loss count and steps up")
	if SkillLadder.quick_skill("other") != SkillLadder.EASY: fails.append("per game")
	print("[ladder] passed=%s failed=%d %s" % [fails.is_empty(), fails.size(), "; ".join(fails)])
	preload("res://tests/test_quit.gd").now(self, 0 if fails.is_empty() else 1)
