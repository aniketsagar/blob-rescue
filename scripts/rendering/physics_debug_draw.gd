class_name PhysicsDebugDraw
extends Node2D
## Toggleable overlay showing raw physics state for every body in the world:
## particles (with collision radius), perimeter and bending constraints,
## particle indices, the raw particle outline, centroid/rotation, AABBs,
## contact points and the pointer grab.

const EDGE_COLOR := Color(0.35, 1.0, 0.55, 0.9)
const BEND_COLOR := Color(0.4, 0.7, 1.0, 0.35)
const PARTICLE_COLOR := Color(1.0, 1.0, 1.0, 0.85)
const INDEX_COLOR := Color(1.0, 0.95, 0.6, 0.95)
const AABB_COLOR := Color(1.0, 1.0, 1.0, 0.15)
const CONTACT_COLOR := Color(1.0, 0.25, 0.2, 0.95)
const GRAB_COLOR := Color(1.0, 0.8, 0.2, 0.95)

@export var show_indices: bool = true

var world: SoftBodyWorld


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _draw() -> void:
	if world == null:
		return
	var font := ThemeDB.fallback_font
	for body in world.bodies:
		_draw_constraints(body, body.bend_constraints, BEND_COLOR, 1.0)
		_draw_constraints(body, body.edge_constraints, EDGE_COLOR, 1.5)
		for i in body.particle_count:
			var p := body.positions[i]
			draw_arc(p, body.particle_radius, 0.0, TAU, 12, PARTICLE_COLOR, 1.0)
			draw_circle(p, 1.8, PARTICLE_COLOR)
			if show_indices:
				draw_string(font, p + Vector2(3, -3), str(i), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, INDEX_COLOR)
		draw_rect(body.aabb, AABB_COLOR, false, 1.0)
		var c := body.centroid
		draw_line(c, c + Vector2.RIGHT.rotated(body.rotation) * body.params.radius * 0.6, GRAB_COLOR, 1.5)
		draw_circle(c, 3.0, GRAB_COLOR)

	var contacts := world.contacts
	for k in contacts.count:
		draw_circle(contacts.points[k], 2.5, CONTACT_COLOR)

	var grab := world.grab
	if grab.is_active():
		draw_line(grab.body.centroid, grab.target, GRAB_COLOR, 1.0)
		draw_arc(grab.target, 6.0, 0.0, TAU, 16, GRAB_COLOR, 2.0)


func _draw_constraints(body: SoftBody2D, constraints: DistanceConstraint, color: Color, width: float) -> void:
	for c in constraints.count():
		draw_line(body.positions[constraints.index_a[c]], body.positions[constraints.index_b[c]], color, width)
