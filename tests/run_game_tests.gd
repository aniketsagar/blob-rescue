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

	_test_tier_table()
	_test_level_open()
	_test_shooting()
	await _test_input_aim_and_shoot()
	_test_bump_when_blocked()
	_test_shot_open_container()
	_test_same_tier_merge()
	_test_different_tiers_do_not_merge()
	_test_merge_exclusivity()
	_test_chain_merge_combo_score()
	_test_combo_tracker()
	_test_grip_state_machine()
	await _test_grip_drag()
	_test_pause()
	_test_depth_measurement()
	_test_depth_within_limit()
	_test_depth_crossing()
	await _test_depth_recovery()
	_test_game_over()
	_test_launcher_jam()
	_test_restart_cleans_up()
	await _test_restart_frees_nodes()
	_test_best_score_persistence()
	_test_audio()
	_test_wall_adhesion_left_right()
	_test_wall_adhesion_holds_under_gravity()
	_test_wall_adhesion_collision()
	_test_wall_adhesion_merge()
	_test_wall_adhesion_floor_not_sticky()
	await _test_wall_adhesion_grip()
	_test_wall_adhesion_restart()
	_test_wall_adhesion_no_regression()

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


## Number of particles of `body` whose collision circle crosses a wall or the floor
## by more than `slack` px.
func _outside_bounds(body: SoftBody2D, slack: float = 0.01) -> int:
	var b := game.world.bounds
	var r := body.particle_radius
	var n := 0
	for p in body.positions:
		if p.x < b.position.x + r - slack or p.x > b.end.x - r + slack or p.y > b.end.y - r + slack:
			n += 1
	return n


## A jelly of `tier` thrown at the wall on `side` (-1 left, +1 right) so that, with
## gravity off, its bottom edge ends close to `bottom_y`. Steps until it hangs.
func _hang_at(tier: int, side: int, bottom_y: float) -> JellyController:
	var b := game.world.bounds
	var r := JellyTiers.get_tier(tier).radius
	var x := b.position.x + r + 6.0 if side < 0 else b.end.x - r - 6.0
	var jelly := game.spawn_jelly(tier, Vector2(x, bottom_y - r), Vector2(220.0 * side, 0))
	for k in 60:
		_steps(1)
	return jelly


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


func _test_level_open() -> void:
	print("[level: open container, no launcher platform]")
	_fresh()
	_check(game.world.bodies.is_empty(), "no static body: the world holds no body before the first shot")
	var b := JellyPopLevel.BOUNDS
	_check(b.position.x == 14.0 and b.end.x == 466.0 and b.end.y == 770.0 and game.world.bounds == b, "walls at x 14 and 466, floor at y 770")
	_check(JellyPopLevel.CONTAINER_TOP_Y == 0.0 and JellyPopLevel.depth_of(170.0) == 170.0, "depth is measured downward from the open top (world y 0)")
	var radius := JellyTiers.get_tier(2).radius
	var p := game.clear_of_bounds(Vector2(20, 800), radius)
	_check(p == Vector2(b.position.x + radius, b.end.y - radius), "clear_of_bounds keeps a merge result inside the walls and above the floor (%s)" % str(p))
	var q := game.clear_of_bounds(JellyPopLevel.LAUNCHER_TOP, radius)
	var q2 := game.clear_of_bounds(JellyPopLevel.LAUNCHER_TOP + Vector2(0, 40), radius)
	_check(q == JellyPopLevel.LAUNCHER_TOP and q2 == Vector2(JellyPopLevel.LAUNCHER_TOP.x, b.end.y - radius), "nothing to avoid at the launcher: only the floor limits a merge result there (%s, %s)" % [str(q), str(q2)])
	# A jelly dropped on the launcher lands on the floor: no platform under it.
	var jelly := game.spawn_jelly(2, Vector2(240, 600), Vector2.ZERO)
	_steps(90)
	_check(absf(jelly.body.aabb.end.y - b.end.y) < 1.0 and _outside_bounds(jelly.body) == 0 and _jelly_finite(jelly), "a jelly dropped over the launcher rests on the floor (bottom %.2f)" % jelly.body.aabb.end.y)
	_check(game.launcher_blocked(), "lying under the launch spot, it blocks the launcher (jam rule)")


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


