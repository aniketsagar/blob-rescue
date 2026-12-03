class_name SoftBodyWorld
extends Node
## Owns all soft bodies and steps them together on Godot's fixed physics tick.
##
## The solving itself is done by a PhysicsBackend: GDScriptPhysicsBackend (the
## reference, where the step schedule is documented) or RustPhysicsBackend (the same
## schedule in native code). The world's properties, bodies, grab and contacts are
## the same with both.
##
## Which backend runs, highest priority first:
##   1. use_backend()
##   2. the command-line user argument  -- physics=gdscript|rust|auto
##   3. the project setting jellypop/physics/backend
##   4. the `backend` property
## RUST and AUTO fall back to GDScript, with a warning, if the native library is not
## loaded.

signal body_recovered(body: SoftBody2D)
## Emitted at the end of every step(), after all bodies are solved. Listeners may add
## or remove bodies here: the solver is not running.
signal stepped(dt: float)

enum Backend { GDSCRIPT, RUST, AUTO }

const BACKEND_SETTING := "jellypop/physics/backend"
const BACKEND_ARGUMENT := "physics="

## Requested solver. Defaults to the reference, so that tools which create a bare
## world measure it; the Jelly Lab scene asks for AUTO.
@export var backend: Backend = Backend.GDSCRIPT:
	set(value):
		if value != backend:
			backend = value
			_solver = null
## Play area. Floor = bottom edge, walls = left/right edges, top is open.
@export var bounds := Rect2(14.0, -4000.0, 452.0, 4778.0)
@export_range(0.0, 5000.0, 10.0) var gravity: float = 1400.0
@export_range(1, 30, 1) var iterations: int = 6
@export_range(1, 8, 1) var substeps: int = 4
@export var paused: bool = false
## Deep-penetration recovery: largest correction per particle per contact pass, in
## particle radii (see CollisionSolver.recover_embedded). 0 disables recovery.
@export_range(0.0, 2.0, 0.05) var recovery_cap_factor: float = 1.0
## How many jelly-vs-jelly contact passes run per substep (the existing schedule is 1).
@export_range(1, 4, 1) var contact_passes: int = 1
## Maximum number of times penetration recovery runs after each contact pass. A
## repeat only happens while the previous pass still recovered a particle.
@export_range(1, 4, 1) var recovery_passes: int = 2
## Edge-skin contact (CollisionSolver.resolve_shell_contacts): particles outside another
## outline but nearer to its edge than this fraction of (ra + rb) are pushed away. 0 = off.
@export_range(0.0, 1.0, 0.05) var shell_target_factor: float = 1.0
## Particles closer than this fraction of the contact distance to a particle of another
## jelly become edge-skin candidates.
@export_range(0.3, 1.0, 0.05) var shell_gate_factor: float = 0.75

var bodies: Array[SoftBody2D] = []
var grab := GrabConstraint.new()
var contacts := CollisionSolver.ContactBuffer.new()
## Wall-clock cost of the last step in microseconds (for the HUD).
var last_step_usec: int = 0
## Average of the last step costs (exponential moving average).
var average_step_usec: float = 0.0

var _solver: PhysicsBackend


func add_body(body: SoftBody2D) -> void:
	if not bodies.has(body):
		bodies.append(body)


func remove_body(body: SoftBody2D) -> void:
	if grab.body == body:
		grab.release()
	bodies.erase(body)


func _physics_process(delta: float) -> void:
	if paused:
		return
	step(delta)


## Advances the simulation by `dt` seconds. Public so tests can drive it.
func step(dt: float) -> void:
	var solver := current_backend()
	var start := Time.get_ticks_usec()
	solver.step(self, dt)
	last_step_usec = Time.get_ticks_usec() - start
	average_step_usec = lerpf(average_step_usec, float(last_step_usec), 0.05)
	stepped.emit(dt)


## Runs this world on `solver`, ignoring the argument, setting and property.
## Used by tests that compare backends.
func use_backend(solver: PhysicsBackend) -> void:
	_solver = solver


## The backend in use, created on first need.
func current_backend() -> PhysicsBackend:
	if _solver == null:
		_solver = _create_backend(requested_backend())
		if is_inside_tree():
			print("SoftBodyWorld: physics backend = ", _solver.backend_name())
	return _solver


## "gdscript" or "rust": what actually runs, after any fallback.
func backend_name() -> String:
	return current_backend().backend_name()


## The backend asked for by argument, project setting or property.
func requested_backend() -> Backend:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(BACKEND_ARGUMENT):
			return _parsed_or_default(argument.trim_prefix(BACKEND_ARGUMENT), "argument")
	if ProjectSettings.has_setting(BACKEND_SETTING):
		return _parsed_or_default(str(ProjectSettings.get_setting(BACKEND_SETTING)), "project setting")
	return backend


## The Backend value named by `text`, or -1.
static func parse_backend(text: String) -> int:
	match text.strip_edges().to_lower():
		"gdscript":
			return Backend.GDSCRIPT
		"rust":
			return Backend.RUST
		"auto":
			return Backend.AUTO
	return -1


func _parsed_or_default(text: String, source: String) -> Backend:
	var value := parse_backend(text)
	if value < 0:
		push_warning("SoftBodyWorld: unknown physics backend '%s' in the %s, ignored." % [text, source])
		return backend
	return value as Backend


func _create_backend(requested: Backend) -> PhysicsBackend:
	if requested != Backend.GDSCRIPT:
		if RustPhysicsBackend.is_available():
			return RustPhysicsBackend.new()
		push_warning("SoftBodyWorld: native physics library not loaded, using the GDScript solver (build it with rust/build.ps1).")
	return GDScriptPhysicsBackend.new()


## Safety net used by the backends: a body with NaN/INF state is rebuilt at the top
## centre instead of corrupting the whole simulation.
func recover_body(body: SoftBody2D) -> void:
	push_warning("SoftBodyWorld: non-finite soft body state, rebuilding body.")
	if grab.body == body:
		grab.release()
	body.build(Vector2(bounds.get_center().x, bounds.end.y - 500.0))
	body_recovered.emit(body)


## Returns the body under `point` (or within `margin` of its edge), or null.
func pick_body(point: Vector2, margin: float = 16.0) -> SoftBody2D:
	var best: SoftBody2D = null
	var best_dist := INF
	for body in bodies:
		if not body.aabb.grow(margin).has_point(point):
			continue
		var d := body.centroid.distance_to(point)
		if d < best_dist:
			best_dist = d
			best = body
	return best
