extends Control

var _font_big: Font
var _font_small: Font
var _status_lbl: Label
var _action_btn: Button
var _qf_box: VBoxContainer
var _sf_box: VBoxContainer
var _f_box: VBoxContainer


func _ready() -> void:
	_font_big = AssetLoader.load_font("inneband")
	_font_small = AssetLoader.load_font("small")
	_build_ui()
	_refresh_bracket()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		AudioManager.play_menu("no")
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _make_label(text: String, big: bool = false, size_px: int = 18, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font_big if big else _font_small)
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l


func _build_ui() -> void:
	var bg := TextureRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.texture = AssetLoader.load_texture("ui/playoff.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(bg)

	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.05, 0.12, 0.45)
	add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 44)
	margin.add_theme_constant_override("margin_right", 44)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	margin.add_child(vb)

	var title := _make_label("SM-SLUTSPEL", true, 36, Color(1.0, 0.88, 0.15))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	_status_lbl = _make_label("", false, 18, Color(0.88, 0.96, 1.0))
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_status_lbl)

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 24)
	vb.add_child(cols)

	_qf_box = _make_round_col("KVARTFINALER", cols)
	_sf_box = _make_round_col("SEMIFINALER", cols)
	_f_box = _make_round_col("SM-FINAL", cols)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 20)
	vb.add_child(btns)

	var back_btn := Button.new()
	back_btn.text = "HUVUDMENY"
	back_btn.custom_minimum_size = Vector2(220, 48)
	back_btn.add_theme_font_override("font", _font_big)
	back_btn.add_theme_font_size_override("font_size", 22)
	back_btn.pressed.connect(func() -> void:
		AudioManager.play_menu("no")
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
	)
	btns.add_child(back_btn)

	_action_btn = Button.new()
	_action_btn.text = "SPELA MATCH!"
	_action_btn.custom_minimum_size = Vector2(320, 48)
	_action_btn.add_theme_font_override("font", _font_big)
	_action_btn.add_theme_font_size_override("font_size", 22)
	_action_btn.pressed.connect(_on_action_pressed)
	btns.add_child(_action_btn)
	_action_btn.grab_focus()


func _make_round_col(title: String, parent: Control) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 14)
	parent.add_child(vb)
	var h := _make_label(title, true, 22, Color(1.0, 0.9, 0.25))
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(h)
	return vb


func _add_match_box(parent: VBoxContainer, m: Dictionary) -> void:
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	var h_idx: int = int(m.get("home", -1))
	var a_idx: int = int(m.get("away", -1))
	var is_player: bool = (h_idx == GameState.tournament_player_team or a_idx == GameState.tournament_player_team)
	st.bg_color = Color(0.10, 0.22, 0.42, 0.92) if is_player else Color(0.05, 0.10, 0.20, 0.85)
	st.border_color = Color(1.0, 0.85, 0.15) if is_player else Color(0.35, 0.55, 0.85)
	st.set_border_width_all(2)
	st.set_corner_radius_all(8)
	st.set_content_margin_all(10)
	p.add_theme_stylebox_override("panel", st)
	parent.add_child(p)

	var h_name: String = str(GameState.get_team(h_idx).get("name", "???")) if h_idx >= 0 else "TBD"
	var a_name: String = str(GameState.get_team(a_idx).get("name", "???")) if a_idx >= 0 else "TBD"
	var hs: int = int(m.get("h_score", -1))
	var as_: int = int(m.get("a_score", -1))
	var txt: String = "%s\n%s" % [h_name, a_name] if hs < 0 else "%s  %d\n%s  %d" % [h_name, hs, a_name, as_]
	var lbl := _make_label(txt, false, 15, Color(1.0, 0.95, 0.6) if is_player else Color.WHITE)
	p.add_child(lbl)


func _refresh_bracket() -> void:
	for m in GameState.bracket_qf:
		_add_match_box(_qf_box, m)
	for m in GameState.bracket_sf:
		_add_match_box(_sf_box, m)
	_add_match_box(_f_box, GameState.bracket_final)

	if GameState.tournament_champion == GameState.tournament_player_team and GameState.tournament_round == 3:
		var pname: String = str(GameState.get_team(GameState.tournament_player_team).get("name", ""))
		_status_lbl.text = "GRATTIS! %s ÄR SVENSKA MÄSTARE!" % pname
		_action_btn.text = "TILLBAKA TILL MENYN"
	elif GameState.tournament_eliminated:
		_status_lbl.text = "UTSLAGEN UR SLUTSPELET  -  BÄTTRE LYCKA NÄSTA SÄSONG!"
		_action_btn.text = "NY TURNERING"
	else:
		var rname: String = ["KVARTFINAL", "SEMIFINAL", "SM-FINAL"][clampi(GameState.tournament_round, 0, 2)]
		var hn: String = str(GameState.get_team(GameState.home_team_idx).get("name", ""))
		var an: String = str(GameState.get_team(GameState.away_team_idx).get("name", ""))
		_status_lbl.text = "NÄSTA MATCH (%s):  %s  -  %s" % [rname, hn, an]
		_action_btn.text = "SPELA " + rname + "!"


func _on_action_pressed() -> void:
	AudioManager.play_menu("sel1")
	if GameState.tournament_champion == GameState.tournament_player_team and GameState.tournament_round == 3:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
		return
	if GameState.tournament_eliminated:
		GameState.start_new_tournament(GameState.tournament_player_team)
		get_tree().change_scene_to_file("res://scenes/playoff_screen.tscn")
		return
	if GameState.prepare_next_tournament_match():
		get_tree().change_scene_to_file("res://scenes/match.tscn")
