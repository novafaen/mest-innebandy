extends Node
## End-to-end verification: asserts core game state and captures screenshots of
## menu, match (both camera views), a physics goal and the playoff bracket.
##
## Runs in Mest (standalone) graphics mode always, and additionally in Mer mode
## when extracted original assets are available. Exits with code 1 on any failure.
##
## Usage (from repo root):
##   Godot_console.exe --path godot res://tests/verify_game.tscn [-- --out=<dir>]
## Screenshots default to user://verify/<mode>/. Headless runs skip screenshots.

const DEFAULT_OUT_DIR := "user://verify"
const EXPECTED_TEAMS := 12
const EXPECTED_MER_AUDIO := 41

var _out_root: String = DEFAULT_OUT_DIR
var _out_dir: String = DEFAULT_OUT_DIR
var _failures: int = 0
var _can_capture: bool = true


func _ready() -> void:
	_out_root = _parse_out_dir()
	_can_capture = DisplayServer.get_name() != "headless"
	if not _can_capture:
		print("INFO: headless display - screenshots skipped")
	await get_tree().process_frame

	var original_mode: GameState.GraphicsMode = GameState.graphics_mode

	await _run_mode(GameState.GraphicsMode.MEST_INNEBANDY, "mest")

	AssetLoader.refresh_root()
	if AssetLoader.is_ready():
		await _run_mode(GameState.GraphicsMode.MER_INNEBANDY, "mer")
	else:
		print("SKIP: Mer mode (no extracted original assets found)")

	GameState.set_graphics_mode(original_mode, false)

	await _run_classic_checks()

	if _failures == 0:
		print("VERIFICATION COMPLETE: all checks passed")
	else:
		print("VERIFICATION FAILED: %d check(s) failed" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _parse_out_dir() -> String:
	for a in OS.get_cmdline_user_args():
		var arg: String = str(a)
		if arg.begins_with("--out="):
			var p: String = arg.substr("--out=".length()).strip_edges()
			if not p.is_empty():
				return p
	return DEFAULT_OUT_DIR


func _assert(cond: bool, msg: String) -> void:
	if cond:
		print("OK: " + msg)
	else:
		_failures += 1
		push_error("ASSERT FAILED: " + msg)


func _save_shot(filename: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not _can_capture:
		return
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		push_warning("Could not capture screenshot " + filename)
		return
	var path: String = _out_dir.path_join(filename)
	var err: Error = img.save_png(path)
	if err == OK:
		print("Saved screenshot: " + ProjectSettings.globalize_path(path))
	else:
		push_warning("Failed to save screenshot %s (error %d)" % [path, err])


func _wait_seconds(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _run_mode(mode: GameState.GraphicsMode, label: String) -> void:
	print("=== Graphics mode: %s ===" % label)
	_out_dir = _out_root.path_join(label)
	if _can_capture:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))

	var switched: bool = GameState.set_graphics_mode(mode, false)
	_assert(switched, "[%s] Switched graphics mode" % label)
	if not switched:
		return
	await _run_verification(label, mode == GameState.GraphicsMode.MER_INNEBANDY)


func _run_verification(label: String, expect_original_audio: bool) -> void:
	_assert(GameState.teams.size() == EXPECTED_TEAMS,
		"[%s] Loaded %d teams (got %d)" % [label, EXPECTED_TEAMS, GameState.teams.size()])
	if expect_original_audio:
		var audio_count: int = AudioManager.get_loaded_count()
		_assert(audio_count == EXPECTED_MER_AUDIO,
			"[%s] Loaded %d audio streams (got %d)" % [label, EXPECTED_MER_AUDIO, audio_count])

	# Check all team kits build cleanly
	for t in GameState.teams:
		var kit: Dictionary = t["kit"]
		var pm: Dictionary = ModelLibrary.get_kit_meshes_player(kit)
		var km: Dictionary = ModelLibrary.get_kit_meshes_keeper(kit)
		_assert(pm.has("still_upper") and km.has("gk1_upper"),
			"[%s] Kit meshes built for %s" % [label, str(t["name"])])

	# 1. Main menu
	var menu_scene: PackedScene = load("res://scenes/main_menu.tscn")
	var menu: Control = menu_scene.instantiate()
	get_tree().root.add_child(menu)
	await _save_shot("menu_capture.png")

	# 2. Team select page
	menu._show_page(menu.Page.TEAM_SELECT)
	await _save_shot("team_select_capture.png")
	menu.queue_free()
	await get_tree().process_frame

	# 3. Match in WIDTH view (teams 11 vs 10)
	GameState.home_team_idx = 11
	GameState.away_team_idx = 10
	GameState.camera_view = GameState.CameraView.WIDTH
	var match_scene: PackedScene = load("res://scenes/match.tscn")
	var match_node: Node3D = match_scene.instantiate()
	get_tree().root.add_child(match_node)
	# A parse error in the match script leaves a bare Node3D; fail loudly instead of
	# silently skipping every match check.
	var script_ok: bool = match_node.has_method("_logic_step")
	_assert(script_ok, "match script loaded")
	if not script_ok:
		print("VERIFICATION FAILED: match script did not load")
		get_tree().quit(1)
		return

	# Let faceoff finish and run a few physics frames
	match_node._phase_timer = 0.05
	await _wait_seconds(0.4)
	await _save_shot("match_width_capture.png")

	# 4. Match in LENGTH view
	GameState.camera_view = GameState.CameraView.LENGTH
	match_node._snap_camera()
	await _wait_seconds(0.1)
	await _save_shot("match_length_capture.png")

	# 5. Real physics shot -> goal detection
	GameState.camera_view = GameState.CameraView.WIDTH
	match_node._snap_camera()
	match_node._away_keeper.position.x = 0.68
	match_node._ball.owner_player = null
	match_node._ball.position = Vector3(0.0, 0.2, 14.5)
	match_node._ball.release_with_velocity(Vector3(0.0, 0.8, 22.0), match_node._home_players[2], true)
	# Game logic runs in _process(delta), so wait in real time, not frames
	# (headless frames are far shorter than 1/60 s).
	var deadline: int = Time.get_ticks_msec() + 1500
	# Classic counts the goal only when the celebration ends (0x40BAD3), so a pending goal counts.
	var scored_home: Callable = func() -> int:
		return match_node._home_score + (1 if match_node._pending_goal_team == 0 else 0)
	while scored_home.call() < 1 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_assert(scored_home.call() == 1,
		"[%s] Real physics shot scored goal (home_score=%d)" % [label, scored_home.call()])
	_assert(match_node._phase == match_node.MatchPhase.GOAL_CELEBRATION,
		"[%s] Entered GOAL_CELEBRATION phase" % label)
	await _wait_seconds(0.2)
	await _save_shot("goal_capture.png")
	# The net catches the ball: it must still be inside the cage a second later.
	await _wait_seconds(1.0)
	var bp: Vector3 = match_node._ball.position
	_assert(bp.z > 16.4 and bp.z < 17.25 and absf(bp.x) < 0.85,
		"[%s] ball stays in the net after the goal (%s)" % [label, bp])
	# Backswing (0x415CC7): a held button swaps only the upper body to shotmed/shothigh.
	var bs: FieldPlayer = match_node._home_players[0]
	bs.celebrate_timer = 0.0
	bs.shot_anim_timer = 0.0
	bs.classic_backswing_hold = 0.3
	bs._update_animation(0.0)
	var bs_med: bool = bs._upper_mi.mesh == bs._meshes.get("shotmed_upper")
	bs.classic_backswing_hold = 0.8
	bs._update_animation(0.0)
	var bs_high: bool = bs._upper_mi.mesh == bs._meshes.get("shothigh_upper")
	var bs_legs: bool = bs._lower_mi.mesh != bs._meshes.get("shothigh_lower")
	bs.classic_backswing_hold = -1.0
	bs._update_animation(0.0)
	var bs_off: bool = bs._upper_mi.mesh != bs._meshes.get("shothigh_upper")
	_assert(bs_med and bs_high and bs_legs and bs_off,
		"[%s] backswing frames (med %s, high %s, legs %s, off %s)" % [label, bs_med, bs_high, bs_legs, bs_off])
	match_node.queue_free()
	await get_tree().process_frame

	# 6. Playoff bracket
	GameState.start_new_tournament(11)
	var playoff_scene: PackedScene = load("res://scenes/playoff_screen.tscn")
	var playoff: Control = playoff_scene.instantiate()
	get_tree().root.add_child(playoff)
	await _save_shot("playoff_capture.png")
	playoff.queue_free()
	GameState.tournament_active = false
	await get_tree().process_frame


## Classic (1997) rules: formula checks against values read from Floorball.exe, ball physics
## stepped synchronously (independent of frame timing), and a short Classic AI-vs-AI match.
func _run_classic_checks() -> void:
	print("=== Gameplay mode: classic ===")
	_out_dir = _out_root.path_join("classic")
	if _can_capture:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	var fs: Vector3 = ClassicRules.faceoff_spot(Vector3(2.0, 0.0, 19.0))
	_assert(is_equal_approx(fs.distance_to(Vector3(0.0, 0.0, 16.5)), 5.5) and absf(fs.x) <= 8.5,
		"[classic] faceoff spot clamped and 5.5 m from goal (%s)" % str(fs))
	var prev_gameplay: GameState.GameplayMode = GameState.gameplay_mode
	var prev_game_mode: GameState.GameMode = GameState.game_mode
	GameState.gameplay_mode = GameState.GameplayMode.CLASSIC

	# Formulas (expected values computed by hand from the disassembly)
	var st: Array = [0.75, 0.75, 0.75, 0.75, 0.75, 0.75]
	_assert(is_equal_approx(ClassicRules.run_speed(st, false), 7.5) and is_equal_approx(ClassicRules.run_speed(st, true), 6.0),
		"[classic] run speed stat5*10 / *8 with ball")
	_assert(is_equal_approx(ClassicRules.shot_speed(st, 0.0), (0.28 + 0.25 * 0.75) * 19.6), "[classic] tap shot speed")
	_assert(is_equal_approx(ClassicRules.shot_speed(st, 5.0), 19.6), "[classic] shot speed capped at 19.6")
	_assert(is_equal_approx(ClassicRules.pass_speed(st, 0.0), (0.55 + 0.2 * 0.75) * 19.6), "[classic] tap pass speed")
	var cpu_easy: Array = ClassicRules.effective_stats([0.8, 0.8, 0.8, 0.8, 0.8, 0.8], true, false, 0)
	_assert(is_equal_approx(cpu_easy[3], 0.8 * 0.30) and is_equal_approx(cpu_easy[5], 0.8 * 0.70),
		"[classic] CPU easy stat scaling (stat3 x0.30, stat5 x0.70)")
	_assert(ClassicRules.effective_stats([0.8, 0.8, 0.8, 0.8, 0.8, 0.8], false, true, 2)[0] == ClassicRules.HUMAN_TEAM_STAT,
		"[classic] human team vs CPU gets flat 0.75")
	var st8: Array = [0.8, 0.8, 0.8, 0.8, 0.8, 0.8]
	_assert(is_equal_approx(ClassicRules.acceleration(st8), 32.0), "[classic] acceleration stat4 * 40 m/s^2")
	_assert(is_equal_approx(ClassicRules.keeper_wanted_vx(st8, 1.0), 1.44)
		and is_equal_approx(ClassicRules.keeper_wanted_vx(st8, -0.07), -1.12)
		and ClassicRules.keeper_wanted_vx(st8, 0.03) == 0.0, "[classic] keeper shuffle speed bands")
	# Keeper reaction (0x40F002): stat3 > ~0.78 reads the latest snapshot, lower the one
	# before; target = 0.74 * cos(angle keeper -> ball) (0x40F1D4).
	_assert(ClassicRules.keeper_uses_latest_snapshot([0, 0, 0, 0.9, 0, 0])
		and not ClassicRules.keeper_uses_latest_snapshot([0, 0, 0, 0.7, 0, 0])
		and is_equal_approx(ClassicRules.keeper_target_from_angle(0.0), 0.74)
		and absf(ClassicRules.keeper_target_from_angle(PI * 0.5)) < 0.001
		and is_equal_approx(ClassicRules.KEEPER_SNAPSHOT_PERIOD, 0.1),
		"[classic] keeper reaction snapshot and target")
	var av_out: Array = []
	var av_f: float = ClassicRules.apply_avoidance(Vector3.ZERO, Vector3(0.0, 0.0, 5.0), [Vector3(0.0, 0.0, 0.5)], av_out)
	_assert(is_equal_approx(av_f, 0.5) and absf(av_out[0].length() - 5.0) < 0.001 and av_out[0].z < 0.0,
		"[classic] head-on avoidance turns 95 deg and halves the step")
	var no_opp: Array = ClassicRules.build_threat_table(Vector3.ZERO, [])
	var opp_node := Node3D.new()
	opp_node.position = Vector3(0.0, 0.0, 5.0)
	var one_opp: Array = ClassicRules.build_threat_table(Vector3.ZERO, [opp_node])
	opp_node.free()
	_assert(ClassicRules.sector_of(Vector3.ZERO, Vector3(0.0, 0.0, 10.0)) == 8
		and ClassicRules.pass_lane_open(no_opp, 8, 0) and not ClassicRules.pass_lane_open(one_opp, 8, 0)
		and ClassicRules.pass_lane_open(no_opp, ClassicRules.sector_of(Vector3.ZERO, Vector3(0.0, 0.0, -10.0)), 1),
		"[classic] threat table: forward lane open, blocked by opponent at 5 m (%.3f)" % float(one_opp[8]))
	_assert(ClassicRules.dribble_sector(one_opp, 8, false) != 8 and ClassicRules.dribble_sector(no_opp, 8, false) == 8,
		"[classic] dribble deviates around a blocked goal sector")
	_assert(ClassicRules.floor_bounce_vy(-2.0) > 1.39 and ClassicRules.floor_bounce_vy(-0.8) == 0.0,
		"[classic] floor bounce -0.7 then stop below 0.6")

	GameState.game_mode = GameState.GameMode.AI_VS_AI
	var match_scene: PackedScene = load("res://scenes/match.tscn")
	var match_node: Node3D = match_scene.instantiate()
	get_tree().root.add_child(match_node)
	await get_tree().process_frame
	var ball: FloorballBall = match_node._ball
	match_node._phase = match_node.MatchPhase.GOAL_CELEBRATION  # freeze the AI while stepping by hand
	match_node._phase_timer = 999.0

	# Rolling ball must come to a full stop (linear 0.56 m/s^2 friction, 0x412693).
	ball.owner_player = null
	ball.position = Vector3(0.0, 0.0, 0.0)
	ball.release_with_velocity(Vector3(0.0, 0.0, 6.0), null, false)
	for _i in range(900):
		ball.step_physics(1.0 / 60.0)
	_assert(Vector2(ball.vel.x, ball.vel.z).length() == 0.0, "[classic] rolling ball stops (friction)")

	# Ceiling at original y = 1.0 (0x411DE2).
	ball.position = Vector3(0.0, 0.6, 0.0)
	ball.release_with_velocity(Vector3(0.0, 5.0, 1.0), null, false)
	var max_y: float = 0.0
	for _i in range(120):
		ball.step_physics(1.0 / 60.0)
		max_y = maxf(max_y, ball.position.y)
	_assert(max_y <= ClassicRules.BALL_CEILING_Y + 0.0001, "[classic] ball height capped (max %.3f)" % max_y)

	# Boards: plain 20 x 40 rectangle on the ball centre, clamp + vx * -0.7 (0x411F68).
	ball.position = Vector3(9.95, 0.0, 5.0)
	ball.release_with_velocity(Vector3(6.0, 0.0, 0.0), null, false)
	for _i in range(4):
		ball.step_physics(1.0 / 60.0)
	_assert(ball.position.x <= 10.0 and ball.vel.x < 0.0, "[classic] side board bounce at x=10")
	# -z end: any ball above y=0.7 goes out of play (0x41203A, no random roll).
	var outs: Array = []
	var on_out := func(pos: Vector3) -> void: outs.append(pos)
	ball.ball_out_of_play.connect(on_out)
	ball.position = Vector3(0.0, 0.8, -19.95)
	ball.release_with_velocity(Vector3(0.0, 0.0, -8.0), null, false)
	ball.step_physics(1.0 / 60.0)
	ball.ball_out_of_play.disconnect(on_out)
	_assert(outs.size() == 1, "[classic] high ball over the -z end board goes out of play")
	# Goal: crossing z=16.5 just inside the 0.74 post scores, just outside does not.
	var goals: Array = []
	var on_goal := func(team: int, _top: bool) -> void: goals.append(team)
	ball.goal_scored.connect(on_goal)
	for x in [0.70, 0.78]:
		ball.goal_locked = false
		ball.position = Vector3(x, 0.0, 16.4)
		ball.release_with_velocity(Vector3(0.0, 0.0, 12.0), null, true)
		for _i in range(3):
			ball.step_physics(1.0 / 60.0)
	ball.goal_scored.disconnect(on_goal)
	ball.goal_locked = false
	_assert(goals == [0], "[classic] goal between posts at x=0.70, miss at x=0.78 (got %s)" % str(goals))

	# Goal cage walls (0x4124F5): a ball hit at the back of the net from behind is mirrored
	# back out with vz * -0.1 and never ends up inside the cage.
	ball.goal_locked = false
	ball.position = Vector3(0.2, 0.0, 17.3)
	ball.release_with_velocity(Vector3(0.0, 0.0, -12.0), null, false)
	var cage_inside: bool = false
	for _i in range(12):
		ball.step_physics(1.0 / 60.0)
		if absf(ball.position.z) < ClassicRules.GOAL_BACK_Z and absf(ball.position.z) > ClassicRules.GOAL_LINE_Z and absf(ball.position.x) < ClassicRules.POST_X:
			cage_inside = true
	_assert(not cage_inside and ball.vel.z > 0.0 and ball.vel.z < 1.5 and ball.position.z > ClassicRules.GOAL_BACK_Z,
		"[classic] shot at the back of the net bounces off (vz %.2f, z %.2f)" % [ball.vel.z, ball.position.z])

	# Reception K (0x411606): an own-team pass is easy to take (K 1.5), an opponent pass hard
	# (K 4); nobody takes his own team's shot within 0.25 s (0x4116FA).
	var own_ok: int = 0
	var opp_ok: int = 0
	for _i in range(400):
		if ClassicRules.field_player_receives(0.45, ClassicRules.ACTION_PASS, true, 1.0):
			own_ok += 1
		if ClassicRules.field_player_receives(0.45, ClassicRules.ACTION_PASS, false, 1.0):
			opp_ok += 1
	_assert(own_ok > 120 and opp_ok < 20 and ClassicRules.own_shot_too_fresh(0.1, ClassicRules.ACTION_SHOT, true)
		and not ClassicRules.own_shot_too_fresh(0.3, ClassicRules.ACTION_SHOT, true),
		"[classic] own pass easier to take than opponent pass (%d vs %d of 400)" % [own_ok, opp_ok])

	# Swerve (0x4126E5): a fast high ball turns towards +z of +x; a slow or low one does not.
	ball.goal_locked = false
	ball.position = Vector3(0.0, 0.5, 0.0)
	ball.release_with_velocity(Vector3(20.0, 0.0, 0.0), null, false)
	ball.step_physics(0.1)
	var swerved: float = ball.vel.z
	ball.position = Vector3(0.0, 0.0, 0.0)
	ball.release_with_velocity(Vector3(20.0, 0.0, 0.0), null, false)
	ball.step_physics(0.1)
	_assert(swerved > 0.0 and absf(ball.vel.z) < 0.0001,
		"[classic] fast high ball swerves (vz %.3f), rolling ball does not" % swerved)

	# Carried ball (0x411CD8): 0.75 m out at heading + 55 deg; walking it over the goal line
	# scores (the goal test also runs for a carried ball, 0x411E38).
	var carrier: FieldPlayer = match_node._home_players[1]
	carrier.facing_dir = Vector3(0.0, 0.0, 1.0)
	carrier.position = Vector3(0.0, 0.0, 0.0)
	ball.owner_player = carrier
	ball.step_physics(1.0 / 60.0)
	var off: Vector3 = ball.position - carrier.position
	var want: Vector3 = Vector3(cos(deg_to_rad(145.0)), 0.0, sin(deg_to_rad(145.0))) * 0.75
	_assert(off.distance_to(want) < 0.01, "[classic] carried ball 0.75 m at heading + 55 deg (%s)" % off)
	var carried_goals: Array = []
	var on_carried_goal := func(team: int, _top: bool) -> void: carried_goals.append(team)
	ball.goal_scored.connect(on_carried_goal)
	carrier.position = Vector3(0.6, 0.0, 15.7)
	ball.step_physics(1.0 / 60.0)
	carrier.position = Vector3(0.6, 0.0, 16.2)
	ball.step_physics(1.0 / 60.0)
	ball.goal_scored.disconnect(on_carried_goal)
	_assert(carried_goals == [0] and ball.owner_player == null,
		"[classic] ball carried over the goal line scores (%s)" % [carried_goals])
	ball.goal_locked = false

	# Reception flag 0x451908: a player in reach rolls every other simulation call.
	var roller := Node.new()
	ball.mark_reception_rolled(roller)
	var blocked_now: bool = not ball.can_roll_reception(roller)
	ball.step_physics(1.0 / 60.0)
	var blocked_next: bool = not ball.can_roll_reception(roller)
	ball.step_physics(1.0 / 60.0)
	var free_after: bool = ball.can_roll_reception(roller)
	ball.mark_reception_rolled(roller)
	ball.clear_reception(roller)
	_assert(blocked_now and blocked_next and free_after and ball.can_roll_reception(roller),
		"[classic] reception re-roll every other call, cleared out of reach")
	roller.free()

	# Short live AI-vs-AI match: ball speed must never exceed the 19.6 m/s cap.
	match_node._setup_faceoff(false)
	match_node._phase_timer = 0.05
	var max_spd: float = 0.0
	var moved: bool = false
	var deadline: int = Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if ball.owner_player == null:
			max_spd = maxf(max_spd, Vector2(ball.vel.x, ball.vel.z).length())
		if ball.position.length() > 2.0:
			moved = true
	_assert(moved, "[classic] AI moved the ball")
	_assert(max_spd <= ClassicRules.MAX_BALL_SPEED + 0.01, "[classic] ball speed within cap (max %.2f)" % max_spd)
	_assert(match_node._home_keeper.classic_stats.size() == 6, "[classic] effective stats assigned")

	# Centre faceoff duel: CPU reacts in (1.3 - stat3) * (0.5..1.3) s, the winner sends the
	# ball back towards his own goal at 7.84..10.78 m/s.
	match_node._setup_faceoff(false)
	match_node._phase_timer = 0.05
	var won: bool = false
	var fo_deadline: int = Time.get_ticks_msec() + 12000
	var duel_seen: bool = false
	while Time.get_ticks_msec() < fo_deadline:
		await get_tree().process_frame
		duel_seen = duel_seen or match_node._duel_active
		if duel_seen and match_node._phase == match_node.MatchPhase.PLAYING:
			won = true
			break
	var fo_spd: float = Vector2(ball.vel.x, ball.vel.z).length()
	var winner: int = ball.last_touch_team
	var back_ok: bool = (winner == 0 and ball.vel.z < 0.0) or (winner == 1 and ball.vel.z > 0.0)
	_assert(won and back_ok and fo_spd > 7.0 and fo_spd < 10.8,
		"[classic] faceoff duel won, ball back to own half (team %d, %.2f m/s)" % [winner, fo_spd])

	# Free hit to the away team (0x40F343, 0x411B4E): the ball is placed at 1.4 s, the away
	# team's selected player walks to it and picks it up; opponents keep their distance.
	match_node._phase = match_node.MatchPhase.PLAYING
	match_node._classic_begin_dead_ball(Vector3(3.0, 0.0, 5.0), 1)
	var fh_ready_t: float = -1.0
	var min_opp: float = 99.0
	var fh_start: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - fh_start < 9000:
		await get_tree().process_frame
		if match_node._dead_placed:
			for hp in match_node._home_players:
				min_opp = minf(min_opp, Vector2(hp.position.x - 3.0, hp.position.z - 5.0).length())
		if match_node._dead_ready:
			fh_ready_t = (Time.get_ticks_msec() - fh_start) / 1000.0
			break
	var taker: Node = ball.owner_player
	_assert(fh_ready_t >= ClassicRules.FACEOFF_DELAY and taker is FieldPlayer and taker.team_side == 1,
		"[classic] free hit: away player walked to the ball (%.2f s, min opponent %.2f m)" % [fh_ready_t, min_opp])
	# The CPU taker must play the ball (forced after 6.5 s) and the dead ball must end.
	var fh_end: int = Time.get_ticks_msec()
	while match_node._dead_ball and Time.get_ticks_msec() - fh_end < 9000:
		await get_tree().process_frame
	_assert(not match_node._dead_ball, "[classic] free hit taken, play resumed")

	# Centre faceoff after a goal: both centres walk in, the duel starts after >= 4 s.
	match_node._classic_begin_dead_ball(Vector3.ZERO, -1)
	var duel_t: float = -1.0
	var cf_start: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - cf_start < 12000:
		await get_tree().process_frame
		if match_node._duel_active:
			duel_t = (Time.get_ticks_msec() - cf_start) / 1000.0
			break
	_assert(duel_t >= ClassicRules.CENTRE_FACEOFF_WAIT - 0.1,
		"[classic] centre faceoff: centres walked in, duel at %.2f s" % duel_t)
	var cf_end: int = Time.get_ticks_msec()
	while match_node._phase != match_node.MatchPhase.PLAYING and Time.get_ticks_msec() - cf_end < 4000:
		await get_tree().process_frame

	# CPU keeper with the ball throws to an open teammate, at the latest after 5 s.
	match_node._phase = match_node.MatchPhase.PLAYING
	var gk: Goalkeeper = match_node._home_keeper
	ball.owner_player = gk
	ball.vel = Vector3.ZERO
	gk._classic_hold_t = 0.0
	var thrown_t: float = -1.0
	var gk_start: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - gk_start < 6500:
		await get_tree().process_frame
		if ball.owner_player != gk:
			thrown_t = (Time.get_ticks_msec() - gk_start) / 1000.0
			break
	_assert(thrown_t >= 0.0 and thrown_t <= 5.6, "[classic] keeper outlet within 5 s (%.2f s)" % thrown_t)
	await _save_shot("classic_match.png")
	match_node.queue_free()
	await get_tree().process_frame

	# Tackle threshold drops to 0 while the carrier's team holds pass/shoot (0x40E4FF); stick
	# dead zone 20 %, full speed above 70 % (0x40DBB7).
	var t_stats: Array = [0.5, 0.5, 0.6, 0.5, 0.5, 0.5]
	var conn_hold: int = 0
	var conn_free: int = 0
	for _i in range(200):
		if ClassicRules.tackle_connects(t_stats, 0.1, true, true):
			conn_hold += 1
		if ClassicRules.tackle_connects(t_stats, 0.1, true, false):
			conn_free += 1
	_assert(conn_hold >= 198 and conn_free == 0 and ClassicRules.stick_speed_fraction(0.15) == 0.0
		and ClassicRules.stick_speed_fraction(0.5) == 0.5 and ClassicRules.stick_speed_fraction(0.75) == 1.0,
		"[classic] tackle vs holding carrier (%d/200 vs %d/200) and stick dead zone" % [conn_hold, conn_free])

	# Tackle win (0x40E60F..0x40E68E): a CPU team never wins a human's ball outright, a human
	# vs human wins with rand*1.5 < stat2, anyone vs a CPU carrier with rand < stat2.
	var w_cpu_vs_hum: int = 0
	var w_hum_vs_hum: int = 0
	var w_vs_cpu: int = 0
	for _i in range(600):
		if ClassicRules.tackle_steals(t_stats, true, false):
			w_cpu_vs_hum += 1
		if ClassicRules.tackle_steals(t_stats, false, false):
			w_hum_vs_hum += 1
		if ClassicRules.tackle_steals(t_stats, false, true):
			w_vs_cpu += 1
	_assert(w_cpu_vs_hum == 0 and w_hum_vs_hum > 180 and w_hum_vs_hum < 300 and w_vs_cpu > 300,
		"[classic] tackle win rule (cpu vs human %d, human vs human %d, vs cpu %d of 600)" % [w_cpu_vs_hum, w_hum_vs_hum, w_vs_cpu])

	# Pass receiver (0x40EB15): least heading deviation among safe lanes; a blocked lane is
	# skipped; held pass leads a running receiver (0x40ED1E).
	var pr_a := Node3D.new()
	var pr_b := Node3D.new()
	pr_a.position = Vector3(5.0, 0.0, 1.0)   # 11 deg off a +x heading
	pr_b.position = Vector3(0.0, 0.0, 5.0)   # 90 deg off
	var safe: Array = []
	safe.resize(ClassicRules.SECTORS)
	safe.fill(0.0)
	var r_pick: Node3D = ClassicRules.pass_receiver(Vector3.ZERO, 0.0, [pr_b, pr_a], safe, null)
	var blocked: Array = safe.duplicate()
	blocked[ClassicRules.sector_of(Vector3.ZERO, pr_a.position)] = 1.0
	var r_pick2: Node3D = ClassicRules.pass_receiver(Vector3.ZERO, 0.0, [pr_b, pr_a], blocked, null)
	var lead_h: float = ClassicRules.pass_lead_heading(0.0, Vector3(0.0, 0.0, 8.0), 10.0, 15.0)
	_assert(r_pick == pr_a and r_pick2 == pr_b and lead_h > 0.0 and is_equal_approx(lead_h, PI * 0.5 * 0.04 * 8.0 * 1.0 / (1.0 + 15.0 / 19.6)),
		"[classic] pass receiver by heading/risk and lead (%.3f rad)" % lead_h)
	pr_a.free()
	pr_b.free()

	# Off-ball formation 0 (0x43D2D0 / 0x40FCE8): ball at centre, nobody owning -> t = 0.5.
	var f_t: float = ClassicRules.formation_t(0.0, 0, -1, false)
	var f0: Vector3 = ClassicRules.formation_target(0, 1, 0, f_t, 0.0)
	var f1: Vector3 = ClassicRules.formation_target(0, 1, 1, f_t, 5.0)
	var f_own: float = ClassicRules.formation_t(0.0, 1, 1, false)
	_assert(is_equal_approx(f_t, 0.5) and f0.is_equal_approx(Vector3(-5.5, 0.0, -6.0))
		and f1.is_equal_approx(Vector3(6.2, 0.0, 6.0)) and is_equal_approx(f_own, 0.75)
		and is_equal_approx(ClassicRules.offball_speed_factor(0.9), 0.6),
		"[classic] formation spots and off-ball speed (%s, %s, t_own %.2f)" % [f0, f1, f_own])

	# Human pass fires on release with the held time (0x40D9A0); control stays on the passer.
	GameState.game_mode = GameState.GameMode.FRIENDLY_1P
	var m1: Node3D = match_scene.instantiate()
	get_tree().root.add_child(m1)
	await get_tree().process_frame
	m1._phase = m1.MatchPhase.PLAYING
	var passer: FieldPlayer = m1._p1_ctrl
	var b1: FloorballBall = m1._ball
	b1.owner_player = passer
	b1.last_touch_team = 0
	var ev := InputEventAction.new()
	ev.action = "p1_pass"
	ev.pressed = true
	m1._unhandled_input(ev)
	await _wait_seconds(0.4)
	var ev_up := InputEventAction.new()
	ev_up.action = "p1_pass"
	ev_up.pressed = false
	m1._unhandled_input(ev_up)
	var p_spd: float = Vector2(b1.vel.x, b1.vel.z).length()
	var lo: float = ClassicRules.pass_speed(passer.classic_stats, 0.35)
	var hi: float = ClassicRules.pass_speed(passer.classic_stats, 0.6)
	_assert(b1.owner_player == null and p_spd > lo - 0.5 and p_spd < hi + 0.5 and m1._p1_ctrl == passer,
		"[classic] human pass on release uses hold time (%.2f m/s, %.2f..%.2f)" % [p_spd, lo, hi])
	m1.queue_free()
	await get_tree().process_frame

	# One-timer (0x40E0F7 / 0x40ECA5 / 0x411B5D): hold pass, tap shoot, release pass -> the
	# team timer runs; a teammate receiving within 1 s shoots at once.
	var m3: Node3D = match_scene.instantiate()
	get_tree().root.add_child(m3)
	await get_tree().process_frame
	m3._phase = m3.MatchPhase.PLAYING
	m3._dead_ball = false
	var ot_passer: FieldPlayer = m3._p1_ctrl
	var ot_ball: FloorballBall = m3._ball
	ot_ball.owner_player = ot_passer
	ot_ball.last_touch_team = 0
	for spec in [["p1_pass", true], ["p1_shoot", true], ["p1_shoot", false], ["p1_pass", false]]:
		var e := InputEventAction.new()
		e.action = spec[0]
		e.pressed = spec[1]
		m3._unhandled_input(e)
	# Checked before any logic step runs: otherwise the pass's own receiver may already have
	# taken it and fired the one-timer, which clears the timer.
	var timer_started: bool = m3._one_timer_t[0] > 0.0 and ot_ball.owner_player == null
	# Hand the loose ball to a teammate through the normal reception path.
	var ot_mate: FieldPlayer = m3._home_players[0] if m3._home_players[0] != ot_passer else m3._home_players[1]
	ot_mate.position = Vector3(0.0, 0.0, 5.0)
	ot_mate.facing_dir = Vector3(0.0, 0.0, 1.0)
	ot_ball.position = ot_mate.get_stick_ball_pos()
	ot_ball.vel = Vector3.ZERO
	ot_ball.flight_time = 0.5
	ot_ball.last_touch_player = ot_passer
	ot_ball.last_action = ClassicRules.ACTION_PASS
	var shot_fired: bool = false
	for _i in range(60):
		ot_ball.reception_rolled.clear()
		m3._check_loose_ball_pickup()
		if ot_ball.last_touch_player == ot_mate and ot_ball.owner_player == null and ot_ball.is_shot_in_flight:
			shot_fired = true
			break
		if ot_ball.owner_player != null:
			break
	_assert(timer_started and shot_fired,
		"[classic] one-timer: armed pass starts the timer (%s), receiver shoots at once (%s)" % [timer_started, shot_fired])
	m3.queue_free()
	await get_tree().process_frame

	# Human centre faceoff: while the restart is not ready the CPU walks the human's selected
	# player in too (0x40D86A -> 0x40E13B), so the duel starts without touching anything.
	var m2: Node3D = match_scene.instantiate()
	get_tree().root.add_child(m2)
	await _wait_seconds(ClassicRules.FACEOFF_DELAY + 0.3)
	var banner_off: bool = not m2._hud._banner_panel.visible
	var hd_start: int = Time.get_ticks_msec()
	while not m2._duel_active and Time.get_ticks_msec() - hd_start < 8000:
		await get_tree().process_frame
	_assert(banner_off and m2._duel_active,
		"[classic] human centre faceoff: banner off (%s), human's centre walked in by himself, duel (%s)" % [banner_off, m2._duel_active])
	m2.queue_free()
	await get_tree().process_frame

	GameState.gameplay_mode = prev_gameplay
	GameState.game_mode = prev_game_mode
