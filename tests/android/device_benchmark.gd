extends Node
## Device benchmark for the two physics backends, meant for a phone (it also runs on
## the desktop). Each round measures:
##   1. physics alone: the scenarios of tests/benchmark_backends.gd, with a state
##      hash that must agree between backends (and with the desktop);
##   2. the Jelly Lab on screen: FPS, physics tick, script time and render-server
##      time, settled and dragging.
## Rounds repeat, alternating the backend order, until `minutes` have passed, so that
## a CPU frequency cap shows up. Every result line starts with "JB|" and ends with the
## CPU frequency limit if the app may read it (the host script records it anyway).
##
## On a device this scene is the main scene of a benchmark export
## (tests/android/export_benchmark_apk.ps1). Desktop check:
##   Godot_console.exe --path . res://tests/android/device_benchmark.tscn -- minutes=0 counts=8 ticks=60 frames=60

const Bench := preload("res://tests/benchmark_backends.gd")
const LAB := preload("res://scenes/main/jelly_lab.tscn")
const DT := 1.0 / 60.0
const SETTLE_TICKS := 480
## Frames measured per rendered case: at most this long, at least this many.
const CASE_SECONDS := 20.0
const MIN_FRAMES := 40
const CPU_LIMIT_FILE := "/sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq"

var minutes := 12.0
var counts: Array = [16, 24, 32]
var physics_ticks := 300
var frames_per_case := 600

var _status: Label
var _failures := 0
var _round := 0
# --- the rendered case being measured ---
var _lab: JellyLab
var _dragging := false
var _drag_start := Vector2.ZERO
var _pointer := Vector2.ZERO
var _drag_tick := 0
var _measuring := false
var _tick_times := PackedFloat64Array()


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("minutes="):
			minutes = float(arg.trim_prefix("minutes="))
		elif arg.begins_with("counts="):
			counts = Array(arg.trim_prefix("counts=").split(",")).map(func(v: String) -> int: return int(v))
		elif arg.begins_with("ticks="):
			physics_ticks = int(arg.trim_prefix("ticks="))
		elif arg.begins_with("frames="):
			frames_per_case = int(arg.trim_prefix("frames="))
	var layer := CanvasLayer.new()
	layer.layer = 10
	_status = Label.new()
	_status.position = Vector2(12, 380)
	_status.add_theme_font_size_override("font_size", 16)
	layer.add_child(_status)
	add_child(layer)
	_run.call_deferred()


## Runs before the world's physics callback (the lab is a child of this node).
func _physics_process(_delta: float) -> void:
	if not _measuring:
		return
	_tick_times.append(_lab.world.last_step_usec)
	if _dragging:
		var goal := _drag_start + (Vector2(0, -400) if (_drag_tick / 15) % 2 == 0 else Vector2(60, 0))
		_pointer = _pointer.move_toward(Vector2(clampf(goal.x, 20.0, 460.0), maxf(goal.y, 40.0)), 40.0)
		_lab.world.grab.target = _pointer
		_drag_tick += 1


func _log(kind: String, fields: Array) -> void:
	var parts := PackedStringArray(["JB", kind])
	for field: Array in fields:
		parts.append("%s=%s" % [field[0], field[1]])
	parts.append("cpu_limit=%s" % _cpu_limit())
	print("|".join(parts))


## kHz limit of the fast cores, or "unreadable".
func _cpu_limit() -> String:
	var file := FileAccess.open(CPU_LIMIT_FILE, FileAccess.READ)
	if file == null:
		return "unreadable"
	return file.get_line().strip_edges()


func _run() -> void:
	DisplayServer.screen_set_keep_on(true)
	if not RustPhysicsBackend.is_available():
		_log("error", [["message", "native library not loaded"]])
		_status.text = "Native library not loaded"
		get_tree().quit(2)
		return
	_log("device", [["model", OS.get_model_name()], ["os", OS.get_name() + " " + OS.get_version()],
			["processor", OS.get_processor_name()], ["cores", OS.get_processor_count()],
			["gpu", RenderingServer.get_video_adapter_name()], ["engine_debug", OS.is_debug_build()],
			["refresh_hz", DisplayServer.screen_get_refresh_rate()], ["minutes", minutes],
			["counts", ",".join(counts.map(func(v: int) -> String: return str(v)))]])
	var started := Time.get_ticks_msec()
	while _round == 0 or (Time.get_ticks_msec() - started) < minutes * 60000.0:
		_round += 1
		var backends := ["rust", "gdscript"] if _round % 2 == 1 else ["gdscript", "rust"]
		_log("round", [["round", _round], ["elapsed_s", (Time.get_ticks_msec() - started) / 1000]])
		await _physics_round(backends)
		if DisplayServer.get_name() == "headless":
			# Nothing is drawn, so the render signals the screen cases wait for never fire.
			_log("screen", [["skipped", "headless"]])
		else:
			await _render_round(backends)
	_log("done", [["rounds", _round], ["elapsed_s", (Time.get_ticks_msec() - started) / 1000], ["failures", _failures]])
	_status.text = "Benchmark finished. %d rounds, %d failures." % [_round, _failures]
	if not OS.has_feature("mobile"):
		get_tree().quit(1 if _failures > 0 else 0)


