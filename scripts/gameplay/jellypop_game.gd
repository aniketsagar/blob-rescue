class_name JellyPopGame
extends Node2D
## JellyPop MVP: the game loop on top of the soft-body world.
##
## Aim -> shoot -> collide -> merge -> combo -> Jelly Grip -> rearrange -> chain merge.
##
## Physics is the existing SoftBodyWorld (Rust backend when built, GDScript
## otherwise). This script never writes particle positions directly, except through
## the supported paths: SoftBody2D.set_step_velocity() for a shot or a bump (a
## velocity, not a teleport), new bodies for spawns and merges, and the world's
## GrabConstraint for Jelly Grip. The one exception is the wall-adhesion experiment
## (WallAdhesion): between steps it pins jelly particles touching a side wall, which
## sets their inverse mass to 0 and moves their centre by at most its tolerance onto
## the wall-contact position.
## Modes built on this class (JellyPuzzleGame) add their own sticky surfaces through
## the attachment hooks below; those pin particles in the same way (inverse mass 0).
##
## Timing: everything that depends on simulated time (reload, ages, merges, combo,
## grip, depth and jam timers) runs in _on_world_stepped(), right after each physics step. That is
## also the only place bodies are added or removed during play, so the solver never
## sees the body list change mid-step, and tests can drive the game deterministically
## by calling world.step() themselves.
##
## Input: press and drag anywhere in the play area to aim, release to shoot. While
## Jelly Grip is active, press on a jelly and drag it instead. Keys: Space shoot,
## G Jelly Grip, Esc / P pause, R restart.

signal state_changed(state: int)
## Emitted for every merge (new_tier = -1 when two top-tier jellies pop).
signal merged(position: Vector2, from_tier: int, new_tier: int, points: int, combo: int)
signal shot(position: Vector2, tier: int)
signal bumped(position: Vector2)
signal game_over(score: int, best: int, new_best: bool)
## Emitted at the end of restart(), when a new run begins.
signal restarted
signal sound_setting_changed(enabled: bool)

enum State { PLAYING, PAUSED, GAME_OVER }

const JELLY_SCENE := preload("res://scenes/jelly/jelly.tscn")

@export var config: JellyPopConfig
## 0 = random sequence of shots; anything else makes the shot sequence repeatable.
@export var rng_seed: int = 0
## Where the best score is kept (tests use their own file).
@export var save_path: String = SaveData.DEFAULT_PATH
## false: keep the project's stretch aspect (tests); true: fill any screen shape.
@export var adapt_to_screen: bool = true

@onready var world: SoftBodyWorld = $World
@onready var jellies_root: Node2D = $Jellies
@onready var camera: Camera2D = $Camera2D

var state: State = State.PLAYING
var score: int = 0
var best_score: int = 0
var combo := ComboTracker.new()
var grip := JellyGrip.new()
## Sticky side walls (SESSION-019 experiment).
var adhesion := WallAdhesion.new()
var save: SaveData
## Player preference, persisted in the save file. Read by GameSfx.
var sound_enabled: bool = true

## Live jellies in spawn order.
var jellies: Array[JellyController] = []

## Tier loaded in the launcher, and the one after it.
var current_tier: int = 0
var next_tier: int = 0
## Shot direction as an angle from straight up, radians (negative = left).
var aim_angle: float = 0.0
var aiming: bool = false
var reload_left: float = 0.0
var shots_fired: int = 0
var merges_done: int = 0
## Seconds the depth condition (hanging pile deeper than config.max_depth) has built up.
var depth_timer: float = 0.0
## Seconds the launcher has been blocked (built up the same way).
var jam_timer: float = 0.0

var _rng := RandomNumberGenerator.new()
var _next_id: int = 1
var _pointer := Vector2.ZERO
var _grip_jelly: JellyController = null
## Best score when the current run started ("New best!" on the game-over screen).
var _best_before_run: int = 0


func _ready() -> void:
	if config == null:
		config = JellyPopConfig.new()
	combo.window = config.combo_window
	grip.configure(config)
	adhesion.enabled = config.wall_adhesion_enabled
	adhesion.tolerance = config.wall_adhesion_tolerance
	save = SaveData.new(save_path)
	best_score = save.best_score
	sound_enabled = save.sound_enabled

	world.bounds = JellyPopLevel.BOUNDS
	world.gravity = config.gravity
	_build_level()
	world.stepped.connect(_on_world_stepped)

	if adapt_to_screen:
		get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		get_tree().set_quit_on_go_back(false)
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	restart()


# --- Game flow ---

