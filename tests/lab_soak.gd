extends Node
## Long randomised run of the real Jelly Lab, driven through input events and the
## engine's own physics tick: touch drags, keys (spawn, reset, debug, pause, panel),
## parameter edits, particle-count rebuilds, application pause and focus
## notifications, and repeated reloading of the scene.
##
## It is a scene so that it also runs in an export:
##   Godot_console.exe --headless --fixed-fps 60 --path . res://tests/lab_soak.tscn -- minutes=10
## With --fixed-fps every frame is one physics tick, so minutes are simulated time.
## Options: minutes=10  expect=rust|gdscript (default rust)  seed=1
## Exit code 0 = no failure. Process memory is watched from outside.

const LAB := preload("res://scenes/main/jelly_lab.tscn")
const Metrics := preload("res://tests/collision_metrics.gd")
const FRAMES_PER_MINUTE := 3600
const CHECK_EVERY := 300
const RELOAD_EVERY := 5400 # 90 simulated seconds
const REST_FRAMES := 1800

var _minutes := 10.0
var _expect := "rust"
var _rng := RandomNumberGenerator.new()
var _lab: JellyLab
var _failures := 0
var _touching := false
var _touch_at := Vector2.ZERO
var _touch_goal := Vector2.ZERO
var _pause_left := 0
var _counts := {"touches": 0, "grabbed": 0, "spawns": 0, "resets": 0, "pauses": 0, "rebuilds": 0, "notifications": 0, "reloads": 0, "recovered": 0, "max_jellies": 0, "bounds_checks_skipped": 0}
var _objects_at_load := PackedInt64Array()
var _probe: RefCounted
# --- context printed with a failure ---
var _frame := 0
var _last_step_frame := 0
var _last_rebuild_frame := -1


func _ready() -> void:
	_rng.seed = 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("minutes="):
			_minutes = float(arg.trim_prefix("minutes="))
		elif arg.begins_with("expect="):
			_expect = arg.trim_prefix("expect=")
		elif arg.begins_with("seed="):
			_rng.seed = int(arg.trim_prefix("seed="))
	seed(_rng.seed)
	_run.call_deferred()


func _fail(message: String) -> void:
	_failures += 1
	if _failures <= 40:
		print("SOAK|FAIL|", message)


func _load_lab() -> void:
	_lab = LAB.instantiate()
	add_child(_lab)
	_lab.world.body_recovered.connect(func(_b: SoftBody2D) -> void: _counts["recovered"] += 1)
	await get_tree().process_frame
	await get_tree().process_frame
	if _lab.world.backend_name() != _expect:
		_fail("backend is %s, expected %s" % [_lab.world.backend_name(), _expect])
	_objects_at_load.append(int(Performance.get_monitor(Performance.OBJECT_COUNT)))
	print("SOAK|load|n=%d|frame=%d|objects=%d|nodes=%d|resources=%d|orphan_nodes=%d" % [_objects_at_load.size(), _frame,
			_objects_at_load[-1], int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
			int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))])


