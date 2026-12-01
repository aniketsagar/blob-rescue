extends SceneTree
## Frame-time profile of the real Jelly Lab scene (desktop, WINDOWED: needs a GPU).
## Diagnosis only: changes no game code and no physics parameters.
##
## Run (not headless):
##   Godot_console.exe --path . --script res://tests/profile_render.gd -- counts=4,8,10,12,16 frames=300
##
## Separates physics from rendering by differential measurement, with VSync off and
## no FPS cap so frame time is the real cost, not the display refresh:
##   physics running, overlay off/on  -> the full game loop
##   physics PAUSED, jellies shown    -> render + per-frame script cost only
##   physics PAUSED, jellies hidden   -> arena + HUD + panel only (the floor)
##   physics PAUSED, overlay on       -> render cost of the debug overlay
## Physics tick cost comes from SoftBodyWorld.last_step_usec.

var _lab: JellyLab
var _frames := 300


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var counts: Array = [4, 8, 10, 12, 16]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("counts="):
			counts = Array(arg.trim_prefix("counts=").split(",")).map(func(v: String) -> int: return int(v))
		elif arg.begins_with("frames="):
			_frames = int(arg.trim_prefix("frames="))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	print("Renderer: %s | adapter: %s | window %s" % [
		RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name(), DisplayServer.window_get_size()])
	print("VSync off, max_fps 0. frames per case: %d. Frame ms = wall time between process frames." % _frames)

	_lab = (load("res://scenes/main/jelly_lab.tscn") as PackedScene).instantiate()
	root.add_child(_lab)
	await process_frame
	for count in counts:
		await _build_pile(count)
		print("")
		print("=== %d jellies ===" % count)
		print("%-44s %7s %7s %7s %7s | %6s %6s | %5s %6s %7s" % [
			"case", "fr mean", "fr p95", "fr max", "fps", "tick", "tick/f", "draws", "objs", "obj cnt"])
		_lab.world.paused = false
		_lab.debug_draw.visible = false
		await _measure("physics running, overlay off", true)
		_lab.debug_draw.visible = true
		await _measure("physics running, overlay ON", true)
		_lab.world.paused = true
		await _measure("paused, jellies shown, overlay ON", false)
		_lab.debug_draw.visible = false
		await _measure("paused, jellies shown, overlay off", false)
		_lab.jellies.visible = false
		await _measure("paused, jellies HIDDEN (arena+HUD floor)", false)
		_lab.jellies.visible = true
	quit()


## Spawns `count` jellies in the same staggered rows as tests/profile_physics.gd and
## lets the real physics run until they have settled (480 physics ticks).
func _build_pile(count: int) -> void:
	_lab.world.paused = false
	_lab.reset_lab()
	for child in _lab.jellies.get_children():
		(child as JellyController).despawn()
		_lab.jellies.remove_child(child)
	for i in count:
		var row := i / 3
		var col := i % 3
		var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
		_lab.spawn_jelly(Vector2(x, 700.0 - row * 125.0))
	var target := Engine.get_physics_frames() + 480
	while Engine.get_physics_frames() < target:
		await process_frame


var _t_proc := 0
var _t_pre := 0
var _script_ms := PackedFloat64Array()  # process_frame -> frame_pre_draw: _process + _draw script work
var _rs_ms := PackedFloat64Array()      # frame_pre_draw -> frame_post_draw: render server submit/present


func _on_process_frame() -> void:
	_t_proc = Time.get_ticks_usec()


func _on_pre_draw() -> void:
	_t_pre = Time.get_ticks_usec()
	_script_ms.append(float(_t_pre - _t_proc) / 1000.0)


func _on_post_draw() -> void:
	_rs_ms.append(float(Time.get_ticks_usec() - _t_pre) / 1000.0)


func _measure(label: String, physics_running: bool) -> void:
	if not process_frame.is_connected(_on_process_frame):
		process_frame.connect(_on_process_frame)
		RenderingServer.frame_pre_draw.connect(_on_pre_draw)
		RenderingServer.frame_post_draw.connect(_on_post_draw)
	for _w in 10:
		await process_frame
	_script_ms.clear()
	_rs_ms.clear()
	var frame_ms := PackedFloat64Array()
	var tick_us := PackedFloat64Array()
	var ticks_per_frame := 0
	var draws := 0.0
	var objs := 0.0
	var last_phys := Engine.get_physics_frames()
	var last_t := Time.get_ticks_usec()
	await process_frame
	last_t = Time.get_ticks_usec()
	last_phys = Engine.get_physics_frames()
	var tpf_max := 0
	for f in _frames:
		await process_frame
		var now := Time.get_ticks_usec()
		frame_ms.append(float(now - last_t) / 1000.0)
		last_t = now
		var phys := Engine.get_physics_frames()
		var dt_ticks := phys - last_phys
		last_phys = phys
		ticks_per_frame += dt_ticks
		tpf_max = maxi(tpf_max, dt_ticks)
		if dt_ticks > 0 and physics_running:
			tick_us.append(_lab.world.last_step_usec)
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		objs += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	var fs := PhaseProfiler.stats(frame_ms)
	var ts := PhaseProfiler.stats(tick_us)
	print("%-44s %7.2f %7.2f %7.2f %7.0f | %6.2f %6.2f | %5.0f %6.0f %7.0f" % [
		label, fs.mean, fs.p95, fs.max, 1000.0 / fs.mean,
		ts.mean / 1000.0, float(ticks_per_frame) / _frames,
		draws / _frames, objs / _frames, Performance.get_monitor(Performance.OBJECT_COUNT)])
	var ss := PhaseProfiler.stats(_script_ms)
	var rs := PhaseProfiler.stats(_rs_ms)
	print("    per frame: script(_process+_draw) mean %.2f p95 %.2f max %.2f ms | render-server submit mean %.2f p95 %.2f max %.2f ms" % [
		ss.mean, ss.p95, ss.max, rs.mean, rs.p95, rs.max])
	if physics_running:
		print("    physics tick ms: mean %.2f p95 %.2f max %.2f | max physics ticks in one frame: %d | mem static %.1f MB" % [
			ts.mean / 1000.0, ts.p95 / 1000.0, ts.max / 1000.0, tpf_max, Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
