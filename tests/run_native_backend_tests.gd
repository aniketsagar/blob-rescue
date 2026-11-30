extends SceneTree
## Tests of the native physics extension (class JellyPhysicsWorld): loading, batched
## state transfer, argument checking and resource lifecycle.
##
## Build the library first (rust/build.ps1), then run:
##   Godot_console.exe --headless --path . --script res://tests/run_native_backend_tests.gd
## Exit code 0 = all passed. The "ERROR:" lines printed between the markers in the
## argument-checking group are expected.

const DT := 1.0 / 60.0
const CLASS := &"JellyPhysicsWorld"

var _failures := 0
var _checks := 0
## Test sections that ran to their end.
var _completed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("[extension loads]")
	_check(ClassDB.class_exists(CLASS), "class JellyPhysicsWorld is registered")
	if not ClassDB.class_exists(CLASS):
		print("The native library is not built or not loaded: run rust/build.ps1, then --import.")
		quit(1)
		return
	_check(ClassDB.can_instantiate(CLASS), "class can be instantiated")
	_test_bodies_and_state()
	_test_simulation_against_reference()
	_test_grab()
	_test_argument_checks()
	_test_lifecycle()
	_check(_completed == 5, "every test section ran to its end (%d of 5)" % _completed)
	print("")
	if _failures == 0:
		print("ALL NATIVE BACKEND TESTS PASSED (%d checks)" % _checks)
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


func _new_world() -> RefCounted:
	return ClassDB.instantiate(CLASS)


func _params(p: SoftBodyParams) -> PackedFloat64Array:
	return PackedFloat64Array([p.particle_count, p.radius, p.mass, p.stiffness, p.edge_stiffness,
			p.bending_stiffness, p.area_stiffness, p.pressure, p.damping, p.elasticity, p.friction])


func _test_bodies_and_state() -> void:
	print("[bodies and state transfer]")
	var native := _new_world()
	var params := SoftBodyParams.new()
	_check(native.body_count() == 0, "a new world is empty")
	var a: int = native.add_body(_params(params), Vector2(120, 300))
	var b: int = native.add_body(_params(params), Vector2(300, 300))
	_check(a > 0 and b > a and native.body_count() == 2, "add_body returns increasing handles")
	var reference := SoftBody2D.new(params, Vector2(120, 300))
	_check(native.positions(a) == reference.positions and native.prev_positions(a) == reference.prev_positions,
			"a native body is built bit-identically to SoftBody2D")
	_check(native.inv_masses(a) == reference.inv_masses and native.particle_radius(a) == reference.particle_radius,
			"masses and particle radius match")
	var derived: PackedFloat64Array = native.derived(a)
	_check(derived.size() == 7 and Vector2(derived[0], derived[1]) == reference.centroid
			and absf(derived[2] - reference.rotation) < 1e-12
			and Rect2(derived[3], derived[4], derived[5], derived[6]) == reference.aabb, "derived state matches")

	var moved := reference.positions.duplicate()
	for i in moved.size():
		moved[i] += Vector2(0.125 * i, -3.5)
	_check(native.set_state(a, moved, reference.positions, reference.inv_masses), "set_state accepts matching arrays")
	_check(native.positions(a) == moved and native.prev_positions(a) == reference.positions, "state round-trips exactly")
	var copy: PackedVector2Array = native.positions(a)
	copy[0] = Vector2.ZERO
	_check(native.positions(a) == moved, "returned arrays are copies")

	params.particle_count = 12
	var small := SoftBody2D.new(params, Vector2(200, 200))
	_check(native.set_structure(a, small.particle_radius, small.rest_area, small.winding_sign, small.rest_offsets,
			small.edge_constraints.rest_lengths, small.bend_constraints.rest_lengths), "set_structure changes the particle count")
	_check(native.set_state(a, small.positions, small.prev_positions, small.inv_masses)
			and native.positions(a).size() == 12, "state of the new size is accepted")
	_check(native.rebuild_body(a, Vector2(100, 100), 0.5) and native.positions(a).size() == 20,
			"rebuild_body rebuilds from the stored params (20 particles)")
	_check(native.set_params(a, _params(params)) and native.rebuild_body(a, Vector2(100, 100), 0.0)
			and native.positions(a).size() == 12, "set_params then rebuild_body applies structural params")
	_check(native.set_order(PackedInt64Array([b, a])), "set_order accepts a permutation")
	_check(native.remove_body(a) and native.body_count() == 1 and not native.has_body(a) and native.has_body(b),
			"remove_body removes only that body")
	var c: int = native.add_body(_params(params), Vector2(100, 100))
	_check(c > b, "handles are not reused")
	native.clear()
	_check(native.body_count() == 0, "clear removes every body")
	_completed += 1


