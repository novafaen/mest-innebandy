extends Node

signal report_saved(report_dir: String, report_name: String)

const WINDOW_SECONDS: float = 30.0
const SAMPLE_INTERVAL: float = 0.1
const MAX_EVENTS: int = 1200
const MAX_SNAPSHOTS: int = 340
const CAPTURE_COOLDOWN: float = 1.0

var output_dir_override: String = ""
var last_report_dir: String = ""

var _snapshots: Array[Dictionary] = []
var _events: Array[Dictionary] = []
var _match_ref: WeakRef = null
var _sample_accum: float = 0.0
var _last_capture_t: float = -10.0

var _toast_layer: CanvasLayer
var _toast_panel: PanelContainer
var _toast_lbl: Label
var _toast_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_toast_ui()


func _build_toast_ui() -> void:
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = 100
	_toast_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_toast_layer)

	_toast_panel = PanelContainer.new()
	_toast_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toast_panel.offset_left = -460
	_toast_panel.offset_right = -18
	_toast_panel.offset_top = 18
	_toast_panel.offset_bottom = 66
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false

	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.05, 0.14, 0.28, 0.94)
	st.border_color = Color(1.0, 0.85, 0.15, 0.95)
	st.set_border_width_all(2)
	st.set_corner_radius_all(8)
	st.set_content_margin_all(10)
	_toast_panel.add_theme_stylebox_override("panel", st)
	_toast_layer.add_child(_toast_panel)

	_toast_lbl = Label.new()
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var small_font: Font = AssetLoader.load_font("small")
	if small_font != null:
		_toast_lbl.add_theme_font_override("font", small_font)
	_toast_lbl.add_theme_font_size_override("font_size", 14)
	_toast_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.25))
	_toast_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_toast_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_toast_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_panel.add_child(_toast_lbl)


func _show_toast(msg: String) -> void:
	if _toast_lbl == null or _toast_panel == null:
		return
	_toast_lbl.text = msg
	_toast_panel.visible = true
	_toast_timer = 3.5


func _input(event: InputEvent) -> void:
	if InputConfig.is_rebinding:
		return
	if event.is_action_pressed("report_bug"):
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.set_input_as_handled()
		if _now_sec() - _last_capture_t >= CAPTURE_COOLDOWN:
			capture_report("", false)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false

	var interval: float = SAMPLE_INTERVAL if _get_match() != null else 1.0
	_sample_accum += delta
	if _sample_accum >= interval:
		_sample_accum = 0.0
		record_snapshot_now()


func _now_sec() -> float:
	return Time.get_ticks_msec() / 1000.0


func _r2(v: float) -> float:
	return snappedf(v, 0.01)


func _get_match() -> Node:
	if _match_ref == null:
		return null
	var m: Variant = _match_ref.get_ref()
	if m != null and is_instance_valid(m):
		return m
	_match_ref = null
	return null


func register_match(match_node: Node) -> void:
	_match_ref = weakref(match_node)
	_sample_accum = 0.0
	log_event("match", "registered", {})
	record_snapshot_now()


func unregister_match(match_node: Node) -> void:
	if _get_match() == match_node:
		_match_ref = null
		log_event("match", "unregistered", {})


func log_event(category: String, action: String, details: Dictionary = {}, now_override: float = -1.0) -> void:
	var t: float = now_override if now_override >= 0.0 else _now_sec()
	_events.append({
		"t": _r2(t),
		"cat": category,
		"act": action,
		"data": details.duplicate(true),
	})
	_prune_buffers(t)


func record_snapshot_now(now_override: float = -1.0) -> Dictionary:
	var t: float = now_override if now_override >= 0.0 else _now_sec()
	var tree: SceneTree = get_tree()
	var scene_name: String = "none"
	var paused_now: bool = false
	if tree != null:
		paused_now = tree.paused
		if tree.current_scene != null:
			scene_name = tree.current_scene.name

	var snap: Dictionary = {
		"t": _r2(t),
		"scene": scene_name,
		"paused": paused_now,
	}
	var m: Node = _get_match()
	if m != null and m.has_method("get_debug_snapshot"):
		snap["match"] = m.get_debug_snapshot()

	_snapshots.append(snap)
	_prune_buffers(t)
	return snap


