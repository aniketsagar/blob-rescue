class_name BlobHud
extends Control
## Minimal Blob Rescue interface (SESSION-023): blob health bar, babies inside /
## rescued, a Restart button, a short hint, and a win or failure panel with Restart.
## A "Paused" panel with Resume appears when the game is paused (Esc / P, or the app
## going to the background). No score, best score or Jelly Grip.
## Two audio toggles (SESSION-024), Music and SFX, stacked left of Restart: lit when
## on, dark with "off" when off. They drive the scene's BlobSfx (not saved).

const BAR_COLOR := Color(0.05, 0.05, 0.08, 0.82)
const TEXT_COLOR := Color(0.92, 0.94, 1.0)
const DIM_TEXT := Color(0.65, 0.68, 0.8)
const HEALTH_COLOR := Color(0.45, 0.78, 1.0)
const TOP_HEIGHT := 72.0
const TOGGLE_ON := Color(0.28, 0.62, 0.5)
const TOGGLE_OFF := Color(0.2, 0.2, 0.26)

var game: BlobRescueGame
var health_bar: ProgressBar
var health_label: Label
var babies_label: Label
var hint_label: Label
var result_panel: Control
var result_title: Label
var result_detail: Label
var pause_panel: Control
var sfx: BlobSfx
var music_toggle: Button
var sfx_toggle: Button


func _ready() -> void:
	if game == null:
		game = owner as BlobRescueGame
	if sfx == null and game != null:
		sfx = game.get_node_or_null("Sfx") as BlobSfx
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_top_bar()
	hint_label = _label("Blast openings in the blob. Don't hit the babies!", 17, DIM_TEXT)
	hint_label.set_anchors_preset(Control.PRESET_CENTER)
	hint_label.offset_left = -220
	hint_label.offset_right = 220
	hint_label.offset_top = 210
	hint_label.offset_bottom = 240
	add_child(hint_label)
	result_panel = _panel(true)
	var box := result_panel.get_node("Panel/Box") as VBoxContainer
	result_title = _label("", 32, TEXT_COLOR)
	result_detail = _label("", 18, DIM_TEXT)
	box.add_child(result_title)
	box.add_child(result_detail)
	box.add_child(_button("Restart", Vector2(0, 58), _on_restart))
	pause_panel = _panel(false)
	var pbox := pause_panel.get_node("Panel/Box") as VBoxContainer
	pbox.add_child(_label("Paused", 32, TEXT_COLOR))
	pbox.add_child(_button("Resume", Vector2(0, 58), func() -> void: game.resume()))
	pbox.add_child(_button("Restart", Vector2(0, 58), _on_restart))
	if sfx != null:
		sfx.settings_changed.connect(_update_toggles)
	_update_toggles()


func _process(_delta: float) -> void:
	if game == null:
		return
	var fraction := game.field.health_fraction()
	health_bar.value = fraction * 100.0
	health_label.text = "Blob %d / %d" % [roundi(game.blob_max_health * fraction), roundi(game.blob_max_health)]
	babies_label.text = "Inside %d   Rescued %d / %d" % [game.babies_remaining(), game.babies_rescued, game.babies_total]
	hint_label.visible = game.shots_fired == 0 and game.state == JellyPopGame.State.PLAYING
	result_panel.visible = game.outcome != BlobRescueGame.Outcome.NONE
	pause_panel.visible = game.state == JellyPopGame.State.PAUSED
	if game.outcome == BlobRescueGame.Outcome.WON:
		result_title.text = "All babies rescued!"
		result_title.add_theme_color_override("font_color", Color(0.5, 1.0, 0.65))
		result_detail.text = "%d bombs, blob at %d%%" % [game.shots_fired, roundi(fraction * 100.0)]
	elif game.outcome == BlobRescueGame.Outcome.FAILED:
		result_title.text = "A baby was hit!"
		result_title.add_theme_color_override("font_color", Color(1.0, 0.4, 0.4))
		result_detail.text = "Rescued %d of %d" % [game.babies_rescued, game.babies_total]


func _on_restart() -> void:
	game.restart()


func _build_top_bar() -> void:
	var bar := Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = BAR_COLOR
	bar.add_theme_stylebox_override("panel", style)
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = TOP_HEIGHT
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bar)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -10
	row.add_theme_constant_override("separation", 10)
	bar.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 2)
	health_label = _label("Blob", 16, TEXT_COLOR)
	health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	info.add_child(health_label)
	health_bar = ProgressBar.new()
	health_bar.show_percentage = false
	health_bar.custom_minimum_size = Vector2(0, 10)
	var fill := StyleBoxFlat.new()
	fill.bg_color = HEALTH_COLOR
	fill.set_corner_radius_all(4)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(1, 1, 1, 0.12)
	back.set_corner_radius_all(4)
	health_bar.add_theme_stylebox_override("fill", fill)
	health_bar.add_theme_stylebox_override("background", back)
	health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(health_bar)
	babies_label = _label("", 16, Color(1.0, 0.9, 0.5))
	babies_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	info.add_child(babies_label)
	row.add_child(info)
	var toggles := VBoxContainer.new()
	toggles.alignment = BoxContainer.ALIGNMENT_CENTER
	toggles.add_theme_constant_override("separation", 4)
	music_toggle = _toggle(func() -> void:
		if sfx != null:
			sfx.set_music_enabled(not sfx.music_enabled))
	sfx_toggle = _toggle(func() -> void:
		if sfx != null:
			sfx.set_sfx_enabled(not sfx.sfx_enabled))
	toggles.add_child(music_toggle)
	toggles.add_child(sfx_toggle)
	row.add_child(toggles)
	var restart := _button("Restart", Vector2(100, 50), _on_restart)
	restart.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(restart)


func _toggle(callback: Callable) -> Button:
	var button := _button("", Vector2(84, 26), callback)
	button.add_theme_font_size_override("font_size", 14)
	return button


func _update_toggles() -> void:
	_style_toggle(music_toggle, "Music", sfx == null or sfx.music_enabled)
	_style_toggle(sfx_toggle, "SFX", sfx == null or sfx.sfx_enabled)


func _style_toggle(button: Button, what: String, on: bool) -> void:
	if button == null:
		return
	button.text = "%s %s" % [what, "on" if on else "off"]
	var color := TOGGLE_ON if on else TOGGLE_OFF
	for state in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = color.lightened(0.12) if state == "hover" else color
		box.set_corner_radius_all(6)
		if not on:
			box.border_color = Color(1, 1, 1, 0.18)
			box.set_border_width_all(1)
		button.add_theme_stylebox_override(state, box)
	var text := TEXT_COLOR if on else DIM_TEXT
	for key in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(key, text)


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


## A dimmed overlay with a panel: centred, or (`low`) near the bottom so the blob and
## the babies stay visible behind the result.
func _panel(low: bool) -> Control:
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.25 if low else 0.5)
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
	if low:
		panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		panel.offset_bottom = -40
		panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	else:
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(300, 0)
	overlay.add_child(panel)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	overlay.visible = false
	return overlay
