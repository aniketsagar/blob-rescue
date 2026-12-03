class_name ComboTracker
extends RefCounted
## Counts consecutive merges. A merge within `window` seconds of the previous one
## extends the combo; otherwise it starts a new combo of 1. Time is advanced by
## update(), so the tracker is deterministic under a fixed step.

signal combo_changed(combo: int)

var window: float = 2.5
## Current combo (0 = none running).
var combo: int = 0
## Highest combo reached since reset().
var best_combo: int = 0
## Seconds left before the running combo expires.
var time_left: float = 0.0


func _init(p_window: float = 2.5) -> void:
	window = p_window


func reset() -> void:
	var changed := combo != 0
	combo = 0
	best_combo = 0
	time_left = 0.0
	if changed:
		combo_changed.emit(combo)


## Records a merge and returns the combo it belongs to (1 = first merge).
func register_merge() -> int:
	combo = combo + 1 if time_left > 0.0 else 1
	time_left = window
	best_combo = maxi(best_combo, combo)
	combo_changed.emit(combo)
	return combo


func update(dt: float) -> void:
	if combo == 0:
		return
	time_left -= dt
	if time_left <= 0.0:
		time_left = 0.0
		combo = 0
		combo_changed.emit(combo)
