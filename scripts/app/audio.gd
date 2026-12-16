extends Node
## Sound (autoload `Audio`): pooled positional and flat players for the
## synthesized effects, crossfading looped music tracks, Music/SFX buses.

const SFX_DIR := "res://assets/sfx/"
const MUSIC_DIR := "res://assets/music/"
const DEFAULT_TRACK := "arena_loop"
const ARENA_TRACKS := ["arena_loop", "arena_loop_b", "arena_loop_c"]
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
var _music: AudioStreamPlayer  # plays the current track
var _music_out: AudioStreamPlayer  # previous track while it fades out
var _track := ""
var _last_track := DEFAULT_TRACK
var _music_streams := {}
var _fade: Tween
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
	_music = _make_music_player()
	_music_out = _make_music_player()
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
	_music_out.stop()
	for p in _pool_2d:
		p.stop()
	for p in _pool_flat:
		p.stop()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit()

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

func apply_volumes() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(maxf(0.0001, Settings.music_volume * 0.7)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(maxf(0.0001, Settings.sfx_volume)))

## Music on/off: on keeps the current track playing, or starts the last one
## played (arena_loop until play_music picks another); off stops it.
func music(on: bool) -> void:
	if on:
		play_music(_last_track, 0.0)
	else:
		stop_music(0.0)

## Crossfades (equal power, `fade` seconds; 0 cuts) to a looping track from
## assets/music by file name: menu_loop, arena_loop, arena_loop_b,
## arena_loop_c, final_loop. Asking for the track already playing keeps it.
func play_music(track: String, fade := 1.0) -> void:
	if track == _track and _music.playing:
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
