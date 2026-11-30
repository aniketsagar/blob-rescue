class_name SoftBody2D
extends RefCounted
## Pure physics data for one pressure-style soft body: a closed ring of particles
## held together by constraints. No Nodes, no rendering.
##
## Particle state is stored as structure-of-arrays (packed arrays) that are
## allocated once in build() and reused every step.
##
## NOTE: Solvers alias these arrays into locals (var pos := body.positions) for
## speed (~2x vs repeated property access). In Godot 4 packed arrays held in
## variables share their storage, so writes to the local update the body;
## verified on 4.7.2 and covered indirectly by tests/run_tests.gd. Never call
## duplicate() in a hot loop. Only build() and a PhysicsBackend (between solver
## loops, see physics_backend.gd) may replace the arrays, so do not keep a
## reference to them across ticks.

var params: SoftBodyParams

# --- Particle state (one entry per particle) ---
var positions := PackedVector2Array()
var prev_positions := PackedVector2Array()
var inv_masses := PackedFloat32Array()

## Collision radius shared by all particles of this body. The renderer inflates
## the outline by this amount so the visible edge matches the collision edge.
var particle_radius: float = 0.0
var particle_count: int = 0
## Increases every time build() replaces the rest configuration.
var build_revision: int = 0

# --- Rest configuration ---
## Particle offsets from the centroid in the rest pose (used by shape matching).
var rest_offsets := PackedVector2Array()
## Signed rest area (sign encodes winding; see compute_signed_area()).
var rest_area: float = 0.0
## +1 or -1: multiply a (t.y, -t.x) edge normal by this to point outward.
var winding_sign: float = 1.0

# --- Constraints ---
var edge_constraints := DistanceConstraint.new()
var bend_constraints := DistanceConstraint.new()
var area_constraint := AreaConstraint.new()
var shape_constraint := ShapeMatchConstraint.new()

# --- Derived state, refreshed by update_derived() / update_bounds() ---
var centroid := Vector2.ZERO
## Best-fit rotation of the current shape relative to the rest shape (radians).
var rotation: float = 0.0
## Axis-aligned bounds including particle radius.
var aabb := Rect2()


func _init(p_params: SoftBodyParams, center: Vector2) -> void:
	params = p_params
	build(center)


## (Re)creates particles and constraints as a circle around `center`.
## Allocates; call only on spawn or when a structural parameter changes.
func build(center: Vector2, initial_rotation: float = 0.0) -> void:
	build_revision += 1
	particle_count = maxi(params.particle_count, 6)
	var n := particle_count
	# Choose the ring radius and particle radius so that neighbouring particle
	# circles just touch (r = arc spacing / 2) and ring + r = requested radius.
	var ring_radius := params.radius / (1.0 + PI / float(n))
	particle_radius = ring_radius * PI / float(n)

	positions.resize(n)
	prev_positions.resize(n)
	inv_masses.resize(n)
	rest_offsets.resize(n)
	for i in n:
		var angle := TAU * float(i) / float(n) + initial_rotation
		var offset := Vector2(cos(angle), sin(angle)) * ring_radius
		positions[i] = center + offset
		prev_positions[i] = center + offset
		rest_offsets[i] = Vector2(cos(TAU * float(i) / float(n)), sin(TAU * float(i) / float(n))) * ring_radius
	update_mass()

	rest_area = compute_signed_area()
	winding_sign = 1.0 if rest_area >= 0.0 else -1.0

	edge_constraints.clear()
	bend_constraints.clear()
	for i in n:
		var j := (i + 1) % n
		var k := (i + 2) % n
		edge_constraints.add(i, j, positions[i].distance_to(positions[j]))
		bend_constraints.add(i, k, positions[i].distance_to(positions[k]))
	area_constraint.setup(n, rest_area)
	shape_constraint.setup(n)

	update_derived()


## Re-applies params.mass without rebuilding geometry.
func update_mass() -> void:
	var inv := float(particle_count) / maxf(params.mass, 0.001)
	for i in particle_count:
		inv_masses[i] = inv


## Shoelace formula. In Godot's y-down screen space a ring built with increasing
## angle (clockwise on screen) yields a positive value. Only consistency matters:
## rest and current areas are computed the same way.
func compute_signed_area() -> float:
	var pos := positions
	var n := particle_count
	var twice_area := 0.0
	var a := pos[n - 1]
	for i in n:
		var b := pos[i]
		twice_area += a.x * b.y - b.x * a.y
		a = b
	return twice_area * 0.5


func compute_centroid() -> Vector2:
	# Uniform particle masses, so the mass centre is the plain average.
	var pos := positions
	var sum := Vector2.ZERO
	for i in particle_count:
		sum += pos[i]
	return sum / float(particle_count)


## Least-squares rotation angle mapping rest offsets onto current offsets:
## theta = atan2(sum(q x p), sum(q . p)), with q = rest offset, p = current - c.
func compute_rotation(center: Vector2) -> float:
	var pos := positions
	var rest := rest_offsets
	var cross_sum := 0.0
	var dot_sum := 0.0
	for i in particle_count:
		var q := rest[i]
		var p := pos[i] - center
		cross_sum += q.x * p.y - q.y * p.x
		dot_sum += q.x * p.x + q.y * p.y
	return atan2(cross_sum, dot_sum)


func update_bounds() -> void:
	var pos := positions
	var min_p := pos[0]
	var max_p := pos[0]
	for i in range(1, particle_count):
		var p := pos[i]
		min_p = min_p.min(p)
		max_p = max_p.max(p)
	var r := Vector2(particle_radius, particle_radius)
	aabb = Rect2(min_p - r, max_p - min_p + r * 2.0)


## Refreshes centroid, rotation and bounds (called once per physics tick).
func update_derived() -> void:
	centroid = compute_centroid()
	rotation = compute_rotation(centroid)
	update_bounds()


## Mean per-step displacement (Verlet velocity * dt) of all particles.
func mean_step_velocity() -> Vector2:
	var pos := positions
	var prev := prev_positions
	var sum := Vector2.ZERO
	for i in particle_count:
		sum += pos[i] - prev[i]
	return sum / float(particle_count)


## Average particle speed in pixels per step; a cheap "is it at rest" metric.
func mean_step_speed() -> float:
	var sum := 0.0
	for i in particle_count:
		sum += positions[i].distance_to(prev_positions[i])
	return sum / float(particle_count)


func translate(delta: Vector2) -> void:
	for i in particle_count:
		positions[i] += delta
		prev_positions[i] += delta


## Sets a uniform velocity expressed as displacement per step.
func set_step_velocity(step_velocity: Vector2) -> void:
	for i in particle_count:
		prev_positions[i] = positions[i] - step_velocity


func is_state_finite() -> bool:
	for i in particle_count:
		var p := positions[i]
		var q := prev_positions[i]
		if not (is_finite(p.x) and is_finite(p.y) and is_finite(q.x) and is_finite(q.y)):
			return false
	return true
