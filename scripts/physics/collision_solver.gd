class_name CollisionSolver
extends RefCounted
## Collision handling for soft bodies (the reference solver; the Rust port is in
## rust/jelly_physics/src/collision/).
##
## 1. Static boundaries (floor, left wall, right wall; open top) as half-spaces.
##    resolve_bounds_with_response() runs once per substep right after
##    integration: it projects particles out and rewrites prev_position so the
##    Verlet velocity is reflected with restitution and reduced by friction.
##    project_bounds() is position-only and runs inside the solver iterations.
## 2. Jelly-vs-jelly: particle-vs-particle circle contacts between different
##    bodies, AABB-culled, mass-weighted. A new collider type only needs another
##    static function here; the particle data model does not change.

## Below this normal speed (pixels per step) contacts are inelastic, which
## prevents resting particles from micro-bouncing.
const REST_SPEED := 0.15


## Fixed-capacity buffer of contact points for debug drawing (no allocation per step).
class ContactBuffer:
	var points := PackedVector2Array()
	var count: int = 0

	func _init(capacity: int = 512) -> void:
		points.resize(capacity)

	func clear() -> void:
		count = 0

	func add(point: Vector2) -> void:
		if count < points.size():
			points[count] = point
			count += 1

	## Takes over a whole list of contact points, keeping the capacity.
	func replace(values: PackedVector2Array) -> void:
		var capacity := points.size()
		points = values
		count = mini(values.size(), capacity)
		points.resize(capacity)


## Fixed-capacity list of (particle, own body, other body) triples: particles that were
## found much closer to another jelly's particle than the contact distance in
## solve_body_pair(), i.e. candidates for edge-skin contact (resolve_shell_contacts).
class ShellBuffer:
	var own := []
	var other := []
	var indices := PackedInt32Array()
	## Index in `other` of the particle that triggered the candidate (the nearest one).
	var near := PackedInt32Array()
	var count: int = 0

	func _init(capacity: int = 256) -> void:
		indices.resize(capacity)
		near.resize(capacity)
		own.resize(capacity)
		other.resize(capacity)

	func clear() -> void:
		count = 0

	func add(p_own: SoftBody2D, index: int, p_other: SoftBody2D, near_index: int) -> void:
		if count < indices.size():
			own[count] = p_own
			other[count] = p_other
			indices[count] = index
			near[count] = near_index
			count += 1


static func resolve_bounds_with_response(body: SoftBody2D, bounds: Rect2, contacts: ContactBuffer) -> void:
	var r := body.particle_radius
	var min_x := bounds.position.x + r
	var max_x := bounds.end.x - r
	var max_y := bounds.end.y - r
	var elasticity := body.params.elasticity
	var tangent_keep := 1.0 - body.params.friction
	var pos := body.positions # shared storage, see SoftBody2D note
	var prev := body.prev_positions

	for i in body.particle_count:
		var p := pos[i]
		if p.x >= min_x and p.x <= max_x and p.y <= max_y:
			continue
		var v := p - prev[i]
		if p.y > max_y:
			p.y = max_y
			v = _reflect(v, Vector2.UP, elasticity, tangent_keep)
		if p.x < min_x:
			p.x = min_x
			v = _reflect(v, Vector2.RIGHT, elasticity, tangent_keep)
		elif p.x > max_x:
			p.x = max_x
			v = _reflect(v, Vector2.LEFT, elasticity, tangent_keep)
		pos[i] = p
		prev[i] = p - v
		if contacts != null:
			contacts.add(p)


## n points from the wall into the play area.
static func _reflect(v: Vector2, n: Vector2, elasticity: float, tangent_keep: float) -> Vector2:
	var vn := v.dot(n)
	if vn >= 0.0:
		return v
	var vt := v - n * vn
	var e := elasticity if -vn > REST_SPEED else 0.0
	return vt * tangent_keep - n * (vn * e)


## Position-only projection used inside solver iterations.
static func project_bounds(body: SoftBody2D, bounds: Rect2) -> void:
	var r := body.particle_radius
	var min_x := bounds.position.x + r
	var max_x := bounds.end.x - r
	var max_y := bounds.end.y - r
	var pos := body.positions # shared storage, see SoftBody2D note
	for i in body.particle_count:
		var p := pos[i]
		if p.x >= min_x and p.x <= max_x and p.y <= max_y:
			continue
		pos[i] = Vector2(clampf(p.x, min_x, max_x), minf(p.y, max_y))


