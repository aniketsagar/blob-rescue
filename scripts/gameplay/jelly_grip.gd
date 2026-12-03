class_name JellyGrip
extends RefCounted
## The Jelly Grip superpower's state: charge, activation, duration and drag count.
## It does not touch physics; JellyPopGame drives the world's GrabConstraint while
## is_active() is true.
##
## CHARGING --(charge reaches max)--> READY --activate()--> ACTIVE
## ACTIVE --(time runs out, or max drags used and the last one released)--> CHARGING

signal state_changed(state: int)

enum State { CHARGING, READY, ACTIVE }

var charge_max: float = 100.0
var duration: float = 8.0
var max_drags: int = 3

var state: State = State.CHARGING
var charge: float = 0.0
var time_left: float = 0.0
var drags_used: int = 0
## True while a drag is in progress (counted when it starts).
var dragging: bool = false


func configure(config: JellyPopConfig) -> void:
	charge_max = config.grip_charge_max
	duration = config.grip_duration
	max_drags = config.grip_max_drags


func reset() -> void:
	charge = 0.0
	time_left = 0.0
	drags_used = 0
	dragging = false
	_set_state(State.CHARGING)


func is_ready() -> bool:
	return state == State.READY


func is_active() -> bool:
	return state == State.ACTIVE


## Charge as a fraction of the maximum; while active, the time left as a fraction.
func meter() -> float:
	if state == State.ACTIVE:
		return clampf(time_left / maxf(duration, 0.001), 0.0, 1.0)
	return clampf(charge / maxf(charge_max, 0.001), 0.0, 1.0)


func drags_left() -> int:
	return maxi(max_drags - drags_used, 0)


## Adds charge (ignored while active, so the next charge starts from zero).
func add_charge(amount: float) -> void:
	if state == State.ACTIVE or amount <= 0.0:
		return
	charge = minf(charge + amount, charge_max)
	if charge >= charge_max and state == State.CHARGING:
		_set_state(State.READY)


func activate() -> bool:
	if state != State.READY:
		return false
	charge = 0.0
	time_left = duration
	drags_used = 0
	dragging = false
	_set_state(State.ACTIVE)
	return true


## True if a new drag may start now; counts it.
func begin_drag() -> bool:
	if state != State.ACTIVE or dragging or drags_used >= max_drags:
		return false
	drags_used += 1
	dragging = true
	return true


## Ends the current drag. Ends the ability when it was the last allowed drag.
func end_drag() -> void:
	if not dragging:
		return
	dragging = false
	if state == State.ACTIVE and drags_used >= max_drags:
		_finish()


## Ends an active Jelly Grip at once (game over). Charge already gained is kept.
func cancel() -> void:
	if state == State.ACTIVE:
		_finish()


func update(dt: float) -> void:
	if state != State.ACTIVE:
		return
	time_left -= dt
	if time_left <= 0.0:
		_finish()


func _finish() -> void:
	time_left = 0.0
	dragging = false
	_set_state(State.CHARGING)
	if charge >= charge_max:
		_set_state(State.READY)


func _set_state(value: State) -> void:
	if value != state:
		state = value
		state_changed.emit(state)