func _prune_buffers(now_t: float) -> void:
	var cutoff: float = _r2(now_t - WINDOW_SECONDS)
	while not _events.is_empty() and float(_events[0].get("t", 0.0)) < cutoff:
		_events.pop_front()
	while _events.size() > MAX_EVENTS:
		_events.pop_front()

	while not _snapshots.is_empty() and float(_snapshots[0].get("t", 0.0)) < cutoff:
		_snapshots.pop_front()
	while _snapshots.size() > MAX_SNAPSHOTS:
		_snapshots.pop_front()


func _resolve_reports_base_dir() -> String:
	if not output_dir_override.is_empty():
		return output_dir_override

	var res_dir: String = ProjectSettings.globalize_path("res://").rstrip("/\\")
	if not OS.has_feature("standalone") or DirAccess.dir_exists_absolute(res_dir):
		var repo_reports: String = res_dir.get_base_dir().path_join("bug_reports")
		if DirAccess.make_dir_recursive_absolute(repo_reports) == OK:
			return repo_reports

	var user_reports: String = ProjectSettings.globalize_path("user://bug_reports")
	DirAccess.make_dir_recursive_absolute(user_reports)
	return user_reports


func _make_report_name() -> String:
	var dt: Dictionary = Time.get_datetime_dict_from_system()
	return "bug-%04d-%02d-%02d-%02d-%02d-%02d" % [
		int(dt.get("year", 2026)),
		int(dt.get("month", 1)),
		int(dt.get("day", 1)),
		int(dt.get("hour", 0)),
		int(dt.get("minute", 0)),
		int(dt.get("second", 0)),
	]


