extends SceneTree
## Headless state/counter tests for JellyRenderer redraw invalidation.
##
## Run:  Godot_console.exe --headless --path . --script res://tests/run_render_invalidation_tests.gd
## Exit code 0 = all passed, 1 = failures.
##
## Headless runs execute _draw() but produce no pixels: these tests show WHEN a jelly
## is redrawn and what state that redraw consumed, not what it looks like. Pixel
## comparison is tests/run_render_pixel_tests.gd (windowed).
##
## The oracle is independent of the renderer's own bookkeeping: it listens to the
## CanvasItem `draw` signal and records the body state at the moment of each draw.
## "Stale" = how far the live particles are from the last recorded draw.

const DT := 1.0 / 60.0
const EPS := JellyRenderer.REDRAW_EPSILON
const SLACK := 0.0005 # float32 rounding around the threshold

var _failures := 0
var _checks := 0
var _lab: JellyLab
var _seen := {} # JellyRenderer -> Dictionary recorded at its last draw


## Moves one particle after every renderer has processed, before the deferred redraw.
class Meddler extends Node:
	var body: SoftBody2D
	var target := Vector2.ZERO
	var armed := false

	func _process(_delta: float) -> void:
		if armed:
			body.positions[3] = target
			armed = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(7)
	_lab = (load("res://scenes/main/jelly_lab.tscn") as PackedScene).instantiate()
	root.add_child(_lab)
	_lab.world.paused = true # we step manually
	await process_frame

	await _test_defaults_and_first_draw()
	await _test_settled()
	await _test_drag()
	await _test_collisions_and_stack()
	await _test_spawn_and_reassignment()
	await _test_appearance()
	await _test_blink()
	await _test_rebuild_and_scalars()
	await _test_visibility_and_tree()
	await _test_slow_drift()
	await _test_epsilon_boundaries()
	await _test_snapshot_only_advances_in_draw()
	await _test_application_resume()
	await _test_rollback()

	print("")
	if _failures == 0:
		print("ALL RENDER INVALIDATION TESTS PASSED (%d checks)" % _checks)
	else:
		print("%d OF %d CHECK(S) FAILED" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


# --- helpers ---

func _check(condition: bool, message: String) -> void:
	_checks += 1
	if condition:
		print("  PASS  ", message)
	else:
		print("  FAIL  ", message)
		_failures += 1


## One full engine frame: every _process and every pending redraw runs once.
func _frames(count: int = 1) -> void:
	for i in count:
		await process_frame


func _renderers() -> Array:
	return _lab.jellies.get_children().map(func(j: Node) -> JellyRenderer: return (j as JellyController).renderer)


func _watch(r: JellyRenderer) -> void:
	if _seen.has(r):
		return
	_seen[r] = {"count": 0}
	r.draw.connect(_record.bind(r))


func _record(r: JellyRenderer) -> void:
	var rec: Dictionary = _seen[r]
	rec.count += 1
	rec.body = r.body
	rec.color = r.base_color
	rec.opacity = r.opacity
	rec.show_face = r.show_face
	rec.blink = r._blink_amount
	if r.body != null:
		rec.pos = r.body.positions.duplicate()
		rec.centroid = r.body.centroid
		rec.radius = r.body.params.radius


func _draws(r: JellyRenderer) -> int:
	return _seen[r].count


func _total_draws() -> int:
	var total := 0
	for r: JellyRenderer in _renderers():
		total += _draws(r)
	return total


func _freeze_blink() -> void:
	for r: JellyRenderer in _renderers():
		r._blink_timer = 1.0e9
		r._blink_amount = 0.0


## Largest distance between a live particle and where it was at the last draw.
func _stale(r: JellyRenderer) -> float:
	var rec: Dictionary = _seen[r]
	if r.body == null:
		return 0.0 if rec.get("body") == null else INF
	if not rec.has("pos") or rec.body != r.body or (rec.pos as PackedVector2Array).size() != r.body.particle_count:
		return INF
	var worst := 0.0
	for i in r.body.particle_count:
		worst = maxf(worst, r.body.positions[i].distance_to(rec.pos[i]))
	return worst


func _max_stale() -> float:
	var worst := 0.0
	for r: JellyRenderer in _renderers():
		worst = maxf(worst, _stale(r))
	return worst


## Fresh lab with `count` jellies at fixed positions, watched and blink frozen.
func _pile(count: int, settle_ticks: int = 0) -> void:
	_lab.reset_lab()
	for child in _lab.jellies.get_children():
		(child as JellyController).despawn()
		_lab.jellies.remove_child(child)
	_seen.clear()
	for i in count:
		var row := i / 3
		var col := i % 3
		var x := (90.0 + col * 150.0) if row % 2 == 0 else (150.0 + col * 130.0)
		_lab.spawn_jelly(Vector2(x, 700.0 - row * 125.0))
	for r: JellyRenderer in _renderers():
		_watch(r)
	_freeze_blink()
	for i in settle_ticks:
		_lab.world.step(DT)
	await _frames(2)


## Steps the world once per frame; returns [draws, worst staleness, missed redraws].
func _simulate(ticks: int, per_tick: Callable = Callable()) -> Dictionary:
	var before := _total_draws()
	var worst := 0.0
	var missed := 0
	for t in ticks:
		if per_tick.is_valid():
			per_tick.call(t)
		_lab.world.step(DT)
		var must_draw: Array = []
		for r: JellyRenderer in _renderers():
			if _stale(r) > EPS + SLACK:
				must_draw.append([r, _draws(r)])
		await _frames()
		for pair: Array in must_draw:
			if _draws(pair[0]) == pair[1]:
				missed += 1
		worst = maxf(worst, _max_stale())
	var draws := _total_draws() - before
	return {"draws": draws, "stale": worst, "missed": missed, "possible": ticks * _renderers().size()}


# --- tests ---

func _test_defaults_and_first_draw() -> void:
	print("[defaults and first draw]")
	_lab.reset_lab()
	_seen.clear()
	var r: JellyRenderer = _renderers()[0]
	_watch(r)
	_freeze_blink()
	await _frames()
	_check(r.invalidation_enabled, "invalidation is enabled by default")
	_check(is_equal_approx(EPS, 0.05) and r.redraw_epsilon == EPS, "epsilon is 0.05 px")
	var exported := false
	for p in r.get_property_list():
		if p.name == "redraw_epsilon" and (p.usage & PROPERTY_USAGE_EDITOR) != 0:
			exported = true
	_check(not exported, "epsilon is not exported")
	_check(_draws(r) == 1, "a new jelly is drawn on its first frame (draws %d)" % _draws(r))
	_check(_seen[r].color == JellyLab.PALETTE[0], "the first draw uses the colour assigned after _ready")
	await _frames(10)
	_check(_draws(r) == 1, "no further draws while nothing changes (draws %d)" % _draws(r))


func _test_settled() -> void:
	print("[settled jellies skip redraws]")
	for count: int in [1, 8]:
		await _pile(count, 600)
		var skips_before: int = _renderers()[0].skip_count
		var draws_before := _total_draws()
		await _frames(60)
		_check(_total_draws() == draws_before, "%d settled, world paused: 0 draws in 60 frames" % count)
		_check(_renderers()[0].skip_count - skips_before == 60, "%d settled, world paused: skip_count advances by 60" % count)
		var s := await _simulate(600)
		var share: float = 100.0 * s.draws / s.possible
		_check(share < 30.0, "%d settled, physics running: drew %.1f%% of jelly-frames (< 30%%)" % [count, share])
		_check(s.stale <= EPS + SLACK, "%d settled: picture never staler than epsilon (worst %.4f px)" % [count, s.stale])
		_check(s.missed == 0, "%d settled: no missed redraw" % count)
	var counted := 0
	for r: JellyRenderer in _renderers():
		counted += r.draw_count - _draws(r)
	_check(counted == 0, "draw_count matches the number of draw signals")


func _test_drag() -> void:
	print("[dragging and deformation]")
	await _pile(1, 480)
	var body := _lab.world.bodies[0]
	var start := body.centroid + Vector2(0, -body.params.radius * 0.6)
	_check(_lab.world.grab.begin(body, start), "grab starts")
	var drag := func(t: int) -> void: _lab.world.grab.target = start + Vector2(60.0 * sin(t * 0.15), -200.0 * minf(t / 30.0, 1.0))
	var s := await _simulate(120, drag)
	_check(s.draws >= int(0.97 * s.possible), "dragging redraws practically every frame (%d of %d)" % [s.draws, s.possible])
	_check(s.stale <= EPS + SLACK and s.missed == 0, "dragging: no stale or missed frame (worst %.4f px)" % s.stale)
	_lab.world.grab.release()
	s = await _simulate(480)
	_check(s.stale <= EPS + SLACK and s.missed == 0, "release to rest: no stale or missed frame (worst %.4f px)" % s.stale)
	# The released jelly keeps sliding and rolling (above the epsilon for 8-12 s).
	for i in 480:
		_lab.world.step(DT)
	await _frames()
	s = await _simulate(240)
	_check(s.stale <= EPS + SLACK and s.draws < s.possible / 4, "16 s after release: redraws have mostly stopped (%d of %d)" % [s.draws, s.possible])


func _test_collisions_and_stack() -> void:
	print("[collisions and stacked bodies]")
	await _pile(1, 240)
	for i in 9:
		var jelly := _lab.spawn_random()
		if jelly != null:
			_watch(jelly.renderer)
		for t in 25:
			_lab.world.step(DT)
	_freeze_blink()
	await _frames(2)
	var s := await _simulate(300)
	_check(_lab.world.bodies.size() >= 8, "stack of %d jellies built" % _lab.world.bodies.size())
	_check(s.stale <= EPS + SLACK and s.missed == 0, "colliding stack: no stale or missed frame (worst %.4f px)" % s.stale)
	await _pile(16)
	s = await _simulate(420)
	_check(s.stale <= EPS + SLACK and s.missed == 0, "16 falling and colliding: no stale or missed frame (worst %.4f px)" % s.stale)
	_check(s.draws > 0, "16 falling and colliding: they are redrawn (%d of %d)" % [s.draws, s.possible])
	s = await _simulate(300)
	_check(s.stale <= EPS + SLACK and s.draws < s.possible / 2, "16 piled up: under half of jelly-frames drawn (%d of %d)" % [s.draws, s.possible])


func _test_spawn_and_reassignment() -> void:
	print("[spawn and body reassignment]")
	await _pile(2, 480)
	var a: JellyRenderer = _renderers()[0]
	var b: JellyRenderer = _renderers()[1]
	var before := _total_draws()
	var jelly := _lab.spawn_jelly(Vector2(240, 150))
	_watch(jelly.renderer)
	_freeze_blink()
	await _frames(3)
	_check(_draws(jelly.renderer) == 1 and _total_draws() - before == 1, "spawning draws only the new jelly, once")

	var own := a.body
	var count := _draws(a)
	a.body = b.body
	await _frames(3)
	_check(_draws(a) == count + 1 and _seen[a].body == b.body, "assigning another body redraws once with that body")
	a.body = b.body
	await _frames(3)
	_check(_draws(a) == count + 1, "assigning the same body does not redraw")
	a.body = null
	await _frames(3)
	_check(_draws(a) == count + 2 and _seen[a].body == null, "assigning null redraws once (clears the picture)")
	var twin := SoftBody2D.new(own.params, own.centroid)
	a.body = twin
	await _frames(3)
	_check(_draws(a) == count + 3 and _stale(a) == 0.0, "assigning a new body redraws it")
	a.body = own
	await _frames(3)
	_check(_draws(a) == count + 4 and _stale(a) == 0.0, "assigning the original body back redraws it")
	_lab.reset_lab()
	await _frames(2)
	_check(_lab.jellies.get_child_count() == 1, "reset after reassignment is clean")


func _test_appearance() -> void:
	print("[appearance changes without particle movement]")
	await _pile(1, 480)
	var r: JellyRenderer = _renderers()[0]
	var changes := {
		"base_color": Color("336699"),"highlight_intensity": 0.3, "opacity": 0.5,
		"outline_thickness": 6.0, "eye_size": 0.2, "show_face": false, "samples_per_segment": 8,
	}
	for property: String in changes:
		var original: Variant = r.get(property)
		var count := _draws(r)
		r.set(property, changes[property])
		await _frames(3)
		_check(_draws(r) == count + 1, "%s change redraws exactly once" % property)
		r.set(property, changes[property])
		await _frames(3)
		_check(_draws(r) == count + 1, "%s set to the same value does not redraw" % property)
		r.set(property, original)
		await _frames(3)
		_check(_draws(r) == count + 2, "%s restore redraws exactly once" % property)
	var count := _draws(r)
	r.invalidate()
	r.invalidate()
	await _frames(3)
	_check(_draws(r) == count + 1, "invalidate() redraws once, repeated calls coalesce")


func _test_blink() -> void:
	print("[blink]")
	await _pile(2, 480)
	var r: JellyRenderer = _renderers()[0]
	var other: JellyRenderer = _renderers()[1]
	var count := _draws(r)
	var other_count := _draws(other)
	Engine.max_fps = 60 # blink speed is per second; use realistic frame deltas
	r._blink_timer = 0.0
	var peak := 0.0
	var mismatched := 0
	var blinking_frames := 0
	for i in 40:
		await _frames()
		peak = maxf(peak, _seen[r].blink)
		if r._blink_amount > 0.0:
			blinking_frames += 1
		if _seen[r].blink != r._blink_amount:
			mismatched += 1
	Engine.max_fps = 0
	_check(peak > 0.5, "the closed eyes are drawn (peak drawn blink %.2f)" % peak)
	_check(mismatched == 0, "drawn eye closure matches the live value on every frame")
	_check(r._blink_amount == 0.0 and _seen[r].blink == 0.0, "eyes are drawn open again after the blink")
	_check(_draws(r) - count == blinking_frames + 1, "draws = blinking frames + the re-opening frame (%d = %d + 1)" % [_draws(r) - count, blinking_frames])
	_check(_draws(other) == other_count, "a blink does not redraw other jellies")


func _test_rebuild_and_scalars() -> void:
	print("[rebuilds and shape parameters]")
	await _pile(2, 480)
	var r: JellyRenderer = _renderers()[0]
	var saved := SoftBodyParams.new()
	saved.copy_from(_lab.params)

	var count := _draws(r)
	_lab.params.radius = 40.0
	await _frames(3)
	_check(_draws(r) == count + 1 and _seen[r].radius == 40.0, "params.radius change alone redraws")
	_lab.rebuild_all()
	_freeze_blink()
	await _frames(3)
	_check(_stale(r) == 0.0, "rebuild with a new radius: picture matches the new particles")
	count = _draws(r)
	_lab.params.particle_count = 28
	_lab.rebuild_all()
	await _frames(3)
	_check(_draws(r) == count + 1 and (_seen[r].pos as PackedVector2Array).size() == 28, "rebuild with 28 particles redraws")
	_check(r._outline.size() == 28 * r.samples_per_segment + 1, "outline buffers resized for 28 particles")
	count = _draws(r)
	_lab.params.particle_count = 12
	_lab.rebuild_all()
	await _frames(3)
	_check(_draws(r) == count + 1 and _stale(r) == 0.0, "rebuild with 12 particles redraws")
	await _frames(3)
	_lab.rebuild_all() # same parameters, rebuilt from the same centroid
	await _frames(3)
	_check(_stale(r) <= EPS + SLACK, "repeated rebuild leaves no stale picture")
	var s := await _simulate(120)
	_check(s.stale <= EPS + SLACK and s.missed == 0, "motion after rebuild: no stale or missed frame")
	_lab.params.copy_from(saved)
	_lab.rebuild_all()
	for i in 480:
		_lab.world.step(DT)
	await _frames(3)

	var body := r.body
	count = _draws(r)
	body.particle_radius += 1.0
	await _frames(3)
	_check(_draws(r) == count + 1, "particle_radius change redraws")
	count = _draws(r)
	body.winding_sign = -body.winding_sign
	await _frames(3)
	_check(_draws(r) == count + 1, "winding_sign change redraws")
	body.winding_sign = -body.winding_sign
	body.particle_radius -= 1.0
	await _frames(3)
	# Positions and derived values change at different moments (translate, then refresh).
	count = _draws(r)
	body.translate(Vector2(3, 0))
	await _frames(3)
	_check(_draws(r) == count + 1, "translate() redraws")
	body.update_derived()
	await _frames(3)
	_check(_draws(r) == count + 2 and _seen[r].centroid == body.centroid, "a later update_derived() alone redraws")


func _test_visibility_and_tree() -> void:
	print("[hide / show and leaving the tree]")
	await _pile(3, 480)
	var r: JellyRenderer = _renderers()[0]
	var count := _draws(r)
	_lab.jellies.visible = false
	for i in 20:
		r.body.translate(Vector2(1, 0))
		r.body.update_derived()
		await _frames()
	_check(_draws(r) == count, "hidden jelly does not execute _draw")
	_lab.jellies.visible = true
	await _frames(3)
	_check(_draws(r) == count + 1 and _stale(r) == 0.0, "shown again: drawn once at its current position")
	_lab.jellies.visible = false
	r.base_color = Color("7cf07a")
	await _frames(3)
	_check(_draws(r) == count + 1, "property change while hidden does not execute _draw")
	_lab.jellies.visible = true
	await _frames(3)
	_check(_seen[r].color == Color("7cf07a") and _draws(r) == count + 2, "the hidden change appears when shown")
	_lab.jellies.visible = false
	await _frames(2)
	_lab.jellies.visible = true
	await _frames(3)
	_check(_draws(r) == count + 3 and _stale(r) == 0.0, "hide/show with no change: redrawn once")
	r.visible = false
	r.body.translate(Vector2(2, 0))
	await _frames(2)
	r.visible = true
	await _frames(3)
	_check(_stale(r) == 0.0, "renderer's own hide/show is up to date")

	var parent := r.get_parent()
	parent.remove_child(r)
	r.body.translate(Vector2(4, 0))
	r.opacity = 0.6
	count = _draws(r)
	await _frames(3)
	_check(_draws(r) == count, "outside the tree: no draw")
	parent.add_child(r)
	await _frames(3)
	_check(_stale(r) == 0.0 and _seen[r].opacity == 0.6, "re-entering the tree draws the current state")


func _test_slow_drift() -> void:
	print("[long-term slow drift]")
	await _pile(1, 480)
	var r: JellyRenderer = _renderers()[0]
	var body := r.body
	var before := _draws(r)
	var worst := 0.0
	var origin := body.centroid
	for i in 600:
		body.translate(Vector2(0.01, 0))
		body.update_derived()
		await _frames()
		worst = maxf(worst, _stale(r))
	var draws := _draws(r) - before
	_check(body.centroid.x - origin.x > 5.9, "body drifted %.2f px in 0.01 px steps" % (body.centroid.x - origin.x))
	_check(worst <= EPS + SLACK, "drift never leaves the picture staler than epsilon (worst %.4f px)" % worst)
	_check(draws >= 85 and draws <= 125, "drift accumulates into periodic redraws (%d in 600 frames, ~100 expected)" % draws)

	before = _draws(r)
	worst = 0.0
	for i in 600:
		var c := body.centroid
		for k in body.particle_count:
			body.positions[k] = c + (body.positions[k] - c).rotated(0.0002)
		body.update_derived()
		await _frames()
		worst = maxf(worst, _stale(r))
	draws = _draws(r) - before
	_check(worst <= EPS + SLACK and draws > 0 and draws < 300, "slow rotation: bounded staleness (worst %.4f px, %d draws)" % [worst, draws])

	# Control: the oracle must be able to see staleness.
	r.redraw_epsilon = 1000.0
	for i in 60:
		body.translate(Vector2(0.1, 0))
		body.update_derived()
		await _frames()
	_check(_stale(r) > 5.0, "control: a huge epsilon is detected as stale (%.2f px)" % _stale(r))
	r.redraw_epsilon = EPS


func _test_epsilon_boundaries() -> void:
	print("[threshold behaviour]")
	await _pile(1, 480)
	var r: JellyRenderer = _renderers()[0]
	var body := r.body
	var count := _draws(r)
	body.positions[3] += Vector2(0.04, 0)
	await _frames(3)
	_check(_draws(r) == count, "0.04 px particle move is skipped at epsilon 0.05")
	body.positions[3] += Vector2(0.02, 0)
	await _frames(3)
	_check(_draws(r) == count + 1, "a further 0.02 px (0.06 total) redraws")
	for eps: float in [0.1, 0.25]:
		r.redraw_epsilon = eps
		r.invalidate()
		await _frames(2)
		count = _draws(r)
		body.positions[5] += Vector2(0, eps * 0.8)
		await _frames(3)
		var skipped := _draws(r) == count
		body.positions[5] += Vector2(0, eps * 0.4)
		await _frames(3)
		_check(skipped and _draws(r) == count + 1, "epsilon %.2f: skips 0.8x, redraws at 1.2x" % eps)
	r.redraw_epsilon = 0.0
	r.invalidate()
	await _frames(2)
	count = _draws(r)
	await _frames(20)
	_check(_draws(r) == count, "epsilon 0: identical state is still skipped")
	body.positions[7] += Vector2(0.001, 0)
	await _frames(3)
	_check(_draws(r) == count + 1, "epsilon 0: a 0.001 px move redraws")
	r.redraw_epsilon = EPS


## Everything the renderer remembers about its last _draw().
func _snapshot(r: JellyRenderer) -> Array:
	return [r._drawn_positions.duplicate(), r._drawn_centroid, r._drawn_rotation, r._drawn_aabb,
		r._drawn_particle_radius, r._drawn_winding_sign, r._drawn_rest_radius, r._drawn_blink]


## The snapshot and the dirty flag may only advance when _draw() consumes the state.
## Neither part changes visibility or the tree, so Godot's own redraws cannot repair a failure.
func _test_snapshot_only_advances_in_draw() -> void:
	print("[snapshot only advances in _draw]")
	await _pile(1, 480)
	var r: JellyRenderer = _renderers()[0]
	var body := r.body
	var engine_triggers := [0]
	var on_trigger := func() -> void: engine_triggers[0] += 1
	r.visibility_changed.connect(on_trigger)
	r.tree_entered.connect(on_trigger)

	# A (behaviour only): the state changes between the redraw request and the redraw.
	var meddler := Meddler.new()
	meddler.process_priority = 1000 # after the renderer's _process
	meddler.body = body
	root.add_child(meddler)
	await _frames()
	var home := body.positions[3]
	var at_request := home + Vector2(1, 0)
	var at_draw := home + Vector2(2, 0)
	var count := _draws(r)
	body.positions[3] = at_request
	meddler.target = at_draw
	meddler.armed = true
	await _frames()
	_check(_draws(r) == count + 1 and _seen[r].pos[3] == at_draw, "precondition: redraw requested at one state, drawn at a later one")
	body.positions[3] = at_request
	await _frames()
	_check(_stale(r) <= EPS + SLACK, "returning to the requested state is redrawn (stale %.4f px)" % _stale(r))
	meddler.free()

	# B (internal state): call _process by hand and inspect before any frame can run _draw.
	r.set_process(false)
	await _frames()
	var before := _snapshot(r)
	count = _draws(r)
	body.positions[5] += Vector2(1, 0)
	body.particle_radius += 1.0
	body.update_derived()
	r._process(0.0)
	_check(_draws(r) == count, "precondition: _draw has not run after _process")
	_check(_snapshot(r) == before, "snapshot has not advanced before _draw")
	_check(r._needs_redraw(), "the change is still pending before _draw")
	await _frames()
	_check(_draws(r) == count + 1 and r._drawn_positions == body.positions and r._drawn_particle_radius == body.particle_radius, "snapshot advances once _draw has run")
	r.invalidate()
	r._process(0.0)
	_check(_draws(r) == count + 1 and r._dirty, "dirty flag stays set until _draw runs")
	await _frames()
	_check(_draws(r) == count + 2 and not r._dirty, "_draw clears the dirty flag")
	_check(engine_triggers[0] == 0, "no visibility change or tree entry happened during these checks")
	body.particle_radius -= 1.0
	r.set_process(true)


func _test_application_resume() -> void:
	print("[application resume]")
	await _pile(3, 480)
	for what: int in [Node.NOTIFICATION_APPLICATION_RESUMED, Node.NOTIFICATION_APPLICATION_FOCUS_IN]:
		var before := _total_draws()
		root.propagate_notification(what)
		await _frames(3)
		_check(_total_draws() - before == 3, "notification %d redraws each jelly once" % what)


func _test_rollback() -> void:
	print("[rollback: invalidation_enabled = false]")
	await _pile(3, 480)
	for r: JellyRenderer in _renderers():
		r.invalidation_enabled = false
	await _frames(2)
	var r: JellyRenderer = _renderers()[0]
	var count := _draws(r)
	var skips := r.skip_count
	await _frames(60)
	_check(_draws(r) - count == 60, "disabled, paused and settled: draws every frame (%d of 60)" % (_draws(r) - count))
	_check(r.skip_count == skips, "disabled: nothing is skipped")
	var s := await _simulate(120)
	_check(s.draws == s.possible and s.stale == 0.0, "disabled, physics running: every jelly every frame (%d of %d)" % [s.draws, s.possible])
	_lab.jellies.visible = false
	await _frames(2)
	count = _draws(r)
	await _frames(10)
	_check(_draws(r) == count, "disabled and hidden: no _draw (as before)")
	_lab.jellies.visible = true
	await _frames(3)
	for other: JellyRenderer in _renderers():
		other.invalidation_enabled = true
	await _frames(3)
	count = _draws(r)
	await _frames(30)
	_check(_draws(r) == count and _stale(r) == 0.0, "re-enabled: up to date, then skipping again")
	var born := _lab.spawn_jelly(Vector2(240, 150))
	born.renderer.invalidation_enabled = false
	_watch(born.renderer)
	await _frames(2)
	count = _draws(born.renderer)
	await _frames(10)
	_check(_draws(born.renderer) - count == 10, "disabled from creation: draws every frame")
