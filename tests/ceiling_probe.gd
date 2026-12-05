extends SceneTree
## Deformation probe for the puzzle mode's sticky ceiling (Construction Puzzle
## Phase 1, SESSION-022). A measuring tool, not a pass/fail test.
##
## Run:  Godot_console.exe --headless --path . --script res://tests/ceiling_probe.gd
##           [-- physics=gdscript|rust] [out=<dir>] [configs=cap3,tiered] [tiers=0,1,2,3,4,5,6]
##           [scenarios=shot0,...] [window=3] [rotations=0,15,30,45,90,half,quarter]
##
## The real puzzle scene is instanced and stepped at a fixed 1/60 s (deterministic).
## Configurations (CeilingAdhesion / PuzzleLevel settings):
## - unlimited: no cap, no window (every touching particle, every tick);
## - capN:      uniform pin cap N, window `window` ticks (default 3);
## - tiered:    pin cap 3 for tiers 0-2 and 4 for tiers 3-6
##              (PuzzleLevel.ceiling_pin_caps_by_tier), window `window` ticks;
## - parity:    pin cap 3 for tiers 0, 2, 4, 6 and 4 for tiers 1, 3, 5 (an odd cap
##              where the ring has a particle at the top at spawn, an even cap where two
##              straddle it), window `window` ticks;
## - balanced:  balanced anchors (CeilingAdhesion.balanced, 3..4 anchors), window
##              `window` ticks;
## - balanced23: balanced anchors with 2..3 anchors (a variant for small tiers);
## - off:       ceiling adhesion off (reference).
## Scenarios (20 simulated seconds each; the "probed" jelly is the one measured):
## - shot0, shot10, shotm10: a launcher shot at 0, +10 and -10 deg;
## - up400 / up800 / up1150: spawned at x 240 with its top edge 60 px below the
##   ceiling, moving straight up at that speed (px/s);
## - hit:      shot0, then 3 s later a shot straight up into it from below (tier 1,
##             or tier 0 when the probed jelly is tier 1, so they cannot merge);
## - crowd:    three jellies driven up at 800 px/s side by side, 6 px apart, the
##             probed one in the middle, neighbours of tiers t+1 and t+2 (mod 7);
## - nearwall: driven up at 800 px/s with its edge 15 px from the left wall; at 3 s a
##             second jelly is thrown up-left into it from below (toward the wall);
## - corner:   thrown up-left (-300, -800 px/s) from 5 px off the left wall into the
##             top-left corner.
##
## Rotations: the probed jelly is rebuilt at each rotation (degrees, or "half" /
## "quarter" = half / a quarter of its tier's particle angle 360/n) right after it is
## spawned, keeping its velocity; default 0 only. Run names are scenario@rotation.
##
## Measured on the probed jelly (as in the earlier runs, plus swing, pin bias and
## wall contact):
## - contact = first tick with a ceiling pin; contact point = mean position of the
##   particles touching the ceiling on that tick; impact speed = centroid speed on the
##   tick before; pin arrival = ceiling pins on the contact tick and +1, +2, +3, +5,
##   +10 ticks;
## - bias_ref = mean x of the ceiling pins minus the centroid x on the contact tick
##   (the balanced rule's reference), signed;
## - pins at 20 s: ceiling and wall counts, x offsets of the ceiling pins from the
##   contact point, their span, and their bias (mean offset); lever = centroid x minus
##   the mean x of the ceiling pins at 20 s;
## - area / rest; h/w = bounds height / width (1.0 for the rest circle); edge stretch
##   (largest, smallest); recovered = h/w >= 0.90 and largest stretch <= 1.10 at
##   20 s; rec = last time h/w was below 0.90 ("never" if it ends below);
## - swing: peak-to-peak centroid x (and y) from contact + 1 s to contact + 6 s, and
##   over 15-20 s; settle = last time the centroid moved faster than 1 px/s; speed at
##   20 s;
## - wall: first tick with a wall pin, wall pins at 20 s;
## - penetration: on "near" ticks (some particle's circle top within 2 px of the
##   underside), the largest overlap of a jelly particle circle with a ceiling
##   particle circle (<= 0: none); "none" if there was no near tick;
## - pinned drift (largest move of a pinned particle while pinned), finite state of
##   every body in the world at every tick, attached (any pin at 20 s);
## - hit / nearwall: from the second jelly's launch, pins added, smallest h/w,
##   largest stretch, settle; the second jelly's pins at 20 s;
## - crowd: neighbours' pins at 20 s, interpenetrating particle count between any two
##   of the three at 20 s, merges.
## Output: one line per run on the console; with out=<dir>, summary_<backend>.csv and
## a 0.25 s time series per run (series/<backend>_<config>_t<tier>_<scenario>.csv).

