class_name GameHud
extends Control
## JellyPop's interface: score, best, combo, next jelly, Jelly Grip meter and button,
## pause button, and the pause and game-over screens. Built in code and anchored to
## the screen edges so it fits any portrait screen. Buttons and bars stop the mouse,
## so tapping them never aims or shoots (gameplay reads only unhandled input).
##
## Reads game state every frame and calls game methods; holds no game state itself.

const BAR_COLOR := Color(0.05, 0.05, 0.08, 0.82)
const TEXT_COLOR := Color(0.92, 0.94, 1.0)
const DIM_TEXT := Color(0.65, 0.68, 0.8)
const GRIP_COLOR := Color(1.0, 0.85, 0.3)
const TOP_HEIGHT := 72.0
const BOTTOM_HEIGHT := 84.0

var game: JellyPopGame

var score_label: Label
var best_label: Label
var combo_label: Label
var hint_label: Label
var warning_label: Label
var grip_button: Button
var grip_bar: ProgressBar
var pause_button: Button
var sound_button: Button
var next_preview: Control
var pause_screen: Control
var over_screen: Control
var over_score: Label
var over_best: Label

var _time: float = 0.0
var _new_best: bool = false


func _ready() -> void:
	if game == null:
		game = owner as JellyPopGame
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_top_bar()
	_build_bottom_bar()
	_build_center_labels()
	pause_screen = _build_overlay("Paused", [["Resume", _on_resume], ["Sound", _on_sound], ["Restart", _on_restart]])
	sound_button = pause_screen.get_node("Panel/Box").get_child(2) as Button
	over_screen = _build_overlay("Game Over", [["Play again", _on_restart]])
	var info := over_screen.get_node("Panel/Box") as VBoxContainer
	over_score = _label("", 26, TEXT_COLOR)
	over_best = _label("", 18, DIM_TEXT)
	info.add_child(over_score)
	info.move_child(over_score, 1)
	info.add_child(over_best)
	info.move_child(over_best, 2)
	if game != null:
		game.game_over.connect(func(_s: int, _b: int, new_best: bool) -> void: _new_best = new_best)
		game.state_changed.connect(func(_state: int) -> void: _refresh_screens())
		game.sound_setting_changed.connect(func(_enabled: bool) -> void: _refresh_sound_button())
	_refresh_screens()


func _process(delta: float) -> void:
	_time += delta
	if game == null:
		return
	score_label.text = "%d" % game.score
	best_label.text = "BEST %d" % game.best_score
	var combo := game.combo.combo
	combo_label.visible = combo >= 2 and game.state == JellyPopGame.State.PLAYING
	if combo_label.visible:
		combo_label.text = "COMBO x%d" % combo
		combo_label.modulate.a = clampf(game.combo.time_left / maxf(game.combo.window, 0.01) * 2.0, 0.3, 1.0)
	hint_label.visible = game.shots_fired == 0 and game.state == JellyPopGame.State.PLAYING
	var playing := game.state == JellyPopGame.State.PLAYING
	warning_label.visible = playing and (game.depth_timer > 0.0 or game.jam_timer > 0.0)
	if warning_label.visible:
		warning_label.text = "TOO DEEP!" if game.depth_level() >= game.jam_level() else "LAUNCHER BLOCKED!"
	warning_label.modulate.a = 0.5 + 0.5 * absf(sin(_time * 8.0))
	_update_grip()
	next_preview.queue_redraw()


func _update_grip() -> void:
	var grip := game.grip
	grip_bar.value = grip.meter() * 100.0
	match grip.state:
		JellyGrip.State.CHARGING:
			grip_button.text = "GRIP %d%%" % int(grip.meter() * 100.0)
			grip_button.disabled = true
			grip_button.modulate = Color(1, 1, 1, 0.8)
		JellyGrip.State.READY:
			grip_button.text = "GRIP READY!"
			grip_button.disabled = game.state != JellyPopGame.State.PLAYING
			grip_button.modulate = Color(1, 1, 1).lerp(GRIP_COLOR, 0.5 + 0.5 * sin(_time * 6.0))
		JellyGrip.State.ACTIVE:
			grip_button.text = "GRIP %.1fs  %d drag%s" % [grip.time_left, grip.drags_left(), "" if grip.drags_left() == 1 else "s"]
			grip_button.disabled = true
			grip_button.modulate = GRIP_COLOR


func _refresh_screens() -> void:
	if game == null:
		return
	pause_screen.visible = game.state == JellyPopGame.State.PAUSED
	over_screen.visible = game.state == JellyPopGame.State.GAME_OVER
	pause_button.disabled = game.state == JellyPopGame.State.GAME_OVER
	pause_button.text = ">" if game.state == JellyPopGame.State.PAUSED else "II"
	_refresh_sound_button()
	if over_screen.visible:
		over_score.text = "Score %d" % game.score
		over_best.text = "New best!" if _new_best else "Best %d" % game.best_score
	else:
		_new_best = false


