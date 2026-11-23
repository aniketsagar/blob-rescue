extends SceneTree
## Regression tests for jelly-vs-jelly interpenetration while dragging.
##
## Reproduces the "pulling a jelly out of a pile tangles it with the jellies above"
## bug and defines what correct behaviour looks like. Deterministic: fixed spawn
## positions (plus seeded jitter), default physics parameters, fixed dt = 1/60 and
## analytic pointer trajectories driven straight into world.grab (the same calls
## JellyLab makes from mouse events).
##
## Run:  Godot_console.exe --headless --path . --script res://tests/run_collision_tests.gd
##       add  -- quick   to run a reduced matrix (one speed, one seed, 3 grabbed jellies)
##       add  grab_factor=X  to set world.grab.max_step_factor (0 = limiter off, the
##                           pre-Step-2 behaviour, for A/B comparison with the baseline)
##       add  recovery=X     to set world.recovery_cap_factor (0 = penetration recovery
##                           off, the pre-Step-3 behaviour, for A/B comparison)
##       add  passes=N       to set world.contact_passes (contact passes per substep)
##       add  rpasses=N      to set world.recovery_passes (recovery runs per contact pass)
##       add  shell=X        to set world.shell_target_factor (edge-skin contact experiment, 0 = off)
##       add  only=3,7       run only the listed test groups
##       add  spawnlegacy    spawn-spam test uses the pre-Step-3 spawn (no validation)
## Exit code 0 = all passed, 1 = failures.
##
## Three phases are kept apart on purpose:
##   during drag   bounded, temporary penetration is acceptable
##   after release embedded particles must recover
##   after settle  negligible overlap and stable velocities
##
## THRESHOLDS ARE PROVISIONAL. They were proposed before any measurement and will be
## finalised against the recorded baseline (docs/session-log/reports/SESSION-002.md).

const Metrics := preload("res://tests/collision_metrics.gd")

const DT := 1.0 / 60.0
const SETTLE_TICKS := 480           # 8 s for a freshly spawned pile
const RELEASE_TICKS := 600          # 10 s of settling after release
const DRAG_TICKS := 120             # 2 s of pointer motion
const SEEDS := [1, 2, 3]
const DRAG_SPEEDS := [20.0, 40.0, 80.0, 160.0]   # pointer speed in px per tick
const FIXED_RELEASE_SPEED := 40.0

# --- provisional thresholds ---
const MAX_DEPTH_SETTLED := 1.0          # px, after settle / release
const MAX_OVERLAP_RATIO_SETTLED := 0.005
const MAX_DEPTH_DRAG_FACTOR := 1.0      # x particle_radius, during drag (owner decision, Step 2:
										# a provisional diagnostic, not the final criterion)
const MAX_REACH_TICKS := 84             # 2 x the 42-tick baseline for a 300 px pointer jump
const SETTLED_MEAN_SPEED := 0.05        # px per substep
const SETTLED_MAX_SPEED := 0.5
const MAX_SPEED_FACTOR := 3.0           # x particle_radius, any particle, any time

var _lab: JellyLab
var _failures := 0
var _quick := false
var _grab_factor := -1.0  # < 0: keep the GrabConstraint default
var _recovery := -1.0     # < 0: keep the SoftBodyWorld default
var _passes := 0          # 0: keep the SoftBodyWorld default
var _rpasses := 0         # 0: keep the SoftBodyWorld default
var _shell := -1.0        # < 0: keep the SoftBodyWorld default
var _spawn_legacy := false
var _only: Array[int] = []
var _started_msec := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "quick":
			_quick = true
		elif arg.begins_with("grab_factor="):
			_grab_factor = float(arg.trim_prefix("grab_factor="))
		elif arg.begins_with("recovery="):
			_recovery = float(arg.trim_prefix("recovery="))
		elif arg.begins_with("passes="):
			_passes = int(arg.trim_prefix("passes="))
		elif arg.begins_with("shell="):
			_shell = float(arg.trim_prefix("shell="))
		elif arg.begins_with("rpasses="):
			_rpasses = int(arg.trim_prefix("rpasses="))
		elif arg.begins_with("only="):
			for part in arg.trim_prefix("only=").split(","):
				_only.append(int(part))
		elif arg == "spawnlegacy":
			_spawn_legacy = true
	_run.call_deferred()


