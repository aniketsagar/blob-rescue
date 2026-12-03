class_name MergeRules
extends RefCounted
## Decides which jellies merge after a physics step. Pure gameplay logic: it reads
## body state and never writes it; JellyPopGame applies the result between steps.
##
## Rules:
##   - Only two jellies of the same tier merge.
##   - Both must be at least `cooldown` seconds old (a fresh merge result cannot
##     merge again in the step that created it) and not already merging.
##   - They must touch: some particle of one is within
##     contact_factor * (ra + rb) of a particle of the other (ra, rb = particle radii;
##     the solver keeps touching particles at exactly ra + rb).
##   - Each jelly joins at most one merge per step. Candidates are visited in the
##     given order (spawn order), so the result is deterministic.


## Returns the merging pairs as [a, b, a, b, ...] (JellyController), in order.
static func find_pairs(jellies: Array[JellyController], contact_factor: float, cooldown: float) -> Array[JellyController]:
	var result: Array[JellyController] = []
	var taken := {}
	var n := jellies.size()
	for i in n:
		var a := jellies[i]
		if not _eligible(a, cooldown) or taken.has(a):
			continue
		for j in range(i + 1, n):
			var b := jellies[j]
			if b.tier != a.tier or not _eligible(b, cooldown) or taken.has(b):
				continue
			if touching(a.body, b.body, contact_factor):
				taken[a] = true
				taken[b] = true
				result.append(a)
				result.append(b)
				break
	return result


static func _eligible(jelly: JellyController, cooldown: float) -> bool:
	return jelly.body != null and not jelly.merging and jelly.tier >= 0 and jelly.age >= cooldown


## True if any particle of `a` is within contact_factor * (ra + rb) of one of `b`.
static func touching(a: SoftBody2D, b: SoftBody2D, contact_factor: float) -> bool:
	var reach := (a.particle_radius + b.particle_radius) * contact_factor
	if not a.aabb.grow(reach).intersects(b.aabb):
		return false
	var reach_sq := reach * reach
	var zone := b.aabb.grow(reach)
	var pa := a.positions
	var pb := b.positions
	for i in a.particle_count:
		var p := pa[i]
		if not zone.has_point(p):
			continue
		for j in b.particle_count:
			if p.distance_squared_to(pb[j]) < reach_sq:
				return true
	return false
