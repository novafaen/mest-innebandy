extends Control

enum Page { HOME, SETTINGS, CONTROLS, TEAM_SELECT }

var _page: Page = Page.HOME
var _pick_step: int = 0  # 0 = Home/P1 team, 1 = Away/CPU or P2 team

var _font_big: Font
var _font_small: Font

var _home_panel: Control
var _settings_panel: Control
var _controls_panel: ControlsPanel
var _team_panel: Control

var _home_buttons: Array[Button] = []
var _btn_ai_vs_ai: Button = null
var _btn_diff: Button
var _btn_gameplay_mode: Button
var _btn_graphics: Button
var _btn_period: Button
var _btn_cam: Button
var _btn_comm: Button
var _btn_controls: Button
var _btn_settings_back: Button
var _controls_lbl: Label

var _graphics_err_overlay: Control
var _graphics_err_title: Label
var _graphics_err_body: Label
var _graphics_err_pick_btn: Button
var _graphics_err_close_btn: Button
var _graphics_dir_dialog: FileDialog

var _team_title_lbl: Label
var _p1_logo: TextureRect
var _p1_name: Label
var _p1_rating: Label
var _p1_kit_lbl: Label
var _p1_roster: Label
var _p2_logo: TextureRect
var _p2_name: Label
var _p2_rating: Label
var _p2_kit_lbl: Label
var _p2_roster: Label
var _team_hint_lbl: Label
var _ai_diff_row: HBoxContainer
var _btn_ai_home_diff: Button
var _btn_ai_away_diff: Button
var _btn_team_start: Button
var _btn_team_back: Button

var _ball_sprite: TextureRect
var _ball_tex: Texture2D
var _ball_anim_t: float = 0.0
var _last_nav_dir_t: float = 0.0


func _ready() -> void:
	_font_big = AssetLoader.load_font("inneband")
	_font_small = AssetLoader.load_font("small")
	_ball_tex = AssetLoader.load_texture("ui/bollani2_alpha.png")
	_build_ui()
	if GameState.reopen_settings_on_menu:
		GameState.reopen_settings_on_menu = false
		_show_page(Page.SETTINGS)
		if _btn_graphics != null:
			_btn_graphics.grab_focus()
	else:
		_show_page(Page.HOME)
	_refresh_settings_labels()
	_refresh_team_cards()
	_refresh_controls_footer()
	if not InputConfig.bindings_changed.is_connected(_refresh_controls_footer):
		InputConfig.bindings_changed.connect(_refresh_controls_footer)


func _exit_tree() -> void:
	if InputConfig.bindings_changed.is_connected(_refresh_controls_footer):
		InputConfig.bindings_changed.disconnect(_refresh_controls_footer)


func _process(delta: float) -> void:
	_ball_anim_t += delta
	if _ball_sprite != null and _ball_tex != null:
		var frame: int = int(_ball_anim_t * 6.0) % 4
		var atlas := AtlasTexture.new()
		atlas.atlas = _ball_tex
		atlas.region = Rect2(frame * 32, 0, 32, 32)
		_ball_sprite.texture = atlas


func _unhandled_input(event: InputEvent) -> void:
	if _graphics_err_overlay != null and _graphics_err_overlay.visible:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause_game"):
			get_viewport().set_input_as_handled()
			AudioManager.play_menu("no")
			_hide_graphics_error()
		return
	if _page == Page.TEAM_SELECT:
		var now: float = Time.get_ticks_msec() / 1000.0
		var is_p2_pick: bool = (_pick_step == 1 and GameState.game_mode == GameState.GameMode.FRIENDLY_2P)
		if event.is_action_pressed("ui_left") or event.is_action_pressed("p1_left") or (is_p2_pick and event.is_action_pressed("p2_left")):
			if now - _last_nav_dir_t > 0.08:
				_cycle_team(-1)
				_last_nav_dir_t = now
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_right") or event.is_action_pressed("p1_right") or (is_p2_pick and event.is_action_pressed("p2_right")):
			if now - _last_nav_dir_t > 0.08:
				_cycle_team(1)
				_last_nav_dir_t = now
			get_viewport().set_input_as_handled()
		elif GameState.game_mode == GameState.GameMode.AI_VS_AI and (event.is_action_pressed("ui_up") or event.is_action_pressed("p1_up")):
			if now - _last_nav_dir_t > 0.08:
				_cycle_step_ai_diff(1)
				_last_nav_dir_t = now
			get_viewport().set_input_as_handled()
		elif GameState.game_mode == GameState.GameMode.AI_VS_AI and (event.is_action_pressed("ui_down") or event.is_action_pressed("p1_down")):
			if now - _last_nav_dir_t > 0.08:
				_cycle_step_ai_diff(-1)
				_last_nav_dir_t = now
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_accept") or event.is_action_pressed("p1_pass") or (is_p2_pick and event.is_action_pressed("p2_pass")):
			get_viewport().set_input_as_handled()
			_confirm_team_pick()
		elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause_game"):
			get_viewport().set_input_as_handled()
			_back_team_pick()
	elif _page == Page.SETTINGS and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause_game")):
		get_viewport().set_input_as_handled()
		AudioManager.play_menu("no")
		_show_page(Page.HOME)