## Pushes overlapping particles of two different bodies apart.
## Requires up-to-date aabb on both bodies. Returns the number of contacts.
static func solve_body_pair(a: SoftBody2D, b: SoftBody2D, contacts: ContactBuffer, shell: ShellBuffer = null, gate_sq: float = 0.0) -> int:
	if not a.aabb.intersects(b.aabb):
		return 0
	var min_dist := a.particle_radius + b.particle_radius
	var min_dist_sq := min_dist * min_dist
	var b_zone := b.aabb.grow(a.particle_radius)
	var hits := 0
	var pos_a := a.positions # shared storage, see SoftBody2D note
	var pos_b := b.positions
	var inv_b := b.inv_masses
	for i in a.particle_count:
		var pa := pos_a[i]
		if not b_zone.has_point(pa):
			continue
		var wa := a.inv_masses[i]
		var flagged := false
		for j in b.particle_count:
			var pb := pos_b[j]
			var delta := pb - pa
			var dist_sq := delta.length_squared()
			if dist_sq >= min_dist_sq or dist_sq < 1e-9:
				continue
			var wb := inv_b[j]
			var w := wa + wb
			if w <= 0.0:
				continue
			if shell != null and dist_sq < gate_sq:
				if not flagged:
					shell.add(a, i, b, j) # one candidate per particle of a
					flagged = true
				shell.add(b, j, a, i)
			var dist := sqrt(dist_sq)
			var correction := delta * ((dist - min_dist) / (dist * w))
			pa += correction * wa
			pos_b[j] = pb - correction * wb
			hits += 1
			if contacts != null:
				contacts.add(pa + delta * 0.5)
		pos_a[i] = pa
	return hits


