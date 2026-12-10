class_name ControlsPanel
extends Control

signal back_requested

const DEFAULT_HINT := "KLICKA PÅ EN FUNKTION FÖR ATT BYTA TANGENT  -  ESC AVBRYTER"

var _font_big: Font
var _font_small: Font

var _status_lbl: Label
var _action_buttons: Dictionary = {}  # StringName -> Button
var _action_labels: Dictionary = {}   # StringName -> String
var _first_focus_btn: Button
var _reset_btn: Button
var _back_btn: Button

var _listening_action: StringName = &""
var _listen_start_frame: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font_big = AssetLoader.load_font("inneband")
	_font_small = AssetLoader.load_font("small")
	_build_ui()
	refresh_labels()
	if not InputConfig.bindings_changed.is_connected(refresh_labels):
		InputConfig.bindings_changed.connect(refresh_labels)


func _exit_tree() -> void:
	InputConfig.is_rebinding = false
	if InputConfig.bindings_changed.is_connected(refresh_labels):
		InputConfig.bindings_changed.disconnect(refresh_labels)


func _make_label(text: String, big: bool, sz: int, col: Color = Color.WHITE) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_override("font", _font_big if big else _font_small)
	lbl.add_theme_font_size_override("font_size", sz)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	lbl.add_theme_constant_override("shadow_offset_x", 2)
	lbl.add_theme_constant_override("shadow_offset_y", 2)
	return lbl


func _make_button(text: String, min_size: Vector2, font_sz: int, cb: Callable, big_font: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.add_theme_font_override("font", _font_big if big_font else _font_small)
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_color_override("font_color", Color(0.95, 0.96, 1.0))
	btn.add_theme_color_override("font_focus_color", Color(1.0, 0.92, 0.25))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.25))

	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(0.06, 0.12, 0.24, 0.90)
	norm.border_color = Color(0.32, 0.52, 0.82, 0.90)
	norm.set_border_width_all(2)
	norm.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("normal", norm)

	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(0.14, 0.28, 0.52, 0.98)
	hov.border_color = Color(1.0, 0.85, 0.15)
	hov.set_border_width_all(3)
	hov.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("focus", hov)
	btn.add_theme_stylebox_override("pressed", hov)

	btn.pressed.connect(cb)
	return btn


func _make_group_panel(title: String) -> Dictionary:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.09, 0.20, 0.88)
	st.border_color = Color(0.32, 0.54, 0.88, 0.90)
	st.set_border_width_all(2)
	st.set_corner_radius_all(8)
	st.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", st)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	panel.add_child(vb)

	var hdr := _make_label(title, true, 20, Color(1.0, 0.90, 0.22))
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hdr)

	var sep := HSeparator.new()
	vb.add_child(sep)

	return {"panel": panel, "vbox": vb}


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	var title := _make_label("KONTROLLER (TANGENTBORD)", true, 28, Color(1.0, 0.90, 0.25))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	_status_lbl = _make_label(DEFAULT_HINT, false, 13, Color(0.85, 0.94, 1.0))
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_status_lbl)

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 18)
	root.add_child(cols)

	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 8)
	cols.add_child(left_col)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	cols.add_child(right_col)

	var p1_box: Dictionary = _make_group_panel("SPELARE 1")
	var gen_box: Dictionary = _make_group_panel("ALLMÄNT")
	var p2_box: Dictionary = _make_group_panel("SPELARE 2")

	left_col.add_child(p1_box["panel"])
	left_col.add_child(gen_box["panel"])
	right_col.add_child(p2_box["panel"])

	var group_vboxes := {
		"p1": p1_box["vbox"],
		"p2": p2_box["vbox"],
		"general": gen_box["vbox"],
	}

	for item in InputConfig.ACTIONS:
		var action: StringName = item["action"]
		var label_txt: String = str(item["label"])
		var group_name: String = str(item["group"])
		var target_vb: VBoxContainer = group_vboxes[group_name]

		_action_labels[action] = label_txt

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		target_vb.add_child(row)

		var lbl := _make_label(label_txt, false, 14, Color(0.95, 0.96, 1.0))
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(lbl)

		var btn := _make_button("", Vector2(180, 28), 14, func() -> void:
			AudioManager.play_menu("sel1")
			call_deferred("start_listening", action)
		)
		row.add_child(btn)
		_action_buttons[action] = btn
		if _first_focus_btn == null:
			_first_focus_btn = btn

	var info_box: Dictionary = _make_group_panel("TIPS")
	info_box["panel"].size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(info_box["panel"])

	var info_lbl := _make_label(
		"SNABBTRYCK 2X ÅT SAMMA HÅLL GER SPURT (ENHANCED).\n"
		+ "HANDKONTROLL / STEAM DECK FUNGERAR ALLTID SAMTIDIGT SOM TANGENTBORDET.",
		false, 12, Color(0.84, 0.92, 1.0)
	)
	info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_box["vbox"].add_child(info_lbl)

	var btn_bar := HBoxContainer.new()
	btn_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_bar.add_theme_constant_override("separation", 20)
	root.add_child(btn_bar)

	_reset_btn = _make_button("ÅTERSTÄLL STANDARD", Vector2(300, 44), 19, func() -> void:
		cancel_listening()
		InputConfig.reset_to_defaults()
		AudioManager.play_menu("sel2")
	, true)
	btn_bar.add_child(_reset_btn)

	_back_btn = _make_button("TILLBAKA", Vector2(220, 44), 19, func() -> void:
		cancel_listening()
		back_requested.emit()
	, true)
	btn_bar.add_child(_back_btn)


