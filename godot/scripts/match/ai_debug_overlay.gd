class_name AIDebugOverlay
extends Control

var _font_small: Font
var _telemetry_panel: PanelContainer
var _telemetry_lbl: Label

var _camera: Camera3D
var _ball: FloorballBall
var _home_players: Array[FieldPlayer] = []
var _away_players: Array[FieldPlayer] = []
var _home_keeper: Goalkeeper
var _away_keeper: Goalkeeper
var _stats: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font_small = AssetLoader.load_font("small")
	_build_telemetry_panel()


func _build_telemetry_panel() -> void:
	_telemetry_panel = PanelContainer.new()
	_telemetry_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_telemetry_panel.offset_left = 18
	_telemetry_panel.offset_top = 86
	_telemetry_panel.custom_minimum_size = Vector2(360, 0)

	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.03, 0.07, 0.16, 0.82)
	st.border_color = Color(0.35, 0.72, 0.98, 0.88)
	st.set_border_width_all(2)
	st.set_corner_radius_all(8)
	st.set_content_margin_all(10)
	_telemetry_panel.add_theme_stylebox_override("panel", st)
	add_child(_telemetry_panel)

	_telemetry_lbl = Label.new()
	_telemetry_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _font_small != null:
		_telemetry_lbl.add_theme_font_override("font", _font_small)
	_telemetry_lbl.add_theme_font_size_override("font_size", 11)
	_telemetry_lbl.add_theme_color_override("font_color", Color(0.92, 0.97, 1.0))
	_telemetry_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_telemetry_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_telemetry_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_telemetry_panel.add_child(_telemetry_lbl)


func update_debug_data(
	cam: Camera3D,
	ball: FloorballBall,
	home_players: Array[FieldPlayer],
	away_players: Array[FieldPlayer],
	home_keeper: Goalkeeper,
	away_keeper: Goalkeeper,
	stats: Dictionary
) -> void:
	_camera = cam
	_ball = ball
	_home_players = home_players
	_away_players = away_players
	_home_keeper = home_keeper
	_away_keeper = away_keeper
	_stats = stats
	_refresh_telemetry_text()
	queue_redraw()


func _refresh_telemetry_text() -> void:
	if _telemetry_lbl == null:
		return
	var is_ai_vs_ai: bool = bool(_stats.get("is_ai_vs_ai", false))
	var sim_speed: int = int(_stats.get("sim_speed", 1))
	var h_diff: String = str(_stats.get("home_diff", ""))
	var a_diff: String = str(_stats.get("away_diff", ""))
	var shots: Array = _stats.get("shots", [0, 0])
	var saves: Array = _stats.get("saves", [0, 0])
	var steals: Array = _stats.get("steals", [0, 0])
	var passes: Array = _stats.get("passes", [0, 0])
	var owner_txt: String = str(_stats.get("ball_owner", "LOS"))
	var h_chaser: String = str(_stats.get("home_chaser", "-"))
	var a_chaser: String = str(_stats.get("away_chaser", "-"))

	var hdr: String = "AI DEBUG-VY  -  HASTIGHET: %dX" % sim_speed if is_ai_vs_ai else "AI DEBUG-VY"
	_telemetry_lbl.text = (
		"%s\n"
		+ "HEMMA: %s  VS  BORTA: %s\n"
		+ "SKOTT: H %d - %d B   RÄDDN: H %d - %d B\n"
		+ "BRYTN: H %d - %d B   PASS:  H %d - %d B\n"
		+ "BOLL: %s   JAGAR: %s / %s"
	) % [
		hdr,
		h_diff,
		a_diff,
		int(shots[0]), int(shots[1]),
		int(saves[0]), int(saves[1]),
		int(steals[0]), int(steals[1]),
		int(passes[0]), int(passes[1]),
		owner_txt,
		h_chaser,
		a_chaser,
	]


func _state_color(state: String, side: int) -> Color:
	match state:
		"CHASE_BALL", "CHASE_TACKLE":
			return Color(1.0, 0.42, 0.18, 0.92)
		"CARRY_DRIVE", "CARRY_SHOOT", "CARRY_PASS":
			return Color(1.0, 0.88, 0.18, 0.95)
		"BACKOFF_CREASE", "WAIT_OUTLET":
			return Color(0.25, 0.92, 0.96, 0.92)
		"HUMAN_P1", "HUMAN_P2":
			return Color(0.45, 1.0, 0.45, 0.92)
		_:
			return Color(0.55, 0.78, 1.0, 0.48) if side == 0 else Color(0.95, 0.95, 0.98, 0.45)