func _test_shot_open_container() -> void:
	print("[shot: open container, launcher without platform]")
	_fresh()
	game.current_tier = 0
	_check(game.trajectory(0.4).size() >= 12, "the straight-up aiming guide is not cut short (%d points in 0.4 s)" % game.trajectory(0.4).size())
	var jelly := game.shoot(0.0) # straight up: nothing in the way
	var highest := INF
	var outside := 0
	var finite := true
	for i in 150:
		_steps(1)
		highest = minf(highest, jelly.body.centroid.y)
		finite = finite and _jelly_finite(jelly)
		outside += _outside_bounds(jelly.body)
	_check(highest < 150.0, "a straight-up shot climbs high (highest centre y %.0f)" % highest)
	_check(outside == 0 and finite, "it stays inside the walls and above the floor; state finite")
	_steps(_seconds(3.0))
	var b := JellyPopLevel.BOUNDS
	_check(absf(jelly.body.aabb.end.y - b.end.y) < 1.0 and game.adhesion.pinned_count(jelly.body) == 0, "it falls back onto the floor (bottom %.2f), not sticky" % jelly.body.aabb.end.y)
	# Side shots: the launcher fires the loaded tier from the launch point.
	var counts := game.jellies.size()
	for deg in [-60.0, 60.0]:
		_steps(_seconds(game.config.reload_time) + 1)
		var at := JellyPopLevel.launch_point(JellyTiers.get_tier(game.current_tier).radius)
		var shot := game.shoot(deg_to_rad(deg))
		var start_ok := shot != null and shot.body.centroid.distance_to(at) < 1.0
		_steps(1)
		_check(start_ok and shot.body.mean_step_velocity().y < 0.0 and signf(shot.body.mean_step_velocity().x) == signf(deg), "a %.0f deg shot starts at the launch point and flies up-%s" % [deg, "left" if deg < 0.0 else "right"])
	_check(game.jellies.size() == counts + 2 and game.shots_fired == 3, "three shots fired, three jellies")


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
	_check(game.world.bodies.size() == 1, "the world holds only the new jelly")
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
	# Stacked in the left corner: the tier-0 jelly rests on the tier-1 jelly and
	# against the wall, so gravity keeps them pressed together.
	var b := game.spawn_jelly(1, Vector2(45, 739), Vector2.ZERO)
	var a := game.spawn_jelly(0, Vector2(39, 683), Vector2.ZERO)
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
	_check(game.world.bodies.size() == game.jellies.size(), "no orphan or duplicate bodies in the world")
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
	var outside := 0
	for i in 60:
		var before := floor_jelly.body.positions.duplicate()
		_steps(1)
		finite = finite and _jelly_finite(floor_jelly)
		outside += _outside_bounds(floor_jelly.body)
		for k in floor_jelly.body.particle_count:
			max_move = maxf(max_move, before[k].distance_to(floor_jelly.body.positions[k]))
	var lifted := start.y - floor_jelly.body.centroid.y
	_check(lifted > 60.0, "the jelly follows the pointer (lifted %.0f px)" % lifted)
	var limit := floor_jelly.body.particle_radius * game.world.substeps * 2.0
	_check(max_move <= limit, "no particle jumps: largest move %.1f px per tick (limit %.1f)" % [max_move, limit])
	_check(finite and outside == 0, "state finite, no particle through a wall or the floor")
	_mouse_button(target, false)
	_check(not game.world.grab.is_active() and game.grip.drags_used == 1, "release ends the drag (1 drag used)")

	# Drag 2: press a jelly into the floor under the launcher. The pointer goes just
	# above the floor line (lower points are under the HUD's bottom bar, which takes
	# the event); the grab keeps pulling the centre toward it, i.e. into the floor.
	var over := game.spawn_jelly(1, JellyPopLevel.LAUNCHER_TOP + Vector2(0, -60), Vector2.ZERO)
	_steps(2)
	_mouse_button(over.body.centroid, true)
	var floor_point := Vector2(JellyPopLevel.LAUNCHER_TOP.x, JellyPopLevel.BOUNDS.end.y - 2.0)
	_mouse_motion(floor_point)
	var pointer_ok := game._pointer.distance_to(floor_point) < 1.0
	var deepest := -INF
	outside = 0
	finite = true
	for i in 120:
		_steps(1)
		finite = finite and _jelly_finite(over)
		deepest = maxf(deepest, over.body.aabb.end.y)
		outside += _outside_bounds(over.body)
	_check(pointer_ok and deepest > JellyPopLevel.BOUNDS.end.y - 1.0, "the drag presses the jelly onto the floor under the launcher (lowest edge %.2f)" % deepest)
	_check(outside == 0 and finite, "it cannot be pulled through the floor (no particle past it)")
	_mouse_button(over.body.centroid, false)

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


