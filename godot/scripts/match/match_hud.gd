class_name MatchHUD
extends CanvasLayer

signal pause_resume
signal pause_toggle_camera
signal pause_cycle_difficulty
signal pause_toggle_gameplay_mode
signal pause_toggle_debug
signal pause_cycle_home_ai_diff
signal pause_cycle_away_ai_diff
signal pause_cycle_sim_speed
signal pause_restart
signal pause_quit
signal period_break_continue
signal match_end_continue

var _font_big: Font
var _font_small: Font

var _score_lbl: Label
var _period_lbl: Label
var _clock_lbl: Label
var _home_name_lbl: Label
var _away_name_lbl: Label
var _home_logo: TextureRect
var _away_logo: TextureRect

var _p1_player_lbl: Label
var _p1_charge_bar: ProgressBar
var _p2_box: Control
var _p2_player_lbl: Label
var _p2_charge_bar: ProgressBar
var _hint_lbl: Label

var _banner_panel: PanelContainer
var _banner_title: Label
var _banner_sub: Label
var _banner_continue_btn: Button
var _domare_rect: TextureRect
var _domare_tex: Texture2D

var _pause_overlay: Control
var _pause_menu_box: Control
var _pause_cam_btn: Button
var _pause_diff_btn: Button
var _pause_mode_btn: Button
var _pause_debug_btn: Button
var _pause_home_ai_btn: Button
var _pause_away_ai_btn: Button
var _pause_speed_btn: Button
var _pause_controls_btn: Button
var _pause_resume_btn: Button
var _pause_controls_wrap: PanelContainer
var _controls_panel: ControlsPanel
var _ai_debug_overlay: AIDebugOverlay
var _is_ai_vs_ai: bool = false
var _sim_speed_cached: float = 1.0

var _end_overlay: Control
var _end_title_lbl: Label
var _end_score_lbl: Label
var _end_continue_btn: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font_big = AssetLoader.load_font("inneband")
	_font_small = AssetLoader.load_font("small")
	_domare_tex = AssetLoader.load_texture("ui/domare_alpha.png")
	_build_hud()
	_refresh_control_hints()
	if not InputConfig.bindings_changed.is_connected(_refresh_control_hints):
		InputConfig.bindings_changed.connect(_refresh_control_hints)


func _exit_tree() -> void:
	if InputConfig.bindings_changed.is_connected(_refresh_control_hints):
		InputConfig.bindings_changed.disconnect(_refresh_control_hints)


func _unhandled_input(event: InputEvent) -> void:
	if _pause_overlay != null and _pause_overlay.visible and (_pause_controls_wrap == null or not _pause_controls_wrap.visible):
		if event.is_action_pressed("pause_game") or event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			pause_resume.emit()


func _make_lbl(text: String, big: bool, sz: int, col: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font_big if big else _font_small)
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l