# --- Actions ---

func _on_pause() -> void:
	game.toggle_pause()


func _on_resume() -> void:
	game.resume()


func _on_restart() -> void:
	game.restart()


func _on_sound() -> void:
	game.set_sound_enabled(not game.sound_enabled)


func _refresh_sound_button() -> void:
	sound_button.text = "Sound: On" if game.sound_enabled else "Sound: Off"


func _on_grip() -> void:
	game.activate_grip()


# --- Construction ---

func _bar(top: bool, height: float) -> Panel:
	var bar := Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = BAR_COLOR
	bar.add_theme_stylebox_override("panel", style)
	if top:
		bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
		bar.offset_bottom = height
	else:
		bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		bar.offset_top = -height
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bar)
	return bar


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("outline_size", 4)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _button(text: String, size: Vector2, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = size
	button.add_theme_font_size_override("font_size", 20)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	return button


func _build_top_bar() -> void:
	var bar := _bar(true, TOP_HEIGHT)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -10
	row.add_theme_constant_override("separation", 8)
	bar.add_child(row)

	var scores := VBoxContainer.new()
	scores.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scores.alignment = BoxContainer.ALIGNMENT_CENTER
	scores.add_theme_constant_override("separation", -4)
	score_label = _label("0", 32, TEXT_COLOR)
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	best_label = _label("BEST 0", 15, DIM_TEXT)
	best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	scores.add_child(score_label)
	scores.add_child(best_label)
	row.add_child(scores)

	pause_button = _button("II", Vector2(56, 56), _on_pause)
	pause_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pause_button)


func _build_bottom_bar() -> void:
	var bar := _bar(false, BOTTOM_HEIGHT)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -12
	row.offset_top = 8
	row.offset_bottom = -8
	row.add_theme_constant_override("separation", 12)
	bar.add_child(row)

	var grip_box := VBoxContainer.new()
	grip_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grip_box.add_theme_constant_override("separation", 4)
	grip_button = _button("GRIP 0%", Vector2(0, 48), _on_grip)
	grip_box.add_child(grip_button)
	grip_bar = ProgressBar.new()
	grip_bar.show_percentage = false
	grip_bar.custom_minimum_size = Vector2(0, 10)
	var fill := StyleBoxFlat.new()
	fill.bg_color = GRIP_COLOR
	fill.set_corner_radius_all(4)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(1, 1, 1, 0.12)
	back.set_corner_radius_all(4)
	grip_bar.add_theme_stylebox_override("fill", fill)
	grip_bar.add_theme_stylebox_override("background", back)
	grip_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grip_box.add_child(grip_bar)
	row.add_child(grip_box)

	var next_box := HBoxContainer.new()
	next_box.add_theme_constant_override("separation", 6)
	var next_label := _label("NEXT", 15, DIM_TEXT)
	next_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	next_box.add_child(next_label)
	next_preview = Control.new()
	next_preview.custom_minimum_size = Vector2(64, 64)
	next_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	next_preview.draw.connect(_draw_next_preview)
	next_box.add_child(next_preview)
	row.add_child(next_box)


func _draw_next_preview() -> void:
	if game == null:
		return
	var tier := JellyTiers.get_tier(game.next_tier)
	# Same relative sizes as in play, scaled to fit the box.
	var radius := 30.0 * tier.radius / JellyTiers.get_tier(2).radius
	JellyIcon.draw(next_preview, next_preview.size * 0.5, minf(radius, 30.0), game.jelly_color(game.next_tier))


func _build_center_labels() -> void:
	combo_label = _label("", 30, GRIP_COLOR)
	combo_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	combo_label.offset_top = TOP_HEIGHT + 6
	combo_label.offset_bottom = TOP_HEIGHT + 46
	add_child(combo_label)

	warning_label = _label("TOO DEEP!", 24, Color(1.0, 0.35, 0.4))
	warning_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	warning_label.offset_top = TOP_HEIGHT + 44
	warning_label.offset_bottom = TOP_HEIGHT + 76
	add_child(warning_label)

	hint_label = _label("Drag to aim, release to shoot", 18, DIM_TEXT)
	hint_label.set_anchors_preset(Control.PRESET_CENTER)
	hint_label.offset_left = -200
	hint_label.offset_right = 200
	hint_label.offset_top = 40
	hint_label.offset_bottom = 70
	add_child(hint_label)


func _build_overlay(title: String, buttons: Array) -> Control:
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.55)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var panel := PanelContainer.new()
	panel.name = "Panel"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.15, 0.95)
	style.set_corner_radius_all(16)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(280, 0)
	overlay.add_child(panel)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	box.add_child(_label(title, 34, TEXT_COLOR))
	for entry in buttons:
		box.add_child(_button(entry[0], Vector2(0, 60), entry[1]))
	overlay.visible = false
	return overlay
