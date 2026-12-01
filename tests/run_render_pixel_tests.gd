extends SceneTree
## Windowed pixel comparison for JellyRenderer redraw invalidation (needs a GPU).
##
## Run (NOT headless):
##   Godot_console.exe --path . --fixed-fps 60 --script res://tests/run_render_pixel_tests.gd -- <out_dir> [scale=1.0] [original=<path>]
## Exit code 0 = exact checks passed, 1 = failures. --fixed-fps keeps runs comparable.
##
## The same live bodies are drawn, in the same frame, into one SubViewport per variant:
##   reference  invalidation_enabled = false (draws every frame)
##   eps0       invalidation on, epsilon 0       must equal the reference exactly
##   eps0.05    the shipped value                differences reported (staleness)
##   eps0.1, eps0.25                             differences reported (staleness)
##   control    epsilon 1000                     must differ (proves the comparison works)
##   original   optional: a copy of an earlier jelly_renderer.gd, e.g. from
##              `git show 6aba44a:scripts/rendering/jelly_renderer.gd`; must equal the
##              reference exactly (rollback behaves like the original)
## scale renders at that multiple of the 480x854 design size (2.25 ~ a 1080 px phone).
## Per variant, pixel counts and PNGs are given for two frames that can differ: the one
## with the highest RMS difference, and the one holding the largest single-pixel
## difference. Counts describe that one frame only, never the whole run.
## Blink timers are copied from the reference to every variant each frame.

const DT := 1.0 / 60.0
const DESIGN := Vector2i(480, 854)

var _out_dir := "user://pixel_compare"
var _scale := 1.0
var _lab: JellyLab
var _variants: Array = [] # {name, script, enabled, eps, viewport, holder, renderers, stats}
var _frames_total := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("FAIL: this test needs a real rendering device; headless runs produce no pixels.")
		quit(1)
		return
	var original_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("scale="):
			_scale = float(arg.trim_prefix("scale="))
		elif arg.begins_with("original="):
			original_path = arg.trim_prefix("original=")
		else:
			_out_dir = arg
	DirAccess.make_dir_recursive_absolute(_out_dir)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	seed(11)

	_lab = (load("res://scenes/main/jelly_lab.tscn") as PackedScene).instantiate()
	root.add_child(_lab)
	_lab.world.paused = true
	_lab.jellies.visible = false

	var current: GDScript = load("res://scripts/rendering/jelly_renderer.gd")
	_add_variant("reference", current, false, 0.0)
	_add_variant("eps0", current, true, 0.0)
	_add_variant("eps0.05", current, true, JellyRenderer.REDRAW_EPSILON)
	_add_variant("eps0.1", current, true, 0.1)
	_add_variant("eps0.25", current, true, 0.25)
	_add_variant("control", current, true, 1000.0)
	if original_path != "":
		var source := FileAccess.get_file_as_string(original_path).replace("class_name JellyRenderer\n", "")
		var script := GDScript.new()
		script.source_code = source
		if source.is_empty() or script.reload() != OK:
			print("FAIL: cannot load original renderer from ", original_path)
			quit(1)
			return
		_add_variant("original", script, false, 0.0)
	print("viewports %s (scale %.2f) | %s | variants: %s" % [
		_variants[0].viewport.size, _scale, RenderingServer.get_video_adapter_name(),
		", ".join(_variants.map(func(v: Dictionary) -> String: return v.name))])

	await _scenarios()
	_report()
	quit(1 if _failures > 0 else 0)


func _add_variant(variant_name: String, script: GDScript, enabled: bool, eps: float) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(Vector2(DESIGN) * _scale)
	viewport.size_2d_override = DESIGN
	viewport.size_2d_override_stretch = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var holder := Node2D.new()
	viewport.add_child(holder)
	root.add_child(viewport)
	_variants.append({"name": variant_name, "script": script, "enabled": enabled, "eps": eps,
		"viewport": viewport, "holder": holder, "renderers": [], "draws": 0, "stats": {}, "peak": {}})


