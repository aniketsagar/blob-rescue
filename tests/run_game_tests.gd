extends SceneTree
## Headless tests for the JellyPop MVP game loop (scenes/main/jellypop_game.tscn).
##
## Run:  Godot_console.exe --headless --path . --script res://tests/run_game_tests.gd [-- physics=gdscript|rust]
## Exit code 0 = all passed, 1 = failures.
##
## The real game scene is instanced; the world's own physics callback is switched
## off and the tests step it at a fixed 1/60 s, so every result is deterministic.
## Input is sent as real InputEvents through the viewport. The best score goes to a
## test file in user://, never to the player's save.

const DT := 1.0 / 60.0
const SAVE_PATH := "user://jellypop_test_save.cfg"

var _failures: int = 0
var game: JellyPopGame
var _static_snapshot: Array[PackedVector2Array] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	var scene: PackedScene = load("res://scenes/main/jellypop_game.tscn")
	game = scene.instantiate()
	game.adapt_to_screen = false
	game.save_path = SAVE_PATH
	game.rng_seed = 1234
	root.add_child(game)
	await process_frame
	game.world.set_physics_process(false) # the tests step the world themselves
	print("physics backend: ", game.world.backend_name())
	for body in game.static_bodies:
		_static_snapshot.append(body.positions.duplicate())

	_test_tier_table()
	_test_level_statics()
	_test_shooting()
	await _test_input_aim_and_shoot()
	_test_bump_when_blocked()
	_test_shot_cannot_pass_platform()
	_test_same_tier_merge()
	_test_different_tiers_do_not_merge()
	_test_merge_exclusivity()
	_test_chain_merge_combo_score()
	_test_combo_tracker()
	_test_grip_state_machine()
	await _test_grip_drag()
	_test_pause()
	_test_danger_brief_visit()
	_test_game_over()
	_test_launcher_jam()
	_test_restart_cleans_up()
	await _test_restart_frees_nodes()
	_test_best_score_persistence()
	_test_audio()
	_test_statics_never_moved()

	game.queue_free()
	for i in 3:
		await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	print("")
	if _failures == 0:
		print("ALL TESTS PASSED")
	else:
		print("%d CHECK(S) FAILED" % _failures)
	quit(1 if _failures > 0 else 0)


# --- Helpers ---

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  PASS  ", message)
	else:
		print("  FAIL  ", message)
		_failures += 1


func _steps(count: int) -> void:
	for i in count:
		game.world.step(DT)


func _seconds(s: float) -> int:
	return ceili(s / DT)


func _fresh() -> void:
	game.restart()
	game.world.gravity = game.config.gravity


func _particle_in_static(p: Vector2) -> bool:
	for body in game.static_bodies:
		if Geometry2D.is_point_in_polygon(p, body.positions):
			return true
	return false


func _jelly_finite(jelly: JellyController) -> bool:
	return jelly.body.is_state_finite()


func _count_tier(tier: int) -> int:
	var n := 0
	for jelly in game.jellies:
		if jelly.tier == tier:
			n += 1
	return n


func _to_viewport(world_pos: Vector2) -> Vector2:
	return game.get_viewport().get_canvas_transform() * world_pos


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


# --- Tests ---

