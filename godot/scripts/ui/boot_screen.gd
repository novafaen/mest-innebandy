extends Control

var _status_lbl: Label
var _detail_lbl: Label
var _progress_bar: ProgressBar
var _buttons_box: HBoxContainer
var _pick_btn: Button
var _retry_btn: Button
var _use_mest_btn: Button
var _quit_btn: Button
var _dir_dialog: FileDialog
var _extracting: bool = false


func _ready() -> void:
	_build_ui()
	if GameState.is_mest_graphics() or AssetLoader.is_ready():
		call_deferred("_finish_and_launch")
	else:
		call_deferred("_try_auto_extract")


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.04, 0.08, 0.17, 1.0)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(740, 0)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.06, 0.12, 0.24, 0.96)
	st.border_color = Color(0.35, 0.62, 0.95, 0.95)
	st.set_border_width_all(2)
	st.set_corner_radius_all(12)
	st.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", st)
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "MEST INNEBANDY  -  FÖRSTA START"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.15))
	vb.add_child(title)

	_status_lbl = Label.new()
	_status_lbl.text = "Kontrollerar spelresurser..."
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_lbl.add_theme_font_size_override("font_size", 18)
	_status_lbl.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	vb.add_child(_status_lbl)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 6.0
	_progress_bar.value = 0.0
	_progress_bar.custom_minimum_size = Vector2(0, 26)
	_progress_bar.visible = false
	vb.add_child(_progress_bar)

	_detail_lbl = Label.new()
	_detail_lbl.text = ""
	_detail_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_lbl.add_theme_font_size_override("font_size", 15)
	_detail_lbl.add_theme_color_override("font_color", Color(0.75, 0.85, 0.98))
	vb.add_child(_detail_lbl)

	_buttons_box = HBoxContainer.new()
	_buttons_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons_box.add_theme_constant_override("separation", 14)
	_buttons_box.visible = false
	vb.add_child(_buttons_box)

	_pick_btn = Button.new()
	_pick_btn.text = "VÄLJ DATA-MAPP..."
	_pick_btn.custom_minimum_size = Vector2(220, 44)
	_pick_btn.pressed.connect(_on_pick_data_dir)
	_buttons_box.add_child(_pick_btn)

	_retry_btn = Button.new()
	_retry_btn.text = "FÖRSÖK IGEN"
	_retry_btn.custom_minimum_size = Vector2(160, 44)
	_retry_btn.pressed.connect(_try_auto_extract)
	_buttons_box.add_child(_retry_btn)

	_use_mest_btn = Button.new()
	_use_mest_btn.text = "ANVÄND MEST INNEBANDY"
	_use_mest_btn.custom_minimum_size = Vector2(220, 44)
	_use_mest_btn.pressed.connect(func() -> void:
		GameState.set_graphics_mode(GameState.GraphicsMode.MEST_INNEBANDY, true)
		_finish_and_launch()
	)
	_buttons_box.add_child(_use_mest_btn)

	_quit_btn = Button.new()
	_quit_btn.text = "AVSLUTA"
	_quit_btn.custom_minimum_size = Vector2(120, 44)
	_quit_btn.pressed.connect(func() -> void: get_tree().quit())
	_buttons_box.add_child(_quit_btn)

	_dir_dialog = FileDialog.new()
	_dir_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_dir_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dir_dialog.title = "Välj mappen med originalets DATA-filer"
	_dir_dialog.size = Vector2i(760, 520)
	_dir_dialog.dir_selected.connect(_on_dir_picked)
	add_child(_dir_dialog)


func _try_auto_extract() -> void:
	if _extracting:
		return
	var found: String = AssetExtractor.find_data_dir()
	if not found.is_empty():
		await _run_extraction_from(found)
		return
	_show_missing_prompt(
		"Inga uppackade spelresurser hittades och ingen giltig DATA-mapp låg bredvid spelet.\n\n"
		+ "Placera originalets DATA-mapp (med undermapparna DATA och DATA_MER) bredvid spelet "
		+ "eller klicka på 'VÄLJ DATA-MAPP...' för att peka ut din kopia av MER Innebandy (1997)."
	)


func _show_missing_prompt(msg: String) -> void:
	_status_lbl.text = "Originalets DATA-mapp krävs vid första start"
	_detail_lbl.text = msg
	_progress_bar.visible = false
	_buttons_box.visible = true
	_pick_btn.grab_focus()


func _on_pick_data_dir() -> void:
	_dir_dialog.popup_centered()


func _on_dir_picked(path: String) -> void:
	var resolved: String = AssetExtractor.resolve_picked_data_dir(path)
	if resolved.is_empty():
		var missing: PackedStringArray = AssetExtractor.validate_data_dir_detailed(path)
		_show_missing_prompt(
			"Filerna ligger inte rätt i den valda mappen:\n" + path + "\n\n"
			+ "Saknas: " + ", ".join(missing) + "\n\n"
			+ "Välj mappen som innehåller undermapparna DATA (med IBKA.BIN, MENU1.COL) och DATA_MER (med MODELLER/FIELD.L3D, SOUND/0_MENY)."
		)
		return
	await _run_extraction_from(resolved)


func _run_extraction_from(data_dir: String) -> void:
	_extracting = true
	_buttons_box.visible = false
	_progress_bar.visible = true
	_progress_bar.value = 0.0
	_status_lbl.text = "Packar upp originalresurser första gången..."
	_detail_lbl.text = "Källa: " + data_dir
	await get_tree().process_frame

	var on_step := func(step_idx: int, total: int, label: String) -> void:
		_progress_bar.max_value = float(total)
		_progress_bar.value = float(step_idx)
		_detail_lbl.text = "%s (%d/%d)" % [label, step_idx, total]

	var res: Dictionary = AssetLoader.run_extraction(data_dir, on_step)
	_extracting = false
	if not bool(res.get("ok", false)):
		_show_missing_prompt("Uppackning misslyckades: " + str(res.get("error", "okänt fel")))
		return

	_finish_and_launch()


func _finish_and_launch() -> void:
	GameState.reload_teams()
	ModelLibrary.reload_models()
	if AssetLoader.is_ready():
		AudioManager.reload_audio()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