func _make_label(text: String, big: bool = false, size_px: int = 20, color: Color = Color.WHITE) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_override("font", _font_big if big else _font_small)
	lbl.add_theme_font_size_override("font_size", size_px)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	lbl.add_theme_constant_override("shadow_offset_x", 2)
	lbl.add_theme_constant_override("shadow_offset_y", 2)
	return lbl


func _make_menu_button(text: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(460, 54)
	btn.add_theme_font_override("font", _font_big)
	btn.add_theme_font_size_override("font_size", 24)
	btn.add_theme_color_override("font_color", Color(0.95, 0.96, 1.0))
	btn.add_theme_color_override("font_focus_color", Color(1.0, 0.92, 0.25))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.25))

	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(0.06, 0.12, 0.24, 0.86)
	norm.border_color = Color(0.32, 0.52, 0.82, 0.9)
	norm.set_border_width_all(2)
	norm.set_corner_radius_all(8)
	btn.add_theme_stylebox_override("normal", norm)

	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(0.14, 0.28, 0.52, 0.95)
	hov.border_color = Color(1.0, 0.85, 0.15)
	hov.set_border_width_all(3)
	hov.set_corner_radius_all(8)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("focus", hov)
	btn.add_theme_stylebox_override("pressed", hov)

	btn.pressed.connect(callback)
	return btn


