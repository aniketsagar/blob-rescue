class_name WallAdhesion
extends RefCounted
## JellyPop experiment (SESSION-019): jellies stick to the left and right container
## walls. Gameplay only; no solver code is involved.
##
## How: after each physics step, every particle of a tracked jelly whose collision
## circle touches a side wall (centre within `tolerance` of bounds.position.x + r or
## bounds.end.x - r, r = the body's particle radius) is pinned: its inverse mass is
## set to 0 and its centre is placed exactly at the wall-contact x (a move of at most
## `tolerance`). Its previous position is set to the same point, so it carries no
## velocity. Every solver path, in GDScript and in Rust, already treats a particle
## with inverse mass 0 as immovable (integration, edges, bending, area, shape
## matching, particle contacts, edge-skin, recovery); the Rust backend uploads
## inv_masses every tick. The rest of the ring stays free, so the jelly hangs from its
## pinned particles and still deforms, and other jellies collide with it normally
## (they yield fully at pinned particles, as at a static body).
##
## Pins are permanent while the jelly lives, with one exception: suspend() (used
## while Jelly Grip holds the jelly, because the grab constraint moves particles
## regardless of inverse mass) restores every pinned particle's original inverse mass
## and forgets the pins; resume() lets the next apply() pin it again wherever it then
## touches a wall.
##
## Original inverse masses are copied once, before the first pin of a body, and
## restored from that copy, never recomputed, so nothing accumulates. A body rebuilt
## by build() (new build_revision: fresh masses) loses its record. Bodies that are
## no longer in the world are dropped by apply(); the game also calls forget() on
## despawn and clear() on restart.
##
## Only the container walls count: static bodies (the launcher base) are not bounds
## and are never examined. The floor is not sticky.

## Per-body record, created at the first pin.
class Attachment:
	var revision: int = 0
	## Inverse masses of every particle before any pin (restored by suspend()).
	var original := PackedFloat32Array()
	## 1 for pinned particles.
	var pinned := PackedByteArray()
	var pinned_count: int = 0

	func _init(body: SoftBody2D) -> void:
		revision = body.build_revision
		original = body.inv_masses.duplicate()
		pinned.resize(body.particle_count)
		pinned.fill(0)


var enabled: bool = true
## Distance (px) between a particle's centre and the wall-contact position below
## which it counts as touching the wall.
var tolerance: float = 0.5

## SoftBody2D -> Attachment
var _attachments := {}
## SoftBody2D -> true, bodies whose adhesion is suspended (held by Jelly Grip).
var _suspended := {}


## Pins wall-touching particles of `bodies` (non-static, in `world`). Call between
## physics steps only. Returns the number of particles newly pinned.
func apply(world: SoftBodyWorld, bodies: Array[SoftBody2D]) -> int:
	_drop_missing(world)
	if not enabled:
		return 0
	var bounds := world.bounds
	var added := 0
	for body in bodies:
		if body == null or body.is_static or _suspended.has(body):
			continue
		var att: Attachment = _attachments.get(body)
		if att != null and att.revision != body.build_revision:
			_attachments.erase(body) # rebuilt: fresh masses, old pins are gone
			att = null
		var r := body.particle_radius
		var left_x := bounds.position.x + r
		var right_x := bounds.end.x - r
		var pos := body.positions # shared storage, see SoftBody2D note
		var prev := body.prev_positions
		var inv := body.inv_masses
		for i in body.particle_count:
			var p := pos[i]
			var anchor_x: float
			if p.x <= left_x + tolerance:
				anchor_x = left_x
			elif p.x >= right_x - tolerance:
				anchor_x = right_x
			else:
				continue
			if att != null and att.pinned[i] != 0:
				continue
			if inv[i] <= 0.0:
				continue # already immovable for another reason; nothing to pin or restore
			if att == null:
				att = Attachment.new(body)
				_attachments[body] = att
			att.pinned[i] = 1
			att.pinned_count += 1
			inv[i] = 0.0
			p.x = anchor_x
			pos[i] = p
			prev[i] = p
			added += 1
	return added


## Restores the original inverse mass of every pinned particle of `body`, forgets
## its pins and stops pinning it until resume().
func suspend(body: SoftBody2D) -> void:
	if body == null:
		return
	_suspended[body] = true
	_restore(body)


## Lets apply() pin `body` again (from the next call, where it touches a wall).
func resume(body: SoftBody2D) -> void:
	_suspended.erase(body)


## Drops everything known about `body` without touching it (it is being removed).
func forget(body: SoftBody2D) -> void:
	_attachments.erase(body)
	_suspended.erase(body)


## Drops all records (restart; the bodies are gone).
func clear() -> void:
	_attachments.clear()
	_suspended.clear()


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


## The inverse mass `body`'s particle had before it was pinned (its current one if
## it is not pinned).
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
		return # rebuilt since: its masses are already fresh
	var inv := body.inv_masses
	for i in body.particle_count:
		if att.pinned[i] != 0:
			inv[i] = att.original[i]


func _drop_missing(world: SoftBodyWorld) -> void:
	if _attachments.is_empty() and _suspended.is_empty():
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
