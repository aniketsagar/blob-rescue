extends SceneTree
## Windowed audio check for Blob Rescue (SESSION-024). Needs a window and an audio
## output device; the headless event checks are in tests/run_blob_tests.gd.
##
## Run:  Godot_console.exe --path . --script res://tests/run_blob_audio_check.gd -- <out_dir>
## Exit code 0 = all checks passed, 1 = failures.
##
## The scene plays in real time while an AudioEffectRecord on the Master bus records
## the mix (the effect is added by this script only). Steps: music alone, one shot
## and its explosion, two overlapping explosions, a worst-case stack of four, Restart,
## rescue, death and win (alone and in their real combinations),
## the two toggles, the music's loop point, leaving and re-entering the scene.
## Writes to <out_dir>: blob_audio_mix.wav (the recording), blob_launch.wav,
## blob_explosion.wav, blob_rescue.wav, blob_death.wav and blob_win.wav (the
## effects at their in-game peak level), and prints the
## peak and RMS level of each step, measured on the recording, plus the Master bus
## peak meter's maximum.

var _failures: int = 0
var _out_dir: String = ""
var _record: AudioEffectRecord
var _t0: int = 0
## [name, start ms, end ms]
var _segments: Array = []
var _bus_peak_db: float = -200.0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	print("  %s  %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


func _now() -> int:
	return Time.get_ticks_msec() - _t0


func _wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame
		_bus_peak_db = maxf(_bus_peak_db, maxf(AudioServer.get_bus_peak_volume_left_db(0, 0), AudioServer.get_bus_peak_volume_right_db(0, 0)))


func _segment(name: String, seconds: float) -> void:
	var start := _now()
	await _wait(seconds)
	_segments.append([name, start, _now()])


func _spawn() -> BlobRescueGame:
	var game := (load("res://scenes/main/blob_rescue.tscn") as PackedScene).instantiate() as BlobRescueGame
	game.save_path = "user://jellypop_blob_audio_check_save.cfg"
	game.rng_seed = 1234
	root.add_child(game)
	await process_frame
	await process_frame
	return game


func _music_players() -> int:
	var count := 0
	for p in root.find_children("*", "AudioStreamPlayer", true, false):
		var player := p as AudioStreamPlayer
		if player.stream is AudioStreamMP3 and player.playing and not player.stream_paused:
			count += 1
	return count


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if not arg.contains("="):
			_out_dir = arg
	if _out_dir == "":
		_out_dir = OS.get_user_data_dir()
	DirAccess.make_dir_recursive_absolute(_out_dir)
	print("audio driver: %s, mix rate %d Hz, output latency %.0f ms" % [
			ProjectSettings.get_setting("audio/driver/driver"), AudioServer.get_mix_rate(), AudioServer.get_output_latency() * 1000.0])

	_record = AudioEffectRecord.new()
	AudioServer.add_bus_effect(0, _record)
	_record.set_recording_active(true)
	_t0 = Time.get_ticks_msec()

	var game := await _spawn()
	var sfx := game.get_node("Sfx") as BlobSfx
	var bus := AudioServer.get_bus_index(BlobSfx.BUS)
	_check(bus > 0 and sfx.music.bus == BlobSfx.BUS and AudioServer.get_bus_effect(bus, 0) is AudioEffectHardLimiter, "Blob Rescue audio goes through the limited BlobRescue bus")
	BlobSfx.to_stream(BlobSfx.make_launch(), sfx.launch_volume_db).save_to_wav(_out_dir.path_join("blob_launch.wav"))
	BlobSfx.to_stream(BlobSfx.make_explosion(), sfx.explosion_volume_db).save_to_wav(_out_dir.path_join("blob_explosion.wav"))
	BlobSfx.to_stream(BlobSfx.make_rescue(), sfx.rescue_volume_db).save_to_wav(_out_dir.path_join("blob_rescue.wav"))
	BlobSfx.to_stream(BlobSfx.make_death(), sfx.death_volume_db).save_to_wav(_out_dir.path_join("blob_death.wav"))
	BlobSfx.to_stream(BlobSfx.make_win(), sfx.win_volume_db).save_to_wav(_out_dir.path_join("blob_win.wav"))

	print("[music]")
	var p0 := sfx.music.get_playback_position()
	await _segment("music alone", 3.0)
	var p1 := sfx.music.get_playback_position()
	_check(sfx.music.playing and p1 > p0 + 2.0 and _music_players() == 1, "music plays on scene entry (%.2f -> %.2f s), one player" % [p0, p1])

	print("[launch and explosion]")
	var blasts := [0]
	game.exploded.connect(func(_a: Vector2, _r: float, _rm: float, _k: int) -> void: blasts[0] += 1)
	var start := _now()
	var bomb := game.shoot(0.0)
	await process_frame
	_check(bomb != null and sfx.voices_playing() == 1 and sfx.play_counts.get("launch", 0) == 1, "a shot starts one launch voice")
	var until := Time.get_ticks_msec() + 3000
	while blasts[0] == 0 and Time.get_ticks_msec() < until:
		await _wait(0.02)
	await process_frame
	_check(blasts[0] == 1 and sfx.play_counts.get("explosion", 0) == 1 and sfx.voices_playing() >= 1,
			"its detonation starts one explosion voice (blasts %d, explosion sounds %d, voices %d)" % [blasts[0], sfx.play_counts.get("explosion", 0), sfx.voices_playing()])
	var p2 := sfx.music.get_playback_position()
	await _wait(1.0)
	_segments.append(["launch + explosion", start, _now()])
	_check(sfx.music_starts == 1 and sfx.music.get_playback_position() > p2 + 0.5, "the explosion does not restart the music")

	print("[overlap]")
	start = _now()
	game.explode_at(Vector2(130, 440))
	await _wait(0.06)
	game.explode_at(Vector2(350, 440))
	await process_frame
	var overlapping := sfx.voices_playing()
	_check(overlapping >= 2 and sfx.play_counts.get("explosion", 0) == 3, "two explosions 60 ms apart sound together (%d voices)" % overlapping)
	await _wait(1.0)
	_segments.append(["two overlapping explosions", start, _now()])
	start = _now()
	for i in 4:
		sfx.play("explosion")
		await _wait(0.03)
	_check(sfx.voices_playing() >= 4, "a stack of four explosions in 0.1 s: %d voices" % sfx.voices_playing())
	await _wait(1.0)
	_segments.append(["four explosions in 0.1 s (stress)", start, _now()])

	print("[restart]")
	var p3 := sfx.music.get_playback_position()
	game.restart()
	await _wait(0.5)
	_check(_music_players() == 1 and sfx.music_starts == 1 and sfx.music.get_playback_position() > p3, "Restart: one music player, continues (%.2f -> %.2f s)" % [p3, sfx.music.get_playback_position()])

	print("[toggles]")
	sfx.set_music_enabled(false)
	var p4 := sfx.music.get_playback_position()
	await _wait(0.5)
	var p4b := sfx.music.get_playback_position()
	_check(sfx.music.stream_paused and absf(p4b - p4) < 0.05, "Music off: the track is paused in place (%.2f -> %.2f s over 0.5 s)" % [p4, p4b])
	start = _now()
	var launches: int = sfx.play_counts.get("launch", 0)
	game.shoot(0.0)
	await process_frame
	_check(sfx.play_counts.get("launch", 0) == launches + 1 and sfx.voices_playing() >= 1, "  ...effects still play")
	await _wait(1.0)
	_segments.append(["shot with music off", start, _now()])
	sfx.set_music_enabled(true)
	sfx.set_sfx_enabled(false)
	await _wait(0.6)
	launches = sfx.play_counts.get("launch", 0)
	var shot := game.shoot(0.0)
	await process_frame
	_check(shot != null and sfx.play_counts.get("launch", 0) == launches and sfx.voices_playing() == 0 and _music_players() == 1,
			"SFX off: the shot is silent, music plays again from where it was")
	await _wait(1.0)
	sfx.set_sfx_enabled(true)

	print("[rescue, death, win]")
	for sound in ["rescue", "death", "win"]:
		start = _now()
		var ok := sfx.play(sound)
		await process_frame
		_check(ok and sfx.voices_playing() >= 1, "%s starts a voice" % sound)
		await _wait(1.4)
		_segments.append([sound + " over music", start, _now()])
	start = _now()
	game.explode_at(Vector2(130, 440))
	sfx.play("death")
	await _wait(1.2)
	_segments.append(["explosion + death together", start, _now()])
	start = _now()
	sfx.play("rescue", 1.12)
	sfx.play("win")
	await process_frame
	_check(sfx.voices_playing() >= 2, "last rescue and win sound together (%d voices)" % sfx.voices_playing())
	await _wait(1.4)
	_segments.append(["last rescue + win together", start, _now()])

	print("[loop point]")
	_check(sfx.music_loop_end > 100.0 and sfx.music_loop_end < sfx.music.stream.get_length(), "loop end %.1f s inside the %.1f s file" % [sfx.music_loop_end, sfx.music.stream.get_length()])
	var length := sfx.music_loop_end
	sfx.music.seek(length - 1.5)
	start = _now()
	await _wait(2.5)
	_segments.append(["music across its loop point", start, _now()])
	var p5 := sfx.music.get_playback_position()
	_check(sfx.music.playing and p5 < 1.5 and p5 > 0.5, "the track (%.1f s) wraps at its loop end and keeps playing (now %.2f s)" % [length, p5])

	print("[leaving and re-entering]")
	game.queue_free()
	await _wait(0.1)
	start = _now()
	await _wait(1.0)
	_segments.append(["after leaving the scene", start, _now()])
	var players := root.find_children("*", "AudioStreamPlayer", true, false)
	_check(players.is_empty() and AudioServer.get_bus_index(BlobSfx.BUS) < 0, "leaving the scene leaves no audio players (%d) and removes the BlobRescue bus" % players.size())
	game = await _spawn()
	await _wait(1.0)
	_check(_music_players() == 1 and (game.get_node("Sfx") as BlobSfx).music_starts == 1, "re-entering: exactly one music player")
	game.queue_free()
	await _wait(0.3)

	_record.set_recording_active(false)
	var recording := _record.get_recording()
	if recording != null:
		recording.save_to_wav(_out_dir.path_join("blob_audio_mix.wav"))
		_report_levels(recording)
	_check(recording != null, "the Master bus was recorded")
	_check(_bus_peak_db < 0.0, "Master bus peak meter stays below 0 dBFS (max %.1f dBFS)" % _bus_peak_db)
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	print("")
	print("ALL CHECKS PASSED" if _failures == 0 else "%d CHECK(S) FAILED" % _failures)
	print("wrote %s" % _out_dir)
	quit(1 if _failures > 0 else 0)


## Peak and RMS (dBFS, both channels) of each segment of the 16-bit stereo recording.
## Segment times are wall-clock ms; the recording runs from the same start, so they
## line up to within the mix latency.
func _report_levels(rec: AudioStreamWAV) -> void:
	var data := rec.data
	var rate := float(rec.mix_rate)
	var frames := data.size() / 4
	print("[levels]  recording %.1f s at %d Hz" % [frames / rate, rec.mix_rate])
	var overall := 0.0
	for seg in _segments:
		var a := clampi(int(float(seg[1]) * 0.001 * rate), 0, frames)
		var b := clampi(int(float(seg[2]) * 0.001 * rate), a, frames)
		var peak := 0.0
		var sum := 0.0
		var clipped := 0
		for f in range(a, b):
			for c in 2:
				var v := absf(float(data.decode_s16((f * 2 + c) * 2)) / 32768.0)
				peak = maxf(peak, v)
				sum += v * v
				if v >= 0.999:
					clipped += 1
		overall = maxf(overall, peak)
		var rms := sqrt(sum / maxf(1.0, float((b - a) * 2)))
		print("  INFO  %-36s peak %6.1f dBFS   RMS %6.1f dBFS   clipped samples %d" % [seg[0], linear_to_db(peak), linear_to_db(rms), clipped])
		_check(clipped == 0, "%s: no clipped samples" % seg[0])
	print("  INFO  overall peak %.1f dBFS" % linear_to_db(overall))