func _build_ui() -> void:
	# Background photo from original MENUBACK.PIC
	var bg := TextureRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.texture = AssetLoader.load_texture("ui/menuback.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(bg)

	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.05, 0.12, 0.55)
	add_child(shade)

	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_vbox.add_theme_constant_override("separation", 12)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)
	margin.add_child(root_vbox)

	# Header with MER colors + animated floorball
	var hdr := HBoxContainer.new()
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr.add_theme_constant_override("separation", 18)
	root_vbox.add_child(hdr)

	_ball_sprite = TextureRect.new()
	_ball_sprite.custom_minimum_size = Vector2(56, 56)
	_ball_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ball_sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hdr.add_child(_ball_sprite)

	var title_box := VBoxContainer.new()
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr.add_child(title_box)

	var title := _make_label("MEST INNEBANDY", true, 42, Color(1.0, 0.88, 0.12))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_box.add_child(title)

	var sub := _make_label("ELITSERIEN 1996/97", false, 16, Color(0.82, 0.90, 1.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_box.add_child(sub)

	# Content stack
	var body := Control.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(body)

	# --- HOME PAGE ---
	_home_panel = CenterContainer.new()
	_home_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	body.add_child(_home_panel)

	var hvbox := VBoxContainer.new()
	hvbox.add_theme_constant_override("separation", 10 if GameState.debug_mode_enabled else 14)
	_home_panel.add_child(hvbox)

	var b1 := _make_menu_button("1 SPELARE  (SNABBMATCH)", func() -> void:
		AudioManager.play_menu("sel1")
		GameState.game_mode = GameState.GameMode.FRIENDLY_1P
		GameState.tournament_active = false
		GameState.debug_ai_overlay = GameState.debug_mode_enabled
		_pick_step = 0
		_show_page(Page.TEAM_SELECT)
	)
	var b2 := _make_menu_button("2 SPELARE  (SOFF-MATCH)", func() -> void:
		AudioManager.play_menu("sel1")
		GameState.game_mode = GameState.GameMode.FRIENDLY_2P
		GameState.tournament_active = false
		GameState.debug_ai_overlay = GameState.debug_mode_enabled
		_pick_step = 0
		_show_page(Page.TEAM_SELECT)
	)
	var b3 := _make_menu_button("SM-SLUTSPEL  (TURNERING)", func() -> void:
		AudioManager.play_menu("sel1")
		GameState.game_mode = GameState.GameMode.TOURNAMENT
		GameState.debug_ai_overlay = GameState.debug_mode_enabled
		_pick_step = 0
		_show_page(Page.TEAM_SELECT)
	)
	var b4 := _make_menu_button("INSTÄLLNINGAR", func() -> void:
		AudioManager.play_menu("sel1")
		_show_page(Page.SETTINGS)
	)
	var b5 := _make_menu_button("AVSLUTA", func() -> void:
		get_tree().quit()
	)
	_home_buttons = [b1, b2, b3]
	if GameState.debug_mode_enabled:
		_btn_ai_vs_ai = _make_menu_button("AI VS AI  (DEBUG-VY)", func() -> void:
			AudioManager.play_menu("sel1")
			GameState.game_mode = GameState.GameMode.AI_VS_AI
			GameState.tournament_active = false
			GameState.debug_ai_overlay = true
			_pick_step = 0
			_show_page(Page.TEAM_SELECT)
		)
		_home_buttons.append(_btn_ai_vs_ai)
	_home_buttons.append_array([b4, b5])
	var btn_h: int = 48 if GameState.debug_mode_enabled else 54
	for b in _home_buttons:
		b.custom_minimum_size = Vector2(460, btn_h)
		hvbox.add_child(b)

	# --- SETTINGS PAGE ---
	_settings_panel = CenterContainer.new()
	_settings_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	body.add_child(_settings_panel)

	var svbox := VBoxContainer.new()
	svbox.add_theme_constant_override("separation", 8)
	_settings_panel.add_child(svbox)

	var stitle := _make_label("INSTÄLLNINGAR", true, 28, Color(1.0, 0.9, 0.25))
	stitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	svbox.add_child(stitle)

	_btn_diff = _make_menu_button("", func() -> void:
		AudioManager.play_menu("sel2")
		GameState.difficulty = ((int(GameState.difficulty) + 1) % 3) as GameState.Difficulty
		_refresh_settings_labels()
	)
	_btn_gameplay_mode = _make_menu_button("", func() -> void:
		AudioManager.play_menu("sel2")
		GameState.gameplay_mode = GameState.GameplayMode.CLASSIC if GameState.gameplay_mode == GameState.GameplayMode.ENHANCED else GameState.GameplayMode.ENHANCED
		_refresh_settings_labels()
		_refresh_controls_footer()
	)
	_btn_graphics = _make_menu_button("", _on_toggle_graphics_mode)
	_btn_period = _make_menu_button("", func() -> void:
		AudioManager.play_menu("sel2")
		var opts: Array[int] = [60, 120, 180, 300]
		var idx: int = opts.find(GameState.period_seconds)
		GameState.period_seconds = opts[(idx + 1) % opts.size()]
		_refresh_settings_labels()
	)
	_btn_cam = _make_menu_button("", func() -> void:
		AudioManager.play_menu("sel2")
		GameState.camera_view = GameState.CameraView.LENGTH if GameState.camera_view == GameState.CameraView.WIDTH else GameState.CameraView.WIDTH
		_refresh_settings_labels()
	)
	_btn_comm = _make_menu_button("", func() -> void:
		AudioManager.play_menu("sel2")
		GameState.commentator_mode = ((int(GameState.commentator_mode) + 1) % 3) as GameState.CommentatorMode
		_refresh_settings_labels()
	)
	_btn_controls = _make_menu_button("KONTROLLER (TANGENTBORD)", func() -> void:
		AudioManager.play_menu("sel1")
		_show_page(Page.CONTROLS)
	)
	_btn_settings_back = _make_menu_button("TILLBAKA", func() -> void:
		AudioManager.play_menu("no")
		_show_page(Page.HOME)
	)
	for b in [_btn_diff, _btn_gameplay_mode, _btn_graphics, _btn_period, _btn_cam, _btn_comm, _btn_controls, _btn_settings_back]:
		b.custom_minimum_size = Vector2(460, 42)
		svbox.add_child(b)

	# --- CONTROLS PAGE ---
	_controls_panel = ControlsPanel.new()
	_controls_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_controls_panel.back_requested.connect(func() -> void:
		AudioManager.play_menu("no")
		_show_page(Page.SETTINGS)
	)
	body.add_child(_controls_panel)

	# --- TEAM SELECT PAGE ---
	_team_panel = VBoxContainer.new()
	_team_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_team_panel.add_theme_constant_override("separation", 12)
	body.add_child(_team_panel)

	_team_title_lbl = _make_label("SPELARE 1 VÄLJER LAG", true, 28, Color(1.0, 0.9, 0.2))
	_team_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_team_panel.add_child(_team_title_lbl)

	var cards_hbox := HBoxContainer.new()
	cards_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards_hbox.add_theme_constant_override("separation", 14)
	_team_panel.add_child(cards_hbox)

	var p1_refs: Dictionary = _build_team_card("HEMMALAG (SPELARE 1)")
	_p1_logo = p1_refs["logo"]
	_p1_name = p1_refs["name"]
	_p1_rating = p1_refs["rating"]
	_p1_kit_lbl = p1_refs["kit"]
	_p1_roster = p1_refs["roster"]
	cards_hbox.add_child(p1_refs["panel"])

	var vs_lbl := _make_label("VS", true, 28, Color(1.0, 0.85, 0.15))
	vs_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cards_hbox.add_child(vs_lbl)

	var p2_refs: Dictionary = _build_team_card("BORTALAG (MOTSTÅNDARE)")
	_p2_logo = p2_refs["logo"]
	_p2_name = p2_refs["name"]
	_p2_rating = p2_refs["rating"]
	_p2_kit_lbl = p2_refs["kit"]
	_p2_roster = p2_refs["roster"]
	cards_hbox.add_child(p2_refs["panel"])

	_team_hint_lbl = _make_label("VÄNSTER/HÖGER: BYT LAG   -   ENTER / A: VÄLJ   -   ESC / B: TILLBAKA", false, 14, Color(0.85, 0.95, 1.0))
	_team_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_team_panel.add_child(_team_hint_lbl)

	_ai_diff_row = HBoxContainer.new()
	_ai_diff_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_ai_diff_row.add_theme_constant_override("separation", 20)
	_ai_diff_row.visible = false
	_team_panel.add_child(_ai_diff_row)

	_btn_ai_home_diff = _make_menu_button("HEMMA AI: ELITSERIEN", func() -> void:
		AudioManager.play_menu("sel2")
		GameState.ai_home_difficulty = ((int(GameState.ai_home_difficulty) + 1) % 3) as GameState.Difficulty
		_refresh_team_cards()
	)
	_btn_ai_home_diff.custom_minimum_size = Vector2(320, 42)
	_btn_ai_home_diff.add_theme_font_size_override("font_size", 18)
	_btn_ai_home_diff.focus_mode = Control.FOCUS_NONE

	_btn_ai_away_diff = _make_menu_button("BORTA AI: NYBÖRJARE", func() -> void:
		AudioManager.play_menu("sel2")
		GameState.ai_away_difficulty = ((int(GameState.ai_away_difficulty) + 1) % 3) as GameState.Difficulty
		_refresh_team_cards()
	)
	_btn_ai_away_diff.custom_minimum_size = Vector2(320, 42)
	_btn_ai_away_diff.add_theme_font_size_override("font_size", 18)
	_btn_ai_away_diff.focus_mode = Control.FOCUS_NONE

	_ai_diff_row.add_child(_btn_ai_home_diff)
	_ai_diff_row.add_child(_btn_ai_away_diff)

	var team_btns := HBoxContainer.new()
	team_btns.alignment = BoxContainer.ALIGNMENT_CENTER
	team_btns.add_theme_constant_override("separation", 20)
	_team_panel.add_child(team_btns)

	_btn_team_back = _make_menu_button("TILLBAKA", _back_team_pick)
	_btn_team_back.custom_minimum_size = Vector2(220, 46)
	_btn_team_back.focus_mode = Control.FOCUS_NONE
	_btn_team_start = _make_menu_button("VÄLJ / STARTA", _confirm_team_pick)
	_btn_team_start.custom_minimum_size = Vector2(280, 46)
	_btn_team_start.focus_mode = Control.FOCUS_NONE
	team_btns.add_child(_btn_team_back)
	team_btns.add_child(_btn_team_start)

	# Bottom Controls Legend
	var footer := PanelContainer.new()
	var fstyle := StyleBoxFlat.new()
	fstyle.bg_color = Color(0.03, 0.07, 0.16, 0.85)
	fstyle.set_corner_radius_all(6)
	fstyle.set_content_margin_all(10)
	footer.add_theme_stylebox_override("panel", fstyle)
	root_vbox.add_child(footer)

	_controls_lbl = _make_label("", false, 11, Color(0.86, 0.92, 1.0))
	_controls_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_controls_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(_controls_lbl)

	_build_graphics_error_modal()


func _build_graphics_error_modal() -> void:
	_graphics_err_overlay = ColorRect.new()
	_graphics_err_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_graphics_err_overlay.color = Color(0.01, 0.03, 0.08, 0.78)
	_graphics_err_overlay.visible = false
	add_child(_graphics_err_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_graphics_err_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(700, 0)
	var pst := StyleBoxFlat.new()
	pst.bg_color = Color(0.06, 0.12, 0.25, 0.98)
	pst.border_color = Color(0.95, 0.45, 0.25, 0.95)
	pst.set_border_width_all(2)
	pst.set_corner_radius_all(12)
	pst.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", pst)
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	panel.add_child(vb)

	_graphics_err_title = _make_label("MER INNEBANDY - FILER SAKNAS", true, 24, Color(1.0, 0.82, 0.20))
	_graphics_err_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_graphics_err_title)

	_graphics_err_body = _make_label("", false, 15, Color(0.92, 0.96, 1.0))
	_graphics_err_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_graphics_err_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_graphics_err_body)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 16)
	vb.add_child(btns)

	_graphics_err_pick_btn = _make_menu_button("VÄLJ DATA-MAPP...", func() -> void:
		AudioManager.play_menu("sel1")
		_graphics_dir_dialog.popup_centered()
	)
	_graphics_err_pick_btn.custom_minimum_size = Vector2(260, 44)
	_graphics_err_pick_btn.add_theme_font_size_override("font_size", 18)
	btns.add_child(_graphics_err_pick_btn)

	_graphics_err_close_btn = _make_menu_button("STÄNG", func() -> void:
		AudioManager.play_menu("no")
		_hide_graphics_error()
	)
	_graphics_err_close_btn.custom_minimum_size = Vector2(180, 44)
	_graphics_err_close_btn.add_theme_font_size_override("font_size", 18)
	btns.add_child(_graphics_err_close_btn)

	_graphics_dir_dialog = FileDialog.new()
	_graphics_dir_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_graphics_dir_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_graphics_dir_dialog.title = "Välj mappen med originalets DATA-filer"
	_graphics_dir_dialog.size = Vector2i(760, 520)
	_graphics_dir_dialog.dir_selected.connect(_on_graphics_dir_picked)
	add_child(_graphics_dir_dialog)


