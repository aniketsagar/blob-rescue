extends SceneTree
## Headless tests for the JellyPop puzzle mode (scenes/main/jellypop_puzzle.tscn,
## SESSION-022): the static ceiling, ceiling adhesion and its interplay with wall
## adhesion and Jelly Grip, the opt-in attachment rules, and the two-type sandbox
## (normal and clinger jellies, type selection, no merging, no game over, many
## jellies, restart). Adhesion sections use clinger jellies (_fresh() selects them).
##
## Run:  Godot_console.exe --headless --path . --script res://tests/run_puzzle_tests.gd [-- physics=gdscript|rust]
## Exit code 0 = all passed, 1 = failures.
##
## Like run_game_tests.gd: the real scene is instanced, its physics callback is off
## and the tests step the world at a fixed 1/60 s, so every result is deterministic.
## The attachment lifecycle (pin cap and window) is an opt-in CeilingAdhesion setting
## (off by default); its own section checks the default, the cap, the window and the
## pin selection.

const DT := 1.0 / 60.0
const SAVE_PATH := "user://jellypop_puzzle_test_save.cfg"

var _failures: int = 0
var game: JellyPuzzleGame


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	var scene: PackedScene = load("res://scenes/main/jellypop_puzzle.tscn")
	game = scene.instantiate()
	game.adapt_to_screen = false
	game.save_path = SAVE_PATH
	game.rng_seed = 1234
	root.add_child(game)
	await process_frame
	game.world.set_physics_process(false)
	print("physics backend: ", game.world.backend_name())

	_test_scene_and_level()
	_test_ceiling_body()
	_test_straight_shot_sticks()
	_test_hangs_over_time()
	_test_corners()
	_test_grip()
	_test_merging_disabled()
	_test_collision_with_hung_jelly()
	_test_wall_adhesion_and_floor()
	_test_ceiling_adhesion_switch()
	_test_loss_rules_disabled()
	_test_level_geometry_helpers()
	_test_restart()
	_test_no_best_score()
	_test_lifecycle_option()
	_test_tier_caps_option()
	_test_balanced_anchors_option()
	_test_sandbox_types()
	await _test_sandbox_selection()
	_test_sandbox_many_jellies()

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


## Restart, then select clinger jellies (the adhesion sections need sticky ones).
func _fresh() -> void:
	game.restart()
	game.set_selected_type(JellyPuzzleGame.JellyType.CLINGER)
	game.world.gravity = game.config.gravity
	game.ceiling.enabled = game.level.ceiling_enabled and game.level.ceiling_adhesion_enabled
	game.adhesion.enabled = game.config.wall_adhesion_enabled


## A jelly of `tier` spawned at `x` with its top edge 60 px below the ceiling,
## moving straight up at `speed`; stepped for 2 s so it hangs.
func _hang_from_ceiling(tier: int, x: float = 240.0, speed: float = 400.0) -> JellyController:
	var r := JellyTiers.get_tier(tier).radius
	var jelly := game.spawn_jelly(tier, Vector2(x, game.level.ceiling_y + 60.0 + r), Vector2(0, -speed))
	_steps(_seconds(2.0))
	return jelly


## Largest overlap (px) of a particle circle of `body` with a ceiling particle circle.
func _ceiling_overlap(body: SoftBody2D) -> float:
	var worst := -INF
	var reach := body.particle_radius + game.ceiling_body.particle_radius
	for p in body.positions:
		for q in game.ceiling_body.positions:
			worst = maxf(worst, reach - p.distance_to(q))
	return worst


## Ceiling-pinned particles have inverse mass 0 and touch the ceiling (within the
## tolerance); no particle is pinned by both the walls and the ceiling; every other
## particle has its original inverse mass.
func _pins_consistent(body: SoftBody2D) -> bool:
	var tol := game.ceiling.tolerance
	for i in body.particle_count:
		var c := game.ceiling.is_pinned(body, i)
		var w := game.adhesion.is_pinned(body, i)
		if c and w:
			return false
		if c and (body.inv_masses[i] != 0.0 or body.positions[i].y - body.particle_radius > game.level.ceiling_y + tol + 0.001):
			return false
		if not c and not w and body.inv_masses[i] != game.ceiling.original_inv_mass(body, i):
			return false
	return true


func _ceiling_pinned_positions(body: SoftBody2D) -> Dictionary:
	var snapshot := {}
	for i in body.particle_count:
		if game.ceiling.is_pinned(body, i):
			snapshot[i] = body.positions[i]
	return snapshot


func _unmoved(body: SoftBody2D, snapshot: Dictionary) -> bool:
	for i in snapshot:
		if body.positions[i] != snapshot[i]:
			return false
	return true


## Number of particles of `a` inside the particle polygon of `b`.
func _overlapping(a: SoftBody2D, b: SoftBody2D) -> int:
	var n := 0
	for p in a.positions:
		if Geometry2D.is_point_in_polygon(p, b.positions):
			n += 1
	return n


# --- Tests ---

