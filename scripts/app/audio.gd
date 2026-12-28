extends Node
## Sound (autoload `Audio`): pooled positional and flat players for the
## synthesized effects, crossfading looped music tracks, Music/SFX buses. At
## most MAX_COPIES of one sound play at once (the oldest copy is restarted),
## and the Music bus has a low-pass filter for the low-health muffle.

const SFX_DIR := "res://assets/sfx/"
const MUSIC_DIR := "res://assets/music/"
const DEFAULT_TRACK := "arena_loop"
const ARENA_TRACKS := ["arena_loop", "arena_loop_b", "arena_loop_c"]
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
## The volumes the player can set: id -> name (Settings.<id>_volume).
const VOLUMES := {"master": "Master", "music": "Music", "sfx": "Effects"}

var _music: AudioStreamPlayer  # plays the current track
var _music_out: AudioStreamPlayer  # previous track while it fades out
var _track := ""
var _last_track := DEFAULT_TRACK
var _music_streams := {}
var _fade: Tween
var _rng := RandomNumberGenerator.new()
# Per pool slot: the sound it plays and when it started (copy cap).
var _sound_2d: Array[String] = []
var _start_2d := PackedFloat64Array()
var _sound_flat: Array[String] = []
var _start_flat := PackedFloat64Array()
var _lowpass: AudioEffectLowPassFilter
var _muffle := 0.0
var _muffle_target := 0.0
var _pause_muffle := false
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
	_music = _make_music_player()
	_music_out = _make_music_player()
	apply_volumes()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()

## Quits after the mixer let go of every stream (a quit in the same frame
## as a playing loop leaks its playback). `code` is the exit code (tests).
func quit_game(code := 0) -> void:
	Settings.save()
	if Net.active():
		Net.leave()
	await release_all()
	get_tree().quit(code)

## Stops every sound and waits until the mixer has let go of them. The wait
## is wall-clock time: under `--fixed-fps 60 --frame-delay 0` a timer's
## 0.12 s passes in a few real milliseconds, before the mixer thread has
## mixed a buffer, and every playing stream showed up "still in use at exit".
func release_all() -> void:
	_quitting = true
	if not is_inside_tree():
		return  # before the tree runs (a test quitting in _initialize): nothing plays
	for m in [_music, _music_out]:  # null before _ready (a test quitting in _initialize)
		if m != null:
			(m as AudioStreamPlayer).stop()
	if _fade != null and _fade.is_valid():
		_fade.kill()
	for p in _pool_2d:
		p.stop()
	for p in _pool_flat:
		p.stop()
	# The mixer must really run (twice) after the stop, and the main loop
	# then frees the playbacks a frame later. A window in the background on
	# macOS can be throttled so the mixer runs rarely: a fixed 120 ms then
	# left every sound playing at quit "still in use at exit". At most 1.5 s.
	var t0 := Time.get_ticks_msec()
	var until := t0 + 120
	var deadline := t0 + 1500
	var frames := 0
	var mixes := 0
	var last := AudioServer.get_time_since_last_mix()
	while Time.get_ticks_msec() < deadline and (Time.get_ticks_msec() < until or frames < 8 or mixes < 2):
		await get_tree().process_frame
		frames += 1
		var since := AudioServer.get_time_since_last_mix()
		if since < last:
			mixes += 1
		last = since
		if Time.get_ticks_msec() < deadline:
			OS.delay_msec(4)  # a fast fixed-fps run would spin otherwise
	if OS.is_stdout_verbose():
		print("[audio] released for quit: %d ms, %d frames, %d mixes" % [Time.get_ticks_msec() - t0, frames, mixes])

func _exit_tree() -> void:
	# Release streams still playing so nothing outlives the engine cleanup.
	for m: AudioStreamPlayer in [_music, _music_out]:
		m.stop()
		m.stream = null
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

func volume(id: String) -> float:
	return float(Settings.get(id + "_volume"))

