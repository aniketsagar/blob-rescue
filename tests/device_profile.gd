extends Node
## On-device profiling run (Android or desktop). Diagnosis only: changes no game
## code and no physics parameters. Runs a scripted schedule against the real Jelly Lab
## scene and writes the results to the log (adb logcat, tag "godot"), to
## user://device_profile.txt and on screen.
##
## Per jelly count (4, 8, 10, 12, 16):
##   A. physics running, overlay off   - the game as played (natural frame pacing)
##   B. physics running, overlay ON
##   C. physics paused: jellies shown / overlay ON / jellies hidden (render cost only)
##   D. physics only, settled: per-phase tick breakdown (tests/phase_profiler.gd)
##   E. physics only, dragging the bottom jelly: per-phase breakdown
## Frames are split into: physics ticks per frame, script time (_process + _draw),
## render-server submit time, and the whole frame.
##
## Launch: open tests/device_profile.tscn (desktop: Godot --path . res://tests/device_profile.tscn).

const DT := 1.0 / 60.0
const COUNTS := [4, 8, 10, 12, 16]
const FRAMES := 300
const SETTLE_TICKS := 480

var _lab: JellyLab
var _file: FileAccess
var _label: Label
var _lines: Array[String] = []

var _t_proc := 0
var _t_pre := 0
var _script_ms := PackedFloat64Array()
var _rs_ms := PackedFloat64Array()


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(4, 4)
	_label.add_theme_font_size_override("font_size", 9)
	_label.add_theme_color_override("font_color", Color(1, 1, 0.6))
	layer.add_child(_label)
	_file = FileAccess.open("user://device_profile.txt", FileAccess.WRITE)
	_run.call_deferred()


func _log(text: String) -> void:
	print(text)
	if _file != null:
		_file.store_line(text)
		_file.flush()
	_lines.append(text)
	if _lines.size() > 60:
		_lines.pop_front()
	_label.text = "\n".join(_lines)