func capture_report(note: String = "", force: bool = false) -> Dictionary:
	var now_t: float = _now_sec()
	if not force and (now_t - _last_capture_t) < CAPTURE_COOLDOWN:
		return {"ok": false, "reason": "cooldown"}
	_last_capture_t = now_t

	# Capture screenshot before showing the toast notification.
	var shot_img: Image = null
	if DisplayServer.get_name() != "headless":
		var vp: Viewport = get_viewport()
		if vp != null:
			var tex: ViewportTexture = vp.get_texture()
			if tex != null:
				shot_img = tex.get_image()

	var latest_snap: Dictionary = record_snapshot_now(now_t)
	var capture_t: float = float(latest_snap.get("t", _r2(now_t)))

	var base_dir: String = _resolve_reports_base_dir()
	var base_name: String = _make_report_name()
	var report_name: String = base_name
	var report_dir: String = base_dir.path_join(report_name)
	var suffix: int = 2
	while DirAccess.dir_exists_absolute(report_dir):
		report_name = "%s-%d" % [base_name, suffix]
		report_dir = base_dir.path_join(report_name)
		suffix += 1

	var mk_err: Error = DirAccess.make_dir_recursive_absolute(report_dir)
	if mk_err != OK:
		push_error("BugReporter: Could not create report directory: " + report_dir)
		return {"ok": false, "reason": "mkdir_failed", "error": mk_err}

	var has_screenshot: bool = false
	if shot_img != null:
		var shot_path: String = report_dir.path_join("screenshot.png")
		if shot_img.save_png(shot_path) == OK:
			has_screenshot = true

	var events_out: Array[Dictionary] = []
	for ev in _events:
		var copy: Dictionary = ev.duplicate(true)
		copy["rel_t"] = _r2(float(ev.get("t", capture_t)) - capture_t)
		events_out.append(copy)

	var snaps_out: Array[Dictionary] = []
	for sn in _snapshots:
		var copy: Dictionary = sn.duplicate(true)
		copy["rel_t"] = _r2(float(sn.get("t", capture_t)) - capture_t)
		snaps_out.append(copy)

	var controls_map: Dictionary = {}
	for item in InputConfig.ACTIONS:
		var action: StringName = item["action"]
		controls_map[String(action)] = InputConfig.get_action_key_label(action, false, false)

	var home_team: String = str(GameState.get_team(GameState.home_team_idx).get("name", ""))
	var away_team: String = str(GameState.get_team(GameState.away_team_idx).get("name", ""))
	var meta: Dictionary = {
		"report_name": report_name,
		"timestamp": Time.get_datetime_string_from_system(),
		"note": note,
		"window_seconds": WINDOW_SECONDS,
		"godot_version": Engine.get_version_info().get("string", ""),
		"os": OS.get_name(),
		"scene": str(latest_snap.get("scene", "none")),
		"paused": bool(latest_snap.get("paused", false)),
		"has_screenshot": has_screenshot,
		"snapshot_count": snaps_out.size(),
		"event_count": events_out.size(),
		"game_state": {
			"game_mode": GameState.GameMode.keys()[clampi(int(GameState.game_mode), 0, GameState.GameMode.size() - 1)],
			"gameplay_mode": GameState.GameplayMode.keys()[clampi(int(GameState.gameplay_mode), 0, GameState.GameplayMode.size() - 1)],
			"difficulty": GameState.Difficulty.keys()[clampi(int(GameState.difficulty), 0, GameState.Difficulty.size() - 1)],
			"ai_home_difficulty": GameState.Difficulty.keys()[clampi(int(GameState.ai_home_difficulty), 0, GameState.Difficulty.size() - 1)],
			"ai_away_difficulty": GameState.Difficulty.keys()[clampi(int(GameState.ai_away_difficulty), 0, GameState.Difficulty.size() - 1)],
			"debug_ai_overlay": GameState.debug_ai_overlay,
			"camera_view": GameState.CameraView.keys()[clampi(int(GameState.camera_view), 0, GameState.CameraView.size() - 1)],
			"commentator_mode": GameState.CommentatorMode.keys()[clampi(int(GameState.commentator_mode), 0, GameState.CommentatorMode.size() - 1)],
			"period_seconds": GameState.period_seconds,
			"home_team": home_team,
			"away_team": away_team,
			"tournament_active": GameState.tournament_active,
			"tournament_round": GameState.tournament_round,
		},
		"controls": controls_map,
	}

	var payload: Dictionary = {
		"meta": meta,
		"events": events_out,
		"snapshots": snaps_out,
	}

	var json_file := FileAccess.open(report_dir.path_join("report.json"), FileAccess.WRITE)
	if json_file != null:
		json_file.store_string(JSON.stringify(payload, "\t"))
		json_file.close()

	var summary_txt: String = _build_summary_text(meta, latest_snap, events_out)
	var sum_file := FileAccess.open(report_dir.path_join("summary.txt"), FileAccess.WRITE)
	if sum_file != null:
		sum_file.store_string(summary_txt)
		sum_file.close()

	last_report_dir = report_dir
	_show_toast("BUGGRAPPORT SPARAD: " + report_name.to_upper())
	report_saved.emit(report_dir, report_name)

	return {
		"ok": true,
		"dir": report_dir,
		"name": report_name,
		"has_screenshot": has_screenshot,
		"events": events_out.size(),
		"snapshots": snaps_out.size(),
	}