## The raw native API against the GDScript solver (the full parity check is
## tests/parity/).
func _test_simulation_against_reference() -> void:
	print("[simulation through the extension]")
	var world := SoftBodyWorld.new()
	world.use_backend(GDScriptPhysicsBackend.new())
	var native := _new_world()
	native.set_config(world.bounds, world.gravity, world.iterations, world.substeps, world.recovery_cap_factor,
			world.contact_passes, world.recovery_passes, world.shell_target_factor, world.shell_gate_factor)
	var params := SoftBodyParams.new()
	var handles: Array[int] = []
	for i in 8:
		var at := Vector2(90.0 + (i % 3) * 150.0, 700.0 - (i / 3) * 125.0)
		world.add_body(SoftBody2D.new(params, at))
		handles.append(native.add_body(_params(params), at))
	var same := true
	var same_contacts := true
	for tick in 240:
		world.step(DT)
		var rebuilt: PackedInt64Array = native.step(DT)
		same = same and rebuilt.is_empty()
		for i in handles.size():
			same = same and native.positions(handles[i]) == world.bodies[i].positions \
					and native.prev_positions(handles[i]) == world.bodies[i].prev_positions
		same_contacts = same_contacts and native.contacts() == world.contacts.points.slice(0, world.contacts.count)
	_check(same, "8 jellies, 240 ticks: positions identical to the GDScript solver")
	_check(same_contacts, "contact points identical on every tick")
	_check(native.last_step_usec() > 0, "step time is reported (%d us)" % native.last_step_usec())
	var stats: PackedInt64Array = native.stats()
	_check(stats.size() == 3 and stats[0] > 0, "contact statistics are reported")
	native.set_bounds(Rect2(100, -4000, 200, 4600))
	for tick in 120:
		native.step(DT)
	var inside := true
	for h in handles:
		for p: Vector2 in native.positions(h):
			inside = inside and p.x >= 100.0 and p.x <= 300.0 and p.y <= 600.0
	_check(inside, "new bounds are applied")
	var broken: PackedVector2Array = native.positions(handles[0])
	broken[2] = Vector2(NAN, broken[2].y)
	native.set_state(handles[0], broken, native.prev_positions(handles[0]), native.inv_masses(handles[0]))
	var rebuilt_now: PackedInt64Array = native.step(DT)
	_check(rebuilt_now.has(handles[0]), "a non-finite body is reported as rebuilt")
	var finite := true
	for h in handles:
		for p: Vector2 in native.positions(h):
			finite = finite and p.is_finite()
	_check(finite, "state is finite afterwards")
	world.free()
	_completed += 1

func _test_grab() -> void:
	print("[grab]")
	var native := _new_world()
	var params := SoftBodyParams.new()
	var h: int = native.add_body(_params(params), Vector2(240, 600))
	for tick in 60:
		native.step(DT)
	var d: PackedFloat64Array = native.derived(h)
	var start := Vector2(d[0], d[1])
	_check(native.grab_begin(h, start) and native.grab_active(), "grab_begin starts a grab")
	for tick in 90:
		native.grab_set_target(start + Vector2(0, -200))
		native.step(DT)
	d = native.derived(h)
	_check(d[1] < start.y - 150.0, "the body follows the target (rose %.0f px)" % (start.y - d[1]))
	native.grab_release()
	_check(not native.grab_active(), "grab_release ends the grab")
	native.grab_configure(0.5, 0.0)
	_check(native.grab_set_patch(h, PackedInt32Array([0, 1]), PackedVector2Array([Vector2.ZERO, Vector2.ONE]),
			PackedFloat32Array([1.0, 0.5])) and native.grab_active(), "a patch can be supplied")
	native.remove_body(h)
	_check(not native.grab_active(), "removing the grabbed body releases the grab")
	_completed += 1

