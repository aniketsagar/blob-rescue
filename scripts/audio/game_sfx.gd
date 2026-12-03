class_name GameSfx
extends Node
## Small procedural sound effects (the project has no audio assets). Each sound is
## synthesised once at start-up into an AudioStreamWAV and played from a small pool
## of players, so overlapping merges do not cut each other off.

const MIX_RATE := 22050
const POOL_SIZE := 6

var game: JellyPopGame

var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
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
	game.game_over.connect(func(_score: int, _best: int, _new_best: bool) -> void: play("over"))


func _exit_tree() -> void:
	for player in _players:
		player.stop()


func play(sound: String, pitch: float = 1.0) -> void:
	if not _sounds.has(sound) or _players.is_empty() or _silent:
		return
	var player := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	player.stream = _sounds[sound]
	player.pitch_scale = clampf(pitch, 0.25, 4.0)
	player.play()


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