func _test_depth_measurement() -> void:
	print("[depth: measurement of the hanging pile]")
	_fresh()
	game.world.gravity = 0.0
	_check(game.pile_depth() == -1.0 and not game.pile_too_deep(), "empty container: no hanging pile (depth -1)")
	var b := JellyPopLevel.BOUNDS
	# Every tier, hanging on alternating walls: depth = bottom edge (aabb.end.y) below y 0.
	var exact := true
	var below_centre := true
	var all_hang := true
	var deepest := -1.0
	var report := ""
	# Stacked down each wall with 20 px gaps, so no two jellies touch.
	var next_bottom := {-1: 80.0, 1: 80.0}
	for tier in JellyTiers.count():
		var side := -1 if tier % 2 == 0 else 1
		var r := JellyTiers.get_tier(tier).radius
		var jelly := _hang_at(tier, side, next_bottom[side])
		next_bottom[side] += 20.0 + 2.0 * JellyTiers.get_tier(mini(tier + 2, JellyTiers.top())).radius
		all_hang = all_hang and game.is_hanging(jelly)
		var d := JellyPopLevel.depth_of(jelly.body.aabb.end.y)
		deepest = maxf(deepest, d)
		below_centre = below_centre and d > JellyPopLevel.depth_of(jelly.body.centroid.y) + r * 0.9
		report += " %d:%.0f" % [tier, d]
	exact = game.pile_depth() == deepest
	_check(all_hang, "a jelly of every tier (0 to %d) attached to a wall counts as hanging" % JellyTiers.top())
	_check(below_centre, "each depth is the bottom edge, at least 0.9 radius below the centre (depths%s)" % report)
	_check(exact, "pile depth = the deepest bottom edge of all hanging jellies (%.2f)" % game.pile_depth())
	# Threshold semantics: too deep only when strictly greater than max_depth.
	var d0 := game.pile_depth()
	game.config.max_depth = d0
	var at_limit := game.pile_too_deep()
	game.config.max_depth = d0 - 0.01
	var past_limit := game.pile_too_deep()
	game.config.max_depth = JellyPopConfig.new().max_depth
	_check(not at_limit and past_limit, "depth equal to max_depth is allowed, 0.01 px deeper is too deep")

	# Not part of the pile: in flight, on the floor, in a floor corner (pinned), held by Grip.
	_fresh()
	var flying := game.spawn_jelly(1, Vector2(240, 400), Vector2(0, -50))
	_steps(5)
	_check(not game.is_hanging(flying) and game.pile_depth() == -1.0, "a jelly in flight does not count")
	game.world.gravity = game.config.gravity
	_fresh()
	var middle := game.spawn_jelly(2, Vector2(150, 733), Vector2.ZERO)
	var corner := game.spawn_jelly(1, Vector2(b.position.x + 31.0, 739), Vector2(-60, 0))
	_steps(60)
	_check(game.adhesion.pinned_count(corner.body) > 0 and absf(corner.body.aabb.end.y - b.end.y) < 1.0, "a floor-corner jelly is pinned to the wall and rests on the floor (%d pins)" % game.adhesion.pinned_count(corner.body))
	_check(not game.is_hanging(corner) and not game.is_hanging(middle) and game.pile_depth() == -1.0, "jellies resting on the floor, pinned or not, do not count (pile depth %.0f)" % game.pile_depth())
	_steps(_seconds(game.config.depth_time) + 5)
	_check(game.depth_timer == 0.0 and game.state == JellyPopGame.State.PLAYING, "a full floor alone does not trigger the depth rule")


