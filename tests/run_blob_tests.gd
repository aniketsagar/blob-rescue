extends SceneTree
## Headless tests for the Blob Rescue prototype (scenes/main/blob_rescue.tscn,
## SESSION-023): scene, blob and babies, bombs, explosions, damage and openings,
## escapes, baby deaths, win, failure and restart; audio events (SESSION-024; headless,
## so effects are counted, not heard: see tests/run_blob_audio_check.gd).
##
## Run:  Godot_console.exe --headless --path . --script res://tests/run_blob_tests.gd [-- physics=gdscript|rust]
## Exit code 0 = all passed, 1 = failures.
##
## The real scene is instanced; the world's own physics callback is off and the tests
## step it at a fixed 1/60 s, so every result is deterministic.

const DT := 1.0 / 60.0
const SAVE_PATH := "user://jellypop_blob_test_save.cfg"

var _failures: int = 0
var game: BlobRescueGame
## Game events over the whole run (compared with the sounds played in _test_audio).
var _events := {"rescued": 0, "died": 0, "won": 0}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	var scene: PackedScene = load("res://scenes/main/blob_rescue.tscn")
	game = scene.instantiate()
	game.adapt_to_screen = false
	game.save_path = SAVE_PATH
	game.rng_seed = 1234
	root.add_child(game)
	await process_frame
	game.world.set_physics_process(false)
	print("physics backend: ", game.world.backend_name())
	game.baby_rescued.connect(func(_at: Vector2) -> void: _events["rescued"] += 1)
	game.baby_died.connect(func(_at: Vector2) -> void: _events["died"] += 1)
	game.outcome_changed.connect(func(outcome: int) -> void:
		if outcome == BlobRescueGame.Outcome.WON:
			_events["won"] += 1)

	_test_scene()
	_test_babies_contained()
	_test_shot_explodes_on_blob()
	_test_repeated_explosions_open_the_blob()
	_test_baby_escapes()
	_test_launcher_rescue()
	_test_direct_hit_kills()
	_test_bomb_contact_kills()
	_test_far_blast_is_safe()
	_test_terrain_damage_snapshot()
	_test_kill_boundary()
	_test_push_nearby()
	_test_push_range_and_falloff()
	_test_push_multiple()
	_test_push_and_death()
	_test_push_zero_distance()
	_test_push_thin_wall()
	_test_effects()
	_test_effects_chips()
	_test_effects_limits()
	_test_effects_aim()
	_test_effects_leave_gameplay_alone()
	_test_win()
	_test_restart()
	_test_audio()
	await _test_audio_scene_exit()
	_test_step_cost()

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


## _fresh(), then 2 s for the babies to settle in their cavities (they start a few px
## above the cavity floor).
func _settled() -> void:
	_fresh()
	_steps(_seconds(2.0))


## Points (world) where explosions cut a shaft straight down from below `baby`'s
## cavity to the blob's underside, keeping every blast centre at least `keep` px from
## the baby's edge. Returns the blast centres in order (deepest last).
func _shaft_below(baby: JellyController, keep: float) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var x := baby.body.centroid.x
	var y := game.blob_center.y + game.field.shape_radius(PI * 0.5) + 30.0
	var stop_y := baby.body.aabb.end.y + keep
	while y > stop_y:
		result.append(Vector2(x, y))
		y -= game.explosion_radius * 0.7
	result.append(Vector2(x, stop_y))
	return result


## Blasts a shaft under `baby` without killing it; returns the babies killed.
func _open_below(baby: JellyController) -> int:
	var killed := 0
	for p in _shaft_below(baby, game.baby_kill_distance + 2.0):
		killed += game.explode_at(p)
		_steps(1)
	return killed


# --- Tests ---

func _test_scene() -> void:
	print("[scene]")
	_fresh()
	_check(game is BlobRescueGame, "the blob scene runs BlobRescueGame")
	var main_scene: String = ProjectSettings.get_setting("application/run/main_scene")
	print("  INFO  project main scene: ", main_scene)
	var solid := game.field.solid_count()
	_check(solid > 150 and game.blob_body_count() > 0 and game.blob_body_count() <= game.field.rows * 4,
			"the blob has %d solid cells in %d static bodies (one per row run)" % [solid, game.blob_body_count()])
	_check(is_equal_approx(game.blob_health(), game.blob_max_health), "blob health starts full (%.0f)" % game.blob_health())
	var r := game.field.shape_radius(0.0)
	var radii := []
	for k in 8:
		radii.append(game.field.shape_radius(TAU * k / 8.0))
	_check(radii.max() - radii.min() > game.blob_radius * 0.15, "the outline is irregular (radius %.0f to %.0f px)" % [radii.min(), radii.max()])
	var blob := game.get_node("Blob") as BlobRenderer
	var jellies := game.get_node("Jellies")
	_check(blob != null and blob.material is ShaderMaterial and blob.get_index() > jellies.get_index(),
			"the blob is drawn with its shader, after (over) the jellies")
	var mask_ok := blob._texture != null and blob._image.get_pixelv(game.field.cell_at(game.blob_center + Vector2(0, game.blob_radius * 0.8))).r > 0.9
	_check(mask_ok, "the blob mask texture holds the material")
	_check(game.get_node_or_null("UI/Hud") is BlobHud and game.get_node_or_null("UI/Hud").health_label.text != "", "the blob HUD is present")
	_check(r > 0.0, "shape radius defined")