func _build_hud() -> void:
	# Top Scorebar
	var top_bar := PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_left = 18
	top_bar.offset_right = -18
	top_bar.offset_top = 12
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.09, 0.20, 0.86)
	st.border_color = Color(0.35, 0.60, 0.95, 0.9)
	st.set_border_width_all(2)
	st.set_corner_radius_all(8)
	st.set_content_margin_all(8)
	top_bar.add_theme_stylebox_override("panel", st)
	add_child(top_bar)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 14)
	top_bar.add_child(hbox)

	_home_logo = TextureRect.new()
	_home_logo.custom_minimum_size = Vector2(36, 42)
	_home_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_home_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hbox.add_child(_home_logo)

	_home_name_lbl = _make_lbl("HEMMA", true, 22, Color(1.0, 0.9, 0.25))
	_home_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(_home_name_lbl)

	var center_vb := VBoxContainer.new()
	center_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(center_vb)

	_score_lbl = _make_lbl("0 - 0", true, 30, Color.WHITE)
	_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_vb.add_child(_score_lbl)

	var clock_hb := HBoxContainer.new()
	clock_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	clock_hb.add_theme_constant_override("separation", 12)
	center_vb.add_child(clock_hb)

	_period_lbl = _make_lbl("PERIOD 1", false, 14, Color(0.75, 0.88, 1.0))
	_clock_lbl = _make_lbl("01:00", false, 14, Color(0.95, 0.95, 0.65))
	clock_hb.add_child(_period_lbl)
	clock_hb.add_child(_clock_lbl)

	_away_name_lbl = _make_lbl("BORTA", true, 22, Color(0.85, 0.92, 1.0))
	_away_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_away_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(_away_name_lbl)

	_away_logo = TextureRect.new()
	_away_logo.custom_minimum_size = Vector2(36, 42)
	_away_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_away_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hbox.add_child(_away_logo)

	# Bottom player status bar
	var bot_bar := HBoxContainer.new()
	bot_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_bar.offset_left = 18
	bot_bar.offset_right = -18
	bot_bar.offset_top = -64
	bot_bar.offset_bottom = -12
	bot_bar.add_theme_constant_override("separation", 18)
	add_child(bot_bar)

	var p1_panel := PanelContainer.new()
	p1_panel.add_theme_stylebox_override("panel", st)
	p1_panel.custom_minimum_size = Vector2(330, 0)
	bot_bar.add_child(p1_panel)
	var p1_vb := VBoxContainer.new()
	p1_panel.add_child(p1_vb)
	_p1_player_lbl = _make_lbl("P1: #10 SPELARE", false, 14, Color(1.0, 0.9, 0.25))
	_p1_charge_bar = ProgressBar.new()
	_p1_charge_bar.max_value = 1.0
	_p1_charge_bar.value = 0.0
	_p1_charge_bar.show_percentage = false
	_p1_charge_bar.custom_minimum_size = Vector2(0, 10)
	p1_vb.add_child(_p1_player_lbl)
	p1_vb.add_child(_p1_charge_bar)

	_hint_lbl = _make_lbl("", false, 11, Color(0.88, 0.94, 1.0))
	_hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bot_bar.add_child(_hint_lbl)

	_p2_box = PanelContainer.new()
	_p2_box.add_theme_stylebox_override("panel", st)
	_p2_box.custom_minimum_size = Vector2(300, 0)
	bot_bar.add_child(_p2_box)
	var p2_vb := VBoxContainer.new()
	_p2_box.add_child(p2_vb)
	_p2_player_lbl = _make_lbl("P2: #10 SPELARE", false, 14, Color(0.65, 0.88, 1.0))
	_p2_charge_bar = ProgressBar.new()
	_p2_charge_bar.max_value = 1.0
	_p2_charge_bar.value = 0.0
	_p2_charge_bar.show_percentage = false
	_p2_charge_bar.custom_minimum_size = Vector2(0, 10)
	p2_vb.add_child(_p2_player_lbl)
	p2_vb.add_child(_p2_charge_bar)

	# Center Banner (Goal / Faceoff / Period)
	_banner_panel = PanelContainer.new()
	_banner_panel.set_anchors_preset(Control.PRESET_CENTER)
	_banner_panel.custom_minimum_size = Vector2(560, 120)
	_banner_panel.offset_left = -280
	_banner_panel.offset_right = 280
	_banner_panel.offset_top = -140
	_banner_panel.offset_bottom = -20
	var bst := StyleBoxFlat.new()
	bst.bg_color = Color(0.05, 0.12, 0.28, 0.92)
	bst.border_color = Color(1.0, 0.85, 0.15)
	bst.set_border_width_all(3)
	bst.set_corner_radius_all(12)
	bst.set_content_margin_all(14)
	_banner_panel.add_theme_stylebox_override("panel", bst)
	_banner_panel.visible = false
	add_child(_banner_panel)

	# AI Debug Overlay (rendered beneath center banner & pause overlay)
	_ai_debug_overlay = AIDebugOverlay.new()
	_ai_debug_overlay.visible = GameState.debug_ai_overlay
	add_child(_ai_debug_overlay)
	move_child(_ai_debug_overlay, _banner_panel.get_index())

	var bhb := HBoxContainer.new()
	bhb.alignment = BoxContainer.ALIGNMENT_CENTER
	bhb.add_theme_constant_override("separation", 16)
	_banner_panel.add_child(bhb)

	_domare_rect = TextureRect.new()
	_domare_rect.custom_minimum_size = Vector2(72, 86)
	_domare_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_domare_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bhb.add_child(_domare_rect)

	var bvb := VBoxContainer.new()
	bvb.alignment = BoxContainer.ALIGNMENT_CENTER
	bvb.add_theme_constant_override("separation", 8)
	bhb.add_child(bvb)

	_banner_title = _make_lbl("MÅÅÅL!", true, 36, Color(1.0, 0.90, 0.18))
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub = _make_lbl("", false, 18, Color.WHITE)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_continue_btn = _make_pause_btn("NÄSTA PERIOD", func() -> void: period_break_continue.emit())
	_banner_continue_btn.custom_minimum_size = Vector2(300, 40)
	_banner_continue_btn.visible = false
	bvb.add_child(_banner_title)
	bvb.add_child(_banner_sub)
	bvb.add_child(_banner_continue_btn)

	# Pause Overlay
	_pause_overlay = ColorRect.new()
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.color = Color(0, 0, 0, 0.65)
	_pause_overlay.visible = false
	_pause_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause_overlay)

	var pc := CenterContainer.new()
	pc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.add_child(pc)
	_pause_menu_box = pc
	var pvb := VBoxContainer.new()
	pvb.add_theme_constant_override("separation", 8)
	pc.add_child(pvb)
	var p_lbl := _make_lbl("PAUS", true, 36, Color(1.0, 0.88, 0.15))
	p_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pvb.add_child(p_lbl)

	_pause_resume_btn = _make_pause_btn("FORTSÄTT MATCHEN", func() -> void: pause_resume.emit())
	_pause_cam_btn = _make_pause_btn("KAMERA", func() -> void: pause_toggle_camera.emit())
	_pause_diff_btn = _make_pause_btn("SVÅRIGHETSGRAD", func() -> void: pause_cycle_difficulty.emit())
	_pause_mode_btn = _make_pause_btn("SPELKÄNSLA", func() -> void: pause_toggle_gameplay_mode.emit())
	_pause_debug_btn = _make_pause_btn("AI DEBUG-VY", func() -> void: pause_toggle_debug.emit())
	_pause_home_ai_btn = _make_pause_btn("HEMMA AI", func() -> void: pause_cycle_home_ai_diff.emit())
	_pause_away_ai_btn = _make_pause_btn("BORTA AI", func() -> void: pause_cycle_away_ai_diff.emit())
	_pause_speed_btn = _make_pause_btn("HASTIGHET", func() -> void: pause_cycle_sim_speed.emit())
	_pause_controls_btn = _make_pause_btn("KONTROLLER", func() -> void:
		AudioManager.play_menu("sel1")
		_pause_menu_box.visible = false
		_pause_controls_wrap.visible = true
		_controls_panel.open_panel()
	)
	var restart_btn := _make_pause_btn("STARTA OM MATCH", func() -> void: pause_restart.emit())
	var quit_btn := _make_pause_btn("TILL HUVUDMENYN", func() -> void: pause_quit.emit())
	for b in [_pause_resume_btn, _pause_cam_btn, _pause_diff_btn, _pause_mode_btn, _pause_debug_btn, _pause_home_ai_btn, _pause_away_ai_btn, _pause_speed_btn, _pause_controls_btn, restart_btn, quit_btn]:
		pvb.add_child(b)

	_pause_controls_wrap = PanelContainer.new()
	_pause_controls_wrap.set_anchors_preset(Control.PRESET_CENTER)
	_pause_controls_wrap.offset_left = -480
	_pause_controls_wrap.offset_right = 480
	_pause_controls_wrap.offset_top = -300
	_pause_controls_wrap.offset_bottom = 300
	var cst := StyleBoxFlat.new()
	cst.bg_color = Color(0.03, 0.07, 0.16, 0.96)
	cst.border_color = Color(0.35, 0.60, 0.95, 0.95)
	cst.set_border_width_all(2)
	cst.set_corner_radius_all(12)
	cst.set_content_margin_all(18)
	_pause_controls_wrap.add_theme_stylebox_override("panel", cst)
	_pause_controls_wrap.visible = false
	_pause_overlay.add_child(_pause_controls_wrap)

	_controls_panel = ControlsPanel.new()
	_controls_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_controls_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_controls_panel.back_requested.connect(func() -> void:
		AudioManager.play_menu("no")
		_pause_controls_wrap.visible = false
		_pause_menu_box.visible = true
		_pause_controls_btn.grab_focus()
	)
	_pause_controls_wrap.add_child(_controls_panel)

	# End of Match Overlay
	_end_overlay = ColorRect.new()
	_end_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_overlay.color = Color(0.02, 0.05, 0.14, 0.78)
	_end_overlay.visible = false
	_end_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_end_overlay)

	var ec := CenterContainer.new()
	ec.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_overlay.add_child(ec)
	var evb := VBoxContainer.new()
	evb.add_theme_constant_override("separation", 18)
	ec.add_child(evb)

	_end_title_lbl = _make_lbl("MATCHEN SLUT!", true, 40, Color(1.0, 0.90, 0.15))
	_end_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_score_lbl = _make_lbl("", true, 28, Color.WHITE)
	_end_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_continue_btn = _make_pause_btn("FORTSÄTT", func() -> void: match_end_continue.emit())
	evb.add_child(_end_title_lbl)
	evb.add_child(_end_score_lbl)
	evb.add_child(_end_continue_btn)