func restart() -> void:
	_submit_best()
	_best_before_run = best_score
	world.grab.release()
	for jelly in jellies:
		jelly.despawn()
	jellies.clear()
	_grip_jelly = null
	_clear_attachments()
	score = 0
	shots_fired = 0
	merges_done = 0
	combo.reset()
	grip.reset()
	depth_timer = 0.0
	jam_timer = 0.0
	reload_left = 0.0
	aiming = false
	aim_angle = 0.0
	_next_id = 1
	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	current_tier = _roll_tier()
	next_tier = _roll_tier()
	world.paused = false
	_set_state(State.PLAYING)
	restarted.emit()


func pause() -> void:
	if state != State.PLAYING:
		return
	aiming = false
	_end_grip_drag()
	world.paused = true
	_submit_best()
	_set_state(State.PAUSED)


func resume() -> void:
	if state != State.PAUSED:
		return
	world.paused = false
	_set_state(State.PLAYING)


func set_sound_enabled(enabled: bool) -> void:
	if enabled == sound_enabled:
		return
	sound_enabled = enabled
	if save != null:
		save.set_sound_enabled(enabled)
	sound_setting_changed.emit(enabled)


func toggle_pause() -> void:
	if state == State.PLAYING:
		pause()
	elif state == State.PAUSED:
		resume()


func end_game() -> void:
	if state == State.GAME_OVER:
		return
	aiming = false
	_end_grip_drag()
	grip.cancel()
	world.paused = true
	var new_best := score > _best_before_run
	_submit_best()
	_set_state(State.GAME_OVER)
	game_over.emit(score, best_score, new_best)


func can_shoot() -> bool:
	return state == State.PLAYING and reload_left <= 0.0 and not grip.is_active() \
			and jellies.size() < config.max_jellies


## Shoots the loaded jelly at `angle` (radians from straight up, clamped). If a jelly
## blocks the launch spot it is bumped upward instead and the loaded jelly stays.
## Returns the new jelly, or null if nothing was spawned.
func shoot(angle: float = aim_angle) -> JellyController:
	if not can_shoot():
		return null
	aim_angle = clamp_aim(angle)
	var tier := JellyTiers.get_tier(current_tier)
	var at := JellyPopLevel.launch_point(tier.radius)
	reload_left = config.reload_time
	var direction := Vector2.UP.rotated(aim_angle)

	var blocker := _jelly_overlapping(at, tier.radius)
	if blocker != null:
		blocker.body.set_step_velocity(direction * config.bump_speed * _substep_seconds())
		bumped.emit(at)
		return null

	var jelly := spawn_jelly(current_tier, at, direction * config.launch_speed)
	shots_fired += 1
	current_tier = next_tier
	next_tier = _roll_tier()
	shot.emit(at, jelly.tier)
	return jelly


func activate_grip() -> bool:
	if state != State.PLAYING:
		return false
	aiming = false
	return grip.activate()


## Clamps an aim angle to the allowed cone around straight up.
func clamp_aim(angle: float) -> float:
	var limit := deg_to_rad(config.max_aim_degrees)
	return clampf(angle, -limit, limit)


## Aim angle that points from the launcher toward `point`.
func aim_toward(point: Vector2) -> float:
	var from := JellyPopLevel.launch_point(JellyTiers.get_tier(current_tier).radius)
	var d := point - from
	if d.length_squared() < 1.0:
		return aim_angle
	return clamp_aim(atan2(d.x, -d.y))


## Predicted flight path of the loaded jelly (no collisions with other jellies),
## for the aiming guide. Stops at a wall or the floor.
func trajectory(max_time: float = 1.1, interval: float = 1.0 / 30.0) -> PackedVector2Array:
	var points := PackedVector2Array()
	var radius := JellyTiers.get_tier(current_tier).radius
	var p := JellyPopLevel.launch_point(radius)
	var v := Vector2.UP.rotated(aim_angle) * config.launch_speed
	var g := Vector2(0.0, config.gravity)
	var t := 0.0
	while t < max_time:
		points.append(p)
		v += g * interval
		p += v * interval
		t += interval
		if _trajectory_blocked(p, radius):
			break
	return points


## True if a guide point at `p` for a jelly of `radius` has reached a wall or the
## floor (where the aiming guide stops). Subclasses add their own level geometry.
func _trajectory_blocked(p: Vector2, radius: float) -> bool:
	var b := JellyPopLevel.BOUNDS
	return p.x < b.position.x + radius or p.x > b.end.x - radius or p.y > b.end.y - radius


# --- Physics-step logic ---