func _test_depth_within_limit() -> void:
	print("[depth: hanging jellies within the allowed depth]")
	var max_depth := game.config.max_depth
	for tier in [0, 3, 6]:
		_fresh()
		game.world.gravity = 0.0
		var jelly := _hang_at(tier, -1 if tier != 3 else 1, max_depth - 12.0)
		var d := JellyPopLevel.depth_of(jelly.body.aabb.end.y)
		_check(game.is_hanging(jelly) and d <= max_depth and d > max_depth - 30.0, "tier %d hangs with its bottom edge at depth %.1f, just above the limit %.0f" % [tier, d, max_depth])
		_steps(_seconds(game.config.depth_time * 2.0))
		_check(not game.pile_too_deep() and game.depth_timer == 0.0 and game.state == JellyPopGame.State.PLAYING, "tier %d: no depth timer, still playing after %.0f s" % [tier, game.config.depth_time * 2.0])
	game.world.gravity = game.config.gravity
	# With gravity: a wide shot to each wall hangs above the limit and keeps the game going.
	_fresh()
	for deg in [-78.0, 78.0]:
		game.current_tier = 2
		game.reload_left = 0.0
		game.shoot(deg_to_rad(deg))
		_steps(_seconds(1.0))
	_steps(_seconds(game.config.depth_time + 3.0))
	var hanging := 0
	for jelly in game.jellies:
		if game.is_hanging(jelly):
			hanging += 1
	_check(hanging == 2 and game.pile_depth() <= game.config.max_depth and game.state == JellyPopGame.State.PLAYING, "two 78 deg shots (tier 2) hang within the limit (pile depth %.1f); still playing" % game.pile_depth())


func _test_depth_crossing() -> void:
	print("[depth: crossing the maximum depth]")
	var max_depth := JellyPopConfig.new().max_depth
	for tier in [0, 3, 6]:
		_fresh()
		game.world.gravity = 0.0
		var jelly := _hang_at(tier, -1 if tier != 3 else 1, max_depth + 8.0)
		var d := JellyPopLevel.depth_of(jelly.body.aabb.end.y)
		var centre_d := JellyPopLevel.depth_of(jelly.body.centroid.y)
		_check(game.is_hanging(jelly) and d > max_depth and centre_d < max_depth and game.pile_too_deep(), "tier %d: bottom edge at depth %.1f is past %.0f while its centre (%.1f) is not: the bounds count" % [tier, d, max_depth, centre_d])
		var steps := _seconds(game.config.depth_time) - 60 - 3
		_steps(steps)
		var still := game.state == JellyPopGame.State.PLAYING
		_steps(10)
		_check(still and game.state == JellyPopGame.State.GAME_OVER and game.world.paused, "tier %d: game over after %.0f s too deep, not before" % [tier, game.config.depth_time])
	game.world.gravity = game.config.gravity


func _test_depth_recovery() -> void:
	print("[depth: leaving the zone drains the timer]")
	_fresh()
	game.world.gravity = 0.0
	var jelly := _hang_at(1, -1, game.config.max_depth + 8.0)
	_steps(_seconds(game.config.depth_time * 0.5) - 60)
	_check(game.depth_timer > 0.0 and game.state == JellyPopGame.State.PLAYING, "the depth timer is counting (%.2f s)" % game.depth_timer)
	await process_frame
	var hud := game.get_node("UI/Hud") as GameHud
	_check(hud.warning_label.visible and hud.warning_label.text == "TOO DEEP!", "the HUD shows TOO DEEP! (%s)" % hud.warning_label.text)
	# Jelly Grip takes it off the wall: held jellies are not part of the pile.
	game.grip.add_charge(game.config.grip_charge_max)
	game.activate_grip()
	_mouse_button(jelly.body.centroid, true)
	_check(game.grip_jelly() == jelly and not game.is_hanging(jelly), "a gripped jelly is not hanging")
	_steps(_seconds(game.config.depth_time))
	_check(game.state == JellyPopGame.State.PLAYING and game.depth_timer == 0.0, "the timer drains back to 0; still playing")
	_mouse_button(jelly.body.centroid, false)
	game.world.gravity = game.config.gravity