func _test_argument_checks() -> void:
	print("[argument checking]  --- expected errors start ---")
	var native := _new_world()
	var params := SoftBodyParams.new()
	var h: int = native.add_body(_params(params), Vector2(240, 300))
	var good: PackedVector2Array = native.positions(h)
	var masses: PackedFloat32Array = native.inv_masses(h)
	var results: Array = [
		["add_body with short params", native.add_body(PackedFloat64Array([1.0]), Vector2.ZERO) == -1],
		["remove unknown handle", native.remove_body(999) == false],
		["remove negative handle", native.remove_body(-5) == false],
		["huge handle", native.remove_body(1 << 40) == false],
		["positions of unknown handle", native.positions(999).is_empty()],
		["derived of unknown handle", native.derived(999).is_empty()],
		["set_state with wrong size", native.set_state(h, good.slice(1), good, masses) == false],
		["set_state on unknown handle", native.set_state(999, good, good, masses) == false],
		["set_params with wrong length", native.set_params(h, PackedFloat64Array()) == false],
		["rebuild unknown handle", native.rebuild_body(999, Vector2.ZERO, 0.0) == false],
		["set_structure with 2 particles", native.set_structure(h, 1.0, 1.0, 1.0, good.slice(0, 2), masses.slice(0, 2), masses.slice(0, 2)) == false],
		["set_structure with mismatched lengths", native.set_structure(h, 1.0, 1.0, 1.0, good, masses.slice(1), masses) == false],
		["set_order that is not a permutation", native.set_order(PackedInt64Array([h, h])) == false],
		["grab_begin on unknown handle", native.grab_begin(999, Vector2.ZERO) == false],
		["grab patch with mismatched lengths", native.grab_set_patch(h, PackedInt32Array([0]), good.slice(0, 2), masses.slice(0, 2)) == false],
		["grab patch with a negative index", native.grab_set_patch(h, PackedInt32Array([-1]), good.slice(0, 1), masses.slice(0, 1)) == false],
	]
	print("  --- expected errors end ---")
	for r: Array in results:
		_check(r[1], "rejected: " + str(r[0]))
	_check(native.body_count() == 1 and native.positions(h) == good, "rejected calls changed nothing")
	_check(native.grab_set_patch(h, PackedInt32Array([500]), good.slice(0, 1), masses.slice(0, 1)),
			"an out-of-range grab index is accepted and ignored, like the reference")
	native.step(DT)
	_check(native.positions(h).size() == 20, "stepping with it does not crash")
	_completed += 1

func _working_set_mb() -> float:
	if OS.get_name() != "Windows":
		return -1.0
	var out: Array = []
	OS.execute("powershell", ["-NoProfile", "-Command", "(Get-Process -Id %d).WorkingSet64" % OS.get_process_id()], out)
	return float(str(out[0]).strip_edges()) / 1048576.0 if not out.is_empty() else -1.0


func _churn(cycles: int) -> void:
	var params := _params(SoftBodyParams.new())
	for cycle in cycles:
		var native := _new_world()
		var handles: Array[int] = []
		for i in 8:
			handles.append(native.add_body(params, Vector2(60.0 + 50.0 * i, 400.0)))
		native.grab_begin(handles[0], Vector2(60, 400))
		native.step(DT)
		for h in handles:
			native.positions(h)
		native.remove_body(handles[3])
		if cycle % 2 == 0:
			native.clear()


func _test_lifecycle() -> void:
	print("[lifecycle]")
	var class_proxy := _new_world()
	var base: int = class_proxy.live_instances()
	var held: Array = []
	for i in 50:
		held.append(_new_world())
	_check(class_proxy.live_instances() == base + 50, "live instance count follows creation")
	held.clear()
	_check(class_proxy.live_instances() == base, "dropping the last reference frees the world")
	_churn(300)
	var objects_before := Performance.get_monitor(Performance.OBJECT_COUNT)
	var memory_before := _working_set_mb()
	_churn(4000)
	var memory_after := _working_set_mb()
	var objects_after := Performance.get_monitor(Performance.OBJECT_COUNT)
	_check(class_proxy.live_instances() == base, "4000 create/step/destroy cycles leave no worlds behind")
	_check(objects_after <= objects_before, "Godot object count does not grow (%d -> %d)" % [objects_before, objects_after])
	if memory_before > 0.0:
		_check(memory_after - memory_before < 8.0, "process memory is stable (%.1f -> %.1f MB)" % [memory_before, memory_after])
	var native := _new_world()
	var params := _params(SoftBodyParams.new())
	var h: int = native.add_body(params, Vector2(240, 400))
	var first_memory := 0.0
	for i in 40000:
		native.remove_body(h)
		h = native.add_body(params, Vector2(240, 400))
		if i % 8 == 0:
			native.step(DT)
		if i == 2000:
			first_memory = _working_set_mb()
	var last_memory := _working_set_mb()
	_check(native.body_count() == 1, "40000 add/remove cycles in one world")
	if first_memory > 0.0:
		_check(last_memory - first_memory < 8.0, "and process memory is stable (%.1f -> %.1f MB)" % [first_memory, last_memory])
	_completed += 1