func _on_world_stepped(dt: float) -> void:
	if state != State.PLAYING:
		return
	reload_left = maxf(reload_left - dt, 0.0)
	for jelly in jellies:
		jelly.age += dt
	combo.update(dt)
	var was_active := grip.is_active()
	grip.update(dt)
	if was_active and not grip.is_active():
		_end_grip_drag()
	_update_grip_target()
	# Before merges: every body examined here has just been stepped, so a merge
	# result (not yet stepped, possibly overlapping a wall) is never pinned in place.
	_apply_attachments()
	_resolve_merges()
	_update_loss_timers(dt)


func _resolve_merges() -> void:
	var pairs := MergeRules.find_pairs(jellies, config.merge_contact_factor, config.merge_cooldown)
	for k in range(0, pairs.size(), 2):
		_merge(pairs[k], pairs[k + 1])


func _merge(a: JellyController, b: JellyController) -> void:
	a.merging = true
	b.merging = true
	var from_tier := a.tier
	var new_tier := JellyTiers.next_tier(from_tier)
	var center := (a.body.centroid + b.body.centroid) * 0.5
	var velocity := (a.body.mean_step_velocity() + b.body.mean_step_velocity()) * (0.5 * config.merge_velocity_keep)
	var sources := [a.body.centroid, b.body.centroid]
	if _grip_jelly == a or _grip_jelly == b:
		_end_grip_drag()
	_remove(a)
	_remove(b)

	var points: int
	if new_tier >= 0:
		var radius := JellyTiers.get_tier(new_tier).radius
		var at := merge_position(sources[0], sources[1], radius)
		var jelly := spawn_jelly(new_tier, at, Vector2.ZERO)
		jelly.body.set_step_velocity(velocity)
		points = JellyTiers.get_tier(new_tier).score
	else:
		points = config.top_tier_pop_score
	var chain := combo.register_merge()
	points = int(round(points * (1.0 + config.combo_score_step * float(chain - 1))))
	score += points
	best_score = maxi(best_score, score)
	merges_done += 1
	var combo_levels := mini(chain - 1, config.grip_combo_bonus_cap)
	grip.add_charge(config.grip_charge_per_merge + config.grip_charge_per_combo * float(combo_levels))
	merged.emit(center, from_tier, new_tier, points, chain)


## Game over rules: the hanging pile too deep for config.depth_time, or the launch
## spot blocked for config.jam_time (see pile_depth() and launcher_blocked()).
func _update_loss_timers(dt: float) -> void:
	depth_timer = _build_up(depth_timer, pile_too_deep(), dt)
	jam_timer = _build_up(jam_timer, launcher_blocked(), dt)
	if depth_timer >= config.depth_time or jam_timer >= config.jam_time:
		end_game()


func _build_up(timer: float, active: bool, dt: float) -> float:
	if active:
		return timer + dt
	return maxf(timer - dt * config.timer_recovery_rate, 0.0)


## True if `jelly` belongs to the hanging pile: attached to a side wall (at least one
## particle pinned by WallAdhesion; a jelly held by Jelly Grip has none) and not
## resting on the floor (its bottom edge more than config.floor_contact_tolerance
## above it). Jellies in flight, on the floor or in a floor corner do not count; a
## covered launch spot is the jam rule's job.
func is_hanging(jelly: JellyController) -> bool:
	var body := jelly.body
	if body == null or attachment_pin_count(body) == 0:
		return false
	return body.aabb.end.y < JellyPopLevel.BOUNDS.end.y - config.floor_contact_tolerance


## Depth of the hanging pile: the largest depth below the open top of the container
## (JellyPopLevel.depth_of) reached by the bottom edge of any hanging jelly. The
## bottom edge is body.aabb.end.y (lowest particle centre plus the particle radius:
## the collision edge, not the centre). -1 when nothing hangs.
func pile_depth() -> float:
	var deepest := -1.0
	for jelly in jellies:
		if is_hanging(jelly):
			deepest = maxf(deepest, JellyPopLevel.depth_of(jelly.body.aabb.end.y))
	return deepest


## True while the hanging pile reaches deeper than config.max_depth.
func pile_too_deep() -> bool:
	return pile_depth() > config.max_depth


## True if a jelly covers the spot the loaded jelly would launch from.
func launcher_blocked() -> bool:
	var radius := JellyTiers.get_tier(current_tier).radius
	return _jelly_overlapping(JellyPopLevel.launch_point(radius), radius) != null


## Depth condition as a fraction of the time that ends the game (for the UI).
func depth_level() -> float:
	return clampf(depth_timer / maxf(config.depth_time, 0.001), 0.0, 1.0)


## Launcher jam as a fraction of the time that ends the game (for the UI).
func jam_level() -> float:
	return clampf(jam_timer / maxf(config.jam_time, 0.001), 0.0, 1.0)