func _test_game_over() -> void:
	print("[depth: game over]")
	_fresh()
	game.world.gravity = 0.0
	_hang_at(0, 1, game.config.max_depth + 8.0)
	game.grip.add_charge(game.config.grip_charge_max)
	game.grip.duration = 60.0
	game.activate_grip()
	_steps(_seconds(game.config.depth_time))
	_check(game.state == JellyPopGame.State.GAME_OVER and game.world.paused, "game over after the depth time")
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
	_check(game.world.bodies.is_empty(), "no body remains in the world")
	_check(not game.world.grab.is_active() and game.grip_jelly() == null, "no grab")
	_check(game.score == 0 and game.combo.combo == 0 and game.merges_done == 0, "score and combo reset")
	_check(game.grip.state == JellyGrip.State.CHARGING and game.grip.charge == 0.0, "Jelly Grip charge reset")
	_check(game.state == JellyPopGame.State.PLAYING and not game.world.paused and game.depth_timer == 0.0 and game.jam_timer == 0.0, "playing again; depth and jam timers clear")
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


# --- Wall adhesion (SESSION-019 experiment) ---

## Wall-contact x of a particle centre of `body` on `side` (-1 left, +1 right), rounded
## to the 32-bit precision of Vector2 components.
func _anchor_x(body: SoftBody2D, side: int) -> float:
	var b := game.world.bounds
	var x := b.position.x + body.particle_radius if side < 0 else b.end.x - body.particle_radius
	return Vector2(x, 0.0).x


## Every pinned particle has inverse mass 0 and sits exactly on a wall-contact x;
## every other particle has its original inverse mass.
func _pins_consistent(body: SoftBody2D) -> bool:
	for i in body.particle_count:
		if game.adhesion.is_pinned(body, i):
			var x := body.positions[i].x
			if body.inv_masses[i] != 0.0 or (x != _anchor_x(body, -1) and x != _anchor_x(body, 1)):
				return false
		elif body.inv_masses[i] != game.adhesion.original_inv_mass(body, i) or body.inv_masses[i] <= 0.0:
			return false
	return true


## A jelly of `tier` thrown at the wall on `side` at mid-height (y 470).
func _throw_at_wall(tier: int, side: int) -> JellyController:
	var b := game.world.bounds
	var r := JellyTiers.get_tier(tier).radius
	var x := b.position.x + r + 6.0 if side < 0 else b.end.x - r - 6.0
	return game.spawn_jelly(tier, Vector2(x, 470), Vector2(220.0 * side, 0))


func _pinned_positions(body: SoftBody2D) -> Dictionary:
	var result := {}
	for i in body.particle_count:
		if game.adhesion.is_pinned(body, i):
			result[i] = body.positions[i]
	return result


func _pins_unmoved(body: SoftBody2D, snapshot: Dictionary) -> bool:
	for i in snapshot:
		if body.positions[i] != snapshot[i] or not game.adhesion.is_pinned(body, i):
			return false
	return true


func _overlapping(a: SoftBody2D, b: SoftBody2D) -> int:
	var n := 0
	for p in a.positions:
		if Geometry2D.is_point_in_polygon(p, b.positions):
			n += 1
	for p in b.positions:
		if Geometry2D.is_point_in_polygon(p, a.positions):
			n += 1
	return n


func _test_wall_adhesion_left_right() -> void:
	print("[wall adhesion: left and right walls]")
	for side in [-1, 1]:
		var name := "left" if side < 0 else "right"
		_fresh()
		var jelly := _throw_at_wall(1, side)
		var body := jelly.body
		var masses := body.inv_masses.duplicate()
		_steps(60)
		var pins := game.adhesion.pinned_count(body)
		_check(pins >= 2 and pins <= body.particle_count / 2, "%s: the jelly adheres (%d of %d particles pinned)" % [name, pins, body.particle_count])
		_check(_pins_consistent(body), "%s: pinned particles have inverse mass 0 and their centres sit at wall x %.3f (wall %.0f + particle radius %.3f); the others keep their mass" % [name, _anchor_x(body, side), game.world.bounds.position.x if side < 0 else game.world.bounds.end.x, body.particle_radius])
		var originals_kept := true
		for i in body.particle_count:
			originals_kept = originals_kept and game.adhesion.original_inv_mass(body, i) == masses[i]
		_check(originals_kept, "%s: the original inverse masses are recorded exactly" % name)
		var other_wall := 0
		for i in body.particle_count:
			if game.adhesion.is_pinned(body, i) and body.positions[i].x != _anchor_x(body, side):
				other_wall += 1
		_check(other_wall == 0, "%s: only that wall holds it" % name)


