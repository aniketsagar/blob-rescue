class_name SaveData
extends RefCounted
## Minimal persistent storage for JellyPop (the project had no save system).
## A ConfigFile in user://: the best score (written only when it improves) and the
## sound preference (written only when it changes). A missing or
## unreadable file reads as defaults; a failed write is reported, not fatal.

const DEFAULT_PATH := "user://jellypop_save.cfg"
const SECTION := "scores"
const SETTINGS := "settings"

var path: String = DEFAULT_PATH
var best_score: int = 0
## Player preference: sound effects and music on or off.
var sound_enabled: bool = true


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path
	load_data()


func load_data() -> void:
	best_score = 0
	sound_enabled = true
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	var value: Variant = file.get_value(SECTION, "best_score", 0)
	if value is int or value is float:
		best_score = maxi(int(value), 0)
	var sound: Variant = file.get_value(SETTINGS, "sound_enabled", true)
	if sound is bool:
		sound_enabled = sound


## Stores `score` if it beats the best. Returns true if it was a new best.
func submit_score(score: int) -> bool:
	if score <= best_score:
		return false
	best_score = score
	_write(SECTION, "best_score", best_score)
	return true


## Stores the sound preference (written only when it changes).
func set_sound_enabled(enabled: bool) -> void:
	if enabled == sound_enabled:
		return
	sound_enabled = enabled
	_write(SETTINGS, "sound_enabled", sound_enabled)


func _write(section: String, key: String, value: Variant) -> void:
	var file := ConfigFile.new()
	file.load(path) # keep any other values; a missing file is fine
	file.set_value(section, key, value)
	var error := file.save(path)
	if error != OK:
		push_warning("SaveData: could not write %s (error %d)" % [path, error])
