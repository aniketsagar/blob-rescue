class_name RustPhysicsBackend
extends PhysicsBackend
## Runs the tick in the native solver (class JellyPhysicsWorld, rust/).
##
## Every tick the world settings, parameters, particle state and grab are copied to
## the native world, it takes one step, and the results are copied back into the
## SoftBody2D objects. A body's rest structure is copied only when it is first seen
## or rebuilt (SoftBody2D.build_revision). This keeps every outside write to the
## bodies working, at the cost of copying the state each way.
##
## One difference from the reference: a grab on a body that is not in the world is
## ignored (the game never does that).

## Referred to by name so this script loads when the library is missing.
const NATIVE_CLASS := &"JellyPhysicsWorld"


class Entry:
	var handle: int = -1
	var revision: int = -1


var _native: RefCounted
## SoftBody2D -> Entry
var _entries := {}
## Handles in the native world's solve order.
var _order := PackedInt64Array()


static func is_available() -> bool:
	return ClassDB.class_exists(NATIVE_CLASS) and ClassDB.can_instantiate(NATIVE_CLASS)


func _init() -> void:
	if is_available():
		_native = ClassDB.instantiate(NATIVE_CLASS)


func backend_name() -> String:
	return "rust"


## Time the last step spent inside the native solver, without the copying.
func solver_usec() -> int:
	return _native.last_step_usec() if _native != null else 0


func step(world: SoftBodyWorld, dt: float) -> void:
	if _native == null:
		push_error("RustPhysicsBackend: the native library is not loaded")
		return
	_upload(world)
	var rebuilt: PackedInt64Array = _native.step(dt)
	_download(world, rebuilt)


func _upload(world: SoftBodyWorld) -> void:
	_native.set_config(world.bounds, world.gravity, world.iterations, world.substeps,
			world.recovery_cap_factor, world.contact_passes, world.recovery_passes,
			world.shell_target_factor, world.shell_gate_factor)
	_forget_removed(world)

	var packed_params := {} # one conversion per shared SoftBodyParams
	var order := PackedInt64Array()
	for body in world.bodies:
		var p := body.params
		var values: PackedFloat64Array
		if packed_params.has(p):
			values = packed_params[p]
		else:
			values = PackedFloat64Array([p.particle_count, p.radius, p.mass, p.stiffness,
					p.edge_stiffness, p.bending_stiffness, p.area_stiffness, p.pressure,
					p.damping, p.elasticity, p.friction])
			packed_params[p] = values

		var entry: Entry = _entries.get(body)
		if entry == null:
			entry = Entry.new()
			entry.handle = _native.add_body(values, Vector2.ZERO)
			_entries[body] = entry
			_order.append(entry.handle)
		else:
			_native.set_params(entry.handle, values)
		if entry.revision != body.build_revision:
			_native.set_structure(entry.handle, body.particle_radius, body.rest_area, body.winding_sign,
					body.rest_offsets, body.edge_constraints.rest_lengths, body.bend_constraints.rest_lengths)
			entry.revision = body.build_revision
		_native.set_state(entry.handle, body.positions, body.prev_positions, body.inv_masses)
		order.append(entry.handle)

	if order != _order:
		if _native.set_order(order):
			_order = order

	var grab := world.grab
	var grabbed: Entry = _entries.get(grab.body) if grab.is_active() else null
	if grabbed != null:
		_native.grab_configure(grab.strength, grab.max_step_factor)
		_native.grab_set_patch(grabbed.handle, grab.patch_indices(), grab.patch_offsets(), grab.patch_weights())
		_native.grab_set_target(grab.target)
	else:
		_native.grab_release()


func _forget_removed(world: SoftBodyWorld) -> void:
	if _entries.is_empty():
		return
	var present := {}
	for body in world.bodies:
		present[body] = true
	for body: SoftBody2D in _entries.keys():
		if not present.has(body):
			var handle: int = (_entries[body] as Entry).handle
			_native.remove_body(handle)
			_order.remove_at(_order.find(handle))
			_entries.erase(body)


func _download(world: SoftBodyWorld, rebuilt: PackedInt64Array) -> void:
	for body in world.bodies:
		var entry: Entry = _entries[body]
		if rebuilt.has(entry.handle):
			# The world rebuilds it, so warnings, signals and grab release behave as
			# with the reference solver. The new revision is uploaded next tick.
			world.recover_body(body)
			continue
		body.positions = _native.positions(entry.handle)
		body.prev_positions = _native.prev_positions(entry.handle)
		var d: PackedFloat64Array = _native.derived(entry.handle)
		body.centroid = Vector2(d[0], d[1])
		body.rotation = d[2]
		body.aabb = Rect2(d[3], d[4], d[5], d[6])
	world.contacts.replace(_native.contacts())
