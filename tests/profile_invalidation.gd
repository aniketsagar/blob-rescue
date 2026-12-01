extends Node
## Before/after profile of JellyRenderer redraw cost (desktop WINDOWED, or Android).
## Diagnosis only: changes no game code and no physics parameters.
##
## Run (not headless):
##   Godot_console.exe --path . res://tests/profile_invalidation.tscn -- counts=4,8,10,12,16 frames=300 reps=3 fps=0
## fps=0 is uncapped; fps=60 stands in for a 60 Hz display. Results also go to
## user://invalidation_profile.txt.
##
## Same frame split as SESSION-004: script = process_frame -> frame_pre_draw
## (_process + _draw), RS = frame_pre_draw -> frame_post_draw. For every jelly count
## one pile is settled once; every case then starts from that same saved particle
## state. Cases: physics running (settled), physics running while the bottom jelly is
## dragged, and physics paused. If the renderer has `invalidation_enabled`, each case
## runs with it off and on (order alternates between repetitions); otherwise the
## renderer is the original one and is labelled "original", so this scene also runs
## unchanged against the code before the change. Draws are counted with the CanvasItem
## `draw` signal, which fires only when _draw() really executes.

const SETTLE_TICKS := 480
const WARMUP_FRAMES := 30
const SCENARIOS := ["settled", "dragging", "paused"]

var _counts: Array = [4, 8, 10, 12, 16]
var _frames := 300
var _reps := 2
var _fps := 0

var _lab: JellyLab
var _file: FileAccess
var _label: Label
var _lines: Array[String] = []

var _t_proc := 0
var _t_pre := 0
var _script_ms := PackedFloat64Array()
var _rs_ms := PackedFloat64Array()
var _draws := 0

var _saved_pos: Array[PackedVector2Array] = []
var _saved_prev: Array[PackedVector2Array] = []

