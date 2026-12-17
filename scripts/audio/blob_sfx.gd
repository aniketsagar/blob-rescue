class_name BlobSfx
extends GameSfx
## Blob Rescue audio (SESSION-024): the project's music track plus five effects:
## "launch" (a bomb leaves the launcher), "explosion" (a bomb detonates), "rescue" (a
## baby reaches the safe zone), "death" (a baby is hit) and "win" (all rescued).
## Used only by scenes/main/blob_rescue.tscn; the merge game and the puzzle keep
## GameSfx unchanged. Reuses GameSfx's music player, play counts, clock and exit stop.
##
## Differences from GameSfx:
## - Settings: two switches, music_enabled and sfx_enabled, both on at start and not
##   saved. JellyPopGame.sound_enabled (the merge game's saved setting) is ignored.
## - Music starts once, when the scene's first run starts, and loops through win,
##   failure and Restart (it is never restarted from the beginning). It is paused
##   in place while the game is paused or music is off, and stopped when the scene
##   leaves the tree.
## - Loop point: the track fades out by 101.9 s and then holds about 1.3 s of silence
##   (measured with ffmpeg, SESSION-024). The file is not edited; instead, once the
##   playback passes music_loop_end it seeks back to the start, so the wrap has no
##   dead gap (the fade-out into the intro remains: it is the track's own ending).
## - Effects are synthesised once per process (static cache) at 44.1 kHz:
##   launch: a springy "boing": a sine with harmonics whose pitch jumps from 180
##     towards 560 Hz (35 ms time constant) with a 24 Hz wobble that dies out in
##     about 0.1 s, on a short low-passed noise "thwip";
##   explosion: a low thump (pitch falling from 148 to 38 Hz), a low-passed noise
##     burst whose cutoff falls from 3.8 kHz to 300 Hz, and a wobbling squish
##     (240 -> 120 Hz with a 16 Hz wobble), soft-clipped with tanh; on top of them a
##     bright "pop" in the first 60 ms (the flash) and a scatter of short falling
##     blips from 80 to 400 ms (the debris), added in SESSION-029;
##   rescue: a bubbly two-note "bloop-ding" up a fifth (660 then 990 Hz, each note
##     gliding up into pitch), bell-like partials; each further rescue in a run is
##     pitched 6 % higher;
##   death: a soft, sad "uh-oh": two descending notes (392 Hz, then 330 sagging to
##     250 Hz) with a slow vibrato, rounded with tanh; it starts DEATH_LEAD s late so
##     the explosion that caused it does not mask it;
##   win: a rising arpeggio C5-E5-G5 and a held C6 with a shimmer (two detuned
##     bell tones); it starts WIN_LEAD s late, after the last rescue chirp.
##   Each is normalised to a peak of 1.0; the player gain sets its level.
## - Only "launch" uses GameSfx's MIN_REPEAT block; the other effects are events that
##   must each be heard and are never skipped.
## - Explosions are never skipped (one sound per detonation, also several in one
##   tick). A new voice takes a free player of the pool, or else the oldest one; with
##   POOL voices, overlapping blasts do not cut each other off. Each explosion
##   started within DUCK_WINDOW s of earlier ones is DUCK_DB quieter per earlier one,
##   so stacked onsets stay moderate.
## - Bus: all Blob Rescue audio (music and effects) goes to a "BlobRescue" bus with a
##   hard limiter (ceiling LIMIT_DB), sending to Master, so stacked explosions cannot
##   clip. The bus exists only while a Blob Rescue scene is in the tree (created on
##   entry, removed when the last instance leaves); the project has no bus layout and
##   the merge game keeps playing on Master.

const RATE := 44100
const POOL := 8
## Seconds within which earlier explosions lower a new one by DUCK_DB each.
const DUCK_WINDOW := 0.12
const DUCK_DB := 3.0
const BUS := "BlobRescue"
## Hard limiter ceiling on the BlobRescue bus, dBFS.
const LIMIT_DB := -1.0
## Silence before the death and win sounds, seconds (built into the samples).
const DEATH_LEAD := 0.12
const WIN_LEAD := 0.22
## Pitch step per baby already rescued in this run.
const RESCUE_PITCH_STEP := 0.06

