class_name BlobRescueGame
extends JellyPopGame
## Blob Rescue prototype (SESSION-023): a big translucent blob hangs in the box with
## baby jellies trapped inside. The player shoots explosive jellies (bombs) from the
## bottom launcher to blast openings; babies fall out through them and are rescued in
## the safe zone at the bottom. A blast that directly hits a baby kills it and the
## level is lost. Scene: scenes/main/blob_rescue.tscn. The merge game and its scene are
## unchanged; this mode reuses JellyPopGame's launcher, aiming, input, world stepping
## and restart through its hooks.
##
## Pieces:
## - box: side walls and floor are the world bounds (JellyPopLevel.BOUNDS); a static
##   ceiling body at CEILING_Y;
## - blob: a BlobField (damageable material grid, see its class comment for the
##   approximation); every horizontal run of solid cells is one static SoftBody2D, so
##   bombs and babies collide with it; rows are rebuilt when an explosion changes them;
## - babies: tier-0 jellies spawned in cavities carved into the blob; gravity, normal
##   collisions; a baby whose centre passes below safe_zone_top is rescued (removed);
## - bombs: tier-0 jellies shot by the launcher. A bomb explodes, at its centre, on the
##   first tick it touches the blob (a solid cell), a baby, a wall, the floor or the
##   ceiling, or when its fuse (fuse_time) runs out;
## - explosion: BlobField.damage(centre, explosion_radius, explosion_damage) and the
##   row rebuild; blob health = blob_max_health x remaining material fraction;
## - baby death (deterministic, separate from blob damage): a baby dies if the bomb
##   touched it, or if the blast centre is within baby_kill_distance of the baby's
##   collision edge (the nearest particle circle). Blob material does not shield;
##   explosion_radius only affects the blob;
## - blast push: every surviving baby whose centre is within baby_push_radius of the
##   blast centre gets a velocity away from it, strongest at the centre and added to
##   what it already has. Blob material does not block it;
## - win when every baby is rescued; loss as soon as one dies. Both end the run
##   (end_game(): world paused); restart() rebuilds the blob and the babies.
## Off in this mode: merging, wall adhesion, depth and jam game over, score/best score.

enum Outcome { NONE, WON, FAILED }
enum Role { BOMB, BABY, DEAD }

const CEILING_Y := 100.0
const CEILING_THICKNESS := 24.0
const STATIC_RADIUS := 6.0
const BOMB_COLOR := Color("ff4a3d")
const BABY_COLORS: Array[Color] = [Color("ffe14d"), Color("7dffb2"), Color("ff9de2"), Color("9dd7ff"), Color("ffc27d")]
const DEAD_COLOR := Color("5a5a66")
## Baby positions relative to the blob centre, in units of the blob radius (the
## first baby_count are used).
const BABY_SLOTS: Array[Vector2] = [Vector2(-0.42, 0.12), Vector2(0.4, 0.02), Vector2(0.0, -0.45), Vector2(-0.12, 0.5), Vector2(0.45, -0.42)]

signal exploded(at: Vector2, radius: float, removed: float, killed: int)
signal baby_rescued(at: Vector2)
signal baby_died(at: Vector2)
signal outcome_changed(outcome: int)
## The blob's material changed (reset or explosion): redraw it.
signal blob_changed

@export_group("Blob")
@export var blob_center := Vector2(240, 300)
@export var blob_radius: float = 132.0
@export var cell_size: float = 16.0
@export var blob_max_health: float = 1000.0
@export_group("Babies")
@export_range(1, 5) var baby_count: int = 3
## A baby whose centre goes below this y is rescued (the safe zone reaches the floor).
@export var safe_zone_top: float = 610.0
@export_group("Explosives")
@export var explosion_radius: float = 56.0
## Material removed at the blast centre (a cell holds 1.0); falls off linearly to 0 at
## explosion_radius.
@export var explosion_damage: float = 1.4
## A baby dies if a blast centre is within this distance of its collision edge.
@export var baby_kill_distance: float = 14.0
## A bomb explodes by itself this long after launch.
@export var fuse_time: float = 3.0
@export_group("Blast push")
## A blast pushes babies whose centre is closer than this (independent of
## explosion_radius). 0 turns the push off.
@export var baby_push_radius: float = 90.0
## Push speed (px/s) at the blast centre.
@export var baby_push_speed: float = 350.0
## Shape of the fade with distance: speed x (1 - d / radius) ^ falloff; 1 = linear.
@export_range(0.25, 4.0, 0.05) var baby_push_falloff: float = 1.0
## A push never takes a baby above this speed (px/s). A baby already moving faster
## keeps its speed. The solver's own limit is about 1,195 px/s.
@export var baby_push_max_speed: float = 500.0