func _run() -> void:
	var total := int(_minutes * FRAMES_PER_MINUTE)
	print("SOAK|start|frames=%d|expect=%s|engine_debug=%s|os=%s" % [total, _expect, OS.is_debug_build(), OS.get_name()])
	if RustPhysicsBackend.is_available():
		_probe = ClassDB.instantiate(RustPhysicsBackend.NATIVE_CLASS)
	await _load_lab()
	var started := Time.get_ticks_msec()
	for frame in total:
		_frame = frame
		_act()
		await get_tree().process_frame
		if not _lab.world.paused:
			_last_step_frame = frame
		_counts["max_jellies"] = maxi(_counts["max_jellies"], _lab.world.bodies.size())
		if frame % CHECK_EVERY == CHECK_EVERY - 1:
			_check_state(frame)
		if frame % RELOAD_EVERY == RELOAD_EVERY - 1 and frame < total - 1:
			_release_touch()
			_lab.queue_free()
			await get_tree().process_frame
			_counts["reloads"] += 1
			_last_rebuild_frame = -1
			await _load_lab()
	# Default parameters, nobody touching: the pile must end clean.
	_release_touch()
	if _lab.world.paused:
		_key(KEY_ESCAPE)
	_lab.panel.restore_defaults()
	for frame in REST_FRAMES:
		await get_tree().process_frame
		_last_step_frame = total + frame
	_check_state(total + REST_FRAMES)
	var inside := Metrics.inside_stats(_lab.world.bodies)
	if int(inside["count"]) != 0:
		_fail("%d particles inside another jelly after rest" % int(inside["count"]))
	# The same freshly loaded scene each time, so a leak per reload grows with the
	# number of loads. The first loads warm engine caches and are not counted. A few
	# one-off steps have been seen (SESSION-013); they are reported, not failed.
	var loads := _objects_at_load.size()
	if loads > 4:
		var growth := _objects_at_load[loads - 1] - _objects_at_load[2]
		if growth >= loads - 3:
			_fail("objects grew by %d over %d reloads" % [growth, loads - 3])
	if _counts["touches"] > 0 and _counts["grabbed"] == 0:
		_fail("no touch ever grabbed a jelly")
	if _counts["recovered"] > 0:
		_fail("%d bodies had non-finite state" % _counts["recovered"])
	print("SOAK|counts|%s" % JSON.stringify(_counts))
	print("SOAK|objects_after_load|%s" % str(Array(_objects_at_load)))
	print("SOAK|done|simulated_minutes=%.1f|wall_seconds=%d|failures=%d" % [_minutes, (Time.get_ticks_msec() - started) / 1000, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check_state(frame: int) -> void:
	var world := _lab.world
	var bounds := world.bounds
	# A rebuild places a round jelly at the old centre, which can reach past a wall
	# until a physics step pushes it back. While paused no step runs.
	var stepped := _last_rebuild_frame <= _last_step_frame
	if not stepped:
		_counts["bounds_checks_skipped"] += 1
	for body in world.bodies:
		if not body.is_state_finite():
			_fail("frame %d: non-finite body" % frame)
		elif stepped and (body.aabb.position.x < bounds.position.x - 1.0 or body.aabb.end.x > bounds.end.x + 1.0 or body.aabb.end.y > bounds.end.y + 1.0):
			_fail("frame %d: body outside the arena %s (paused=%s, frames since a physics step=%d, since a rebuild=%s)" % [
					frame, body.aabb, world.paused, frame - _last_step_frame,
					str(frame - _last_rebuild_frame) if _last_rebuild_frame >= 0 else "never"])
	if _lab.jellies.get_child_count() != world.bodies.size():
		_fail("frame %d: %d jelly nodes, %d bodies" % [frame, _lab.jellies.get_child_count(), world.bodies.size()])
	if _probe != null and _expect == "rust":
		var worlds: int = _probe.live_instances() - 1 # minus the probe itself
		if worlds != 1:
			_fail("frame %d: %d native worlds alive" % [frame, worlds])
	if frame % (CHECK_EVERY * 12) == CHECK_EVERY * 12 - 1:
		print("SOAK|progress|frame=%d|jellies=%d|backend=%s|physics_ms=%.2f|objects=%d|static_mb=%.1f|failures=%d" % [
				frame + 1, world.bodies.size(), world.backend_name(), world.average_step_usec / 1000.0,
				int(Performance.get_monitor(Performance.OBJECT_COUNT)),
				Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, _failures])


func _act() -> void:
	if _pause_left > 0:
		_pause_left -= 1
		if _pause_left == 0 and _lab.world.paused:
			_key(KEY_ESCAPE)
	if _touching:
		_touch_at = _touch_at.move_toward(_touch_goal, _rng.randf_range(4.0, 60.0))
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = _to_window(_touch_at)
		Input.parse_input_event(drag)
		if _rng.randf() < 0.03:
			_touch_goal = Vector2(_rng.randf_range(-40.0, 520.0), _rng.randf_range(-80.0, 860.0))
		if _rng.randf() < 0.012:
			_release_touch()
	if _rng.randf() > 1.0 / 30.0:
		return
	var roll := _rng.randi_range(0, 99)
	if roll < 34:
		_counts["spawns"] += 1
		_key(KEY_SPACE)
	elif roll < 62:
		if not _touching and not _lab.world.bodies.is_empty():
			_begin_touch()
	elif roll < 64:
		_release_touch()
		_counts["resets"] += 1
		_key(KEY_R)
	elif roll < 68:
		_key(KEY_D)
	elif roll < 71:
		_key(KEY_TAB)
	elif roll < 74:
		if not _lab.world.paused:
			_counts["pauses"] += 1
			_key(KEY_ESCAPE)
			_pause_left = _rng.randi_range(2, 90)
	elif roll < 76:
		_release_touch()
		_counts["rebuilds"] += 1
		_last_rebuild_frame = _frame
		_lab.params.particle_count = _rng.randi_range(12, 28)
		_lab.rebuild_all()
	elif roll < 84:
		_lab.params.stiffness = _rng.randf_range(0.0, 0.08)
		_lab.params.mass = _rng.randf_range(0.4, 4.0)
		_lab.params.elasticity = _rng.randf()
		_lab.refresh_masses()
	elif roll < 92:
		_counts["notifications"] += 1
		var what: int = [MainLoop.NOTIFICATION_APPLICATION_PAUSED, MainLoop.NOTIFICATION_APPLICATION_RESUMED,
				MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT, MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN][_rng.randi_range(0, 3)]
		get_tree().root.propagate_notification(what)


func _begin_touch() -> void:
	var body := _lab.world.bodies[_rng.randi_range(0, _lab.world.bodies.size() - 1)]
	_touch_at = body.centroid
	_touch_goal = _touch_at + Vector2(_rng.randf_range(-200.0, 200.0), _rng.randf_range(-350.0, 50.0))
	_counts["touches"] += 1
	_send_touch(true)
	_touching = true
	# The press is handled on the next frame.
	get_tree().process_frame.connect(func() -> void:
		if _lab != null and is_instance_valid(_lab) and _lab.world.grab.is_active():
			_counts["grabbed"] += 1, CONNECT_ONE_SHOT | CONNECT_DEFERRED)


func _release_touch() -> void:
	if _touching:
		_send_touch(false)
		_touching = false


func _send_touch(pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 0
	event.pressed = pressed
	event.position = _to_window(_touch_at)
	Input.parse_input_event(event)


func _key(keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)


## World position to the window coordinates input events arrive in.
func _to_window(world_pos: Vector2) -> Vector2:
	var viewport := _lab.get_viewport()
	return viewport.get_final_transform() * (viewport.get_canvas_transform() * world_pos)