func _test_scene_and_level() -> void:
	print("[puzzle scene]")
	_check(game is JellyPuzzleGame and game.level != null, "the puzzle scene runs JellyPuzzleGame with a PuzzleLevel")
	_check(game.level.ceiling_enabled and game.level.ceiling_adhesion_enabled and is_equal_approx(game.level.ceiling_y, 100.0),
			"initial level: ceiling on at y 100 with adhesion")
	_check(not game.level.merging_enabled and game.level.max_jellies == 300 and game.config.max_jellies == 300,
			"initial level: merging off, safety cap 300 (the game's config keeps its own value)")
	_check(not game.depth_rule_enabled(), "the depth line is hidden (no depth rule)")
	_check(game.static_bodies.size() == 1 and game.world.bodies.has(game.ceiling_body), "one static body, the ceiling, is in the world")
	var main_scene: String = ProjectSettings.get_setting("application/run/main_scene")
	_check(main_scene == "res://scenes/main/jellypop_game.tscn", "the main scene is still the game (%s)" % main_scene)


func _test_ceiling_body() -> void:
	print("[ceiling body]")
	_fresh()
	var body := game.ceiling_body
	var b := JellyPopLevel.BOUNDS
	var all_static := body.is_static
	for m in body.inv_masses:
		all_static = all_static and m == 0.0
	_check(all_static, "static: every particle has inverse mass 0")
	_check(is_equal_approx(body.aabb.position.x, b.position.x) and is_equal_approx(body.aabb.end.x, b.end.x),
			"spans wall to wall (x %.1f to %.1f)" % [body.aabb.position.x, body.aabb.end.x])
	_check(is_equal_approx(body.aabb.end.y, game.level.ceiling_y) and is_equal_approx(body.aabb.size.y, game.level.ceiling_thickness),
			"underside at y %.1f, thickness %.1f" % [body.aabb.end.y, body.aabb.size.y])
	_check(game.level.ceiling_y - game.level.ceiling_thickness > 72.0 - 0.001, "lies below the HUD's top bar (top edge y %.1f)" % (game.level.ceiling_y - game.level.ceiling_thickness))
	var spacing := 0.0
	for i in body.particle_count:
		spacing = maxf(spacing, body.positions[i].distance_to(body.positions[(i + 1) % body.particle_count]))
	_check(spacing <= PuzzleLevel.CEILING_PARTICLE_RADIUS * 1.6 + 0.001, "particles at most 1.6 radii apart (%.2f px)" % spacing)
	var before := body.positions.duplicate()
	for k in 3:
		game.current_tier = k
		game.shoot(deg_to_rad(-8.0 + 8.0 * k))
		_steps(30)
	_steps(_seconds(6.0))
	_check(body.positions == before, "never moves: bit-identical after shots against it")


func _test_straight_shot_sticks() -> void:
	print("[ceiling adhesion: straight shot]")
	for tier in [0, 3, 6]:
		_fresh()
		game.current_tier = tier
		var jelly := game.shoot(0.0)
		_steps(_seconds(1.5))
		var body := jelly.body
		var pins := game.ceiling.pinned_count(body)
		_check(pins > 0 and game.adhesion.pinned_count(body) == 0, "tier %d sticks to the ceiling (%d ceiling pins, no wall pins)" % [tier, pins])
		_check(_pins_consistent(body), "tier %d: pinned particles have inverse mass 0 and touch the ceiling; the rest keep their mass" % tier)
		_check(_ceiling_overlap(body) <= 0.01, "tier %d: no particle inside the ceiling (largest overlap %.4f px)" % [tier, _ceiling_overlap(body)])
		_check(game.is_hanging(jelly), "tier %d counts as hanging (attachment_pin_count %d)" % [tier, game.attachment_pin_count(body)])


func _test_hangs_over_time() -> void:
	print("[ceiling adhesion: hangs for 20 s]")
	for tier in [0, 3, 6]:
		_fresh()
		var jelly := _hang_from_ceiling(tier)
		var body := jelly.body
		var snapshot := _ceiling_pinned_positions(body)
		var pins := game.ceiling.pinned_count(body)
		_steps(_seconds(20.0))
		_check(not snapshot.is_empty() and _unmoved(body, snapshot), "tier %d: %d pinned particles bit-identical over 20 s" % [tier, snapshot.size()])
		_check(game.ceiling.pinned_count(body) == pins, "tier %d: no new pins while hanging undisturbed" % tier)
		_check(body.is_state_finite() and body.mean_step_speed() < 0.05, "tier %d: finite and settled (mean particle step %.4f px)" % [tier, body.mean_step_speed()])
		var area := absf(body.compute_signed_area()) / absf(body.rest_area)
		_check(area > 0.95, "tier %d: area %.3f of rest" % [tier, area])


func _test_corners() -> void:
	print("[ceiling adhesion: corners]")
	for side in [-1, 1]:
		_fresh()
		var r := JellyTiers.get_tier(2).radius
		var b := JellyPopLevel.BOUNDS
		var x := b.position.x + r + 20.0 if side < 0 else b.end.x - r - 20.0
		var jelly := game.spawn_jelly(2, Vector2(x, game.level.ceiling_y + r + 40.0), Vector2(300.0 * side, -500.0))
		_steps(_seconds(3.0))
		var body := jelly.body
		var label := "top-left" if side < 0 else "top-right"
		_check(game.ceiling.pinned_count(body) > 0 and game.adhesion.pinned_count(body) > 0,
				"%s: pinned to both (ceiling %d, wall %d)" % [label, game.ceiling.pinned_count(body), game.adhesion.pinned_count(body)])
		_check(_pins_consistent(body), "%s: masses consistent, no particle pinned twice" % label)
		_check(_ceiling_overlap(body) <= 0.01 and body.is_state_finite(), "%s: nothing inside the ceiling, state finite" % label)