func _build_team_card(header_text: String) -> Dictionary:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.05, 0.10, 0.22, 0.88)
	st.border_color = Color(0.35, 0.58, 0.92, 0.9)
	st.set_border_width_all(2)
	st.set_corner_radius_all(10)
	st.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", st)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var h := _make_label(header_text, false, 14, Color(0.65, 0.82, 1.0))
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(h)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	vb.add_child(top)

	var logo := TextureRect.new()
	logo.custom_minimum_size = Vector2(96, 114)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	top.add_child(logo)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 4)
	top.add_child(info)

	var tname := _make_label("LAG", true, 24, Color(1.0, 0.92, 0.25))
	var rating := _make_label("STYRKA: 85%", false, 16, Color(0.85, 1.0, 0.85))
	var kit := _make_label("TRÖJA: BLÅ", false, 14, Color(0.8, 0.88, 1.0))
	info.add_child(tname)
	info.add_child(rating)
	info.add_child(kit)

	var sep := HSeparator.new()
	vb.add_child(sep)

	var roster := _make_label("", false, 14, Color(0.95, 0.95, 0.98))
	roster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(roster)

	return {"panel": panel, "logo": logo, "name": tname, "rating": rating, "kit": kit, "roster": roster}


func _show_page(p: Page) -> void:
	_page = p
	_home_panel.visible = (p == Page.HOME)
	_settings_panel.visible = (p == Page.SETTINGS)
	if _controls_panel != null:
		if p != Page.CONTROLS:
			_controls_panel.cancel_listening()
		_controls_panel.visible = (p == Page.CONTROLS)
	_team_panel.visible = (p == Page.TEAM_SELECT)

	if p == Page.HOME and not _home_buttons.is_empty():
		_home_buttons[0].grab_focus()
	elif p == Page.SETTINGS:
		_btn_diff.grab_focus()
	elif p == Page.CONTROLS and _controls_panel != null:
		_controls_panel.open_panel()
	elif p == Page.TEAM_SELECT:
		_refresh_team_cards()


