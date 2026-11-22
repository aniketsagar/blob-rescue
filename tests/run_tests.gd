extends SceneTree
## Headless behavioural tests for the Jelly Lab.
##
## Run:  Godot_console.exe --headless --path . --script res://tests/run_tests.gd
## Exit code 0 = all passed, 1 = failures.
##
## The real main scene is instanced and the world is stepped manually at a fixed
## 1/60 s so results are deterministic. Input paths (drag, keys) are exercised by
## sending real InputEvents through the viewport.

const DT := 1.0 / 60.0

var _failures: int = 0
var _lab: JellyLab


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene: PackedScene = load("res://scenes/main/jelly_lab.tscn")
	_lab = scene.instantiate()
	root.add_child(_lab)
	await process_frame
	_lab.world.paused = true # we step manually

	_test_fall_impact_settle()
	await _test_drag_and_fling()
	_test_keys_reset_spawn_debug_pause()
	_test_multi_jelly_stack()
	_test_parameter_extremes()
	_test_performance()

	print("")
	if _failures == 0:
		print("ALL TESTS PASSED")
	else:
		print("%d CHECK(S) FAILED" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  PASS  ", message)
	else:
		print("  FAIL  ", message)
		_failures += 1


func _steps(count: int) -> void:
	for i in count:
		_lab.world.step(DT)


func _first_body() -> SoftBody2D:
	return _lab.world.bodies[0]


func _floor_y() -> float:
	return _lab.world.bounds.end.y


func _max_particle_y(body: SoftBody2D) -> float:
	var m := -INF
	for i in body.particle_count:
		m = maxf(m, body.positions[i].y)
	return m


func _aspect(body: SoftBody2D) -> float:
	body.update_bounds()
	return body.aabb.size.y / body.aabb.size.x


func _test_fall_impact_settle() -> void:
	print("[fall / impact / bounce / settle]")
	_lab.reset_lab()
	var body := _first_body()
	var start_y := body.centroid.y
	var rest_area := body.rest_area
	_steps(15)
	body.update_derived()
	_check(body.centroid.y > start_y + 20.0, "jelly falls under gravity (dy=%.1f px after 0.25 s)" % (body.centroid.y - start_y))

	var touched_tick := -1
	var min_aspect := 10.0
	var min_area_ratio := 10.0
	var went_up_after_touch := false
	var prev_centroid_y := body.centroid.y
	for tick in 240:
		_steps(1)
		var bottom := _max_particle_y(body) + body.particle_radius
		if touched_tick < 0 and bottom >= _floor_y() - 0.5:
			touched_tick = tick
		if touched_tick >= 0:
			min_aspect = minf(min_aspect, _aspect(body))
			min_area_ratio = minf(min_area_ratio, body.compute_signed_area() / rest_area)
			if body.centroid.y < prev_centroid_y - 0.5:
				went_up_after_touch = true
		prev_centroid_y = body.centroid.y
	_check(touched_tick >= 0, "jelly reaches the floor (tick %d)" % touched_tick)
	_check(min_aspect < 0.9, "jelly visibly squashes on impact (min height/width = %.2f)" % min_aspect)
	_check(min_area_ratio > 0.7, "area is preserved during impact (min area ratio = %.2f)" % min_area_ratio)
	_check(went_up_after_touch, "jelly rebounds upward after impact")

	_steps(480)
	var speed := body.mean_step_speed()
	var area_ratio := body.compute_signed_area() / rest_area
	var aspect := _aspect(body)
	_check(speed < 0.05, "jelly settles (mean particle speed %.4f px/step)" % speed)
	_check(absf(area_ratio - 1.0) < 0.12, "settled area close to rest (ratio %.3f)" % area_ratio)
	_check(aspect > 0.75 and aspect < 1.05, "settled shape is a slightly flattened blob (h/w %.2f)" % aspect)
	_check(_max_particle_y(body) + body.particle_radius <= _floor_y() + 0.5, "jelly rests on, not through, the floor")


func _send_mouse_button(world_pos: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = _to_viewport(world_pos)
	root.push_input(event, true)


func _send_mouse_motion(world_pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = _to_viewport(world_pos)
	root.push_input(event, true)


func _to_viewport(world_pos: Vector2) -> Vector2:
	return _lab.get_viewport().get_canvas_transform() * world_pos


func _test_drag_and_fling() -> void:
	print("[drag / stretch / release / fling]")
	_lab.reset_lab()
	_steps(360)
	var body := _first_body()
	var rest_height := body.aabb.size.y
	var grab_point := body.centroid + Vector2(0, -body.params.radius * 0.6)
	_send_mouse_button(grab_point, true)
	await process_frame
	_check(_lab.world.grab.is_active(), "mouse press on the jelly starts a grab")

	# Pull the top upward by 160 px over half a second, then hold.
	var stretched_height := 0.0
	for i in 50:
		_send_mouse_motion(grab_point + Vector2(0, -160.0 * minf(float(i + 1) / 30.0, 1.0)))
		_steps(1)
		stretched_height = maxf(stretched_height, body.aabb.size.y)
	_check(stretched_height > rest_height * 1.2, "dragging stretches the jelly (peak height %.0f -> %.0f px)" % [rest_height, stretched_height])

	_send_mouse_button(grab_point + Vector2(0, -160), false)
	await process_frame
	_check(not _lab.world.grab.is_active(), "mouse release ends the grab")
	_steps(360)
	var aspect := _aspect(body)
	_check(aspect > 0.75 and aspect < 1.05, "jelly snaps back after release (h/w %.2f)" % aspect)

	# Fling: a fast upward drag released mid-motion (away from the walls).
	_lab.reset_lab()
	_steps(360)
	body = _first_body()
	grab_point = body.centroid
	_send_mouse_button(grab_point, true)
	await process_frame
	for i in 10:
		_send_mouse_motion(grab_point + Vector2(3.0 * (i + 1), -14.0 * (i + 1)))
		_steps(1)
	_send_mouse_button(grab_point + Vector2(30, -140), false)
	await process_frame
	var released_y := body.centroid.y
	var vel := body.mean_step_velocity() / (DT / float(_lab.world.substeps))
	var peak_y := released_y
	for i in 30:
		_steps(1)
		peak_y = minf(peak_y, body.centroid.y)
	_check(vel.y < -300.0, "release keeps pointer velocity (vy = %.0f px/s)" % vel.y)
	_check(peak_y < released_y - 20.0, "flung jelly keeps rising after release (%.0f px)" % (released_y - peak_y))


func _press_key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = true
	root.push_input(event, true)
	var up := event.duplicate() as InputEventKey
	up.pressed = false
	root.push_input(up)


func _test_keys_reset_spawn_debug_pause() -> void:
	print("[keyboard: Space / R / D / Esc]")
	_lab.reset_lab()
	_press_key(KEY_SPACE)
	_press_key(KEY_SPACE)
	_check(_lab.world.bodies.size() == 3, "Space spawns jellies (bodies = %d)" % _lab.world.bodies.size())
	_steps(30)
	_press_key(KEY_R)
	var body := _first_body()
	_check(_lab.world.bodies.size() == 1, "R resets to a single jelly (bodies = %d)" % _lab.world.bodies.size())
	_check(body.centroid.distance_to(JellyLab.START_POSITION) < 1.0, "R puts the jelly back at the start position")
	var was_visible := _lab.debug_draw.visible
	_press_key(KEY_D)
	_check(_lab.debug_draw.visible != was_visible, "D toggles debug overlay on")
	_press_key(KEY_D)
	_check(_lab.debug_draw.visible == was_visible, "D toggles debug overlay off")
	var was_paused := _lab.world.paused
	_press_key(KEY_ESCAPE)
	_check(_lab.world.paused != was_paused, "Esc toggles pause")
	_press_key(KEY_ESCAPE)
	_check(_lab.world.paused == was_paused, "Esc toggles resume")


func _test_multi_jelly_stack() -> void:
	print("[multiple jellies]")
	_lab.reset_lab()
	for i in 7:
		_lab.spawn_random()
	_check(_lab.world.bodies.size() == 8, "8 jellies spawned")
	_steps(900)
	var ok_finite := true
	var ok_bounds := true
	var min_sep_ratio := 10.0
	var b := _lab.world.bounds
	for body in _lab.world.bodies:
		ok_finite = ok_finite and body.is_state_finite()
		ok_bounds = ok_bounds and body.aabb.position.x >= b.position.x - 1.0 and body.aabb.end.x <= b.end.x + 1.0 and body.aabb.end.y <= b.end.y + 1.0
	var bodies := _lab.world.bodies
	for i in bodies.size():
		for j in range(i + 1, bodies.size()):
			var sep := bodies[i].centroid.distance_to(bodies[j].centroid) / (bodies[i].params.radius + bodies[j].params.radius)
			min_sep_ratio = minf(min_sep_ratio, sep)
	_check(ok_finite, "all jelly states finite")
	_check(ok_bounds, "all jellies inside walls and above floor")
	_check(min_sep_ratio > 0.6, "jellies do not pass through each other (min centre distance = %.2f x radii sum)" % min_sep_ratio)


func _test_parameter_extremes() -> void:
	print("[parameter extremes stay stable]")
	var p := _lab.params
	var w := _lab.world
	var saved := SoftBodyParams.new()
	saved.copy_from(p)
	var saved_world := [w.gravity, w.iterations, w.substeps]
	var cases := [
		["stiffness 0", func() -> void: p.stiffness = 0.0],
		["stiffness 0.5", func() -> void: p.stiffness = 0.5],
		["edge stiffness 0.02", func() -> void: p.edge_stiffness = 0.02],
		["edge stiffness 1.0", func() -> void: p.edge_stiffness = 1.0],
		["iterations 1", func() -> void: w.iterations = 1],
		["iterations 20", func() -> void: w.iterations = 20],
		["substeps 1", func() -> void: w.substeps = 1],
		["gravity 4000", func() -> void: w.gravity = 4000.0],
		["damping 0", func() -> void: p.damping = 0.0],
		["damping 8", func() -> void: p.damping = 8.0],
		["elasticity 1", func() -> void: p.elasticity = 1.0],
		["mass 0.2", func() -> void: p.mass = 0.2],
		["mass 10", func() -> void: p.mass = 10.0],
		["particles 8", func() -> void: p.particle_count = 8],
		["particles 40", func() -> void: p.particle_count = 40],
		["all soft (area 0, stiffness 0, bending 0)", func() -> void:
			p.area_stiffness = 0.0
			p.stiffness = 0.0
			p.bending_stiffness = 0.0],
	]
	for c in cases:
		p.copy_from(saved)
		w.gravity = saved_world[0]
		w.iterations = saved_world[1]
		w.substeps = saved_world[2]
		(c[1] as Callable).call()
		_lab.reset_lab()
		_lab.spawn_random()
		_lab.spawn_random()
		var ok := true
		for t in 400:
			w.step(DT)
		for body in w.bodies:
			ok = ok and body.is_state_finite() and body.aabb.end.y <= w.bounds.end.y + 1.0 and body.aabb.size.x < 600.0
		_check(ok, "stable with %s" % c[0])
	p.copy_from(saved)
	w.gravity = saved_world[0]
	w.iterations = saved_world[1]
	w.substeps = saved_world[2]
	_lab.reset_lab()


func _test_performance() -> void:
	print("[performance]")
	_lab.reset_lab()
	for i in 9:
		_lab.spawn_random()
	_steps(120)
	var start := Time.get_ticks_usec()
	_steps(120)
	var per_tick_ms := float(Time.get_ticks_usec() - start) / 120.0 / 1000.0
	print("  INFO  10 jellies x %d particles: %.2f ms per 60 Hz physics tick" % [_lab.params.particle_count, per_tick_ms])
	_check(per_tick_ms < 8.0, "physics for 10 jellies fits in half a 60 FPS frame on this machine")
	_lab.reset_lab()