func _test_tier_table() -> void:
	print("[tiers]")
	_check(JellyTiers.count() >= 6, "at least 6 tiers (%d)" % JellyTiers.count())
	var increasing := true
	var colours := {}
	for i in JellyTiers.count():
		var t := JellyTiers.get_tier(i)
		colours[t.color.to_html()] = true
		if t.params.radius != t.radius or t.params.particle_count != t.particle_count or t.params.mass != t.mass:
			increasing = false
		if i > 0:
			var p := JellyTiers.get_tier(i - 1)
			if not (t.radius > p.radius and t.mass > p.mass and t.score > p.score):
				increasing = false
		if JellyTiers.next_tier(i) != (i + 1 if i < JellyTiers.top() else -1):
			increasing = false
	_check(increasing, "radius, mass and score grow with tier; params match; next tier = tier + 1, top -> pop")
	_check(colours.size() == JellyTiers.count(), "every tier has its own colour")
	var slowest := INF
	for i in JellyTiers.count():
		var t := JellyTiers.get_tier(i)
		var pr := t.radius * PI / (float(t.particle_count) + PI)
		slowest = minf(slowest, pr * game.world.substeps * Engine.physics_ticks_per_second)
	_check(game.config.launch_speed < slowest, "launch speed %.0f below the integrator limit of the smallest tier (%.0f px/s)" % [game.config.launch_speed, slowest])


func _test_level_statics() -> void:
	print("[level]")
	_check(game.static_bodies.size() == JellyPopLevel.PLATFORMS.size() + 1, "one static body per platform plus the launcher base")
	var all_static := true
	for body in game.static_bodies:
		if not body.is_static or not game.world.bodies.has(body):
			all_static = false
		for i in body.particle_count:
			if body.inv_masses[i] != 0.0:
				all_static = false
	_check(all_static, "static bodies are in the world with inverse mass 0 on every particle")
	var has_vertical := false
	for rect in JellyPopLevel.PLATFORMS:
		if rect.size.y > rect.size.x:
			has_vertical = true
	_check(JellyPopLevel.PLATFORMS.size() >= 4 and has_vertical, "several horizontal platforms and at least one vertical one")
	var shelf := JellyPopLevel.PLATFORMS[3]
	var p := game.clear_of_statics(shelf.get_center(), 45.0)
	var clear := true
	for body in game.static_bodies:
		if Geometry2D.is_point_in_polygon(p, body.positions):
			clear = false
		for i in body.particle_count:
			var q := Geometry2D.get_closest_point_to_segment(p, body.positions[i], body.positions[(i + 1) % body.particle_count])
			if p.distance_to(q) < 45.0 + body.particle_radius - 0.01:
				clear = false
	_check(clear, "clear_of_statics moves a merge result out of a platform (%s)" % str(p.round()))


func _test_shooting() -> void:
	print("[launcher]")
	_fresh()
	var loaded := game.current_tier
	var upcoming := game.next_tier
	var jelly := game.shoot(0.4)
	_check(jelly != null and jelly.tier == loaded, "shoot() launches the loaded tier")
	_check(game.current_tier == upcoming, "the next jelly moves into the launcher")
	_check(JellyTiers.is_valid(game.next_tier) and game.next_tier < game.config.shot_weights.size(), "a new next jelly is rolled from the shot tiers")
	var start := jelly.body.centroid
	_steps(1)
	var moved := jelly.body.centroid - start
	_check(moved.y < -10.0 and moved.x > 2.0, "the jelly flies up and to the right (%s px in one tick)" % str(moved.round()))
	_check(game.shoot(0.0) == null, "reload blocks an immediate second shot")
	_steps(_seconds(game.config.reload_time) + 1)
	_check(game.shoot(0.0) != null, "shooting works again after the reload")
	_steps(_seconds(game.config.reload_time) + 1)
	game.shoot(PI)
	_check(is_equal_approx(game.aim_angle, deg_to_rad(game.config.max_aim_degrees)), "aim is clamped to the allowed cone")


func _test_input_aim_and_shoot() -> void:
	print("[input: drag to aim, release to shoot]")
	_fresh()
	var before := game.shots_fired
	_mouse_button(Vector2(150, 450), true)
	_check(game.aiming, "pressing in the play area starts aiming")
	_mouse_motion(Vector2(100, 400))
	_check(game.aim_angle < 0.0, "dragging left aims left (%.2f rad)" % game.aim_angle)
	_check(game.trajectory().size() > 5, "an aiming guide is computed")
	_mouse_button(Vector2(100, 400), false)
	_check(not game.aiming and game.shots_fired == before + 1, "releasing shoots")
	_steps(_seconds(game.config.reload_time) + 1)
	# A press on the HUD's top bar must not aim or shoot.
	var hud_point := game.get_viewport().get_canvas_transform().affine_inverse() * Vector2(150, 30)
	_mouse_button(hud_point, true)
	_mouse_button(hud_point, false)
	await process_frame
	_check(game.shots_fired == before + 1 and not game.aiming, "a tap on the HUD bar does not shoot")


