extends RefCounted
## Geometric measurements of jelly-vs-jelly interpenetration, used by
## tests/run_collision_tests.gd. Pure functions over SoftBody2D state; they never
## write physics state and are deliberately independent of the solver code under
## test (they use Godot's native Geometry2D and an exhaustive all-edges search).
##
## A jelly's "outline" is the polygon through its particle centres. Two jellies
## resting against each other leave a gap of about one particle diameter between
## their outlines, so any overlap of the polygons means a particle has crossed
## into the other body.


## Number of times Godot's Geometry2D.is_point_in_polygon disagreed with the exact
## even-odd test below, since the last reset (false positives: native says inside,
## false negatives: native says outside). Diagnostic only.
static var native_false_positives := 0
static var native_false_negatives := 0


## Exact even-odd (ray crossing) point-in-polygon test. Geometry2D.is_point_in_polygon
## triangulates the polygon and can misreport for non-simple outlines (SESSION-003),
## so the metrics do not rely on it.
static func point_in_polygon(p: Vector2, poly: PackedVector2Array) -> bool:
	var inside := false
	var n := poly.size()
	var j := n - 1
	for i in n:
		var a := poly[i]
		var b := poly[j]
		if (a.y > p.y) != (b.y > p.y) and p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x:
			inside = not inside
		j = i
	return inside


## Exact test, recording any disagreement with the native one.
static func is_inside(p: Vector2, poly: PackedVector2Array) -> bool:
	var exact := point_in_polygon(p, poly)
	var native := Geometry2D.is_point_in_polygon(p, poly)
	if native and not exact:
		native_false_positives += 1
	elif exact and not native:
		native_false_negatives += 1
	return exact


## Particles of `a` that lie inside the outline of `b`.
## Returns {"count": int, "max_depth": float}. Depth is the distance from the
## particle centre to the nearest point of b's outline, found by testing EVERY edge.
static func inside_stats_pair(a: SoftBody2D, b: SoftBody2D) -> Dictionary:
	var count := 0
	var max_depth := 0.0
	if not a.aabb.intersects(b.aabb):
		return {"count": 0, "max_depth": 0.0}
	var poly := b.positions
	var n := b.particle_count
	for i in a.particle_count:
		var p := a.positions[i]
		if not is_inside(p, poly):
			continue
		count += 1
		var best := INF
		for j in n:
			var q := Geometry2D.get_closest_point_to_segment(p, poly[j], poly[(j + 1) % n])
			best = minf(best, p.distance_to(q))
		max_depth = maxf(max_depth, best)
	return {"count": count, "max_depth": max_depth}


## Sum over all ordered pairs. Returns {"count", "max_depth"}.
static func inside_stats(bodies: Array) -> Dictionary:
	var count := 0
	var max_depth := 0.0
	for a in bodies:
		for b in bodies:
			if a == b:
				continue
			var s := inside_stats_pair(a, b)
			count += int(s["count"])
			max_depth = maxf(max_depth, float(s["max_depth"]))
	return {"count": count, "max_depth": max_depth}


## Set of (particle, other body) pairs currently inside, as {key: true}. Used to count
## how often particles FIRST enter another jelly (outside -> inside transitions).
static func inside_keys(bodies: Array) -> Dictionary:
	var keys := {}
	for a in bodies:
		for b in bodies:
			if a == b or not (a as SoftBody2D).aabb.intersects((b as SoftBody2D).aabb):
				continue
			for i in (a as SoftBody2D).particle_count:
				if is_inside((a as SoftBody2D).positions[i], (b as SoftBody2D).positions):
					keys["%d_%d_%d" % [a.get_instance_id(), i, b.get_instance_id()]] = true
	return keys


## Number of outline edge pairs (one edge from each of two different bodies)
## that cross. Zero for clean contact; a tangle produces crossings.
static func crossings(bodies: Array) -> int:
	var total := 0
	for x in bodies.size():
		for y in range(x + 1, bodies.size()):
			var a: SoftBody2D = bodies[x]
			var b: SoftBody2D = bodies[y]
			if not a.aabb.intersects(b.aabb):
				continue
			var na := a.particle_count
			var nb := b.particle_count
			for i in na:
				var a0 := a.positions[i]
				var a1 := a.positions[(i + 1) % na]
				for j in nb:
					if Geometry2D.segment_intersects_segment(a0, a1, b.positions[j], b.positions[(j + 1) % nb]) != null:
						total += 1
	return total


## Total area of pairwise outline intersections divided by the mean rest area of
## the bodies (so 0.01 means "overlap equals 1% of one jelly").
## Intersection pieces are summed by absolute shoelace area; a hole piece would
## be over-counted, which only makes the metric more conservative.
static func overlap_area_ratio(bodies: Array) -> float:
	var area := 0.0
	var rest := 0.0
	for b in bodies:
		rest += absf((b as SoftBody2D).rest_area)
	rest /= maxf(float(bodies.size()), 1.0)
	for x in bodies.size():
		for y in range(x + 1, bodies.size()):
			var a: SoftBody2D = bodies[x]
			var b: SoftBody2D = bodies[y]
			if not a.aabb.intersects(b.aabb):
				continue
			for piece in Geometry2D.intersect_polygons(a.positions, b.positions):
				area += absf(_shoelace(piece))
	return area / maxf(rest, 1.0)


static func _shoelace(poly: PackedVector2Array) -> float:
	var n := poly.size()
	var twice := 0.0
	for i in n:
		var p := poly[i]
		var q := poly[(i + 1) % n]
		twice += p.x * q.y - q.x * p.y
	return twice * 0.5


## Largest per-particle displacement over the last substep (|pos - prev|), in px.
static func max_particle_speed(bodies: Array) -> float:
	var m := 0.0
	for b in bodies:
		var body: SoftBody2D = b
		for i in body.particle_count:
			m = maxf(m, body.positions[i].distance_to(body.prev_positions[i]))
	return m


## Largest body-average particle speed (px per substep), a "is it at rest" metric.
static func max_mean_speed(bodies: Array) -> float:
	var m := 0.0
	for b in bodies:
		m = maxf(m, (b as SoftBody2D).mean_step_speed())
	return m


static func all_finite(bodies: Array) -> bool:
	for b in bodies:
		if not (b as SoftBody2D).is_state_finite():
			return false
	return true