const DT := 1.0 / 60.0
const RUN_SECONDS := 20.0
const SAMPLE_TICKS := 15
const NEAR_PX := 2.0
const RECOVERED_HW := 0.90
const RECOVERED_STRETCH := 1.10
const TIERED_CAPS := [3, 3, 3, 4, 4, 4, 4]
const PARITY_CAPS := [3, 4, 3, 4, 3, 4, 3]
const SAVE_PATH := "user://jellypop_probe_save.cfg"

var game: JellyPuzzleGame
var _out_dir := ""
var _configs: Array[String] = ["cap3", "tiered"]
var _tiers: Array[int] = [0, 1, 2, 3, 4, 5, 6]
var _scenarios: Array[String] = ["shot0", "shot10", "shotm10", "up400", "up800", "up1150", "hit", "crowd", "nearwall", "corner"]
var _window := 3
var _rotations: Array[String] = ["0"]
var _summary := PackedStringArray()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="):
			_out_dir = arg.substr(4)
		elif arg.begins_with("configs="):
			_configs.clear()
			for c in arg.substr(8).split(","):
				_configs.append(c)
		elif arg.begins_with("tiers="):
			_tiers.clear()
			for t in arg.substr(6).split(","):
				_tiers.append(int(t))
		elif arg.begins_with("scenarios="):
			_scenarios.clear()
			for sc in arg.substr(10).split(","):
				_scenarios.append(sc)
		elif arg.begins_with("window="):
			_window = int(arg.substr(7))
		elif arg.begins_with("rotations="):
			_rotations.clear()
			for rot in arg.substr(10).split(","):
				_rotations.append(rot)
	var scene: PackedScene = load("res://scenes/main/jellypop_puzzle.tscn")
	game = scene.instantiate()
	game.adapt_to_screen = false
	game.save_path = SAVE_PATH
	game.rng_seed = 1234
	root.add_child(game)
	await process_frame
	game.world.set_physics_process(false)
	var backend := game.world.backend_name()
	print("physics backend: ", backend)
	print("ceiling underside y %.1f, thickness %.1f, tolerance %.2f, window %d ticks" % [game.level.ceiling_y, game.level.ceiling_thickness, game.level.ceiling_adhesion_tolerance, _window])
	print("")
	_summary.append("config,tier,scenario,rotation_deg,bias_ref,cap,contact_s,impact_speed,hw_contact,pin_arrival,pins_1s,pins_5s,pins_20s,wall_pins_20s,first_wall_pin_s,pin_offsets_x,pin_span,pin_bias,lever_x,area_min,area_20s,hw_min,hw_max,hw_20s,rec_s,recovered,swing_x_early,swing_y_early,swing_x_late,settle_s,speed_20s,stretch_max,stretch_20s,compress_min,near_ticks,overlap_max,drift_max,all_finite,attached_20s,second_pins_added,second_hw_min,second_stretch_max,second_settle_s,second_jelly_pins_20s,crowd_neighbour_pins,crowd_overlap,merges")
	for config in _configs:
		for tier in _tiers:
			for scenario in _scenarios:
				for rot in _rotations:
					var deg := 0.0
					var n := JellyTiers.get_tier(tier).particle_count
					if rot == "half":
						deg = 180.0 / float(n)
					elif rot == "quarter":
						deg = 90.0 / float(n)
					else:
						deg = float(rot)
					_probe(config, tier, scenario, backend, deg, rot)
	if _out_dir != "":
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var f := FileAccess.open(_out_dir.path_join("summary_%s.csv" % backend), FileAccess.WRITE)
		f.store_string("\n".join(_summary) + "\n")
		f.close()
	game.level.ceiling_pin_caps_by_tier = PackedInt32Array()
	game.ceiling.anchor_min = 3
	game.ceiling.anchor_max = 4
	game.queue_free()
	for i in 3:
		await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	quit(0)