func _test_bump_when_blocked() -> void:
	print("[launcher blocked: bump]")
	_fresh()
	var tier := JellyTiers.get_tier(game.current_tier)
	var blocker := game.spawn_jelly(2, JellyPopLevel.launch_point(tier.radius) + Vector2(4, 0), Vector2.ZERO)
	var loaded := game.current_tier
	var count := game.jellies.size()
	var result := game.shoot(0.0)
	_check(result == null and game.jellies.size() == count, "no jelly is spawned on top of a blocking jelly")
	_check(game.current_tier == loaded, "the loaded jelly stays loaded")
	_steps(1)
	_check(blocker.body.mean_step_velocity().y < 0.0, "the blocking jelly is bumped upward")


func _test_shot_cannot_pass_platform() -> void:
	print("[shot vs platform]")
	_fresh()
	var jelly := game.shoot(0.0) # straight up into the centre shelf
	var shelf := JellyPopLevel.PLATFORMS[3]
	var highest := INF
	var embedded := 0
	var finite := true
	for i in 90:
		_steps(1)
		highest = minf(highest, jelly.body.centroid.y)
		finite = finite and _jelly_finite(jelly)
		for k in jelly.body.particle_count:
			if _particle_in_static(jelly.body.positions[k]):
				embedded += 1
	_check(highest > shelf.end.y, "a straight-up shot stays below the centre shelf (highest centre y %.0f, shelf bottom %.0f)" % [highest, shelf.end.y])
	_check(embedded == 0 and finite, "no particle entered a platform; state finite")


func _test_same_tier_merge() -> void:
	print("[merge: same tier]")
	_fresh()
	var a := game.spawn_jelly(0, Vector2(50, 746), Vector2.ZERO)
	var b := game.spawn_jelly(0, Vector2(99, 746), Vector2.ZERO)
	var events: Array = []
	var record := func(at: Vector2, from: int, to: int, points: int, combo: int) -> void: events.append([from, to, points, combo])
	game.merged.connect(record)
	_steps(30)
	game.merged.disconnect(record)
	_check(events.size() == 1 and game.jellies.size() == 1, "two touching tier-0 jellies merge once (%d merge(s))" % events.size())
	_check(game.jellies.size() == 1 and game.jellies[0].tier == 1, "into one tier-1 jelly")
	_check(not is_instance_valid(a) or a.body == null, "the source jellies are removed")
	_check(game.world.bodies.size() == game.static_bodies.size() + 1, "the world holds the statics plus the new jelly")
	var expected := JellyTiers.get_tier(1).score
	_check(game.score == expected, "score = tier-1 score (%d, expected %d)" % [game.score, expected])
	var grown := JellyTiers.get_tier(1)
	var body := game.jellies[0].body
	_check(body.params == grown.params and body.particle_count == grown.particle_count, "the new jelly is a real tier-1 soft body (radius %.0f, %d particles)" % [body.params.radius, body.particle_count])
	_steps(60)
	_check(_jelly_finite(game.jellies[0]) and game.jellies[0].body.aabb.size.x > grown.radius * 1.6, "it settles with its full size (width %.0f)" % game.jellies[0].body.aabb.size.x)


