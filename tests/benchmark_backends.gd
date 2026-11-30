extends Node
## Times a whole SoftBodyWorld.step() on the GDScript and Rust backends, with the
## scenarios of the standalone benchmark (rust/jelly_physics_bench/src/scenario.rs).
## The final state hash must be the same for every backend and for the standalone
## binary: it shows that all of them did the same work.
##
## Run as a scene (release exports ignore --script; to benchmark an export, make
## this scene the main scene of a copy of the project):
##   Godot_console.exe --headless --path . res://tests/benchmark_backends.tscn -- counts=4,8,16,24,32
##   options: counts=...  scenarios=settled,dragging,pile,chain  backends=gdscript,rust
##            ticks=600  repeat=3  csv=<file>
## "step" is the whole call; "solver" is the time inside the native solver, so the
## difference is the cost of copying state each way.

const DT := 1.0 / 60.0
const SETTLE_TICKS := 480

var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var counts: Array = [4, 8, 16, 24, 32]
	var scenarios: PackedStringArray = ["settled", "dragging", "pile", "chain"]
	var backends: PackedStringArray = ["gdscript", "rust"]
	var ticks := 600
	var repeat := 3
	var csv := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("counts="):
			counts = Array(arg.trim_prefix("counts=").split(",")).map(func(v: String) -> int: return int(v))
		elif arg.begins_with("scenarios="):
			scenarios = arg.trim_prefix("scenarios=").split(",")
		elif arg.begins_with("backends="):
			backends = arg.trim_prefix("backends=").split(",")
		elif arg.begins_with("ticks="):
			ticks = int(arg.trim_prefix("ticks="))
		elif arg.begins_with("repeat="):
			repeat = int(arg.trim_prefix("repeat="))
		elif arg.begins_with("csv="):
			csv = arg.trim_prefix("csv=")
	if "rust" in backends and not RustPhysicsBackend.is_available():
		push_error("benchmark_backends: the native library is not loaded")
		get_tree().quit(2)
		return
	var native_build := "not loaded"
	if RustPhysicsBackend.is_available():
		native_build = "debug library" if OS.is_debug_build() else "release library"
	print("benchmark_backends | Godot %s | %s %s | engine debug build: %s | native: %s" % [
			Engine.get_version_info()["string"], OS.get_name(), Engine.get_architecture_name(), OS.is_debug_build(), native_build])
	print("times are microseconds per 60 Hz tick over %d ticks" % ticks)
	print("%-9s %7s %-8s %3s %9s %9s %9s %9s %9s %9s %9s  state" % [
			"scenario", "jellies", "backend", "run", "mean", "p50", "p95", "p99", "max", "solver", "solverP95"])
	var lines := PackedStringArray(["scenario,jellies,backend,repeat,ticks,mean_us,p50_us,p95_us,p99_us,max_us,solver_mean_us,solver_p95_us,state_hash"])
	for scenario in scenarios:
		for count: int in counts:
			var reference := ""
			for backend in backends:
				for run in range(1, repeat + 1):
					var result := _run_case(scenario, count, backend, ticks)
					var hash_text: String = result["hash"]
					if reference.is_empty():
						reference = hash_text
					var same := hash_text == reference
					if not same:
						_failures += 1
					var total: Dictionary = result["step"]
					var solver: Dictionary = result["solver"]
					print("%-9s %7d %-8s %3d %9.1f %9.1f %9.1f %9.1f %9.1f %9.1f %9.1f  %s%s" % [scenario, count, backend, run,
							total.mean, total.p50, total.p95, total.p99, total.max, solver.mean, solver.p95,
							hash_text, "" if same else "  DIFFERS"])
					lines.append("%s,%d,%s,%d,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%s" % [scenario, count, backend, run, ticks,
							total.mean, total.p50, total.p95, total.p99, total.max, solver.mean, solver.p95, hash_text])
	if not csv.is_empty():
		var file := FileAccess.open(csv, FileAccess.WRITE)
		if file == null:
			push_error("cannot write " + csv)
			_failures += 1
		else:
			file.store_string("\n".join(lines) + "\n")
			print("wrote ", csv)
	print("all state hashes agree" if _failures == 0 else "%d case(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _grid_position(i: int) -> Vector2:
	var row := i / 3
	var col := i % 3
	var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
	return Vector2(x, 700.0 - row * 125.0)


func _drop_position(i: int) -> Vector2:
	var row := i / 3
	var col := i % 3
	return Vector2(90.0 + col * 140.0 + (row % 2) * 40.0, 500.0 - row * 180.0)


func _run_case(scenario: String, count: int, backend: String, ticks: int) -> Dictionary:
	var world := SoftBodyWorld.new()
	var solver: PhysicsBackend = RustPhysicsBackend.new() if backend == "rust" else GDScriptPhysicsBackend.new()
	world.use_backend(solver)
	var params := SoftBodyParams.new()
	for i in count:
		world.add_body(SoftBody2D.new(params, _drop_position(i) if scenario == "pile" else _grid_position(i)))
	if scenario != "pile":
		for tick in SETTLE_TICKS:
			world.step(DT)
	var start := Vector2.ZERO
	var pointer := Vector2.ZERO
	if scenario == "dragging":
		start = world.bodies[0].centroid
		pointer = start
		world.grab.begin(world.bodies[0], start)
	elif scenario == "chain":
		var top := INF
		for body in world.bodies:
			top = minf(top, body.centroid.y)
		var last := world.bodies[world.bodies.size() - 1]
		last.build(Vector2(240.0, top - 300.0))
		last.set_step_velocity(Vector2(0.0, 7.0))

	var step_times := PackedFloat64Array()
	var solver_times := PackedFloat64Array()
	step_times.resize(ticks)
	solver_times.resize(ticks)
	for tick in ticks:
		if scenario == "dragging":
			var goal := start + (Vector2(0, -400) if (tick / 15) % 2 == 0 else Vector2(60, 0))
			pointer = pointer.move_toward(Vector2(clampf(goal.x, 20.0, 460.0), maxf(goal.y, 40.0)), 40.0)
			world.grab.target = pointer
		var began := Time.get_ticks_usec()
		world.step(DT)
		step_times[tick] = Time.get_ticks_usec() - began
		if backend == "rust":
			solver_times[tick] = (solver as RustPhysicsBackend).solver_usec()
	for body in world.bodies:
		if not body.is_state_finite():
			_failures += 1
	var result := {"step": _stats(step_times), "solver": _stats(solver_times), "hash": _state_hash(world)}
	world.grab.release()
	world.free()
	return result


func _stats(values: PackedFloat64Array) -> Dictionary:
	var sorted := values.duplicate()
	sorted.sort()
	var n := sorted.size()
	var sum := 0.0
	for v in sorted:
		sum += v
	return {"mean": sum / n, "p50": sorted[mini(int(n * 0.50), n - 1)], "p95": sorted[mini(int(n * 0.95), n - 1)],
			"p99": sorted[mini(int(n * 0.99), n - 1)], "max": sorted[n - 1]}


## FNV-1a over the bytes of all positions and previous positions, in body order.
func _state_hash(world: SoftBodyWorld) -> String:
	var value := -3750763034362895579 # 0xcbf29ce484222325
	for body in world.bodies:
		for bytes: PackedByteArray in [_interleaved(body.positions), _interleaved(body.prev_positions)]:
			for byte in bytes:
				value = (value ^ byte) * 1099511628211
	return "%08x%08x" % [(value >> 32) & 0xffffffff, value & 0xffffffff]


func _interleaved(points: PackedVector2Array) -> PackedByteArray:
	return points.to_byte_array()