## Peak level of the launch sound, dBFS.
@export var launch_volume_db: float = -7.0
## Peak level of the explosion sound, dBFS (louder than the launch).
@export var explosion_volume_db: float = -4.0
## Peak level of the rescue chirp, dBFS.
@export var rescue_volume_db: float = -8.0
## Peak level of the death sound, dBFS.
@export var death_volume_db: float = -10.0
## Peak level of the win jingle, dBFS.
@export var win_volume_db: float = -5.0
## Music gain (the track itself peaks near full scale).
@export var music_volume_db: float = -12.0
## Seconds; the music jumps back to the start here (0 = play to the file's end).
@export var music_loop_end: float = 101.9

signal settings_changed

var music_enabled: bool = true
var sfx_enabled: bool = true
## start_music() calls since the scene started (tests: the music is not restarted).
var music_starts: int = 0
## Gain of the last voice started, dB (tests: ducking).
var last_voice_db: float = 0.0

static var _cache := {}
static var _bus_users: int = 0
var _started_at: Array[float] = []
var _explosion_times: Array[float] = []


func _enter_tree() -> void:
	_bus_users += 1
	if AudioServer.get_bus_index(BUS) < 0:
		var index := AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, BUS)
		AudioServer.set_bus_send(index, "Master")
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = LIMIT_DB
		AudioServer.add_bus_effect(index, limiter)


func _ready() -> void:
	if game == null:
		game = owner as JellyPopGame
	if _cache.is_empty():
		_cache["launch"] = to_stream(make_launch(), 0.0)
		_cache["explosion"] = to_stream(make_explosion(), 0.0)
		_cache["rescue"] = to_stream(make_rescue(), 0.0)
		_cache["death"] = to_stream(make_death(), 0.0)
		_cache["win"] = to_stream(make_win(), 0.0)
	_sounds = _cache
	for i in POOL:
		var player := AudioStreamPlayer.new()
		player.name = "Voice%d" % i
		player.bus = BUS
		add_child(player)
		_players.append(player)
		_started_at.append(-INF)
	music = AudioStreamPlayer.new()
	music.name = "Music"
	music.stream = load(MUSIC_PATH) as AudioStream
	music.volume_db = music_volume_db
	music.bus = BUS
	add_child(music)
	if music.stream == null:
		push_warning("BlobSfx: could not load %s" % MUSIC_PATH)
	if game == null:
		return
	game.shot.connect(func(_at: Vector2, _tier: int) -> void: play("launch", randf_range(0.95, 1.06)))
	if game.has_signal("exploded"):
		game.exploded.connect(func(_at: Vector2, _radius: float, _removed: float, _killed: int) -> void:
			play("explosion", randf_range(0.92, 1.05)))
	var blob := game as BlobRescueGame
	if blob != null:
		blob.baby_rescued.connect(func(_at: Vector2) -> void:
			play("rescue", 1.0 + RESCUE_PITCH_STEP * float(maxi(blob.babies_rescued - 1, 0))))
		blob.baby_died.connect(func(_at: Vector2) -> void: play("death"))
		blob.outcome_changed.connect(func(outcome: int) -> void:
			if outcome == BlobRescueGame.Outcome.WON:
				play("win"))
	game.restarted.connect(func() -> void:
		if not _music_wanted:
			start_music())
	game.state_changed.connect(func(_state: int) -> void: _update_music_pause())


func _process(_delta: float) -> void:
	if music != null and music.playing and not music.stream_paused and music_loop_end > 0.0 \
			and music.get_playback_position() >= music_loop_end:
		music.seek(0.0)


func _exit_tree() -> void:
	stop_music()
	for player in _players:
		player.stop()
	_bus_users -= 1
	var index := AudioServer.get_bus_index(BUS)
	if _bus_users <= 0 and index >= 0:
		_bus_users = 0
		AudioServer.remove_bus(index)


func is_enabled() -> bool:
	return sfx_enabled


func set_music_enabled(enabled: bool) -> void:
	if enabled == music_enabled:
		return
	music_enabled = enabled
	_update_music_pause()
	settings_changed.emit()


func set_sfx_enabled(enabled: bool) -> void:
	if enabled == sfx_enabled:
		return
	sfx_enabled = enabled
	if not enabled:
		for player in _players:
			player.stop()
	settings_changed.emit()