func _test_wall_adhesion_holds_under_gravity() -> void:
	print("[wall adhesion: no sliding]")
	for tier in [0, 3, 6]:
		_fresh()
		var jelly := _throw_at_wall(tier, 1)
		var body := jelly.body
		_steps(60)
		var pins := _pinned_positions(body)
		# A hanging jelly bobs a few px while it settles (about 6 s for small tiers,
		# measured SESSION-019; tier 6, hanging free in the open container, creeps
		# 0.075 px more until about 20 s, then stays within 0.005 px up to 120 s,
		# SESSION-020); sliding would show as a steady change afterwards.
		var y_lo := body.centroid.y
		var y_hi := y_lo
		for k in _seconds(19.0):
			_steps(1)
			y_lo = minf(y_lo, body.centroid.y)
			y_hi = maxf(y_hi, body.centroid.y)
		var y0 := body.centroid.y
		var rest_area := absf(body.rest_area)
		var min_area := INF
		var max_edge := 0.0
		for k in _seconds(10.0):
			_steps(1)
			min_area = minf(min_area, absf(body.compute_signed_area()) / rest_area)
			for e in body.particle_count:
				max_edge = maxf(max_edge, body.positions[e].distance_to(body.positions[(e + 1) % body.particle_count]) / body.edge_constraints.rest_lengths[e])
		var sag := body.centroid.y - y0
		_check(not pins.is_empty() and _pins_unmoved(body, pins), "tier %d: the %d pinned particles do not move by a single bit in 29 s" % [tier, pins.size()])
		_check(absf(sag) < 0.05, "tier %d: the jelly does not slide down (centre moved %.3f px from 20 s to 30 s; it bobbed over %.2f px while settling)" % [tier, sag, y_hi - y_lo])
		_check(min_area >= 0.96 and max_edge < 1.2, "tier %d: shape kept, no overstretch (area >= %.3f of rest, longest edge %.3f x rest)" % [tier, min_area, max_edge])
		_check(game.adhesion.pinned_count(body) == pins.size(), "tier %d: no extra pins accumulate while hanging (%d)" % [tier, game.adhesion.pinned_count(body)])


func _test_wall_adhesion_collision() -> void:
	print("[wall adhesion: collision with an attached jelly]")
	_fresh()
	var hanging := _throw_at_wall(2, -1)
	_steps(60)
	var body := hanging.body
	var pins := _pinned_positions(body)
	var before := body.positions.duplicate()
	# A different tier, so no merge: dropped on top of the hanging jelly.
	var r := JellyTiers.get_tier(3).radius
	var falling := game.spawn_jelly(3, Vector2(body.centroid.x + 12.0, body.aabb.position.y - r - 4.0), Vector2(0, 300))
	var max_dent := 0.0
	var finite := true
	var max_overlap := 0
	for k in 90:
		_steps(1)
		finite = finite and _jelly_finite(hanging) and _jelly_finite(falling)
		max_overlap = maxi(max_overlap, _overlapping(body, falling.body))
		for i in body.particle_count:
			if not pins.has(i):
				max_dent = maxf(max_dent, before[i].distance_to(body.positions[i]))
	_check(finite, "state stays finite")
	_check(_pins_unmoved(body, pins), "the attached jelly stays anchored (%d pins unmoved)" % pins.size())
	_check(max_dent > 1.0, "it still deforms under the impact (free particles moved up to %.1f px)" % max_dent)
	_check(_overlapping(body, falling.body) == 0, "no particle ends inside the other jelly (peak during impact: %d)" % max_overlap)
	_check(_pins_consistent(body) and _pins_consistent(falling.body), "pins and masses consistent on both jellies")
	_check(game.merges_done == 0 and game.jellies.size() == 2, "different tiers: no merge")


