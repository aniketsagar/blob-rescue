class_name CeilingAdhesion
extends RefCounted
## JellyPop puzzle mode (Construction Puzzle Phase 1, SESSION-022): jellies stick to
## the underside of the ceiling. Gameplay only; no solver code is involved.
##
## How: after each physics step, every particle of a tracked jelly whose collision
## circle reaches the ceiling (p.y - r <= ceiling_y + tolerance, r = the body's
## particle radius) is pinned: its inverse mass is set to 0 and its previous position
## to its position, so it carries no velocity. Unlike WallAdhesion it is pinned **in
## place, without a snap**: the solver has already resolved its contact with the
## static ceiling body, and moving it could push it into that body. Every solver path
## treats inverse mass 0 as immovable (see WallAdhesion for the list).
##
## Two rules, chosen by `pin_cap` and `window_ticks`:
##
## - **Unlimited** (both 0, the default): the same rule as the walls. Pins accumulate
##   on every tick of contact, with no cap and no time window. This is the Phase 1
##   measurement baseline (CONSTRUCTION-PUZZLE-PLAN.md section 2.3).
## - **Attachment lifecycle** (experimental, SESSION-022; either value > 0). Per jelly:
##   - *None -> Open:* on the first apply() in which an unpinned, movable particle
##     touches the ceiling. The contact point is the mean position of those touching
##     particles on that tick; it is never moved afterwards.
##   - *Open:* on each apply(), touching particles are pinned in order of distance to
##     the contact point (nearest first; ties by particle index) until the jelly has
##     `pin_cap` ceiling pins (0 = no cap). The window counts apply() calls from the
##     opening one, inclusive, whether or not the jelly still touches: with
##     window_ticks = 3, pins can be added on the contact tick and the 2 ticks after
##     it (0 = no time limit).
##   - *Closed:* when the window has run out or the cap is reached. No new ceiling
##     pins are added; existing pins stay permanent. Nothing is ever unpinned except
##     by suspend().
##   A per-body cap (set_body_pin_cap(), used for tier-dependent caps) replaces
##   `pin_cap` for that body and switches the lifecycle on for it.
## - **Balanced anchors** (experimental, SESSION-022 §6.5; `balanced` = true): the same
##   window, but instead of nearest-first up to a cap, every window tick picks the
##   anchor set as a run of ring-adjacent candidate particles (touching the ceiling,
##   movable or already ceiling-pinned) that contains every existing ceiling pin, has
##   anchor_min..anchor_max members, and whose mean x is closest to x_ref = the body's
##   centroid x on the opening tick (the ceiling point directly above its centre; at
##   rest a hanging jelly's centroid sits under the centre of its anchors). Ties: the
##   smaller run, then the lower start index. With fewer than anchor_min candidates,
##   the largest valid run is taken (then the smallest imbalance). New members are
##   pinned in place; the window closes at anchor_max pins or when it runs out. For an
##   undeformed ring whose nearest particle is |d| from the top (|d| <= spacing / 2) this
##   picks 3 anchors when |d| <= spacing / 4 and 4 otherwise, so the anchors are off
##   centre by at most spacing / 4 at any rotation (a fixed cap: spacing / 2). Overrides
##   `pin_cap` and per-body caps.
##   The idea: the first contact comes before most of the impact squash builds up, and
##   only a few central particles hold the jelly, so the rest of the ring can round out
##   again; a closed window stops later pressure (another jelly pushing from below)
##   from adding pins.
##
## Coexistence with WallAdhesion: a particle has one inverse mass, so it holds at most
## one pin. The game applies the walls first, then the ceiling; each skips particles
## whose inverse mass is already 0, so a particle pinned by one is never recorded by
## the other, and each restores only its own pins. Original inverse masses are copied
## once, before the first ceiling pin of a body, and restored from that copy.
##
## suspend() (Jelly Grip holds the jelly) restores the original masses and forgets
## the pins; resume() lets apply() pin it again. A body rebuilt by build() (new
## build_revision) loses its record; bodies no longer in the world are dropped by
## apply(). Static bodies are never examined.