func _run() -> void:
	_started_msec = Time.get_ticks_msec()
	_lab = (load("res://scenes/main/jelly_lab.tscn") as PackedScene).instantiate()
	root.add_child(_lab)
	await process_frame
	_lab.world.paused = true # the tests step the world manually
	if _grab_factor >= 0.0:
		_lab.world.grab.max_step_factor = _grab_factor
	if _recovery >= 0.0:
		_lab.world.recovery_cap_factor = _recovery
	if _passes > 0:
		_lab.world.contact_passes = _passes
	if _rpasses > 0:
		_lab.world.recovery_passes = _rpasses
	if _shell >= 0.0:
		_lab.world.shell_target_factor = _shell
	print("grab.max_step_factor = %.2f  recovery_cap_factor = %.2f  contact_passes = %d  recovery_passes = %d  shell = %.2f  spawn = %s" % [
		_lab.world.grab.max_step_factor, _lab.world.recovery_cap_factor, _lab.world.contact_passes, _lab.world.recovery_passes, _lab.world.shell_target_factor,
		"legacy" if _spawn_legacy else "validated"])

	if _wants(1): _test_1_settled_pile()
	if _wants(2): _test_2_slow_drag_out_of_pile()
	if _wants(3): _test_3_fast_drags()
	if _wants(4): _test_4_release_settles()
	if _wants(5): _test_5_repeated_drags()
	if _wants(6): _test_6_bounce_and_stacking()
	if _wants(7): _test_7_every_jelly_selectable()
	if _wants(8): _test_8_spawn_spam()
	if _wants(9): _test_9_geometry_edge_cases()

	print("")
	print("native Geometry2D.is_point_in_polygon vs exact test: %d false positives, %d false negatives (diagnostic)" % [
		Metrics.native_false_positives, Metrics.native_false_negatives])
	print("elapsed %.1f s" % ((Time.get_ticks_msec() - _started_msec) / 1000.0))
	if _failures == 0:
		print("ALL COLLISION TESTS PASSED")
	else:
		print("%d COLLISION CHECK(S) FAILED" % _failures)
	quit(1 if _failures > 0 else 0)


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

func _wants(test_number: int) -> bool:
	return _only.is_empty() or test_number in _only


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  PASS  ", message)
	else:
		print("  FAIL  ", message)
		_failures += 1


func _info(message: String) -> void:
	print("  info  ", message)


func _steps(count: int) -> void:
	for i in count:
		_lab.world.step(DT)


func _bodies() -> Array:
	return _lab.world.bodies


func _particle_radius() -> float:
	return (_bodies()[0] as SoftBody2D).particle_radius


## Builds a 12-jelly pile (4 rows of 3, alternating offsets) from fixed positions with
## seeded jitter, then lets it settle. Deterministic for a given seed.
func _build_pile(seed_value: int, settle_ticks: int = SETTLE_TICKS) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_lab.reset_lab()
	var positions: Array[Vector2] = []
	for row in 4:
		var xs := [90.0, 240.0, 390.0] if row % 2 == 0 else [150.0, 300.0, 410.0]
		for x in xs:
			positions.append(Vector2(x + rng.randf_range(-6.0, 6.0), 700.0 - row * 125.0 + rng.randf_range(-6.0, 6.0)))
	(_bodies()[0] as SoftBody2D).build(positions[0])
	for i in range(1, positions.size()):
		_lab.spawn_jelly(positions[i])
	_steps(settle_ticks)


## The jelly that has another jelly resting above it, lowest first. Deterministic.
func _lowest_covered_body() -> SoftBody2D:
	var best: SoftBody2D = null
	for b in _bodies():
		var body: SoftBody2D = b
		var covered := false
		for o in _bodies():
			var other: SoftBody2D = o
			if other != body and absf(other.centroid.x - body.centroid.x) < 90.0 and other.centroid.y < body.centroid.y - 40.0:
				covered = true
		if covered and (best == null or body.centroid.y > best.centroid.y):
			best = body
	return best


## Per-run measurements gathered while stepping.
class Run:
	var peak_inside := 0
	var peak_depth := 0.0
	var peak_crossings := 0
	var peak_overlap := 0.0
	var peak_speed := 0.0
	var finite := true
	var entries := 0          # outside -> inside transitions (particle, other body)
	var prev_keys := {}