## Colour of a jelly of `tier_index` (spawned, loaded in the launcher, or shown as
## next): the tier's colour in this mode. Modes may colour jellies by their own rules.
func jelly_color(tier_index: int) -> Color:
	return JellyTiers.get_tier(tier_index).color


## True while the maximum-depth rule can end the game (always, in this mode). The
## depth line is drawn only then.
func depth_rule_enabled() -> bool:
	return true


# --- Level and attachment hooks ---
# The base game: no level geometry besides the world bounds, and wall adhesion only.
# A mode built on this class (JellyPuzzleGame) overrides these to add its own level
# bodies and surfaces; each base version does exactly what the game did before the
# hooks existed.

## Adds level bodies to the world. Called once in _ready(), before the first restart().
func _build_level() -> void:
	pass


## Pins particles to the sticky surfaces after each physics step (before merges).
func _apply_attachments() -> void:
	adhesion.apply(world, _jelly_bodies())


## Number of particles of `body` pinned to any sticky surface.
func attachment_pin_count(body: SoftBody2D) -> int:
	return adhesion.pinned_count(body)


## Unpins `body` (original masses back) while Jelly Grip holds it.
func _suspend_attachments(body: SoftBody2D) -> void:
	adhesion.suspend(body)


## Lets `body` stick again after Jelly Grip releases it.
func _resume_attachments(body: SoftBody2D) -> void:
	adhesion.resume(body)


## Drops the attachment records of a body that is being removed.
func _forget_attachments(body: SoftBody2D) -> void:
	adhesion.forget(body)


## Drops every attachment record (restart).
func _clear_attachments() -> void:
	adhesion.clear()


# --- Jelly Grip dragging ---

func _begin_grip_drag(point: Vector2) -> bool:
	var jelly := pick_jelly(point)
	if jelly == null or not grip.begin_drag():
		return false
	if not world.grab.begin(jelly.body, point):
		grip.end_drag()
		return false
	_grip_jelly = jelly
	# The grab moves particles whatever their inverse mass, so a held jelly is
	# unpinned (original masses back) and re-sticks after release.
	_suspend_attachments(jelly.body)
	_update_grip_target()
	return true


func _end_grip_drag() -> void:
	if _grip_jelly != null or world.grab.is_active():
		world.grab.release()
	if _grip_jelly != null and _grip_jelly.body != null:
		_resume_attachments(_grip_jelly.body)
	_grip_jelly = null
	grip.end_drag()


## Keeps the grab target within a leash of the jelly's centre, so the jelly is
## pulled toward the pointer (and collides on the way) instead of being stretched
## across the level toward a far pointer.
func _update_grip_target() -> void:
	if _grip_jelly == null or not world.grab.is_active():
		return
	var body := _grip_jelly.body
	var leash := JellyTiers.get_tier(_grip_jelly.tier).radius * config.grip_leash_radii
	world.grab.target = body.centroid + (_pointer - body.centroid).limit_length(leash)


## Sets the pointer position the grip drag follows (world space).
func set_pointer(point: Vector2) -> void:
	_pointer = point


## The jelly under `point` (or within `margin` of its edge), nearest centre first.
func pick_jelly(point: Vector2, margin: float = 14.0) -> JellyController:
	var best: JellyController = null
	var best_d := INF
	for jelly in jellies:
		if not jelly.body.aabb.grow(margin).has_point(point):
			continue
		var d := jelly.body.centroid.distance_to(point)
		if d < best_d:
			best_d = d
			best = jelly
	return best


func grip_jelly() -> JellyController:
	return _grip_jelly


# --- Spawning ---

## Adds a jelly of `tier_index` at `at` moving at `speed` (px/s). Used by shots and
## merges; public for tests and tools.
func spawn_jelly(tier_index: int, at: Vector2, speed: Vector2) -> JellyController:
	var tier := JellyTiers.get_tier(tier_index)
	var jelly := JELLY_SCENE.instantiate() as JellyController
	jellies_root.add_child(jelly)
	jelly.setup(world, tier.params, at, jelly_color(tier_index))
	jelly.renderer.eye_size = tier.eye_size
	jelly.tier = tier_index
	jelly.jelly_id = _next_id
	_next_id += 1
	jelly.body.set_step_velocity(speed * _substep_seconds())
	jellies.append(jelly)
	return jelly


func _remove(jelly: JellyController) -> void:
	jellies.erase(jelly)
	_forget_attachments(jelly.body)
	jelly.despawn()


