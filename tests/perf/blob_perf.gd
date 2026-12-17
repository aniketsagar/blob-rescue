extends Node
## Performance run of Blob Rescue (SESSION-029): the real scene, driven through fixed
## phases on the physics tick, so two builds can be compared. Not a pass/fail test.
##
## Run:    Godot_console.exe --path . res://tests/perf/blob_perf.tscn
## Export: tests/android/export_apk.ps1 -WorkingTree -MainScene res://tests/perf/blob_perf.tscn
##         tests/export_windows.ps1   -WorkingTree -MainScene res://tests/perf/blob_perf.tscn
## Results are printed as lines starting with "PERF" (logcat tag "godot" on Android),
## then the app quits. Times are in ms.
##
## Babies are made unkillable and the run restarts before any result, so every phase
## runs the same play. "frame" is the time between rendered frames (held up by vsync);
## "render_cpu", "render_gpu" and "tick" (the physics step) are the work inside it;
## "event" is the game code of one shot or blast (damage, rows, signal listeners).

const SCENE := preload("res://scenes/main/blob_rescue.tscn")
const WARMUP_TICKS := 180
const PHASE_TICKS := 600
## [name, ticks between events (0 = none)]
const PHASES: Array = [["idle", 0], ["shots", 60], ["single", 60], ["burst4", 60]]
const BLAST_POINTS: Array[Vector2] = [Vector2(150, 300), Vector2(330, 300), Vector2(240, 420), Vector2(240, 200)]

var game: BlobRescueGame
var _phase: int = -1
var _tick: int = 0
var _events: int = 0
var _last_usec: int = 0
var _samples := {}


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	game = SCENE.instantiate() as BlobRescueGame
	game.rng_seed = 1
	game.save_path = "user://blob_perf_save.cfg"
	add_child(game)
	game.baby_kill_distance = -1000.0
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	game.world.stepped.connect(_on_stepped)
	print("PERF device=%s os=%s gpu=%s screen=%s refresh=%.0f vsync=%d debug=%s backend=%s" % [
			OS.get_model_name(), OS.get_name(), RenderingServer.get_video_adapter_name(),
			DisplayServer.window_get_size(), DisplayServer.screen_get_refresh_rate(),
			DisplayServer.window_get_vsync_mode(), OS.is_debug_build(), game.world.backend_name()])


## World steps stop when a run ends, so the clock of the script is the physics tick.
func _physics_process(_delta: float) -> void:
	if game.outcome != BlobRescueGame.Outcome.NONE:
		game.restart()
	_tick += 1
	if _phase < 0:
		if _tick >= WARMUP_TICKS:
			_start_phase(0)
		return
	var interval: int = PHASES[_phase][1]
	if interval > 0 and _tick % interval == 1:
		var started := Time.get_ticks_usec()
		_event(PHASES[_phase][0])
		_samples["event"].append((Time.get_ticks_usec() - started) / 1000.0)
		_events += 1
	if _tick >= PHASE_TICKS:
		_report()
		if _phase + 1 < PHASES.size():
			_start_phase(_phase + 1)
		else:
			print("PERF done")
			get_tree().quit()


func _start_phase(index: int) -> void:
	_phase = index
	_tick = 0
	_events = 0
	_last_usec = 0
	_samples = {"frame": [], "event": [], "render_cpu": [], "render_gpu": [], "tick": [], "draws": []}
	game.restart()


func _event(phase: String) -> void:
	# A fresh blob every fourth event, so blasts keep hitting material.
	if _events % 4 == 0:
		game.restart()
	match phase:
		"shots":
			game.reload_left = 0.0
			game.shoot(deg_to_rad(-6.0 + 4.0 * float(_events % 4)))
		"single":
			game.explode_at(BLAST_POINTS[_events % BLAST_POINTS.size()])
		"burst4":
			for point in BLAST_POINTS:
				game.explode_at(point + Vector2(0, 8.0 * float(_events % 4)))


func _on_stepped(_dt: float) -> void:
	if _phase >= 0:
		_samples["tick"].append(game.world.last_step_usec / 1000.0)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _phase >= 0 and _last_usec > 0:
		var viewport := get_viewport().get_viewport_rid()
		_samples["frame"].append((now - _last_usec) / 1000.0)
		_samples["render_cpu"].append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
		_samples["render_gpu"].append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
		_samples["draws"].append(float(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	_last_usec = now


func _report() -> void:
	var name: String = PHASES[_phase][0]
	for key in _samples:
		var values: Array = _samples[key]
		if values.is_empty():
			continue
		values.sort()
		var sum := 0.0
		for v in values:
			sum += v
		print("PERF phase=%s metric=%s n=%d mean=%.3f p50=%.3f p95=%.3f p99=%.3f max=%.3f" % [
				name, key, values.size(), sum / values.size(), _at(values, 0.5), _at(values, 0.95), _at(values, 0.99), values[-1]])
	print("PERF phase=%s memory static_mb=%.1f video_mb=%.1f nodes=%d" % [name,
			Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])


func _at(sorted_values: Array, fraction: float) -> float:
	return sorted_values[mini(int(fraction * sorted_values.size()), sorted_values.size() - 1)]