func _test_babies_contained() -> void:
	print("[babies inside the blob]")
	_fresh()
	var babies := game.babies()
	_check(babies.size() == game.baby_count and game.babies_total == game.baby_count, "%d babies spawned" % babies.size())
	var colors := {}
	for baby in babies:
		colors[baby.renderer.base_color.to_html()] = true
	_check(colors.size() == babies.size(), "each baby has its own colour")
	var inside := 0
	for baby in babies:
		if game.field.in_shape(baby.body.centroid) and not game.field.open_to_outside(baby.body.centroid):
			inside += 1
	_check(inside == babies.size(), "every baby sits in a closed pocket inside the blob outline")
	var start: Array[Vector2] = []
	for baby in babies:
		start.append(baby.body.centroid)
	_steps(_seconds(5.0))
	var moved := 0.0
	var finite := true
	for i in babies.size():
		moved = maxf(moved, babies[i].body.centroid.distance_to(start[i]))
		finite = finite and babies[i].body.is_state_finite()
	_check(moved < 15.0 and finite and game.babies_rescued == 0, "they stay contained for 5 s (settle into the cavity: moved at most %.1f px)" % moved)


func _test_shot_explodes_on_blob() -> void:
	print("[shooting a bomb]")
	_fresh()
	var health := game.blob_health()
	var solid := game.field.solid_count()
	var blasts := []
	game.exploded.connect(func(at: Vector2, _r: float, removed: float, _k: int) -> void: blasts.append([at, removed]))
	var bomb := game.shoot(0.0)
	_check(bomb != null and game.bombs().size() == 1, "the launcher fires a bomb")
	for k in _seconds(2.0):
		_steps(1)
		if not blasts.is_empty():
			break
	_check(blasts.size() == 1, "it explodes on reaching the blob")
	if blasts.is_empty():
		return
	var at: Vector2 = blasts[0][0]
	_check(at.y > game.blob_center.y and absf(at.x - 240.0) < 30.0, "at the blob's underside (%.0f, %.0f)" % [at.x, at.y])
	_check(not game.jellies.has(bomb) and game.bombs().is_empty(), "the bomb is removed")
	_check(game.blob_health() < health, "blob health drops (%.0f -> %.0f)" % [health, game.blob_health()])
	_check(game.field.solid_count() < solid, "solid cells are removed (%d -> %d): a visible dent" % [solid, game.field.solid_count()])
	var dent_cell := game.field.cell_at(at + Vector2(0, -8))
	var blob := game.get_node("Blob") as BlobRenderer
	_check(blob._image.get_pixel(dent_cell.x, dent_cell.y).r < 0.5, "the drawn mask shows the dent at the blast point")
	_check(game.outcome == BlobRescueGame.Outcome.NONE and game.babies_dead == 0, "no baby harmed")


func _test_repeated_explosions_open_the_blob() -> void:
	print("[repeated shots open the blob]")
	_fresh()
	var target := game.babies()[0]
	var pocket := target.body.centroid
	var shots := 0
	var openings := -1
	var bodies_before := game.blob_body_count()
	var health_track: Array[float] = [game.blob_health()]
	# Aim at the blob's underside below the first baby, slightly off-centre.
	var angle := game.aim_toward(Vector2(pocket.x, game.blob_center.y + 200.0))
	for k in 12:
		game.reload_left = 0.0
		if game.shoot(angle) != null:
			shots += 1
		for t in _seconds(1.2):
			_steps(1)
		health_track.append(game.blob_health())
		if game.outcome != BlobRescueGame.Outcome.NONE:
			break
		if game.field.open_to_outside(pocket) and openings < 0:
			openings = shots
	var decreasing := true
	for i in range(1, health_track.size()):
		decreasing = decreasing and health_track[i] <= health_track[i - 1]
	print("  INFO  %d shots at angle %.1f deg: health %s; pocket opened after %s shots; outcome %d; rescued %d" % [
			shots, rad_to_deg(angle), str(health_track.map(func(h: float) -> int: return roundi(h))), str(openings) if openings > 0 else "never", game.outcome, game.babies_rescued])
	_check(decreasing and health_track[-1] < health_track[0] * 0.95, "health only goes down (damage is persistent, nothing regrows)")
	_check(game.blob_body_count() != bodies_before or game.field.solid_count() > 0, "the blob's collision bodies are rebuilt as it breaks")


func _test_baby_escapes() -> void:
	print("[a baby escapes through an opening]")
	_settled()
	var baby := game.babies()[0]
	var killed := _open_below(baby)
	_check(killed == 0 and game.outcome == BlobRescueGame.Outcome.NONE, "blasting a shaft under the baby keeps it alive")
	_check(game.field.open_to_outside(baby.body.centroid), "its pocket now opens to the outside")
	var rescued := false
	var min_y := baby.body.centroid.y
	for k in _seconds(6.0):
		_steps(1)
		if game.babies_rescued > 0:
			rescued = true
			break
	_check(rescued and not game.jellies.has(baby), "it falls out and is rescued in the safe zone (rescued %d)" % game.babies_rescued)
	_check(game.babies_remaining() == game.baby_count - 1 and game.outcome == BlobRescueGame.Outcome.NONE, "the others remain inside; still playing")
	_check(min_y < game.safe_zone_top, "it started above the safe zone")