func _sample(run: Run, tick: int) -> void:
	var bodies := _bodies()
	var s := Metrics.inside_stats(bodies)
	run.peak_inside = maxi(run.peak_inside, int(s["count"]))
	run.peak_depth = maxf(run.peak_depth, float(s["max_depth"]))
	run.peak_speed = maxf(run.peak_speed, Metrics.max_particle_speed(bodies))
	run.finite = run.finite and Metrics.all_finite(bodies)
	var keys := Metrics.inside_keys(bodies)
	for key in keys:
		if not run.prev_keys.has(key):
			run.entries += 1
	run.prev_keys = keys
	if tick % 10 == 0: # the exhaustive edge/area metrics are costlier
		run.peak_crossings = maxi(run.peak_crossings, Metrics.crossings(bodies))
		run.peak_overlap = maxf(run.peak_overlap, Metrics.overlap_area_ratio(bodies))


## Pointer path: alternates "up 400 px" and "sideways 60 px" every 15 ticks and moves
## toward the current goal at `speed` px per tick (a fast mouse is 20+ px/tick).
func _pointer_goal(start: Vector2, tick: int) -> Vector2:
	var goal := start + (Vector2(0, -400) if (tick / 15) % 2 == 0 else Vector2(60, 0))
	return Vector2(clampf(goal.x, 20.0, 460.0), maxf(goal.y, 40.0))


## Grabs `body` at its centroid, drives the pointer for DRAG_TICKS and releases.
## Returns the Run measured during the drag.
func _drag(body: SoftBody2D, speed: float) -> Run:
	var run := Run.new()
	var start := body.centroid
	var pointer := start
	_lab.world.grab.begin(body, start)
	for tick in DRAG_TICKS:
		pointer = pointer.move_toward(_pointer_goal(start, tick), speed)
		_lab.world.grab.target = pointer
		_lab.world.step(DT)
		_sample(run, tick)
	_lab.world.grab.release()
	return run


## Steps after release and returns the Run measured over that period plus the final
## state, and the tick at which the pile first became calm (-1 if it never did).
func _settle(ticks: int) -> Dictionary:
	var run := Run.new()
	var calm_tick := -1
	for tick in ticks:
		_lab.world.step(DT)
		_sample(run, tick)
		if calm_tick < 0 and Metrics.max_mean_speed(_bodies()) < SETTLED_MEAN_SPEED:
			calm_tick = tick
	var end := Metrics.inside_stats(_bodies())
	return {
		"run": run,
		"calm_tick": calm_tick,
		"end_inside": int(end["count"]),
		"end_depth": float(end["max_depth"]),
		"end_crossings": Metrics.crossings(_bodies()),
		"end_overlap": Metrics.overlap_area_ratio(_bodies()),
		"end_mean_speed": Metrics.max_mean_speed(_bodies()),
		"end_max_speed": Metrics.max_particle_speed(_bodies()),
	}


func _fmt_end(s: Dictionary) -> String:
	return "inside=%d depth=%.2f crossings=%d overlap=%.4f meanspeed=%.3f maxspeed=%.2f calm@%d" % [
		s["end_inside"], s["end_depth"], s["end_crossings"], s["end_overlap"],
		s["end_mean_speed"], s["end_max_speed"], s["calm_tick"]]


func _end_is_clean(s: Dictionary) -> bool:
	return int(s["end_inside"]) == 0 and float(s["end_depth"]) <= MAX_DEPTH_SETTLED \
		and float(s["end_overlap"]) <= MAX_OVERLAP_RATIO_SETTLED and int(s["end_crossings"]) == 0


# --------------------------------------------------------------------------
# Tests
# --------------------------------------------------------------------------

## 1. A settled pile has no significant intersections.
func _test_1_settled_pile() -> void:
	print("[1. settled pile has no intersections]")
	for seed_value in (SEEDS.slice(0, 1) if _quick else SEEDS):
		_build_pile(seed_value, 0)
		var run := Run.new()
		for tick in SETTLE_TICKS:
			_lab.world.step(DT)
			_sample(run, tick)
		var end := Metrics.inside_stats(_bodies())
		var overlap := Metrics.overlap_area_ratio(_bodies())
		_info("seed %d: peak during settling inside=%d depth=%.2f | final inside=%d depth=%.2f overlap=%.4f crossings=%d" % [
			seed_value, run.peak_inside, run.peak_depth, end["count"], end["max_depth"], overlap, Metrics.crossings(_bodies())])
		_check(int(end["count"]) == 0 and float(end["max_depth"]) <= MAX_DEPTH_SETTLED and overlap <= MAX_OVERLAP_RATIO_SETTLED,
			"seed %d: settled 12-jelly pile has no interpenetration" % seed_value)
		_check(run.finite, "seed %d: pile state stays finite" % seed_value)