## Starts an effect ("launch", "explosion", "rescue", "death", "win"). Returns false
## if skipped (effects off, unknown name, or a launch within MIN_REPEAT s of the last).
func play(sound: String, pitch: float = 1.0) -> bool:
	if not _sounds.has(sound) or _players.is_empty() or not is_enabled():
		return false
	var now: float = clock.call()
	var gain: float = {"launch": launch_volume_db, "explosion": explosion_volume_db, "rescue": rescue_volume_db,
			"death": death_volume_db, "win": win_volume_db}.get(sound, launch_volume_db)
	if sound == "explosion":
		var recent: Array[float] = []
		for t in _explosion_times:
			if now - t < DUCK_WINDOW:
				recent.append(t)
		gain -= DUCK_DB * float(recent.size())
		recent.append(now)
		_explosion_times = recent
	elif sound == "launch":
		if _last_played.has(sound) and now - float(_last_played[sound]) < MIN_REPEAT:
			return false
	_last_played[sound] = now
	play_counts[sound] = int(play_counts.get(sound, 0)) + 1
	last_voice_db = gain
	if _silent:
		return true
	var index := _pick_voice()
	var player := _players[index]
	_started_at[index] = now
	player.stream = _sounds[sound]
	player.volume_db = gain
	player.pitch_scale = clampf(pitch, 0.25, 4.0)
	player.play()
	return true


## Voices currently sounding (windowed runs; always 0 headless).
func voices_playing() -> int:
	var count := 0
	for player in _players:
		if player.playing:
			count += 1
	return count


func start_music() -> void:
	music_starts += 1
	super()


func _music_held() -> bool:
	return not music_enabled or (game != null and game.state == JellyPopGame.State.PAUSED)


## A free player, or else the one started longest ago.
func _pick_voice() -> int:
	var oldest := 0
	for i in _players.size():
		if not _players[i].playing:
			return i
		if _started_at[i] < _started_at[oldest]:
			oldest = i
	return oldest


# --- Synthesis ---

