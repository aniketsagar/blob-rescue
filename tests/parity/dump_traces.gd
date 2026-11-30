extends SceneTree
## Records GDScript reference results for the GDScript-versus-Rust parity check.
## Everything is deterministic: fixed positions, seeded generators, dt = 1/60.
##
## Run (see tests/parity/run_parity.ps1, which also replays the traces):
##   Godot_console.exe --headless --path . --script res://tests/parity/dump_traces.gd -- out=<dir>
##       add  quick        shorter whole-step scenarios (1 seed, fewer ticks)
##       add  only=piles,fuzz   run only these groups:
##            piles, drags, lab, spawn, extremes, mixed, bad, fuzz, phases
## The output directory is large (hundreds of MB for the full set); use a temporary one.

const Writer := preload("res://tests/parity/trace_writer.gd")

const DT := 1.0 / 60.0

var _out := ""
var _quick := false
var _only: PackedStringArray = []
var _files := 0
var _ticks := 0

# --- the scenario being recorded ---
var _w: Writer
var _world: SoftBodyWorld


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="):
			_out = arg.trim_prefix("out=")
		elif arg == "quick":
			_quick = true
		elif arg.begins_with("only="):
			_only = arg.trim_prefix("only=").split(",")
	if _out.is_empty():
		push_error("dump_traces: pass -- out=<directory>")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	var started := Time.get_ticks_msec()
	if _wants("piles"): _group_piles()
	if _wants("drags"): _group_collision_drags()
	if _wants("lab"): _group_collision_other()
	if _wants("spawn"): _group_spawn_and_remove()
	if _wants("extremes"): _group_parameter_extremes()
	if _wants("mixed"): _group_mixed_bodies()
	if _wants("bad"): _group_bad_input()
	if _wants("fuzz"): _group_fuzz()
	if _wants("phases"): _group_phases()
	print("wrote %d files, %d recorded ticks, %.1f s -> %s" % [_files, _ticks, (Time.get_ticks_msec() - started) / 1000.0, _out])
	quit(0)


func _wants(group: String) -> bool:
	return _only.is_empty() or group in _only


# --------------------------------------------------------------------------
# Recording helpers: every change to the world goes through one of these.
# --------------------------------------------------------------------------

func _begin(scenario: String) -> void:
	_w = Writer.new()
	if not _w.open(_out.path_join(scenario + ".trace"), "JPT1"):
		quit(2)
		return
	_world = _reference_world()
	_files += 1
	print("recording ", scenario)
	_config()


## A world pinned to the reference solver, whatever the command line asks for.
func _reference_world() -> SoftBodyWorld:
	var world := SoftBodyWorld.new()
	world.use_backend(GDScriptPhysicsBackend.new())
	return world


func _end() -> void:
	_w.close()
	_world.free()


func _config() -> void:
	_w.op(Writer.Op.CONFIG)
	_w.rect(_world.bounds)
	_w.f64(_world.gravity)
	_w.u32(_world.iterations)
	_w.u32(_world.substeps)
	_w.f64(_world.recovery_cap_factor)
	_w.u32(_world.contact_passes)
	_w.u32(_world.recovery_passes)
	_w.f64(_world.shell_target_factor)
	_w.f64(_world.shell_gate_factor)


func _add(center: Vector2, params: SoftBodyParams = null) -> SoftBody2D:
	if params == null:
		params = SoftBodyParams.new()
	var body := SoftBody2D.new(params, center)
	_world.add_body(body)
	_w.op(Writer.Op.ADD)
	_w.params(params)
	_w.vec(center)
	_structure(_world.bodies.size() - 1)
	return body


func _structure(index: int) -> void:
	_w.op(Writer.Op.STRUCTURE)
	_w.u32(index)
	_w.structure(_world.bodies[index])
	_w.state(_world.bodies[index])


func _remove(index: int) -> void:
	_world.remove_body(_world.bodies[index])
	_w.op(Writer.Op.REMOVE)
	_w.u32(index)


func _rebuild(index: int, center: Vector2, initial_rotation: float = 0.0) -> void:
	var body := _world.bodies[index]
	if _world.grab.body == body:
		_release()
	body.build(center, initial_rotation)
	_w.op(Writer.Op.REBUILD)
	_w.u32(index)
	_w.params(body.params)
	_w.vec(center)
	_w.f64(initial_rotation)
	_structure(index)