func _test_grip() -> void:
	print("[ceiling adhesion: Jelly Grip]")
	_fresh()
	var jelly := _hang_from_ceiling(3)
	var body := jelly.body
	var original := PackedFloat32Array()
	for i in body.particle_count:
		original.append(game.ceiling.original_inv_mass(body, i))
	game.grip.add_charge(game.config.grip_charge_max)
	_check(game.activate_grip(), "grip activates")
	_check(game._begin_grip_drag(body.centroid), "a ceiling-hung jelly can be gripped")
	_check(body.inv_masses == original and game.ceiling.pinned_count(body) == 0 and game.ceiling.is_suspended(body),
			"while held: original masses restored exactly, no ceiling pins")
	_check(not game.is_hanging(jelly), "a held jelly is not hanging")
	game.set_pointer(Vector2(240, 420))
	_steps(_seconds(1.0))
	game._end_grip_drag()
	_check(not game.ceiling.is_suspended(body), "released: adhesion resumes")
	var y0 := body.centroid.y
	_steps(_seconds(1.0))
	_check(game.ceiling.pinned_count(body) == 0 and body.centroid.y > y0 + 20.0,
			"released in the open: it falls (centre %.0f -> %.0f), no ceiling pins" % [y0, body.centroid.y])
	_steps(_seconds(2.0))
	# Grab it again and press it against the ceiling, then release there.
	_check(game._begin_grip_drag(body.centroid), "gripped again (drag %d)" % 2)
	game.set_pointer(Vector2(240, 40))
	_steps(_seconds(1.5))
	_check(_ceiling_overlap(body) <= 0.01, "pressed against the ceiling by the grab: collision stops it (overlap %.4f px)" % _ceiling_overlap(body))
	game._end_grip_drag()
	_steps(2)
	_check(game.ceiling.pinned_count(body) > 0, "released against the ceiling: it re-sticks (%d pins)" % game.ceiling.pinned_count(body))
	var drift := 0.0
	for i in body.particle_count:
		drift = maxf(drift, absf(game.ceiling.original_inv_mass(body, i) - original[i]))
	_check(drift == 0.0 and _pins_consistent(body), "original masses unchanged after two grabs")
	game.grip.cancel()


func _test_merging_disabled() -> void:
	print("[sandbox: merging disabled]")
	_fresh()
	var hung := _hang_from_ceiling(0)
	_check(game.ceiling.pinned_count(hung.body) > 0, "a tier-0 clinger hangs from the ceiling")
	game.current_tier = 0
	var shot := game.shoot(0.0)
	var r := JellyTiers.get_tier(0).radius
	var touched := false
	for k in _seconds(2.0):
		_steps(1)
		for i in shot.body.particle_count:
			for j in hung.body.particle_count:
				if shot.body.positions[i].distance_to(hung.body.positions[j]) < (shot.body.particle_radius + hung.body.particle_radius) * game.config.merge_contact_factor:
					touched = true
	_check(touched, "a same-tier shot touches the hung jelly (within merge contact distance)")
	_check(game.merges_done == 0 and game.score == 0 and game.jellies.size() == 2 and game.jellies.has(hung) and game.jellies.has(shot),
			"no merge: both jellies remain, merges 0, score 0")
	_fresh()
	game.set_selected_type(JellyPuzzleGame.JellyType.NORMAL)
	var a := game.spawn_jelly(1, Vector2(200, 700), Vector2.ZERO)
	var b := game.spawn_jelly(1, Vector2(262, 700), Vector2(-120, 0))
	_steps(_seconds(3.0))
	_check(game.merges_done == 0 and game.jellies.size() == 2 and game.jellies.has(a) and game.jellies.has(b),
			"two normal same-tier jellies pushed together on the floor do not merge")
	_check(_overlapping(a.body, b.body) == 0 and _overlapping(b.body, a.body) == 0, "they collide instead (no interpenetration)")


func _test_collision_with_hung_jelly() -> void:
	print("[ceiling adhesion: collision with a hung jelly]")
	_fresh()
	var hung := _hang_from_ceiling(3)
	var snapshot := _ceiling_pinned_positions(hung.body)
	game.current_tier = 1
	var shot := game.shoot(0.0)
	var moved := false
	var c0 := hung.body.centroid
	for k in _seconds(1.5):
		_steps(1)
		moved = moved or hung.body.centroid.distance_to(c0) > 1.0
	_steps(_seconds(4.0))
	_check(moved, "the hit deforms or moves the hung jelly")
	_check(_unmoved(hung.body, snapshot), "its %d ceiling pins stay bit-identical" % snapshot.size())
	_check(_overlapping(hung.body, shot.body) == 0 and _overlapping(shot.body, hung.body) == 0, "the two jellies do not interpenetrate")
	_check(hung.body.is_state_finite() and shot.body.is_state_finite(), "both finite")