func _test_different_tiers_do_not_merge() -> void:
	print("[merge: different tiers]")
	_fresh()
	# Side by side in the cup formed by the left shelf and its lip (112 px wide,
	# 108 px of jellies), so they stay pressed together.
	var a := game.spawn_jelly(0, Vector2(40, 530), Vector2.ZERO)
	var b := game.spawn_jelly(1, Vector2(96, 524), Vector2.ZERO)
	var touching_steps := 0
	for i in 120:
		_steps(1)
		if MergeRules.touching(a.body, b.body, game.config.merge_contact_factor):
			touching_steps += 1
	_check(touching_steps > 90, "(they touch in %d of 120 steps)" % touching_steps)
	_check(game.jellies.size() == 2 and game.score == 0 and game.merges_done == 0, "a tier-0 and a tier-1 jelly touching do not merge")


func _test_merge_exclusivity() -> void:
	print("[merge: one merge per jelly, cooldown]")
	_fresh()
	var a := game.spawn_jelly(0, Vector2(40, 746), Vector2.ZERO)
	var b := game.spawn_jelly(0, Vector2(88, 746), Vector2.ZERO)
	var c := game.spawn_jelly(0, Vector2(136, 746), Vector2.ZERO)
	_steps(1)
	var young := MergeRules.find_pairs(game.jellies, game.config.merge_contact_factor, game.config.merge_cooldown)
	_check(young.is_empty(), "jellies younger than the cooldown do not merge")
	for j in [a, b, c]:
		j.age = 1.0
	var pairs := MergeRules.find_pairs(game.jellies, game.config.merge_contact_factor, game.config.merge_cooldown)
	_check(pairs.size() == 2 and pairs[0] == a and pairs[1] == b, "three in a row: only one pair, chosen in spawn order")
	b.merging = true
	pairs = MergeRules.find_pairs(game.jellies, game.config.merge_contact_factor, game.config.merge_cooldown)
	_check(pairs.is_empty(), "a jelly already merging cannot join another merge")
	b.merging = false
	_steps(1)
	_check(game.merges_done == 1 and _count_tier(1) == 1 and _count_tier(0) == 1, "one step: exactly one merge (one tier-1 and one tier-0 left)")
	_check(game.world.bodies.size() == game.static_bodies.size() + game.jellies.size(), "no orphan or duplicate bodies in the world")
	var flagged := false
	for j in game.jellies:
		flagged = flagged or j.merging
	_check(not flagged, "no live jelly is left marked as merging")


func _test_chain_merge_combo_score() -> void:
	print("[chain merge, combo, score, grip charge]")
	_fresh()
	game.spawn_jelly(1, Vector2(64, 686), Vector2.ZERO) # resting above the pair
	game.spawn_jelly(0, Vector2(40, 746), Vector2.ZERO)
	game.spawn_jelly(0, Vector2(88, 746), Vector2.ZERO)
	var combos: Array[int] = []
	var record := func(_at: Vector2, _from: int, _to: int, _points: int, combo: int) -> void: combos.append(combo)
	game.merged.connect(record)
	_steps(60)
	game.merged.disconnect(record)
	_check(combos == [1, 2], "0+0 -> 1, then the new 1 + the waiting 1 -> 2 (combos %s)" % str(combos))
	_check(game.jellies.size() == 1 and game.jellies[0].tier == 2, "one tier-2 jelly left")
	var expected := JellyTiers.get_tier(1).score + int(round(JellyTiers.get_tier(2).score * (1.0 + game.config.combo_score_step)))
	_check(game.score == expected, "score includes the combo multiplier (%d, expected %d)" % [game.score, expected])
	var charge := game.config.grip_charge_per_merge * 2.0 + game.config.grip_charge_per_combo
	_check(is_equal_approx(game.grip.charge, charge), "grip charge %.0f (expected %.0f)" % [game.grip.charge, charge])
	_check(game.combo.combo == 2, "combo shows 2")
	_steps(_seconds(game.config.combo_window) + 1)
	_check(game.combo.combo == 0, "the combo resets when the window expires")