## Applies `config` before anything is spawned (per-tier caps are given at spawn).
func _configure(config: String) -> void:
	game.ceiling.enabled = config != "off"
	game.ceiling.pin_cap = 0
	game.ceiling.window_ticks = 0
	game.level.ceiling_pin_caps_by_tier = PackedInt32Array()
	game.ceiling.balanced = false
	if config.begins_with("cap"):
		game.ceiling.pin_cap = int(config.substr(3))
		game.ceiling.window_ticks = _window
	elif config == "tiered":
		game.level.ceiling_pin_caps_by_tier = PackedInt32Array(TIERED_CAPS)
		game.ceiling.window_ticks = _window
	elif config == "parity":
		game.level.ceiling_pin_caps_by_tier = PackedInt32Array(PARITY_CAPS)
		game.ceiling.window_ticks = _window
	elif config == "balanced" or config == "balanced23":
		game.ceiling.balanced = true
		game.ceiling.anchor_min = 3 if config == "balanced" else 2
		game.ceiling.anchor_max = 4 if config == "balanced" else 3
		game.ceiling.window_ticks = _window


func _probe(config: String, tier: int, base_scenario: String, backend: String, rotation_deg: float, rot_name: String) -> void:
	var scenario := base_scenario
	game.restart()
	game.world.gravity = game.config.gravity
	game.set_selected_type(JellyPuzzleGame.JellyType.CLINGER) # every probed jelly sticks (as before the sandbox types)
	_configure(config)
	var r := JellyTiers.get_tier(tier).radius
	var b := JellyPopLevel.BOUNDS
	var second_tier := 0 if tier == 1 else 1
	var neighbours: Array[JellyController] = []
	var jelly: JellyController = null
	match scenario:
		"shot0", "hit":
			game.current_tier = tier
			jelly = game.shoot(0.0)
		"shot10":
			game.current_tier = tier
			jelly = game.shoot(deg_to_rad(10.0))
		"shotm10":
			game.current_tier = tier
			jelly = game.shoot(deg_to_rad(-10.0))
		"up400", "up800", "up1150":
			jelly = game.spawn_jelly(tier, Vector2(240.0, game.level.ceiling_y + 60.0 + r), Vector2(0.0, -float(scenario.substr(2))))
		"crowd":
			var lt := (tier + 1) % 7
			var rt := (tier + 2) % 7
			var lr := JellyTiers.get_tier(lt).radius
			var rr := JellyTiers.get_tier(rt).radius
			jelly = game.spawn_jelly(tier, Vector2(240.0, game.level.ceiling_y + 60.0 + r), Vector2(0.0, -800.0))
			var lx := maxf(240.0 - r - lr - 6.0, b.position.x + lr + 2.0)
			var rx := minf(240.0 + r + rr + 6.0, b.end.x - rr - 2.0)
			neighbours.append(game.spawn_jelly(lt, Vector2(lx, game.level.ceiling_y + 60.0 + lr), Vector2(0.0, -800.0)))
			neighbours.append(game.spawn_jelly(rt, Vector2(rx, game.level.ceiling_y + 60.0 + rr), Vector2(0.0, -800.0)))
		"nearwall":
			jelly = game.spawn_jelly(tier, Vector2(b.position.x + 15.0 + r, game.level.ceiling_y + 60.0 + r), Vector2(0.0, -800.0))
		"corner":
			jelly = game.spawn_jelly(tier, Vector2(b.position.x + 5.0 + r, game.level.ceiling_y + 40.0 + r), Vector2(-300.0, -800.0))
	if jelly == null:
		print("%s t%d %s | could not start" % [config, tier, scenario])
		return
	if rotation_deg != 0.0:
		var sv := jelly.body.mean_step_velocity()
		jelly.body.build(jelly.body.centroid, deg_to_rad(rotation_deg))
		jelly.body.set_step_velocity(sv)
	scenario = "%s@%s" % [base_scenario, rot_name]
	var body := jelly.body
	var ref_x := 0.0
	var ticks := ceili(RUN_SECONDS / DT)
	var second_tick := ceili(3.0 / DT) if base_scenario in ["hit", "nearwall"] else -1
	var second: JellyController = null
	var limit_y := game.level.ceiling_y + game.ceiling.tolerance + body.particle_radius
	var merges_before := game.merges_done

	var contact_tick := -1
	var contact := Vector2.ZERO
	var impact_speed := -1.0
	var hw_contact := -1.0
	var arrival := PackedStringArray()
	var area_min := INF
	var hw_min := INF
	var hw_max := -INF
	var stretch_max := -INF
	var compress_min := INF
	var near_ticks := 0
	var overlap_max := -INF
	var drift_max := 0.0
	var all_finite := true
	var settle_s := 0.0
	var rec_s := 0.0
	var first_wall_s := -1.0
	var pins_at := {}
	var speed_20 := 0.0
	var second_pins_before := 0
	var second_hw_min := INF
	var second_stretch_max := -INF
	var second_settle_s := 0.0
	var early := Rect2()
	var early_set := false
	var late := Rect2()
	var late_set := false
	var series := PackedStringArray(["t,area,hw,pins_ceiling,pins_wall,speed,stretch_max,centroid_x,centroid_y,near,overlap"])
	var pinned_at := {}
	var prev_centroid := body.centroid
	var area := 0.0
	var hw := 0.0
	var edges := Vector2.ZERO

	for tick in range(1, ticks + 1):
		if tick == second_tick:
			second_pins_before = game.ceiling.pinned_count(body) + game.adhesion.pinned_count(body)
			if base_scenario == "hit":
				game.current_tier = second_tier
				second = game.shoot(0.0)
			else:
				var sr := JellyTiers.get_tier(second_tier).radius
				var at := Vector2(body.centroid.x + r * 0.6, body.aabb.end.y + sr + 40.0)
				second = game.spawn_jelly(second_tier, at, Vector2(-250.0, -700.0))
		game.world.step(DT)
		if game.jellies.find(jelly) < 0 or jelly.body == null:
			print("%s t%d %s | probed jelly removed at %.2f s" % [config, tier, scenario, tick * DT])
			return
		var t := tick * DT
		var pins_c := game.ceiling.pinned_count(body)
		var pins_w := game.adhesion.pinned_count(body)
		area = absf(body.compute_signed_area()) / absf(body.rest_area)
		hw = body.aabb.size.y / maxf(body.aabb.size.x, 0.001)
		var speed := body.centroid.distance_to(prev_centroid) / DT
		prev_centroid = body.centroid
		if contact_tick < 0:
			if pins_c > 0:
				contact_tick = tick
				hw_contact = hw
				contact = _touching_mean(body, limit_y)
				ref_x = body.centroid.x
			else:
				impact_speed = speed
		if first_wall_s < 0.0 and pins_w > 0:
			first_wall_s = t
		if contact_tick > 0 and tick - contact_tick in [0, 1, 2, 3, 5, 10]:
			arrival.append(str(pins_c))
		if contact_tick > 0 and tick >= contact_tick + 60 and tick <= contact_tick + 360:
			if not early_set:
				early = Rect2(body.centroid, Vector2.ZERO)
				early_set = true
			early = early.expand(body.centroid)
		if t >= 15.0:
			if not late_set:
				late = Rect2(body.centroid, Vector2.ZERO)
				late_set = true
			late = late.expand(body.centroid)
		edges = _edge_ratios(body)
		var overlap := _ceiling_overlap(body)
		var near := overlap > -INF
		if near:
			near_ticks += 1
			overlap_max = maxf(overlap_max, overlap)
		area_min = minf(area_min, area)
		hw_min = minf(hw_min, hw)
		hw_max = maxf(hw_max, hw)
		stretch_max = maxf(stretch_max, edges.x)
		compress_min = minf(compress_min, edges.y)
		if speed > 1.0:
			settle_s = t
		if hw < RECOVERED_HW:
			rec_s = t
		if second_tick > 0 and tick >= second_tick:
			second_hw_min = minf(second_hw_min, hw)
			second_stretch_max = maxf(second_stretch_max, edges.x)
			if speed > 1.0:
				second_settle_s = t - second_tick * DT
		for other in game.world.bodies:
			if not other.is_state_finite():
				all_finite = false
		for i in body.particle_count:
			if game.ceiling.is_pinned(body, i) or game.adhesion.is_pinned(body, i):
				if not pinned_at.has(i):
					pinned_at[i] = body.positions[i]
				else:
					drift_max = maxf(drift_max, body.positions[i].distance_to(pinned_at[i]))
			elif pinned_at.has(i):
				pinned_at.erase(i)
		for mark in [1.0, 5.0, 20.0]:
			if tick == ceili(mark / DT):
				pins_at[mark] = pins_c
		if tick == ticks:
			speed_20 = speed
		if tick % SAMPLE_TICKS == 0:
			series.append("%.2f,%.4f,%.4f,%d,%d,%.3f,%.4f,%.3f,%.3f,%d,%s" % [t, area, hw, pins_c, pins_w, speed, edges.x,
					body.centroid.x, body.centroid.y, 1 if near else 0, ("%.4f" % overlap) if near else ""])

	# Pin distribution at 20 s.
	var offsets := PackedFloat32Array()
	var pin_x_sum := 0.0
	for i in body.particle_count:
		if game.ceiling.is_pinned(body, i):
			offsets.append(body.positions[i].x - contact.x)
			pin_x_sum += body.positions[i].x
	offsets.sort()
	var offset_text := PackedStringArray()
	var bias := 0.0
	for o in offsets:
		offset_text.append("%+.1f" % o)
		bias += o
	var span := offsets[offsets.size() - 1] - offsets[0] if offsets.size() > 0 else 0.0
	bias = bias / offsets.size() if offsets.size() > 0 else 0.0
	var lever := body.centroid.x - pin_x_sum / offsets.size() if offsets.size() > 0 else 0.0
	var bias_ref := pin_x_sum / offsets.size() - ref_x if offsets.size() > 0 else 0.0
	var pins_w20 := game.adhesion.pinned_count(body)
	var attached := game.ceiling.pinned_count(body) + pins_w20 > 0
	var recovered := hw >= RECOVERED_HW and edges.x <= RECOVERED_STRETCH
	var rec_text := "never" if hw < RECOVERED_HW else "%.2f" % rec_s
	var second_pins := ""
	if second != null:
		second_pins = str(game.ceiling.pinned_count(second.body) + game.adhesion.pinned_count(second.body)) if second.body != null else "removed"
	var crowd_pins := ""
	var crowd_overlap := 0
	if not neighbours.is_empty():
		var np := PackedStringArray()
		var group: Array[SoftBody2D] = [body]
		for nb in neighbours:
			np.append(str(game.ceiling.pinned_count(nb.body) + game.adhesion.pinned_count(nb.body)) if nb.body != null else "removed")
			if nb.body != null:
				group.append(nb.body)
		crowd_pins = ";".join(np)
		for i in group.size():
			for j in group.size():
				if i != j:
					crowd_overlap += _inside_count(group[i], group[j])
	var merges := game.merges_done - merges_before
	var overlap_text := "none" if near_ticks == 0 else "%.4f" % overlap_max
	var cap := game.ceiling.pin_cap_for(body)
	var extra := ""
	if second_tick > 0:
		extra += " | 2nd: +%d pins, h/w min %.3f, stretch %.3f, settle %.2f s, its pins %s" % [
			game.ceiling.pinned_count(body) + pins_w20 - second_pins_before, second_hw_min, second_stretch_max, second_settle_s, second_pins]
	if not neighbours.is_empty():
		extra += " | crowd: neighbour pins %s, overlap %d, merges %d" % [crowd_pins, crowd_overlap, merges]
	print("%-8s t%d %-16s cap %d bias_ref %+.2f | contact %.2f s %4.0f px/s h/w %.3f | arrival %s | pins %d/%d/%d wall %d (first %.2f s) at %s span %.1f bias %+.1f lever %+.1f | area %.3f..%.3f | h/w %.3f..%.3f end %.3f rec %s %s | swing x %.1f y %.1f late %.2f settle %.2f v20 %.3f | stretch %.3f end %.3f compress %.3f | overlap %s (%d) | drift %.4f | finite %s | attached %s%s" % [
		config, tier, scenario, cap, bias_ref, contact_tick * DT if contact_tick > 0 else -1.0, impact_speed if contact_tick > 0 else -1.0, hw_contact,
		",".join(arrival) if not arrival.is_empty() else "-", pins_at[1.0], pins_at[5.0], pins_at[20.0], pins_w20, first_wall_s,
		" ".join(offset_text) if not offset_text.is_empty() else "-", span, bias, lever,
		area_min, area, hw_min, hw_max, hw, rec_text, "RECOVERED" if recovered else "NOT-RECOVERED",
		early.size.x, early.size.y, late.size.x, settle_s, speed_20, stretch_max, edges.x, compress_min,
		overlap_text, near_ticks, drift_max, "yes" if all_finite else "NO", "yes" if attached else "NO", extra])
	_summary.append("%s,%d,%s,%.3f,%.3f,%d,%.4f,%.1f,%.4f,%s,%d,%d,%d,%d,%.2f,%s,%.2f,%.2f,%.2f,%.4f,%.4f,%.4f,%.4f,%.4f,%s,%s,%.2f,%.2f,%.3f,%.2f,%.4f,%.4f,%.4f,%.4f,%d,%s,%.5f,%s,%s,%s,%s,%s,%s,%s,%s,%d,%d" % [
		config, tier, scenario, rotation_deg, bias_ref, cap, contact_tick * DT if contact_tick > 0 else -1.0, impact_speed if contact_tick > 0 else -1.0, hw_contact,
		";".join(arrival), pins_at[1.0], pins_at[5.0], pins_at[20.0], pins_w20, first_wall_s, ";".join(offset_text), span, bias, lever,
		area_min, area, hw_min, hw_max, hw, rec_text, "yes" if recovered else "no",
		early.size.x, early.size.y, late.size.x, settle_s, speed_20, stretch_max, edges.x, compress_min,
		near_ticks, overlap_text, drift_max, "yes" if all_finite else "no", "yes" if attached else "no",
		str(game.ceiling.pinned_count(body) + pins_w20 - second_pins_before) if second_tick > 0 else "",
		("%.4f" % second_hw_min) if second_tick > 0 else "", ("%.4f" % second_stretch_max) if second_tick > 0 else "",
		("%.2f" % second_settle_s) if second_tick > 0 else "", second_pins, crowd_pins, crowd_overlap if not neighbours.is_empty() else 0, merges])
	if _out_dir != "":
		var dir := _out_dir.path_join("series")
		DirAccess.make_dir_recursive_absolute(dir)
		var f := FileAccess.open(dir.path_join("%s_%s_t%d_%s.csv" % [backend, config, tier, scenario]), FileAccess.WRITE)
		f.store_string("\n".join(series) + "\n")
		f.close()