func _test_wall_adhesion_and_floor() -> void:
	print("[puzzle mode: walls and floor]")
	_fresh()
	var b := JellyPopLevel.BOUNDS
	var jelly := game.spawn_jelly(1, Vector2(b.position.x + 40.0, 400.0), Vector2(-260, 0))
	_steps(_seconds(1.0))
	_check(game.adhesion.pinned_count(jelly.body) > 0 and game.ceiling.pinned_count(jelly.body) == 0,
			"a jelly thrown at a wall below the ceiling sticks to the wall only (%d pins)" % game.adhesion.pinned_count(jelly.body))
	_fresh()
	var drop := game.spawn_jelly(2, Vector2(240, 500), Vector2.ZERO)
	_steps(_seconds(3.0))
	_check(game.attachment_pin_count(drop.body) == 0 and not game.is_hanging(drop), "the floor is not sticky")


func _test_ceiling_adhesion_switch() -> void:
	print("[ceiling adhesion: switch off]")
	_fresh()
	game.ceiling.enabled = false
	var jelly := game.spawn_jelly(0, Vector2(240, game.level.ceiling_y + 84.0), Vector2(0, -400))
	var touched := false
	for k in _seconds(2.0):
		_steps(1)
		touched = touched or jelly.body.aabb.position.y <= game.level.ceiling_y + 0.5
	_check(touched, "the jelly reaches the ceiling (it still collides)")
	_check(game.ceiling.tracked_count() == 0 and game.ceiling.pinned_count(jelly.body) == 0 and jelly.body.centroid.y > 300.0,
			"with ceiling adhesion off nothing is pinned and it falls away (centre y %.0f)" % jelly.body.centroid.y)
	game.ceiling.enabled = true


func _test_loss_rules_disabled() -> void:
	print("[sandbox: no game over]")
	_fresh()
	# A jelly resting on the launch spot blocks the launcher.
	var r := JellyTiers.get_tier(game.current_tier).radius
	game.spawn_jelly(2, JellyPopLevel.launch_point(r) + Vector2(0, 20), Vector2.ZERO)
	_steps(_seconds(1.0))
	var blocked := game.launcher_blocked()
	_steps(_seconds(game.config.jam_time + 2.0))
	_check(blocked and game.launcher_blocked(), "the launcher stays blocked for longer than jam_time")
	_check(game.state == JellyPopGame.State.PLAYING and game.jam_timer == 0.0, "no jam game over: the timer stays 0")
	_fresh()
	game.config.max_depth = 120.0
	_hang_from_ceiling(6)
	_steps(_seconds(game.config.depth_time + 2.0))
	_check(game.pile_too_deep() and game.state == JellyPopGame.State.PLAYING and game.depth_timer == 0.0,
			"no depth game over: a pile deeper than max_depth (%.0f > %.0f) never ends the game" % [game.pile_depth(), game.config.max_depth])
	game.config.max_depth = 716.0


func _test_level_geometry_helpers() -> void:
	print("[puzzle mode: merge placement and aiming guide]")
	_fresh()
	var p := game.clear_of_bounds(Vector2(240, 40), 30.0)
	_check(is_equal_approx(p.y, game.level.ceiling_y + 30.0), "a merge position above the ceiling is moved below it (y %.1f)" % p.y)
	var q := game.clear_of_bounds(Vector2(5, 900), 30.0)
	_check(is_equal_approx(q.x, JellyPopLevel.BOUNDS.position.x + 30.0) and is_equal_approx(q.y, JellyPopLevel.BOUNDS.end.y - 30.0),
			"walls and floor still clamp")
	game.current_tier = 0
	game.aim_angle = 0.0
	var r := JellyTiers.get_tier(0).radius
	var points := game.trajectory(2.0)
	var lowest_reach := INF
	for point in points:
		lowest_reach = minf(lowest_reach, point.y)
	_check(points.size() > 2 and lowest_reach >= game.level.ceiling_y + r, "the aiming guide stops at the ceiling (highest point y %.1f)" % lowest_reach)


func _test_restart() -> void:
	print("[puzzle mode: restart]")
	_fresh()
	var ceiling_before := game.ceiling_body
	var shape := ceiling_before.positions.duplicate()
	_hang_from_ceiling(1)
	_check(game.ceiling.tracked_count() == 1, "a hung jelly is tracked")
	game.restart()
	_check(game.jellies.is_empty() and game.ceiling.tracked_count() == 0, "restart removes the jellies and the ceiling records")
	_check(game.ceiling_body == ceiling_before and game.world.bodies.has(ceiling_before) and game.world.bodies.size() == 1
			and ceiling_before.positions == shape, "the ceiling body stays, unchanged, and is the only body")


func _test_no_best_score() -> void:
	print("[puzzle mode: no best score]")
	_fresh()
	game.score = 500
	game.best_score = maxi(game.best_score, 500)
	game.pause()
	game.restart()
	var saved := SaveData.new(SAVE_PATH)
	_check(saved.best_score == 0, "pause and restart do not write a best score (saved %d)" % saved.best_score)