## Deep-penetration recovery: moves particles of `a` that are inside the outline of
## `b` back out through the nearest part of b's boundary. Call it for both ordered
## pairs (a, b) and (b, a). Requires up-to-date aabb on both bodies. Returns the
## number of particles recovered.
##
## solve_body_pair() only reacts when two particle circles overlap, so a particle
## that has slipped between two particles of the other ring, or been pushed past it,
## is never separated again. This pass handles exactly that case.
##
## `cap_factor` is the largest correction applied to one particle per call, in
## particle radii of `a` (SoftBodyWorld.recovery_cap_factor). Recovery is gradual so
## the other jelly's edge particles are not shoved far in one substep. <= 0 disables.
##
## For an embedded particle p of `a` (derivation also in
## docs/architecture/soft-body-architecture.md, "Penetration recovery"):
##   1. Nearest boundary point q of b's outline, found by testing EVERY edge
##      (edge k runs from e0 = b[k] to e1 = b[k+1], q = e0 + t (e1 - e0), t in [0,1]).
##      This handles concave outlines, because no edge is skipped; a degenerate edge
##      (length ~ 0) collapses to its vertex (t = 0).
##   2. n = (q - p) / |q - p|, the outward direction. For a point inside the polygon
##      the nearest boundary point lies outward, and this also behaves at vertices
##      (t = 0 or 1), where a single edge normal would not. If p lies exactly on the
##      boundary (|q - p| ~ 0) the edge normal b.winding_sign * (T.y, -T.x) is used.
##   3. Movement Delta = min(|q - p| + (ra + rb), cap), where ra + rb is the same
##      clearance solve_body_pair() uses for ordinary contacts.
##   4. Positional correction, momentum-conserving and mass-weighted. With inverse
##      masses wa (particle) and w0, w1 (edge ends), and edge effective inverse mass
##      we = (1 - t)^2 w0 + t^2 w1:
##          Lambda = Delta / (wa + we)
##          d_p = +Lambda wa n     d_e0 = -Lambda w0 (1 - t) n     d_e1 = -Lambda w1 t n
##      The point on the edge, (1 - t) e0 + t e1, moves by -Lambda we n, so the
##      particle and the edge point separate by Lambda (wa + we) = Delta along n.
##   5. Verlet state (velocity is implicit, v = pos - prev). Adding the same d to
##      pos AND prev leaves v unchanged, so the separation injects no speed:
##          pos += d ; prev += d
##      (solve_body_pair() moves pos only, which turns its small corrections into
##      velocity; recovery moves can be tens of pixels and must not.)
##   6. Only the approaching part of the relative normal velocity is then removed.
##      To change a particle's velocity by dv with pos fixed, prev' = pos - (v + dv)
##      = prev - dv, i.e. prev moves OPPOSITE to the velocity change:
##          vrel = (v_p - ((1 - t) v_e0 + t v_e1)) . n
##      If vrel < 0 (moving into b), the required change in vrel is -vrel. Spread by
##      the same weights, with s = -vrel / (wa + we):
##          dv_p = +s wa n   -> prev_p  -= s wa n
##          dv_e0 = -s w0 (1 - t) n -> prev_e0 += s w0 (1 - t) n
##          dv_e1 = -s w1 t n       -> prev_e1 += s w1 t n
##      Check: vrel changes by s (wa + we) = -vrel, so it becomes 0. Tangential and
##      separating motion are left alone (restitution 0 for this component only).
static func recover_embedded(a: SoftBody2D, b: SoftBody2D, contacts: ContactBuffer, cap_factor: float) -> int:
	if cap_factor <= 0.0 or not a.aabb.intersects(b.aabb):
		return 0
	var nb := b.particle_count
	if nb < 3:
		return 0 # not a polygon
	var pos_a := a.positions # shared storage, see SoftBody2D note
	var prev_a := a.prev_positions
	var inv_a := a.inv_masses
	var pos_b := b.positions
	var prev_b := b.prev_positions
	var inv_b := b.inv_masses
	# b.aabb is inflated by b's particle radius; the polygon itself lies inside the
	# shrunk box, so a particle outside it cannot be inside the polygon.
	var zone := b.aabb.grow(-b.particle_radius)
	var clearance := a.particle_radius + b.particle_radius
	var cap := a.particle_radius * cap_factor
	var recovered := 0

	for i in a.particle_count:
		var p := pos_a[i]
		if not (is_finite(p.x) and is_finite(p.y)):
			continue
		if not zone.has_point(p) or not Geometry2D.is_point_in_polygon(p, pos_b):
			continue

		# 1. Closest point on the outline, exhaustive over all edges. The same loop
		# counts ray crossings (even-odd rule) to CONFIRM the particle is inside:
		# Geometry2D.is_point_in_polygon triangulates the outline, and for a
		# non-simple outline (momentarily self-crossing under hard impacts) that can
		# report a point far outside as inside, which would pull an innocent particle
		# toward the jelly. Verified in SESSION-003.
		var best_d2 := INF
		var best_k := 0
		var best_t := 0.0
		var best_q := p
		var crossings_odd := false
		for k in nb:
			var k_next := k + 1 if k + 1 < nb else 0
			var e0 := pos_b[k]
			var e1 := pos_b[k_next]
			if (e0.y > p.y) != (e1.y > p.y) and p.x < (e1.x - e0.x) * (p.y - e0.y) / (e1.y - e0.y) + e0.x:
				crossings_odd = not crossings_odd
			var edge := e1 - e0
			var len2 := edge.length_squared()
			var s := 0.0
			if len2 > 1e-12: # degenerate edge: closest point is its vertex
				s = clampf((p - e0).dot(edge) / len2, 0.0, 1.0)
			var q := e0 + edge * s
			var d2 := p.distance_squared_to(q)
			if d2 < best_d2:
				best_d2 = d2
				best_k = k
				best_t = s
				best_q = q
		if not crossings_odd or not is_finite(best_d2):
			continue # not actually inside (false positive of the native test)

		var k0 := best_k
		var k1 := best_k + 1 if best_k + 1 < nb else 0
		var t := best_t
		var dist := sqrt(best_d2)

		# 2. Outward direction.
		var n: Vector2
		if dist > 1e-6:
			n = (best_q - p) / dist
		else:
			var tangent := pos_b[k1] - pos_b[k0]
			if tangent.length_squared() < 1e-12:
				continue # degenerate edge and no direction: leave it to later substeps
			tangent = tangent.normalized()
			n = Vector2(tangent.y, -tangent.x) * b.winding_sign

		# 3-4. Positional correction (mass-weighted, momentum-conserving).
		var wa := inv_a[i]
		var w0 := inv_b[k0]
		var w1 := inv_b[k1]
		var we := (1.0 - t) * (1.0 - t) * w0 + t * t * w1
		var w_sum := wa + we
		if w_sum <= 1e-9:
			continue
		var delta := minf(dist + clearance, cap)
		var lambda := delta / w_sum
		var move_a := n * (lambda * wa)
		var move_0 := n * (-lambda * w0 * (1.0 - t))
		var move_1 := n * (-lambda * w1 * t)
		# 5. Pure translation: pos and prev move together, so velocity is unchanged.
		pos_a[i] += move_a
		prev_a[i] += move_a
		pos_b[k0] += move_0
		prev_b[k0] += move_0
		pos_b[k1] += move_1
		prev_b[k1] += move_1

		# 6. Remove only the approaching normal component of the relative velocity.
		var v_p := pos_a[i] - prev_a[i]
		var v_e := (pos_b[k0] - prev_b[k0]) * (1.0 - t) + (pos_b[k1] - prev_b[k1]) * t
		var vrel := (v_p - v_e).dot(n)
		if vrel < 0.0:
			var dv := -vrel / w_sum
			prev_a[i] -= n * (dv * wa)
			prev_b[k0] += n * (dv * w0 * (1.0 - t))
			prev_b[k1] += n * (dv * w1 * t)

		recovered += 1
		if contacts != null:
			contacts.add(pos_a[i])
	return recovered


