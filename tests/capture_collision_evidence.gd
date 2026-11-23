extends SceneTree
## Windowed before/after screenshots for the jelly-tangling fix (SESSION-003).
##
## Drives the real Jelly Lab with deterministic fixed-step physics (the world is
## paused and stepped manually) and saves PNGs. "Before" turns penetration recovery
## and edge-skin contact off (recovery_cap_factor = 0, shell_target_factor = 0) and uses the pre-Step-3 spawn rule; "after" uses the
## shipped defaults.
##
## Run (NOT headless, rendering is required):
##   Godot_console.exe --path . --script res://tests/capture_collision_evidence.gd -- <output_dir>

const DT := 1.0 / 60.0

var _out_dir := "user://captures"
var _lab: JellyLab


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_run.call_deferred()


func _run() -> void:
	_lab = (load("res://scenes/main/jelly_lab.tscn") as PackedScene).instantiate()
	root.add_child(_lab)
	await process_frame
	_lab.world.paused = true
	var default_recovery := _lab.world.recovery_cap_factor
	var default_shell := _lab.world.shell_target_factor

	# 1. Spawn-spam: one spawn request per tick.
	for variant in ["before", "after"]:
		_lab.world.recovery_cap_factor = 0.0 if variant == "before" else default_recovery
		_lab.world.shell_target_factor = 0.0 if variant == "before" else default_shell
		seed(3)
		_lab.reset_lab()
		for attempt in 40:
			if variant == "before":
				_legacy_spawn_random()
			else:
				_lab.spawn_random()
			_steps(1)
		_steps(600)
		await _shot("step3_spawnspam_%s" % variant)
		_lab.toggle_debug()
		await _shot("step3_spawnspam_%s_debug" % variant)
		_lab.toggle_debug()

	# 2. Fast drag out of a pile, then 10 s after release.
	for variant in ["before", "after"]:
		_lab.world.recovery_cap_factor = 0.0 if variant == "before" else default_recovery
		_lab.world.shell_target_factor = 0.0 if variant == "before" else default_shell
		_build_pile(3)
		var body := _lowest_covered_body()
		var start := body.centroid
		var pointer := start
		_lab.world.grab.begin(body, start)
		for tick in 120:
			var goal := start + (Vector2(0, -400) if (tick / 15) % 2 == 0 else Vector2(60, 0))
			goal = Vector2(clampf(goal.x, 20.0, 460.0), maxf(goal.y, 40.0))
			pointer = pointer.move_toward(goal, 40.0)
			_lab.world.grab.target = pointer
			_lab.world.step(DT)
			if tick == 70:
				await _shot("step3_drag_%s_mid" % variant)
		_lab.world.grab.release()
		_steps(600)
		await _shot("step3_drag_%s_after_release" % variant)
		_lab.toggle_debug()
		await _shot("step3_drag_%s_after_release_debug" % variant)
		_lab.toggle_debug()

	print("saved to ", ProjectSettings.globalize_path(_out_dir))
	quit(0)


func _steps(count: int) -> void:
	for i in count:
		_lab.world.step(DT)


func _build_pile(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_lab.reset_lab()
	var positions: Array[Vector2] = []
	for row in 4:
		var xs := [90.0, 240.0, 390.0] if row % 2 == 0 else [150.0, 300.0, 410.0]
		for x in xs:
			positions.append(Vector2(x + rng.randf_range(-6.0, 6.0), 700.0 - row * 125.0 + rng.randf_range(-6.0, 6.0)))
	(_lab.world.bodies[0] as SoftBody2D).build(positions[0])
	for i in range(1, positions.size()):
		_lab.spawn_jelly(positions[i])
	_steps(480)


func _lowest_covered_body() -> SoftBody2D:
	var best: SoftBody2D = null
	for b in _lab.world.bodies:
		var body: SoftBody2D = b
		var covered := false
		for o in _lab.world.bodies:
			var other: SoftBody2D = o
			if other != body and absf(other.centroid.x - body.centroid.x) < 90.0 and other.centroid.y < body.centroid.y - 40.0:
				covered = true
		if covered and (best == null or body.centroid.y > best.centroid.y):
			best = body
	return best


## The spawn rule before Step 3 (AABB check, 12 attempts, overlapping fallback).
func _legacy_spawn_random() -> void:
	var b := _lab.world.bounds
	var margin := _lab.params.radius + 4.0
	var at := Vector2.ZERO
	for attempt in 12:
		at = Vector2(randf_range(b.position.x + margin, b.end.x - margin), 150.0 - attempt * _lab.params.radius)
		var free := true
		for body in _lab.world.bodies:
			if (body as SoftBody2D).aabb.grow(margin).has_point(at):
				free = false
		if free:
			break
	_lab.spawn_jelly(at)


func _shot(shot_name: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := "%s/%s.png" % [_out_dir, shot_name]
	image.save_png(path)
	print("  saved ", path)
