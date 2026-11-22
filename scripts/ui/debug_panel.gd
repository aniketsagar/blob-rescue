class_name DebugPanel
extends PanelContainer
## Collapsible physics tuning panel. Rows are built in code from a small table
## so adding a parameter is one line. Changes apply live; particle count
## triggers a rebuild of every jelly.

const FONT_SIZE := 12

var lab: JellyLab
var _defaults_params := SoftBodyParams.new()
var _default_world := {}
var _rows: Array[Dictionary] = []
var _content: VBoxContainer
var _toggle_button: Button
var _debug_button: Button
var _pause_button: Button


func setup(p_lab: JellyLab) -> void:
	lab = p_lab
	_default_world = {
		"gravity": lab.world.gravity,
		"iterations": lab.world.iterations,
		"substeps": lab.world.substeps,
	}
	_build_ui()
	set_expanded(false)


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	offset_left = 8
	offset_right = -8
	offset_top = 8
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.12, 0.88)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(8)
	style.border_color = Color(1, 1, 1, 0.08)
	style.set_border_width_all(1)
	add_theme_stylebox_override("panel", style)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	_toggle_button = _make_button("Physics ▸", toggle_expanded)
	header.add_child(_toggle_button)
	header.add_child(_make_button("Spawn", func() -> void: lab.spawn_random()))
	header.add_child(_make_button("Reset", func() -> void: lab.reset_lab()))
	_debug_button = _make_button("Debug", func() -> void: lab.toggle_debug())
	header.add_child(_debug_button)
	_pause_button = _make_button("Pause", func() -> void: lab.toggle_pause())
	header.add_child(_pause_button)

	_content = VBoxContainer.new()
	root.add_child(_content)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 2)
	_content.add_child(grid)

	var world := lab.world
	var params := lab.params
	_add_row(grid, "Gravity", world, "gravity", 0.0, 4000.0, 10.0, "")
	_add_row(grid, "Stiffness", params, "stiffness", 0.0, 0.2, 0.001, "")
	_add_row(grid, "Edge stretch", params, "edge_stiffness", 0.02, 1.0, 0.01, "")
	_add_row(grid, "Bending", params, "bending_stiffness", 0.0, 1.0, 0.01, "")
	_add_row(grid, "Area (pressure)", params, "area_stiffness", 0.0, 1.0, 0.01, "")
	_add_row(grid, "Inflate", params, "pressure", 0.6, 1.4, 0.01, "")
	_add_row(grid, "Damping", params, "damping", 0.0, 8.0, 0.05, "")
	_add_row(grid, "Elasticity", params, "elasticity", 0.0, 1.0, 0.01, "")
	_add_row(grid, "Friction", params, "friction", 0.0, 1.0, 0.01, "")
	_add_row(grid, "Mass", params, "mass", 0.2, 10.0, 0.1, "mass")
	_add_row(grid, "Particles", params, "particle_count", 8.0, 40.0, 1.0, "rebuild")
	_add_row(grid, "Iterations", world, "iterations", 1.0, 20.0, 1.0, "")
	_add_row(grid, "Substeps", world, "substeps", 1.0, 8.0, 1.0, "")

	var footer := HBoxContainer.new()
	_content.add_child(footer)
	footer.add_child(_make_button("Defaults", restore_defaults))


func _add_row(grid: GridContainer, title: String, target: Object, property: String,
		min_value: float, max_value: float, step: float, on_change: String) -> void:
	var name_label := Label.new()
	name_label.text = title
	name_label.add_theme_font_size_override("font_size", FONT_SIZE)
	name_label.custom_minimum_size.x = 104
	grid.add_child(name_label)

	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_NONE
	slider.value = float(target.get(property))
	grid.add_child(slider)

	var value_label := Label.new()
	value_label.add_theme_font_size_override("font_size", FONT_SIZE)
	value_label.custom_minimum_size.x = 44
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(value_label)

	var row := {"target": target, "property": property, "slider": slider, "label": value_label, "step": step}
	_rows.append(row)
	_update_value_label(row)
	slider.value_changed.connect(_on_slider_changed.bind(row, on_change))


func _on_slider_changed(value: float, row: Dictionary, on_change: String) -> void:
	var target: Object = row["target"]
	var property: String = row["property"]
	if typeof(target.get(property)) == TYPE_INT:
		target.set(property, int(round(value)))
	else:
		target.set(property, value)
	_update_value_label(row)
	match on_change:
		"rebuild":
			lab.rebuild_all()
		"mass":
			lab.refresh_masses()


func _update_value_label(row: Dictionary) -> void:
	var value: Variant = (row["target"] as Object).get(row["property"])
	var label: Label = row["label"]
	if typeof(value) == TYPE_INT:
		label.text = str(value)
	elif float(row["step"]) >= 1.0:
		label.text = "%d" % int(value)
	elif float(row["step"]) >= 0.01:
		label.text = "%.2f" % float(value)
	else:
		label.text = "%.3f" % float(value)


func _make_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	return button


func restore_defaults() -> void:
	lab.params.copy_from(_defaults_params)
	for key: String in _default_world:
		lab.world.set(key, _default_world[key])
	for row in _rows:
		(row["slider"] as HSlider).set_value_no_signal(float((row["target"] as Object).get(row["property"])))
		_update_value_label(row)
	lab.refresh_masses()
	lab.rebuild_all()


func toggle_expanded() -> void:
	set_expanded(not _content.visible)


func set_expanded(expanded: bool) -> void:
	_content.visible = expanded
	_toggle_button.text = "Physics ▾" if expanded else "Physics ▸"
	# Shrink back to the header height when collapsed.
	reset_size()
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	offset_left = 8
	offset_right = -8
	offset_top = 8


func sync_from_state() -> void:
	_debug_button.text = "Debug ✓" if lab.debug_draw.visible else "Debug"
	_pause_button.text = "Resume" if lab.world.paused else "Pause"
