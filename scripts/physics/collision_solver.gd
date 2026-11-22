class_name CollisionSolver
extends RefCounted
## Collision handling for soft bodies.
##
## 1. Static boundaries (floor, left wall, right wall; open top) as half-spaces.
##    resolve_bounds_with_response() runs once per substep right after
##    integration: it projects particles out and rewrites prev_position so the
##    Verlet velocity is reflected with restitution and reduced by friction.
##    project_bounds() is position-only and runs inside the solver iterations.
## 2. Jelly-vs-jelly: particle-vs-particle circle contacts between different
##    bodies, AABB-culled, mass-weighted. A new collider type only needs another
##    static function here; the particle data model does not change.

## Below this normal speed (pixels per step) contacts are inelastic, which
## prevents resting particles from micro-bouncing.
const REST_SPEED := 0.15


## Fixed-capacity buffer of contact points for debug drawing (no allocation per step).
class ContactBuffer:
	var points := PackedVector2Array()
	var count: int = 0

	func _init(capacity: int = 512) -> void:
		points.resize(capacity)

	func clear() -> void:
		count = 0

	func add(point: Vector2) -> void:
		if count < points.size():
			points[count] = point
			count += 1


static func resolve_bounds_with_response(body: SoftBody2D, bounds: Rect2, contacts: ContactBuffer) -> void:
	var r := body.particle_radius
	var min_x := bounds.position.x + r
	var max_x := bounds.end.x - r
	var max_y := bounds.end.y - r
	var elasticity := body.params.elasticity
	var tangent_keep := 1.0 - body.params.friction
	var pos := body.positions # shared storage, see SoftBody2D note
	var prev := body.prev_positions

	for i in body.particle_count:
		var p := pos[i]
		if p.x >= min_x and p.x <= max_x and p.y <= max_y:
			continue
		var v := p - prev[i]
		if p.y > max_y:
			p.y = max_y
			v = _reflect(v, Vector2.UP, elasticity, tangent_keep)
		if p.x < min_x:
			p.x = min_x
			v = _reflect(v, Vector2.RIGHT, elasticity, tangent_keep)
		elif p.x > max_x:
			p.x = max_x
			v = _reflect(v, Vector2.LEFT, elasticity, tangent_keep)
		pos[i] = p
		prev[i] = p - v
		if contacts != null:
			contacts.add(p)


## n points from the wall into the play area.
static func _reflect(v: Vector2, n: Vector2, elasticity: float, tangent_keep: float) -> Vector2:
	var vn := v.dot(n)
	if vn >= 0.0:
		return v
	var vt := v - n * vn
	var e := elasticity if -vn > REST_SPEED else 0.0
	return vt * tangent_keep - n * (vn * e)


## Position-only projection used inside solver iterations.
static func project_bounds(body: SoftBody2D, bounds: Rect2) -> void:
	var r := body.particle_radius
	var min_x := bounds.position.x + r
	var max_x := bounds.end.x - r
	var max_y := bounds.end.y - r
	var pos := body.positions # shared storage, see SoftBody2D note
	for i in body.particle_count:
		var p := pos[i]
		if p.x >= min_x and p.x <= max_x and p.y <= max_y:
			continue
		pos[i] = Vector2(clampf(p.x, min_x, max_x), minf(p.y, max_y))


## Pushes overlapping particles of two different bodies apart.
## Requires up-to-date aabb on both bodies. Returns the number of contacts.
static func solve_body_pair(a: SoftBody2D, b: SoftBody2D, contacts: ContactBuffer) -> int:
	if not a.aabb.intersects(b.aabb):
		return 0
	var min_dist := a.particle_radius + b.particle_radius
	var min_dist_sq := min_dist * min_dist
	var b_zone := b.aabb.grow(a.particle_radius)
	var hits := 0
	var pos_a := a.positions # shared storage, see SoftBody2D note
	var pos_b := b.positions
	var inv_b := b.inv_masses
	for i in a.particle_count:
		var pa := pos_a[i]
		if not b_zone.has_point(pa):
			continue
		var wa := a.inv_masses[i]
		for j in b.particle_count:
			var pb := pos_b[j]
			var delta := pb - pa
			var dist_sq := delta.length_squared()
			if dist_sq >= min_dist_sq or dist_sq < 1e-9:
				continue
			var wb := inv_b[j]
			var w := wa + wb
			if w <= 0.0:
				continue
			var dist := sqrt(dist_sq)
			var correction := delta * ((dist - min_dist) / (dist * w))
			pa += correction * wa
			pos_b[j] = pb - correction * wb
			hits += 1
			if contacts != null:
				contacts.add(pa + delta * 0.5)
		pos_a[i] = pa
	return hits