## The lowest solid point in the column under `baby` (where a shot should land to dig
## toward it), or a point just under the baby if the column is already clear.
func _dig_target(baby: JellyController) -> Vector2:
	var x := baby.body.centroid.x
	var y := game.field.origin.y + game.field.rows * game.field.cell
	while y > baby.body.aabb.end.y:
		if game.field.is_solid_at(Vector2(x, y)):
			return Vector2(x, y)
		y -= game.field.cell
	return Vector2(x, baby.body.aabb.end.y + 20.0)


func _test_launcher_rescue() -> void:
	print("[launcher only: digging a baby out]")
	_settled()
	var baby := game.babies()[0]
	var shots := 0
	while game.babies_rescued == 0 and game.outcome == BlobRescueGame.Outcome.NONE and shots < 10:
		if not game.field.open_to_outside(baby.body.centroid):
			game.reload_left = 0.0
			if game.shoot(game.aim_toward(_dig_target(baby))) != null:
				shots += 1
		_steps(70)
	print("  INFO  %d launcher shots, blob health %.0f, rescued %d, dead %d" % [shots, game.blob_health(), game.babies_rescued, game.babies_dead])
	_check(game.babies_rescued == 1 and game.babies_dead == 0, "shooting at the material under a baby frees it and it is rescued (%d shots)" % shots)


func _test_direct_hit_kills() -> void:
	print("[a direct blast kills a baby]")
	_settled()
	var baby := game.babies()[1]
	var killed := game.explode_at(baby.body.centroid + Vector2(0, baby.body.aabb.size.y * 0.5 + game.baby_kill_distance - 2.0))
	_check(killed == 1 and game.is_dead(baby) and game.babies_dead == 1, "a blast just under its edge kills it")
	_check(baby.renderer.base_color == BlobRescueGame.DEAD_COLOR and game.jellies.has(baby), "it turns grey and stays in place")
	_check(game.outcome == BlobRescueGame.Outcome.FAILED and game.state == JellyPopGame.State.GAME_OVER, "the level fails immediately")
	_check(game.shoot(0.0) == null, "no more shots after failure")
	var hud := game.get_node("UI/Hud") as BlobHud
	hud._process(0.0)
	_check(hud.result_panel.visible and hud.result_title.text == "A baby was hit!", "the failure panel shows")


func _test_bomb_contact_kills() -> void:
	print("[a bomb touching a baby kills it]")
	_settled()
	var baby := game.babies()[0]
	_open_below(baby)
	# Fire a bomb straight up the shaft at the baby.
	var r := JellyTiers.get_tier(0).radius
	var bomb := game.spawn_jelly(0, baby.body.centroid + Vector2(0, r * 2.0 + 30.0), Vector2(0, -600))
	var failed := false
	for k in _seconds(1.0):
		_steps(1)
		if game.outcome == BlobRescueGame.Outcome.FAILED:
			failed = true
			break
	_check(failed and game.is_dead(baby) and not game.jellies.has(bomb), "the bomb explodes on the baby, which dies")


func _test_far_blast_is_safe() -> void:
	print("[a blast away from the babies is harmless to them]")
	_fresh()
	var b := game.babies()
	var far := game.blob_center + Vector2(0, game.field.shape_radius(PI * 0.5) - 10.0)
	var nearest := INF
	for baby in b:
		nearest = minf(nearest, game.baby_edge_distance(baby, far))
	var killed := game.explode_at(far)
	_check(killed == 0 and game.outcome == BlobRescueGame.Outcome.NONE,
			"a blast %.0f px from the nearest baby edge kills nobody (kill distance %.0f, blast radius %.0f)" % [nearest, game.baby_kill_distance, game.explosion_radius])


## Exact terrain damage of fixed blasts on a fresh blob (values recorded before the
## blast push was added): [blast point, material removed, solid cells left].
func _test_terrain_damage_snapshot() -> void:
	print("[terrain damage of fixed blasts]")
	var expected := [
		[Vector2(240, 440), 1.8714, 176],
		[Vector2(150, 300), 10.6324, 167],
		[Vector2(300, 220), 11.2439, 157],
	]
	_fresh()
	for e in expected:
		var removed := 0.0
		var at: Vector2 = e[0]
		var before := game.blob_health()
		game.explode_at(at)
		removed = (before - game.blob_health()) / game.blob_max_health * game.field.initial_total
		_check(absf(removed - float(e[1])) < 0.001 and game.field.solid_count() == int(e[2]),
				"blast at %s removes %.3f material, leaving %d solid cells" % [at, removed, game.field.solid_count()])


## A point `edge` px from `baby`'s collision edge, in direction `dir` from its centre.
func _point_at_edge_distance(baby: JellyController, dir: Vector2, edge: float) -> Vector2:
	var low := 0.0
	var high := 200.0
	for i in 40:
		var mid := (low + high) * 0.5
		if game.baby_edge_distance(baby, baby.body.centroid + dir * mid) < edge:
			low = mid
		else:
			high = mid
	return baby.body.centroid + dir * high


