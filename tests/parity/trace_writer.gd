extends RefCounted
## Writes parity traces: the operations applied to the GDScript reference solver and
## the state it produced, for replay by the Rust binary
## `rust/jelly_physics_bench/src/bin/parity.rs`. All values are little-endian.
##
## Trace file: magic "JPT1", then records until Op.END. Phase file: magic "JPP1",
## then records until PhaseOp.END. The two enums must match trace.rs.

enum Op {
	END, CONFIG, ADD, REMOVE, REBUILD, PARAMS, MASS, SET_PARTICLE,
	GRAB_BEGIN, GRAB_TARGET, GRAB_RELEASE, GRAB_CONFIG, STEP, STRUCTURE,
}

enum PhaseOp {
	END, LOAD, UPDATE_DERIVED, INTEGRATE, BOUNDS_RESPONSE, BENDING, SHAPE, EDGES, AREA,
	PROJECT, PAIR, SHELL, RECOVER, GRAB, STIFFNESS, POLYGON,
}

var file: FileAccess


func open(path: String, magic: String) -> bool:
	file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write %s (error %d)" % [path, FileAccess.get_open_error()])
		return false
	file.store_buffer(magic.to_ascii_buffer())
	return true


func close() -> void:
	op(0)
	file.close()


func op(code: int) -> void:
	file.store_8(code)


func u32(value: int) -> void:
	file.store_32(value)


func f32(value: float) -> void:
	file.store_float(value)


func f64(value: float) -> void:
	file.store_double(value)


func vec(value: Vector2) -> void:
	file.store_float(value.x)
	file.store_float(value.y)


func rect(value: Rect2) -> void:
	vec(value.position)
	vec(value.size)


## Length-prefixed array of vectors.
func vecs(values: PackedVector2Array) -> void:
	u32(values.size())
	file.store_buffer(values.to_byte_array())


func floats(values: PackedFloat32Array) -> void:
	u32(values.size())
	file.store_buffer(values.to_byte_array())


func params(p: SoftBodyParams) -> void:
	for value: float in [float(p.particle_count), p.radius, p.mass, p.stiffness, p.edge_stiffness,
			p.bending_stiffness, p.area_stiffness, p.pressure, p.damping, p.elasticity, p.friction]:
		f64(value)


func structure(body: SoftBody2D) -> void:
	f64(body.particle_radius)
	f64(body.rest_area)
	f64(body.winding_sign)
	vecs(body.rest_offsets)
	floats(body.edge_constraints.rest_lengths)
	floats(body.bend_constraints.rest_lengths)


## Particle and derived state of one body.
func state(body: SoftBody2D) -> void:
	vecs(body.positions)
	vecs(body.prev_positions)
	floats(body.inv_masses)
	vec(body.centroid)
	f64(body.rotation)
	rect(body.aabb)


func contacts(buffer: CollisionSolver.ContactBuffer) -> void:
	u32(buffer.count)
	file.store_buffer(buffer.points.slice(0, buffer.count).to_byte_array())