func _test_combo_tracker() -> void:
	print("[combo tracker]")
	var c := ComboTracker.new(2.0)
	_check(c.register_merge() == 1, "first merge: combo 1")
	c.update(1.5)
	_check(c.register_merge() == 2, "merge within the window: combo 2")
	c.update(1.9)
	_check(c.register_merge() == 3, "the window restarts on every merge: combo 3")
	c.update(2.01)
	_check(c.combo == 0 and c.best_combo == 3, "expires to 0; best combo kept")
	_check(c.register_merge() == 1, "next merge starts again at 1")


func _test_grip_state_machine() -> void:
	print("[jelly grip: state machine]")
	var g := JellyGrip.new()
	g.configure(game.config)
	g.add_charge(g.charge_max * 0.5)
	_check(g.state == JellyGrip.State.CHARGING and not g.activate(), "half charged: cannot activate")
	g.add_charge(g.charge_max)
	_check(g.is_ready() and g.charge == g.charge_max, "full: ready (charge capped)")
	_check(g.activate() and g.is_active() and g.charge == 0.0, "activates and spends the charge")
	g.add_charge(50.0)
	_check(g.charge == 0.0, "no charge is gained while active")
	var drags := 0
	for i in g.max_drags + 1:
		if g.begin_drag():
			drags += 1
			if i < g.max_drags - 1:
				g.end_drag()
	_check(drags == g.max_drags, "a limited number of drags (%d)" % drags)
	g.end_drag()
	_check(g.state == JellyGrip.State.CHARGING, "ends after the last drag is released")
	g.add_charge(g.charge_max)
	g.activate()
	g.update(g.duration + 0.01)
	_check(g.state == JellyGrip.State.CHARGING and g.time_left == 0.0, "ends when its time runs out")
	g.add_charge(g.charge_max)
	g.activate()
	g.cancel()
	_check(g.state == JellyGrip.State.CHARGING, "cancel() ends it at once")


func _test_grip_drag() -> void:
	print("[jelly grip: dragging]")
	_fresh()
	_check(not game.activate_grip(), "cannot activate without charge")
	var floor_jelly := game.spawn_jelly(2, Vector2(90, 733), Vector2.ZERO)
	_steps(30)
	game.grip.add_charge(game.config.grip_charge_max)
	_check(game.activate_grip() and game.grip.is_active(), "activates when full")
	_check(game.shoot(0.0) == null, "no shooting while Jelly Grip is active")

	# Drag 1: lift a jelly off the floor.
	var start := floor_jelly.body.centroid
	_mouse_button(start, true)
	_check(game.grip_jelly() == floor_jelly and game.world.grab.is_active(), "pressing on a jelly grabs it")
	var target := start + Vector2(30, -140)
	_mouse_motion(target)
	var max_move := 0.0
	var finite := true
	var embedded := 0
	for i in 60:
		var before := floor_jelly.body.positions.duplicate()
		_steps(1)
		finite = finite and _jelly_finite(floor_jelly)
		for k in floor_jelly.body.particle_count:
			max_move = maxf(max_move, before[k].distance_to(floor_jelly.body.positions[k]))
			if _particle_in_static(floor_jelly.body.positions[k]):
				embedded += 1
	var lifted := start.y - floor_jelly.body.centroid.y
	_check(lifted > 60.0, "the jelly follows the pointer (lifted %.0f px)" % lifted)
	var limit := floor_jelly.body.particle_radius * game.world.substeps * 2.0
	_check(max_move <= limit, "no particle jumps: largest move %.1f px per tick (limit %.1f)" % [max_move, limit])
	_check(finite and embedded == 0, "state finite, no particle inside a platform")
	_mouse_button(target, false)
	_check(not game.world.grab.is_active() and game.grip.drags_used == 1, "release ends the drag (1 drag used)")

	# Drag 2: pull a jelly under the centre shelf toward a point above it.
	var shelf := JellyPopLevel.PLATFORMS[3]
	var under := game.spawn_jelly(1, Vector2(shelf.get_center().x, shelf.end.y + 32.0), Vector2.ZERO)
	_steps(2)
	_mouse_button(under.body.centroid, true)
	_mouse_motion(Vector2(shelf.get_center().x, shelf.position.y - 120.0))
	var crossed := false
	embedded = 0
	finite = true
	for i in 120:
		_steps(1)
		finite = finite and _jelly_finite(under)
		var c := under.body.centroid
		if c.y < shelf.position.y and c.x > shelf.position.x and c.x < shelf.end.x:
			crossed = true
		for k in under.body.particle_count:
			if _particle_in_static(under.body.positions[k]):
				embedded += 1
	_check(not crossed and embedded == 0 and finite, "a dragged jelly cannot be pulled through a platform (centre y %.0f)" % under.body.centroid.y)
	_mouse_button(under.body.centroid, false)

	# Drag 3 is the last one allowed; releasing it ends the ability.
	_mouse_button(floor_jelly.body.centroid, true)
	_mouse_button(floor_jelly.body.centroid, false)
	_check(game.grip.state == JellyGrip.State.CHARGING and not game.world.grab.is_active(), "the ability ends after %d drags" % game.config.grip_max_drags)
	_steps(_seconds(game.config.reload_time) + 1)
	_check(game.can_shoot(), "shooting is possible again")