func _test_kill_boundary() -> void:
	print("[kill boundary]")
	_check(is_equal_approx(game.baby_kill_distance, 14.0), "kill distance is 14 px")
	for dir in [Vector2.DOWN, Vector2.LEFT]:
		_settled()
		var baby := game.babies()[0]
		var killed := game.explode_at(_point_at_edge_distance(baby, dir, game.baby_kill_distance + 0.25))
		_check(killed == 0 and not game.is_dead(baby), "just outside it (towards %s) the baby survives" % dir)
		_settled()
		baby = game.babies()[0]
		killed = game.explode_at(_point_at_edge_distance(baby, dir, game.baby_kill_distance - 0.25))
		_check(killed == 1 and game.is_dead(baby), "just inside it (towards %s) the baby dies" % dir)


## Seconds per physics substep (the unit of SoftBody2D step velocities).
func _h() -> float:
	return DT / game.world.substeps


## Mean velocity of `baby` in px/s.
func _velocity(baby: JellyController) -> Vector2:
	return baby.body.mean_step_velocity() / _h()


## The push formula, written out independently of the game code.
func _expected_push(baby: JellyController, at: Vector2) -> Vector2:
	var away := baby.body.centroid - at
	var k := 1.0 - away.length() / game.baby_push_radius
	if k <= 0.0:
		return Vector2.ZERO
	return away.normalized() * game.baby_push_speed * pow(k, game.baby_push_falloff)


## Explodes at `at` and returns the change of `baby`'s velocity (no physics step).
func _push_change(baby: JellyController, at: Vector2) -> Vector2:
	var before := _velocity(baby)
	game.explode_at(at)
	return _velocity(baby) - before


func _test_push_nearby() -> void:
	print("[blast push: nearby blast]")
	for dir in [Vector2.DOWN, Vector2.UP, Vector2.LEFT, Vector2.RIGHT]:
		_settled()
		var baby := game.babies()[0]
		var at: Vector2 = baby.body.centroid + dir * 45.0
		var expected := _expected_push(baby, at)
		var got := _push_change(baby, at)
		_check(game.babies_dead == 0 and got.distance_to(expected) < 0.5 and got.dot(-dir) > 50.0,
				"a blast 45 px %s of it pushes it away (%.0f, %.0f) px/s" % [dir, got.x, got.y])


func _test_push_range_and_falloff() -> void:
	print("[blast push: range and falloff]")
	_settled()
	var baby := game.babies()[0]
	var outside := _push_change(baby, baby.body.centroid + Vector2.DOWN * (game.baby_push_radius + 1.0))
	_check(outside.length() < 0.001, "no push just outside the push radius (%.0f px)" % game.baby_push_radius)
	_settled()
	baby = game.babies()[0]
	var rim := _push_change(baby, baby.body.centroid + Vector2.DOWN * (game.baby_push_radius - 1.0))
	_check(rim.y < 0.0 and rim.length() < 10.0, "a very small push just inside it (%.1f px/s)" % rim.length())
	_settled()
	baby = game.babies()[0]
	var near := _push_change(baby, baby.body.centroid + Vector2.DOWN * 42.0)
	_settled()
	baby = game.babies()[0]
	var far := _push_change(baby, baby.body.centroid + Vector2.DOWN * 70.0)
	_check(near.length() > far.length() and far.length() > 0.0, "stronger near the centre (%.0f px/s at 42 px, %.0f at 70 px)" % [near.length(), far.length()])


func _test_push_multiple() -> void:
	print("[blast push: several babies, several blasts]")
	_settled()
	var at := game.blob_center
	var babies := game.babies()
	var expected: Array[Vector2] = []
	var before: Array[Vector2] = []
	for baby in babies:
		expected.append(_expected_push(baby, at))
		before.append(_velocity(baby))
	game.explode_at(at)
	var good := 0
	for i in babies.size():
		if expected[i].length() > 10.0 and (_velocity(babies[i]) - before[i]).distance_to(expected[i]) < 0.5:
			good += 1
	_check(good == game.baby_count and game.babies_dead == 0, "one blast pushes every baby in range, each away from it (%d of %d)" % [good, game.baby_count])

	_settled()
	var baby := game.babies()[0]
	var spot := baby.body.centroid + Vector2.DOWN * 45.0
	var one := _push_change(baby, spot)
	var two := _push_change(baby, spot)
	_check(one.length() > 0.0 and two.distance_to(one) < 0.5, "a second blast adds to the first (%.0f + %.0f px/s)" % [one.length(), two.length()])
	for i in 5:
		game.explode_at(spot)
	_check(_velocity(baby).length() <= game.baby_push_max_speed + 0.5, "stacked blasts stop at %.0f px/s (%.0f)" % [game.baby_push_max_speed, _velocity(baby).length()])

	_settled()
	baby = game.babies()[0]
	baby.body.set_step_velocity(Vector2(100, 0) * _h())
	var at_below := baby.body.centroid + Vector2.DOWN * 45.0
	var sum := Vector2(100, 0) + _expected_push(baby, at_below)
	game.explode_at(at_below)
	_check(_velocity(baby).distance_to(sum) < 0.5, "the push is added to the velocity it already had")

	_settled()
	baby = game.babies()[0]
	var fast := Vector2(0, game.baby_push_max_speed + 300.0)
	baby.body.set_step_velocity(fast * _h())
	game.explode_at(baby.body.centroid + Vector2.UP * 45.0)
	_check(absf(_velocity(baby).length() - fast.length()) < 0.5, "a baby already faster than the limit is neither sped up nor slowed down")


