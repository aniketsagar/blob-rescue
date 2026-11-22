class_name ArenaRenderer
extends Node2D
## Draws the lab background, floor and walls from the world's bounds.
## Purely visual; collision is defined by SoftBodyWorld.bounds.

const TOP_COLOR := Color(0.09, 0.095, 0.13)
const BOTTOM_COLOR := Color(0.05, 0.052, 0.07)
const GRID_COLOR := Color(1.0, 1.0, 1.0, 0.035)
const FLOOR_COLOR := Color(0.16, 0.17, 0.22)
const FLOOR_EDGE_COLOR := Color(0.55, 0.6, 0.75, 0.6)
const WALL_COLOR := Color(0.55, 0.6, 0.75, 0.18)

@export var view_size := Vector2(480, 854)
@export var grid_spacing: float = 40.0

var world: SoftBodyWorld


func _draw() -> void:
	var view := Rect2(Vector2.ZERO, view_size)
	draw_polygon(
		PackedVector2Array([view.position, Vector2(view.end.x, 0), view.end, Vector2(0, view.end.y)]),
		PackedColorArray([TOP_COLOR, TOP_COLOR, BOTTOM_COLOR, BOTTOM_COLOR]))

	var x := grid_spacing
	while x < view.end.x:
		draw_line(Vector2(x, 0), Vector2(x, view.end.y), GRID_COLOR, 1.0)
		x += grid_spacing
	var y := grid_spacing
	while y < view.end.y:
		draw_line(Vector2(0, y), Vector2(view.end.x, y), GRID_COLOR, 1.0)
		y += grid_spacing

	if world == null:
		return
	var b := world.bounds
	var floor_y := b.end.y
	draw_rect(Rect2(0, floor_y, view.end.x, view.end.y - floor_y), FLOOR_COLOR)
	draw_line(Vector2(0, floor_y), Vector2(view.end.x, floor_y), FLOOR_EDGE_COLOR, 2.0, true)
	draw_rect(Rect2(0, 0, b.position.x, floor_y), Color(FLOOR_COLOR, 0.6))
	draw_rect(Rect2(b.end.x, 0, view.end.x - b.end.x, floor_y), Color(FLOOR_COLOR, 0.6))
	draw_line(Vector2(b.position.x, 0), Vector2(b.position.x, floor_y), WALL_COLOR, 2.0)
	draw_line(Vector2(b.end.x, 0), Vector2(b.end.x, floor_y), WALL_COLOR, 2.0)
