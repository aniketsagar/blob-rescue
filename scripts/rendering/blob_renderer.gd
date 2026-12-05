class_name BlobRenderer
extends Node2D
## Draws the Blob Rescue blob (BlobField) as one translucent shape: the material grid
## goes into a small mask texture (one pixel per cell) that is stretched over the grid
## with linear filtering and drawn through blob.gdshader. Placed after the jellies in
## the scene, so the babies show through it, tinted. Reads the field only; the mask is
## rewritten when the game reports blob_changed.

const SHADER := preload("res://scripts/rendering/blob.gdshader")

var game: BlobRescueGame
var _image: Image
var _texture: ImageTexture


func _ready() -> void:
	if game == null:
		game = owner as BlobRescueGame
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	material = mat
	if game != null:
		game.blob_changed.connect(_refresh)
	_refresh()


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