var field := BlobField.new()
var outcome: Outcome = Outcome.NONE
var babies_total: int = 0
var babies_rescued: int = 0
var babies_dead: int = 0
var ceiling_body: SoftBody2D = null
## Static bodies of the blob, one array per grid row.
var _row_bodies: Array = []
var _static_params := SoftBodyParams.new()
## SoftBody2D -> Role
var _roles := {}
var _spawn_role: Role = Role.BOMB


# --- Level ---

func _build_level() -> void:
	config = config.duplicate()
	config.max_jellies = 200
	config.wall_adhesion_enabled = false
	adhesion.enabled = false
	var b := JellyPopLevel.BOUNDS
	var rect := Rect2(b.position.x, CEILING_Y - CEILING_THICKNESS, b.size.x, CEILING_THICKNESS)
	ceiling_body = _static_rect(rect)
	field.setup(blob_center, blob_radius, cell_size)
	_row_bodies.resize(field.rows)
	for r in field.rows:
		_row_bodies[r] = []


func _static_rect(rect: Rect2) -> SoftBody2D:
	var inner := rect.grow(-STATIC_RADIUS)
	var outline := PackedVector2Array([inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y)])
	var body := SoftBody2D.new(_static_params, Vector2.ZERO)
	body.build_static_outline(outline, STATIC_RADIUS)
	world.add_body(body)
	return body


func restart() -> void:
	super()
	outcome = Outcome.NONE
	babies_rescued = 0
	babies_dead = 0
	var cavities := []
	var baby_r := JellyTiers.get_tier(0).radius
	var spots: Array[Vector2] = []
	for i in baby_count:
		var at := blob_center + BABY_SLOTS[i] * blob_radius
		spots.append(at)
		cavities.append([at, baby_r + 7.0])
	field.reset(cavities)
	_rebuild_rows(0, field.rows - 1)
	_spawn_role = Role.BABY
	for i in spots.size():
		var baby := spawn_jelly(0, spots[i], Vector2.ZERO)
		baby.renderer.base_color = BABY_COLORS[i % BABY_COLORS.size()]
		baby.renderer.eye_size = 0.17
	_spawn_role = Role.BOMB
	babies_total = spots.size()
	blob_changed.emit()
	outcome_changed.emit(outcome)


## Rebuilds the static bodies of rows r0..r1 from the field.
func _rebuild_rows(r0: int, r1: int) -> void:
	for r in range(maxi(r0, 0), mini(r1, field.rows - 1) + 1):
		for body in _row_bodies[r]:
			world.remove_body(body)
		var bodies: Array[SoftBody2D] = []
		for rect in field.row_runs(r):
			bodies.append(_static_rect(rect))
		_row_bodies[r] = bodies


## Number of static bodies the blob currently uses.
func blob_body_count() -> int:
	var n := 0
	for row in _row_bodies:
		n += row.size()
	return n


func blob_health() -> float:
	return blob_max_health * field.health_fraction()


# --- Jellies ---

func spawn_jelly(tier_index: int, at: Vector2, speed: Vector2) -> JellyController:
	var jelly := super(tier_index, at, speed)
	_roles[jelly.body] = _spawn_role
	return jelly


func is_baby(jelly: JellyController) -> bool:
	return jelly.body != null and _roles.get(jelly.body, Role.BOMB) == Role.BABY


func babies() -> Array[JellyController]:
	var result: Array[JellyController] = []
	for jelly in jellies:
		if is_baby(jelly):
			result.append(jelly)
	return result


func bombs() -> Array[JellyController]:
	var result: Array[JellyController] = []
	for jelly in jellies:
		if jelly.body != null and _roles.get(jelly.body, Role.BOMB) == Role.BOMB:
			result.append(jelly)
	return result


func is_dead(jelly: JellyController) -> bool:
	return jelly.body != null and _roles.get(jelly.body, Role.BOMB) == Role.DEAD


## Babies still to rescue (alive, not yet in the safe zone).
func babies_remaining() -> int:
	return babies_total - babies_rescued - babies_dead


func jelly_color(_tier_index: int) -> Color:
	return BOMB_COLOR


func _roll_tier() -> int:
	return 0


# --- Step ---

func _on_world_stepped(dt: float) -> void:
	super(dt)
	if state != State.PLAYING:
		return
	for bomb in bombs():
		var hit_baby := _bomb_touching_baby(bomb)
		if hit_baby != null or _bomb_triggered(bomb):
			explode_at(bomb.body.centroid, hit_baby)
			_remove(bomb)
			if state != State.PLAYING:
				return
	for baby in babies():
		if baby.body.centroid.y >= safe_zone_top:
			babies_rescued += 1
			baby_rescued.emit(baby.body.centroid)
			_remove(baby)
	if babies_total > 0 and babies_rescued == babies_total:
		_finish(Outcome.WON)