## Gives every variant one renderer per lab jelly, pointing at the same body.
func _mirror() -> void:
	var sources: Array = _lab.jellies.get_children()
	for v: Dictionary in _variants:
		var list: Array = v.renderers
		while list.size() > sources.size():
			(list.pop_back() as Node).free()
		for i in sources.size():
			var jelly := sources[i] as JellyController
			if i == list.size():
				var r: Node2D = v.script.new()
				if v.name != "original":
					r.invalidation_enabled = v.enabled
					r.redraw_epsilon = v.eps
				r.draw.connect(func() -> void: v.draws += 1)
				v.holder.add_child(r)
				list.append(r)
			list[i].body = jelly.body
			list[i].base_color = jelly.renderer.base_color


func _set_all(property: String, value: Variant) -> void:
	for v: Dictionary in _variants:
		v.renderers[0].set(property, value)


## Steps (optionally), renders one frame and compares every variant with the reference.
func _frame(scenario: String, step: bool) -> void:
	if step:
		_lab.world.step(DT)
	var lead: Array = _variants[0].renderers
	for v: Dictionary in _variants:
		for i in v.renderers.size():
			v.renderers[i]._blink_timer = lead[i]._blink_timer
			v.renderers[i]._blink_amount = lead[i]._blink_amount
	await RenderingServer.frame_post_draw
	_frames_total += 1
	var reference: Image = _variants[0].viewport.get_texture().get_image()
	for k in range(1, _variants.size()):
		var v: Dictionary = _variants[k]
		var image: Image = v.viewport.get_texture().get_image()
		if not v.stats.has(scenario):
			v.stats[scenario] = {"frames": 0, "exact": 0, "max": 0.0, "rms_max": 0.0, "worst_rms": -1.0, "over32_frames": 0}
		var s: Dictionary = v.stats[scenario]
		s.frames += 1
		if image.get_data() == reference.get_data():
			s.exact += 1
			continue
		var m := image.compute_image_metrics(reference, false)
		s.max = maxf(s.max, m.max)
		s.rms_max = maxf(s.rms_max, m.root_mean_squared)
		var frame_max := roundi(m.max) # whole levels: float noise must not cross a threshold
		if frame_max > 32:
			s.over32_frames += 1
		var record := {"scenario": scenario, "index": s.frames - 1, "image": image, "reference": reference}
		if m.root_mean_squared > s.worst_rms:
			s.worst_rms = m.root_mean_squared
			s.worst = record
		if frame_max > v.peak.get("max", 0): # the first frame that reaches the maximum
			v.peak = record.merged({"max": frame_max})


func _play(scenario: String, frames: int, step: bool = true, per_frame: Callable = Callable()) -> void:
	for t in frames:
		if per_frame.is_valid():
			per_frame.call(t)
		await _frame(scenario, step)
	print("  ran ", scenario, " (", frames, " frames)")


func _scenarios() -> void:
	_lab.reset_lab()
	for child in _lab.jellies.get_children():
		(child as JellyController).despawn()
		_lab.jellies.remove_child(child)
	for i in 8:
		var row := i / 3
		var col := i % 3
		var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
		_lab.spawn_jelly(Vector2(x, 700.0 - row * 125.0))
	_mirror()
	await _frame("warmup", false)
	await _frame("warmup", false)
	for v: Dictionary in _variants:
		v.stats.clear()
		v.peak.clear()
		v.draws = 0

	await _play("fall_collide", 150)
	await _play("settling", 330)
	await _play("settled", 480)

	var body := _lab.world.bodies[6]
	var start := body.centroid + Vector2(0, -body.params.radius * 0.5)
	_lab.world.grab.begin(body, start)
	await _play("drag", 150, true, func(t: int) -> void:
		_lab.world.grab.target = start + Vector2(120.0 * sin(t * 0.07), -300.0 * minf(t / 40.0, 1.0)))
	_lab.world.grab.release()
	await _play("release", 240)
	await _play("rest_after_release", 300)

	_lab.spawn_jelly(Vector2(240, 120))
	_mirror()
	await _play("spawn", 120)

	await _play("slow_drift", 200, false, func(_t: int) -> void:
		for b in _lab.world.bodies:
			b.translate(Vector2(0.012, 0))
			b.update_derived())

	await _play("appearance", 70, false, func(t: int) -> void:
		var changes := [["base_color", Color("336699")], ["opacity", 0.5], ["outline_thickness", 7.0],
			["highlight_intensity", 0.2], ["eye_size", 0.2], ["show_face", false], ["samples_per_segment", 9]]
		if t % 10 == 0:
			_set_all(changes[t / 10][0], changes[t / 10][1]))

	await _play("blink", 120, true, func(t: int) -> void:
		if t == 5 or t == 60:
			for i in _variants[0].renderers.size():
				_variants[0].renderers[i]._blink_timer = 0.0)

	_lab.params.radius = 40.0
	_lab.params.particle_count = 24
	_lab.rebuild_all()
	await _play("rebuild", 180)

	await _play("hidden", 40, true, func(t: int) -> void:
		if t == 0:
			for v: Dictionary in _variants:
				v.holder.visible = false)
	await _play("shown_again", 40, false, func(t: int) -> void:
		if t == 0:
			for v: Dictionary in _variants:
				v.holder.visible = true)

	_lab.reset_lab()
	_mirror()
	await _play("reset_reassign", 90)