## 2. Dragging slowly out of the pile works, and responsiveness is measured.
func _test_2_slow_drag_out_of_pile() -> void:
	print("[2. slow drag out of the pile]")
	_build_pile(1)
	var body := _lowest_covered_body()
	_check(body != null, "a jelly with another jelly above it exists")
	if body == null:
		return
	var start := body.centroid
	var pointer := start
	var goal := start + Vector2(0, -150)
	var run := Run.new()
	_lab.world.grab.begin(body, start)
	for tick in 90:
		pointer = pointer.move_toward(goal, 4.0) # 240 px/s
		_lab.world.grab.target = pointer
		_lab.world.step(DT)
		_sample(run, tick)
	var follow_gap := body.centroid.distance_to(pointer)
	var rise := start.y - body.centroid.y
	_lab.world.grab.release()
	_info("slow drag: rose %.0f px of 150 | centroid-to-pointer gap %.1f px | peak depth %.2f px, peak inside %d" % [
		rise, follow_gap, run.peak_depth, run.peak_inside])
	_check(rise >= 100.0, "jelly follows a slow pointer (rose %.0f px of 150)" % rise)
	_check(run.peak_depth <= MAX_DEPTH_DRAG_FACTOR * _particle_radius(),
		"peak penetration during slow drag <= %.2f x particle radius (%.2f px)" % [MAX_DEPTH_DRAG_FACTOR, run.peak_depth])
	var settled := _settle(RELEASE_TICKS)
	_info("after release: " + _fmt_end(settled))
	_check(_end_is_clean(settled), "pile is clean after slow drag + release")

	# Responsiveness reference for the later grab limiter: a lone jelly in free air,
	# pointer jumps 300 px up in one tick; count ticks until the centroid is within
	# 30 px of the pointer.
	_lab.reset_lab()
	var lone: SoftBody2D = _bodies()[0]
	lone.build(Vector2(240, 600))
	_steps(120)
	var p0 := lone.centroid
	_lab.world.grab.begin(lone, p0)
	var jump := p0 + Vector2(0, -300)
	var reached := -1
	for tick in 240:
		_lab.world.grab.target = jump
		_lab.world.step(DT)
		if reached < 0 and lone.centroid.distance_to(jump) < 30.0:
			reached = tick
	_lab.world.grab.release()
	_info("responsiveness: 300 px pointer jump, lone jelly reached within 30 px after %d ticks (-1 = never in 240)" % reached)
	_check(reached >= 0 and reached <= MAX_REACH_TICKS,
		"lone jelly reaches a pointer 300 px away within %d ticks (baseline 42; got %d)" % [MAX_REACH_TICKS, reached])


## 3. Rapid drags (up and sideways) must not leave particles embedded after release.
func _test_3_fast_drags() -> void:
	print("[3. fast drags do not leave embedded particles]")
	var speeds: Array = [20.0] if _quick else DRAG_SPEEDS
	var seeds: Array = SEEDS.slice(0, 1) if _quick else SEEDS
	for speed in speeds:
		for seed_value in seeds:
			_build_pile(seed_value)
			var body := _lowest_covered_body()
			if body == null:
				_check(false, "speed %.0f seed %d: found a jelly to drag" % [speed, seed_value])
				continue
			var drag := _drag(body, speed)
			var after := _settle(RELEASE_TICKS)
			var label := "speed %3.0f px/tick seed %d" % [speed, seed_value]
			_info("%s | during drag: peak inside=%d depth=%.2f crossings=%d overlap=%.4f speed=%.1f entries=%d" % [
				label, drag.peak_inside, drag.peak_depth, drag.peak_crossings, drag.peak_overlap, drag.peak_speed, drag.entries])
			_info("%s | after release+10s: %s" % [label, _fmt_end(after)])
			_check(drag.peak_depth <= MAX_DEPTH_DRAG_FACTOR * _particle_radius(),
				"%s: peak penetration during drag %.2f px <= %.2f px" % [label, drag.peak_depth, MAX_DEPTH_DRAG_FACTOR * _particle_radius()])
			_check(_end_is_clean(after), "%s: no residual interpenetration after release" % label)


