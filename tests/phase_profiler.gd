class_name PhaseProfiler
extends RefCounted
## Profiling-only replica of SoftBodyWorld.step() that times each phase separately.
##
## It calls exactly the same solver functions in exactly the same order as
## SoftBodyWorld.step() (read from scripts/physics/soft_body_world.gd). It exists
## because the real step() only reports one total. It changes no physics state
## beyond what step() would, uses the world's own parameters, and is NOT used by the
## game. If SoftBodyWorld.step() changes, this must be updated; callers should
## cross-check `total` against a control world driven by world.step().
##
## Timer cost: each phase is bracketed by two Time.get_ticks_usec() calls. The
## per-call overhead is measured by calibrate() and reported by the callers.

enum Phase {
	INTEGRATE, BOUNDS_RESPONSE, WEAK_BEND, WEAK_SHAPE, EDGES, AREA, GRAB,
	PROJECT_ITER, UPDATE_BOUNDS, PAIR_PASS, SHELL, RECOVERY, PROJECT_CONTACT, FINISH,
	COUNT,
}

const NAMES: Array[String] = [
	"integrate", "bounds response", "bending (weak)", "shape match (weak)",
	"edges", "area", "grab", "project bounds (iter)", "update_bounds",
	"pair pass (cull+contacts)", "edge-skin resolve", "penetration recovery",
	"project bounds (contact)", "finite check + derived",
]

## Accumulated microseconds per phase for the step in progress.
var tick_us := PackedInt64Array()
var total_us: int = 0
var _shell := CollisionSolver.ShellBuffer.new()
var _pair_calls: int = 0
## Number of solve_body_pair calls in the last step (cull + contact tests).
var last_pair_calls: int = 0
var last_contact_count: int = 0


func _init() -> void:
	tick_us.resize(Phase.COUNT)


## Mean cost in microseconds of one Time.get_ticks_usec() call on this machine.
static func calibrate() -> float:
	var n := 200000
	var sink := 0
	var t0 := Time.get_ticks_usec()
	for i in n:
		sink += Time.get_ticks_usec()
	var elapsed := Time.get_ticks_usec() - t0
	if sink == 42:
		print("")
	return float(elapsed) / float(n)


func step(world: SoftBodyWorld, dt: float) -> void:
	var t_start := Time.get_ticks_usec()
	for k in Phase.COUNT:
		tick_us[k] = 0
	_pair_calls = 0
	var bodies := world.bodies
	var grab := world.grab
	var bounds := world.bounds
	var steps := maxi(world.substeps, 1)
	var iters := maxi(world.iterations, 1)
	var h := dt / float(steps)
	var gravity_vector := Vector2(0.0, world.gravity)
	var contacts := world.contacts
	contacts.clear()

	for s in steps:
		var record := contacts if s == steps - 1 else null
		for body in bodies:
			var t := Time.get_ticks_usec()
			VerletIntegrator.integrate(body, gravity_vector, h, body.particle_radius)
			var t1 := Time.get_ticks_usec()
			tick_us[Phase.INTEGRATE] += t1 - t
			CollisionSolver.resolve_bounds_with_response(body, bounds, record)
			var t2 := Time.get_ticks_usec()
			tick_us[Phase.BOUNDS_RESPONSE] += t2 - t1
			var p := body.params
			body.bend_constraints.solve(body, clampf(p.bending_stiffness, 0.0, 1.0))
			var t3 := Time.get_ticks_usec()
			tick_us[Phase.WEAK_BEND] += t3 - t2
			body.shape_constraint.solve(body, clampf(p.stiffness, 0.0, 1.0))
			tick_us[Phase.WEAK_SHAPE] += Time.get_ticks_usec() - t3

		grab.begin_substep()
		for _i in iters:
			for body in bodies:
				var p := body.params
				var t := Time.get_ticks_usec()
				body.edge_constraints.solve(body, ConstraintSolver.iteration_stiffness(p.edge_stiffness, iters))
				var t1 := Time.get_ticks_usec()
				tick_us[Phase.EDGES] += t1 - t
				body.area_constraint.solve(body, ConstraintSolver.iteration_stiffness(p.area_stiffness, iters), p.pressure)
				tick_us[Phase.AREA] += Time.get_ticks_usec() - t1
			var tg := Time.get_ticks_usec()
			grab.solve(iters)
			var tp := Time.get_ticks_usec()
			tick_us[Phase.GRAB] += tp - tg
			for body in bodies:
				CollisionSolver.project_bounds(body, bounds)
			tick_us[Phase.PROJECT_ITER] += Time.get_ticks_usec() - tp

		if bodies.size() > 1:
			var tb := Time.get_ticks_usec()
			for body in bodies:
				body.update_bounds()
			tick_us[Phase.UPDATE_BOUNDS] += Time.get_ticks_usec() - tb
			for _pass in world.contact_passes:
				var use_shell := world.shell_target_factor > 0.0
				_shell.clear()
				var tc := Time.get_ticks_usec()
				for a in bodies.size():
					for b in range(a + 1, bodies.size()):
						var pa := bodies[a]
						var pb := bodies[b]
						_pair_calls += 1
						if use_shell:
							var gate := (pa.particle_radius + pb.particle_radius) * world.shell_gate_factor
							CollisionSolver.solve_body_pair(pa, pb, record, _shell, gate * gate)
						else:
							CollisionSolver.solve_body_pair(pa, pb, record)
				var td := Time.get_ticks_usec()
				tick_us[Phase.PAIR_PASS] += td - tc
				if use_shell:
					CollisionSolver.resolve_shell_contacts(_shell, world.shell_target_factor, world.recovery_cap_factor)
				var te := Time.get_ticks_usec()
				tick_us[Phase.SHELL] += te - td
				for _r in world.recovery_passes:
					var recovered := 0
					for a in bodies.size():
						for b in range(a + 1, bodies.size()):
							recovered += CollisionSolver.recover_embedded(bodies[a], bodies[b], record, world.recovery_cap_factor)
							recovered += CollisionSolver.recover_embedded(bodies[b], bodies[a], record, world.recovery_cap_factor)
					if recovered == 0:
						break
				var tf := Time.get_ticks_usec()
				tick_us[Phase.RECOVERY] += tf - te
				for body in bodies:
					CollisionSolver.project_bounds(body, bounds)
				tick_us[Phase.PROJECT_CONTACT] += Time.get_ticks_usec() - tf

	var tz := Time.get_ticks_usec()
	for body in bodies:
		if not body.is_state_finite():
			push_warning("PhaseProfiler: non-finite state (not recovered by the profiler)")
		body.update_derived()
	var t_end := Time.get_ticks_usec()
	tick_us[Phase.FINISH] += t_end - tz
	total_us = t_end - t_start
	last_pair_calls = _pair_calls
	last_contact_count = contacts.count


## Statistics over an array of per-tick values (microseconds).
static func stats(values: PackedFloat64Array) -> Dictionary:
	var n := values.size()
	if n == 0:
		return {"mean": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0}
	var sorted := values.duplicate()
	sorted.sort()
	var sum := 0.0
	for v in values:
		sum += v
	return {
		"mean": sum / n,
		"p95": sorted[mini(int(n * 0.95), n - 1)],
		"p99": sorted[mini(int(n * 0.99), n - 1)],
		"max": sorted[n - 1],
	}
