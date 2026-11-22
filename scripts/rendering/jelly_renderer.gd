class_name JellyRenderer
extends Node2D
## Procedural renderer for one soft body. It reads particle positions only and
## never writes physics state.
##
## Pipeline per frame (all buffers reused; reallocated only when the particle
## count changes):
##   1. Hull: each particle pushed outward along its vertex normal by the
##      particle radius, so the drawn edge matches the collision edge.
##   2. Closed Catmull-Rom spline through the hull -> smooth outline samples.
##   3. Fill as a triangle fan from the centroid with per-vertex colours
##      (lighter core, darker lower rim) -> soft gradient. A fan never fails to
##      triangulate, even if an extreme drag makes the outline self-intersect.
##   4. Inner glass rim, outline, specular highlights, face.
##
## The node expects an identity transform: positions are in world space.

@export var base_color := Color("ff5fa2")
@export_range(0.0, 1.0, 0.01) var highlight_intensity: float = 0.75
## Fill opacity (1 - transparency).
@export_range(0.1, 1.0, 0.01) var opacity: float = 0.86
@export_range(0.0, 10.0, 0.5) var outline_thickness: float = 3.0
## Eye radius as a fraction of the jelly radius.
@export_range(0.0, 0.3, 0.005) var eye_size: float = 0.11
@export var show_face: bool = true
@export_range(2, 12, 1) var samples_per_segment: int = 5

var body: SoftBody2D

var _hull := PackedVector2Array()
var _outline := PackedVector2Array()  # spline samples + closing point
var _inner := PackedVector2Array()
var _fan_points := PackedVector2Array()
var _fan_colors := PackedColorArray()
var _fan_indices := PackedInt32Array()

var _blink_timer: float = 0.0
var _blink_amount: float = 0.0


func _ready() -> void:
	_blink_timer = randf_range(1.5, 4.0)


func _process(delta: float) -> void:
	_update_blink(delta)
	queue_redraw()


func _update_blink(delta: float) -> void:
	_blink_timer -= delta
	if _blink_timer <= 0.0:
		_blink_amount = 1.0
		_blink_timer = randf_range(2.0, 5.0)
	_blink_amount = maxf(_blink_amount - delta * 7.0, 0.0)


func _draw() -> void:
	if body == null or body.particle_count < 3:
		return
	_ensure_buffers()
	_build_hull()
	_build_outline()
	var center := body.centroid
	var extent := _half_extent()
	_draw_fill(center, extent)
	_draw_rim_and_outline(center)
	_draw_highlights(center, extent)
	if show_face:
		_draw_face(center, extent)


func _ensure_buffers() -> void:
	var n := body.particle_count
	var m := n * samples_per_segment
	if _hull.size() == n and _outline.size() == m + 1:
		return
	_hull.resize(n)
	_outline.resize(m + 1)
	_inner.resize(m + 1)
	_fan_points.resize(m + 1)
	_fan_colors.resize(m + 1)
	_fan_indices.resize(m * 3)
	for k in m:
		_fan_indices[k * 3] = 0
		_fan_indices[k * 3 + 1] = 1 + k
		_fan_indices[k * 3 + 2] = 1 + (k + 1) % m


func _build_hull() -> void:
	var n := body.particle_count
	var r := body.particle_radius
	for i in n:
		var prev := body.positions[(i + n - 1) % n]
		var next := body.positions[(i + 1) % n]
		var t := next - prev
		var normal := Vector2(t.y, -t.x) * body.winding_sign
		var len := normal.length()
		normal = normal / len if len > 1e-6 else Vector2.ZERO
		_hull[i] = body.positions[i] + normal * r


## Uniform closed Catmull-Rom spline through the hull points.
func _build_outline() -> void:
	var n := body.particle_count
	var spp := samples_per_segment
	var inv := 1.0 / float(spp)
	for i in n:
		var p0 := _hull[(i + n - 1) % n]
		var p1 := _hull[i]
		var p2 := _hull[(i + 1) % n]
		var p3 := _hull[(i + 2) % n]
		var a := p1 * 2.0
		var b := p2 - p0
		var c := p0 * 2.0 - p1 * 5.0 + p2 * 4.0 - p3
		var d := -p0 + p1 * 3.0 - p2 * 3.0 + p3
		for s in spp:
			var t := float(s) * inv
			_outline[i * spp + s] = (a + b * t + c * (t * t) + d * (t * t * t)) * 0.5
	_outline[n * spp] = _outline[0]


func _half_extent() -> Vector2:
	var size := body.aabb.size * 0.5
	return Vector2(maxf(size.x, 1.0), maxf(size.y, 1.0))