## 4. After release the pile settles to stable velocities.
func _test_4_release_settles() -> void:
	print("[4. release lets the pile settle]")
	_build_pile(1)
	var body := _lowest_covered_body()
	if body == null:
		_check(false, "found a jelly to drag")
		return
	_drag(body, FIXED_RELEASE_SPEED)
	var after := _settle(RELEASE_TICKS)
	_info(_fmt_end(after))
	_check(int(after["calm_tick"]) >= 0, "pile reaches mean speed < %.2f px/substep within %d ticks (calm@%d)" % [
		SETTLED_MEAN_SPEED, RELEASE_TICKS, after["calm_tick"]])
	_check(float(after["end_mean_speed"]) < SETTLED_MEAN_SPEED and float(after["end_max_speed"]) < SETTLED_MAX_SPEED,
		"final velocities stable (mean %.3f, max %.2f px/substep)" % [after["end_mean_speed"], after["end_max_speed"]])
	_check(_end_is_clean(after), "settled pile is free of interpenetration")


## 5. Repeated rapid drags do not destabilise the simulation.
func _test_5_repeated_drags() -> void:
	print("[5. repeated rapid drags stay stable]")
	_build_pile(2)
	var run := Run.new()
	var drags := 6 if _quick else 20
	for d in drags:
		var order: Array = _bodies().duplicate()
		var body: SoftBody2D = order[(d * 5) % order.size()] # deterministic walk over all bodies
		var start := body.centroid
		var pointer := start
		_lab.world.grab.begin(body, start)
		for tick in 60:
			pointer = pointer.move_toward(_pointer_goal(start, tick), 80.0)
			_lab.world.grab.target = pointer
			_lab.world.step(DT)
			_sample(run, tick)
		_lab.world.grab.release()
		_steps(20)
	var after := _settle(RELEASE_TICKS)
	var bounds := _lab.world.bounds
	var in_bounds := true
	for b in _bodies():
		var body: SoftBody2D = b
		in_bounds = in_bounds and body.aabb.position.x >= bounds.position.x - 1.0 and body.aabb.end.x <= bounds.end.x + 1.0 and body.aabb.end.y <= bounds.end.y + 1.0
	_info("%d drags: peak inside=%d depth=%.2f crossings=%d peak speed=%.1f" % [drags, run.peak_inside, run.peak_depth, run.peak_crossings, run.peak_speed])
	_info("after final release+10s: " + _fmt_end(after))
	_check(run.finite and Metrics.all_finite(_bodies()), "state stays finite through %d rapid drags" % drags)
	_check(in_bounds, "all jellies remain inside the walls and above the floor")
	_check(run.peak_speed <= MAX_SPEED_FACTOR * _particle_radius(),
		"no particle exceeds %.1f x particle radius per substep (peak %.1f px)" % [MAX_SPEED_FACTOR, run.peak_speed])
	_check(_end_is_clean(after) and float(after["end_mean_speed"]) < SETTLED_MEAN_SPEED,
		"pile ends clean and calm after the last release")


## 6. Ordinary bouncing and stacking are unaffected (reference measurements + sanity).
func _test_6_bounce_and_stacking() -> void:
	print("[6. normal bounce and stacking]")
	# A lone jelly dropped from y=200: record rebound height after the first impact.
	_lab.reset_lab()
	var lone: SoftBody2D = _bodies()[0]
	lone.build(Vector2(240, 200))
	var lowest := 0.0
	var apex_after := INF
	var hit := false
	for tick in 240:
		_lab.world.step(DT)
		var y := lone.centroid.y
		if not hit and y < lowest - 1.0:
			hit = true
		if y > lowest:
			lowest = y
		if hit:
			apex_after = minf(apex_after, y)
	var rebound := lowest - apex_after if hit else 0.0
	_info("single drop: lowest centroid y=%.1f, rebound height=%.1f px" % [lowest, rebound])
	_check(hit and rebound > 5.0, "a lone jelly still bounces (rebound %.1f px)" % rebound)

	# Drop a jelly onto a resting 2-high stack: no embedding at impact or afterwards.
	_lab.reset_lab()
	(_bodies()[0] as SoftBody2D).build(Vector2(240, 720))
	_lab.spawn_jelly(Vector2(240, 600))
	_steps(240)
	_lab.spawn_jelly(Vector2(240, 150))
	var run := Run.new()
	for tick in 300:
		_lab.world.step(DT)
		_sample(run, tick)
	var after := _settle(RELEASE_TICKS)
	_info("drop onto stack: peak inside=%d depth=%.2f crossings=%d overlap=%.4f" % [run.peak_inside, run.peak_depth, run.peak_crossings, run.peak_overlap])
	_info("after settle: " + _fmt_end(after))
	_check(run.peak_depth <= MAX_DEPTH_DRAG_FACTOR * _particle_radius(),
		"drop onto stack: peak penetration %.2f px within the bound" % run.peak_depth)
	_check(_end_is_clean(after), "stack is clean after the drop settles")