func _make_pause_btn(txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(380, 42)
	b.add_theme_font_override("font", _font_big)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(cb)
	return b


func set_teams(home_team: Dictionary, away_team: Dictionary, two_player: bool, is_ai_vs_ai: bool = false) -> void:
	_is_ai_vs_ai = is_ai_vs_ai
	_home_name_lbl.text = str(home_team.get("name", "HEMMA"))
	_away_name_lbl.text = str(away_team.get("name", "BORTA"))
	var hl: String = str(home_team.get("logo", ""))
	var al: String = str(away_team.get("logo", ""))
	if AssetLoader.asset_exists(hl):
		_home_logo.texture = AssetLoader.load_texture(hl)
	if AssetLoader.asset_exists(al):
		_away_logo.texture = AssetLoader.load_texture(al)
	_p2_box.visible = two_player or is_ai_vs_ai
	if is_ai_vs_ai:
		update_player_bars(null, 0.0, null, 0.0)
	_refresh_control_hints()


func update_score_clock(h_score: int, a_score: int, period: int, sudden_death: bool, time_left: float) -> void:
	_score_lbl.text = "%d - %d" % [h_score, a_score]
	_period_lbl.text = "SUDDEN DEATH!" if sudden_death else "PERIOD %d" % period
	var secs: int = maxi(0, int(ceilf(time_left)))
	_clock_lbl.text = "%02d:%02d" % [secs / 60, secs % 60]


func update_player_bars(p1: Node, p1_charge: float, p2: Node, p2_charge: float) -> void:
	var short_d := ["NYB", "NOR", "PRO"]
	if p1 != null:
		var suffix1: String = " (MV)" if p1 is Goalkeeper else ""
		if _is_ai_vs_ai:
			var h_tag: String = short_d[clampi(int(GameState.ai_home_difficulty), 0, 2)]
			_p1_player_lbl.text = "AI1 (%s): #%d %s%s" % [h_tag, p1.jersey_number, p1.player_name, suffix1]
		else:
			_p1_player_lbl.text = "P1: #%d %s%s" % [p1.jersey_number, p1.player_name, suffix1]
	elif _is_ai_vs_ai:
		_p1_player_lbl.text = "AI1 (%s): -" % short_d[clampi(int(GameState.ai_home_difficulty), 0, 2)]
	_p1_charge_bar.value = p1_charge
	if p2 != null:
		var suffix2: String = " (MV)" if p2 is Goalkeeper else ""
		if _is_ai_vs_ai:
			var a_tag: String = short_d[clampi(int(GameState.ai_away_difficulty), 0, 2)]
			_p2_player_lbl.text = "AI2 (%s): #%d %s%s" % [a_tag, p2.jersey_number, p2.player_name, suffix2]
		else:
			_p2_player_lbl.text = "P2: #%d %s%s" % [p2.jersey_number, p2.player_name, suffix2]
	elif _is_ai_vs_ai:
		_p2_player_lbl.text = "AI2 (%s): -" % short_d[clampi(int(GameState.ai_away_difficulty), 0, 2)]
	_p2_charge_bar.value = p2_charge


func update_ai_debug(
	cam: Camera3D,
	ball: FloorballBall,
	home_players: Array[FieldPlayer],
	away_players: Array[FieldPlayer],
	home_keeper: Goalkeeper,
	away_keeper: Goalkeeper,
	stats: Dictionary
) -> void:
	if _ai_debug_overlay == null:
		return
	_ai_debug_overlay.visible = GameState.debug_ai_overlay
	if GameState.debug_ai_overlay:
		_ai_debug_overlay.update_debug_data(cam, ball, home_players, away_players, home_keeper, away_keeper, stats)


func show_banner(title: String, sub: String, domare_frame: int = -1, show_continue_btn: bool = false, continue_label: String = "NÄSTA PERIOD") -> void:
	_banner_title.text = title
	_banner_sub.text = sub
	_banner_continue_btn.visible = show_continue_btn
	if show_continue_btn:
		_banner_continue_btn.text = continue_label
		_banner_panel.offset_top = 110
		_banner_panel.offset_bottom = 265
		_banner_continue_btn.grab_focus()
	else:
		_banner_panel.offset_top = -140
		_banner_panel.offset_bottom = -20
	if domare_frame >= 0 and _domare_tex != null:
		var atlas := AtlasTexture.new()
		atlas.atlas = _domare_tex
		atlas.region = Rect2(clampi(domare_frame, 0, 4) * 72, 0, 72, 86)
		_domare_rect.texture = atlas
		_domare_rect.visible = true
	else:
		_domare_rect.visible = false
	_banner_panel.visible = true


func hide_banner() -> void:
	_banner_panel.visible = false
	if _banner_continue_btn != null:
		_banner_continue_btn.visible = false


func set_paused(paused: bool) -> void:
	if _controls_panel != null:
		_controls_panel.cancel_listening()
	if _pause_controls_wrap != null:
		_pause_controls_wrap.visible = false
	if _pause_menu_box != null:
		_pause_menu_box.visible = true
	_pause_overlay.visible = paused
	if paused:
		refresh_pause_labels()
		_pause_resume_btn.grab_focus()


func _refresh_control_hints() -> void:
	if _hint_lbl == null:
		return
	if _is_ai_vs_ai:
		_hint_lbl.text = "%s: DEBUG-VY  -  %s: HASTIGHET  -  %s: KAMERA  -  %s: PAUS" % [
			InputConfig.get_action_key_label(&"p1_pass", true, true),
			InputConfig.get_action_key_label(&"p1_shoot", true, true),
			InputConfig.get_action_key_label(&"toggle_camera", true, true),
			InputConfig.get_action_key_label(&"pause_game", true, true),
		]
	else:
		_hint_lbl.text = "%s: PASSA/BYT  -  %s: SKJUT/TACKLA  -  %s: KAMERA  -  %s: PAUS" % [
			InputConfig.get_action_key_label(&"p1_pass", true, true),
			InputConfig.get_action_key_label(&"p1_shoot", true, true),
			InputConfig.get_action_key_label(&"toggle_camera", true, true),
			InputConfig.get_action_key_label(&"pause_game", true, true),
		]


func refresh_pause_labels(sim_speed: float = -1.0) -> void:
	if sim_speed > 0.0:
		_sim_speed_cached = sim_speed
	_pause_cam_btn.text = "KAMERA: " + ("SIDOVY" if GameState.camera_view == GameState.CameraView.WIDTH else "LÄNGDVY")
	var d_names := ["NYBÖRJARE", "NORMAL", "ELITSERIEN"]
	_pause_diff_btn.text = "NIVÅ: " + d_names[clampi(int(GameState.difficulty), 0, 2)]
	_pause_mode_btn.text = "SPELKÄNSLA: " + ("CLASSIC (1997)" if GameState.is_classic_mode() else "ENHANCED")
	_pause_debug_btn.text = "AI DEBUG-VY: " + ("PÅ" if GameState.debug_ai_overlay else "AV")
	_pause_debug_btn.visible = GameState.debug_mode_enabled
	_pause_diff_btn.visible = not _is_ai_vs_ai
	_pause_home_ai_btn.visible = _is_ai_vs_ai
	_pause_away_ai_btn.visible = _is_ai_vs_ai
	_pause_speed_btn.visible = _is_ai_vs_ai
	if _is_ai_vs_ai:
		_pause_home_ai_btn.text = "HEMMA AI: " + d_names[clampi(int(GameState.ai_home_difficulty), 0, 2)]
		_pause_away_ai_btn.text = "BORTA AI: " + d_names[clampi(int(GameState.ai_away_difficulty), 0, 2)]
		_pause_speed_btn.text = "HASTIGHET: %dX" % int(_sim_speed_cached)


func show_match_end(title: String, score_line: String) -> void:
	_end_title_lbl.text = title
	_end_score_lbl.text = score_line
	_end_overlay.visible = true
	_end_continue_btn.grab_focus()
