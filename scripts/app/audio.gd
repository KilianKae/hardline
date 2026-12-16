extends Node
## Sound (autoload `Audio`): pooled positional and flat players for the
## synthesized effects, one looping music track, Music/SFX buses. At most
## MAX_COPIES of one sound play at once (the oldest copy is restarted), and
## the Music bus has a low-pass filter for the low-health muffle.

const SFX_DIR := "res://assets/sfx/"
const POOL_2D := 32
const POOL_FLAT := 12
## Simultaneous copies of the same sound.
const MAX_COPIES := 4
## Music low-pass cutoff: open, and fully muffled (low health).
const MUFFLE_OPEN_HZ := 20000.0
const MUFFLE_SHUT_HZ := 650.0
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
# Per pool slot: the sound it plays and when it started (copy cap).
var _sound_2d: Array[String] = []
var _start_2d := PackedFloat64Array()
var _sound_flat: Array[String] = []
var _start_flat := PackedFloat64Array()
var _lowpass: AudioEffectLowPassFilter
var _muffle := 0.0
var _muffle_target := 0.0
## Set by quit_game: no new sounds while the mixer drains.
var _quitting := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().auto_accept_quit = false
	_make_bus("Music")
	_make_bus("SFX")
	_add_music_lowpass()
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
		_sound_2d.append("")
		_start_2d.append(0.0)
	for i in range(POOL_FLAT):
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool_flat.append(p)
		_sound_flat.append("")
		_start_flat.append(0.0)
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
	_quitting = true
	_music.stop()
	for p in _pool_2d:
		p.stop()
	for p in _pool_flat:
		p.stop()
	await get_tree().process_frame
	# A few mix buffers of real time, so stopped playbacks are released.
	await get_tree().create_timer(0.12, true, false, true).timeout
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
	if _music.stream == null or _quitting:
		return
	if on and not _music.playing:
		_music.play()
	elif not on:
		_music.stop()

## Positional effect in the 2D world.
func at(sound: String, pos: Vector2, volume_db := 0.0, pitch_jitter := 0.06) -> void:
	var stream: AudioStream = streams.get(sound)
	if stream == null or _quitting:
		return
	var i := _slot(_pool_2d, _sound_2d, _start_2d, _next_2d, sound)
	if i == _next_2d:
		_next_2d = (_next_2d + 1) % POOL_2D
	var p := _pool_2d[i]
	p.stream = stream
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	p.play()

## Non-positional effect (UI, own feedback). `pitch` scales the pitch
## (e.g. the rising hit pip) on top of the jitter.
func flat(sound: String, volume_db := 0.0, pitch_jitter := 0.0, pitch := 1.0) -> void:
	var stream: AudioStream = streams.get(sound)
	if stream == null or _quitting:
		return
	var i := _slot(_pool_flat, _sound_flat, _start_flat, _next_flat, sound)
	if i == _next_flat:
		_next_flat = (_next_flat + 1) % POOL_FLAT
	var p := _pool_flat[i]
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch * (1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter))
	p.play()

## Pool slot for a new `sound`: the oldest playing copy once MAX_COPIES
## already play, else the round-robin slot unless it is busy and another
## one is idle. Records the slot's sound and start time.
func _slot(pool: Array, names: Array[String], starts: PackedFloat64Array, next: int, sound: String) -> int:
	var now := Time.get_ticks_usec() / 1000000.0
	var copies := 0
	var oldest := -1
	var idle := -1
	for k in range(pool.size()):
		var i := (next + k) % pool.size()
		if not pool[i].playing:
			if idle < 0:
				idle = i
		elif names[i] == sound:
			copies += 1
			if oldest < 0 or starts[i] < starts[oldest]:
				oldest = i
	var pick := next
	if copies >= MAX_COPIES:
		pick = oldest
	elif pool[next].playing and idle >= 0:
		pick = idle
	names[pick] = sound
	starts[pick] = now
	return pick

# --- Music muffle (low health) -------------------------------------------------

func _add_music_lowpass() -> void:
	var bus := AudioServer.get_bus_index("Music")
	for i in range(AudioServer.get_bus_effect_count(bus)):
		var e := AudioServer.get_bus_effect(bus, i)
		if e is AudioEffectLowPassFilter:
			_lowpass = e
			return
	_lowpass = AudioEffectLowPassFilter.new()
	_lowpass.cutoff_hz = MUFFLE_OPEN_HZ
	AudioServer.add_bus_effect(bus, _lowpass)
	AudioServer.set_bus_effect_enabled(bus, AudioServer.get_bus_effect_count(bus) - 1, false)

## 0 = clear music, 1 = muffled behind a low-pass (eased over ~0.4 s).
func muffle_music(amount: float) -> void:
	_muffle_target = clampf(amount, 0.0, 1.0)
	set_process(true)

func _process(delta: float) -> void:
	if _lowpass == null or is_equal_approx(_muffle, _muffle_target):
		set_process(false)
		return
	_muffle = move_toward(_muffle, _muffle_target, delta * 2.5)
	# Exponential sweep sounds even to the ear.
	_lowpass.cutoff_hz = MUFFLE_OPEN_HZ * pow(MUFFLE_SHUT_HZ / MUFFLE_OPEN_HZ, _muffle)
	var bus := AudioServer.get_bus_index("Music")
	for i in range(AudioServer.get_bus_effect_count(bus)):
		if AudioServer.get_bus_effect(bus, i) == _lowpass:
			AudioServer.set_bus_effect_enabled(bus, i, _muffle > 0.001)