func _run() -> void:
	var vsync_before := DisplayServer.window_get_vsync_mode()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var vsync_after := DisplayServer.window_get_vsync_mode()
	Engine.max_fps = 0
	_log("DEVICE PROFILE (diagnosis only)  model=%s  os=%s" % [OS.get_model_name(), OS.get_name()])
	_log("godot %s | renderer %s | adapter %s" % [Engine.get_version_info().string, RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	_log("screen %s refresh %.1f Hz | window %s | physics %d Hz, max steps/frame %d" % [
		DisplayServer.screen_get_size(), DisplayServer.screen_get_refresh_rate(), DisplayServer.window_get_size(),
		Engine.physics_ticks_per_second, Engine.max_physics_steps_per_frame])
	_log("vsync mode before %d, requested DISABLED, after %d (0=disabled; if still not 0 the frame rate is display-capped)" % [vsync_before, vsync_after])
	_log("timer overhead %.3f us/call | frames per case %d" % [PhaseProfiler.calibrate(), FRAMES])

	_lab = (load("res://scenes/main/jelly_lab.tscn") as PackedScene).instantiate()
	add_child(_lab)
	get_tree().process_frame.connect(_on_process_frame)
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(_on_post_draw)
	await get_tree().process_frame

	var counts: Array = COUNTS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("counts="):
			counts = Array(arg.trim_prefix("counts=").split(",")).map(func(v: String) -> int: return int(v))
	for count in counts:
		await _build_pile(count)
		_log("window mode %d, focused %s" % [DisplayServer.window_get_mode(), DisplayServer.window_is_focused()])
		_log("")
		_log("=== %d jellies ===" % count)
		_lab.world.paused = false
		_lab.debug_draw.visible = false
		await _measure_frames("A running, overlay off", true)
		_lab.debug_draw.visible = true
		await _measure_frames("B running, overlay ON", true)
		_lab.world.paused = true
		await _measure_frames("C1 paused, shown, overlay ON", false)
		_lab.debug_draw.visible = false
		await _measure_frames("C2 paused, shown, overlay off", false)
		_lab.jellies.visible = false
		await _measure_frames("C3 paused, jellies HIDDEN", false)
		_lab.jellies.visible = true
		await _measure_phases("D physics-only, settled", false)
		await _measure_phases("E physics-only, dragging bottom jelly", true)
	_log("")
	_log("DONE. Results also in user://device_profile.txt")
	if _file != null:
		_file.close()
	if OS.get_name() != "Android":
		get_tree().quit()


func _on_process_frame() -> void:
	_t_proc = Time.get_ticks_usec()


func _on_pre_draw() -> void:
	_t_pre = Time.get_ticks_usec()
	_script_ms.append(float(_t_pre - _t_proc) / 1000.0)


func _on_post_draw() -> void:
	_rs_ms.append(float(Time.get_ticks_usec() - _t_pre) / 1000.0)


func _build_pile(count: int) -> void:
	_lab.world.paused = false
	_lab.debug_draw.visible = false
	_lab.reset_lab()
	for child in _lab.jellies.get_children():
		(child as JellyController).despawn()
		_lab.jellies.remove_child(child)
	for i in count:
		var row := i / 3
		var col := i % 3
		var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
		_lab.spawn_jelly(Vector2(x, 700.0 - row * 125.0))
	var target := Engine.get_physics_frames() + SETTLE_TICKS
	while Engine.get_physics_frames() < target:
		await get_tree().process_frame


func _measure_frames(label: String, physics_running: bool) -> void:
	for _w in 10:
		await get_tree().process_frame
	_script_ms.clear()
	_rs_ms.clear()
	var frame_ms := PackedFloat64Array()
	var tick_us := PackedFloat64Array()
	var ticks_total := 0
	var ticks_max := 0
	var last_phys := Engine.get_physics_frames()
	var last_t := Time.get_ticks_usec()
	for f in FRAMES:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frame_ms.append(float(now - last_t) / 1000.0)
		last_t = now
		var phys := Engine.get_physics_frames()
		var d := phys - last_phys
		last_phys = phys
		ticks_total += d
		ticks_max = maxi(ticks_max, d)
		if d > 0 and physics_running:
			tick_us.append(_lab.world.last_step_usec)
	if _script_ms.size() < FRAMES / 2:
		_log("%-34s INVALID: only %d of %d frames were drawn (window not rendering: minimised, occluded or in the background). Ignore render numbers for this case." % [
			label, _script_ms.size(), FRAMES])
		return
	var fs := PhaseProfiler.stats(frame_ms)
	var ss := PhaseProfiler.stats(_script_ms)
	var rs := PhaseProfiler.stats(_rs_ms)
	_log("%-34s fps %5.1f | frame ms mean %6.2f p95 %6.2f max %6.2f | script mean %6.2f p95 %6.2f max %6.2f | RS mean %5.2f p95 %5.2f | ticks/frame mean %.2f max %d" % [
		label, 1000.0 / fs.mean, fs.mean, fs.p95, fs.max, ss.mean, ss.p95, ss.max, rs.mean, rs.p95,
		float(ticks_total) / FRAMES, ticks_max])
	if physics_running:
		var ts := PhaseProfiler.stats(tick_us)
		_log("    physics tick ms: mean %.2f p95 %.2f max %.2f | static mem %.1f MB | objects %d" % [
			ts.mean / 1000.0, ts.p95 / 1000.0, ts.max / 1000.0,
			Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT)])


## Physics only: the world is paused and stepped by the PhaseProfiler, 10 ticks per
## rendered frame so the app stays responsive on a slow device.
func _measure_phases(label: String, dragging: bool) -> void:
	_lab.world.paused = true
	var world := _lab.world
	var profiler := PhaseProfiler.new()
	var phase_values: Array[PackedFloat64Array] = []
	for k in PhaseProfiler.Phase.COUNT:
		phase_values.append(PackedFloat64Array())
	var totals := PackedFloat64Array()
	var start := world.bodies[0].centroid
	var pointer := start
	if dragging:
		world.grab.begin(world.bodies[0], start)
	for tick in FRAMES:
		if dragging:
			var goal := start + (Vector2(0, -400) if (tick / 15) % 2 == 0 else Vector2(60, 0))
			pointer = pointer.move_toward(Vector2(clampf(goal.x, 20.0, 460.0), maxf(goal.y, 40.0)), 40.0)
			world.grab.target = pointer
		profiler.step(world, DT)
		totals.append(profiler.total_us)
		for k in PhaseProfiler.Phase.COUNT:
			phase_values[k].append(profiler.tick_us[k])
		if tick % 10 == 9:
			await get_tree().process_frame
	world.grab.release()
	var tot := PhaseProfiler.stats(totals)
	_log("%s: tick mean %.0f us  p95 %.0f  max %.0f  (%.0f%% of a 16.7 ms tick budget at the mean)" % [
		label, tot.mean, tot.p95, tot.max, 100.0 * tot.mean / 16667.0])
	var rows: Array = []
	for k in PhaseProfiler.Phase.COUNT:
		var st := PhaseProfiler.stats(phase_values[k])
		rows.append([PhaseProfiler.NAMES[k], st.mean, st.p95, st.max])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	var parts: Array[String] = []
	for r in rows:
		parts.append("%s %.0f (%.0f%%, max %.0f)" % [r[0], r[1], 100.0 * r[1] / tot.mean, r[3]])
	_log("    " + " | ".join(parts))