## Call after editing body.params (live panel edits).
func _params_changed(index: int) -> void:
	_w.op(Writer.Op.PARAMS)
	_w.u32(index)
	_w.params(_world.bodies[index].params)


func _update_mass(index: int) -> void:
	_world.bodies[index].update_mass()
	_w.op(Writer.Op.MASS)
	_w.u32(index)


func _set_particle(index: int, particle: int, pos: Vector2, prev: Vector2, inv_mass: float) -> void:
	var body := _world.bodies[index]
	body.positions[particle] = pos
	body.prev_positions[particle] = prev
	body.inv_masses[particle] = inv_mass
	_w.op(Writer.Op.SET_PARTICLE)
	_w.u32(index)
	_w.u32(particle)
	_w.vec(pos)
	_w.vec(prev)
	_w.f32(inv_mass)


func _grab(index: int, point: Vector2) -> void:
	var ok := _world.grab.begin(_world.bodies[index], point)
	_w.op(Writer.Op.GRAB_BEGIN)
	_w.u32(index)
	_w.vec(point)
	_w.u32(1 if ok else 0)
	_w.u32(_world.grab._indices.size())
	for i in _world.grab._indices:
		_w.u32(i)
	_w.vecs(_world.grab._offsets)
	_w.floats(_world.grab._weights)


func _target(point: Vector2) -> void:
	_world.grab.target = point
	_w.op(Writer.Op.GRAB_TARGET)
	_w.vec(point)


func _release() -> void:
	_world.grab.release()
	_w.op(Writer.Op.GRAB_RELEASE)


func _grab_config(strength: float, max_step_factor: float) -> void:
	_world.grab.strength = strength
	_world.grab.max_step_factor = max_step_factor
	_w.op(Writer.Op.GRAB_CONFIG)
	_w.f64(strength)
	_w.f64(max_step_factor)


func _step(count: int = 1, dt: float = DT) -> void:
	for i in count:
		_world.step(dt)
		_ticks += 1
		_w.op(Writer.Op.STEP)
		_w.f64(dt)
		_w.u32(_world.bodies.size())
		for body in _world.bodies:
			_w.state(body)
		_w.contacts(_world.contacts)
		_w.u32(1 if _world.grab.is_active() else 0)


## The pointer path of tests/run_collision_tests.gd.
func _pointer_goal(start: Vector2, tick: int) -> Vector2:
	var goal := start + (Vector2(0, -400) if (tick / 15) % 2 == 0 else Vector2(60, 0))
	return Vector2(clampf(goal.x, 20.0, 460.0), maxf(goal.y, 40.0))


func _drag(index: int, speed: float, ticks: int) -> void:
	var start := _world.bodies[index].centroid
	var pointer := start
	_grab(index, start)
	for tick in ticks:
		pointer = pointer.move_toward(_pointer_goal(start, tick), speed)
		_target(pointer)
		_step()
	_release()


func _lowest_covered() -> int:
	var best := -1
	for i in _world.bodies.size():
		var body := _world.bodies[i]
		var covered := false
		for other in _world.bodies:
			if other != body and absf(other.centroid.x - body.centroid.x) < 90.0 and other.centroid.y < body.centroid.y - 40.0:
				covered = true
		if covered and (best < 0 or body.centroid.y > _world.bodies[best].centroid.y):
			best = i
	return maxi(best, 0)


