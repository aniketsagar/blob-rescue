class_name PuzzleControls
extends Control
## Puzzle-mode UI (SESSION-022 §6.6): one button, top centre over the HUD's top bar,
## that shows the jelly type the next shot gets and toggles it (Normal / Clinger) when
## tapped. The T key does the same (JellyPuzzleGame). Reads and sets the game's
## selected type only; the shared HUD is not changed.

const BUTTON_SIZE := Vector2(176, 46)

var game: JellyPuzzleGame
var type_button: Button

var _style := StyleBoxFlat.new()


func _ready() -> void:
	if game == null:
		game = owner as JellyPuzzleGame
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	type_button = Button.new()
	type_button.focus_mode = Control.FOCUS_NONE
	type_button.add_theme_font_size_override("font_size", 19)
	type_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	type_button.offset_left = -BUTTON_SIZE.x * 0.5
	type_button.offset_right = BUTTON_SIZE.x * 0.5
	type_button.offset_top = 13
	type_button.offset_bottom = 13 + BUTTON_SIZE.y
	_style.set_corner_radius_all(12)
	_style.set_border_width_all(3)
	for state in ["normal", "hover", "pressed"]:
		type_button.add_theme_stylebox_override(state, _style)
	type_button.pressed.connect(func() -> void:
		if game != null:
			game.toggle_selected_type())
	add_child(type_button)

	if game != null:
		game.jelly_type_changed.connect(func(_type: int) -> void: _refresh())
	_refresh()


func _refresh() -> void:
	if game == null:
		return
	var color := JellyPuzzleGame.type_color(game.selected_type)
	type_button.text = "%s  (T)" % JellyPuzzleGame.type_name(game.selected_type)
	_style.bg_color = Color(color, 0.85)
	_style.border_color = color.darkened(0.45)
	type_button.add_theme_color_override("font_color", color.darkened(0.8))
	type_button.add_theme_color_override("font_hover_color", color.darkened(0.8))
	type_button.add_theme_color_override("font_pressed_color", color.darkened(0.8))
