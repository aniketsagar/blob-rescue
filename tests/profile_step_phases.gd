extends SceneTree
## Per-phase breakdown of one physics tick (desktop, headless). Diagnosis only:
## changes no game code and no physics parameters.
##
## Run:
##   Godot_console.exe --headless --path . --script res://tests/profile_step_phases.gd -- counts=4,8,10,12,16 ticks=300
##
## For every jelly count it measures a settled pile (480 settle ticks first) and a
## pile with the bottom jelly dragged, using tests/phase_profiler.gd (a timed replica
## of SoftBodyWorld.step()). A control world driven by the real world.step() is run
## for the same ticks so the replica's total can be checked against it.

const DT := 1.0 / 60.0
const SETTLE_TICKS := 480


func _initialize() -> void:
	var counts: Array = [4, 8, 10, 12, 16]
	var ticks := 300
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("counts="):
			counts = Array(arg.trim_prefix("counts=").split(",")).map(func(v: String) -> int: return int(v))
		elif arg.begins_with("ticks="):
			ticks = int(arg.trim_prefix("ticks="))
	var timer_us := PhaseProfiler.calibrate()
	print("Timer overhead: %.3f us per Time.get_ticks_usec() call (~%.1f us per tick in the replica's own brackets is NOT subtracted)" % [timer_us, timer_us * 1.0])
	print("ticks measured per case: %d, settle ticks: %d, defaults: 4 substeps x 6 iterations, 20 particles/jelly" % [ticks, SETTLE_TICKS])
	var params := SoftBodyParams.new()
	for count in counts:
		for mode in ["settled", "dragging"]:
			_run_case(params, count, mode, ticks)
	quit()


func _run_case(params: SoftBodyParams, count: int, mode: String, ticks: int) -> void:
	var world := _make_pile(params, count)
	var control := _make_pile(params, count)
	for i in SETTLE_TICKS:
		world.step(DT)
		control.step(DT)
	var drag_world: SoftBody2D = world.bodies[0] if mode == "dragging" else null
	var drag_control: SoftBody2D = control.bodies[0] if mode == "dragging" else null
	var start := world.bodies[0].centroid
	var pointer := start
	if drag_world != null:
		world.grab.begin(drag_world, start)
		control.grab.begin(drag_control, start)

	var profiler := PhaseProfiler.new()
	var phase_values: Array[PackedFloat64Array] = []
	for k in PhaseProfiler.Phase.COUNT:
		phase_values.append(PackedFloat64Array())
	var totals := PackedFloat64Array()
	var control_totals := PackedFloat64Array()
	var pair_calls := 0
	var contact_sum := 0
	var gc_before := Performance.get_monitor(Performance.OBJECT_COUNT)
	for tick in ticks:
		if drag_world != null:
			var goal := start + (Vector2(0, -400) if (tick / 15) % 2 == 0 else Vector2(60, 0))
			pointer = pointer.move_toward(Vector2(clampf(goal.x, 20.0, 460.0), maxf(goal.y, 40.0)), 40.0)
			world.grab.target = pointer
			control.grab.target = pointer
		profiler.step(world, DT)
		control.step(DT)
		totals.append(profiler.total_us)
		control_totals.append(control.last_step_usec)
		for k in PhaseProfiler.Phase.COUNT:
			phase_values[k].append(profiler.tick_us[k])
		pair_calls += profiler.last_pair_calls
		contact_sum += profiler.last_contact_count
	var gc_after := Performance.get_monitor(Performance.OBJECT_COUNT)

	var tot := PhaseProfiler.stats(totals)
	var ctl := PhaseProfiler.stats(control_totals)
	print("")
	print("=== %d jellies, %s ===" % [count, mode])
	print("tick total (replica): mean %.0f us  p95 %.0f  p99 %.0f  max %.0f   | control world.step(): mean %.0f  p95 %.0f  max %.0f   | objects %d -> %d" % [
		tot.mean, tot.p95, tot.p99, tot.max, ctl.mean, ctl.p95, ctl.max, gc_before, gc_after])
	print("pair tests/tick: %.0f (per substep %.1f), contacts recorded in last substep: %.1f avg" % [
		float(pair_calls) / ticks, float(pair_calls) / ticks / 4.0, float(contact_sum) / ticks])
	print("%-28s %9s %6s %9s %9s" % ["phase", "mean us", "%tick", "p95 us", "max us"])
	var rows: Array = []
	for k in PhaseProfiler.Phase.COUNT:
		var st := PhaseProfiler.stats(phase_values[k])
		rows.append([PhaseProfiler.NAMES[k], st.mean, st.p95, st.max])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	for r in rows:
		print("%-28s %9.0f %5.1f%% %9.0f %9.0f" % [r[0], r[1], 100.0 * r[1] / tot.mean, r[2], r[3]])
	world.grab.release()
	world.free()
	control.free()


## Same layout as tests/profile_physics.gd: N jellies in staggered rows of 3.
func _make_pile(params: SoftBodyParams, count: int) -> SoftBodyWorld:
	var world := SoftBodyWorld.new()
	for i in count:
		var row := i / 3
		var col := i % 3
		var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
		world.add_body(SoftBody2D.new(params, Vector2(x, 700.0 - row * 125.0)))
	return world