## Per-body record, created at the first pin.
class Attachment:
	var revision: int = 0
	## Inverse masses of every particle before any ceiling pin.
	var original := PackedFloat32Array()
	## 1 for particles pinned to the ceiling.
	var pinned := PackedByteArray()
	var pinned_count: int = 0
	## Lifecycle state (unused by the unlimited rule).
	var state: int = 0
	## apply() calls left in the open window (when window_ticks > 0).
	var window_left: int = 0
	## Mean position of the touching particles on the opening tick.
	var contact := Vector2.ZERO
	## Balanced anchors: the body's centroid x on the opening tick.
	var reference_x: float = 0.0

	func _init(body: SoftBody2D) -> void:
		revision = body.build_revision
		original = body.inv_masses.duplicate()
		pinned.resize(body.particle_count)
		pinned.fill(0)


var enabled: bool = true
## World y of the ceiling's underside (collision edge).
var ceiling_y: float = 100.0
## A particle touches the ceiling when the top of its collision circle is within this
## many px below ceiling_y.
var tolerance: float = 1.5
## Attachment lifecycle: most ceiling pins per jelly (0 = no cap) and the length of
## the pinning window in apply() calls from first contact (0 = no time limit). Both 0
## = the unlimited rule.
var pin_cap: int = 0
var window_ticks: int = 0
## Balanced anchors (see the class comment): on/off and the anchor count range.
var balanced: bool = false
var anchor_min: int = 3
var anchor_max: int = 4

## SoftBody2D -> int, per-body pin caps (set_body_pin_cap()); empty by default.
var _body_caps := {}

enum { STATE_OPEN = 1, STATE_CLOSED = 2 }

## SoftBody2D -> Attachment
var _attachments := {}
## SoftBody2D -> true, bodies whose adhesion is suspended (held by Jelly Grip).
var _suspended := {}


## Pins ceiling-touching particles of `bodies` (non-static, in `world`). Call between
## physics steps only, after WallAdhesion.apply(). Returns the number of particles
## newly pinned.
func apply(world: SoftBodyWorld, bodies: Array[SoftBody2D]) -> int:
	_drop_missing(world)
	if not enabled:
		return 0
	var added := 0
	for body in bodies:
		if body == null or body.is_static or _suspended.has(body):
			continue
		var att: Attachment = _attachments.get(body)
		if att != null and att.revision != body.build_revision:
			_attachments.erase(body)
			att = null
		var limit_y := ceiling_y + tolerance + body.particle_radius
		var lifecycle := balanced or pin_cap > 0 or window_ticks > 0 or _body_caps.has(body)
		if body.aabb.position.y > ceiling_y + tolerance:
			if lifecycle and att != null and att.state == STATE_OPEN:
				_advance_window(att)
			continue # no particle can reach the ceiling
		if lifecycle:
			added += _apply_lifecycle(body, att, limit_y)
			continue
		var pos := body.positions # shared storage, see SoftBody2D note
		var prev := body.prev_positions
		var inv := body.inv_masses
		for i in body.particle_count:
			if pos[i].y > limit_y:
				continue
			if att != null and att.pinned[i] != 0:
				continue
			if inv[i] <= 0.0:
				continue # pinned by the walls, or immovable for another reason
			if att == null:
				att = Attachment.new(body)
				_attachments[body] = att
			att.pinned[i] = 1
			att.pinned_count += 1
			inv[i] = 0.0
			prev[i] = pos[i]
			added += 1
	return added


