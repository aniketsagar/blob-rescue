class_name CeilingRenderer
extends Node2D
## Draws the puzzle mode's ceiling (PuzzleLevel.ceiling_rect()) and everything above
## it, so the space above the ceiling reads as solid. Reads the level only; static,
## so it draws once (and again only if the window changes size).

const FILL := Color(0.13, 0.14, 0.19)
const UNDERSIDE := Color(0.20, 0.22, 0.30)
const EDGE := Color(0.62, 0.9, 0.78, 0.55)
const STUD := Color(0.62, 0.9, 0.78, 0.16)

var game: JellyPuzzleGame


func _ready() -> void:
	if game == null:
		game = owner as JellyPuzzleGame
	get_viewport().size_changed.connect(queue_redraw)


func _draw() -> void:
	if game == null or game.level == null or not game.level.ceiling_enabled:
		return
	var rect := game.level.ceiling_rect()
	var extent := LevelRenderer.EXTENT
	# Solid from far above down to the ceiling's top, then the ceiling body itself.
	draw_rect(Rect2(extent.position.x, extent.position.y, extent.size.x, rect.position.y - extent.position.y), FILL)
	draw_rect(rect, UNDERSIDE)
	# A dotted strip along the underside marks it as sticky.
	var y := rect.end.y - 5.0
	var x := rect.position.x + 10.0
	while x < rect.end.x - 4.0:
		draw_circle(Vector2(x, y), 2.0, STUD, true, -1.0, true)
		x += 16.0
	draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.end.y), EDGE, 2.0)