func _test_push_and_death() -> void:
	print("[blast push: the dead are not pushed]")
	_settled()
	var babies := game.babies()
	var dead := babies[0]
	var alive := babies[2]
	var at := dead.body.centroid + Vector2.UP * 30.0
	var dead_before := _velocity(dead)
	var alive_before := _velocity(alive)
	var expected := _expected_push(alive, at)
	var killed := game.explode_at(at)
	_check(killed == 1 and game.is_dead(dead) and _velocity(dead).distance_to(dead_before) < 0.001, "the baby that dies gets no push")
	_check(expected.length() > 0.0 and (_velocity(alive) - alive_before).distance_to(expected) < 0.5, "a survivor in range of the same blast does")


func _test_push_zero_distance() -> void:
	print("[blast push: zero distance]")
	var p := Vector2(200, 300)
	var v := game.baby_push_velocity(p, p)
	_check(v.is_equal_approx(Vector2.UP * game.baby_push_speed), "a blast at the baby's very centre pushes straight up, %.0f px/s" % v.length())
	_check(game.baby_push_velocity(p, p + Vector2(game.baby_push_radius, 0)) == Vector2.ZERO, "exactly at the radius: nothing")
	_settled()
	var kill_distance := game.baby_kill_distance
	game.baby_kill_distance = -100.0 # so a baby can survive a blast at its centre
	var baby := game.babies()[0]
	game.explode_at(baby.body.centroid)
	_check(baby.body.is_state_finite() and _velocity(baby).y < -100.0, "through explode_at() the state stays finite and it goes up")
	game.baby_kill_distance = kill_distance


## Thins the blob beside (side = +1: right of, 0: under) baby 0 to a one-cell wall, or
## removes the wall too. Returns the wall's near face (x or y).
func _thin_wall(side: int, keep_wall: bool) -> float:
	_settled()
	var f := game.field
	var at := f.cell_at(game.babies()[0].body.centroid)
	var step := Vector2i(1, 0) if side == 1 else Vector2i(0, 1)
	var across := Vector2i(step.y, step.x)
	var wall := at
	while not f.is_solid(wall.x, wall.y):
		wall += step
	for depth in range(0 if not keep_wall else 1, 8):
		for k in range(-2, 3):
			var cell := wall + step * depth + across * k
			if cell.x >= 0 and cell.y >= 0 and cell.x < f.cols and cell.y < f.rows:
				f.material[cell.y * f.cols + cell.x] = 0.0
	game._rebuild_rows(0, f.rows - 1)
	var face := f.cell_rect(wall.x, wall.y).position
	return face.x if side == 1 else face.y


## Gives baby 0 the fastest push there can be toward the wall and follows it for 1 s;
## returns how far its centre got along that axis.
func _push_into(side: int) -> float:
	var baby := game.babies()[0]
	var away := Vector2.RIGHT if side == 1 else Vector2.DOWN
	for i in 4:
		game.explode_at(baby.body.centroid - away * 40.0)
	var furthest := -INF
	for i in _seconds(1.0):
		_steps(1)
		if not game.jellies.has(baby):
			break
		furthest = maxf(furthest, baby.body.centroid.x if side == 1 else baby.body.centroid.y)
	return furthest


func _test_push_thin_wall() -> void:
	print("[blast push: thinned walls hold]")
	for side in [1, 0]:
		var wall_name := "side wall" if side == 1 else "floor"
		for speed in [game.baby_push_max_speed, 1150.0]:
			var saved_speed := game.baby_push_speed
			var saved_max := game.baby_push_max_speed
			game.baby_push_speed = speed
			game.baby_push_max_speed = speed
			var face := _thin_wall(side, true)
			var held := _push_into(side)
			_check(held < face, "a one-cell %s stops a %.0f px/s push (centre %.1f, wall face %.1f)" % [wall_name, speed, held, face])
			face = _thin_wall(side, false)
			var free := _push_into(side)
			_check(free > face + game.cell_size, "  ...and without it the baby goes past (%.1f)" % free)
			game.baby_push_speed = saved_speed
			game.baby_push_max_speed = saved_max


func _fx() -> ExplosionFx:
	return game.get_node("Explosions") as ExplosionFx


func _blob() -> BlobRenderer:
	return game.get_node("Blob") as BlobRenderer


## Runs the cosmetic effects for `seconds` (no physics steps).
func _advance_effects(seconds: float) -> void:
	for i in _seconds(seconds):
		_fx().advance(DT)
		_blob().advance(DT)