## The attachment lifecycle for one body that may touch the ceiling (see the class
## comment). Allocation-free apart from the record created on the opening tick.
func _apply_lifecycle(body: SoftBody2D, att: Attachment, limit_y: float) -> int:
	if att != null and att.state == STATE_CLOSED:
		return 0
	var pos := body.positions # shared storage, see SoftBody2D note
	var prev := body.prev_positions
	var inv := body.inv_masses
	var n := body.particle_count
	if att == null:
		var sum := Vector2.ZERO
		var touching := 0
		for i in n:
			if pos[i].y <= limit_y and inv[i] > 0.0:
				sum += pos[i]
				touching += 1
		if touching == 0:
			return 0
		att = Attachment.new(body)
		att.state = STATE_OPEN
		att.window_left = window_ticks
		att.contact = sum / float(touching)
		att.reference_x = body.centroid.x
		_attachments[body] = att
	if balanced:
		return _apply_balanced(body, att, limit_y)
	var added := 0
	var cap := pin_cap_for(body)
	while cap <= 0 or att.pinned_count < cap:
		var best := -1
		var best_d := INF
		for i in n:
			if pos[i].y > limit_y or att.pinned[i] != 0 or inv[i] <= 0.0:
				continue
			var d := pos[i].distance_squared_to(att.contact)
			if d < best_d:
				best_d = d
				best = i
		if best < 0:
			break
		att.pinned[best] = 1
		att.pinned_count += 1
		inv[best] = 0.0
		prev[best] = pos[best]
		added += 1
	if cap > 0 and att.pinned_count >= cap:
		att.state = STATE_CLOSED
	else:
		_advance_window(att)
	return added


## Balanced anchors for one body with an open window (see the class comment).
## Allocation-free: runs are scanned in place.
func _apply_balanced(body: SoftBody2D, att: Attachment, limit_y: float) -> int:
	var pos := body.positions # shared storage, see SoftBody2D note
	var prev := body.prev_positions
	var inv := body.inv_masses
	var n := body.particle_count
	var k_max := mini(anchor_max, n)
	var best_start := -1
	var best_k := 0
	var best_imbalance := INF
	var best_reaches := false
	for start in n:
		var sum_x := 0.0
		var pinned_in_run := 0
		for k in range(1, k_max + 1):
			var i := (start + k - 1) % n
			var pinned := att.pinned[i] != 0
			if pos[i].y > limit_y or (not pinned and inv[i] <= 0.0):
				break # not a candidate: the run ends here
			sum_x += pos[i].x
			if pinned:
				pinned_in_run += 1
			if pinned_in_run < att.pinned_count:
				continue # must contain every existing pin
			var imbalance := absf(sum_x / float(k) - att.reference_x)
			var reaches := k >= anchor_min
			var better := false
			if best_start < 0:
				better = true
			elif reaches != best_reaches:
				better = reaches
			elif not reaches and k != best_k:
				better = k > best_k # too few candidates yet: the largest run first
			elif imbalance != best_imbalance:
				better = imbalance < best_imbalance
			elif k != best_k:
				better = k < best_k
			# equal on every key: keep the lower start index (found first)
			if better:
				best_start = start
				best_k = k
				best_imbalance = imbalance
				best_reaches = reaches
	var added := 0
	if best_start >= 0:
		for k in best_k:
			var i := (best_start + k) % n
			if att.pinned[i] == 0:
				att.pinned[i] = 1
				att.pinned_count += 1
				inv[i] = 0.0
				prev[i] = pos[i]
				added += 1
	if att.pinned_count >= k_max:
		att.state = STATE_CLOSED
	else:
		_advance_window(att)
	return added


## Balanced anchors: |mean x of the ceiling pins - reference x| of `body` (px), or -1
## without a record or pins; for tests and probes.
func anchor_imbalance(body: SoftBody2D) -> float:
	var att: Attachment = _attachments.get(body)
	if att == null or att.revision != body.build_revision or att.pinned_count == 0:
		return -1.0
	var sum_x := 0.0
	for i in body.particle_count:
		if att.pinned[i] != 0:
			sum_x += body.positions[i].x
	return absf(sum_x / float(att.pinned_count) - att.reference_x)


