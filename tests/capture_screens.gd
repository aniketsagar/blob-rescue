extends SceneTree
## Windowed visual smoke test: runs the real Jelly Lab in real time, drives it
## with input events and saves screenshots for manual inspection.
##
## Run (NOT headless, rendering is required):
##   Godot_console.exe --path . --script res://tests/capture_screens.gd -- <output_dir>

var _out_dir := "user://captures"
var _lab: JellyLab


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_run.call_deferred()


func _run() -> void:
	var scene: PackedScene = load("res://scenes/main/jelly_lab.tscn")
	_lab = scene.instantiate()
	root.add_child(_lab)
	await _wait(0.15)
	await _shot("01_spawn")
	await _wait(0.42)
	await _shot("02_impact")
	await _wait(0.12)
	await _shot("03_rebound")
	await _wait(0.5)
	await _shot("04_wobble")
	await _wait(3.5)
	await _shot("05_settled")

	var body := _lab.world.bodies[0]
	var grab_point := body.centroid + Vector2(0, -body.params.radius * 0.6)
	_mouse_button(grab_point, true)
	for i in 18:
		_mouse_motion(grab_point + Vector2(40.0, -190.0) * float(i + 1) / 18.0)
		await physics_frame
	await _shot("06_drag_stretch")
	_mouse_button(grab_point + Vector2(40, -190), false)
	await _wait(0.25)
	await _shot("07_after_release")
	await _wait(3.0)

	for i in 6:
		_key(KEY_SPACE)
		await _wait(0.35)
	await _wait(4.0)
	await _shot("08_multi_jelly")
	_key(KEY_D)
	await _wait(0.1)
	await _shot("09_debug_overlay")
	_key(KEY_D)
	_key(KEY_TAB)
	await _wait(0.2)
	await _shot("10_debug_panel")
	_key(KEY_TAB)
	_key(KEY_ESCAPE)
	await _wait(0.2)
	await _shot("11_paused")
	print("captures saved to ", ProjectSettings.globalize_path(_out_dir))
	quit()


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _shot(shot_name: String) -> void:
	await process_frame
	await process_frame
	var image := root.get_texture().get_image()
	var path := _out_dir.path_join(shot_name + ".png")
	var err := image.save_png(path)
	print("shot ", shot_name, " -> ", "ok" if err == OK else "error %d" % err)


func _to_viewport(world_pos: Vector2) -> Vector2:
	return _lab.get_viewport().get_canvas_transform() * world_pos


func _mouse_button(world_pos: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = _to_viewport(world_pos)
	root.push_input(event, true)


func _mouse_motion(world_pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = _to_viewport(world_pos)
	root.push_input(event, true)


func _key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = true
	root.push_input(event, true)
	var up := event.duplicate() as InputEventKey
	up.pressed = false
	root.push_input(up, true)