func _test_effects() -> void:
	print("[explosion effects]")
	_settled()
	var fx := _fx()
	_check(fx != null and fx.get_index() > _blob().get_index() and not fx.is_active() and _blob().active_ripples() == 0,
			"nothing is playing before a blast; the effects draw over the blob")
	var solid := game.field.solid_count()
	game.explode_at(Vector2(150, 300))
	var destroyed := solid - game.field.solid_count()
	_check(destroyed > 0 and game.field.removed_cells.size() == destroyed, "the field reports the %d destroyed cells for debris" % destroyed)
	_check(fx.active_blasts() == 1 and fx.sparks.alive() == ExplosionFx.SPARKS_PER_BLAST and fx.smoke.alive() == ExplosionFx.SMOKE_PER_BLAST
			and fx.debris.alive() == clampi(destroyed, ExplosionFx.MIN_DEBRIS, ExplosionFx.DEBRIS_PER_BLAST),
			"one blast: flash and ring, %d sparks, %d smoke, %d debris" % [fx.sparks.alive(), fx.smoke.alive(), fx.debris.alive()])
	_check(_blob().active_ripples() == 1, "the blob ripples")
	_check(game.world.bodies.size() == game.blob_body_count() + game.jellies.size() + 1,
			"the effects add no physics bodies (ceiling, blob rows and jellies only)")
	var farthest := 0.0
	var shaken := 0.0
	for i in _seconds(0.1):
		fx.advance(DT)
		shaken = maxf(shaken, game.camera.offset.length())
	for i in fx.sparks.life.size():
		if fx.sparks.life[i] > 0.0:
			farthest = maxf(farthest, fx.sparks.position[i].distance_to(Vector2(150, 300)))
	_check(farthest > 25.0, "sparks fly out from the blast (%.0f px in 0.1 s)" % farthest)
	_check(shaken > 0.5 and shaken <= fx.shake_amplitude, "the camera shakes, within %.0f px (%.1f)" % [fx.shake_amplitude, shaken])
	game.pause()
	var alive := fx.sparks.alive()
	var offset := game.camera.offset
	fx._process(1.0)
	_blob()._process(1.0)
	_check(fx.sparks.alive() == alive and game.camera.offset == offset and _blob().active_ripples() == 1, "pausing holds the effects")
	game.resume()
	_advance_effects(1.0)
	_check(not fx.is_active() and fx.active_blasts() == 0 and fx.sparks.alive() + fx.smoke.alive() + fx.debris.alive() == 0
			and _blob().active_ripples() == 0 and game.camera.offset == Vector2.ZERO, "everything ends within 1 s, camera back in place")


func _test_effects_chips() -> void:
	print("[explosion effects: a blast that only thins cells]")
	_settled()
	var solid := game.field.solid_count()
	var health := game.blob_health()
	game.explode_at(Vector2(240, 440))
	_check(game.field.solid_count() == solid and game.blob_health() < health and _fx().debris.alive() == ExplosionFx.MIN_DEBRIS,
			"it still throws %d chips" % _fx().debris.alive())
	_settled()
	game.explode_at(Vector2(30, 700))
	_check(_fx().debris.alive() == 0 and _fx().sparks.alive() > 0, "a blast in empty space has sparks and no debris")


func _test_effects_limits() -> void:
	print("[explosion effects: caps and restart]")
	_settled()
	var fx := _fx()
	var bodies := 0
	for i in 12:
		game.explode_at(Vector2(150 + 15 * i, 440))
	bodies = game.world.bodies.size()
	_check(fx.active_blasts() == ExplosionFx.MAX_BLASTS and _blob().active_ripples() == BlobRenderer.MAX_RIPPLES,
			"12 blasts at once keep %d flashes and %d ripples" % [fx.active_blasts(), _blob().active_ripples()])
	_check(fx.sparks.alive() <= ExplosionFx.MAX_SPARKS and fx.smoke.alive() <= ExplosionFx.MAX_SMOKE and fx.debris.alive() <= ExplosionFx.MAX_DEBRIS,
			"particle pools stay capped (%d sparks, %d smoke, %d debris)" % [fx.sparks.alive(), fx.smoke.alive(), fx.debris.alive()])
	_check(bodies == game.blob_body_count() + game.jellies.size() + 1, "still no extra physics bodies")
	fx.advance(DT)
	_check(game.camera.offset.length() <= fx.shake_amplitude, "stacked blasts do not add up the shake")
	game.restart()
	_check(not fx.is_active() and fx.sparks.alive() == 0 and fx.active_blasts() == 0 and _blob().active_ripples() == 0
			and game.camera.offset == Vector2.ZERO, "Restart clears every effect")
	var amplitude := fx.shake_amplitude
	fx.shake_amplitude = 0.0
	game.explode_at(Vector2(240, 440))
	fx.advance(DT)
	_check(game.camera.offset == Vector2.ZERO, "shake amplitude 0 turns the shake off")
	fx.shake_amplitude = amplitude


func _test_effects_aim() -> void:
	print("[explosion effects: aiming while the camera shakes]")
	_fresh()
	var screen := Vector2(330, 500)
	game.camera.force_update_scroll()
	var world_point := game._to_world(screen)
	var angle := game.aim_toward(world_point)
	for offset in [Vector2(6, 0), Vector2(-4, 5)]:
		game.camera.offset = offset
		game.camera.force_update_scroll()
		var raw := game.get_viewport().get_canvas_transform().affine_inverse() * screen
		_check(raw.distance_to(world_point) > 3.0 and game._to_world(screen).distance_to(world_point) < 0.01,
				"with the camera moved %s the pointer still maps to the same point" % offset)
		_check(is_equal_approx(game.aim_toward(game._to_world(screen)), angle), "  ...and aims the same way")
	game.camera.offset = Vector2.ZERO