## Sets one of VOLUMES (0..1) and applies it. The caller saves the settings.
func set_volume(id: String, x: float) -> void:
	Settings.set(id + "_volume", clampf(x, 0.0, 1.0))
	apply_volumes()

func apply_volumes() -> void:
	# The Master bus's mute belongs to test runs (Settings): only its volume here.
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, Settings.master_volume)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(maxf(0.0001, Settings.music_volume * 0.7)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(maxf(0.0001, Settings.sfx_volume)))

## Music on/off: on keeps the current track playing, or starts the last one
## played (arena_loop until play_music picks another); off stops it.
func music(on: bool) -> void:
	if _quitting:
		return
	if on:
		play_music(_last_track, 0.0)
	else:
		stop_music(0.0)

## Crossfades (equal power, `fade` seconds; 0 cuts) to a looping track from
## assets/music by file name: menu_loop, arena_loop, arena_loop_b,
## arena_loop_c, final_loop. Asking for the track already playing keeps it.
func play_music(track: String, fade := 1.0) -> void:
	if _quitting or (track == _track and _music.playing):
		return
	var stream := _music_stream(track)
	if stream == null:
		push_warning("Audio: no music track '%s'" % track)
		return
	_track = track
	_last_track = track
	_start_fade(stream, fade)

## Fades the music out; music(true) brings the last track back.
func stop_music(fade := 1.0) -> void:
	_track = ""
	_start_fade(null, fade)

## The track playing (or fading in), "" when the music is stopped.
func current_track() -> String:
	return _track

func _make_music_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "Music"
	add_child(p)
	return p

func _music_stream(track: String) -> AudioStream:
	if _music_streams.has(track):
		return _music_streams[track]
	var path := MUSIC_DIR + track + ".wav"
	if not ResourceLoader.exists(path):
		return null
	var s: AudioStream = load(path)
	var wav := s as AudioStreamWAV
	if wav != null and wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		# The generator writes a whole-file loop ('smpl' chunk); loop anyway if the import lost it.
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
	_music_streams[track] = s
	return s

## Swaps the two music players: the new stream fades in on one while the
## other fades out from wherever it was (also mid-fade).
func _start_fade(stream: AudioStream, fade: float) -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_music_out.stop()
	var old := _music
	_music = _music_out
	_music_out = old
	var out_start := db_to_linear(_music_out.volume_db) if _music_out.playing else 0.0
	_music.stream = stream
	if fade <= 0.0:
		_music_out.stop()
		_music.volume_db = 0.0
		if stream != null:
			_music.play()
		return
	if stream != null:
		_music.volume_db = -80.0
		_music.play()
	_fade = create_tween()
	_fade.set_ignore_time_scale(true)
	_fade.tween_method(_crossfade.bind(out_start), 0.0, 1.0, fade)
	_fade.tween_callback(_music_out.stop)

func _crossfade(t: float, out_start: float) -> void:
	_music.volume_db = linear_to_db(maxf(0.0001, sin(t * PI * 0.5)))
	_music_out.volume_db = linear_to_db(maxf(0.0001, out_start * cos(t * PI * 0.5)))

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

## Soft low-pass while the game is paused, layered cleanly with gameplay muffle.
func set_pause_muffle(on: bool) -> void:
	if _pause_muffle == on:
		return
	_pause_muffle = on
	set_process(true)

func _process(delta: float) -> void:
	var target := maxf(_muffle_target, 0.72 if _pause_muffle else 0.0)
	if _lowpass == null or is_equal_approx(_muffle, target):
		set_process(false)
		return
	_muffle = move_toward(_muffle, target, delta * 2.8)
	# Exponential sweep sounds even to the ear.
	_lowpass.cutoff_hz = MUFFLE_OPEN_HZ * pow(MUFFLE_SHUT_HZ / MUFFLE_OPEN_HZ, _muffle)
	var bus := AudioServer.get_bus_index("Music")
	for i in range(AudioServer.get_bus_effect_count(bus)):
		if AudioServer.get_bus_effect(bus, i) == _lowpass:
			AudioServer.set_bus_effect_enabled(bus, i, _muffle > 0.001)
