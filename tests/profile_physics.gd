extends SceneTree
## Rough per-component cost of the soft body step (GDScript hot loops).
## Run: Godot_console.exe --headless --path . --script res://tests/profile_physics.gd

const RUNS := 2000


func _initialize() -> void:
	var params := SoftBodyParams.new()
	var body := SoftBody2D.new(params, Vector2(240, 400))
	var bounds := Rect2(14, -4000, 452, 4778)
	var other := SoftBody2D.new(params, Vector2(240 + params.radius * 1.6, 400))
	body.update_bounds()
	other.update_bounds()
	var contacts := CollisionSolver.ContactBuffer.new()

	_time("integrate", func() -> void: VerletIntegrator.integrate(body, Vector2(0, 1400), 1.0 / 240.0, 8.0))
	_time("bounds response", func() -> void: CollisionSolver.resolve_bounds_with_response(body, bounds, null))
	_time("edges", func() -> void: body.edge_constraints.solve(body, 0.1))
	_time("bending", func() -> void: body.bend_constraints.solve(body, 0.1))
	_time("area", func() -> void: body.area_constraint.solve(body, 0.1, 1.0))
	_time("shape match", func() -> void: body.shape_constraint.solve(body, 0.01))
	_time("project bounds", func() -> void: CollisionSolver.project_bounds(body, bounds))
	_time("body pair (overlapping AABB)", func() -> void: CollisionSolver.solve_body_pair(body, other, contacts))
	_time("update_bounds", func() -> void: body.update_bounds())
	quit()


func _time(label: String, fn: Callable) -> void:
	var start := Time.get_ticks_usec()
	for i in RUNS:
		fn.call()
	print("%-30s %6.1f us" % [label, float(Time.get_ticks_usec() - start) / RUNS])