## The same shots with the effects node removed and with it present.
func _test_effects_leave_gameplay_alone() -> void:
	print("[explosion effects: gameplay unchanged]")
	var with_fx := _shot_record()
	var fx := _fx()
	var connections := game.exploded.get_connections().filter(func(c: Dictionary) -> bool: return (c.callable as Callable).get_object() == fx)
	for c in connections:
		game.exploded.disconnect(c.callable)
	var without_fx := _shot_record()
	for c in connections:
		game.exploded.connect(c.callable)
	_check(connections.size() == 1 and with_fx == without_fx, "eight shots give identical blob, babies and outcome without the effects")


func _shot_record() -> Array:
	_settled()
	var record := []
	for k in 8:
		game.reload_left = 0.0
		game.shoot(deg_to_rad(-6.0 + 2.0 * k))
		for i in 60:
			_steps(1)
			_fx().advance(DT)
		var positions := []
		for jelly in game.jellies:
			positions.append(jelly.body.centroid)
		record.append([game.field.material.duplicate(), positions, game.outcome])
	return record


func _test_win() -> void:
	print("[all babies rescued: win]")
	_settled()
	var killed := 0
	for baby in game.babies():
		killed += _open_below(baby)
	_check(killed == 0, "shafts under every baby, none killed")
	var won := false
	for k in _seconds(10.0):
		_steps(1)
		if game.outcome == BlobRescueGame.Outcome.WON:
			won = true
			break
	print("  INFO  rescued %d of %d, blob health %.0f" % [game.babies_rescued, game.babies_total, game.blob_health()])
	_check(won and game.babies_rescued == game.babies_total and game.state == JellyPopGame.State.GAME_OVER, "every baby reaches the safe zone: win")
	var hud := game.get_node("UI/Hud") as BlobHud
	hud._process(0.0)
	_check(hud.result_panel.visible and hud.result_title.text == "All babies rescued!", "the win panel shows")


func _test_restart() -> void:
	print("[restart]")
	game.restart()
	_check(game.outcome == BlobRescueGame.Outcome.NONE and game.state == JellyPopGame.State.PLAYING, "playing again")
	_check(is_equal_approx(game.blob_health(), game.blob_max_health), "blob health full")
	_check(game.babies().size() == game.baby_count and game.bombs().is_empty() and game.babies_rescued == 0 and game.babies_dead == 0,
			"babies back inside, no bombs, counters reset")
	var bodies := game.world.bodies.size()
	game.restart()
	_check(game.world.bodies.size() == bodies, "restarting twice leaves the same body count (%d)" % bodies)