## The 12-jelly pile of the collision suite (same generator and positions).
func _collision_pile(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var positions: Array[Vector2] = []
	for row in 4:
		var xs := [90.0, 240.0, 390.0] if row % 2 == 0 else [150.0, 300.0, 410.0]
		for x in xs:
			positions.append(Vector2(x + rng.randf_range(-6.0, 6.0), 700.0 - row * 125.0 + rng.randf_range(-6.0, 6.0)))
	_add(Vector2(240, 240))
	_rebuild(0, positions[0])
	for i in range(1, positions.size()):
		_add(positions[i])


func _grid_position(i: int) -> Vector2:
	var row := i / 3
	var col := i % 3
	var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
	return Vector2(x, 700.0 - row * 125.0)


# --------------------------------------------------------------------------
# Whole-step scenario groups
# --------------------------------------------------------------------------

## Settle, drag the bottom jelly, release, settle, for every required jelly count.
func _group_piles() -> void:
	for count: int in [1, 2, 4, 8, 16, 24, 32]:
		_begin("pile_%02d" % count)
		var shared := SoftBodyParams.new()
		for i in count:
			_add(_grid_position(i), shared)
		_step(120 if _quick else 480)
		_drag(0, 40.0, 120)
		_step(120 if _quick else 600)
		_end()


func _group_collision_drags() -> void:
	for seed_value: int in ([1] if _quick else [1, 2, 3]):
		for speed: float in ([40.0] if _quick else [20.0, 40.0, 80.0, 160.0]):
			_begin("drag_s%d_v%03d" % [seed_value, int(speed)])
			_collision_pile(seed_value)
			_step(480)
			_drag(_lowest_covered(), speed, 120)
			_step(600)
			_end()


func _group_collision_other() -> void:
	# Repeated rapid drags (collision test 5).
	_begin("repeated_drags")
	_collision_pile(2)
	_step(480)
	for d in (6 if _quick else 20):
		var index := (d * 5) % _world.bodies.size()
		var start := _world.bodies[index].centroid
		var pointer := start
		_grab(index, start)
		for tick in 60:
			pointer = pointer.move_toward(_pointer_goal(start, tick), 80.0)
			_target(pointer)
			_step()
		_release()
		_step(20)
	_step(600)
	_end()
	# Every jelly selectable (collision test 7), one pile, all twelve in turn.
	_begin("every_jelly")
	_collision_pile(1)
	_step(480)
	for index in (3 if _quick else 12):
		_drag(index, 40.0, 120)
		_step(120)
	_end()
	# Single drop, then a drop onto a stack (collision test 6).
	_begin("drop_single")
	_add(Vector2(240, 240))
	_rebuild(0, Vector2(240, 200))
	_step(240)
	_end()
	_begin("drop_onto_stack")
	_add(Vector2(240, 240))
	_rebuild(0, Vector2(240, 720))
	_add(Vector2(240, 600))
	_step(240)
	_add(Vector2(240, 150))
	_step(900)
	_end()
	# Slow drag out of the pile and a 300 px pointer jump (collision test 2).
	_begin("slow_drag_and_jump")
	_collision_pile(1)
	_step(480)
	var covered := _lowest_covered()
	var from := _world.bodies[covered].centroid
	var slow := from
	_grab(covered, from)
	for tick in 90:
		slow = slow.move_toward(from + Vector2(0, -150), 4.0)
		_target(slow)
		_step()
	_release()
	_step(300)
	while _world.bodies.size() > 1:
		_remove(_world.bodies.size() - 1)
	_rebuild(0, Vector2(240, 600))
	_step(120)
	var p0 := _world.bodies[0].centroid
	_grab(0, p0)
	for tick in 240:
		_target(p0 + Vector2(0, -300))
		_step()
	_release()
	_step(60)
	_end()


## Spawns at random spots, including on top of other jellies, and removes some.
func _group_spawn_and_remove() -> void:
	for seed_value: int in ([1] if _quick else [1, 2, 3]):
		for interval: int in [1, 5, 20]:
			_begin("spawn_s%d_i%02d" % [seed_value, interval])
			var rng := RandomNumberGenerator.new()
			rng.seed = seed_value * 100 + interval
			var shared := SoftBodyParams.new()
			for n in 16:
				_add(Vector2(rng.randf_range(72.0, 408.0), rng.randf_range(0.0, 200.0)), shared)
				_step(interval)
			_step(180)
			# Remove while a jelly is grabbed, including the grabbed one.
			_grab(5, _world.bodies[5].centroid)
			for n in 6:
				_target(Vector2(rng.randf_range(20.0, 460.0), rng.randf_range(100.0, 700.0)))
				_step(10)
				var victim := rng.randi_range(0, _world.bodies.size() - 1) if n < 5 else 0
				if _world.grab.body == _world.bodies[victim]:
					_release()
				_remove(victim)
				_step(10)
			_release()
			_step(300)
			_end()


func _group_parameter_extremes() -> void:
	var cases: Array = [
		["stiffness_0", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.stiffness = 0.0],
		["stiffness_05", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.stiffness = 0.5],
		["edge_002", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.edge_stiffness = 0.02],
		["edge_1", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.edge_stiffness = 1.0],
		["iterations_1", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void: wl.iterations = 1],
		["iterations_20", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void: wl.iterations = 20],
		["substeps_1", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void: wl.substeps = 1],
		["substeps_8", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void: wl.substeps = 8],
		["gravity_4000", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void: wl.gravity = 4000.0],
		["gravity_0", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void: wl.gravity = 0.0],
		["damping_0", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.damping = 0.0],
		["damping_8", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.damping = 8.0],
		["elasticity_1", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.elasticity = 1.0],
		["friction_1", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.friction = 1.0],
		["mass_02", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.mass = 0.2],
		["mass_10", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.mass = 10.0],
		["particles_8", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.particle_count = 8],
		["particles_40", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.particle_count = 40],
		["pressure_06", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.pressure = 0.6],
		["pressure_14", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void: p.pressure = 1.4],
		["all_soft", func(p: SoftBodyParams, _wl: SoftBodyWorld) -> void:
			p.area_stiffness = 0.0
			p.stiffness = 0.0
			p.bending_stiffness = 0.0],
		["recovery_off", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void: wl.recovery_cap_factor = 0.0],
		["shell_off", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void: wl.shell_target_factor = 0.0],
		["passes_3_4", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void:
			wl.contact_passes = 3
			wl.recovery_passes = 4],
		["narrow_arena", func(_p: SoftBodyParams, wl: SoftBodyWorld) -> void: wl.bounds = Rect2(200.0, -4000.0, 90.0, 4778.0)],
	]
	for c in cases:
		_begin("extreme_" + str(c[0]))
		var shared := SoftBodyParams.new()
		(c[1] as Callable).call(shared, _world)
		_config()
		for i in 5:
			_add(_grid_position(i), shared)
		_step(150)
		_drag(0, 60.0, 90)
		_step(150)
		_end()


## Different sizes, masses and particle counts together, with live parameter edits,
## grab settings and a rebuild of every body.
func _group_mixed_bodies() -> void:
	_begin("mixed")
	var variants: Array = [[54.0, 1.0, 20], [30.0, 0.4, 12], [80.0, 4.0, 32], [40.0, 10.0, 8], [22.5, 0.2, 6], [61.3, 2.7, 25]]
	for i in 12:
		var p := SoftBodyParams.new()
		var variant: Array = variants[i % variants.size()]
		p.radius = variant[0]
		p.mass = variant[1]
		p.particle_count = variant[2]
		p.stiffness = 0.005 + 0.004 * i
		_add(Vector2(100.0 + (i % 3) * 140.0, 700.0 - (i / 3) * 150.0), p)
	_step(300)
	_drag(0, 40.0, 120)
	_step(60)
	for i in _world.bodies.size():
		_world.bodies[i].params.mass *= 1.7
		_params_changed(i)
		_update_mass(i)
	_step(60)
	for i in _world.bodies.size():
		_world.bodies[i].params.edge_stiffness = 0.8
		_world.bodies[i].params.damping = 0.3
		_params_changed(i)
	_grab_config(0.9, 0.0)
	_drag(3, 160.0, 120)
	_grab_config(0.1, 0.25)
	_drag(7, 80.0, 90)
	for i in _world.bodies.size():
		_world.bodies[i].params.particle_count = 14 + i
		_rebuild(i, _world.bodies[i].centroid, 0.13 * i)
	_step(300)
	_world.gravity = 300.0
	_world.iterations = 3
	_world.substeps = 6
	_config()
	_drag(2, 40.0, 90)
	_step(120)
	_step(20, 1.0 / 30.0)
	_step(20, 1.0 / 144.0)
	_step(2, 1.0)
	_step(60)
	_end()


## Non-finite, degenerate and out-of-range input.
func _group_bad_input() -> void:
	for kind: String in ["nan_x", "nan_y", "inf_x", "neg_inf_y", "nan_prev"]:
		_begin("bad_" + kind)
		var shared := SoftBodyParams.new()
		for i in 8:
			_add(_grid_position(i), shared)
		_step(120)
		_grab(3, _world.bodies[3].centroid)
		var pos := _world.bodies[3].positions[4]
		var prev := _world.bodies[3].prev_positions[4]
		match kind:
			"nan_x": pos.x = NAN
			"nan_y": pos.y = NAN
			"inf_x": pos.x = INF
			"neg_inf_y": pos.y = -INF
			"nan_prev": prev.x = NAN
		_set_particle(3, 4, pos, prev, _world.bodies[3].inv_masses[4])
		_step(240)
		_end()
	_begin("bad_degenerate")
	var shared := SoftBodyParams.new()
	for i in 6:
		_add(_grid_position(i), shared)
	_step(60)
	for k in _world.bodies[0].particle_count:
		_set_particle(0, k, Vector2(240, 500), Vector2(240, 500), _world.bodies[0].inv_masses[k])
	_step(60)
	_set_particle(1, 3, _world.bodies[1].positions[4], _world.bodies[1].prev_positions[4], _world.bodies[1].inv_masses[3])
	_set_particle(2, 0, _world.bodies[2].positions[0], _world.bodies[2].positions[0], 0.0)
	_set_particle(2, 1, _world.bodies[2].positions[1], _world.bodies[2].positions[1], 0.0)
	for k in _world.bodies[4].particle_count:
		_set_particle(4, k, _world.bodies[4].positions[k], _world.bodies[4].prev_positions[k], 0.0)
	_step(120)
	_grab(2, _world.bodies[2].centroid)
	_target(Vector2(-500, -500))
	_step(60)
	_target(Vector2(5000, 5000))
	_step(60)
	_release()
	_step(60)
	_end()
	_begin("bad_settings")
	var odd := SoftBodyParams.new()
	odd.particle_count = 1
	odd.mass = 0.0
	_world.iterations = 0
	_world.substeps = 0
	_config()
	for i in 4:
		_add(Vector2(200.0 + 3.0 * i, 400.0), odd)
	_step(120)
	_end()
	_begin("bad_overlapping_spawns")
	for i in 8:
		_add(Vector2(240.0 + i * 0.5, 500.0))
	_step(600)
	_end()


## Random operations on random worlds.
func _group_fuzz() -> void:
	for seed_value in (2 if _quick else 12):
		_begin("fuzz_%02d" % seed_value)
		var rng := RandomNumberGenerator.new()
		rng.seed = 9000 + seed_value
		for i in 8:
			_add(_grid_position(i), _random_params(rng))
		for tick in (400 if _quick else 900):
			var roll := rng.randi_range(0, 99)
			if roll < 2 and _world.bodies.size() < 16:
				_add(Vector2(rng.randf_range(30.0, 450.0), rng.randf_range(-100.0, 600.0)), _random_params(rng))
			elif roll < 3 and _world.bodies.size() > 2:
				var victim := rng.randi_range(0, _world.bodies.size() - 1)
				if _world.grab.body == _world.bodies[victim]:
					_release()
				_remove(victim)
			elif roll < 8:
				var index := rng.randi_range(0, _world.bodies.size() - 1)
				var point := _world.bodies[index].centroid + Vector2(rng.randf_range(-60.0, 60.0), rng.randf_range(-60.0, 60.0))
				if point.is_finite():
					_grab(index, point)
			elif roll < 10:
				_release()
			elif roll < 11:
				var index := rng.randi_range(0, _world.bodies.size() - 1)
				var particle := rng.randi_range(0, _world.bodies[index].particle_count - 1)
				var jump := Vector2(rng.randf_range(-150.0, 150.0), rng.randf_range(-150.0, 150.0))
				_set_particle(index, particle, _world.bodies[index].positions[particle] + jump,
						_world.bodies[index].prev_positions[particle], _world.bodies[index].inv_masses[particle])
			elif roll < 12:
				var index := rng.randi_range(0, _world.bodies.size() - 1)
				var p := _world.bodies[index].params
				p.stiffness = rng.randf_range(0.0, 0.2)
				p.elasticity = rng.randf()
				p.friction = rng.randf()
				_params_changed(index)
			if _world.grab.is_active():
				_target(Vector2(rng.randf_range(-100.0, 580.0), rng.randf_range(-200.0, 900.0)))
			_step()
		_release()
		_step(120)
		_end()


func _random_params(rng: RandomNumberGenerator) -> SoftBodyParams:
	var p := SoftBodyParams.new()
	if rng.randf() < 0.5:
		return p
	p.particle_count = rng.randi_range(6, 36)
	p.radius = rng.randf_range(15.0, 90.0)
	p.mass = rng.randf_range(0.1, 12.0)
	p.stiffness = rng.randf_range(0.0, 0.3)
	p.edge_stiffness = rng.randf()
	p.bending_stiffness = rng.randf()
	p.area_stiffness = rng.randf()
	p.pressure = rng.randf_range(0.5, 1.5)
	p.damping = rng.randf_range(0.0, 6.0)
	p.elasticity = rng.randf()
	p.friction = rng.randf()
	return p


# --------------------------------------------------------------------------
# Single-phase cases: each solver function from identical input.
# --------------------------------------------------------------------------

func _group_phases() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	_w = Writer.new()
	if not _w.open(_out.path_join("phases.phase"), "JPP1"):
		quit(2)
		return
	_files += 1
	print("recording phases")
	var sources := _source_states()
	var cases := 600 if _quick else 6000
	for n in cases:
		_phase_case(rng, sources, n)
	for n in (4000 if _quick else 60000):
		_polygon_case(rng, sources, n)
	for n in 3000:
		var k := rng.randf_range(-0.2, 1.2)
		var iterations := rng.randi_range(-1, 30)
		_w.op(Writer.PhaseOp.STIFFNESS)
		_w.f64(k)
		_w.u32(maxi(iterations, 0))
		_w.f64(ConstraintSolver.iteration_stiffness(k, maxi(iterations, 0)))
	_w.close()


## Body states taken from a running, dragged pile.
func _source_states() -> Array:
	var world := _reference_world()
	var shared := SoftBodyParams.new()
	for i in 12:
		world.add_body(SoftBody2D.new(shared, _grid_position(i)))
	var out: Array = []
	for tick in 600:
		if tick == 300:
			world.grab.begin(world.bodies[0], world.bodies[0].centroid)
		if tick >= 300:
			world.grab.target = _pointer_goal(Vector2(90, 700), tick - 300)
		world.step(DT)
		if tick % 12 == 0:
			var frame: Array = []
			for body in world.bodies:
				frame.append([body.positions.duplicate(), body.prev_positions.duplicate()])
			out.append(frame)
	world.free()
	return out


func _phase_pair(rng: RandomNumberGenerator, sources: Array, n: int) -> Array[SoftBody2D]:
	var out: Array[SoftBody2D] = []
	var frame: Array = sources[rng.randi_range(0, sources.size() - 1)]
	var first := rng.randi_range(0, frame.size() - 1)
	for which in 2:
		var params := SoftBodyParams.new() if n % 3 == 0 else _random_params(rng)
		var from_source := n % 3 != 1
		if from_source:
			params.particle_count = 20
			params.radius = 54.0
		var body := SoftBody2D.new(params, Vector2(240.0 + (which * rng.randf_range(0.0, 140.0)), rng.randf_range(300.0, 790.0)))
		if from_source:
			var pick: Array = frame[(first + which * rng.randi_range(1, frame.size() - 1)) % frame.size()]
			var pos: PackedVector2Array = pick[0]
			var prev: PackedVector2Array = pick[1]
			var shift := Vector2.ZERO
			if which == 1 and rng.randf() < 0.6:
				# Move the second body onto the first so that they interpenetrate.
				shift = out[0].compute_centroid() - _centre(pos) + Vector2(rng.randf_range(-110.0, 110.0), rng.randf_range(-110.0, 110.0))
			for i in body.particle_count:
				body.positions[i] = pos[i] + shift
				body.prev_positions[i] = prev[i] + shift
		var noise: float = [0.0, 0.3, 4.0, 40.0][rng.randi_range(0, 3)]
		for i in body.particle_count:
			body.positions[i] += Vector2(rng.randf_range(-noise, noise), rng.randf_range(-noise, noise))
			body.prev_positions[i] += Vector2(rng.randf_range(-noise, noise), rng.randf_range(-noise, noise)) * 0.5
		var m := body.particle_count
		if rng.randf() < 0.10:
			body.positions[rng.randi_range(0, m - 1)] = body.positions[rng.randi_range(0, m - 1)]
		if rng.randf() < 0.10:
			body.inv_masses[rng.randi_range(0, m - 1)] = 0.0
		if rng.randf() < 0.02:
			for i in m:
				body.inv_masses[i] = 0.0
		if rng.randf() < 0.04:
			var bad: float = [NAN, INF, -INF][rng.randi_range(0, 2)]
			var target := rng.randi_range(0, m - 1)
			if rng.randf() < 0.5:
				body.positions[target] = Vector2(bad, body.positions[target].y)
			else:
				body.positions[target] = Vector2(body.positions[target].x, bad)
		out.append(body)
	return out


func _centre(points: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for p in points:
		sum += p
	return sum / float(points.size())


func _expect(pair: Array[SoftBody2D], result: int, contacts: CollisionSolver.ContactBuffer) -> void:
	_w.u32(result)
	for body in pair:
		_w.state(body)
	_w.contacts(contacts)


func _phase_case(rng: RandomNumberGenerator, sources: Array, n: int) -> void:
	var pair := _phase_pair(rng, sources, n)
	var contacts := CollisionSolver.ContactBuffer.new()
	var bounds := Rect2(14.0, -4000.0, 452.0, 4778.0)
	if rng.randf() < 0.1:
		bounds = Rect2(rng.randf_range(0.0, 200.0), -4000.0, rng.randf_range(10.0, 300.0), rng.randf_range(4300.0, 4800.0))
	var a := pair[0]
	var b := pair[1]

	_w.op(Writer.PhaseOp.LOAD)
	for body in pair:
		_w.params(body.params)
		_w.structure(body)
		_w.state(body)

	_w.op(Writer.PhaseOp.UPDATE_DERIVED)
	for body in pair:
		body.update_derived()
	_expect(pair, 0, contacts)

	var gravity := Vector2(0.0, rng.randf_range(0.0, 4000.0))
	var dt := 1.0 / float(rng.randi_range(30, 480))
	var max_step := a.particle_radius * rng.randf_range(0.05, 1.5)
	_w.op(Writer.PhaseOp.INTEGRATE)
	_w.vec(gravity)
	_w.f64(dt)
	_w.f64(max_step)
	for body in pair:
		VerletIntegrator.integrate(body, gravity, dt, max_step)
	_expect(pair, 0, contacts)

	contacts.clear()
	_w.op(Writer.PhaseOp.BOUNDS_RESPONSE)
	_w.rect(bounds)
	for body in pair:
		CollisionSolver.resolve_bounds_with_response(body, bounds, contacts)
	_expect(pair, 0, contacts)
	contacts.clear()

	var k := rng.randf_range(-0.1, 1.1)
	_w.op(Writer.PhaseOp.BENDING)
	_w.f64(k)
	for body in pair:
		body.bend_constraints.solve(body, k)
	_expect(pair, 0, contacts)

	k = rng.randf_range(-0.05, 0.6)
	_w.op(Writer.PhaseOp.SHAPE)
	_w.f64(k)
	for body in pair:
		body.shape_constraint.solve(body, k)
	_expect(pair, 0, contacts)

	k = rng.randf_range(0.0, 1.0)
	_w.op(Writer.PhaseOp.EDGES)
	_w.f64(k)
	for body in pair:
		body.edge_constraints.solve(body, k)
	_expect(pair, 0, contacts)

	k = rng.randf_range(0.0, 1.0)
	var pressure := rng.randf_range(0.5, 1.5)
	_w.op(Writer.PhaseOp.AREA)
	_w.f64(k)
	_w.f64(pressure)
	for body in pair:
		body.area_constraint.solve(body, k, pressure)
	_expect(pair, 0, contacts)

	_w.op(Writer.PhaseOp.PROJECT)
	_w.rect(bounds)
	for body in pair:
		CollisionSolver.project_bounds(body, bounds)
	_expect(pair, 0, contacts)

	_w.op(Writer.PhaseOp.UPDATE_DERIVED)
	for body in pair:
		body.update_derived()
	_expect(pair, 0, contacts)

	# Pair contacts, with candidate collection.
	var gate_factor := rng.randf_range(0.0, 1.2)
	var gate := (a.particle_radius + b.particle_radius) * gate_factor
	var shell := CollisionSolver.ShellBuffer.new()
	var hits := CollisionSolver.solve_body_pair(a, b, contacts, shell, gate * gate)
	_w.op(Writer.PhaseOp.PAIR)
	_w.f64(gate * gate)
	_w.u32(shell.count)
	for e in shell.count:
		_w.u32(0 if shell.own[e] == a else 1)
		_w.u32(shell.indices[e])
		_w.u32(shell.near[e])
	_expect(pair, hits, contacts)
	contacts.clear()

	var target_factor := rng.randf_range(0.0, 1.2)
	var cap_factor := rng.randf_range(0.05, 2.0)
	_w.op(Writer.PhaseOp.SHELL)
	_w.f64(target_factor)
	_w.f64(cap_factor)
	var fixed := CollisionSolver.resolve_shell_contacts(shell, target_factor, cap_factor)
	_expect(pair, fixed, contacts)

	# Recovery in both directions, repeated so deep cases progress.
	var cap := 0.0 if rng.randf() < 0.03 else rng.randf_range(0.05, 2.0)
	for round_index in 3:
		for body in pair:
			body.update_bounds()
		_w.op(Writer.PhaseOp.UPDATE_DERIVED)
		for body in pair:
			body.update_derived()
		_expect(pair, 0, contacts)
		for direction in 2:
			var recovered := CollisionSolver.recover_embedded(pair[direction], pair[1 - direction], contacts, cap)
			_w.op(Writer.PhaseOp.RECOVER)
			_w.u32(direction)
			_w.f64(cap)
			_expect(pair, recovered, contacts)
			contacts.clear()

	# Grab: patch selection and a few limited iterations.
	var grab := GrabConstraint.new()
	grab.strength = rng.randf_range(0.01, 1.5)
	grab.max_step_factor = 0.0 if rng.randf() < 0.2 else rng.randf_range(0.05, 2.0)
	var point := a.positions[rng.randi_range(0, a.particle_count - 1)] + Vector2(rng.randf_range(-30.0, 30.0), rng.randf_range(-30.0, 30.0))
	var move := Vector2(rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 300.0))
	var iterations := rng.randi_range(1, 12)
	var began := grab.begin(a, point) if point.is_finite() else false
	_w.op(Writer.PhaseOp.GRAB)
	_w.vec(point if point.is_finite() else Vector2.ZERO)
	_w.u32(1 if point.is_finite() else 0)
	_w.vec(move)
	_w.f64(grab.strength)
	_w.f64(grab.max_step_factor)
	_w.u32(iterations)
	_w.u32(grab._indices.size())
	for i in grab._indices:
		_w.u32(i)
	if began:
		grab.target = point + move
		grab.begin_substep()
		for i in iterations:
			grab.solve(iterations)
	_expect(pair, 1 if began else 0, contacts)


func _polygon_case(rng: RandomNumberGenerator, sources: Array, n: int) -> void:
	var polygon := PackedVector2Array()
	match n % 4:
		0, 1: # a real outline from the pile
			var frame: Array = sources[rng.randi_range(0, sources.size() - 1)]
			polygon = (frame[rng.randi_range(0, frame.size() - 1)][0] as PackedVector2Array).duplicate()
		2: # random, usually self-crossing
			for i in rng.randi_range(0, 24):
				polygon.append(Vector2(rng.randf_range(-100.0, 100.0), rng.randf_range(-100.0, 100.0)))
		3: # small integer coordinates: many collinear and vertex hits
			for i in rng.randi_range(3, 10):
				polygon.append(Vector2(rng.randi_range(-3, 3), rng.randi_range(-3, 3)))
	if polygon.size() > 0 and rng.randf() < 0.15:
		var k := rng.randi_range(0, polygon.size() - 1)
		polygon[k] = polygon[rng.randi_range(0, polygon.size() - 1)]
	var point := Vector2(rng.randf_range(-120.0, 120.0), rng.randf_range(-120.0, 120.0))
	if n % 4 == 3:
		point = Vector2(rng.randi_range(-6, 6), rng.randi_range(-6, 6)) * 0.5
	elif polygon.size() > 0:
		var i := rng.randi_range(0, polygon.size() - 1)
		var j := (i + 1) % polygon.size()
		match rng.randi_range(0, 5):
			0: point = polygon[i] # on a vertex
			1: point = polygon[i].lerp(polygon[j], rng.randf()) # on an edge
			2: point = Vector2(point.x, polygon[i].y) # level with a vertex
			3: point = polygon[i].lerp(polygon[j], rng.randf()) + Vector2(rng.randf_range(-0.001, 0.001), rng.randf_range(-0.001, 0.001))
			4: point = _centre(polygon) + Vector2(rng.randf_range(-50.0, 50.0), rng.randf_range(-50.0, 50.0))
	if rng.randf() < 0.01:
		point.x = NAN
	_w.op(Writer.PhaseOp.POLYGON)
	_w.vec(point)
	_w.vecs(polygon)
	_w.u32(1 if Geometry2D.is_point_in_polygon(point, polygon) else 0)