func _refresh_controls_footer() -> void:
	if _controls_lbl == null:
		return
	_controls_lbl.text = (
		"DECK/HANDKONTROLL:  SPAK = SPRING%s  -  A = PASSA/BYT  -  X/B = SKJUT/TACKLA  -  Y = KAMERA\n" % ("" if GameState.is_classic_mode() else " (2X=SPURT)")
		+ "TANGENTBORD:  P1: %s + %s + %s   -   P2: %s + %s + %s   -   %s = KAMERA" % [
			InputConfig.get_move_summary("p1"),
			InputConfig.get_action_key_label(&"p1_pass", true, true),
			InputConfig.get_action_key_label(&"p1_shoot", true, true),
			InputConfig.get_move_summary("p2"),
			InputConfig.get_action_key_label(&"p2_pass", true, true),
			InputConfig.get_action_key_label(&"p2_shoot", true, true),
			InputConfig.get_action_key_label(&"toggle_camera", true, true),
		]
	)


func _refresh_settings_labels() -> void:
	var diff_txt: String = "NYBÖRJARE (LÄTT)"
	if GameState.difficulty == GameState.Difficulty.NORMAL:
		diff_txt = "NORMAL (MEDEL)"
	elif GameState.difficulty == GameState.Difficulty.PRO:
		diff_txt = "ELITSERIEN (SVÅR)"
	_btn_diff.text = "NIVÅ: " + diff_txt
	_btn_gameplay_mode.text = "SPELKÄNSLA: " + ("CLASSIC (ORIGINAL 1997)" if GameState.is_classic_mode() else "ENHANCED (FÖRBÄTTRAD)")
	_btn_graphics.text = "GRAFIK: " + ("MER INNEBANDY (ORIGINAL)" if GameState.is_mer_graphics() else "MEST INNEBANDY")

	_btn_period.text = "MATCHTID: 3 X %d MIN" % (GameState.period_seconds / 60)
	_btn_cam.text = "KAMERA: " + ("SIDOVY (TV)" if GameState.camera_view == GameState.CameraView.WIDTH else "LÄNGDVY")

	var comm_txt: String = "MATS STRANDBERG"
	if GameState.commentator_mode == GameState.CommentatorMode.SMURF:
		comm_txt = "SMURF-MATS"
	elif GameState.commentator_mode == GameState.CommentatorMode.OFF:
		comm_txt = "AV"
	_btn_comm.text = "KOMMENTATOR: " + comm_txt