static func make_launch() -> PackedFloat32Array:
	var n := int(0.26 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var phase := 0.0
	var noise := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 180.0 + 380.0 * (1.0 - exp(-t / 0.035))
		f *= 1.0 + 0.12 * sin(TAU * 24.0 * t) * exp(-t / 0.09)
		phase += TAU * f / RATE
		var tone := sin(phase) + 0.35 * sin(2.0 * phase) + 0.12 * sin(3.0 * phase)
		var env := minf(t / 0.004, 1.0) * exp(-t / 0.075)
		noise += (rng.randf_range(-1.0, 1.0) - noise) * 0.35
		out[i] = tone * env + noise * 0.8 * exp(-t / 0.006)
	return _finish(out)


static func make_explosion() -> PackedFloat32Array:
	var n := int(0.7 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var thump_phase := 0.0
	var squish_phase := 0.0
	var pop_phase := 0.0
	var noise := 0.0
	for i in n:
		var t := float(i) / RATE
		# Low thump: falling pitch, slow decay.
		thump_phase += TAU * (38.0 + 110.0 * exp(-t / 0.06)) / RATE
		var thump := sin(thump_phase) * minf(t / 0.002, 1.0) * exp(-t / 0.22)
		# Noise burst through a one-pole low-pass whose cutoff falls.
		var cutoff := 300.0 + 3500.0 * exp(-t / 0.05)
		noise += (rng.randf_range(-1.0, 1.0) - noise) * (1.0 - exp(-TAU * cutoff / RATE))
		var burst := noise * exp(-t / 0.09)
		# Squish: a wobbling, falling, slightly squared tone after the hit.
		var squish := 0.0
		var ts := t - 0.02
		if ts > 0.0:
			var f := (240.0 - 120.0 * (1.0 - exp(-ts / 0.08))) * (1.0 + 0.18 * sin(TAU * 16.0 * ts) * exp(-ts / 0.15))
			squish_phase += TAU * f / RATE
			squish = tanh(2.5 * sin(squish_phase)) * minf(ts / 0.01, 1.0) * exp(-ts / 0.13)
		pop_phase += TAU * (420.0 + 900.0 * exp(-t / 0.018)) / RATE
		var pop := sin(pop_phase) * minf(t / 0.001, 1.0) * exp(-t / 0.022)
		out[i] = tanh(1.6 * (thump + 1.2 * burst + 0.35 * squish + 0.55 * pop))
	# Debris: short blips falling in pitch, fading out over the tail.
	for k in 9:
		var start := int((0.08 + 0.035 * k + rng.randf_range(0.0, 0.02)) * RATE)
		var f := rng.randf_range(900.0, 2400.0)
		var level := 0.22 * (1.0 - float(k) / 10.0)
		for i in range(start, mini(start + int(0.035 * RATE), n)):
			var t := float(i - start) / RATE
			out[i] += level * sin(TAU * f * (t - 4.0 * t * t)) * minf(t / 0.001, 1.0) * exp(-t / 0.008)
	return _finish(out)


## Two bubbly notes up a fifth, each gliding up into pitch, with bell partials.
static func make_rescue() -> PackedFloat32Array:
	var n := int(0.36 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var second := t >= 0.09
		var tn := t - 0.09 if second else t
		var base := 990.0 if second else 660.0
		var f := base * (0.82 + 0.18 * (1.0 - exp(-tn / 0.012)))
		phase += TAU * f / RATE
		var tone := sin(phase) + 0.25 * sin(2.0 * phase) + 0.08 * sin(3.0 * phase)
		var env := minf(tn / 0.003, 1.0) * exp(-tn / (0.11 if second else 0.035))
		out[i] = tone * env * (1.0 if second else 0.8)
	return _finish(out)


## A soft "uh-oh": two descending notes, the second sagging, with vibrato.
static func make_death() -> PackedFloat32Array:
	var lead := int(DEATH_LEAD * RATE)
	var n := lead + int(0.75 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in range(lead, n):
		var t := float(i - lead) / RATE
		var second := t >= 0.2
		var tn := t - 0.2 if second else t
		var f := 392.0
		if second:
			f = 330.0 - 80.0 * (1.0 - exp(-tn / 0.25))
		f *= 1.0 + 0.025 * sin(TAU * 6.0 * t)
		phase += TAU * f / RATE
		var tone := tanh(1.4 * sin(phase)) + 0.2 * sin(2.0 * phase)
		var env := minf(tn / 0.015, 1.0)
		env *= exp(-tn / 0.3) if second else minf(1.0, (0.2 - tn) / 0.02)
		out[i] = tone * env * (1.0 if second else 0.85)
	return _finish(out)


## C5 E5 G5 arpeggio and a held, shimmering C6.
static func make_win() -> PackedFloat32Array:
	var lead := int(WIN_LEAD * RATE)
	var notes: Array[float] = [523.25, 659.25, 783.99, 1046.5]
	var step := 0.09
	var n := lead + int((step * 3.0 + 0.8) * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for k in notes.size():
		var start := lead + int(k * step * RATE)
		var last := k == notes.size() - 1
		var decay := 0.32 if last else 0.12
		var f := notes[k]
		for i in range(start, n):
			var t := float(i - start) / RATE
			var env := minf(t / 0.004, 1.0) * exp(-t / decay)
			var a := TAU * f * t
			var tone := sin(a) + 0.3 * sin(2.0 * a) + 0.1 * sin(3.0 * a)
			if last:
				tone += 0.5 * sin(TAU * f * 1.004 * t) + 0.15 * sin(TAU * f * 2.0 * 1.003 * t)
			out[i] += tone * env * (1.0 if last else 0.75)
	return _finish(out)


## Normalises to a peak of 1.0 and fades out the last 10 ms.
static func _finish(samples: PackedFloat32Array) -> PackedFloat32Array:
	var peak := 0.0
	for s in samples:
		peak = maxf(peak, absf(s))
	var fade := int(0.01 * RATE)
	var n := samples.size()
	for i in n:
		samples[i] = samples[i] / peak * minf(1.0, float(n - 1 - i) / fade)
	return samples


## 16-bit mono stream at `gain_db` (0 = peak at full scale).
static func to_stream(samples: PackedFloat32Array, gain_db: float) -> AudioStreamWAV:
	var gain := db_to_linear(gain_db)
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i] * gain, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = data
	return stream
