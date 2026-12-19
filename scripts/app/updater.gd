extends Node
## Self-update from GitHub Releases (autoload `Updater`).
##
## Only exported builds update. A few seconds after start the game asks
## GitHub for the newest release of REPO. When it is newer than this build
## (`application/config/version`), the release's `manifest.json` says
## whether the executable you have can run it:
##
## - Same Godot build (commit hash) and same RUNTIME: the game downloads only
##   this platform's game data (`Hardline-<version>-<platform>.pck`) next to
##   its own `Hardline.pck`, checks the SHA-256 and swaps it in. macOS and
##   Linux swap at once (the running game keeps reading the old file); on
##   Windows, where an open file cannot be replaced, a small batch file does
##   it right after the game quits. The menu offers RESTART; otherwise the new
##   version simply starts next time.
## - Anything else (a new Godot version, new native add-ons, a game folder we
##   may not write to): the menu says a new build is out, with a button that
##   opens the release page.
##
## (Official export templates refuse `--main-pack`, so the data has to live
## where the executable looks for it: beside it, or in Contents/Resources of
## the macOS app.) Nothing here ever blocks the game: without network the
## menu simply shows nothing.
##
## Command line (after `--`):
##   --no-update            never check
##   --update-api=<url>     ask this server instead of api.github.com (tests)
##
## Publish a release with tools/release.sh.

signal changed

## The GitHub repository (owner/name) whose releases ship the game. It must be
## public: the game asks without logging in.
const REPO := "KilianKae/hardline"
## Bump when a release needs a new executable because the native add-ons
## (addons/) changed; a new Godot version is noticed on its own.
## tools/release.sh refuses to publish when the add-ons changed but this did not.
const RUNTIME := 1
const API := "https://api.github.com"
const CHECK_DELAY := 2.0
const TIMEOUT := 20.0
const MENU_SCENES := ["res://scenes/main.tscn", "res://scenes/games_hub.tscn"]

enum Status { OFF, IDLE, CHECKING, DOWNLOADING, READY, MANUAL, LATEST, FAILED }

var status := Status.OFF
## Newest release version seen ("1.2.0"), and its page on GitHub.
var latest := ""
var release_url := ""
var error := ""

var _http: HTTPRequest
## Windows: a verified `.new` pack waits beside the old one for the game to quit.
var _pending := false
var _run_after := false
var _layer: CanvasLayer
var _panel: PanelContainer
var _text: Label
var _action: Button

# --- versions and compatibility (static: tests call these) ---

static func current() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))

## "1.10.0" > "1.9.2"; a leading "v" is ignored; missing parts count as 0.
static func newer(a: String, b: String) -> bool:
	var pa := a.trim_prefix("v").split(".")
	var pb := b.trim_prefix("v").split(".")
	for i in range(maxi(pa.size(), pb.size())):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return x > y
	return false

static func platform() -> String:
	match OS.get_name():
		"macOS": return "macos"
		"Windows": return "windows"
		"Linux": return "linux"
	return ""

## Whether the executable running this code can run game data made for
## `manifest`: same Godot build, same RUNTIME. This code always matches its
## executable (it is the data the executable shipped with, or a download that
## passed this check), so its RUNTIME is the executable's.
static func compatible(manifest: Dictionary, engine_hash: String = "") -> bool:
	if engine_hash == "":
		engine_hash = str(Engine.get_version_info().get("hash", ""))
	var want := str(manifest.get("engine", ""))
	return want.length() >= 7 and engine_hash.begins_with(want) and int(manifest.get("runtime", -1)) == RUNTIME

static func enabled() -> bool:
	return OS.has_feature("template") and platform() != "" and not "--no-update" in OS.get_cmdline_user_args()

## Where the executable loads its game data from ("" if it is not a separate
## file, e.g. embedded in the executable).
static func main_pack() -> String:
	var exe := OS.get_executable_path()
	var name := exe.get_file().get_basename() + ".pck"
	var path := exe.get_base_dir().path_join(name)
	if OS.get_name() == "macOS":
		path = exe.get_base_dir().path_join("../Resources").simplify_path().path_join(name)
	return path if FileAccess.file_exists(path) else ""