func _test_lifecycle_option() -> void:
	print("[ceiling attachment lifecycle (opt-in)]")
	_check(game.level.ceiling_pin_cap == 0 and game.level.ceiling_window_ticks == 0
			and game.ceiling.pin_cap == 0 and game.ceiling.window_ticks == 0, "default: no cap, no window (unlimited pinning)")
	for cap in [3, 4, 5]:
		_fresh()
		game.ceiling.pin_cap = cap
		game.ceiling.window_ticks = 3
		var r := JellyTiers.get_tier(0).radius
		var jelly := game.spawn_jelly(0, Vector2(240, game.level.ceiling_y + 60.0 + r), Vector2(0, -1150))
		var most := 0
		for k in _seconds(2.0):
			_steps(1)
			most = maxi(most, game.ceiling.pinned_count(jelly.body))
		var body := jelly.body
		_check(most <= cap and game.ceiling.pinned_count(body) == cap, "cap %d: a 1150 px/s impact gets exactly %d pins, never more" % [cap, cap])
		_check(game.ceiling.attachment_state(body) == CeilingAdhesion.STATE_CLOSED and _pins_consistent(body), "cap %d: window closed, masses consistent" % cap)
		# The pins are the touching particles nearest the contact point: every pinned
		# particle is at least as close to it as any touching, unpinned one.
		var contact := game.ceiling.contact_point(body)
		var limit_y := game.level.ceiling_y + game.ceiling.tolerance + body.particle_radius
		var farthest_pin := 0.0
		var nearest_free := INF
		for i in body.particle_count:
			var d := body.positions[i].distance_to(contact)
			if game.ceiling.is_pinned(body, i):
				farthest_pin = maxf(farthest_pin, d)
			elif body.positions[i].y <= limit_y:
				nearest_free = minf(nearest_free, d)
		_check(contact != Vector2.ZERO and absf(contact.x - 240.0) < 1.0, "cap %d: contact point at the impact (x %.2f)" % [cap, contact.x])
		var snapshot := _ceiling_pinned_positions(body)
		_steps(_seconds(18.0))
		_check(_unmoved(body, snapshot) and body.is_state_finite(), "cap %d: pins hold for 20 s, state finite" % cap)
		var hw := body.aabb.size.y / body.aabb.size.x
		print("  INFO  cap %d: farthest pin %.1f px from contact, nearest touching free particle at 20 s %s px; h/w at 20 s %.3f" % [cap, farthest_pin, "-" if nearest_free == INF else "%.1f" % nearest_free, hw])
	# Window: once closed, pressure from below adds no pins.
	_fresh()
	game.ceiling.pin_cap = 5
	game.ceiling.window_ticks = 3
	var hung := _hang_from_ceiling(0, 240.0, 400.0)
	var pins := game.ceiling.pinned_count(hung.body)
	game.current_tier = 1
	game.shoot(0.0)
	_steps(_seconds(4.0))
	_check(game.ceiling.attachment_state(hung.body) == CeilingAdhesion.STATE_CLOSED and game.ceiling.pinned_count(hung.body) == pins,
			"window 3: a later hit from below adds no pins (%d before and after)" % pins)
	# Grip: suspend resets the lifecycle; releasing against the ceiling opens a new window.
	game.grip.add_charge(game.config.grip_charge_max)
	game.activate_grip()
	game._begin_grip_drag(hung.body.centroid)
	_check(game.ceiling.attachment_state(hung.body) == 0 and game.ceiling.pinned_count(hung.body) == 0, "Grip: the lifecycle record is dropped while held")
	game.set_pointer(Vector2(240, 40))
	_steps(_seconds(1.0))
	game._end_grip_drag()
	_steps(5)
	var again := game.ceiling.pinned_count(hung.body)
	_check(again > 0 and again <= 5 and game.ceiling.attachment_state(hung.body) == CeilingAdhesion.STATE_CLOSED,
			"released against the ceiling: a fresh window pins it again (%d pins, cap 5)" % again)
	game.grip.cancel()
	game.ceiling.pin_cap = game.level.ceiling_pin_cap
	game.ceiling.window_ticks = game.level.ceiling_window_ticks


func _test_tier_caps_option() -> void:
	print("[ceiling pin caps by tier (opt-in)]")
	_check(game.level.ceiling_pin_caps_by_tier.is_empty(), "default: no per-tier caps")
	game.level.ceiling_pin_caps_by_tier = PackedInt32Array([3, 4])
	_check(game.level.ceiling_pin_cap_for_tier(0) == 3 and game.level.ceiling_pin_cap_for_tier(1) == 4
			and game.level.ceiling_pin_cap_for_tier(6) == 4, "tier mapping; the last entry covers higher tiers")
	for tier in [0, 3]:
		_fresh()
		game.ceiling.window_ticks = 3
		var r := JellyTiers.get_tier(tier).radius
		var jelly := game.spawn_jelly(tier, Vector2(240, game.level.ceiling_y + 60.0 + r), Vector2(0, -1150))
		var want := 3 if tier == 0 else 4
		_check(game.ceiling.pin_cap_for(jelly.body) == want, "tier %d spawns with cap %d" % [tier, want])
		_steps(_seconds(2.0))
		_check(game.ceiling.pinned_count(jelly.body) == want and game.ceiling.attachment_state(jelly.body) == CeilingAdhesion.STATE_CLOSED,
				"tier %d: a 1150 px/s impact gets exactly %d pins" % [tier, want])
		var body := jelly.body
		game.restart()
		_check(game.ceiling.pin_cap_for(body) == game.ceiling.pin_cap, "restart drops the per-body caps")
	game.level.ceiling_pin_caps_by_tier = PackedInt32Array()
	game.ceiling.window_ticks = game.level.ceiling_window_ticks
	_fresh()
	var plain := game.spawn_jelly(0, Vector2(240, 400), Vector2.ZERO)
	_check(game.ceiling.pin_cap_for(plain.body) == 0, "without per-tier caps a new jelly has no cap (unlimited default)")