func _cycle_team(dir: int) -> void:
	if GameState.teams.is_empty():
		return
	var n: int = GameState.teams.size()
	AudioManager.play_menu("sel2")
	if _pick_step == 0:
		GameState.home_team_idx = (GameState.home_team_idx + dir + n) % n
		if GameState.home_team_idx == GameState.away_team_idx:
			GameState.away_team_idx = (GameState.home_team_idx + 1) % n
	else:
		GameState.away_team_idx = (GameState.away_team_idx + dir + n) % n
		if GameState.away_team_idx == GameState.home_team_idx:
			GameState.away_team_idx = (GameState.away_team_idx + dir + n) % n
	_refresh_team_cards()


func _confirm_team_pick() -> void:
	AudioManager.play_menu("sel1")
	if GameState.game_mode == GameState.GameMode.TOURNAMENT:
		GameState.start_new_tournament(GameState.home_team_idx)
		get_tree().change_scene_to_file("res://scenes/playoff_screen.tscn")
		return
	if _pick_step == 0:
		_pick_step = 1
		_refresh_team_cards()
	else:
		get_tree().change_scene_to_file("res://scenes/match.tscn")


func _back_team_pick() -> void:
	AudioManager.play_menu("no")
	if _pick_step == 1 and GameState.game_mode != GameState.GameMode.TOURNAMENT:
		_pick_step = 0
		_refresh_team_cards()
	else:
		_show_page(Page.HOME)