## The centroid x recorded on `body`'s opening tick (balanced anchors reference).
func reference_x(body: SoftBody2D) -> float:
	var att: Attachment = _attachments.get(body)
	if att == null or att.revision != body.build_revision:
		return 0.0
	return att.reference_x


func _advance_window(att: Attachment) -> void:
	if window_ticks <= 0:
		return
	att.window_left -= 1
	if att.window_left <= 0:
		att.state = STATE_CLOSED


## Gives `body` its own pin cap (e.g. by tier), replacing `pin_cap` for it; takes
## effect from its next opening window. The record lives until forget(), clear() or
## the body leaves the world.
func set_body_pin_cap(body: SoftBody2D, cap: int) -> void:
	_body_caps[body] = cap


## The pin cap that applies to `body` (0 = no cap).
func pin_cap_for(body: SoftBody2D) -> int:
	return _body_caps.get(body, pin_cap)


## Lifecycle state of `body`: 0 none, STATE_OPEN or STATE_CLOSED; for tests and probes.
func attachment_state(body: SoftBody2D) -> int:
	var att: Attachment = _attachments.get(body)
	if att == null or att.revision != body.build_revision:
		return 0
	return att.state


## The first-contact point of `body` (lifecycle only; Vector2.ZERO without a record).
func contact_point(body: SoftBody2D) -> Vector2:
	var att: Attachment = _attachments.get(body)
	if att == null or att.revision != body.build_revision:
		return Vector2.ZERO
	return att.contact


## Restores the original inverse mass of every ceiling-pinned particle of `body`,
## forgets its pins and stops pinning it until resume().
func suspend(body: SoftBody2D) -> void:
	if body == null:
		return
	_suspended[body] = true
	_restore(body)


## Lets apply() pin `body` again (from the next call, where it touches the ceiling).
func resume(body: SoftBody2D) -> void:
	_suspended.erase(body)


## Drops everything known about `body` without touching it (it is being removed).
func forget(body: SoftBody2D) -> void:
	_attachments.erase(body)
	_suspended.erase(body)
	_body_caps.erase(body)


## Drops all records (restart; the bodies are gone).
func clear() -> void:
	_attachments.clear()
	_suspended.clear()
	_body_caps.clear()


func pinned_count(body: SoftBody2D) -> int:
	var att: Attachment = _attachments.get(body)
	if att == null or att.revision != body.build_revision:
		return 0
	return att.pinned_count


func is_pinned(body: SoftBody2D, index: int) -> bool:
	var att: Attachment = _attachments.get(body)
	return att != null and att.revision == body.build_revision and att.pinned[index] != 0


func is_suspended(body: SoftBody2D) -> bool:
	return _suspended.has(body)


## Number of bodies with a record (pinned or suspended); for tests.
func tracked_count() -> int:
	var bodies := {}
	for body in _attachments:
		bodies[body] = true
	for body in _suspended:
		bodies[body] = true
	return bodies.size()


## The inverse mass `body`'s particle had before it was pinned to the ceiling (its
## current one if it is not).
func original_inv_mass(body: SoftBody2D, index: int) -> float:
	var att: Attachment = _attachments.get(body)
	if att != null and att.revision == body.build_revision:
		return att.original[index]
	return body.inv_masses[index]


func _restore(body: SoftBody2D) -> void:
	var att: Attachment = _attachments.get(body)
	if att == null:
		return
	_attachments.erase(body)
	if att.revision != body.build_revision:
		return
	var inv := body.inv_masses
	for i in body.particle_count:
		if att.pinned[i] != 0:
			inv[i] = att.original[i]


func _drop_missing(world: SoftBodyWorld) -> void:
	if _attachments.is_empty() and _suspended.is_empty() and _body_caps.is_empty():
		return
	var present := {}
	for body in world.bodies:
		present[body] = true
	for body in _attachments.keys():
		if not present.has(body):
			_attachments.erase(body)
	for body in _suspended.keys():
		if not present.has(body):
			_suspended.erase(body)
	for body in _body_caps.keys():
		if not present.has(body):
			_body_caps.erase(body)