func _physics_round(backends: Array) -> void:
	var bench := Bench.new() # not added to the tree: only its case runner is used
	for count: int in counts:
		for scenario: String in ["settled", "dragging", "pile", "chain"]:
			var reference := ""
			for backend: String in backends:
				_status.text = "round %d: physics %s, %d, %s" % [_round, scenario, count, backend]
				await get_tree().process_frame
				await get_tree().process_frame
				var result: Dictionary = bench._run_case(scenario, count, backend, physics_ticks)
				var hash_text: String = result["hash"]
				if reference.is_empty():
					reference = hash_text
				var same := hash_text == reference
				if not same:
					_failures += 1
				var total: Dictionary = result["step"]
				var solver: Dictionary = result["solver"]
				_log("physics", [["round", _round], ["count", count], ["scenario", scenario], ["backend", backend],
						["ticks", physics_ticks], ["mean_us", "%.1f" % total.mean], ["p95_us", "%.1f" % total.p95],
						["p99_us", "%.1f" % total.p99], ["max_us", "%.1f" % total.max],
						["solver_mean_us", "%.1f" % solver.mean], ["solver_p95_us", "%.1f" % solver.p95],
						["hash", hash_text], ["agrees", same]])
	_failures += bench._failures
	bench.free()


func _render_round(backends: Array) -> void:
	for count: int in counts:
		for scenario: String in ["settled", "dragging"]:
			for backend: String in backends:
				_status.text = "round %d: screen %s, %d, %s" % [_round, scenario, count, backend]
				await _render_case(count, scenario, backend)


func _render_case(count: int, scenario: String, backend: String) -> void:
	seed(count)
	_lab = LAB.instantiate()
	add_child(_lab)
	_lab.world.paused = true
	_lab.world.use_backend(RustPhysicsBackend.new() if backend == "rust" else GDScriptPhysicsBackend.new())
	_lab.max_jellies = count # above the game's limit of 16 for scaling cases
	(_lab.jellies.get_child(0) as JellyController).body.build(_grid_position(0))
	for i in range(1, count):
		_lab.spawn_jelly(_grid_position(i))
	for tick in SETTLE_TICKS:
		_lab.world.step(DT)
	_dragging = scenario == "dragging"
	_drag_tick = 0
	if _dragging:
		_drag_start = _lab.world.bodies[0].centroid
		_pointer = _drag_start
		_lab.world.grab.begin(_lab.world.bodies[0], _drag_start)
	_lab.world.paused = false
	for warmup in 20:
		await get_tree().process_frame

	var frame_times := PackedFloat64Array()
	var script_times := PackedFloat64Array()
	var render_times := PackedFloat64Array()
	var limit_before := _cpu_limit()
	await get_tree().process_frame
	_tick_times = PackedFloat64Array()
	_measuring = true
	var began := Time.get_ticks_usec()
	var frame_start := began
	var physics_before := Engine.get_physics_frames()
	while frame_times.size() < frames_per_case:
		# Now at the start of a frame's process step.
		await RenderingServer.frame_pre_draw
		var pre := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		var post := Time.get_ticks_usec()
		script_times.append(pre - frame_start)
		render_times.append(post - pre)
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frame_times.append(now - frame_start)
		frame_start = now
		if frame_times.size() >= MIN_FRAMES and now - began > CASE_SECONDS * 1e6:
			break
	_measuring = false
	var elapsed := (frame_start - began) / 1e6
	var ticks := Engine.get_physics_frames() - physics_before
	var frames := frame_times.size()
	_log("screen", [["round", _round], ["count", _lab.world.bodies.size()], ["scenario", scenario], ["backend", backend],
			["frames", frames], ["fps", "%.1f" % (frames / elapsed)], ["frame_ms", _summary(frame_times)],
			["tick_ms", _summary(_tick_times)], ["script_ms", _summary(script_times)],
			["render_server_ms", _summary(render_times)], ["ticks_per_frame", "%.2f" % (float(ticks) / frames)],
			["static_mem_mb", "%.1f" % (Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0)],
			["cpu_limit_before", limit_before]])
	_lab.world.grab.release()
	_lab.queue_free()
	await get_tree().process_frame


## "mean/p95/max" in milliseconds.
func _summary(values: PackedFloat64Array) -> String:
	if values.is_empty():
		return "none"
	var sorted := values.duplicate()
	sorted.sort()
	var sum := 0.0
	for v in sorted:
		sum += v
	var n := sorted.size()
	return "%.2f/%.2f/%.2f" % [sum / n / 1000.0, sorted[mini(int(n * 0.95), n - 1)] / 1000.0, sorted[n - 1] / 1000.0]


func _grid_position(i: int) -> Vector2:
	var row := i / 3
	var col := i % 3
	var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
	return Vector2(x, 700.0 - row * 125.0)
