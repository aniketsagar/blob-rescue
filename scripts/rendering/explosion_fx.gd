class_name ExplosionFx
extends Node2D
## Cosmetic explosion feedback for Blob Rescue (SESSION-029): cartoon star burst and
## flash, shockwave ring, sparks, smoke puffs, terrain debris and camera shake. Listens to BlobRescueGame.exploded.
##
## Purely visual: no physics bodies, nothing is written to the game except the camera's
## offset (which BlobRescueGame._to_world() takes back out, so aiming is unaffected),
## and it has its own random generator, so the game's sequence is untouched. The blob's
## ripple is BlobRenderer's, the sound BlobSfx's; all three start on the same signal.
##
## Fixed pools, allocated once. A new blast takes the oldest slot, and each particle
## pool is a ring, so any number of explosions costs at most the same to draw.

const MAX_BLASTS := 4
const SPARKS_PER_BLAST := 22
const DEBRIS_PER_BLAST := 14
## Fewest chunks a blast that removes material throws, however few cells it destroys.
const MIN_DEBRIS := 6
const SMOKE_PER_BLAST := 7
const MAX_SPARKS := MAX_BLASTS * SPARKS_PER_BLAST
const MAX_DEBRIS := MAX_BLASTS * DEBRIS_PER_BLAST
const MAX_SMOKE := MAX_BLASTS * SMOKE_PER_BLAST

const FLASH_TIME := 0.16
const RING_TIME := 0.3
const STAR_POINTS := 9
const SHAKE_TIME := 0.22
const SPARK_GRAVITY := 500.0
const DEBRIS_GRAVITY := 900.0

const SPARK_COLORS: Array[Color] = [Color("fff27a"), Color("ffb02e"), Color("ff5d73"), Color("7ce8ff"), Color("b6ff6e")]
const DEBRIS_COLORS: Array[Color] = [Color("8fe3ff"), Color("5b9dff"), Color("e6fbff")]
const DEBRIS_EDGE := Color("17245c")
const SMOKE_COLORS: Array[Color] = [Color("fff6e8"), Color("ffdcc2"), Color("eadfff")]

## The atlas: a crisp cartoon disc (left) and a soft glow (right).
const CELL := 64
const DISC := Rect2(0, 0, CELL, CELL)
const GLOW := Rect2(CELL, 0, CELL, CELL)

## Camera shake at its start, in px; 0 turns it off. Blasts do not add up.
@export_range(0.0, 20.0, 0.5) var shake_amplitude: float = 6.0

var game: BlobRescueGame


## A ring of particles with a fixed capacity.
class Pool:
	var position := PackedVector2Array()
	var velocity := PackedVector2Array()
	var age := PackedFloat32Array()
	var life := PackedFloat32Array() # 0 = free
	var size := PackedFloat32Array()
	var color := PackedColorArray()
	var next: int = 0

	func _init(capacity: int) -> void:
		for array in [position, velocity, age, life, size, color]:
			array.resize(capacity)

	func add(p: Vector2, v: Vector2, p_life: float, p_size: float, p_color: Color, delay: float = 0.0) -> void:
		position[next] = p
		velocity[next] = v
		age[next] = -delay
		life[next] = p_life
		size[next] = p_size
		color[next] = p_color
		next = (next + 1) % life.size()

	## Returns the number still alive.
	func advance(dt: float, gravity: float, drag: float) -> int:
		var alive := 0
		var keep := maxf(1.0 - drag * dt, 0.0)
		for i in life.size():
			if life[i] <= 0.0:
				continue
			age[i] += dt
			if age[i] >= life[i]:
				life[i] = 0.0
				continue
			alive += 1
			if age[i] < 0.0:
				continue
			var v := velocity[i] * keep
			v.y += gravity * dt
			velocity[i] = v
			position[i] += v * dt
		return alive

	func alive() -> int:
		var n := 0
		for value in life:
			if value > 0.0:
				n += 1
		return n

	func clear() -> void:
		life.fill(0.0)
		next = 0


var sparks := Pool.new(MAX_SPARKS)
var debris := Pool.new(MAX_DEBRIS)
var smoke := Pool.new(MAX_SMOKE)
## Flash and ring per blast: position, blast radius and age (< 0 = free).
var _blast_position := PackedVector2Array()
var _blast_radius := PackedFloat32Array()
var _blast_age := PackedFloat32Array()
var _next_blast: int = 0
var _shake_left: float = 0.0
var _active: bool = false
var _rng := RandomNumberGenerator.new()
var _atlas: ImageTexture


