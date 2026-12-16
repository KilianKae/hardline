extends Node
## Dev sound board: plays every effect in assets/sfx in sequence and prints its
## peak / RMS level (read from the source WAV), then crossfades through every
## music track with Audio.play_music and reports its loop points.
## Headless (no waiting for playback):
##   $GODOT --headless --path . res://scenes/dev_sound_board.tscn
## Exits with code 1 when a file peaks above PEAK_LIMIT_DB or a track doesn't loop.

const SFX_DIR := "res://assets/sfx/"
const MUSIC_DIR := "res://assets/music/"
const PEAK_LIMIT_DB := -0.5

var _player: AudioStreamPlayer
var _label: Label

func _ready() -> void:
	var fast := DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().has("--fast")
	_player = AudioStreamPlayer.new()
	_player.bus = "SFX"
	add_child(_player)
	if not fast:
		_label = Label.new()
		_label.position = Vector2(40, 40)
		_label.add_theme_font_size_override("font_size", 32)
		add_child(_label)
	_run(fast)

func _run(fast: bool) -> void:
	var problems := 0
	var sfx := _names(SFX_DIR)
	print("%-20s %6s %8s %8s  %s" % ["sound", "len s", "peak dB", "rms dB", "loop"])
	for n in sfx:
		var lv := _levels(SFX_DIR + n + ".wav")
		var stream: AudioStream = Audio.streams.get(n)
		var wav := stream as AudioStreamWAV
		var looped := wav != null and wav.loop_mode != AudioStreamWAV.LOOP_DISABLED
		var flag := "  <-- over %.1f dBFS" % PEAK_LIMIT_DB if lv.peak > PEAK_LIMIT_DB else ""
		print("%-20s %6.2f %8.2f %8.2f  %s%s" % [n, lv.length, lv.peak, lv.rms, "yes" if looped else "-", flag])
		if lv.peak > PEAK_LIMIT_DB:
			problems += 1
		if _label != null:
			_label.text = n
		if stream != null:
			_player.stream = stream
			_player.play()
		await get_tree().create_timer(0.02 if fast else minf(lv.length, 2.5) + 0.35).timeout
	_player.stop()
	print("")
	var tracks := _names(MUSIC_DIR)
	print("%-14s %6s %8s %8s  %s" % ["track", "len s", "peak dB", "rms dB", "loop (frames)"])
	for t in tracks:
		var lv := _levels(MUSIC_DIR + t + ".wav")
		var wav: AudioStreamWAV = load(MUSIC_DIR + t + ".wav")
		var frames := int(round(wav.get_length() * wav.mix_rate))
		var loop_ok := wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_begin == 0 and absi(wav.loop_end - frames) <= 1
		Audio.play_music(t, 0.05 if fast else 1.5)
		if _label != null:
			_label.text = "music: " + t
		await get_tree().create_timer(0.15 if fast else 8.0).timeout
		print("%-14s %6.2f %8.2f %8.2f  %s %d..%d of %d @ %d Hz, now playing: %s" % [t, lv.length, lv.peak, lv.rms,
				"forward" if loop_ok else "NOT LOOPING", wav.loop_begin, wav.loop_end, frames, wav.mix_rate,
				Audio.current_track()])
		if lv.peak > PEAK_LIMIT_DB or not loop_ok or Audio.current_track() != t:
			problems += 1
	Audio.music(false)
	print("\n%d effects, %d music tracks, %d problem(s)" % [sfx.size(), tracks.size(), problems])
	# Let the mixer thread release the stopped playbacks (headless frames are
	# much shorter than a mix cycle), otherwise they leak at exit.
	await get_tree().create_timer(0.3).timeout
	get_tree().quit(1 if problems > 0 else 0)

func _names(dir_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for f in dir.get_files():
		var file := f.trim_suffix(".import").trim_suffix(".remap")
		if file.ends_with(".wav") and not out.has(file.get_basename()):
			out.append(file.get_basename())
	out.sort()
	return out

## Peak / RMS (dBFS) and length of the source WAV (16-bit PCM, read raw).
func _levels(path: String) -> Dictionary:
	var wav := AudioStreamWAV.load_from_file(path, {"compress/mode": 0})
	if wav == null or wav.format != AudioStreamWAV.FORMAT_16_BITS:
		return {"peak": NAN, "rms": NAN, "length": 0.0}
	var data := wav.data
	var count := data.size() / 2
	var peak := 0
	var sum := 0.0
	for i in range(0, data.size(), 2):
		var v := data.decode_s16(i)
		peak = maxi(peak, absi(v))
		sum += float(v * v)
	var channels := 2 if wav.stereo else 1
	return {
		"peak": linear_to_db(peak / 32768.0),
		"rms": linear_to_db(sqrt(sum / maxf(1.0, count)) / 32768.0),
		"length": float(count / channels) / wav.mix_rate,
	}