## 7. The behaviour must not depend on which jelly the pointer grabs.
func _test_7_every_jelly_selectable() -> void:
	print("[7. every jelly can be grabbed without a lasting tangle]")
	var indices: Array = [0, 5, 11] if _quick else range(12)
	for index in indices:
		_build_pile(1)
		var body: SoftBody2D = _bodies()[index]
		var drag := _drag(body, FIXED_RELEASE_SPEED)
		var after := _settle(RELEASE_TICKS)
		var label := "jelly #%d" % index
		_info("%s | during drag: peak inside=%d depth=%.2f | after: %s" % [label, drag.peak_inside, drag.peak_depth, _fmt_end(after)])
		_check(_end_is_clean(after), "%s: clean after drag, release and settle" % label)


## 8. Spawn-spam: the lab is asked to spawn jellies faster than they can fall.
## Reports attempted vs successful spawns, and requires that every accepted spawn
## starts clear of the existing jellies and that the pile ends clean.
func _test_8_spawn_spam() -> void:
	print("[8. spawn-spam (attempted vs successful spawns)]")
	var intervals: Array = [5, 1] if _quick else [60, 20, 5, 1]
	var seeds: Array = SEEDS.slice(0, 1) if _quick else SEEDS
	for interval in intervals:
		for seed_value in seeds:
			seed(seed_value)
			_lab.reset_lab()
			var start_overlap := 0
			var attempts := 0
			var accepted_legacy := 0
			# Always ask for 40 spawns (more than max_jellies) so refusals also occur.
			while attempts < 40:
				attempts += 1
				var before := _bodies().size()
				if _spawn_legacy:
					_legacy_spawn_random()
				else:
					_lab.spawn_random()
				if _bodies().size() > before:
					accepted_legacy += 1
					# Overlap present the instant the new jelly exists (before any step).
					var now := Metrics.inside_stats(_bodies())
					if int(now["count"]) > 0:
						start_overlap += 1
				_steps(interval)
			var run := Run.new()
			for tick in RELEASE_TICKS:
				_lab.world.step(DT)
				_sample(run, tick)
			var end := _settle(0)
			var label := "interval %2d seed %d" % [interval, seed_value]
			if _spawn_legacy:
				_info("%s | legacy spawn: attempted=%d spawned=%d jellies=%d | spawned-overlapping=%d | entries=%d peak inside=%d depth=%.2f | final inside=%d depth=%.2f crossings=%d overlap=%.4f" % [
					label, attempts, accepted_legacy, _bodies().size(), start_overlap, run.entries, run.peak_inside, run.peak_depth,
					end["end_inside"], end["end_depth"], end["end_crossings"], end["end_overlap"]])
			else:
				_info("%s | attempted=%d accepted=%d refused(full)=%d refused(no space)=%d candidates_rejected=%d jellies=%d | spawned-overlapping=%d | entries=%d peak inside=%d depth=%.2f | final inside=%d depth=%.2f crossings=%d overlap=%.4f" % [
					label, _lab.spawn_attempted, _lab.spawn_accepted, _lab.spawn_refused_full, _lab.spawn_refused_no_space, _lab.spawn_candidates_rejected,
					_bodies().size(), start_overlap, run.entries, run.peak_inside, run.peak_depth,
					end["end_inside"], end["end_depth"], end["end_crossings"], end["end_overlap"]])
			_check(start_overlap == 0, "%s: every accepted spawn starts clear of existing jellies (%d overlapped)" % [label, start_overlap])
			_check(_end_is_clean(end) and run.finite, "%s: pile ends clean" % label)


## The spawn rule before Step 3 (AABB check, 12 attempts, overlapping fallback), kept
## only so the baseline failure can be reproduced with `-- spawnlegacy`.
func _legacy_spawn_random() -> void:
	var b := _lab.world.bounds
	var margin := _lab.params.radius + 4.0
	var at := Vector2.ZERO
	for attempt in 12:
		at = Vector2(randf_range(b.position.x + margin, b.end.x - margin), 150.0 - attempt * _lab.params.radius)
		var free := true
		for body in _bodies():
			if (body as SoftBody2D).aabb.grow(margin).has_point(at):
				free = false
		if free:
			break
	_lab.spawn_jelly(at)


