class_name LevelRenderer
extends Node2D
## Draws the JellyPop level: background, walls, floor, platforms and the launcher
## base. Static, so it draws once (and again only if the window changes size). Each
## static body is drawn from its particle outline inflated by its particle radius,
## which is exactly its collision edge.

const SKY_TOP := Color(0.10, 0.10, 0.16)
const SKY_BOTTOM := Color(0.06, 0.06, 0.09)
const GRID_COLOR := Color(1.0, 1.0, 1.0, 0.03)
const WALL_COLOR := Color(0.13, 0.14, 0.19)
const WALL_EDGE := Color(0.55, 0.6, 0.78, 0.35)
const FLOOR_COLOR := Color(0.15, 0.16, 0.22)
const PLATFORM_FILL := Color(0.30, 0.33, 0.45)
const PLATFORM_TOP := Color(0.62, 0.68, 0.88)
const PLATFORM_EDGE := Color(0.12, 0.13, 0.18)
const LAUNCHER_FILL := Color(0.26, 0.28, 0.38)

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

	for rect in JellyPopLevel.PLATFORMS:
		_draw_platform(rect)
	_draw_launcher_base()


func _draw_platform(rect: Rect2) -> void:
	var r := JellyPopLevel.STATIC_PARTICLE_RADIUS
	var style := StyleBoxFlat.new()
	style.bg_color = PLATFORM_FILL
	style.set_corner_radius_all(int(r))
	style.border_color = PLATFORM_EDGE
	style.set_border_width_all(2)
	style.anti_aliasing = true
	draw_style_box(style, rect)
	# Lit top edge.
	draw_line(rect.position + Vector2(r, 3), Vector2(rect.end.x - r, rect.position.y + 3), PLATFORM_TOP, 2.0, true)


func _draw_launcher_base() -> void:
	var outline := JellyPopLevel.launcher_outline()
	var r := JellyPopLevel.STATIC_PARTICLE_RADIUS
	# Inflate the triangle by the particle radius: offset each corner along its bisector.
	var grown := Geometry2D.offset_polygon(outline, r, Geometry2D.JOIN_ROUND)
	if grown.is_empty():
		return
	var shape: PackedVector2Array = grown[0]
	draw_colored_polygon(shape, LAUNCHER_FILL)
	var closed := shape.duplicate()
	closed.append(shape[0])
	draw_polyline(closed, PLATFORM_TOP, 2.0, true)
