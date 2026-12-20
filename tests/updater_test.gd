extends SceneTree
## The updater's version and compatibility rules (headless, no network):
##
##   $GODOT --headless --path . -s res://tests/updater_test.gd
##
## Version order (numeric parts, a leading "v", missing parts as 0), the
## manifest check (same Godot build hash prefix and RUNTIME, nothing else),
## and that the editor never updates. Prints one `[updater]` line; exit code
## 1 on failure.

var U: GDScript
var failures: Array[String] = []
var checked := 0

func _initialize() -> void:
	U = load("res://scripts/app/updater.gd")
	for c: Array in [["1.0.1", "1.0.0", true], ["1.10.0", "1.9.9", true], ["v2.0", "1.99.99", true],
			["1.0", "1.0.0", false], ["1.0.0", "1.0.0", false], ["1.0.0", "1.0.1", false],
			["0.9", "v1.0", false], ["1.2.3.1", "1.2.3", true], ["", "0.0.1", false]]:
		_expect(U.newer(c[0], c[1]) == c[2], "newer(%s, %s) != %s" % c)
	var h := "7c97c2977abcdef0123456789"
	var rt: int = U.RUNTIME
	_expect(U.compatible({"engine": "7c97c2977", "runtime": rt}, h), "same build refused")
	_expect(not U.compatible({"engine": "7c97c2978", "runtime": rt}, h), "other Godot build accepted")
	_expect(not U.compatible({"engine": "7c97c2977", "runtime": rt + 1}, h), "other RUNTIME accepted")
	_expect(not U.compatible({"engine": "", "runtime": rt}, h), "empty engine accepted")
	_expect(not U.compatible({"engine": "7c9", "runtime": rt}, h), "too short engine hash accepted")
	_expect(not U.compatible({}, h), "empty manifest accepted")
	_expect(not U.enabled(), "updater enabled outside an exported build")
	_expect(U.platform() != "", "no platform key for " + OS.get_name())
	_expect(U.current() != "0.0.0", "application/config/version missing")
	print("[updater] checked=%d passed=%s failed=%d %s" % [checked, str(failures.is_empty()), failures.size(),
		"; ".join(failures)])
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

func _expect(ok: bool, what: String) -> void:
	checked += 1
	if not ok:
		failures.append(what)