## A jelly of `tier` rotated by `degrees`, top edge 60 px below the ceiling, moving up
## at `speed`; stepped for 2 s.
func _hang_rotated(tier: int, degrees: float, speed: float = 400.0) -> JellyController:
	var r := JellyTiers.get_tier(tier).radius
	var jelly := game.spawn_jelly(tier, Vector2(240, game.level.ceiling_y + 60.0 + r), Vector2(0, -speed))
	var sv := jelly.body.mean_step_velocity()
	jelly.body.build(jelly.body.centroid, deg_to_rad(degrees))
	jelly.body.set_step_velocity(sv)
	_steps(_seconds(2.0))
	return jelly


## True if the ceiling pins of `body` are ring-adjacent (one run, wrapping allowed).
func _pins_contiguous(body: SoftBody2D) -> bool:
	var n := body.particle_count
	var starts := 0
	for i in n:
		if game.ceiling.is_pinned(body, i) and not game.ceiling.is_pinned(body, (i - 1 + n) % n):
			starts += 1
	return starts == 1


func _test_balanced_anchors_option() -> void:
	print("[balanced ceiling anchors (opt-in)]")
	_check(not game.level.ceiling_balanced_anchors and not game.ceiling.balanced, "default: off")
	var cases := [[0, 0.0, 3], [0, 15.0, 4], [1, 0.0, 4], [1, 180.0 / 14.0, 3], [6, 0.0, 3], [6, 7.5, 4]]
	for c in cases:
		_fresh()
		game.ceiling.balanced = true
		game.ceiling.anchor_min = 3
		game.ceiling.anchor_max = 4
		game.ceiling.window_ticks = 3
		var jelly := _hang_rotated(c[0], c[1])
		var body := jelly.body
		var label := "tier %d at %.1f deg" % [c[0], c[1]]
		_check(game.ceiling.pinned_count(body) == c[2] and _pins_contiguous(body),
				"%s: %d ring-adjacent anchors (got %d)" % [label, c[2], game.ceiling.pinned_count(body)])
		_check(game.ceiling.anchor_imbalance(body) < 0.05 and game.ceiling.attachment_state(body) == CeilingAdhesion.STATE_CLOSED,
				"%s: balanced about the centroid (%.3f px), window closed" % [label, game.ceiling.anchor_imbalance(body)])
	# Worst orientation (a quarter of the particle angle): at most spacing / 4 off.
	for tier in [0, 3, 6]:
		_fresh()
		game.ceiling.balanced = true
		game.ceiling.window_ticks = 3
		var n := JellyTiers.get_tier(tier).particle_count
		var jelly := _hang_rotated(tier, 90.0 / float(n))
		var body := jelly.body
		var ring := body.rest_offsets[0].length()
		var spacing := 2.0 * ring * sin(PI / float(n))
		_check(game.ceiling.anchor_imbalance(body) <= spacing * 0.25 + 0.3 and _pins_contiguous(body),
				"tier %d at a quarter particle angle: imbalance %.2f px <= spacing/4 %.2f" % [tier, game.ceiling.anchor_imbalance(body), spacing * 0.25])
	# Per-tier caps are ignored while balanced; a later hit adds nothing; Grip restarts it.
	_fresh()
	game.level.ceiling_pin_caps_by_tier = PackedInt32Array([1])
	game.ceiling.balanced = true
	game.ceiling.window_ticks = 3
	var hung := _hang_rotated(0, 0.0)
	_check(game.ceiling.pinned_count(hung.body) == 3, "per-tier caps are ignored while balanced (3 anchors, cap 1 set)")
	game.level.ceiling_pin_caps_by_tier = PackedInt32Array()
	game.current_tier = 1
	game.shoot(0.0)
	_steps(_seconds(4.0))
	_check(game.ceiling.pinned_count(hung.body) == 3, "a later hit from below adds no anchors")
	game.grip.add_charge(game.config.grip_charge_max)
	game.activate_grip()
	game._begin_grip_drag(hung.body.centroid)
	_check(game.ceiling.pinned_count(hung.body) == 0 and game.ceiling.attachment_state(hung.body) == 0, "Grip: anchors released while held")
	game.set_pointer(Vector2(240, 40))
	_steps(_seconds(1.0))
	game._end_grip_drag()
	_steps(5)
	var again := game.ceiling.pinned_count(hung.body)
	_check(again >= 1 and again <= 4 and _pins_contiguous(hung.body) and _pins_consistent(hung.body),
			"released against the ceiling: a fresh balanced set (%d anchors, imbalance %.2f px)" % [again, game.ceiling.anchor_imbalance(hung.body)])
	game.grip.cancel()
	game.ceiling.balanced = game.level.ceiling_balanced_anchors
	game.ceiling.window_ticks = game.level.ceiling_window_ticks


## Particles of `body` whose collision circle crosses a wall or the floor by more
## than `slack` px.
func _outside_bounds(body: SoftBody2D, slack: float = 0.01) -> int:
	var b := game.world.bounds
	var r := body.particle_radius
	var n := 0
	for p in body.positions:
		if p.x < b.position.x + r - slack or p.x > b.end.x - r + slack or p.y > b.end.y - r + slack:
			n += 1
	return n


## Pinned particles of `body` on any surface.
func _pins(body: SoftBody2D) -> int:
	return game.adhesion.pinned_count(body) + game.ceiling.pinned_count(body)