func _test_wall_adhesion_merge() -> void:
	print("[wall adhesion: merging at the wall]")
	_fresh()
	var hanging := _throw_at_wall(0, -1)
	_steps(60)
	_check(game.adhesion.pinned_count(hanging.body) > 0, "a tier-0 jelly hangs on the left wall")
	var r := JellyTiers.get_tier(0).radius
	var top := hanging.body.aabb.position.y
	game.spawn_jelly(0, Vector2(hanging.body.centroid.x + 4.0, top - r - 4.0), Vector2(0, 200))
	_check(game.adhesion.tracked_count() == 1, "one adhesion record before the merge")
	var merged_steps := -1
	for k in 60:
		_steps(1)
		if game.merges_done > 0:
			merged_steps = k
			break
	_check(merged_steps >= 0 and game.jellies.size() == 1 and game.jellies[0].tier == 1, "the two jellies merge into one tier-1 jelly (after %d steps)" % merged_steps)
	_check(game.adhesion.tracked_count() == 0, "the sources' adhesion records are dropped with them")
	var result := game.jellies[0]
	var adhered := -1
	for k in 120:
		_steps(1)
		if adhered < 0 and game.adhesion.pinned_count(result.body) > 0:
			adhered = k
	_check(adhered >= 0, "the merged jelly adheres to the wall (pinned %d steps after the merge, %d pins)" % [adhered, game.adhesion.pinned_count(result.body)])
	var pins := _pinned_positions(result.body)
	var y0 := result.body.centroid.y
	_steps(_seconds(2.0))
	_check(_pins_unmoved(result.body, pins) and absf(result.body.centroid.y - y0) < 1.0 and _pins_consistent(result.body), "and holds (centre moved %.2f px in 2 s)" % (result.body.centroid.y - y0))
	_check(game.adhesion.tracked_count() == 1, "exactly one adhesion record: the merged jelly")


func _test_wall_adhesion_floor_not_sticky() -> void:
	print("[wall adhesion: only the container walls]")
	# Resting on the floor in the middle: not sticky.
	_fresh()
	var floor_jelly := game.spawn_jelly(2, Vector2(110, 733), Vector2.ZERO)
	_steps(60)
	var full := true
	for m in floor_jelly.body.inv_masses:
		full = full and m > 0.0
	_check(game.adhesion.pinned_count(floor_jelly.body) == 0 and full, "a jelly on the floor away from the walls is not pinned")


func _test_wall_adhesion_grip() -> void:
	print("[wall adhesion: Jelly Grip]")
	_fresh()
	var jelly := _throw_at_wall(2, -1)
	var body := jelly.body
	var masses := body.inv_masses.duplicate()
	_steps(60)
	var pins_before := game.adhesion.pinned_count(body)
	_check(pins_before > 0, "an attached jelly (%d pins)" % pins_before)
	game.grip.add_charge(game.config.grip_charge_max)
	game.activate_grip()
	_mouse_button(body.centroid, true)
	_check(game.grip_jelly() == jelly and game.adhesion.is_suspended(body), "gripping it suspends its adhesion")
	_check(body.inv_masses == masses and game.adhesion.pinned_count(body) == 0, "every particle gets its original inverse mass back")
	# Drag 1: pull it off the wall, release in the open.
	var start := body.centroid
	_mouse_motion(start + Vector2(140, -20))
	var pins_while_held := 0
	for k in 40:
		_steps(1)
		pins_while_held = maxi(pins_while_held, game.adhesion.pinned_count(body))
	var gap := body.aabb.position.x - game.world.bounds.position.x
	_check(pins_while_held == 0 and gap > 20.0, "it comes off the wall while held (gap %.0f px, no pins)" % gap)
	_mouse_button(body.centroid, false)
	_check(not game.adhesion.is_suspended(body), "release resumes adhesion")
	var y_release := body.centroid.y
	_steps(20)
	var free := true
	for m in body.inv_masses:
		free = free and m > 0.0
	_check(body.centroid.y > y_release + 5.0 and free and game.adhesion.pinned_count(body) == 0, "released away from the wall it falls freely (dropped %.0f px)" % (body.centroid.y - y_release))
	# Drag 2: carry it back to the wall; it sticks again after release.
	_mouse_button(body.centroid, true)
	var regrabbed := game.grip_jelly() == jelly
	_mouse_motion(Vector2(game.world.bounds.position.x, body.centroid.y))
	var held_pins := 0
	for k in 120:
		_steps(1)
		held_pins = maxi(held_pins, game.adhesion.pinned_count(body))
	var held_gap := body.aabb.position.x - game.world.bounds.position.x
	_check(regrabbed and held_pins == 0 and held_gap < 0.5, "held against the wall: no pins while held (wall gap %.2f px)" % held_gap)
	_mouse_button(body.centroid, false)
	_steps(30)
	_check(game.adhesion.pinned_count(body) > 0 and _pins_consistent(body), "after release at the wall it adheres again (%d pins, suspended %s)" % [game.adhesion.pinned_count(body), str(game.adhesion.is_suspended(body))])
	var originals_kept := true
	for i in body.particle_count:
		originals_kept = originals_kept and game.adhesion.original_inv_mass(body, i) == masses[i]
	_check(originals_kept, "the recorded original masses are still the spawn masses (no drift through suspend and re-pin)")
	_mouse_button(Vector2(240, 300), true) # third drag: ends the ability
	_mouse_button(Vector2(240, 300), false)