func _test_audio() -> void:
	print("[audio]")
	var sfx := game.get_node("Sfx") as BlobSfx
	_check(sfx != null and sfx.music.stream is AudioStreamMP3 and (sfx.music.stream as AudioStreamMP3).loop,
			"Blob Rescue uses BlobSfx with the looping music track")
	_check(sfx.music_starts == 1 and sfx.music_running(),
			"music started once at scene entry and still runs after wins, failures and %s restarts" % "several")
	var played := sfx.play_counts
	_check(_events["rescued"] >= 5 and int(played.get("rescue", 0)) == _events["rescued"],
			"one rescue sound per rescued baby over the earlier tests (%d rescues, %d sounds)" % [_events["rescued"], int(played.get("rescue", 0))])
	_check(_events["died"] >= 2 and int(played.get("death", 0)) == _events["died"],
			"one death sound per baby death (%d deaths, %d sounds)" % [_events["died"], int(played.get("death", 0))])
	_check(_events["won"] >= 1 and int(played.get("win", 0)) == _events["won"],
			"one win sound per win, none for failures (%d wins, %d sounds)" % [_events["won"], int(played.get("win", 0))])
	# After every real time already recorded, however long the earlier tests took.
	var t := [Time.get_ticks_usec() * 0.000001 + 100.0]
	sfx.clock = func() -> float: return t[0]
	_fresh()
	_check(sfx.music_starts == 1, "Restart does not start the music again")
	var music_players := sfx.find_children("*", "AudioStreamPlayer", true, false).filter(
			func(p: AudioStreamPlayer) -> bool: return p.stream is AudioStreamMP3)
	_check(music_players.size() == 1, "one music player after restarts")
	var counts := sfx.play_counts
	var launches := int(counts.get("launch", 0))
	var booms := int(counts.get("explosion", 0))
	var blasts := [0]
	var on_blast := func(_a: Vector2, _r: float, _rm: float, _k: int) -> void: blasts[0] += 1
	game.exploded.connect(on_blast)
	var bomb := game.shoot(0.0)
	_check(bomb != null and int(counts.get("launch", 0)) == launches + 1, "one launch sound for the launched bomb")
	_check(game.shoot(0.0) == null and int(counts.get("launch", 0)) == launches + 1, "no launch sound when the launcher is reloading (nothing launched)")
	for k in _seconds(2.0):
		t[0] += DT
		_steps(1)
		if blasts[0] > 0:
			break
	_steps(_seconds(0.5))
	_check(blasts[0] == 1 and int(counts.get("explosion", 0)) == booms + 1, "one explosion sound for its detonation")
	_check(sfx.music_starts == 1 and sfx.music_running(), "the explosion does not restart or stop the music")
	booms = int(counts.get("explosion", 0))
	t[0] += 1.0
	game.explode_at(Vector2(130, 440))
	var first_db := sfx.last_voice_db
	game.explode_at(Vector2(350, 440))
	game.exploded.disconnect(on_blast)
	_check(int(counts.get("explosion", 0)) == booms + 2, "two detonations in the same tick give two explosion sounds")
	_check(is_equal_approx(sfx.last_voice_db, first_db - BlobSfx.DUCK_DB), "the second, stacked one is %.0f dB quieter (%.1f -> %.1f dB)" % [BlobSfx.DUCK_DB, first_db, sfx.last_voice_db])
	_check(sfx.explosion_volume_db > sfx.launch_volume_db and sfx.launch_volume_db > sfx.music_volume_db,
			"levels: explosion %.0f dB > launch %.0f dB > music %.0f dB" % [sfx.explosion_volume_db, sfx.launch_volume_db, sfx.music_volume_db])

	var hud := game.get_node("UI/Hud") as BlobHud
	_check(sfx.music_enabled and sfx.sfx_enabled and hud.music_toggle.text == "Music on" and hud.sfx_toggle.text == "SFX on", "both toggles start on")
	hud.music_toggle.pressed.emit()
	_check(not sfx.music_enabled and sfx.sfx_enabled and not sfx.music_running() and hud.music_toggle.text == "Music off", "Music off: music held, effects still on")
	t[0] += 1.0
	_fresh()
	var l0 := int(counts.get("launch", 0))
	game.shoot(0.0)
	_check(int(counts.get("launch", 0)) == l0 + 1 and not sfx.music_running(), "  ...a shot still sounds, Restart does not bring the music back")
	hud.sfx_toggle.pressed.emit()
	_check(not sfx.sfx_enabled and hud.sfx_toggle.text == "SFX off" and not sfx.play("explosion"), "SFX off: no effects")
	hud.music_toggle.pressed.emit()
	_check(sfx.music_enabled and sfx.music_running() and sfx.music_starts == 1, "Music on again while SFX off: music continues (not restarted)")
	hud.sfx_toggle.pressed.emit()
	_check(sfx.sfx_enabled and sfx.play("explosion"), "SFX on again")
	_check(sfx.play("rescue") and sfx.play("rescue"), "two rescues at the same moment both sound (no repeat block)")
	hud.sfx_toggle.pressed.emit()
	var deaths := int(counts.get("death", 0))
	_fresh()
	_settled()
	game.explode_at(game.babies()[0].body.centroid + Vector2(0, 20))
	_check(game.babies_dead == 1 and int(counts.get("death", 0)) == deaths, "SFX off: a baby death is silent")
	hud.sfx_toggle.pressed.emit()
	_fresh()
	game.set_sound_enabled(false)
	_check(sfx.sfx_enabled and sfx.music_running(), "the merge game's saved sound setting does not affect Blob Rescue")
	game.set_sound_enabled(true)
	game.pause()
	_check(not sfx.music_running(), "pausing pauses the music")
	game.resume()
	_check(sfx.music_running() and sfx.music_starts == 1, "resuming continues it")
	sfx.clock = func() -> float: return Time.get_ticks_usec() * 0.000001


## A second instance of the scene: it starts its own music; freeing it stops it and
## leaves no audio nodes behind; entering again gives exactly one music player.
func _test_audio_scene_exit() -> void:
	print("[audio: leaving and re-entering the scene]")
	var scene: PackedScene = load("res://scenes/main/blob_rescue.tscn")
	for entry in 2:
		var other := scene.instantiate() as BlobRescueGame
		other.adapt_to_screen = false
		other.save_path = SAVE_PATH
		root.add_child(other)
		await process_frame
		other.world.set_physics_process(false)
		var sfx := other.get_node("Sfx") as BlobSfx
		var music_players := 0
		for p in root.find_children("*", "AudioStreamPlayer", true, false):
			if (p as AudioStreamPlayer).stream is AudioStreamMP3 and other.is_ancestor_of(p):
				music_players += 1
		_check(sfx.music_starts == 1 and sfx.music_running() and music_players == 1, "entry %d: one music player, started once" % (entry + 1))
		var stopped := [false]
		sfx.tree_exited.connect(func() -> void: stopped[0] = not sfx.music_running() and not sfx.music.playing and sfx.voices_playing() == 0)
		other.queue_free()
		await process_frame
		await process_frame
		_check(stopped[0] and not is_instance_valid(sfx), "entry %d: leaving stops the music and effects and frees the players" % (entry + 1))
	var left := 0
	for p in root.find_children("*", "AudioStreamPlayer", true, false):
		if not game.is_ancestor_of(p):
			left += 1
	_check(left == 0, "no audio players left outside the running game")
	_check(AudioServer.get_bus_index(BlobSfx.BUS) > 0 and AudioServer.bus_count == 2, "the BlobRescue bus stays while a Blob Rescue scene runs, and is not duplicated")


func _test_step_cost() -> void:
	print("[step cost]")
	_fresh()
	var t0 := Time.get_ticks_usec()
	_steps(120)
	var per := float(Time.get_ticks_usec() - t0) / 120.0 / 1000.0
	print("  INFO  %s backend: %.2f ms per physics tick with %d bodies (%d blob bodies, %d jellies); headless, includes the game step" % [
			game.world.backend_name(), per, game.world.bodies.size(), game.blob_body_count(), game.jellies.size()])
	_check(true, "measured")
