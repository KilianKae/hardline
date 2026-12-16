extends Node
## Sound (autoload `Audio`): pooled positional and flat players for the
## synthesized effects, one looping music track, Music/SFX buses.

const SFX_DIR := "res://assets/sfx/"
const POOL_2D := 32
const POOL_FLAT := 8
const NAMES := [
	"shot_pistol", "shot_smg", "shot_shotgun", "shot_rifle", "empty", "hit_flesh",
	"hitmarker", "kill_confirm", "hit_wall", "explosion", "crate_break", "grenade_bounce",
	"throw", "dash", "pickup", "pickup_weapon", "step", "death", "respawn", "ui_click",
	"ui_hover", "match_start", "match_end", "denied", "reload", "reload_done",
]

var streams := {}
var _pool_2d: Array[AudioStreamPlayer2D] = []
var _pool_flat: Array[AudioStreamPlayer] = []
var _next_2d := 0
var _next_flat := 0
var _music: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().auto_accept_quit = false
	_make_bus("Music")
	_make_bus("SFX")
	for n: String in NAMES:
		var path := SFX_DIR + n + ".wav"
		if ResourceLoader.exists(path):
			streams[n] = load(path)
	# Every other effect in the folder too (exported builds list *.wav.import).
	var dir := DirAccess.open(SFX_DIR)
	if dir != null:
		for f in dir.get_files():
			var file := f.trim_suffix(".import").trim_suffix(".remap")
			if file.ends_with(".wav") and not streams.has(file.get_basename()):
				streams[file.get_basename()] = load(SFX_DIR + file)
	for i in range(POOL_2D):
		var p := AudioStreamPlayer2D.new()
		p.bus = "SFX"
		p.max_distance = 1800.0
		p.attenuation = 1.6
		p.panning_strength = 0.6
		add_child(p)
		_pool_2d.append(p)
	for i in range(POOL_FLAT):
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool_flat.append(p)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	var music: AudioStreamWAV = load("res://assets/music/arena_loop.wav")
	if music != null:
		music.loop_mode = AudioStreamWAV.LOOP_FORWARD
		music.loop_begin = 0
		music.loop_end = int(music.get_length() * music.mix_rate)
		_music.stream = music
	apply_volumes()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()

## Quits after the mixer let go of every stream (a quit in the same frame
## as a playing loop leaks its playback).
func quit_game() -> void:
	Settings.save()
	if Net.active():
		Net.leave()
	_music.stop()
	for p in _pool_2d:
		p.stop()
	for p in _pool_flat:
		p.stop()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit()

func _exit_tree() -> void:
	# Release streams still playing so nothing outlives the engine cleanup.
	_music.stop()
	_music.stream = null
	for p in _pool_2d:
		p.stop()
		p.stream = null
	for p in _pool_flat:
		p.stop()
		p.stream = null
	streams.clear()

func _make_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")

func apply_volumes() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(maxf(0.0001, Settings.music_volume * 0.7)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(maxf(0.0001, Settings.sfx_volume)))

func music(on: bool) -> void:
	if _music.stream == null:
		return
	if on and not _music.playing:
		_music.play()
	elif not on:
		_music.stop()

## Positional effect in the 2D world.
func at(sound: String, pos: Vector2, volume_db := 0.0, pitch_jitter := 0.06) -> void:
	var stream: AudioStream = streams.get(sound)
	if stream == null:
		return
	var p := _pool_2d[_next_2d]
	_next_2d = (_next_2d + 1) % POOL_2D
	p.stream = stream
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	p.play()

## Non-positional effect (UI, own feedback).
func flat(sound: String, volume_db := 0.0, pitch_jitter := 0.0) -> void:
	var stream: AudioStream = streams.get(sound)
	if stream == null:
		return
	var p := _pool_flat[_next_flat]
	_next_flat = (_next_flat + 1) % POOL_FLAT
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	p.play()