## 9. Geometry edge cases of the recovery routine itself (no world stepping):
## particles near vertices, near edge midpoints, deep inside, on a degenerate edge,
## momentum conservation, velocity handling and non-finite input.
func _test_9_geometry_edge_cases() -> void:
	print("[9. recovery geometry edge cases]")
	var params := SoftBodyParams.new()
	var cap: float = _lab.world.recovery_cap_factor
	if cap <= 0.0:
		cap = 0.5 # these unit tests always exercise the routine itself
	var make := func(point: Vector2) -> Array:
		var b := SoftBody2D.new(params, Vector2(240, 400))
		var a := SoftBody2D.new(params, Vector2(540, 400))
		a.positions[0] = point
		a.prev_positions[0] = point
		a.update_bounds()
		b.update_bounds()
		return [a, b]
	var is_outside := func(a: SoftBody2D, b: SoftBody2D) -> bool:
		return not Geometry2D.is_point_in_polygon(a.positions[0], b.positions)
	var recover_n := func(a: SoftBody2D, b: SoftBody2D, calls: int) -> int:
		var total := 0
		for c in calls:
			a.update_bounds()
			b.update_bounds()
			total += CollisionSolver.recover_embedded(a, b, null, cap)
		return total

	# a) Near a vertex: 2 px inside the outline at vertex 5 of B.
	var ref := SoftBody2D.new(params, Vector2(240, 400))
	var vertex: Vector2 = ref.positions[5]
	var outward := (vertex - ref.compute_centroid()).normalized()
	var pair: Array = make.call(vertex - outward * 2.0)
	var a: SoftBody2D = pair[0]
	var b: SoftBody2D = pair[1]
	_check(int(recover_n.call(a, b, 1)) == 1, "particle 2 px inside a vertex is detected and recovered")
	recover_n.call(a, b, 6)
	_check(bool(is_outside.call(a, b)) and a.positions[0].is_finite(), "particle near a vertex ends outside the outline, finite")
	var leave := (a.positions[0] - b.compute_centroid()).dot(outward)
	var start_proj := (vertex - outward * 2.0 - b.compute_centroid()).dot(outward)
	_check(leave > start_proj, "particle near a vertex leaves outward, not through the far side")

	# b) Near an edge midpoint, 5 px inside.
	var mid: Vector2 = (ref.positions[10] + ref.positions[11]) * 0.5
	var mid_out := (mid - ref.compute_centroid()).normalized()
	pair = make.call(mid - mid_out * 5.0)
	a = pair[0]
	b = pair[1]
	recover_n.call(a, b, 8)
	_check(bool(is_outside.call(a, b)), "particle 5 px inside an edge midpoint ends outside after recovery")

	# c) Deep inside (jelly centre): bounded step, then works its way out.
	pair = make.call(Vector2(240, 400))
	a = pair[0]
	b = pair[1]
	var before: Vector2 = a.positions[0]
	recover_n.call(a, b, 1)
	var first_step := a.positions[0].distance_to(before)
	_check(first_step <= a.particle_radius * cap + 0.001,
		"deep particle moves at most the cap per call (%.2f px <= %.2f)" % [first_step, a.particle_radius * cap])
	recover_n.call(a, b, 60)
	_check(bool(is_outside.call(a, b)) and a.positions[0].is_finite(), "particle at the jelly centre exits within 60 calls")

	# d) Degenerate edge: two ring particles of B coincide.
	var dup := ref.positions[0]
	var dup_out := (dup - ref.compute_centroid()).normalized()
	pair = make.call(dup - dup_out * 3.0)
	a = pair[0]
	b = pair[1]
	b.positions[1] = b.positions[0]
	b.prev_positions[1] = b.prev_positions[0]
	recover_n.call(a, b, 8)
	_check(Metrics.all_finite([a, b]), "degenerate (zero-length) edge: state stays finite")

	# e) Momentum conservation, and a tangential velocity is left untouched.
	var tangent := Vector2(-mid_out.y, mid_out.x)
	pair = make.call(mid - mid_out * 4.0)
	a = pair[0]
	b = pair[1]
	a.prev_positions[0] = a.positions[0] - tangent * 1.5
	var pos_a_before: PackedVector2Array = a.positions.duplicate()
	var pos_b_before: PackedVector2Array = b.positions.duplicate()
	var vel_before: Vector2 = a.positions[0] - a.prev_positions[0]
	CollisionSolver.recover_embedded(a, b, null, cap)
	var momentum := Vector2.ZERO
	for i in a.particle_count:
		momentum += (a.positions[i] - pos_a_before[i]) / a.inv_masses[i]
	for i in b.particle_count:
		momentum += (b.positions[i] - pos_b_before[i]) / b.inv_masses[i]
	_check(momentum.length() < 1e-3, "recovery conserves momentum (mass-weighted displacement sum %.5f)" % momentum.length())
	var vel_after: Vector2 = a.positions[0] - a.prev_positions[0]
	_check(vel_after.distance_to(vel_before) < 1e-3, "tangential velocity unchanged (pos and prev translated together)")

	# f) Approaching velocity is removed; separating velocity is preserved.
	pair = make.call(mid - mid_out * 4.0)
	a = pair[0]
	b = pair[1]
	a.prev_positions[0] = a.positions[0] + mid_out * 2.0 # v = -2 n : moving inward
	CollisionSolver.recover_embedded(a, b, null, cap)
	# Relative velocity against the edge point (the edge is pushed inward too, so the
	# particle's absolute velocity is not what is zeroed).
	var edge_v := ((b.positions[10] - b.prev_positions[10]) + (b.positions[11] - b.prev_positions[11])) * 0.5
	var rel := ((a.positions[0] - a.prev_positions[0]) - edge_v).dot(mid_out)
	_check(rel > -0.01, "inward relative velocity is removed (normal component now %.4f)" % rel)
	pair = make.call(mid - mid_out * 4.0)
	a = pair[0]
	b = pair[1]
	a.prev_positions[0] = a.positions[0] - mid_out * 2.0 # v = +2 n : already leaving
	CollisionSolver.recover_embedded(a, b, null, cap)
	edge_v = ((b.positions[10] - b.prev_positions[10]) + (b.positions[11] - b.prev_positions[11])) * 0.5
	rel = ((a.positions[0] - a.prev_positions[0]) - edge_v).dot(mid_out)
	_check(absf(rel - 2.0) < 0.1, "separating velocity preserved (normal component %.3f, expected 2.0)" % rel)

	# g) Non-finite input must not spread NaN to the other body.
	pair = make.call(Vector2(240, 400))
	a = pair[0]
	b = pair[1]
	a.positions[0] = Vector2(NAN, NAN)
	CollisionSolver.recover_embedded(a, b, null, cap)
	_check(Metrics.all_finite([b]), "a NaN particle does not corrupt the other body")

	# g2) A self-crossing outline must not make a far-away particle "recovered".
	pair = make.call(Vector2(240, 200)) # 200 px above B's centre, well outside it
	a = pair[0]
	b = pair[1]
	var swap_tmp: Vector2 = b.positions[2]
	b.positions[2] = b.positions[3]
	b.positions[3] = swap_tmp
	var far_before: Vector2 = a.positions[0]
	var far_count: int = recover_n.call(a, b, 3)
	_check(far_count == 0 and a.positions[0].distance_to(far_before) < 0.001,
		"a particle far outside a self-crossing outline is left alone")

	# h) Mass weighting: a light particle moves more than an 8x heavier jelly.
	var heavy := SoftBodyParams.new()
	heavy.mass = 8.0
	var hb := SoftBody2D.new(heavy, Vector2(240, 400))
	var light := SoftBody2D.new(params, Vector2(540, 400))
	var hv := hb.positions[7]
	var hout := (hv - hb.compute_centroid()).normalized()
	light.positions[0] = hv - hout * 3.0
	light.prev_positions[0] = light.positions[0]
	light.update_bounds()
	hb.update_bounds()
	var hb_before: PackedVector2Array = hb.positions.duplicate()
	var light_before: Vector2 = light.positions[0]
	CollisionSolver.recover_embedded(light, hb, null, cap)
	var moved_light := light.positions[0].distance_to(light_before)
	var moved_heavy := 0.0
	for i in hb.particle_count:
		moved_heavy = maxf(moved_heavy, hb.positions[i].distance_to(hb_before[i]))
	_check(moved_light > moved_heavy, "light particle moves more than the 8x heavier jelly (%.2f vs %.2f px)" % [moved_light, moved_heavy])