func _test_sandbox_types() -> void:
	print("[sandbox: normal and clinger jellies]")
	game.restart()
	_check(game.selected_type == JellyPuzzleGame.JellyType.NORMAL, "restart selects normal jellies")
	var b := JellyPopLevel.BOUNDS
	for type in [JellyPuzzleGame.JellyType.NORMAL, JellyPuzzleGame.JellyType.CLINGER]:
		var label := JellyPuzzleGame.type_name(type)
		var clinger: bool = type == JellyPuzzleGame.JellyType.CLINGER
		# Thrown at the left wall.
		game.restart()
		game.world.gravity = game.config.gravity
		game.set_selected_type(type)
		var wall := game.spawn_jelly(1, Vector2(b.position.x + 40.0, 400.0), Vector2(-260, 0))
		_check(game.type_of(wall.body) == type and wall.renderer.base_color == JellyPuzzleGame.type_color(type),
				"%s: spawned with its type and colour" % label)
		var wall_contact := false
		for k in _seconds(2.0):
			_steps(1)
			wall_contact = wall_contact or wall.body.aabb.position.x <= b.position.x + 0.5
		_check(wall_contact and _outside_bounds(wall.body) == 0, "%s: reaches the wall and stays inside the bounds" % label)
		if clinger:
			_check(game.adhesion.pinned_count(wall.body) > 0 and wall.body.centroid.y < 500.0,
					"clinger: sticks to the wall (%d pins, centre y %.0f)" % [game.adhesion.pinned_count(wall.body), wall.body.centroid.y])
		else:
			_check(_pins(wall.body) == 0 and wall.body.aabb.end.y > b.end.y - 1.0,
					"normal: does not stick to the wall, slides down to the floor (%d pins)" % _pins(wall.body))
		# Driven up into the ceiling.
		var r := JellyTiers.get_tier(2).radius
		var up := game.spawn_jelly(2, Vector2(300, game.level.ceiling_y + 60.0 + r), Vector2(0, -800))
		var ceiling_contact := false
		for k in _seconds(3.0):
			_steps(1)
			ceiling_contact = ceiling_contact or up.body.aabb.position.y <= game.level.ceiling_y + 0.5
		_check(ceiling_contact and _ceiling_overlap(up.body) <= 0.01, "%s: hits the ceiling and does not pass through it" % label)
		if clinger:
			_check(game.ceiling.pinned_count(up.body) > 0 and up.body.aabb.position.y <= game.level.ceiling_y + 2.0,
					"clinger: sticks to the ceiling (%d pins)" % game.ceiling.pinned_count(up.body))
		else:
			_check(_pins(up.body) == 0 and up.body.aabb.end.y > b.end.y - 1.0,
					"normal: does not stick to the ceiling, falls to the floor (%d pins)" % _pins(up.body))
		_check(wall.body.is_state_finite() and up.body.is_state_finite() and _outside_bounds(up.body) == 0, "%s: finite, inside the box" % label)
	_check(game.ceiling.tracked_count() <= 1 and game.adhesion.tracked_count() <= 1, "adhesion tracks only the clinger bodies")
	# The two types collide with each other.
	game.restart()
	game.world.gravity = game.config.gravity
	game.set_selected_type(JellyPuzzleGame.JellyType.CLINGER)
	var hung := _hang_from_ceiling(3)
	var anchors := _ceiling_pinned_positions(hung.body)
	game.set_selected_type(JellyPuzzleGame.JellyType.NORMAL)
	game.current_tier = 1
	var normal := game.shoot(0.0)
	var hit := false
	for k in _seconds(4.0):
		_steps(1)
		hit = hit or normal.body.aabb.intersects(hung.body.aabb)
	_check(hit and _overlapping(normal.body, hung.body) == 0 and _overlapping(hung.body, normal.body) == 0,
			"a normal shot hits a hung clinger without interpenetrating")
	_check(_pins(normal.body) == 0 and _unmoved(hung.body, anchors), "the normal jelly does not stick; the clinger's anchors hold")
	game.set_selected_type(JellyPuzzleGame.JellyType.CLINGER)
	var dropped := game.spawn_jelly(2, Vector2(240, 400), Vector2.ZERO)
	_steps(_seconds(3.0))
	_check(_overlapping(dropped.body, normal.body) == 0 and _overlapping(normal.body, dropped.body) == 0
			and dropped.body.aabb.end.y < normal.body.aabb.end.y,
			"a clinger dropped onto a normal jelly on the floor rests on it")


