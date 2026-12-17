class_name BlobRenderer
extends Node2D
## Draws the Blob Rescue blob (BlobField) as one translucent shape: the material grid
## goes into a small mask texture (one pixel per cell) that is stretched over the grid
## with linear filtering and drawn through blob.gdshader. Placed after the jellies in
## the scene, so the babies show through it, tinted. Reads the field only; the mask is
## rewritten when the game reports blob_changed. Each explosion also sends a short
## ripple through the drawn shape (SESSION-029); the blob itself does not move.

const SHADER := preload("res://scripts/rendering/blob.gdshader")
## Ripples shown at once (the size of the shader's array) and how long one lasts, s.
const MAX_RIPPLES := 4
const RIPPLE_TIME := 0.45

var game: BlobRescueGame
var _image: Image
var _texture: ImageTexture
## Per ripple: x, y = blast point in px from the grid origin, z = age / RIPPLE_TIME,
## w = 1 while running.
var _ripples := PackedVector4Array()
var _next_ripple: int = 0


func _ready() -> void:
	if game == null:
		game = owner as BlobRescueGame
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	material = mat
	_ripples.resize(MAX_RIPPLES)
	if game != null:
		game.blob_changed.connect(_refresh)
		game.exploded.connect(func(at: Vector2, _radius: float, _removed: float, _killed: int) -> void: ripple(at))
		game.restarted.connect(clear_ripples)
	_upload_ripples()
	_refresh()


## Starts a ripple at world point `at`, replacing the oldest if all are running.
func ripple(at: Vector2) -> void:
	var p := at - game.field.origin
	_ripples[_next_ripple] = Vector4(p.x, p.y, 0.0, 1.0)
	_next_ripple = (_next_ripple + 1) % MAX_RIPPLES
	_upload_ripples()


func clear_ripples() -> void:
	_ripples.fill(Vector4.ZERO)
	_next_ripple = 0
	_upload_ripples()


func active_ripples() -> int:
	var n := 0
	for r in _ripples:
		if r.w > 0.0:
			n += 1
	return n


func _process(delta: float) -> void:
	if game != null and game.state != JellyPopGame.State.PAUSED:
		advance(delta)


## Moves the ripples on by `dt` seconds. Public so tests can drive it.
func advance(dt: float) -> void:
	var changed := false
	for i in MAX_RIPPLES:
		var r := _ripples[i]
		if r.w <= 0.0:
			continue
		r.z += dt / RIPPLE_TIME
		if r.z >= 1.0:
			r = Vector4.ZERO
		_ripples[i] = r
		changed = true
	if changed:
		_upload_ripples()


func _upload_ripples() -> void:
	var mat := material as ShaderMaterial
	mat.set_shader_parameter("ripples", _ripples)
	if game != null and game.field.cols > 0:
		mat.set_shader_parameter("size_px", Vector2(game.field.cols, game.field.rows) * game.field.cell)


func _refresh() -> void:
	if game == null or game.field.cols == 0:
		return
	var f := game.field
	if _image == null or _image.get_width() != f.cols or _image.get_height() != f.rows:
		_image = Image.create(f.cols, f.rows, false, Image.FORMAT_L8)
		f.write_mask(_image)
		_texture = ImageTexture.create_from_image(_image)
	else:
		f.write_mask(_image)
		_texture.update(_image)
	queue_redraw()


func _draw() -> void:
	if _texture == null:
		return
	var f := game.field
	draw_texture_rect(_texture, Rect2(f.origin, Vector2(f.cols, f.rows) * f.cell), false)
