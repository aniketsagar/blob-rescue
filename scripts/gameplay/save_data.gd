class_name SaveData
extends RefCounted
## Minimal persistent storage for JellyPop (the project had no save system).
## A ConfigFile in user://, written only when a value improves. A missing or
## unreadable file reads as defaults; a failed write is reported, not fatal.

const DEFAULT_PATH := "user://jellypop_save.cfg"
const SECTION := "scores"

var path: String = DEFAULT_PATH
var best_score: int = 0


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path
	load_data()


func load_data() -> void:
	best_score = 0
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	var value: Variant = file.get_value(SECTION, "best_score", 0)
	if value is int or value is float:
		best_score = maxi(int(value), 0)


## Stores `score` if it beats the best. Returns true if it was a new best.
func submit_score(score: int) -> bool:
	if score <= best_score:
		return false
	best_score = score
	var file := ConfigFile.new()
	file.load(path) # keep any other values; a missing file is fine
	file.set_value(SECTION, "best_score", best_score)
	var error := file.save(path)
	if error != OK:
		push_warning("SaveData: could not write %s (error %d)" % [path, error])
	return true