func _jelly_bodies() -> Array[SoftBody2D]:
	var result: Array[SoftBody2D] = []
	for jelly in jellies:
		if jelly.body != null:
			result.append(jelly.body)
	return result


func _roll_tier() -> int:
	var weights := config.shot_weights
	var total := 0.0
	for w in weights:
		total += maxf(w, 0.0)
	if total <= 0.0:
		return 0
	var pick := _rng.randf() * total
	for i in weights.size():
		pick -= maxf(weights[i], 0.0)
		if pick < 0.0:
			return mini(i, JellyTiers.top())
	return mini(weights.size() - 1, JellyTiers.top())


func _substep_seconds() -> float:
	return 1.0 / float(Engine.physics_ticks_per_second) / float(maxi(world.substeps, 1))


## The jelly whose outline comes within `radius` of `at`, or null.
func _jelly_overlapping(at: Vector2, radius: float) -> JellyController:
	for jelly in jellies:
		var body := jelly.body
		var reach := radius + body.particle_radius
		if not body.aabb.grow(reach).has_point(at):
			continue
		var outline := body.positions
		if Geometry2D.is_point_in_polygon(at, outline):
			return jelly
		var n := body.particle_count
		for i in n:
			if at.distance_to(Geometry2D.get_closest_point_to_segment(at, outline[i], outline[(i + 1) % n])) < reach:
				return jelly
	return null


## Where the jelly made by merging sources at `a` and `b` appears. It is larger than
## either source, so it is placed where it overlaps the remaining jellies least:
## candidates are the midpoint, points toward each source and points above the
## midpoint (each kept inside the walls and above the floor); the first with the smallest total
## overlap wins. Overlap left over is resolved by the solver's penetration recovery,
## which is gradual, so less of it means less visible interpenetration.
## Call after the sources have been removed from `jellies`.
func merge_position(a: Vector2, b: Vector2, radius: float) -> Vector2:
	var mid := (a + b) * 0.5
	var candidates: Array[Vector2] = [mid, mid.lerp(a, 0.5), mid.lerp(b, 0.5)]
	for k in [0.25, 0.5, 0.75]:
		candidates.append(mid + Vector2(0.0, -radius * k))
	var best := mid
	var best_overlap := INF
	for c in candidates:
		var p := clear_of_bounds(c, radius)
		var overlap := 0.0
		for jelly in jellies:
			var other := JellyTiers.get_tier(jelly.tier).radius
			overlap += maxf(radius + other - p.distance_to(jelly.body.centroid), 0.0)
		if overlap < best_overlap - 0.01:
			best_overlap = overlap
			best = p
	return best


## Moves a circle centre so a jelly of `radius` there does not overlap the walls or
## the floor. Used for merge results, which are larger than their sources.
func clear_of_bounds(center: Vector2, radius: float) -> Vector2:
	var b := JellyPopLevel.BOUNDS
	return Vector2(clampf(center.x, b.position.x + radius, b.end.x - radius), minf(center.y, b.end.y - radius))


func _submit_best() -> void:
	if save != null and save.submit_score(score):
		best_score = save.best_score


func _set_state(value: State) -> void:
	if value != state:
		state = value
		state_changed.emit(state)


# --- Input ---

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_ESCAPE, KEY_P:
				toggle_pause()
			KEY_SPACE:
				shoot()
			KEY_G:
				activate_grip()
			KEY_R:
				restart()
			_:
				return
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var point := _to_world(event.position)
		set_pointer(point)
		if event.pressed:
			if state != State.PLAYING:
				return
			if grip.is_active():
				_begin_grip_drag(point)
			else:
				aiming = true
				aim_angle = aim_toward(point)
		else:
			if _grip_jelly != null:
				_end_grip_drag()
			elif aiming:
				aiming = false
				aim_angle = aim_toward(point)
				shoot()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion:
		var point := _to_world(event.position)
		set_pointer(point)
		if aiming and state == State.PLAYING:
			aim_angle = aim_toward(point)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if state == State.PLAYING:
				pause()
			elif state == State.PAUSED:
				resume()
		NOTIFICATION_APPLICATION_PAUSED:
			pause()
		NOTIFICATION_WM_CLOSE_REQUEST:
			_submit_best()


func _to_world(viewport_position: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * viewport_position


## Shows the whole 480 x 854 design view on any screen shape: extra height goes
## above the play area (the HUD sits there), extra width to the sides.
func _fit_camera() -> void:
	var visible := get_viewport_rect().size
	var view := JellyPopLevel.VIEW_SIZE
	var y := view.y - visible.y * 0.5 if visible.y > view.y else view.y * 0.5
	camera.position = Vector2(view.x * 0.5, y)