func _draw_fill(center: Vector2, extent: Vector2) -> void:
	var m := _outline.size() - 1
	var alpha := opacity
	var core := base_color.lightened(0.38)
	core.a = alpha * 0.92
	_fan_points[0] = center
	_fan_colors[0] = core
	for k in m:
		var p := _outline[k]
		_fan_points[k + 1] = p
		# -1 at the top of the blob, +1 at the bottom: darker lower rim.
		var vertical := clampf((p.y - center.y) / extent.y, -1.0, 1.0)
		var rim := base_color.darkened(0.12 + 0.18 * vertical) if vertical > 0.0 else base_color.lightened(-0.12 * vertical)
		rim.a = alpha
		_fan_colors[k + 1] = rim
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _fan_indices, _fan_points, _fan_colors)


func _draw_rim_and_outline(center: Vector2) -> void:
	# Inner "glass" rim: the outline pulled slightly toward the centre.
	var inset := clampf(body.params.radius * 0.1, 3.0, 9.0)
	for k in _outline.size():
		var p := _outline[k]
		var to_center := center - p
		var len := to_center.length()
		_inner[k] = p + (to_center / len) * inset if len > inset * 2.0 else p
	var rim_color := Color(1.0, 1.0, 1.0, 0.16 * highlight_intensity)
	draw_polyline(_inner, rim_color, maxf(inset * 0.6, 1.5), true)
	if outline_thickness > 0.0:
		var outline_color := base_color.darkened(0.5)
		outline_color.a = minf(opacity + 0.1, 1.0)
		draw_polyline(_outline, outline_color, outline_thickness, true)


func _draw_highlights(center: Vector2, extent: Vector2) -> void:
	if highlight_intensity <= 0.0:
		return
	# Light comes from the upper left and does not rotate with the jelly.
	var main_pos := center + Vector2(-0.4 * extent.x, -0.5 * extent.y)
	_draw_ellipse(main_pos, Vector2(0.3 * extent.x, 0.14 * extent.y), -0.55,
			Color(1.0, 1.0, 1.0, 0.5 * highlight_intensity))
	var dot_pos := center + Vector2(-0.12 * extent.x, -0.7 * extent.y)
	draw_circle(dot_pos, maxf(0.06 * extent.x, 2.0), Color(1.0, 1.0, 1.0, 0.8 * highlight_intensity), true, -1.0, true)
	# Faint bounce light on the lower right.
	var bounce_pos := center + Vector2(0.45 * extent.x, 0.45 * extent.y)
	_draw_ellipse(bounce_pos, Vector2(0.16 * extent.x, 0.07 * extent.y), -0.7,
			Color(1.0, 1.0, 1.0, 0.18 * highlight_intensity))


func _draw_face(center: Vector2, extent: Vector2) -> void:
	var rest_radius := body.params.radius
	# Squash factors make the face flatten and widen with the body.
	var squash := Vector2(clampf(extent.x / rest_radius, 0.6, 1.6), clampf(extent.y / rest_radius, 0.5, 1.6))
	var rot := body.rotation
	var eye_radius := rest_radius * eye_size
	var ink := base_color.darkened(0.82)
	ink.a = 0.95

	for side in [-1.0, 1.0]:
		var offset := Vector2(side * 0.33 * rest_radius, -0.06 * rest_radius).rotated(rot) * squash
		var eye_pos := center + offset
		var open := 1.0 - _blink_amount * 0.9
		var radii := Vector2(eye_radius * 0.82 * squash.x, eye_radius * 1.1 * squash.y * open)
		_draw_ellipse(eye_pos, radii, rot, ink)
		if open > 0.5:
			var sparkle := eye_pos + Vector2(-0.3, -0.38).rotated(rot) * eye_radius
			draw_circle(sparkle, eye_radius * 0.34, Color(1, 1, 1, 0.95), true, -1.0, true)
		var cheek := center + Vector2(side * 0.52 * rest_radius, 0.16 * rest_radius).rotated(rot) * squash
		_draw_ellipse(cheek, Vector2(eye_radius * 0.95, eye_radius * 0.5) * squash, rot, Color(1.0, 0.45, 0.55, 0.32))

	var mouth := center + Vector2(0.0, 0.12 * rest_radius).rotated(rot) * squash
	var mouth_radius := rest_radius * 0.1 * squash.x
	draw_arc(mouth, mouth_radius, rot + 0.2 * PI, rot + 0.8 * PI, 12, ink, maxf(rest_radius * 0.04, 1.5), true)


func _draw_ellipse(pos: Vector2, radii: Vector2, angle: float, color: Color) -> void:
	if radii.x <= 0.01 or radii.y <= 0.01:
		return
	draw_set_transform(pos, angle, radii)
	draw_circle(Vector2.ZERO, 1.0, color, true, -1.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