func _ready() -> void:
	_blast_position.resize(MAX_BLASTS)
	_blast_radius.resize(MAX_BLASTS)
	_blast_age.resize(MAX_BLASTS)
	_blast_age.fill(-1.0)
	_atlas = _make_atlas()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if game == null:
		game = owner as BlobRescueGame
	if game == null:
		return
	game.exploded.connect(func(at: Vector2, radius: float, removed: float, _killed: int) -> void:
		var cells := game.field.removed_cells.duplicate()
		while removed > 0.0 and cells.size() < MIN_DEBRIS:
			cells.append(at) # chips from the blast point
		burst(at, radius, cells))
	game.restarted.connect(clear)


## Starts the effects of one blast at `at`; `cells` are the centres of the terrain
## cells it destroyed (where the debris comes from).
func burst(at: Vector2, radius: float, cells: PackedVector2Array) -> void:
	_blast_position[_next_blast] = at
	_blast_radius[_next_blast] = radius
	_blast_age[_next_blast] = 0.0
	_next_blast = (_next_blast + 1) % MAX_BLASTS
	for i in SPARKS_PER_BLAST:
		var direction := Vector2.from_angle(TAU * (float(i) + _rng.randf()) / SPARKS_PER_BLAST)
		sparks.add(at + direction * radius * 0.2, direction * _rng.randf_range(230.0, 560.0),
				_rng.randf_range(0.34, 0.6), _rng.randf_range(5.0, 10.0), SPARK_COLORS[i % SPARK_COLORS.size()])
	for i in mini(DEBRIS_PER_BLAST, cells.size()):
		var from := cells[i * cells.size() / mini(DEBRIS_PER_BLAST, cells.size())]
		var away := (from - at).normalized() if from.distance_squared_to(at) > 1.0 else Vector2.from_angle(_rng.randf() * TAU)
		debris.add(from, away * _rng.randf_range(80.0, 220.0) + Vector2(0.0, -_rng.randf_range(60.0, 180.0)),
				_rng.randf_range(0.55, 0.8), _rng.randf_range(6.5, 11.0), DEBRIS_COLORS[i % DEBRIS_COLORS.size()])
	for i in SMOKE_PER_BLAST:
		var direction := Vector2.from_angle(TAU * (float(i) + _rng.randf()) / SMOKE_PER_BLAST)
		smoke.add(at + direction * radius * 0.35, direction * _rng.randf_range(70.0, 140.0) + Vector2(0.0, -25.0),
				_rng.randf_range(0.45, 0.7), _rng.randf_range(0.26, 0.4) * radius, SMOKE_COLORS[i % SMOKE_COLORS.size()], 0.05)
	_shake_left = SHAKE_TIME
	_active = true
	queue_redraw()


func clear() -> void:
	sparks.clear()
	debris.clear()
	smoke.clear()
	_blast_age.fill(-1.0)
	_next_blast = 0
	_shake_left = 0.0
	_active = false
	_rng.seed = 29
	_set_offset(Vector2.ZERO)
	queue_redraw()


## Blasts whose flash or ring is still showing.
func active_blasts() -> int:
	var n := 0
	for age in _blast_age:
		if age >= 0.0:
			n += 1
	return n


func is_active() -> bool:
	return _active


func _process(delta: float) -> void:
	# Held while paused; still plays out after a win or a failure.
	if game != null and game.state == JellyPopGame.State.PAUSED:
		return
	advance(delta)


## Moves every effect on by `dt` seconds. Public so tests can drive it.
func advance(dt: float) -> void:
	if not _active:
		return
	var alive := 0
	for i in MAX_BLASTS:
		if _blast_age[i] < 0.0:
			continue
		_blast_age[i] += dt
		if _blast_age[i] >= RING_TIME:
			_blast_age[i] = -1.0
		else:
			alive += 1
	alive += sparks.advance(dt, SPARK_GRAVITY, 3.0)
	alive += debris.advance(dt, DEBRIS_GRAVITY, 0.6)
	alive += smoke.advance(dt, -20.0, 3.5)
	_shake_left = maxf(_shake_left - dt, 0.0)
	_set_offset(_shake_offset())
	_active = alive > 0 or _shake_left > 0.0
	queue_redraw()


func _shake_offset() -> Vector2:
	if _shake_left <= 0.0 or shake_amplitude <= 0.0:
		return Vector2.ZERO
	var strength := shake_amplitude * pow(_shake_left / SHAKE_TIME, 2.0)
	var t := (SHAKE_TIME - _shake_left) * 75.0
	return Vector2(sin(t * 1.7 + 1.0), cos(t * 2.3)).limit_length(1.0) * strength


