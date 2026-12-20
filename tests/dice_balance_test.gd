extends SceneTree
## Bluffline balance, headless: a model of a person (scripts/dice/dice_human.gd,
## the judgement the key-pressing playtest model uses) against tables of
## easy, normal and hard bots, 80 matches each. Prints the person's average
## place and win rate; no pass/fail.
##
##   $GODOT --headless --path . -s res://tests/dice_balance_test.gd -- --balance

func _initialize() -> void:
	root.add_child.call_deferred((load("res://tests/dice_check.gd") as GDScript).new())
