class_name LevelRenderer
extends Node2D
## Draws the JellyPop level: background, walls and floor (the launcher is drawn by
## LauncherRenderer). Static, so it draws once (and again only if the window changes
## size).

const SKY_TOP := Color(0.10, 0.10, 0.16)
const SKY_BOTTOM := Color(0.06, 0.06, 0.09)
const GRID_COLOR := Color(1.0, 1.0, 1.0, 0.03)
const WALL_COLOR := Color(0.13, 0.14, 0.19)
const WALL_EDGE := Color(0.55, 0.6, 0.78, 0.35)
const FLOOR_COLOR := Color(0.15, 0.16, 0.22)

## Far enough to cover any screen shape around the 480 x 854 design view.
const EXTENT := Rect2(-1200, -2400, 2880, 3600)


func _ready() -> void:
	get_viewport().size_changed.connect(queue_redraw)


func _draw() -> void:
	var view := JellyPopLevel.VIEW_SIZE
	var b := JellyPopLevel.BOUNDS
	var floor_y := b.end.y
	draw_rect(EXTENT, SKY_BOTTOM)
	draw_polygon(
		PackedVector2Array([Vector2(EXTENT.position.x, -600), Vector2(EXTENT.end.x, -600),
				Vector2(EXTENT.end.x, floor_y), Vector2(EXTENT.position.x, floor_y)]),
		PackedColorArray([SKY_TOP, SKY_TOP, SKY_BOTTOM, SKY_BOTTOM]))
	var x := 40.0
	while x < view.x:
		draw_line(Vector2(x, -600), Vector2(x, floor_y), GRID_COLOR, 1.0)
		x += 40.0
	var y := floor_y - 40.0
	while y > -600:
		draw_line(Vector2(b.position.x, y), Vector2(b.end.x, y), GRID_COLOR, 1.0)
		y -= 40.0

	# Walls (outside the bounds) and floor.
	draw_rect(Rect2(EXTENT.position.x, -2400, b.position.x - EXTENT.position.x, floor_y + 2400), WALL_COLOR)
	draw_rect(Rect2(b.end.x, -2400, EXTENT.end.x - b.end.x, floor_y + 2400), WALL_COLOR)
	draw_rect(Rect2(EXTENT.position.x, floor_y, EXTENT.size.x, EXTENT.end.y - floor_y), FLOOR_COLOR)
	draw_line(Vector2(b.position.x, -600), Vector2(b.position.x, floor_y), WALL_EDGE, 2.0)
	draw_line(Vector2(b.end.x, -600), Vector2(b.end.x, floor_y), WALL_EDGE, 2.0)
	draw_line(Vector2(EXTENT.position.x, floor_y), Vector2(EXTENT.end.x, floor_y), WALL_EDGE, 2.0)