func _set_offset(offset: Vector2) -> void:
	if game != null and game.camera != null:
		game.camera.offset = offset


func _draw() -> void:
	if not _active:
		return
	for i in smoke.life.size():
		if smoke.life[i] > 0.0 and smoke.age[i] >= 0.0:
			# Solid cartoon puffs: swell, then shrink away.
			var t := smoke.age[i] / smoke.life[i]
			var r := smoke.size[i] * (0.7 + 0.6 * sin(t * PI * 0.75)) * (1.0 - t * t * t)
			_dot(DISC, smoke.position[i], r, Color(smoke.color[i], 0.85 * (1.0 - t * t)))
	for i in MAX_BLASTS:
		var age := _blast_age[i]
		if age < 0.0:
			continue
		var at := _blast_position[i]
		var radius := _blast_radius[i]
		if age < FLASH_TIME:
			var t := age / FLASH_TIME
			var fade := 1.0 - t * t
			var grow := 0.75 + 0.6 * (1.0 - (1.0 - t) * (1.0 - t))
			_dot(GLOW, at, radius * (1.5 + 0.8 * t), Color(1.0, 0.7, 0.25, 0.9 * (1.0 - t)))
			_star(at, radius * 1.35 * grow, float(i), Color(1.0, 0.48, 0.12, fade))
			_star(at, radius * 0.95 * grow, float(i) + 0.35, Color(1.0, 0.84, 0.2, fade))
			_dot(DISC, at, radius * 0.5 * grow, Color(1.0, 0.98, 0.88, fade))
		var p := age / RING_TIME
		var eased := 1.0 - (1.0 - p) * (1.0 - p)
		var ring := radius * (0.5 + 1.4 * eased)
		draw_arc(at, ring, 0.0, TAU, 40, Color(1.0, 0.95, 0.7, 0.95 * (1.0 - p)), 2.0 + 10.0 * (1.0 - p), true)
	for i in debris.life.size():
		if debris.life[i] > 0.0:
			var t := debris.age[i] / debris.life[i]
			var r := debris.size[i] * (1.0 - 0.45 * t)
			var alpha := 1.0 - t * t * t
			_dot(DISC, debris.position[i], r + 2.0, Color(DEBRIS_EDGE, alpha))
			_dot(DISC, debris.position[i], r, Color(debris.color[i], alpha))
			_dot(DISC, debris.position[i] - Vector2(r, r) * 0.3, r * 0.3, Color(1, 1, 1, 0.9 * alpha))
	for i in sparks.life.size():
		if sparks.life[i] > 0.0:
			var t := sparks.age[i] / sparks.life[i]
			var r := sparks.size[i] * (1.0 - t * t)
			var back := sparks.velocity[i] * 0.02
			_dot(DISC, sparks.position[i] - back * 2.0, r * 0.4, Color(sparks.color[i], 0.4))
			_dot(DISC, sparks.position[i] - back, r * 0.7, Color(sparks.color[i], 0.7))
			_dot(DISC, sparks.position[i], r, sparks.color[i])


## A spiky cartoon burst: STAR_POINTS tips of uneven length around `at`.
func _star(at: Vector2, radius: float, turn: float, color: Color) -> void:
	var points := PackedVector2Array()
	points.resize(STAR_POINTS * 2)
	for k in STAR_POINTS * 2:
		var reach := radius * (0.56 if k % 2 == 1 else (1.0 if k % 4 == 0 else 0.82))
		points[k] = at + Vector2.from_angle(TAU * k / (STAR_POINTS * 2) + turn) * reach
	draw_colored_polygon(points, color)


func _dot(region: Rect2, at: Vector2, radius: float, color: Color) -> void:
	draw_texture_rect_region(_atlas, Rect2(at - Vector2(radius, radius), Vector2(radius, radius) * 2.0), region, color)


static func _make_atlas() -> ImageTexture:
	var image := Image.create(CELL * 2, CELL, false, Image.FORMAT_RGBA8)
	var half := CELL * 0.5
	for y in CELL:
		for x in CELL:
			var d := Vector2(x + 0.5 - half, y + 0.5 - half).length() / half
			image.set_pixel(x, y, Color(1, 1, 1, clampf((0.94 - d) * half * 0.5, 0.0, 1.0)))
			var glow := clampf(1.0 - d, 0.0, 1.0)
			image.set_pixel(CELL + x, y, Color(1, 1, 1, glow * glow * (3.0 - 2.0 * glow)))
	return ImageTexture.create_from_image(image)
