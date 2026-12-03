class_name JellyTiers
extends RefCounted
## The single definition of JellyPop's jelly tiers. Everything tier-specific (look,
## size, physics material, score) lives here; gameplay code only asks for a tier
## index (0 = smallest).
##
## Two jellies of tier t merge into one of tier t + 1. Two jellies of the top tier
## pop: both disappear for a bonus (JellyPopConfig.top_tier_pop_score).
##
## Physics notes. The particle count is chosen per size so that the particle radius
## (radius * PI / (count + PI), see SoftBody2D.build) stays between about 5 and 9 px:
## the integrator clamps every particle to one particle radius per substep, so the
## smallest tier's particle radius limits the fastest launch (about 1,190 px/s at
## 4 substeps and 60 Hz for tier 0). Mass grows with size so big jellies push small
## ones around and follow the Jelly Grip pointer more loosely.


class Tier:
	var index: int
	var name: String
	var color: Color
	## Outer radius in pixels (collision edge).
	var radius: float
	var particle_count: int
	var mass: float
	## Shape-matching firmness (SoftBodyParams.stiffness).
	var stiffness: float
	## Score for creating this tier by a merge (before the combo multiplier).
	var score: int
	## Eye size as a fraction of the radius (JellyRenderer.eye_size).
	var eye_size: float
	## Shared physics material of every jelly of this tier.
	var params: SoftBodyParams

	func _init(p_index: int, p_name: String, p_color: Color, p_radius: float, p_count: int,
			p_mass: float, p_stiffness: float, p_score: int, p_eye: float) -> void:
		index = p_index
		name = p_name
		color = p_color
		radius = p_radius
		particle_count = p_count
		mass = p_mass
		stiffness = p_stiffness
		score = p_score
		eye_size = p_eye
		params = SoftBodyParams.new()
		params.radius = radius
		params.particle_count = particle_count
		params.mass = mass
		params.stiffness = stiffness


static var _tiers: Array[Tier] = []


static func _table() -> Array[Tier]:
	if _tiers.is_empty():
		#                 index  name         colour             radius count mass stiff score eye
		_tiers.append(Tier.new(0, "Berry",     Color("ff5fa2"), 24.0, 12, 0.6, 0.020, 2, 0.13))
		_tiers.append(Tier.new(1, "Tangerine", Color("ff8a4c"), 30.0, 14, 0.8, 0.018, 6, 0.125))
		_tiers.append(Tier.new(2, "Lemon",     Color("ffd23d"), 37.0, 16, 1.0, 0.016, 12, 0.12))
		_tiers.append(Tier.new(3, "Lime",      Color("7cf07a"), 45.0, 18, 1.4, 0.015, 20, 0.11))
		_tiers.append(Tier.new(4, "Sky",       Color("4fd1ff"), 54.0, 20, 1.9, 0.015, 32, 0.10))
		_tiers.append(Tier.new(5, "Grape",     Color("b07cff"), 64.0, 22, 2.6, 0.016, 50, 0.09))
		_tiers.append(Tier.new(6, "Royal",     Color("ece6ff"), 76.0, 24, 3.5, 0.018, 80, 0.085))
	return _tiers


static func count() -> int:
	return _table().size()


static func top() -> int:
	return count() - 1


static func is_valid(index: int) -> bool:
	return index >= 0 and index < count()


static func get_tier(index: int) -> Tier:
	return _table()[clampi(index, 0, top())]


## The tier two jellies of `index` merge into, or -1 for the top tier (they pop).
static func next_tier(index: int) -> int:
	return index + 1 if index < top() else -1