var _drag_active := false
var _drag_tick := 0
var _drag_start := Vector2.ZERO
var _drag_pointer := Vector2.ZERO


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(4, 4)
	_label.add_theme_font_size_override("font_size", 9)
	_label.add_theme_color_override("font_color", Color(1, 1, 0.6))
	layer.add_child(_label)
	_file = FileAccess.open("user://invalidation_profile.txt", FileAccess.WRITE)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("counts="):
			_counts = Array(arg.trim_prefix("counts=").split(",")).map(func(v: String) -> int: return int(v))
		elif arg.begins_with("frames="):
			_frames = int(arg.trim_prefix("frames="))
		elif arg.begins_with("reps="):
			_reps = int(arg.trim_prefix("reps="))
		elif arg.begins_with("fps="):
			_fps = int(arg.trim_prefix("fps="))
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
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = _fps
	_log("INVALIDATION PROFILE  model=%s os=%s | godot %s | %s | %s" % [
		OS.get_model_name(), OS.get_name(), Engine.get_version_info().string,
		RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	_log("refresh %.1f Hz | window %s | vsync mode %d (0=disabled) | max_fps %d | frames %d | reps %d" % [
		DisplayServer.screen_get_refresh_rate(), DisplayServer.window_get_size(),
		DisplayServer.window_get_vsync_mode(), _fps, _frames, _reps])

	_lab = (load("res://scenes/main/jelly_lab.tscn") as PackedScene).instantiate()
	add_child(_lab)
	get_tree().process_frame.connect(func() -> void: _t_proc = Time.get_ticks_usec())
	get_tree().physics_frame.connect(_on_physics_frame)
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(func() -> void: _rs_ms.append(float(Time.get_ticks_usec() - _t_pre) / 1000.0))
	await get_tree().process_frame

	for count: int in _counts:
		await _build_pile(count)
		var has_switch: bool = _renderers()[0].get("invalidation_enabled") != null
		var variants: Array = ["off", "on"] if has_switch else ["original"]
		_log("")
		_log("=== %d jellies ===" % count)
		var best := {}
		for rep in _reps:
			var order := variants.duplicate()
			if rep % 2 == 1:
				order.reverse()
			for scenario: String in SCENARIOS:
				for variant: String in order:
					var r := await _measure(count, scenario, variant)
					if r.is_empty():
						continue
					var key := "%s %s" % [scenario, variant]
					_log("r%d %-18s %s" % [rep + 1, key, _format(r)])
					# Keep the run with the lowest mean script time (SESSION-004: min of runs).
					if not best.has(key) or r.script < best[key].script:
						best[key] = r
		_log("--- %d jellies: lowest-script run of %d per case" % [count, _reps])
		for key: String in best:
			_log("MIN %-3d %-18s %s" % [count, key, _format(best[key])])
	_log("")
	_log("DONE")
	_file.close()
	if OS.get_name() != "Android":
		get_tree().quit()


func _format(r: Dictionary) -> String:
	return "fps %6.1f | script %6.3f p95 %6.3f | RS %5.2f p95 %5.2f | tick %5.2f p95 %5.2f ms | ticks/f %.2f | draws/f %5.2f skip %5.1f%%" % [
		r.fps, r.script, r.script_p95, r.rs, r.rs_p95, r.tick, r.tick_p95, r.ticks, r.draws, r.skip]


func _renderers() -> Array:
	return _lab.jellies.get_children().map(func(j: Node) -> JellyRenderer: return (j as JellyController).renderer)


func _on_pre_draw() -> void:
	_t_pre = Time.get_ticks_usec()
	_script_ms.append(float(_t_pre - _t_proc) / 1000.0)


func _build_pile(count: int) -> void:
	seed(1234 + count)
	_lab.world.paused = true
	_lab.reset_lab()
	for child in _lab.jellies.get_children():
		(child as JellyController).despawn()
		_lab.jellies.remove_child(child)
	for i in count:
		var row := i / 3
		var col := i % 3
		var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
		_lab.spawn_jelly(Vector2(x, 700.0 - row * 125.0))
	for tick in SETTLE_TICKS:
		_lab.world.step(1.0 / 60.0)
		if tick % 20 == 19:
			await get_tree().process_frame
	_saved_pos.clear()
	_saved_prev.clear()
	for body in _lab.world.bodies:
		_saved_pos.append(body.positions.duplicate())
		_saved_prev.append(body.prev_positions.duplicate())
	for renderer: JellyRenderer in _renderers():
		renderer.draw.connect(func() -> void: _draws += 1)


func _restore_pile() -> void:
	for b in _lab.world.bodies.size():
		var body := _lab.world.bodies[b]
		for i in body.particle_count:
			body.positions[i] = _saved_pos[b][i]
			body.prev_positions[i] = _saved_prev[b][i]
		body.update_derived()


func _on_physics_frame() -> void:
	if not _drag_active:
		return
	var goal := _drag_start + (Vector2(0, -400) if (_drag_tick / 15) % 2 == 0 else Vector2(60, 0))
	_drag_pointer = _drag_pointer.move_toward(Vector2(clampf(goal.x, 20.0, 460.0), maxf(goal.y, 40.0)), 40.0)
	_lab.world.grab.target = _drag_pointer
	_drag_tick += 1


func _measure(count: int, scenario: String, variant: String) -> Dictionary:
	_lab.world.grab.release()
	_lab.world.paused = true
	_restore_pile()
	seed(99 + count) # same blink schedule for every case
	for renderer: JellyRenderer in _renderers():
		if variant != "original":
			renderer.set("invalidation_enabled", variant == "on")
	for _w in WARMUP_FRAMES:
		await get_tree().process_frame
	if scenario == "dragging":
		_drag_start = _lab.world.bodies[0].centroid
		_drag_pointer = _drag_start
		_drag_tick = 0
		_lab.world.grab.begin(_lab.world.bodies[0], _drag_start)
		_drag_active = true
	_lab.world.paused = scenario == "paused"

	await get_tree().process_frame
	_script_ms.clear()
	_rs_ms.clear()
	_draws = 0
	var tick_us := PackedFloat64Array()
	var ticks := 0
	var last_phys := Engine.get_physics_frames()
	var start := Time.get_ticks_usec()
	for f in _frames:
		await get_tree().process_frame
		var phys := Engine.get_physics_frames()
		var d := phys - last_phys
		last_phys = phys
		ticks += d
		if d > 0 and not _lab.world.paused:
			tick_us.append(_lab.world.last_step_usec)
	var elapsed := float(Time.get_ticks_usec() - start)
	var draws := _draws
	var script_samples := _script_ms.duplicate()
	var rs_samples := _rs_ms.duplicate()
	_drag_active = false
	_lab.world.grab.release()
	_lab.world.paused = true

	if script_samples.size() < _frames / 2:
		_log("%s %s INVALID: only %d of %d frames were drawn (window not rendering)." % [scenario, variant, script_samples.size(), _frames])
		return {}
	var ss := PhaseProfiler.stats(script_samples)
	var rs := PhaseProfiler.stats(rs_samples)
	var ts := PhaseProfiler.stats(tick_us) if tick_us.size() > 0 else {"mean": 0.0, "p95": 0.0}
	return {
		"fps": _frames * 1000000.0 / elapsed,
		"script": ss.mean, "script_p95": ss.p95,
		"rs": rs.mean, "rs_p95": rs.p95,
		"tick": ts.mean / 1000.0, "tick_p95": ts.p95 / 1000.0,
		"ticks": float(ticks) / _frames,
		"draws": float(draws) / _frames,
		"skip": 100.0 * (1.0 - float(draws) / float(_frames * count)),
	}