func _test_pause() -> void:
	print("[pause / resume]")
	_fresh()
	game.pause()
	_check(game.state == JellyPopGame.State.PAUSED and game.world.paused, "pause stops the world")
	_check(game.shoot(0.0) == null and not game.activate_grip(), "no shooting or grip while paused")
	_mouse_button(Vector2(200, 400), true)
	_check(not game.aiming, "no aiming while paused")
	_mouse_button(Vector2(200, 400), false)
	game.resume()
	_check(game.state == JellyPopGame.State.PLAYING and not game.world.paused, "resume restarts it")


func _test_danger_brief_visit() -> void:
	print("[danger: a brief visit does not end the game]")
	_fresh()
	game.world.gravity = 0.0
	var jelly := game.spawn_jelly(0, Vector2(240, game.config.danger_line_y - 50.0), Vector2.ZERO)
	_steps(_seconds(game.config.danger_grace + game.config.danger_time * 0.5))
	_check(game.danger_timer > 0.0 and game.state == JellyPopGame.State.PLAYING, "danger is counting (%.2f s)" % game.danger_timer)
	game.world.gravity = game.config.gravity
	jelly.body.set_step_velocity(Vector2(0, 500.0) * game._substep_seconds())
	_steps(_seconds(game.config.danger_time))
	_check(game.state == JellyPopGame.State.PLAYING and game.danger_timer == 0.0, "leaving the zone drains the timer back to 0; still playing")


func _test_game_over() -> void:
	print("[danger: game over]")
	_fresh()
	game.world.gravity = 0.0
	game.spawn_jelly(0, Vector2(240, game.config.danger_line_y - 50.0), Vector2.ZERO)
	game.grip.add_charge(game.config.grip_charge_max)
	game.grip.duration = 60.0
	game.activate_grip()
	_steps(_seconds(game.config.danger_grace + game.config.danger_time) - 5)
	_check(game.state == JellyPopGame.State.PLAYING, "not over just before the danger time")
	_steps(10)
	_check(game.state == JellyPopGame.State.GAME_OVER and game.world.paused, "game over after the danger time")
	_check(not game.grip.is_active(), "game over ends an active Jelly Grip")
	game.world.gravity = game.config.gravity
	_check(game.shoot(0.0) == null and not game.can_shoot(), "no shooting after game over")
	game.grip.duration = game.config.grip_duration
	_check(not game.activate_grip(), "no Jelly Grip after game over")
	_mouse_button(Vector2(200, 400), true)
	_check(not game.aiming, "no aiming after game over")
	_mouse_button(Vector2(200, 400), false)
	game.spawn_jelly(0, Vector2(50, 746), Vector2.ZERO)
	game.spawn_jelly(0, Vector2(99, 746), Vector2.ZERO)
	var score := game.score
	_steps(30)
	_check(game.merges_done == 0 and game.score == score, "no merges or scoring after game over")