# --- startup ---

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not enabled():
		set_process(false)
		return
	status = Status.IDLE
	var pack := main_pack()
	# A swap that did not happen last time (the game crashed, or the batch
	# file failed): try again when this run quits.
	_pending = OS.get_name() == "Windows" and pack != "" and FileAccess.file_exists(pack + ".new")
	_build_banner()
	get_tree().create_timer(CHECK_DELAY).timeout.connect(check)

func _exit_tree() -> void:
	if _pending:
		_swap_after_exit(_run_after)

# --- checking and downloading ---

func api_base() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--update-api="):
			return arg.trim_prefix("--update-api=").trim_suffix("/")
	return API

func check() -> void:
	if status == Status.CHECKING or status == Status.DOWNLOADING or status == Status.READY or Settings.automated():
		return
	_set_status(Status.CHECKING)
	var rel := await _get_json(api_base() + "/repos/%s/releases/latest" % REPO)
	if rel.is_empty():
		_fail("no release info")
		return
	latest = str(rel.get("tag_name", "")).trim_prefix("v")
	release_url = str(rel.get("html_url", "https://github.com/%s/releases" % REPO))
	var assets := {}
	for a: Variant in rel.get("assets", []):
		if a is Dictionary:
			assets[str(a.get("name", ""))] = str(a.get("browser_download_url", ""))
	if not newer(latest, current()):
		_set_status(Status.LATEST)
		return
	var target := main_pack()
	if not assets.has("manifest.json") or target == "" or not _writable(target.get_base_dir()):
		_set_status(Status.MANUAL)
		return
	var man := await _get_json(assets["manifest.json"])
	var packs: Variant = man.get("packs")
	var pack: Variant = (packs as Dictionary).get(platform()) if packs is Dictionary else null
	if str(man.get("version", "")) != latest or not compatible(man) or not pack is Dictionary \
			or not assets.has(str(pack.get("file", ""))):
		_set_status(Status.MANUAL)
		return
	var sha := str(pack.get("sha256", "")).to_lower()
	var staged := target + ".new"
	if _pending and FileAccess.get_sha256(staged) == sha:
		_set_status(Status.READY)
		return
	var part := target + ".download"
	_set_status(Status.DOWNLOADING)
	var got: Variant = await _request(assets[str(pack.file)], part)
	var ok := got != null
	if not ok or FileAccess.get_sha256(part) != sha:
		DirAccess.remove_absolute(part)
		_fail("download failed" if not ok else "download damaged")
		return
	if OS.get_name() == "Windows":
		DirAccess.remove_absolute(staged)
		ok = DirAccess.rename_absolute(part, staged) == OK
		_pending = ok
	else:
		# rename() replaces the file in one step; this process keeps the old one open.
		ok = DirAccess.rename_absolute(part, target) == OK
	if not ok:
		DirAccess.remove_absolute(part)
		_fail("could not install the update")
		return
	_set_status(Status.READY)

## Quit and start the new version.
func restart() -> void:
	if status != Status.READY:
		return
	if _pending:
		_run_after = true  # the batch file starts the game once the pack is swapped
	else:
		OS.create_instance(PackedStringArray())
	get_tree().quit()

func open_release_page() -> void:
	OS.shell_open(release_url)

