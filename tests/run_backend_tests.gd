extends SceneTree
## Tests of the backend interface and of the Jelly Lab on the Rust backend: selection,
## lockstep equality of both backends through the real scene, switching mid-run,
## lifecycle and limits. Needs the native library (rust/build.ps1).
##
## Run:  Godot_console.exe --headless --path . --script res://tests/run_backend_tests.gd
## Do not pass -- physics=...: the argument would override what these tests select.
## Exit code 0 = all passed. Warnings about non-finite state are expected.

const DT := 1.0 / 60.0
const SCENE := "res://scenes/main/jelly_lab.tscn"

var _failures := 0
var _checks := 0
## Test sections that ran to their end.
var _completed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not RustPhysicsBackend.is_available():
		print("  FAIL  the native library is not loaded: run rust/build.ps1, then --import")
		quit(1)
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(SoftBodyWorld.BACKEND_ARGUMENT):
			print("  FAIL  run these tests without -- %s" % argument)
			quit(1)
			return
	await _test_selection()
	await _test_lockstep(false)
	await _test_lockstep(true)
	await _test_recovery_signals()
	await _test_limits_and_debug_view()
	await _test_scene_churn()
	_check(_completed == 6, "every test section ran to its end (%d of 6)" % _completed)
	print("")
	if _failures == 0:
		print("ALL BACKEND TESTS PASSED (%d checks)" % _checks)
	else:
		print("%d of %d CHECK(S) FAILED" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if condition:
		print("  PASS  ", message)
	else:
		print("  FAIL  ", message)
		_failures += 1


func _new_lab() -> JellyLab:
	var lab: JellyLab = (load(SCENE) as PackedScene).instantiate()
	root.add_child(lab)
	lab.world.paused = true
	return lab


func _free_lab(lab: JellyLab) -> void:
	lab.queue_free()
	await process_frame


func _test_selection() -> void:
	print("[backend selection]")
	var bare := SoftBodyWorld.new()
	_check(bare.requested_backend() == SoftBodyWorld.Backend.GDSCRIPT and bare.backend_name() == "gdscript",
			"a bare world uses the GDScript reference")
	bare.backend = SoftBodyWorld.Backend.RUST
	_check(bare.backend_name() == "rust", "changing the property changes the backend")
	bare.backend = SoftBodyWorld.Backend.AUTO
	_check(bare.backend_name() == "rust", "AUTO picks Rust when the library is loaded")
	ProjectSettings.set_setting(SoftBodyWorld.BACKEND_SETTING, "gdscript")
	bare.backend = SoftBodyWorld.Backend.RUST
	_check(bare.backend_name() == "gdscript", "the project setting overrides the property")
	ProjectSettings.set_setting(SoftBodyWorld.BACKEND_SETTING, "nonsense")
	bare.backend = SoftBodyWorld.Backend.AUTO
	_check(bare.backend_name() == "rust", "an unknown setting value is ignored (warning expected)")
	ProjectSettings.set_setting(SoftBodyWorld.BACKEND_SETTING, null)
	bare.use_backend(GDScriptPhysicsBackend.new())
	_check(bare.backend_name() == "gdscript", "use_backend pins a backend")
	_check(SoftBodyWorld.parse_backend(" Rust ") == SoftBodyWorld.Backend.RUST
			and SoftBodyWorld.parse_backend("AUTO") == SoftBodyWorld.Backend.AUTO
			and SoftBodyWorld.parse_backend("c++") == -1, "backend names are parsed")
	bare.free()
	var lab := _new_lab()
	await process_frame
	_check(lab.world.backend == SoftBodyWorld.Backend.AUTO and lab.world.backend_name() == "rust",
			"the Jelly Lab scene runs on Rust")
	await process_frame # process_frame is emitted before the nodes' _process
	_check(lab.hud.text.contains("(rust)"), "the HUD names the backend")
	await _free_lab(lab)
	_completed += 1


# --------------------------------------------------------------------------
# Lockstep: the same actions on two labs must give the same state every tick.
# --------------------------------------------------------------------------

var _a: JellyLab
var _b: JellyLab
var _mismatches := 0
var _first_mismatch := ""
var _compared_ticks := 0
var _max_rotation_error := 0.0
var _switch := false
var _rust_solver: PhysicsBackend
var _script_solver: PhysicsBackend


func _both(action: Callable) -> void:
	action.call(_a)
	action.call(_b)


func _mismatch(what: String) -> void:
	_mismatches += 1
	if _first_mismatch.is_empty():
		_first_mismatch = "tick %d: %s" % [_compared_ticks, what]


func _compare() -> void:
	var wa := _a.world
	var wb := _b.world
	if wa.bodies.size() != wb.bodies.size():
		_mismatch("body count %d vs %d" % [wa.bodies.size(), wb.bodies.size()])
		return
	for i in wa.bodies.size():
		var x := wa.bodies[i]
		var y := wb.bodies[i]
		if x.positions != y.positions: _mismatch("positions of body %d" % i)
		if x.prev_positions != y.prev_positions: _mismatch("previous positions of body %d" % i)
		if x.centroid != y.centroid: _mismatch("centroid of body %d" % i)
		if x.aabb != y.aabb: _mismatch("bounds of body %d" % i)
		_max_rotation_error = maxf(_max_rotation_error, absf(angle_difference(x.rotation, y.rotation)))
	if wa.contacts.count != wb.contacts.count \
			or wa.contacts.points.slice(0, wa.contacts.count) != wb.contacts.points.slice(0, wb.contacts.count):
		_mismatch("contact points (%d vs %d)" % [wa.contacts.count, wb.contacts.count])
	if wa.contacts.points.size() != wb.contacts.points.size():
		_mismatch("contact buffer capacity")
	if wa.grab.is_active() != wb.grab.is_active():
		_mismatch("grab state")


func _steps(count: int) -> void:
	for i in count:
		if _switch:
			_b.world.use_backend(_rust_solver if (_compared_ticks / 7) % 2 == 0 else _script_solver)
		_a.world.step(DT)
		_b.world.step(DT)
		_compared_ticks += 1
		_compare()


func _drag(index: int, offset: Vector2, ticks: int) -> void:
	var start := _a.world.bodies[index].centroid
	_both(func(lab: JellyLab) -> void: lab.world.grab.begin(lab.world.bodies[index], start))
	for t in ticks:
		var target := start + offset * minf(float(t + 1) / 20.0, 1.0) + Vector2(40.0 * sin(t * 0.4), 0.0)
		_both(func(lab: JellyLab) -> void: lab.world.grab.target = target)
		_steps(1)
	_both(func(lab: JellyLab) -> void: lab.world.grab.release())


func _spawn(count: int, gap: int) -> void:
	for n in count:
		var seed_value := _compared_ticks * 31 + n
		_both(func(lab: JellyLab) -> void:
			seed(seed_value)
			lab.spawn_random())
		_steps(gap)


func _test_lockstep(switching: bool) -> void:
	print("[lockstep: %s]" % ("one lab switching backend every 7 ticks" if switching else "GDScript lab and Rust lab"))
	_a = _new_lab()
	_b = _new_lab()
	await process_frame
	_script_solver = GDScriptPhysicsBackend.new()
	_rust_solver = RustPhysicsBackend.new()
	_a.world.use_backend(GDScriptPhysicsBackend.new())
	_b.world.use_backend(_rust_solver)
	_switch = switching
	_mismatches = 0
	_first_mismatch = ""
	_compared_ticks = 0
	_max_rotation_error = 0.0
	_both(func(lab: JellyLab) -> void: lab.reset_lab())

	_steps(90)
	_spawn(9, 12)
	_steps(180)
	_drag(0, Vector2(0, -300), 90)
	_steps(60)
	_drag(4, Vector2(160, -200), 60)
	_steps(30)
	# Outside writes to bodies.
	_both(func(lab: JellyLab) -> void: lab.world.bodies[2].translate(Vector2(30, -120)))
	_both(func(lab: JellyLab) -> void: lab.world.bodies[3].set_step_velocity(Vector2(5, -6)))
	_both(func(lab: JellyLab) -> void: lab.world.bodies[5].positions[3] += Vector2(25, -10))
	_steps(60)
	# Live panel edits.
	_both(func(lab: JellyLab) -> void:
		lab.params.stiffness = 0.08
		lab.params.mass = 2.5
		lab.refresh_masses()
		lab.world.gravity = 900.0
		lab.world.iterations = 9)
	_steps(60)
	_both(func(lab: JellyLab) -> void:
		lab.params.particle_count = 14
		lab.rebuild_all())
	_steps(90)
	# Remove jellies, one of them while it is grabbed.
	var grabbed_at := _a.world.bodies[6].centroid
	_both(func(lab: JellyLab) -> void: lab.world.grab.begin(lab.world.bodies[6], grabbed_at))
	_steps(10)
	for index: int in [6, 0, 3]:
		_both(func(lab: JellyLab) -> void:
			var jelly := lab.jellies.get_child(index) as JellyController
			jelly.despawn()
			lab.jellies.remove_child(jelly))
		_steps(15)
	# Change the solve order.
	_both(func(lab: JellyLab) -> void: lab.world.bodies.reverse())
	_steps(60)
	_spawn(12, 3)
	_both(func(lab: JellyLab) -> void:
		lab.world.bounds = Rect2(60, -4000, 360, 4760)
		lab.world.substeps = 3
		lab.world.grab.max_step_factor = 0.0)
	_drag(1, Vector2(-200, -250), 60)
	_steps(120)
	_both(func(lab: JellyLab) -> void: lab.reset_lab())
	_steps(60)

	var label := "switching" if switching else "two labs"
	_check(_mismatches == 0, "%s: positions, bounds, contacts and grab identical on %d ticks%s" % [
			label, _compared_ticks, "" if _mismatches == 0 else " (%d mismatches, first %s)" % [_mismatches, _first_mismatch]])
	_check(_max_rotation_error < 1e-12, "%s: rotation agrees within 1e-12 rad (largest %s)" % [label, String.num_scientific(_max_rotation_error)])
	_check(_a.spawn_accepted == _b.spawn_accepted, "%s: same spawn outcomes" % label)
	if not switching:
		_check(_a.world.backend_name() == "gdscript" and _b.world.backend_name() == "rust", "the two labs really ran different backends")
	await _free_lab(_a)
	await _free_lab(_b)
	_completed += 1


func _test_recovery_signals() -> void:
	print("[non-finite recovery on both backends]")
	var seen: Array = []
	for solver: PhysicsBackend in [GDScriptPhysicsBackend.new(), RustPhysicsBackend.new()]:
		var lab := _new_lab()
		await process_frame
		lab.world.use_backend(solver)
		seed(5)
		for i in 5:
			lab.spawn_random()
		for t in 120:
			lab.world.step(DT)
		var recovered: Array = []
		lab.world.body_recovered.connect(func(b: SoftBody2D) -> void: recovered.append(lab.world.bodies.find(b)))
		var victim := lab.world.bodies[2]
		lab.world.grab.begin(victim, victim.centroid)
		victim.positions[4] = Vector2(NAN, victim.positions[4].y)
		lab.world.step(DT)
		var released := not lab.world.grab.is_active()
		for t in 200:
			lab.world.step(DT)
		var finite := true
		var state := []
		for body in lab.world.bodies:
			finite = finite and body.is_state_finite()
			state.append(body.positions.duplicate())
		_check(recovered.has(2) and released and finite, "%s: bad body rebuilt, signal emitted, grab released, state finite (rebuilt %s)" % [solver.backend_name(), recovered])
		seen.append([recovered, state])
		await _free_lab(lab)
	_check(seen[0][0] == seen[1][0], "both backends recover the same bodies in the same order")
	_check(seen[0][1] == seen[1][1], "and agree on the state 200 ticks later")
	_completed += 1


func _test_limits_and_debug_view() -> void:
	print("[maximum jelly count, interaction and debug view on Rust]")
	var lab := _new_lab()
	await process_frame
	seed(11)
	var tries := 0
	while lab.world.bodies.size() < lab.max_jellies and tries < 400:
		lab.spawn_random()
		tries += 1
		for t in 6:
			lab.world.step(DT)
	_check(lab.world.bodies.size() == 16, "the lab fills to its limit of 16 jellies")
	_check(lab.spawn_random() == null and lab.spawn_refused_full > 0, "further spawns are refused")
	lab.toggle_debug()
	var renderer := (lab.jellies.get_child(0) as JellyController).renderer
	var draws: Array[int] = [0]
	renderer.draw.connect(func() -> void: draws[0] += 1)
	var point := lab.world.bodies[0].centroid
	lab.world.grab.begin(lab.world.bodies[0], point)
	for t in 120:
		lab.world.grab.target = point + Vector2(60.0 * sin(t * 0.2), -250.0 * minf(t / 30.0, 1.0))
		lab.world.step(DT)
		if t % 10 == 0:
			await process_frame
	lab.world.grab.release()
	_check(lab.debug_draw.visible and lab.world.contacts.count > 0, "debug view is on and has contacts to draw (%d)" % lab.world.contacts.count)
	for t in 600:
		lab.world.step(DT)
	await process_frame
	var inside := true
	var b := lab.world.bounds
	for body in lab.world.bodies:
		inside = inside and body.is_state_finite() and body.aabb.position.x >= b.position.x - 1.0 \
				and body.aabb.end.x <= b.end.x + 1.0 and body.aabb.end.y <= b.end.y + 1.0
	_check(inside, "16 jellies stay finite and inside the arena")
	_check(draws[0] > 0, "jellies are redrawn while the Rust backend moves them (%d draws of one)" % draws[0])
	lab.toggle_pause()
	_check(not lab.world.paused, "pause toggles")
	var before := lab.world.bodies[1].positions.duplicate()
	for t in 30:
		await physics_frame
	_check(lab.world.last_step_usec > 0 and lab.world.bodies[1].positions != before, "the engine's physics tick drives the Rust backend")
	lab.toggle_pause()
	_check(lab.world.paused, "and pauses it")
	await _free_lab(lab)
	_completed += 1


func _test_scene_churn() -> void:
	print("[repeated scene entry and exit]")
	var probe: RefCounted = ClassDB.instantiate(RustPhysicsBackend.NATIVE_CLASS)
	var base: int = probe.live_instances()
	var objects := 0.0
	for round_index in 60:
		var lab := _new_lab()
		await process_frame
		for i in 5:
			lab.spawn_random()
		lab.world.grab.begin(lab.world.bodies[0], lab.world.bodies[0].centroid)
		for t in 5:
			lab.world.step(DT)
		await _free_lab(lab)
		if round_index == 9:
			await process_frame
			objects = Performance.get_monitor(Performance.OBJECT_COUNT)
	await process_frame
	await process_frame
	_check(probe.live_instances() == base, "60 scene entries: every native world was freed (%d alive)" % (probe.live_instances() - base))
	var after := Performance.get_monitor(Performance.OBJECT_COUNT)
	_check(after <= objects, "object count does not grow between entry 10 and 60 (%d -> %d)" % [objects, after])
	_completed += 1