func _diff_short(d: GameState.Difficulty) -> String:
	return ["NYBÖRJARE", "NORMAL", "ELITSERIEN"][clampi(int(d), 0, 2)]


func _cycle_step_ai_diff(dir: int) -> void:
	AudioManager.play_menu("sel2")
	if _pick_step == 0:
		GameState.ai_home_difficulty = ((int(GameState.ai_home_difficulty) + dir + 3) % 3) as GameState.Difficulty
	else:
		GameState.ai_away_difficulty = ((int(GameState.ai_away_difficulty) + dir + 3) % 3) as GameState.Difficulty
	_refresh_team_cards()


func _refresh_team_cards() -> void:
	var is_ai: bool = (GameState.game_mode == GameState.GameMode.AI_VS_AI)
	if _ai_diff_row != null:
		_ai_diff_row.visible = is_ai
		_btn_ai_home_diff.text = "HEMMA AI: " + _diff_short(GameState.ai_home_difficulty)
		_btn_ai_away_diff.text = "BORTA AI: " + _diff_short(GameState.ai_away_difficulty)

	if is_ai:
		_team_hint_lbl.text = "VÄNSTER/HÖGER: BYT LAG  -  UPP/NER: AI-NIVÅ  -  ENTER: VÄLJ  -  ESC: TILLBAKA"
	else:
		_team_hint_lbl.text = "VÄNSTER/HÖGER: BYT LAG   -   ENTER / A: VÄLJ   -   ESC / B: TILLBAKA"

	if _pick_step == 0:
		if is_ai:
			_team_title_lbl.text = "VÄLJ HEMMALAG (AI 1)"
			_btn_team_start.text = "NÄSTA: VÄLJ BORTALAG"
		else:
			_team_title_lbl.text = "SPELARE 1 VÄLJER LAG" if GameState.game_mode != GameState.GameMode.TOURNAMENT else "VÄLJ DITT SLUTSPELSLAG"
			_btn_team_start.text = "STARTA SLUTSPEL" if GameState.game_mode == GameState.GameMode.TOURNAMENT else "NÄSTA: VÄLJ MOTSTÅNDARE"
	else:
		if is_ai:
			_team_title_lbl.text = "VÄLJ BORTALAG (AI 2)"
		else:
			_team_title_lbl.text = "SPELARE 2 VÄLJER LAG" if GameState.game_mode == GameState.GameMode.FRIENDLY_2P else "VÄLJ MOTSTÅNDARE (CPU)"
		_btn_team_start.text = "STARTA MATCH!"

	_populate_card(GameState.home_team_idx, _p1_logo, _p1_name, _p1_rating, _p1_kit_lbl, _p1_roster, {})
	var clash_kit: Dictionary = GameState.get_away_kit_override(GameState.home_team_idx, GameState.away_team_idx)
	_populate_card(GameState.away_team_idx, _p2_logo, _p2_name, _p2_rating, _p2_kit_lbl, _p2_roster, clash_kit)


func _populate_card(idx: int, logo: TextureRect, nm: Label, rat: Label, kit_lbl: Label, roster: Label, kit_override: Dictionary) -> void:
	var t: Dictionary = GameState.get_team(idx)
	if t.is_empty():
		return
	var lp: String = str(t.get("logo", ""))
	if AssetLoader.asset_exists(lp):
		logo.texture = AssetLoader.load_texture(lp)
	nm.text = str(t.get("name", ""))
	rat.text = "LAGSTYRKA: %d%%" % int(round(float(t.get("rating", 0.8)) * 100.0))

	var kit_d: Dictionary = kit_override if not kit_override.is_empty() else t.get("kit", {})
	var shirt_code: String = str(kit_d.get("shirt", "shwhite"))
	var shirt_sv: String = {
		"shwhite": "VIT", "shblue": "BLÅ", "shred": "RÖD",
		"shredwhi": "RÖD/VIT", "shyellow": "GUL", "shyelpur": "GUL/LILA"
	}.get(shirt_code, shirt_code.to_upper())
	kit_lbl.text = "STÄLL: %s%s" % [shirt_sv, " (RESERV)" if not kit_override.is_empty() else ""]

	var lines: Array[String] = []
	var players: Array = t.get("players", [])
	for p in players:
		var pd: Dictionary = p
		var role: String = "MV" if str(pd.get("role", "")) == "GK" else "UT"
		lines.append("#%2d  (%s)  %s" % [int(pd.get("number", 0)), role, str(pd.get("name", ""))])
	roster.text = "\n".join(lines)