## Windows: a hidden batch file waits for this process to end, moves the new
## pack over the old one and (after RESTART) starts the game again.
func _swap_after_exit(run: bool) -> void:
	_pending = false
	var target := main_pack()
	if target == "":
		return
	var win := func(p: String) -> String: return p.replace("/", "\\")
	var pid := str(OS.get_process_id())
	var lines := PackedStringArray([
		"@echo off",
		"set n=0",
		":wait",
		"tasklist /FI \"PID eq %s\" 2>nul | find \"%s\" >nul" % [pid, pid],
		"if not errorlevel 1 (",
		"  set /a n+=1",
		"  if %n% lss 60 ( ping -n 2 127.0.0.1 >nul & goto wait )",
		")",
		"move /y \"%s\" \"%s\" >nul" % [win.call(target + ".new"), win.call(target)],
	])
	if run:
		lines.append("start \"\" \"%s\"" % win.call(OS.get_executable_path()))
	lines.append("(goto) 2>nul & del \"%~f0\"")
	var bat := ProjectSettings.globalize_path("user://apply_update.bat")
	var f := FileAccess.open(bat, FileAccess.WRITE)
	if f == null:
		return
	f.store_string("\r\n".join(lines) + "\r\n")
	f.close()
	OS.create_process("cmd.exe", PackedStringArray(["/c", win.call(bat)]))

func _writable(dir: String) -> bool:
	var probe := dir.path_join(".hardline_write_test")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	DirAccess.remove_absolute(probe)
	return true

func _get_json(url: String) -> Dictionary:
	var body: Variant = await _request(url, "")
	if not body is PackedByteArray:
		return {}
	var data: Variant = JSON.parse_string((body as PackedByteArray).get_string_from_utf8())
	return data if data is Dictionary else {}

## GET `url` (following GitHub's redirects to its file host); the body, or
## true when it went to `to_file`; null on any failure.
func _request(url: String, to_file: String) -> Variant:
	if _http == null:
		_http = HTTPRequest.new()
		add_child(_http)
	_http.download_file = to_file
	_http.timeout = 0.0 if to_file != "" else TIMEOUT
	var headers := PackedStringArray(["User-Agent: Hardline-updater", "Accept: application/vnd.github+json"])
	if _http.request(url, headers) != OK:
		return null
	var r: Array = await _http.request_completed
	if int(r[0]) != HTTPRequest.RESULT_SUCCESS or int(r[1]) != 200:
		return null
	return true if to_file != "" else r[3]

func _set_status(s: Status) -> void:
	status = s
	_refresh()
	changed.emit()

func _fail(why: String) -> void:
	error = why
	push_warning("Updater: " + why)
	_set_status(Status.FAILED)

# --- the banner on menu screens ---

func _build_banner() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 90
	add_child(_layer)
	var version := UiTheme.label("v" + current(), 12, UiTheme.DIM)
	version.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(version)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	version.offset_left = 14
	version.offset_top = -24
	version.offset_bottom = -6
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.PANEL, UiTheme.ACCENT, 6, 1, 4))
	_layer.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.offset_right = -20
	_panel.offset_top = 4
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_panel.add_child(row)
	_text = UiTheme.label("", 14)
	_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_text)
	_action = UiTheme.button("", _on_action, 100)
	_action.custom_minimum_size.y = 30
	_action.add_theme_font_size_override("font_size", 14)
	_action.focus_mode = Control.FOCUS_NONE
	row.add_child(_action)
	_refresh()

func _on_action() -> void:
	if status == Status.READY:
		restart()
	elif status == Status.MANUAL:
		open_release_page()

func _refresh() -> void:
	if _panel == null:
		return
	match status:
		Status.DOWNLOADING:
			_text.text = "Downloading Hardline %s…" % latest
			_action.visible = false
		Status.READY:
			_text.text = "Hardline %s is ready" % latest
			_action.text = "RESTART"
			_action.visible = true
		Status.MANUAL:
			_text.text = "Hardline %s is out: get the new build" % latest
			_action.text = "DOWNLOAD"
			_action.visible = true
	_panel.reset_size()

func _process(_delta: float) -> void:
	if _layer == null:
		return
	var scene := get_tree().current_scene
	var path := scene.scene_file_path if scene != null else ""
	_layer.visible = path in MENU_SCENES or path.ends_with("_menu.tscn")
	_panel.visible = status in [Status.DOWNLOADING, Status.READY, Status.MANUAL]
	if status == Status.DOWNLOADING and _http != null and _http.get_body_size() > 0:
		_text.text = "Downloading Hardline %s… %d%%" % [latest, 100 * _http.get_downloaded_bytes() / _http.get_body_size()]
