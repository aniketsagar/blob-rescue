class_name SoftBodyWorld
extends Node
## Owns all soft bodies and steps them together on Godot's fixed physics tick.
##
## Per physics tick (60 Hz) the step is split into `substeps`. Each substep:
##   1. Verlet-integrate every body, then resolve boundary contacts with
##      restitution/friction (velocity response).
##      Then the weak smoothing constraints (bending, shape memory) once.
##   2. `iterations` passes of: stiff internal constraints (edges, area),
##      pointer grab, boundary projection.
##   3. One jelly-vs-jelly collision pass (AABB culled), then boundaries again.
## Substepping is cheaper and more stable than adding iterations for stiff,
## fast-moving contacts.

signal body_recovered(body: SoftBody2D)

## Play area. Floor = bottom edge, walls = left/right edges, top is open.
@export var bounds := Rect2(14.0, -4000.0, 452.0, 4778.0)
@export_range(0.0, 5000.0, 10.0) var gravity: float = 1400.0
@export_range(1, 30, 1) var iterations: int = 6
@export_range(1, 8, 1) var substeps: int = 4
@export var paused: bool = false

var bodies: Array[SoftBody2D] = []
var grab := GrabConstraint.new()
var contacts := CollisionSolver.ContactBuffer.new()
## Wall-clock cost of the last step in microseconds (for the HUD).
var last_step_usec: int = 0
## Average of the last step costs (exponential moving average).
var average_step_usec: float = 0.0


func add_body(body: SoftBody2D) -> void:
	if not bodies.has(body):
		bodies.append(body)


func remove_body(body: SoftBody2D) -> void:
	if grab.body == body:
		grab.release()
	bodies.erase(body)


func _physics_process(delta: float) -> void:
	if paused:
		return
	step(delta)


## Advances the simulation by `dt` seconds. Public so tests can drive it.
func step(dt: float) -> void:
	var start := Time.get_ticks_usec()
	var steps := maxi(substeps, 1)
	var iters := maxi(iterations, 1)
	var h := dt / float(steps)
	var gravity_vector := Vector2(0.0, gravity)
	contacts.clear()

	for s in steps:
		var record := contacts if s == steps - 1 else null
		for body in bodies:
			# Never move more than one particle radius per substep (anti-tunnelling).
			VerletIntegrator.integrate(body, gravity_vector, h, body.particle_radius)
			CollisionSolver.resolve_bounds_with_response(body, bounds, record)
			ConstraintSolver.solve_substep(body)

		for _i in iters:
			for body in bodies:
				ConstraintSolver.solve_iteration(body, iters)
			grab.solve(iters)
			for body in bodies:
				CollisionSolver.project_bounds(body, bounds)

		if bodies.size() > 1:
			for body in bodies:
				body.update_bounds()
			for a in bodies.size():
				for b in range(a + 1, bodies.size()):
					CollisionSolver.solve_body_pair(bodies[a], bodies[b], record)
			for body in bodies:
				CollisionSolver.project_bounds(body, bounds)

	for body in bodies:
		if not body.is_state_finite():
			_recover(body)
		body.update_derived()

	last_step_usec = Time.get_ticks_usec() - start
	average_step_usec = lerpf(average_step_usec, float(last_step_usec), 0.05)


## Safety net: a body with NaN/INF state is rebuilt at the top centre instead of
## corrupting the whole simulation.
func _recover(body: SoftBody2D) -> void:
	push_warning("SoftBodyWorld: non-finite soft body state, rebuilding body.")
	if grab.body == body:
		grab.release()
	body.build(Vector2(bounds.get_center().x, bounds.end.y - 500.0))
	body_recovered.emit(body)


## Returns the body under `point` (or within `margin` of its edge), or null.
func pick_body(point: Vector2, margin: float = 16.0) -> SoftBody2D:
	var best: SoftBody2D = null
	var best_dist := INF
	for body in bodies:
		if not body.aabb.grow(margin).has_point(point):
			continue
		var d := body.centroid.distance_to(point)
		if d < best_dist:
			best_dist = d
			best = body
	return best