func _build_summary_text(meta: Dictionary, latest_snap: Dictionary, events_out: Array[Dictionary]) -> String:
	var lines: Array[String] = []
	var gs: Dictionary = meta.get("game_state", {})
	lines.append("=== MEST INNEBANDY BUGGRAPPORT ===")
	lines.append("Rapport: %s" % str(meta.get("report_name", "")))
	lines.append("Tidpunkt: %s" % str(meta.get("timestamp", "")))
	if not str(meta.get("note", "")).is_empty():
		lines.append("Notering: %s" % str(meta.get("note", "")))
	lines.append("Scen: %s | Pausad: %s | Skärmdump: %s" % [
		str(meta.get("scene", "")),
		str(meta.get("paused", false)),
		"JA (screenshot.png)" if bool(meta.get("has_screenshot", false)) else "NEJ",
	])
	lines.append("Läge: %s | Nivå: %s | Kamera: %s | Periodtid: %ss" % [
		str(gs.get("game_mode", "")),
		str(gs.get("difficulty", "")),
		str(gs.get("camera_view", "")),
		str(gs.get("period_seconds", 60)),
	])
	lines.append("Lag: %s vs %s (Turnering: %s, runda %s)" % [
		str(gs.get("home_team", "")),
		str(gs.get("away_team", "")),
		str(gs.get("tournament_active", false)),
		str(gs.get("tournament_round", 0)),
	])
	lines.append("Buffert: %d snapshots, %d händelser (senaste %.0f s)" % [
		int(meta.get("snapshot_count", 0)),
		int(meta.get("event_count", 0)),
		float(meta.get("window_seconds", WINDOW_SECONDS)),
	])
	lines.append("")

	if latest_snap.has("match"):
		var m: Dictionary = latest_snap["match"]
		lines.append("--- AKTUELL MATCHSTATUS ---")
		lines.append("Fas: %s (timer=%.2fs) | Period %d%s | Klocka: %.1fs | Poäng: %d - %d" % [
			str(m.get("phase", "")),
			float(m.get("phase_timer", 0.0)),
			int(m.get("period", 1)),
			" (SUDDEN DEATH)" if bool(m.get("sudden_death", false)) else "",
			float(m.get("clock", 0.0)),
			int(m.get("home_score", 0)),
			int(m.get("away_score", 0)),
		])
		lines.append("P1: ctrl=%s input=%s charge=%.2f (%s) | P2: ctrl=%s input=%s charge=%.2f (%s)" % [
			str(m.get("p1_ctrl", "-")),
			str(m.get("p1_input", [])),
			float(m.get("p1_charge", 0.0)),
			"LADDAR" if bool(m.get("p1_charging", false)) else "ej",
			str(m.get("p2_ctrl", "-")),
			str(m.get("p2_input", [])),
			float(m.get("p2_charge", 0.0)),
			"LADDAR" if bool(m.get("p2_charging", false)) else "ej",
		])
		var ball: Dictionary = m.get("ball", {})
		lines.append("Boll: pos=%s vel=%s owner=%s last_team=%s cooldown=%.2f shot=%s locked=%s" % [
			str(ball.get("pos", [])),
			str(ball.get("vel", [])),
			str(ball.get("owner", "none")),
			str(ball.get("last_touch_team", -1)),
			float(ball.get("pickup_cooldown", 0.0)),
			str(ball.get("is_shot_in_flight", false)),
			str(ball.get("goal_locked", false)),
		])

		var keepers: Dictionary = m.get("keepers", {})
		for kside in ["home", "away"]:
			if keepers.has(kside):
				var kd: Dictionary = keepers[kside]
				lines.append("Målvakt (%s): %s %s pos=%s ai=%s target_x=%.2f has_ball=%s pose_t=%.2f hold_t=%.2f" % [
					kside,
					str(kd.get("id", "")),
					str(kd.get("name", "")),
					str(kd.get("pos", [])),
					str(kd.get("ai_state", "")),
					float(kd.get("target_x", 0.0)),
					str(kd.get("has_ball", false)),
					float(kd.get("save_pose_t", 0.0)),
					float(kd.get("hold_t", 0.0)),
				])

		lines.append("Utespelare:")
		var players: Array = m.get("players", [])
		for p in players:
			var pd: Dictionary = p
			var timers_txt: String = ""
			var timers: Dictionary = pd.get("timers", {})
			if not timers.is_empty():
				timers_txt = " timers=" + str(timers)
			lines.append("  %-5s %-16s [%-2s] pos=%-16s vel=%-16s ai=%-14s target=%s%s" % [
				str(pd.get("id", "")),
				str(pd.get("name", "")),
				str(pd.get("ctrl", "AI")),
				str(pd.get("pos", [])),
				str(pd.get("vel", [])),
				str(pd.get("ai_state", "")),
				str(pd.get("ai_target", [])),
				timers_txt,
			])
		lines.append("")

	lines.append("--- HÄNDELSELOGG (SENASTE 30 SEKUNDERNA) ---")
	if events_out.is_empty():
		lines.append("(Inga händelser loggade)")
	else:
		for ev in events_out:
			var rel_t: float = float(ev.get("rel_t", 0.0))
			var cat: String = str(ev.get("cat", "")).to_upper()
			var act: String = str(ev.get("act", ""))
			var data: Dictionary = ev.get("data", {})
			var kv: Array[String] = []
			for k in data.keys():
				kv.append("%s=%s" % [str(k), str(data[k])])
			var detail_str: String = (" | " + " ".join(kv)) if not kv.is_empty() else ""
			lines.append("[%7.2fs] [%-6s] %s%s" % [rel_t, cat, act, detail_str])

	return "\n".join(lines) + "\n"