func _bomb_triggered(bomb: JellyController) -> bool:
	var body := bomb.body
	if bomb.age >= fuse_time:
		return true
	var b := JellyPopLevel.BOUNDS
	if body.aabb.position.x <= b.position.x + 0.5 or body.aabb.end.x >= b.end.x - 0.5 \
			or body.aabb.end.y >= b.end.y - 0.5 or body.aabb.position.y <= CEILING_Y + 0.5:
		return true
	var touch := body.particle_radius + 1.0
	for p in body.positions:
		if field.circle_touches_solid(p, touch):
			return true
	return false


func _bomb_touching_baby(bomb: JellyController) -> JellyController:
	for baby in babies():
		if not bomb.body.aabb.grow(1.0).intersects(baby.body.aabb):
			continue
		var reach := bomb.body.particle_radius + baby.body.particle_radius + 1.0
		for p in bomb.body.positions:
			for q in baby.body.positions:
				if p.distance_squared_to(q) <= reach * reach:
					return baby
	return null


## Explodes at `at`: damages the blob, rebuilds the changed rows, kills babies hit
## directly (`direct`, or any baby whose edge is within baby_kill_distance), pushes
## the survivors, then checks for failure. Public for tests and tools.
func explode_at(at: Vector2, direct: JellyController = null) -> int:
	var removed := field.damage(at, explosion_radius, explosion_damage)
	if field.dirty_row_min >= 0:
		_rebuild_rows(field.dirty_row_min, field.dirty_row_max)
	var killed := 0
	for baby in babies():
		if baby == direct or baby_edge_distance(baby, at) <= baby_kill_distance:
			_kill(baby)
			killed += 1
	for baby in babies(): # the dead are no longer listed
		_push_baby(baby, at)
	exploded.emit(at, explosion_radius, removed, killed)
	blob_changed.emit()
	if killed > 0:
		_finish(Outcome.FAILED)
	return killed


## Distance from `at` to the collision edge of `baby` (nearest particle circle;
## negative inside it).
func baby_edge_distance(baby: JellyController, at: Vector2) -> float:
	var best := INF
	for p in baby.body.positions:
		best = minf(best, p.distance_to(at))
	return best - baby.body.particle_radius


## The velocity (px/s) a blast at `at` gives a baby centred at `from`. Straight up if
## the two coincide.
func baby_push_velocity(from: Vector2, at: Vector2) -> Vector2:
	var away := from - at
	var distance := away.length()
	if distance >= baby_push_radius:
		return Vector2.ZERO
	var direction := away / distance if distance > 0.001 else Vector2.UP
	return direction * baby_push_speed * pow(1.0 - distance / baby_push_radius, baby_push_falloff)


## Adds the blast push to the baby's mean velocity. set_step_velocity() makes the
## velocity uniform, so the baby's wobble at that instant is dropped.
func _push_baby(baby: JellyController, at: Vector2) -> void:
	var push := baby_push_velocity(baby.body.centroid, at)
	if push == Vector2.ZERO:
		return
	var h := _substep_seconds()
	var current := baby.body.mean_step_velocity() / h
	var pushed := (current + push).limit_length(maxf(baby_push_max_speed, current.length()))
	baby.body.set_step_velocity(pushed * h)


func _kill(baby: JellyController) -> void:
	babies_dead += 1
	baby.renderer.base_color = DEAD_COLOR
	baby_died.emit(baby.body.centroid)
	_roles[baby.body] = Role.DEAD # never rescued or killed again; stays in the box, grey


func _finish(result: Outcome) -> void:
	if outcome != Outcome.NONE:
		return
	outcome = result
	outcome_changed.emit(outcome)
	end_game()


# --- Hooks: what this mode turns off ---

func _apply_attachments() -> void:
	pass


func _resolve_merges() -> void:
	pass


func _update_loss_timers(_dt: float) -> void:
	depth_timer = 0.0
	jam_timer = 0.0


func depth_rule_enabled() -> bool:
	return false


func _forget_attachments(body: SoftBody2D) -> void:
	super(body)
	_roles.erase(body)


func _clear_attachments() -> void:
	super()
	_roles.clear()


func _submit_best() -> void:
	pass


## Screen to world without the explosion's camera shake (ExplosionFx moves the camera
## by its offset), so aiming stays where the player points.
func _to_world(viewport_position: Vector2) -> Vector2:
	return super(viewport_position) - camera.offset


## The aiming guide stops at the ceiling and at the blob.
func _trajectory_blocked(p: Vector2, radius: float) -> bool:
	if p.y < CEILING_Y + radius or field.circle_touches_solid(p, radius):
		return true
	return super(p, radius)
