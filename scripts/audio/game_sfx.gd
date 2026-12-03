class_name GameSfx
extends Node
## JellyPop audio: background music and short sound effects.
##
## Music: the project's one audio asset, `sound/...little-slime's-adventure...mp3`
## (a 1 min 43 s music track, imported with looping on). It starts with every run,
## pauses with the game, stops at game over and when this node leaves the tree.
##
## Effects: the project has no effect recordings, so each effect is synthesised once
## at start-up into an AudioStreamWAV and played from a small pool of players, so
## overlapping merges do not cut each other off. The same effect is not started
## again within MIN_REPEAT seconds (several merges in one physics step play once).
##
## Everything is silent while the player has sound turned off
## (JellyPopGame.sound_enabled) and in headless runs.

const MIX_RATE := 22050
const POOL_SIZE := 6
const MUSIC_PATH := "res://sound/spencer_yk-little-slimex27s-adventure-151007.mp3"
## Music level under the effects (the track is mastered at about -16 LUFS).
const MUSIC_VOLUME_DB := -10.0
## Seconds before the same effect may start again.
const MIN_REPEAT := 0.05

var game: JellyPopGame
var music: AudioStreamPlayer
## Effects started per name (counted also when silent, so tests can check events).
var play_counts := {}
## Seconds; replaceable by tests.
var clock: Callable = func() -> float: return Time.get_ticks_usec() * 0.000001

var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _last_played := {}
## True from start_music() until stop_music(): the music belongs to the current run.
var _music_wanted: bool = false
## Headless runs (tests, servers) have no audio output; their dummy driver never
## releases finished playbacks, so nothing is played there.
var _silent: bool = DisplayServer.get_name() == "headless"


func _ready() -> void:
	if game == null:
		game = owner as JellyPopGame
	_sounds["shoot"] = _make(0.12, 260.0, 120.0, 0.0, 0.5)
	_sounds["merge"] = _make(0.22, 520.0, 980.0, 0.0, 0.45)
	_sounds["pop"] = _make(0.45, 300.0, 1400.0, 0.15, 0.5)
	_sounds["bump"] = _make(0.1, 160.0, 90.0, 0.2, 0.4)
	_sounds["grip"] = _make(0.35, 330.0, 660.0, 0.0, 0.35)
	_sounds["over"] = _make(0.6, 440.0, 140.0, 0.0, 0.45)
	for i in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_players.append(player)
	music = AudioStreamPlayer.new()
	music.name = "Music"
	music.stream = load(MUSIC_PATH) as AudioStream
	music.volume_db = MUSIC_VOLUME_DB
	add_child(music)
	if music.stream == null:
		push_warning("GameSfx: could not load %s" % MUSIC_PATH)
	if game == null:
		return
	game.shot.connect(func(_at: Vector2, _tier: int) -> void: play("shoot"))
	game.bumped.connect(func(_at: Vector2) -> void: play("bump"))
	game.merged.connect(func(_at: Vector2, from_tier: int, new_tier: int, _points: int, combo: int) -> void:
		if new_tier < 0:
			play("pop")
		else:
			# Higher pitch for small jellies and for longer combos.
			play("merge", 1.25 - 0.07 * float(from_tier) + 0.06 * float(mini(combo - 1, 6))))
	game.grip.state_changed.connect(func(state: int) -> void:
		if state == JellyGrip.State.ACTIVE or state == JellyGrip.State.READY:
			play("grip", 1.0 if state == JellyGrip.State.ACTIVE else 1.5))
	game.game_over.connect(func(_score: int, _best: int, _new_best: bool) -> void:
		stop_music()
		play("over"))
	game.restarted.connect(start_music)
	game.state_changed.connect(func(_state: int) -> void: _update_music_pause())
	game.sound_setting_changed.connect(func(_enabled: bool) -> void: _update_music_pause())


func _exit_tree() -> void:
	for player in _players:
		player.stop()
	if music != null:
		music.stop()


func is_enabled() -> bool:
	return game == null or game.sound_enabled


## Starts an effect. Returns false if it was skipped (sound off, unknown name, or
## the same effect started less than MIN_REPEAT s ago).
func play(sound: String, pitch: float = 1.0) -> bool:
	if not _sounds.has(sound) or _players.is_empty() or not is_enabled():
		return false
	var now: float = clock.call()
	if _last_played.has(sound) and now - float(_last_played[sound]) < MIN_REPEAT:
		return false
	_last_played[sound] = now
	play_counts[sound] = int(play_counts.get(sound, 0)) + 1
	if _silent:
		return true
	var player := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	player.stream = _sounds[sound]
	player.pitch_scale = clampf(pitch, 0.25, 4.0)
	player.play()
	return true


## True when the music is playing and audible (not paused, not stopped).
func music_running() -> bool:
	return _music_wanted and not _music_held()


## Starts the music from the beginning (a new run).
func start_music() -> void:
	_music_wanted = true
	if music.stream != null and not _silent:
		music.play()
	_update_music_pause()


func stop_music() -> void:
	_music_wanted = false
	music.stop()
	music.stream_paused = false



## Music is held (paused in place) while the game is paused or sound is off.
func _music_held() -> bool:
	return not is_enabled() or (game != null and game.state == JellyPopGame.State.PAUSED)


func _update_music_pause() -> void:
	if music == null:
		return
	music.stream_paused = _music_wanted and _music_held()


## A sine sweep from f0 to f1 Hz over `length` s with a fast attack and an
## exponential decay, plus optional noise. 16-bit mono.
static func _make(length: float, f0: float, f1: float, noise: float, volume: float) -> AudioStreamWAV:
	var count := int(length * MIX_RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in count:
		var t := float(i) / float(count)
		var freq := lerpf(f0, f1, t)
		phase += TAU * freq / MIX_RATE
		var envelope := minf(t * 40.0, 1.0) * exp(-5.0 * t)
		var sample := sin(phase) * (1.0 - noise) + rng.randf_range(-1.0, 1.0) * noise
		data.encode_s16(i * 2, int(clampf(sample * envelope * volume, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream
