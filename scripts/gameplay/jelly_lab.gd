class_name JellyLab
extends Node2D
## Jelly Lab: playground scene controller. Handles spawning/resetting jellies,
## pointer dragging, keyboard shortcuts and HUD text. Physics lives in
## SoftBodyWorld; this script only orchestrates.
##
## Keys: R reset, Space spawn, D debug overlay, Esc pause, Tab physics panel.

const JELLY_SCENE := preload("res://scenes/jelly/jelly.tscn")
const PALETTE: Array[Color] = [
	Color("ff5fa2"), # bubblegum
	Color("4fd1ff"), # sky
	Color("7cf07a"), # lime
	Color("ffc43d"), # mango
	Color("b07cff"), # grape
	Color("ff8a4c"), # tangerine
]
const START_POSITION := Vector2(240, 240)

@export var max_jellies: int = 16

## Shared material parameters for all jellies (edited live by the debug panel).
var params := SoftBodyParams.new()

@onready var world: SoftBodyWorld = $World
@onready var jellies: Node2D = $Jellies
@onready var arena: ArenaRenderer = $Arena
@onready var debug_draw: PhysicsDebugDraw = $DebugDraw
@onready var panel: DebugPanel = $UI/DebugPanel
@onready var hud: Label = $UI/Hud

var _spawn_count: int = 0
var _pointer_world := Vector2.ZERO


func _ready() -> void:
	arena.world = world
	arena.queue_redraw()
	debug_draw.world = world
	panel.setup(self)
	reset_lab()


func _process(_delta: float) -> void:
	hud.text = "FPS %d   jellies %d   physics %.2f ms (%s)%s\nDrag: pull/fling   Space: spawn   R: reset\nD: debug   Esc: pause   Tab: panel" % [
		Engine.get_frames_per_second(),
		world.bodies.size(),
		world.average_step_usec / 1000.0,
		world.backend_name(),
		"   PAUSED" if world.paused else "",
	]


# --- Lab actions (also used by the debug panel and tests) ---

func reset_lab() -> void:
	world.grab.release()
	for child in jellies.get_children():
		(child as JellyController).despawn()
		jellies.remove_child(child)
	_spawn_count = 0
	spawn_attempted = 0
	spawn_accepted = 0
	spawn_refused_full = 0
	spawn_refused_no_space = 0
	spawn_candidates_rejected = 0
	spawn_jelly(START_POSITION)


func spawn_jelly(at: Vector2, color: Color = Color(0, 0, 0, 0)) -> JellyController:
	if world.bodies.size() >= max_jellies:
		return null
	if color.a == 0.0:
		color = PALETTE[_spawn_count % PALETTE.size()]
	_spawn_count += 1
	var jelly := JELLY_SCENE.instantiate() as JellyController
	jellies.add_child(jelly)
	jelly.setup(world, params, at, color)
	return jelly


## Spawn bookkeeping since the last reset_lab(): requests made by spawn_random(),
## how many produced a jelly, how many were refused (split by reason), and how many
## individual candidate positions were rejected while searching.
var spawn_attempted: int = 0
var spawn_accepted: int = 0
var spawn_refused_full: int = 0       # refused because max_jellies is reached
var spawn_refused_no_space: int = 0   # refused because no candidate position was valid
var spawn_candidates_rejected: int = 0

const SPAWN_CANDIDATES := 24
const SPAWN_ROW_TRIES := 3


## Spawns at a random valid spot near the top, searching higher rows when crowded.
## Returns null (and spawns nothing) if no candidate position is valid; it never
## falls back to a position that overlaps an existing jelly.
func spawn_random() -> JellyController:
	spawn_attempted += 1
	if world.bodies.size() >= max_jellies:
		spawn_refused_full += 1
		return null
	var b := world.bounds
	var margin := params.radius + 4.0
	for attempt in SPAWN_CANDIDATES:
		var at := Vector2(
				randf_range(b.position.x + margin, b.end.x - margin),
				150.0 - (attempt / SPAWN_ROW_TRIES) * params.radius)
		if is_spawn_position_valid(at):
			spawn_accepted += 1
			return spawn_jelly(at)
		spawn_candidates_rejected += 1
	spawn_refused_no_space += 1
	return null


## True if a new jelly of the shared parameters, centred at `at`, would not touch any
## existing jelly. The new jelly's outer radius is params.radius; an existing jelly's
## outer boundary is its particle outline offset by its particle radius, so the
## centre must be at least params.radius + body.particle_radius from the outline and
## not inside it. Gameplay-layer check: physics code is not involved.
func is_spawn_position_valid(at: Vector2) -> bool:
	for body in world.bodies:
		var reach: float = params.radius + body.particle_radius
		if not body.aabb.grow(reach).has_point(at):
			continue # cheap reject: far from this jelly
		var outline := body.positions
		if Geometry2D.is_point_in_polygon(at, outline):
			return false
		var n := body.particle_count
		for i in n:
			var closest := Geometry2D.get_closest_point_to_segment(at, outline[i], outline[(i + 1) % n])
			if at.distance_to(closest) < reach:
				return false
	return true


## Applies a structural parameter change (particle count) to every jelly.
func rebuild_all() -> void:
	world.grab.release()
	for child in jellies.get_children():
		(child as JellyController).rebuild()


func refresh_masses() -> void:
	for body in world.bodies:
		body.update_mass()


func toggle_debug() -> void:
	debug_draw.visible = not debug_draw.visible
	panel.sync_from_state()


func toggle_pause() -> void:
	world.paused = not world.paused
	panel.sync_from_state()


# --- Input ---

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_R:
				reset_lab()
			KEY_SPACE:
				spawn_random()
			KEY_D:
				toggle_debug()
			KEY_ESCAPE:
				toggle_pause()
			KEY_TAB:
				panel.toggle_expanded()
			_:
				return
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_pointer_world = _to_world(event.position)
		if event.pressed:
			var body := world.pick_body(_pointer_world)
			if body != null and world.grab.begin(body, _pointer_world):
				get_viewport().set_input_as_handled()
		else:
			world.grab.release()
		return

	if event is InputEventMouseMotion:
		_pointer_world = _to_world(event.position)
		if world.grab.is_active():
			world.grab.target = _pointer_world


## Converts a viewport-space event position to world space (camera aware).
func _to_world(viewport_position: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * viewport_position