func _report() -> void:
	print("")
	print("frames compared: %d. 'exact' = byte-identical to the reference; max and rms are channel errors in 0-255 levels." % _frames_total)
	print("'max' and 'frames >32' cover every frame of the scenario; 'highest rms' is the largest RMS of any one frame. Frame numbers start at 0.")
	print("%-10s %-20s %12s %8s %11s %10s" % ["variant", "scenario", "exact", "max", "highest rms", "frames >32"])
	for k in range(1, _variants.size()):
		var v: Dictionary = _variants[k]
		var exact := 0
		var total := 0
		var over32_frames := 0
		var worst := {}
		var worst_rms := -1.0
		for scenario: String in v.stats:
			var s: Dictionary = v.stats[scenario]
			exact += s.exact
			total += s.frames
			over32_frames += s.over32_frames
			print("%-10s %-20s %6d/%-5d %8.0f %11.3f %10d" % [v.name, scenario, s.exact, s.frames, s.max, s.rms_max, s.over32_frames])
			if s.has("worst") and s.worst_rms > worst_rms:
				worst = s.worst
				worst_rms = s.worst_rms
		print("%-10s TOTAL exact %d/%d | frames with a difference >32: %d | _draw calls %d (reference %d)" % [v.name, exact, total, over32_frames, v.draws, _variants[0].draws])
		if not worst.is_empty():
			_describe_frame(v.name, "highest-RMS frame", worst, "")
			if not v.peak.is_empty():
				_describe_frame(v.name, "max-difference frame", v.peak, "_maxdiff")
		if v.name in ["eps0", "original"]:
			_check(exact == total, "%s is byte-identical to the reference on every frame" % v.name)
		elif v.name == "control":
			_check(exact < total, "control (stale on purpose) is detected as different")
		print("")


func _check(condition: bool, message: String) -> void:
	print("%s  %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


## Pixel counts for one recorded frame, plus PNGs: reference, variant, difference x8.
func _describe_frame(variant: String, label: String, record: Dictionary, suffix: String) -> void:
	var a: Image = record.reference
	var b: Image = record.image
	var diff := Image.create(a.get_width(), a.get_height(), false, Image.FORMAT_RGB8)
	var over := [0, 0, 0]
	var changed := 0
	var largest := 0
	for y in a.get_height():
		for x in a.get_width():
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			# Integer channel values: with floats, a difference of exactly 8 can count as "> 8".
			var d := maxi(absi(p.r8 - q.r8), maxi(absi(p.g8 - q.g8), absi(p.b8 - q.b8)))
			if d > 0:
				changed += 1
				largest = maxi(largest, d)
				var v := minf(d * 8.0 / 255.0, 1.0)
				diff.set_pixel(x, y, Color(v, v, v))
				if d > 8:
					over[0] += 1
				if d > 32:
					over[1] += 1
				if d > 96:
					over[2] += 1
	var area := float(a.get_width() * a.get_height())
	print("  %s (%s #%d): max %d, %d px differ (%.3f%%), >8 levels %d, >32 levels %d, >96 levels %d" % [
		label, record.scenario, record.index, largest, changed, 100.0 * changed / area, over[0], over[1], over[2]])
	var stem := _out_dir.path_join("%s_x%.2f%s" % [variant, _scale, suffix])
	a.save_png(stem + "_reference.png")
	b.save_png(stem + "_variant.png")
	diff.save_png(stem + "_diff_x8.png")