func open_panel() -> void:
	cancel_listening()
	refresh_labels()
	if _first_focus_btn != null:
		_first_focus_btn.grab_focus()


func start_listening(action: StringName) -> void:
	_listening_action = action
	_listen_start_frame = Engine.get_process_frames()
	InputConfig.is_rebinding = true
	refresh_labels()
	var action_title: String = str(_action_labels.get(action, String(action).to_upper()))
	if _status_lbl != null:
		_status_lbl.text = "TRYCK NY TANGENT FÖR %s (ESC AVBRYTER)" % action_title


func cancel_listening() -> void:
	var prev_action: StringName = _listening_action
	_listening_action = &""
	_listen_start_frame = -1
	InputConfig.is_rebinding = false
	if _status_lbl != null:
		_status_lbl.text = DEFAULT_HINT
	refresh_labels()
	if prev_action != &"" and _action_buttons.has(prev_action):
		var btn: Button = _action_buttons[prev_action]
		if is_instance_valid(btn):
			btn.grab_focus()


func refresh_labels() -> void:
	for action in _action_buttons:
		var btn: Button = _action_buttons[action]
		if not is_instance_valid(btn):
			continue
		if action == _listening_action:
			btn.text = "TRYCK TANGENT..."
		else:
			btn.text = InputConfig.get_action_key_label(action, true, false)
	if _listening_action == &"" and _status_lbl != null:
		_status_lbl.text = DEFAULT_HINT


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _listening_action == &"":
		return
	if Engine.get_process_frames() == _listen_start_frame:
		return

	if event is InputEventKey:
		var kev: InputEventKey = event
		if kev.pressed and not kev.echo:
			get_viewport().set_input_as_handled()
			if kev.keycode == KEY_ESCAPE or kev.physical_keycode == KEY_ESCAPE:
				cancel_listening()
				AudioManager.play_menu("no")
				return
			var target_action: StringName = _listening_action
			_listening_action = &""
			_listen_start_frame = -1
			InputConfig.is_rebinding = false
			InputConfig.rebind_action_key(target_action, kev)
			AudioManager.play_menu("sel2")
			refresh_labels()
			if _action_buttons.has(target_action):
				var btn: Button = _action_buttons[target_action]
				if is_instance_valid(btn):
					btn.grab_focus()
	elif event is InputEventJoypadButton:
		var jev: InputEventJoypadButton = event
		if jev.pressed and jev.button_index == JOY_BUTTON_B:
			get_viewport().set_input_as_handled()
			cancel_listening()
			AudioManager.play_menu("no")


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _listening_action != &"":
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back_requested.emit()