func _on_toggle_graphics_mode() -> void:
	if GameState.is_mer_graphics():
		AudioManager.play_menu("sel2")
		_apply_graphics_and_reload(GameState.GraphicsMode.MEST_INNEBANDY)
		return
	_try_enable_mer_graphics(true)


func _try_enable_mer_graphics(allow_auto_find: bool = true, allow_refresh: bool = true) -> void:
	if allow_refresh:
		AssetLoader.refresh_root()
	if AssetLoader.is_ready():
		AudioManager.play_menu("sel2")
		_apply_graphics_and_reload(GameState.GraphicsMode.MER_INNEBANDY)
		return
	if allow_auto_find:
		var found: String = AssetExtractor.find_data_dir()
		if not found.is_empty():
			var res: Dictionary = AssetLoader.run_extraction(found)
			if bool(res.get("ok", false)):
				AudioManager.play_menu("sel2")
				_apply_graphics_and_reload(GameState.GraphicsMode.MER_INNEBANDY)
				return
			AudioManager.play_menu("no")
			_show_graphics_error(
				"MER INNEBANDY - IMPORT MISSLYCKADES",
				"Kunde inte packa upp originalfilerna från:\n%s\n\nFel: %s" % [found, str(res.get("error", "okänt fel"))]
			)
			return
	AudioManager.play_menu("no")
	_show_graphics_error(
		"MER INNEBANDY - FILER SAKNAS",
		"Läget 'MER INNEBANDY' kräver att originalets filer från MER Innebandy (1997) är importerade och ligger rätt.\n\n"
		+ "Klicka på 'VÄLJ DATA-MAPP...' och peka ut mappen som innehåller undermapparna:\n"
		+ "- DATA (med IBKA.BIN och MENU1.COL)\n"
		+ "- DATA_MER (med MODELLER/FIELD.L3D och SOUND/0_MENY)"
	)


func _apply_graphics_and_reload(mode: GameState.GraphicsMode) -> void:
	if not GameState.set_graphics_mode(mode, true):
		return
	_refresh_settings_labels()
	if get_tree() != null and get_tree().current_scene == self:
		GameState.reopen_settings_on_menu = true
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _show_graphics_error(title_text: String, body_text: String) -> void:
	_graphics_err_title.text = title_text
	_graphics_err_body.text = body_text
	_graphics_err_overlay.visible = true
	if _graphics_err_pick_btn != null:
		_graphics_err_pick_btn.grab_focus()


func _hide_graphics_error() -> void:
	if _graphics_err_overlay != null:
		_graphics_err_overlay.visible = false
	if _btn_graphics != null:
		_btn_graphics.grab_focus()


func _on_graphics_dir_picked(path: String) -> void:
	var resolved: String = AssetExtractor.resolve_picked_data_dir(path)
	if resolved.is_empty():
		AudioManager.play_menu("no")
		var missing: PackedStringArray = AssetExtractor.validate_data_dir_detailed(path)
		var missing_bullets := ""
		for m in missing:
			missing_bullets += "\n- " + m
		_show_graphics_error(
			"MER INNEBANDY - FELAKTIG MAPP",
			"Filerna ligger inte rätt i den valda mappen:\n%s\n\nSaknade filer:%s\n\nVälj mappen som innehåller både DATA och DATA_MER." % [path, missing_bullets]
		)
		return
	var res: Dictionary = AssetLoader.run_extraction(resolved)
	if not bool(res.get("ok", false)):
		AudioManager.play_menu("no")
		_show_graphics_error(
			"MER INNEBANDY - IMPORT MISSLYCKADES",
			"Uppackning misslyckades från:\n%s\n\nFel: %s" % [resolved, str(res.get("error", "okänt fel"))]
		)
		return
	AudioManager.play_menu("sel1")
	_hide_graphics_error()
	_apply_graphics_and_reload(GameState.GraphicsMode.MER_INNEBANDY)
