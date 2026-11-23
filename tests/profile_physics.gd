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
	_profile_overlapping_pair(params)
	_profile_piles(params)
	quit()


## The "body pair" figure above is misleading: the first call separates the two
## bodies, so every later call measures the cheap no-contact case. Here the
## overlap is restored before each call, and the restore cost is timed and
## reported separately so it can be subtracted.
func _profile_overlapping_pair(params: SoftBodyParams) -> void:
	var a := SoftBody2D.new(params, Vector2(240, 400))
	var b := SoftBody2D.new(params, Vector2(240 + params.radius * 1.5, 400))
	var saved_a := a.positions.duplicate()
	var saved_b := b.positions.duplicate()
	a.update_bounds()
	b.update_bounds()
	var contacts := CollisionSolver.ContactBuffer.new()

	var restore := func() -> void:
		for i in a.particle_count:
			a.positions[i] = saved_a[i]
			b.positions[i] = saved_b[i]
	var restore_us := _time("  restore overlap only", restore)
	var pair_us := _time("  pair pass + restore", func() -> void:
		restore.call()
		CollisionSolver.solve_body_pair(a, b, contacts))
	print("%-30s %6.1f us   (pair pass with real contacts, restore subtracted)" % ["body pair (overlapping)", pair_us - restore_us])


## Whole-tick cost of settled piles and of a pile being dragged (the case that
## tangled). N jellies in rows of 3, 4 substeps x 6 iterations, defaults.
func _profile_piles(params: SoftBodyParams) -> void:
	print("")
	print("Whole-world step cost (avg over the measured ticks, after 480 settle ticks):")
	var counts: Array = [2, 6, 10, 12, 16]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("counts="):
			counts = Array(arg.trim_prefix("counts=").split(",")).map(func(v: String) -> int: return int(v))
	for count in counts:
		var world := _make_pile(params, count)
		for i in 480:
			world.step(1.0 / 60.0)
		var settled_us := _avg_step_us(world, 300, null)
		var dragged := _avg_step_us(world, 120, world.bodies[0])
		print("  %2d jellies: settled %7.0f us/tick (%.2f ms) | dragging bottom jelly %7.0f us/tick (%.2f ms)" % [
			count, settled_us, settled_us / 1000.0, dragged, dragged / 1000.0])
		world.free()


## Optional command-line overrides:  -- recovery=X passes=N  (world defaults otherwise)
func _make_pile(params: SoftBodyParams, count: int) -> SoftBodyWorld:
	var world := SoftBodyWorld.new()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("recovery="):
			world.recovery_cap_factor = float(arg.trim_prefix("recovery="))
		elif arg.begins_with("passes="):
			world.contact_passes = int(arg.trim_prefix("passes="))
		elif arg.begins_with("shell="):
			world.shell_target_factor = float(arg.trim_prefix("shell="))
		elif arg.begins_with("rpasses="):
			world.recovery_passes = int(arg.trim_prefix("rpasses="))
	for i in count:
		var row := i / 3
		var col := i % 3
		var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
		world.add_body(SoftBody2D.new(params, Vector2(x, 700.0 - row * 125.0)))
	return world


func _avg_step_us(world: SoftBodyWorld, ticks: int, drag_body: SoftBody2D) -> float:
	var total := 0
	var start := Vector2.ZERO
	var pointer := Vector2.ZERO
	if drag_body != null:
		start = drag_body.centroid
		pointer = start
		world.grab.begin(drag_body, start)
	for tick in ticks:
		if drag_body != null:
			var goal := start + (Vector2(0, -400) if (tick / 15) % 2 == 0 else Vector2(60, 0))
			pointer = pointer.move_toward(Vector2(clampf(goal.x, 20.0, 460.0), maxf(goal.y, 40.0)), 40.0)
			world.grab.target = pointer
		world.step(1.0 / 60.0)
		total += world.last_step_usec
	world.grab.release()
	return float(total) / float(ticks)


func _time(label: String, fn: Callable) -> float:
	var start := Time.get_ticks_usec()
	for i in RUNS:
		fn.call()
	var per_call := float(Time.get_ticks_usec() - start) / RUNS
	print("%-30s %6.1f us" % [label, per_call])
	return per_call