func _test_wall_adhesion_restart() -> void:
	print("[wall adhesion: restart]")
	_fresh()
	_throw_at_wall(1, -1)
	_throw_at_wall(2, 1)
	_steps(60)
	_check(game.adhesion.tracked_count() == 2, "two attached jellies")
	game.restart()
	_check(game.adhesion.tracked_count() == 0, "restart clears all adhesion records")
	var jelly := game.spawn_jelly(1, Vector2(240, 300), Vector2.ZERO)
	var full := true
	for m in jelly.body.inv_masses:
		full = full and m > 0.0
	_check(full and game.adhesion.pinned_count(jelly.body) == 0, "a new jelly starts with full masses and no pins")


## Runs `scenario` from a fresh game with adhesion on and off; returns both final
## position sets of every jelly.
## The last entry is the closest any jelly came to a side wall (px), with adhesion on.
func _run_twice(scenario: Callable, steps: int) -> Array:
	var results := []
	var min_gap := INF
	for enabled in [true, false]:
		_fresh()
		game.adhesion.enabled = enabled
		scenario.call()
		for k in steps:
			_steps(1)
			if enabled:
				for jelly in game.jellies:
					var b := game.world.bounds
					min_gap = minf(min_gap, minf(jelly.body.aabb.position.x - b.position.x, b.end.x - jelly.body.aabb.end.x))
		var state := []
		for jelly in game.jellies:
			state.append(jelly.body.positions.duplicate())
		results.append(state)
	results.append(min_gap)
	game.adhesion.enabled = game.config.wall_adhesion_enabled
	return results


func _test_wall_adhesion_no_regression() -> void:
	print("[wall adhesion: no change away from the walls]")
	# Each scenario must stay clear of the side walls; then adhesion must change nothing.
	var drop := func() -> void:
		game.spawn_jelly(2, Vector2(240, 250), Vector2(0, 0))
	var runs := _run_twice(drop, 75)
	_check(runs[2] > 1.0 and runs[0] == runs[1], "a jelly falling onto the floor under the launcher: bit-identical with adhesion on and off (closest wall gap %.0f px)" % runs[2])
	var pair := func() -> void:
		# In mid-air, moving toward each other; they collide before reaching the floor.
		game.spawn_jelly(0, Vector2(200, 400), Vector2(80, 0))
		game.spawn_jelly(1, Vector2(280, 400), Vector2(-80, 0))
	runs = _run_twice(pair, 45)
	_check(runs[2] > 1.0 and runs[0] == runs[1] and runs[0].size() == 2, "two jellies colliding in mid-air: bit-identical with adhesion on and off (closest wall gap %.0f px)" % runs[2])
	var shots := func() -> void:
		for k in 3:
			game.current_tier = 0
			game.shoot(0.0)
			_steps(30)
	runs = _run_twice(shots, 60)
	_check(runs[2] > 1.0 and runs[0] == runs[1], "straight-up shots (open container): bit-identical with adhesion on and off (closest wall gap %.0f px)" % runs[2])
	_fresh()
	game.adhesion.enabled = false
	var jelly := _throw_at_wall(1, -1)
	_steps(60)
	_check(game.adhesion.pinned_count(jelly.body) == 0 and game.adhesion.tracked_count() == 0, "with the switch off nothing is pinned")
	game.adhesion.enabled = game.config.wall_adhesion_enabled