func _short_state(state: String) -> String:
	match state:
		"CHASE_BALL":
			return "CHASE"
		"CHASE_TACKLE":
			return "TACKLE"
		"CARRY_DRIVE":
			return "DRIVE"
		"CARRY_SHOOT":
			return "SHOOT"
		"CARRY_PASS":
			return "PASS"
		"BACKOFF_CREASE":
			return "BACKOFF"
		"WAIT_OUTLET":
			return "WAIT"
		"SUPPORT_HOLD":
			return "HOLD"
		"SUPPORT_MOVE":
			return "MOVE"
		"HUMAN_P1":
			return "P1"
		"HUMAN_P2":
			return "P2"
		"SAVE_REBOUND", "SAVE_CATCH":
			return "SAVE"
		"HUMAN_HOLD":
			return "HUMAN"
		"HOLDING":
			return "HOLD"
		"ANTICIPATE":
			return "ANTICIP"
		"TRACK":
			return "TRACK"
		_:
			return state.replace("_", " ")


func _project_point(world_pos: Vector3) -> Variant:
	if _camera == null or not is_instance_valid(_camera) or _camera.get_viewport() == null:
		return null
	if _camera.is_position_behind(world_pos):
		return null
	return _camera.unproject_position(world_pos)


func _draw_tag(screen_pos: Vector2, text: String, col: Color) -> void:
	if _font_small == null or text.is_empty():
		return
	var fsize: int = 11
	var sz: Vector2 = _font_small.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var pad := Vector2(5, 2)
	var rect := Rect2(screen_pos - Vector2(sz.x * 0.5 + pad.x, sz.y + pad.y), sz + pad * 2.0)
	draw_rect(rect, Color(0.02, 0.05, 0.12, 0.78), true)
	draw_rect(rect, Color(col.r, col.g, col.b, 0.85), false, 1.0)
	draw_string(_font_small, Vector2(rect.position.x + pad.x, rect.position.y + sz.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


func _draw() -> void:
	if not visible or _camera == null or not is_instance_valid(_camera) or _camera.get_viewport() == null:
		return

	# Field players: AI target lines & state tags
	for fp in _home_players + _away_players:
		if fp == null or not is_instance_valid(fp):
			continue
		var col: Color = _state_color(fp.ai_state, fp.team_side)
		if fp.ai_state != "HUMAN_P1" and fp.ai_state != "HUMAN_P2":
			if fp.position.distance_to(fp.ai_target) > 0.35:
				var p0: Variant = _project_point(fp.position + Vector3(0.0, 0.1, 0.0))
				var p1: Variant = _project_point(fp.ai_target + Vector3(0.0, 0.1, 0.0))
				if p0 != null and p1 != null:
					draw_line(p0, p1, col, 2.0, true)
					draw_circle(p1, 4.0, col)
		var head_p: Variant = _project_point(fp.position + Vector3(0.0, 2.35, 0.0))
		if head_p != null:
			_draw_tag(head_p, _short_state(fp.ai_state), col)

	# Goalkeepers: crease target & state tag
	for gk in [_home_keeper, _away_keeper]:
		if gk == null or not is_instance_valid(gk):
			continue
		var gk_col := Color(0.35, 0.95, 0.95, 0.92)
		var target_w := Vector3(gk.ai_target_x, 0.05, gk.position.z)
		var gp: Variant = _project_point(target_w)
		if gp != null:
			draw_circle(gp, 5.0, gk_col)
		var gk_head: Variant = _project_point(gk.position + Vector3(0.0, 2.35, 0.0))
		if gk_head != null:
			_draw_tag(gk_head, _short_state(gk.ai_state), gk_col)

	# Ball velocity vector
	if _ball != null and is_instance_valid(_ball) and _ball.vel.length() > 1.0:
		var b0: Variant = _project_point(_ball.position + Vector3(0.0, 0.05, 0.0))
		var b1: Variant = _project_point(_ball.position + _ball.vel * 0.22 + Vector3(0.0, 0.05, 0.0))
		if b0 != null and b1 != null:
			draw_line(b0, b1, Color(1.0, 0.95, 0.2, 0.95), 2.5, true)
			draw_circle(b1, 3.5, Color(1.0, 0.95, 0.2, 0.95))