## Edges on each side of the triggering particle that resolve_shell_contacts() searches.
const SHELL_EDGE_WINDOW := 3


## Edge-skin contact for particles that are NOT inside another outline but sit closer
## to one of its edges than `target_factor * (ra + rb)`. Candidates come from
## solve_body_pair() (particles that were far inside the contact distance of a
## particle of the other jelly), so ordinary resting contacts (edge distance about
## 0.85 x (ra + rb)) are never scanned. Catches an edge that cuts through a corner of
## another outline while both of its end particles are outside (no particle inside,
## so recover_embedded() cannot see it). The particle is pushed away from the nearest
## edge point q along n = (p - q) / |p - q| with the same mass-weighted,
## momentum-conserving split as recover_embedded() and the same per-call cap
## (`cap_factor` particle radii), position-only like ordinary contacts.
static func resolve_shell_contacts(shell: ShellBuffer, target_factor: float, cap_factor: float) -> int:
	if target_factor <= 0.0:
		return 0
	var fixed := 0
	for e in shell.count:
		var a: SoftBody2D = shell.own[e]
		var b: SoftBody2D = shell.other[e]
		var i := shell.indices[e]
		var nb := b.particle_count
		if nb < 3 or i >= a.particle_count:
			continue
		var pos_a := a.positions # shared storage, see SoftBody2D note
		var pos_b := b.positions
		var p := pos_a[i]
		if not (is_finite(p.x) and is_finite(p.y)):
			continue
		# Exact inside test over ALL edges (cheap crossing count); inside particles
		# belong to recover_embedded().
		var odd := false
		var prev_pt := pos_b[nb - 1]
		for k in nb:
			var cur_pt := pos_b[k]
			if (cur_pt.y > p.y) != (prev_pt.y > p.y) and p.x < (prev_pt.x - cur_pt.x) * (p.y - cur_pt.y) / (prev_pt.y - cur_pt.y) + cur_pt.x:
				odd = not odd
			prev_pt = cur_pt
		if odd:
			continue
		# Nearest edge point: the candidate was triggered by particle `near` of b being
		# very close, so the nearest boundary lies within SHELL_EDGE_WINDOW edges of it.
		# (Measured in SESSION-003: scanning all edges cost about +14% on the dragging
		# workload; the window keeps the result and removes most of that.)
		var near := shell.near[e]
		var best_d2 := INF
		var best_k := 0
		var best_t := 0.0
		var best_q := p
		for off in range(-SHELL_EDGE_WINDOW, SHELL_EDGE_WINDOW):
			var k := (near + off + nb) % nb # edge k runs from b[k] to b[k+1]
			var k_next := k + 1 if k + 1 < nb else 0
			var e0 := pos_b[k]
			var edge := pos_b[k_next] - e0
			var len2 := edge.length_squared()
			var s := 0.0
			if len2 > 1e-12:
				s = clampf((p - e0).dot(edge) / len2, 0.0, 1.0)
			var q := e0 + edge * s
			var d2 := p.distance_squared_to(q)
			if d2 < best_d2:
				best_d2 = d2
				best_k = k
				best_t = s
				best_q = q
		if not is_finite(best_d2):
			continue
		var dist := sqrt(best_d2)
		var target := (a.particle_radius + b.particle_radius) * target_factor
		if dist >= target or dist < 1e-6:
			continue
		var n := (p - best_q) / dist
		var k0 := best_k
		var k1 := best_k + 1 if best_k + 1 < nb else 0
		var t := best_t
		var wa := a.inv_masses[i]
		var w0 := b.inv_masses[k0]
		var w1 := b.inv_masses[k1]
		var we := (1.0 - t) * (1.0 - t) * w0 + t * t * w1
		var w_sum := wa + we
		if w_sum <= 1e-9:
			continue
		# Gradual, like recover_embedded(): at most cap_factor particle radii per call.
		var lambda := minf(target - dist, a.particle_radius * cap_factor) / w_sum
		pos_a[i] += n * (lambda * wa)
		pos_b[k0] -= n * (lambda * w0 * (1.0 - t))
		pos_b[k1] -= n * (lambda * w1 * t)
		fixed += 1
	return fixed