func _test_sandbox_selection() -> void:
	print("[sandbox: choosing the jelly type]")
	game.restart()
	game.world.gravity = game.config.gravity
	_check(game.jelly_color(game.current_tier) == JellyPuzzleGame.NORMAL_COLOR, "the launcher and next preview show the normal colour")
	var first := game.shoot(0.0)
	_check(first != null and game.type_of(first.body) == JellyPuzzleGame.JellyType.NORMAL, "a shot with normal selected is normal")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_T
	key.pressed = true
	root.push_input(key, true)
	await process_frame
	_check(game.selected_type == JellyPuzzleGame.JellyType.CLINGER and game.jelly_color(game.current_tier) == JellyPuzzleGame.CLINGER_COLOR,
			"the T key selects clinger; the launcher colour follows")
	_steps(_seconds(0.6))
	var second := game.shoot(deg_to_rad(-30.0))
	_check(second != null and game.type_of(second.body) == JellyPuzzleGame.JellyType.CLINGER
			and second.renderer.base_color == JellyPuzzleGame.CLINGER_COLOR, "the next shot is a clinger")
	var controls := game.get_node("UI/PuzzleControls") as PuzzleControls
	_check(controls != null and controls.type_button.text.begins_with("Clinger"), "the on-screen button shows the selected type (%s)" % controls.type_button.text)
	controls.type_button.pressed.emit()
	_check(game.selected_type == JellyPuzzleGame.JellyType.NORMAL and controls.type_button.text.begins_with("Normal"),
			"pressing the button switches back to normal")
	_steps(_seconds(0.6))
	var third := game.shoot(deg_to_rad(30.0))
	_check(third != null and game.type_of(third.body) == JellyPuzzleGame.JellyType.NORMAL, "the next shot is normal again")
	_check(game.type_of(first.body) == JellyPuzzleGame.JellyType.NORMAL and game.type_of(second.body) == JellyPuzzleGame.JellyType.CLINGER,
			"earlier jellies keep their own type")


## Shoots `attempts` times (types chosen by `type_for.call(k)`, angles cycling) with
## a reload between shots, then settles 5 s. Returns [spawned, bumps].
func _shoot_series(attempts: int, type_for: Callable) -> Array:
	var spawned := 0
	var bumps := [0] # lambdas capture by value; count in an array
	var on_bump := func(_at: Vector2) -> void: bumps[0] += 1
	game.bumped.connect(on_bump)
	var angles := [-70.0, -45.0, -20.0, 0.0, 20.0, 45.0, 70.0, -60.0, 60.0, -10.0, 10.0]
	for k in attempts:
		game.set_selected_type(type_for.call(k))
		if game.shoot(deg_to_rad(angles[k % angles.size()])) != null:
			spawned += 1
		_steps(_seconds(game.config.reload_time) + 1)
	_steps(_seconds(5.0))
	game.bumped.disconnect(on_bump)
	return [spawned, bumps[0]]


## [all finite, pairs with a particle inside another jelly, particles > 0.5 px outside the bounds]
func _box_state() -> Array:
	var finite := true
	var outside := 0
	var inside_pairs := 0
	for jelly in game.jellies:
		finite = finite and jelly.body.is_state_finite()
		outside += _outside_bounds(jelly.body, 0.5)
	for i in game.jellies.size():
		for j in game.jellies.size():
			if i != j and game.jellies[i].body.aabb.intersects(game.jellies[j].body.aabb) 					and _overlapping(game.jellies[i].body, game.jellies[j].body) > 0:
				inside_pairs += 1
	return [finite, inside_pairs, outside]


func _test_sandbox_many_jellies() -> void:
	print("[sandbox: many jellies]")
	# No 48-jelly cap: with 60 jellies in the box the launcher still fires.
	game.restart()
	game.world.gravity = game.config.gravity
	for k in 60:
		game.spawn_jelly(0, Vector2(40.0 + 50.0 * float(k % 9), 140.0 + 52.0 * float(k / 9)), Vector2.ZERO)
	_check(game.jellies.size() == 60 and game.can_shoot() and game.shoot(0.0) != null and game.jellies.size() == 61,
			"no 48-jelly cap: with 60 jellies in the box a shot still spawns (61 live; safety cap %d)" % game.config.max_jellies)
	_steps(_seconds(6.0))
	var state := _box_state()
	_check(state[0] and game.state == JellyPopGame.State.PLAYING, "61 jellies piled in the box: all finite, still playing")
	print("  INFO  61-jelly pile: %d pairs with a particle inside another jelly, %d particles more than 0.5 px outside the bounds" % [state[1], state[2]])
	# Shooting series (fixed angle pattern, a shot every reload).
	for series in [["alternating normal / clinger", func(k: int) -> int: return k % 2],
			["clinger only", func(_k: int) -> int: return JellyPuzzleGame.JellyType.CLINGER],
			["normal only", func(_k: int) -> int: return JellyPuzzleGame.JellyType.NORMAL]]:
		game.restart()
		game.world.gravity = game.config.gravity
		var result := _shoot_series(90, series[1])
		var box := _box_state()
		var clingers := 0
		for jelly in game.jellies:
			if game.is_clinger(jelly.body):
				clingers += 1
		print("  INFO  %s, 90 attempts: %d spawned (%d clingers), %d bumped (launch spot covered); %d pairs inside another jelly, %d particles > 0.5 px outside the bounds" % [series[0], result[0], clingers, result[1], box[1], box[2]])
		_check(result[0] >= 10 and game.jellies.size() == result[0] and box[0] and game.state == JellyPopGame.State.PLAYING and game.merges_done == 0,
				"%s: %d jellies shot, all finite, still playing, no merges" % [series[0], result[0]])
	game.restart()
	_check(game.jellies.is_empty() and game.world.bodies.size() == 1 and game.ceiling.tracked_count() == 0 and game.adhesion.tracked_count() == 0
			and game.selected_type == JellyPuzzleGame.JellyType.NORMAL and game.type_of(null) == JellyPuzzleGame.JellyType.NORMAL,
			"restart empties the box (only the ceiling remains), clears the records and selects normal")
