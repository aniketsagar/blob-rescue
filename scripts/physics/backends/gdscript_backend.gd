class_name GDScriptPhysicsBackend
extends PhysicsBackend
## The reference solver. The Rust backend must reproduce it (tests/parity/).
##
## Per physics tick the step is split into `substeps`. Each substep:
##   1. Verlet-integrate every body, then resolve boundary contacts with
##      restitution/friction (velocity response).
##      Then the weak smoothing constraints (bending, shape memory) once.
##   2. `iterations` passes of: stiff internal constraints (edges, area),
##      pointer grab (displacement-limited, see GrabConstraint), boundary projection.
##   3. One jelly-vs-jelly collision pass (AABB culled): particle contacts, edge-skin
##      contact, then deep-penetration recovery in both directions; then boundaries
##      again.
## Substepping is cheaper and more stable than adding iterations for stiff,
## fast-moving contacts.

var _shell := CollisionSolver.ShellBuffer.new()


func backend_name() -> String:
	return "gdscript"


func step(world: SoftBodyWorld, dt: float) -> void:
	var bodies := world.bodies
	var bounds := world.bounds
	var grab := world.grab
	var contacts := world.contacts
	var recovery_cap_factor := world.recovery_cap_factor
	var shell_target_factor := world.shell_target_factor
	var steps := maxi(world.substeps, 1)
	var iters := maxi(world.iterations, 1)
	var h := dt / float(steps)
	var gravity_vector := Vector2(0.0, world.gravity)
	contacts.clear()

	for s in steps:
		var record := contacts if s == steps - 1 else null
		for body in bodies:
			# Never move more than one particle radius per substep (anti-tunnelling).
			VerletIntegrator.integrate(body, gravity_vector, h, body.particle_radius)
			CollisionSolver.resolve_bounds_with_response(body, bounds, record)
			ConstraintSolver.solve_substep(body)

		grab.begin_substep()
		for _i in iters:
			for body in bodies:
				ConstraintSolver.solve_iteration(body, iters)
			grab.solve(iters)
			for body in bodies:
				CollisionSolver.project_bounds(body, bounds)

		if bodies.size() > 1:
			for body in bodies:
				body.update_bounds()
			for _pass in world.contact_passes:
				var use_shell := shell_target_factor > 0.0
				_shell.clear()
				for a in bodies.size():
					for b in range(a + 1, bodies.size()):
						var pa := bodies[a]
						var pb := bodies[b]
						if use_shell:
							var gate := (pa.particle_radius + pb.particle_radius) * world.shell_gate_factor
							CollisionSolver.solve_body_pair(pa, pb, record, _shell, gate * gate)
						else:
							CollisionSolver.solve_body_pair(pa, pb, record)
				if use_shell:
					CollisionSolver.resolve_shell_contacts(_shell, shell_target_factor, recovery_cap_factor)
				# Extra recovery passes only run while the previous pass still recovered
				# something: with nothing embedded a repeat pass cannot find anything
				# either (positions are unchanged), so this is exact, not approximate.
				for _r in world.recovery_passes:
					var recovered := 0
					for a in bodies.size():
						for b in range(a + 1, bodies.size()):
							recovered += CollisionSolver.recover_embedded(bodies[a], bodies[b], record, recovery_cap_factor)
							recovered += CollisionSolver.recover_embedded(bodies[b], bodies[a], record, recovery_cap_factor)
					if recovered == 0:
						break
			for body in bodies:
				CollisionSolver.project_bounds(body, bounds)

	for body in bodies:
		if not body.is_state_finite():
			world.recover_body(body)
		body.update_derived()