func _test_launcher_jam() -> void:
	print("[launcher jam]")
	_fresh()
	game.world.gravity = 0.0 # keep the blocker exactly in place
	var radius := JellyTiers.get_tier(game.current_tier).radius
	var blocker := game.spawn_jelly(1, JellyPopLevel.launch_point(radius) + Vector2(0, -10), Vector2.ZERO)
	_check(game.launcher_blocked(), "a jelly on the launch spot blocks the launcher")
	_steps(_seconds(game.config.jam_time * 0.5))
	_check(game.state == JellyPopGame.State.PLAYING and game.jam_timer > 0.0, "blocked: the jam timer builds up (%.2f s)" % game.jam_timer)
	blocker.body.set_step_velocity(Vector2(300, 0) * game._substep_seconds())
	_steps(_seconds(game.config.jam_time))
	_check(not game.launcher_blocked() and game.jam_timer == 0.0 and game.state == JellyPopGame.State.PLAYING, "cleared: the timer drains to 0")
	_fresh()
	game.world.gravity = 0.0
	radius = JellyTiers.get_tier(game.current_tier).radius
	game.spawn_jelly(1, JellyPopLevel.launch_point(radius) + Vector2(0, -10), Vector2.ZERO)
	_steps(_seconds(game.config.jam_time) + 2)
	_check(game.state == JellyPopGame.State.GAME_OVER, "a launcher blocked for %.0f s ends the game" % game.config.jam_time)
	game.world.gravity = game.config.gravity


func _test_restart_cleans_up() -> void:
	print("[restart]")
	_fresh()
	game.spawn_jelly(0, Vector2(50, 746), Vector2.ZERO)
	game.spawn_jelly(0, Vector2(99, 746), Vector2.ZERO)
	game.spawn_jelly(3, Vector2(380, 700), Vector2.ZERO)
	_steps(30)
	game.grip.add_charge(game.config.grip_charge_max)
	game.activate_grip()
	_mouse_button(game.jellies[0].body.centroid, true)
	game.shoot(0.0)
	game.end_game()
	game.restart()
	_check(game.jellies.is_empty(), "no jellies")
	_check(game.world.bodies.size() == game.static_bodies.size(), "only the level's static bodies remain in the world")
	_check(not game.world.grab.is_active() and game.grip_jelly() == null, "no grab")
	_check(game.score == 0 and game.combo.combo == 0 and game.merges_done == 0, "score and combo reset")
	_check(game.grip.state == JellyGrip.State.CHARGING and game.grip.charge == 0.0, "Jelly Grip charge reset")
	_check(game.state == JellyPopGame.State.PLAYING and not game.world.paused and game.danger_timer == 0.0 and game.jam_timer == 0.0, "playing again; danger and jam clear")
	_check(game.reload_left == 0.0 and not game.aiming and game.can_shoot(), "launcher ready")
	_check(JellyTiers.is_valid(game.current_tier) and JellyTiers.is_valid(game.next_tier), "loaded and next jelly rolled")
	_mouse_button(Vector2(200, 400), false)


func _test_restart_frees_nodes() -> void:
	await process_frame
	_check(game.jellies_root.get_child_count() == 0, "jelly nodes are freed after restart")