## Mean position of the particles of `body` touching the ceiling (centre y <= limit_y).
func _touching_mean(body: SoftBody2D, limit_y: float) -> Vector2:
	var sum := Vector2.ZERO
	var k := 0
	for p in body.positions:
		if p.y <= limit_y:
			sum += p
			k += 1
	return sum / float(k) if k > 0 else Vector2.ZERO


## Number of particles of `a` inside the particle polygon of `b`.
func _inside_count(a: SoftBody2D, b: SoftBody2D) -> int:
	var n := 0
	for p in a.positions:
		if Geometry2D.is_point_in_polygon(p, b.positions):
			n += 1
	return n


## (largest, smallest) perimeter edge length / rest length.
func _edge_ratios(body: SoftBody2D) -> Vector2:
	var n := body.particle_count
	var pos := body.positions
	var rest := body.rest_offsets
	var hi := -INF
	var lo := INF
	for i in n:
		var j := (i + 1) % n
		var ratio := pos[i].distance_to(pos[j]) / maxf(rest[i].distance_to(rest[j]), 0.001)
		hi = maxf(hi, ratio)
		lo = minf(lo, ratio)
	return Vector2(hi, lo)


## On a "near" tick (some particle's circle top within NEAR_PX of the underside), the
## largest overlap (px) of a jelly particle's circle with a ceiling particle's circle
## (<= 0: no penetration). -INF on other ticks: not measured (no contact possible).
func _ceiling_overlap(body: SoftBody2D) -> float:
	var ceiling := game.ceiling_body
	var y_near := game.level.ceiling_y + NEAR_PX
	if ceiling == null or body.aabb.position.y > y_near:
		return -INF
	var worst := -INF
	var reach := body.particle_radius + ceiling.particle_radius
	var cpos := ceiling.positions
	for p in body.positions:
		if p.y - body.particle_radius > y_near:
			continue
		for q in cpos:
			worst = maxf(worst, reach - p.distance_to(q))
	return worst