func _test_best_score_persistence() -> void:
	print("[best score]")
	var path := "user://jellypop_test_save_2.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var s := SaveData.new(path)
	_check(s.best_score == 0, "no file: best 0")
	_check(s.submit_score(120), "a higher score is a new best")
	_check(not s.submit_score(80) and s.best_score == 120, "a lower score does not replace it")
	_check(SaveData.new(path).best_score == 120, "the best score is read back from disk")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	_fresh()
	var old_best := game.best_score
	var reported := [false]
	var record := func(_s: int, _b: int, new_best: bool) -> void: reported[0] = new_best
	game.game_over.connect(record)
	game.score = old_best + 50
	game.pause() # pausing saves the best already; game over must still report a new best
	game.resume()
	game.end_game()
	game.game_over.disconnect(record)
	_check(reported[0], "game over reports a new best, also after a pause in the run")
	_check(SaveData.new(SAVE_PATH).best_score == old_best + 50, "game over stores a new best score (%d)" % (old_best + 50))
	game.restart()
	_check(game.best_score == old_best + 50 and game.score == 0, "restart keeps the best score")


func _test_audio() -> void:
	print("[audio]")
	var sfx := game.get_node("Sfx") as GameSfx
	var t := [100.0]
	sfx.clock = func() -> float: return t[0]
	var music_stream := sfx.music.stream as AudioStreamMP3
	_check(music_stream != null and music_stream.loop, "the music track (sound/ mp3) loads and loops")
	_fresh()
	_check(game.sound_enabled and sfx.music_running(), "a new run starts the music")

	var counts := sfx.play_counts
	var shots := int(counts.get("shoot", 0))
	game.reload_left = 0.0
	game.shoot(0.0)
	_check(int(counts.get("shoot", 0)) == shots + 1, "a shot plays the launch sound")

	_fresh()
	t[0] += 1.0
	var merges := int(counts.get("merge", 0))
	game.spawn_jelly(0, Vector2(50, 746), Vector2.ZERO)
	game.spawn_jelly(0, Vector2(99, 746), Vector2.ZERO)
	_steps(30)
	_check(game.merges_done == 1 and int(counts.get("merge", 0)) == merges + 1, "a merge plays the merge sound")

	t[0] += 1.0
	var first := sfx.play("merge")
	var again := sfx.play("merge")
	t[0] += GameSfx.MIN_REPEAT + 0.01
	var later := sfx.play("merge")
	_check(first and not again and later, "the same sound is not restarted within %.2f s" % GameSfx.MIN_REPEAT)

	game.pause()
	# (Headless runs never start a playback, and Godot keeps stream_paused only while
	# one is active, so the game's own music state is checked here.)
	_check(not sfx.music_running(), "pausing pauses the music")
	game.resume()
	_check(sfx.music_running() and not sfx.music.stream_paused, "resuming continues the music")

	game.set_sound_enabled(false)
	t[0] += 1.0
	_check(not sfx.play("shoot") and not sfx.music_running(), "sound off: no effects, music held")
	_check(not SaveData.new(SAVE_PATH).sound_enabled, "the sound setting is saved")
	var hud := game.get_node("UI/Hud") as GameHud
	_check(hud.sound_button.text == "Sound: Off", "the pause screen shows Sound: Off")
	game.set_sound_enabled(true)
	_check(SaveData.new(SAVE_PATH).sound_enabled and sfx.music_running(), "sound on again: saved, music continues")
	_check(SaveData.new(SAVE_PATH).best_score == game.best_score, "saving the setting keeps the best score")

	var overs := int(counts.get("over", 0))
	t[0] += 1.0
	game.end_game()
	_check(int(counts.get("over", 0)) == overs + 1 and not sfx.music_running() and not sfx.music.playing, "game over plays its sound and stops the music")
	game.restart()
	_check(sfx.music_running(), "restart starts the music again")
	sfx.clock = func() -> float: return Time.get_ticks_usec() * 0.000001


func _test_statics_never_moved() -> void:
	print("[statics]")
	var same := true
	for i in game.static_bodies.size():
		if game.static_bodies[i].positions != _static_snapshot[i]:
			same = false
	_check(same, "platforms did not move by a single bit during all tests")
