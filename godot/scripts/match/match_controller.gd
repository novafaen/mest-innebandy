extends Node3D

enum MatchPhase { FACEOFF, PLAYING, GOAL_CELEBRATION, PERIOD_BREAK, FULL_TIME }

var _phase: MatchPhase = MatchPhase.FACEOFF
var _phase_timer: float = 1.6

var _home_score: int = 0
var _away_score: int = 0
var _period: int = 1
var _sudden_death: bool = false
var _clock: float = 60.0
## Classic simulation time in 40 Hz ticks (0x45E068); drives the get-open rhythm.
var _classic_ticks: float = 0.0

var _ball: FloorballBall
var _camera: Camera3D
var _cam_look_target: Vector3 = Vector3(0.0, 0.8, 0.0)
var _hud: MatchHUD

var _home_players: Array[FieldPlayer] = []
var _away_players: Array[FieldPlayer] = []
var _home_keeper: Goalkeeper
var _away_keeper: Goalkeeper

var _p1_ctrl: FieldPlayer
var _p2_ctrl: FieldPlayer
var _p1_keeper_ctrl: bool = false
var _p2_keeper_ctrl: bool = false
var _p1_charge: float = 0.0
var _p1_charging: bool = false
var _p2_charge: float = 0.0
var _p2_charging: bool = false

var _last_scorer_node: Node3D = null
var _last_home_chaser: FieldPlayer = null
var _last_away_chaser: FieldPlayer = null
var _ai_decision_t: float = 0.0
var _cpu_shoot_delay: Array[float] = [0.0, 0.0]
var _cpu_pass_delay: Array[float] = [0.0, 0.0]
var _sim_speed: float = 1.0
## Fixed-step game loop: match logic always advances in LOGIC_DT steps, decoupled from the
## render frame rate (same result at 40, 60 or 144 fps). Rendering shows the latest state.
const LOGIC_HZ: float = 60.0
const LOGIC_DT: float = 1.0 / LOGIC_HZ
## Real-time catch-up limit per frame (times the sim speed), so a hitch never snowballs.
const MAX_STEPS_PER_FRAME: int = 8
var _logic_accum: float = 0.0
## Game seconds simulated so far.
var logic_time: float = 0.0
## Tests/soak runs: logic steps per rendered frame regardless of wall time (0 = real time).
var turbo_steps_per_frame: int = 0
var _stats: Dictionary = {
	"shots": [0, 0],
	"saves": [0, 0],
	"steals": [0, 0],
	"passes": [0, 0],
}

const FORM_HOME: Array[Vector3] = [
	Vector3(-3.2, 0.0, -9.5),  # Left Def
	Vector3(3.2, 0.0, -9.5),   # Right Def
	Vector3(0.0, 0.0, -2.2),   # Center
	Vector3(-3.8, 0.0, 3.5),   # Left Wing
	Vector3(3.8, 0.0, 3.5),    # Right Wing
]

# Classic 1997 AI constants reverse-engineered from DATA/Floorball.exe:
# - 0x40C9AD..0x40CA56: 6 per-difficulty stats (EASY / HARD(Normal) / PRO)
# - 0x40FA08: shooting zone ~26% of rink length past center (~10.22m from center)
# - 0x40FB61: tackle check range ~1.5m
## Classic: seconds of button hold that fill the charge bar (charge * this = hold seconds).
## The original's hold timers stop at 1.0 s (0x40B511), so a full bar is 1.0 s of hold.
## CLASSIC-APPROX: the bar itself is ours; the original shows the hold as the selected
## player's backswing frame (0x415CC7: frame = base - int(hold * 1.99)).
const CLASSIC_FULL_HOLD: float = ClassicRules.MAX_HOLD
## Reaction snapshot clock (buffer 0x44C680, ClassicRules.KEEPER_SNAPSHOT_PERIOD).
var _snap_clock: float = 0.0
## Restart kind: true = foul free hit (match_phase 2), false = ball out (match_phase 1).
var _restart_is_foul: bool = false
## Classic: the team whose goal is counted when the celebration ends (-1 = none).
var _pending_goal_team: int = -1
## One-timer state per team (see ClassicRules.ONE_TIMER_*): armed flag 0x45F820, timer 0x45E2C0.
var _one_timer_armed: Array = [false, false]
var _one_timer_t: Array = [0.0, 0.0]
## Classic human tackle hold when the tackle comes from somewhere without a held button.
const CLASSIC_HUMAN_TACKLE_HOLD: float = 0.5
## Classic: human pass / tackle fire on button release with the held time (0x40D9A0..0x40DA02),
## like the original. Keys: "p1_pass", "p1_tackle", "p2_pass", "p2_tackle" -> press time (ms).
var _classic_btn_down: Dictionary = {}
var _classic_stats_key: String = ""
# Classic restarts: centre faceoff duel or free hit (match_phase 3 / 1-2 in the original).
var _duel_active: bool = false
var _duel_whistled: bool = false
var _duel_t: float = 0.0
var _duel_cpu_at: Array[float] = [-1.0, -1.0]
var _duel_pressed: Array[bool] = [false, false]  # pressed this tick (edge)
## Faceoff press register per team 0x45E270: 0 = free, set on a press, counts up and frees
## only after > 1 s with the button released (0x4103E3).
var _duel_reg: Array[float] = [0.0, 0.0]
var _duel_cpu_hold: Array[float] = [0.0, 0.0]
## Classic dead ball (0x45E28C): restarts are walked, not teleported. Timer 0x45F840 counts
## up; the ball is placed at 1.4 s (0x40BF65); a centre faceoff (0x45F870 == 3, restart team
## -1) starts once the timer is >= 4 s and both selected players are within 1 m of the ball
## (0x40C1A3); a free hit is ready when the restart team picks the ball up (0x411B4E) and
## resumes when the taker passes or shoots (0x40EF53, 0x40E495).
var _dead_ball: bool = false
var _dead_t: float = 0.0
var _dead_placed: bool = false
var _dead_ready: bool = false
var _dead_spot: Vector3 = Vector3.ZERO
var _restart_team: int = -1
var _dead_walker: Array = [null, null]


func _ready() -> void:
	_clock = float(GameState.period_seconds)
	_build_environment_and_arena()
	_spawn_teams()
	_refresh_classic_stats()
	_ball.ball_out_of_play.connect(_on_ball_out_of_play)
	_build_hud()
	_setup_faceoff(true)
	AudioManager.start_crowd_ambient()
	BugReporter.register_match(self)
	BugReporter.log_event("match", "match_start", {
		"home": str(GameState.get_team(GameState.home_team_idx).get("name", "")),
		"away": str(GameState.get_team(GameState.away_team_idx).get("name", "")),
		"mode": GameState.GameMode.keys()[clampi(int(GameState.game_mode), 0, GameState.GameMode.size() - 1)],
		"difficulty": GameState.Difficulty.keys()[clampi(int(GameState.difficulty), 0, GameState.Difficulty.size() - 1)],
		"camera": GameState.CameraView.keys()[clampi(int(GameState.camera_view), 0, GameState.CameraView.size() - 1)],
	})


func _exit_tree() -> void:
	BugReporter.unregister_match(self)
	AudioManager.stop_crowd_ambient()


func _build_environment_and_arena() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.07, 0.12)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.78, 0.82)
	env.ambient_light_energy = 1.05
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58.0, 32.0, 0.0)
	sun.light_energy = 0.95
	add_child(sun)

	var arena: Node3D = ModelLibrary.build_arena_node()
	add_child(arena)

	_ball = FloorballBall.new()
	_ball.goal_scored.connect(_on_goal_scored)
	add_child(_ball)

	_camera = Camera3D.new()
	_camera.fov = 48.0
	_camera.near = 0.2
	_camera.far = 160.0
	add_child(_camera)
	_snap_camera()


func _spawn_teams() -> void:
	var h_team: Dictionary = GameState.get_team(GameState.home_team_idx)
	var a_team: Dictionary = GameState.get_team(GameState.away_team_idx)
	var h_kit: Dictionary = h_team.get("kit", {})
	var clash: Dictionary = GameState.get_away_kit_override(GameState.home_team_idx, GameState.away_team_idx)
	var a_kit: Dictionary = clash if not clash.is_empty() else a_team.get("kit", {})

	var h_roster: Array = h_team.get("players", [])
	var a_roster: Array = a_team.get("players", [])

	_home_keeper = Goalkeeper.new()
	_home_keeper.setup(0, h_roster[0] if h_roster.size() > 0 else {}, h_kit)
	_home_keeper.ball_caught.connect(_on_keeper_caught)
	_home_keeper.outlet_thrown.connect(_on_keeper_outlet_thrown)
	_home_keeper.shot_saved.connect(_on_keeper_shot_saved)
	add_child(_home_keeper)

	_away_keeper = Goalkeeper.new()
	_away_keeper.setup(1, a_roster[0] if a_roster.size() > 0 else {}, a_kit)
	_away_keeper.ball_caught.connect(_on_keeper_caught)
	_away_keeper.outlet_thrown.connect(_on_keeper_outlet_thrown)
	_away_keeper.shot_saved.connect(_on_keeper_shot_saved)
	add_child(_away_keeper)
	_home_keeper.opponent_keeper = _away_keeper
	_away_keeper.opponent_keeper = _home_keeper

	for i in range(5):
		var hp := FieldPlayer.new()
		var pdata_h: Dictionary = h_roster[i + 1] if i + 1 < h_roster.size() else {}
		hp.setup(0, i + 1, pdata_h, h_kit, FORM_HOME[i])
		add_child(hp)
		_home_players.append(hp)

		var ap := FieldPlayer.new()
		var pdata_a: Dictionary = a_roster[i + 1] if i + 1 < a_roster.size() else {}
		var a_anchor := Vector3(-FORM_HOME[i].x, 0.0, -FORM_HOME[i].z)
		ap.setup(1, i + 1, pdata_a, a_kit, a_anchor)
		add_child(ap)
		_away_players.append(ap)

	if not _is_ai_vs_ai():
		_set_p1_controlled(_home_players[2])
		if GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
			_set_p2_controlled(_away_players[2])


## Effective Classic stats per player, as Floorball.exe 0x40C970 sets them up. Recomputed
## whenever the game mode or difficulty changes (both can change from the pause menu).
func _refresh_classic_stats() -> void:
	var home_cpu: bool = _is_ai_vs_ai()
	var away_cpu: bool = GameState.game_mode != GameState.GameMode.FRIENDLY_2P
	var hd: int = int(_get_team_difficulty(0))
	var ad: int = int(_get_team_difficulty(1))
	var key: String = "%s|%s|%d|%d" % [home_cpu, away_cpu, hd, ad]
	if key == _classic_stats_key:
		return
	_classic_stats_key = key
	_home_keeper.classic_stats = ClassicRules.effective_stats(_home_keeper.base_stats, home_cpu, away_cpu, hd)
	_away_keeper.classic_stats = ClassicRules.effective_stats(_away_keeper.base_stats, away_cpu, home_cpu, ad)
	for fp in _home_players:
		fp.classic_stats = ClassicRules.effective_stats(fp.base_stats, home_cpu, away_cpu, hd)
	for fp in _away_players:
		fp.classic_stats = ClassicRules.effective_stats(fp.base_stats, away_cpu, home_cpu, ad)


func _charge_full_time() -> float:
	return CLASSIC_FULL_HOLD if GameState.is_classic_mode() else 0.65


func _on_ball_out_of_play(pos: Vector3) -> void:
	if _phase != MatchPhase.PLAYING or _dead_ball:
		return
	BugReporter.log_event("ball", "out_of_play", {"pos": [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01)]})
	AudioManager.play_sfx("whist", -2.0)
	# Free hit to the team that did not touch the ball last (0x412111: 1 - 0x45F83C), at the
	# spot where it left play (0x4120B9, clamped at 0x40BFD6).
	var team: int = 1 - _ball.last_touch_team if _ball.last_touch_team >= 0 else 0
	if GameState.is_classic_mode():
		_classic_begin_dead_ball(ClassicRules.faceoff_spot(pos), team)
	else:
		_setup_faceoff(false, ClassicRules.faceoff_spot(pos))


func _is_ai_vs_ai() -> bool:
	return GameState.game_mode == GameState.GameMode.AI_VS_AI


func _get_team_difficulty(side: int) -> GameState.Difficulty:
	if _is_ai_vs_ai():
		return GameState.ai_home_difficulty if side == 0 else GameState.ai_away_difficulty
	return GameState.difficulty


func _on_keeper_shot_saved(keeper: Goalkeeper) -> void:
	var gk_side: int = 0 if keeper == _home_keeper else 1
	_stats["saves"][gk_side] += 1


func _cycle_sim_speed() -> void:
	if is_equal_approx(_sim_speed, 1.0):
		_sim_speed = 2.0
	elif is_equal_approx(_sim_speed, 2.0):
		_sim_speed = 4.0
	else:
		_sim_speed = 1.0
	_hud.refresh_pause_labels(_sim_speed)


func _build_hud() -> void:
	_hud = MatchHUD.new()
	add_child(_hud)
	_hud.set_teams(
		GameState.get_team(GameState.home_team_idx),
		GameState.get_team(GameState.away_team_idx),
		GameState.game_mode == GameState.GameMode.FRIENDLY_2P,
		_is_ai_vs_ai()
	)
	_hud.pause_resume.connect(func() -> void: _toggle_pause(false))
	_hud.pause_toggle_camera.connect(func() -> void:
		_cycle_camera()
		_hud.refresh_pause_labels(_sim_speed)
	)
	_hud.pause_cycle_difficulty.connect(func() -> void:
		GameState.difficulty = ((int(GameState.difficulty) + 1) % 3) as GameState.Difficulty
		_hud.refresh_pause_labels(_sim_speed)
	)
	_hud.pause_toggle_gameplay_mode.connect(func() -> void:
		GameState.gameplay_mode = GameState.GameplayMode.CLASSIC if GameState.gameplay_mode == GameState.GameplayMode.ENHANCED else GameState.GameplayMode.ENHANCED
		_hud.refresh_pause_labels(_sim_speed)
	)
	_hud.pause_toggle_debug.connect(func() -> void:
		GameState.debug_ai_overlay = not GameState.debug_ai_overlay
		_hud.refresh_pause_labels(_sim_speed)
	)
	_hud.pause_cycle_home_ai_diff.connect(func() -> void:
		GameState.ai_home_difficulty = ((int(GameState.ai_home_difficulty) + 1) % 3) as GameState.Difficulty
		_hud.refresh_pause_labels(_sim_speed)
	)
	_hud.pause_cycle_away_ai_diff.connect(func() -> void:
		GameState.ai_away_difficulty = ((int(GameState.ai_away_difficulty) + 1) % 3) as GameState.Difficulty
		_hud.refresh_pause_labels(_sim_speed)
	)
	_hud.pause_cycle_sim_speed.connect(_cycle_sim_speed)
	_hud.pause_restart.connect(func() -> void:
		get_tree().paused = false
		get_tree().reload_current_scene()
	)
	_hud.pause_quit.connect(func() -> void:
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
	)
	_hud.period_break_continue.connect(_on_period_break_continue)
	_hud.match_end_continue.connect(_on_match_end_continue)


func _set_p1_controlled(fp: FieldPlayer) -> void:
	if _p1_keeper_ctrl:
		_p1_keeper_ctrl = false
		if _home_keeper != null and is_instance_valid(_home_keeper):
			_home_keeper.set_controlled(false, 0)
	var prev: FieldPlayer = _p1_ctrl
	if _p1_ctrl != null and is_instance_valid(_p1_ctrl):
		_p1_ctrl.set_controlled(false, 0)
	_p1_ctrl = fp
	if _p1_ctrl != null:
		_p1_ctrl.set_controlled(true, 1)
	if prev != _p1_ctrl and _p1_ctrl != null:
		BugReporter.log_event("player", "control_switch", {
			"slot": 1,
			"from": prev.get_debug_id() if (prev != null and is_instance_valid(prev)) else "none",
			"to": _p1_ctrl.get_debug_id(),
		})


func _set_p2_controlled(fp: FieldPlayer) -> void:
	if _p2_keeper_ctrl:
		_p2_keeper_ctrl = false
		if _away_keeper != null and is_instance_valid(_away_keeper):
			_away_keeper.set_controlled(false, 0)
	var prev: FieldPlayer = _p2_ctrl
	if _p2_ctrl != null and is_instance_valid(_p2_ctrl):
		_p2_ctrl.set_controlled(false, 0)
	_p2_ctrl = fp
	if _p2_ctrl != null:
		_p2_ctrl.set_controlled(true, 2)
	if prev != _p2_ctrl and _p2_ctrl != null:
		BugReporter.log_event("player", "control_switch", {
			"slot": 2,
			"from": prev.get_debug_id() if (prev != null and is_instance_valid(prev)) else "none",
			"to": _p2_ctrl.get_debug_id(),
		})


func _on_keeper_caught(keeper: Goalkeeper) -> void:
	if GameState.is_classic_mode():
		return
	if keeper == _home_keeper and not _is_ai_vs_ai():
		var prev_id: String = _p1_ctrl.get_debug_id() if (_p1_ctrl != null and is_instance_valid(_p1_ctrl)) else "none"
		_p1_keeper_ctrl = true
		_p1_charging = false
		_p1_charge = 0.0
		if _p1_ctrl != null and is_instance_valid(_p1_ctrl):
			_p1_ctrl.set_controlled(false, 0)
		_home_keeper.set_controlled(true, 1)
		BugReporter.log_event("player", "control_switch", {
			"slot": 1,
			"from": prev_id,
			"to": _home_keeper.get_debug_id(),
		})
	elif keeper == _away_keeper and GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
		var prev_id2: String = _p2_ctrl.get_debug_id() if (_p2_ctrl != null and is_instance_valid(_p2_ctrl)) else "none"
		_p2_keeper_ctrl = true
		_p2_charging = false
		_p2_charge = 0.0
		if _p2_ctrl != null and is_instance_valid(_p2_ctrl):
			_p2_ctrl.set_controlled(false, 0)
		_away_keeper.set_controlled(true, 2)
		BugReporter.log_event("player", "control_switch", {
			"slot": 2,
			"from": prev_id2,
			"to": _away_keeper.get_debug_id(),
		})


func _on_keeper_outlet_thrown(keeper: Goalkeeper, target_mate: FieldPlayer) -> void:
	if keeper == _home_keeper and _p1_keeper_ctrl:
		_p1_keeper_ctrl = false
		_p1_charging = false
		_p1_charge = 0.0
		_home_keeper.set_controlled(false, 0)
		var next_fp: FieldPlayer = target_mate if target_mate != null else _find_closest_player(_home_players, _ball.position)
		if next_fp != null:
			_p1_ctrl = next_fp
			next_fp.set_controlled(true, 1)
			BugReporter.log_event("player", "control_switch", {
				"slot": 1,
				"from": _home_keeper.get_debug_id(),
				"to": next_fp.get_debug_id(),
			})
	elif keeper == _away_keeper and _p2_keeper_ctrl:
		_p2_keeper_ctrl = false
		_p2_charging = false
		_p2_charge = 0.0
		_away_keeper.set_controlled(false, 0)
		var next_fp2: FieldPlayer = target_mate if target_mate != null else _find_closest_player(_away_players, _ball.position)
		if next_fp2 != null:
			_p2_ctrl = next_fp2
			next_fp2.set_controlled(true, 2)
			BugReporter.log_event("player", "control_switch", {
				"slot": 2,
				"from": _away_keeper.get_debug_id(),
				"to": next_fp2.get_debug_id(),
			})


func _setup_faceoff(play_intro_comm: bool = false, spot: Vector3 = Vector3.ZERO) -> void:
	_phase = MatchPhase.FACEOFF
	_phase_timer = ClassicRules.FACEOFF_DELAY
	var classic: bool = GameState.is_classic_mode()
	_duel_active = classic
	_dead_ball = false
	_dead_walker = [_home_players[2], _away_players[2]]
	_duel_whistled = false
	_duel_pressed = [false, false]
	_duel_cpu_at = [-1.0, -1.0]
	_duel_reg = [0.0, 0.0]
	_duel_cpu_hold = [0.0, 0.0]
	_p1_keeper_ctrl = false
	_p2_keeper_ctrl = false
	_cpu_shoot_delay = [0.0, 0.0]
	_cpu_pass_delay = [0.0, 0.0]
	_p1_charging = false
	_p1_charge = 0.0
	_p2_charging = false
	_p2_charge = 0.0
	_ball.reset_center()
	_ball.position.x = spot.x
	_ball.position.z = spot.z
	_home_keeper.reset_crease()
	_away_keeper.reset_crease()

	# Place players around center circle for clean faceoff
	var face_home := [Vector3(-3.0, 0.0, -7.5), Vector3(3.0, 0.0, -7.5), Vector3(0.0, 0.0, -0.9), Vector3(-4.2, 0.0, -1.8), Vector3(4.2, 0.0, -1.8)]
	for i in range(5):
		# Enhanced restart: centre formation shifted to the spot (Classic walks, see below).
		_home_players[i].position = face_home[i] + Vector3(spot.x, 0.0, spot.z)
		_home_players[i].vel = Vector3.ZERO
		_home_players[i].facing_dir = Vector3(0.0, 0.0, 1.0)
		_home_players[i].celebrate_timer = 0.0
		_home_players[i].ai_tackle_timer = 0.0
		_home_players[i].possession_shield_timer = 0.0

		_away_players[i].position = Vector3(-face_home[i].x, 0.0, -face_home[i].z) + Vector3(spot.x, 0.0, spot.z)
		_away_players[i].vel = Vector3.ZERO
		_away_players[i].facing_dir = Vector3(0.0, 0.0, -1.0)
		_away_players[i].celebrate_timer = 0.0
		_away_players[i].ai_tackle_timer = 0.0
		_away_players[i].possession_shield_timer = 0.0

	for fp in _home_players + _away_players:
		fp.clamp_to_rink()
		fp.cpu_btn = -1

	if classic:
		# Period start: line up across the centre, player 5 selected; then the same walked
		# centre faceoff as after a goal.
		for i in range(5):
			var lx: float = float(i - 2) * ClassicRules.LINEUP_X_STEP
			_home_players[i].position = Vector3(lx, 0.0, -ClassicRules.LINEUP_Z)
			_away_players[i].position = Vector3(lx, 0.0, ClassicRules.LINEUP_Z)
		if not _is_ai_vs_ai():
			_set_p1_controlled(_home_players[4])
			if GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
				_set_p2_controlled(_away_players[4])
		_phase = MatchPhase.PLAYING
		_duel_active = false
		_classic_begin_dead_ball(Vector3.ZERO, -1)
		_dead_walker = [_home_players[4], _away_players[4]]
		if play_intro_comm:
			AudioManager.play_commentator("mstart", true)
		return

	if not _is_ai_vs_ai():
		_set_p1_controlled(_home_players[2])
		if GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
			_set_p2_controlled(_away_players[2])

	var sub_txt: String = "SUDDEN DEATH!" if _sudden_death else "PERIOD %d" % _period
	_hud.show_banner("TEKNING!", sub_txt, 3)
	if play_intro_comm:
		AudioManager.play_commentator("mstart", true)
	BugReporter.log_event("match", "faceoff_setup", {
		"period": _period,
		"sudden_death": _sudden_death,
		"score": "%d-%d" % [_home_score, _away_score],
	})


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game") and _phase != MatchPhase.FULL_TIME:
		_toggle_pause(not get_tree().paused)
		get_viewport().set_input_as_handled()
		return
	if get_tree().paused:
		return
	if event.is_action_pressed("toggle_camera"):
		_cycle_camera()
		get_viewport().set_input_as_handled()
		return

	if _is_ai_vs_ai():
		if event.is_action_pressed("p1_pass"):
			GameState.debug_ai_overlay = not GameState.debug_ai_overlay
			_hud.refresh_pause_labels(_sim_speed)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("p1_shoot"):
			_cycle_sim_speed()
			get_viewport().set_input_as_handled()
		return

	if _phase == MatchPhase.FACEOFF and _duel_active and _duel_whistled:
		if event.is_action_pressed("p1_pass"):
			_duel_pressed[0] = true
		if GameState.game_mode == GameState.GameMode.FRIENDLY_2P and event.is_action_pressed("p2_pass"):
			_duel_pressed[1] = true
		return

	if _phase != MatchPhase.PLAYING:
		return

	# Double-tap sprint & action handling for P1 & P2 (including goalkeeper possession)
	if _p1_keeper_ctrl and _ball.owner_player == _home_keeper:
		if event.is_action_pressed("p1_pass"):
			_home_keeper.throw_outlet(_ball, _home_players, _away_players, _get_move_vec("p1"), false, 0.5)
		if event.is_action_pressed("p1_shoot"):
			_p1_charging = true
			_p1_charge = 0.0
			BugReporter.log_event("input", "charge_start", {"slot": 1, "player": _home_keeper.get_debug_id()})
		if event.is_action_released("p1_shoot") and _p1_charging:
			_home_keeper.throw_outlet(_ball, _home_players, _away_players, _get_move_vec("p1"), true, _p1_charge)
			_p1_charging = false
			_p1_charge = 0.0
	elif _p1_ctrl != null:
		var tap1 := Vector2.ZERO
		if event.is_action_pressed("p1_left"): tap1.x -= 1.0
		if event.is_action_pressed("p1_right"): tap1.x += 1.0
		if event.is_action_pressed("p1_up"): tap1.y -= 1.0
		if event.is_action_pressed("p1_down"): tap1.y += 1.0
		if tap1 != Vector2.ZERO:
			_p1_ctrl.register_direction_tap(tap1)

		var used1: bool = false
		if GameState.is_classic_mode():
			used1 = _classic_human_buttons(event, "p1", 0, _p1_ctrl)
		elif event.is_action_pressed("p1_pass"):
			_handle_pass_or_switch(0, _p1_ctrl, _get_move_vec("p1"))
		if event.is_action_pressed("p1_shoot") and not used1:
			if _ball.owner_player == _p1_ctrl:
				_p1_charging = true
				_p1_charge = 0.0
				BugReporter.log_event("input", "charge_start", {"slot": 1, "player": _p1_ctrl.get_debug_id()})
			elif not GameState.is_classic_mode():
				_handle_tackle(_p1_ctrl)
		if event.is_action_released("p1_shoot") and _p1_charging:
			_release_shot(_p1_ctrl, _p1_charge, _get_move_vec("p1"))
			_p1_charging = false
			_p1_charge = 0.0

	if GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
		if _p2_keeper_ctrl and _ball.owner_player == _away_keeper:
			if event.is_action_pressed("p2_pass"):
				_away_keeper.throw_outlet(_ball, _away_players, _home_players, _get_move_vec("p2"), false, 0.5)
			if event.is_action_pressed("p2_shoot"):
				_p2_charging = true
				_p2_charge = 0.0
				BugReporter.log_event("input", "charge_start", {"slot": 2, "player": _away_keeper.get_debug_id()})
			if event.is_action_released("p2_shoot") and _p2_charging:
				_away_keeper.throw_outlet(_ball, _away_players, _home_players, _get_move_vec("p2"), true, _p2_charge)
				_p2_charging = false
				_p2_charge = 0.0
		elif _p2_ctrl != null:
			var tap2 := Vector2.ZERO
			if event.is_action_pressed("p2_left"): tap2.x -= 1.0
			if event.is_action_pressed("p2_right"): tap2.x += 1.0
			if event.is_action_pressed("p2_up"): tap2.y -= 1.0
			if event.is_action_pressed("p2_down"): tap2.y += 1.0
			if tap2 != Vector2.ZERO:
				_p2_ctrl.register_direction_tap(tap2)

			var used2: bool = false
			if GameState.is_classic_mode():
				used2 = _classic_human_buttons(event, "p2", 1, _p2_ctrl)
			elif event.is_action_pressed("p2_pass"):
				_handle_pass_or_switch(1, _p2_ctrl, _get_move_vec("p2"))
			if event.is_action_pressed("p2_shoot") and not used2:
				if _ball.owner_player == _p2_ctrl:
					_p2_charging = true
					_p2_charge = 0.0
					BugReporter.log_event("input", "charge_start", {"slot": 2, "player": _p2_ctrl.get_debug_id()})
				elif not GameState.is_classic_mode():
					_handle_tackle(_p2_ctrl)
			if event.is_action_released("p2_shoot") and _p2_charging:
				_release_shot(_p2_ctrl, _p2_charge, _get_move_vec("p2"))
				_p2_charging = false
				_p2_charge = 0.0


## Classic human pass (pass button) and tackle (shoot button without the ball): the action
## fires on release with the time the button was held, as in the original.
## Returns true when the event was used up (shoot pressed while pass is held arms the
## one-timer and cancels the shot, 0x40E0F7).
func _classic_human_buttons(event: InputEvent, slot: String, side: int, ctrl: FieldPlayer) -> bool:
	var now: int = Time.get_ticks_msec()
	if event.is_action_pressed(slot + "_shoot") and _classic_btn_down.has(slot + "_pass"):
		_one_timer_armed[side] = true
		BugReporter.log_event("input", "one_timer_armed", {"slot": slot})
		return true
	if event.is_action_pressed(slot + "_pass"):
		_classic_btn_down[slot + "_pass"] = now
	elif event.is_action_released(slot + "_pass") and _classic_btn_down.has(slot + "_pass"):
		var hold: float = minf(ClassicRules.MAX_HOLD, (now - int(_classic_btn_down[slot + "_pass"])) / 1000.0)
		_classic_btn_down.erase(slot + "_pass")
		var had_ball: bool = _ball.owner_player == ctrl
		_handle_pass_or_switch(side, ctrl, _get_move_vec(slot), hold)
		if had_ball and _ball.owner_player != ctrl and _one_timer_armed[side]:
			_one_timer_armed[side] = false
			_one_timer_t[side] = 0.01
	if event.is_action_pressed(slot + "_shoot") and _ball.owner_player != ctrl:
		_classic_btn_down[slot + "_tackle"] = now
	elif event.is_action_released(slot + "_shoot") and _classic_btn_down.has(slot + "_tackle"):
		var t_hold: float = minf(ClassicRules.MAX_HOLD, (now - int(_classic_btn_down[slot + "_tackle"])) / 1000.0)
		_classic_btn_down.erase(slot + "_tackle")
		_handle_tackle(ctrl, t_hold)
	return false


## Hold time of each field player's pressed button for the backswing frame (0x415CC7).
func _update_classic_backswing() -> void:
	var now: int = Time.get_ticks_msec()
	for team: Array in [_home_players, _away_players]:
		for fp: FieldPlayer in team:
			var h: float = -1.0
			if fp.cpu_btn >= 0:
				h = fp.cpu_btn_t
			elif fp.is_human_controlled:
				var slot: String = "p%d" % fp.human_slot
				var charging: bool = _p1_charging if fp.human_slot == 1 else _p2_charging
				if charging:
					h = _p1_charge if fp.human_slot == 1 else _p2_charge
				for key: String in [slot + "_pass", slot + "_tackle"]:
					if _classic_btn_down.has(key):
						h = maxf(h, (now - int(_classic_btn_down[key])) / 1000.0)
			fp.classic_backswing_hold = minf(h, ClassicRules.MAX_HOLD)


func _toggle_pause(pause: bool) -> void:
	if pause:
		_p1_charging = false
		_p1_charge = 0.0
		_p2_charging = false
		_p2_charge = 0.0
	get_tree().paused = pause
	if pause:
		_hud.refresh_pause_labels(_sim_speed)
	_hud.set_paused(pause)
	BugReporter.log_event("match", "pause_toggle", {"paused": pause})


func _cycle_camera() -> void:
	GameState.camera_view = GameState.CameraView.LENGTH if GameState.camera_view == GameState.CameraView.WIDTH else GameState.CameraView.WIDTH
	AudioManager.play_sfx("cam1" if GameState.camera_view == GameState.CameraView.WIDTH else "cam2", -3.0)
	BugReporter.log_event("match", "toggle_camera", {
		"view": "WIDTH" if GameState.camera_view == GameState.CameraView.WIDTH else "LENGTH",
	})


func _get_move_vec(prefix: String) -> Vector3:
	var x: float = Input.get_axis(prefix + "_left", prefix + "_right")
	var y: float = Input.get_axis(prefix + "_up", prefix + "_down")
	var raw := Vector2(x, y)
	if raw.length() < 0.12:
		return Vector3.ZERO
	if raw.length() > 1.0:
		raw = raw.normalized()
	if GameState.camera_view == GameState.CameraView.WIDTH:
		# Side TV camera at -X looking toward +X: screen right = +Z, screen up = +X
		return Vector3(-raw.y, 0.0, raw.x)
	# Length camera at -Z looking toward +Z: screen right = -X, screen up = +Z
	return Vector3(-raw.x, 0.0, -raw.y)


func _process(delta: float) -> void:
	_update_camera(delta)
	_hud.update_score_clock(_home_score, _away_score, _period, _sudden_death, _clock)
	var bar_p1: Node3D = _home_keeper if _p1_keeper_ctrl else _p1_ctrl
	var bar_p2: Node3D = _away_keeper if _p2_keeper_ctrl else _p2_ctrl
	if _is_ai_vs_ai() and _ball != null:
		if _ball.owner_player is FieldPlayer:
			var fp_own: FieldPlayer = _ball.owner_player
			if fp_own.team_side == 0:
				bar_p1 = fp_own
			else:
				bar_p2 = fp_own
		elif _ball.owner_player == _home_keeper:
			bar_p1 = _home_keeper
		elif _ball.owner_player == _away_keeper:
			bar_p2 = _away_keeper
	_hud.update_player_bars(bar_p1, _p1_charge, bar_p2, _p2_charge)
	if GameState.is_classic_mode():
		_update_classic_backswing()

	var steps: int = turbo_steps_per_frame
	if steps <= 0:
		var speed: float = _sim_speed if _is_ai_vs_ai() else 1.0
		_logic_accum += delta * speed
		steps = int(_logic_accum / LOGIC_DT)
		var cap: int = MAX_STEPS_PER_FRAME * int(ceilf(speed))
		if steps > cap:
			steps = cap
			_logic_accum = 0.0
		else:
			_logic_accum -= steps * LOGIC_DT
	for _i in range(steps):
		_logic_step(LOGIC_DT)
		logic_time += LOGIC_DT
	_push_ai_debug_update()


## One fixed logic step of the whole match (phases, players, ball, keepers, clock).
func _logic_step(phase_delta: float) -> void:
	if _phase == MatchPhase.FACEOFF and _duel_active:
		_classic_step_faceoff_duel(phase_delta)
		return
	if _phase == MatchPhase.FACEOFF:
		_phase_timer -= phase_delta
		if _phase_timer <= 0.0:
			_hud.hide_banner()
			_phase = MatchPhase.PLAYING
			AudioManager.play_sfx("whist", -2.0)
			# Small drop bounce
			_ball.vel = Vector3(randf_range(-0.6, 0.6), 1.4, randf_range(-0.4, 0.4))
			BugReporter.log_event("match", "faceoff_drop", {"period": _period})
		return

	if _phase == MatchPhase.GOAL_CELEBRATION:
		for p in _home_players + _away_players:
			p.step_movement(phase_delta, Vector3.ZERO, false, 1.0)
		_ball.step_physics(phase_delta)
		_phase_timer -= phase_delta
		if _phase_timer <= 0.0:
			_hud.hide_banner()
			if _pending_goal_team == 0:
				_home_score += 1
			elif _pending_goal_team == 1:
				_away_score += 1
			_pending_goal_team = -1
			if _sudden_death:
				_finish_match()
			elif GameState.is_classic_mode():
				# 0x40BB52: after a goal everyone walks back for a centre faceoff.
				_phase = MatchPhase.PLAYING
				_home_keeper.reset_crease()
				_away_keeper.reset_crease()
				_classic_begin_dead_ball(Vector3.ZERO, -1)
				_dead_t = ClassicRules.POST_GOAL_DEAD_T0  # 0x40BB10
			else:
				_setup_faceoff(false)
		return

	if _phase == MatchPhase.PERIOD_BREAK:
		_phase_timer -= phase_delta
		if _is_ai_vs_ai() and _phase_timer <= 0.0:
			_hud.hide_banner()
			_setup_faceoff(false)
		return

	if _phase == MatchPhase.FULL_TIME:
		return

	# --- MatchPhase.PLAYING ---
	_step_playing_tick(phase_delta)


func _push_ai_debug_update() -> void:
	var diff_names := ["NYBÖRJARE", "NORMAL", "ELITSERIEN"]
	var owner_txt: String = "LÖS"
	if _ball != null and _ball.owner_player != null and is_instance_valid(_ball.owner_player) and _ball.owner_player.has_method("get_debug_id"):
		owner_txt = _ball.owner_player.get_debug_id()
	var dbg_stats: Dictionary = {
		"is_ai_vs_ai": _is_ai_vs_ai(),
		"home_diff": diff_names[clampi(int(_get_team_difficulty(0)), 0, 2)],
		"away_diff": diff_names[clampi(int(_get_team_difficulty(1)), 0, 2)],
		"shots": _stats["shots"],
		"saves": _stats["saves"],
		"steals": _stats["steals"],
		"passes": _stats["passes"],
		"sim_speed": _sim_speed,
		"ball_owner": owner_txt,
		"home_chaser": _last_home_chaser.get_debug_id() if (_last_home_chaser != null and is_instance_valid(_last_home_chaser)) else "-",
		"away_chaser": _last_away_chaser.get_debug_id() if (_last_away_chaser != null and is_instance_valid(_last_away_chaser)) else "-",
	}
	_hud.update_ai_debug(_camera, _ball, _home_players, _away_players, _home_keeper, _away_keeper, dbg_stats)


func _step_playing_tick(delta: float) -> void:
	if not _is_ai_vs_ai():
		if _p1_charging:
			if _p1_keeper_ctrl:
				if _ball.owner_player != _home_keeper:
					_p1_charging = false
					_p1_charge = 0.0
				elif not Input.is_action_pressed("p1_shoot"):
					BugReporter.log_event("input", "charge_auto_release", {"slot": 1, "charge": snappedf(_p1_charge, 0.01)})
					_home_keeper.throw_outlet(_ball, _home_players, _away_players, _get_move_vec("p1"), true, _p1_charge)
					_p1_charging = false
					_p1_charge = 0.0
				else:
					_p1_charge = minf(1.0, _p1_charge + delta / _charge_full_time())
			elif _ball.owner_player != _p1_ctrl:
				_p1_charging = false
				_p1_charge = 0.0
			elif not Input.is_action_pressed("p1_shoot"):
				BugReporter.log_event("input", "charge_auto_release", {"slot": 1, "charge": snappedf(_p1_charge, 0.01)})
				_release_shot(_p1_ctrl, _p1_charge, _get_move_vec("p1"))
				_p1_charging = false
				_p1_charge = 0.0
			else:
				_p1_charge = minf(1.0, _p1_charge + delta / _charge_full_time())

		if _p2_charging:
			if _p2_keeper_ctrl:
				if _ball.owner_player != _away_keeper:
					_p2_charging = false
					_p2_charge = 0.0
				elif not Input.is_action_pressed("p2_shoot"):
					BugReporter.log_event("input", "charge_auto_release", {"slot": 2, "charge": snappedf(_p2_charge, 0.01)})
					_away_keeper.throw_outlet(_ball, _away_players, _home_players, _get_move_vec("p2"), true, _p2_charge)
					_p2_charging = false
					_p2_charge = 0.0
				else:
					_p2_charge = minf(1.0, _p2_charge + delta / _charge_full_time())
			elif _ball.owner_player != _p2_ctrl:
				_p2_charging = false
				_p2_charge = 0.0
			elif not Input.is_action_pressed("p2_shoot"):
				BugReporter.log_event("input", "charge_auto_release", {"slot": 2, "charge": snappedf(_p2_charge, 0.01)})
				_release_shot(_p2_ctrl, _p2_charge, _get_move_vec("p2"))
				_p2_charging = false
				_p2_charge = 0.0
			else:
				_p2_charge = minf(1.0, _p2_charge + delta / _charge_full_time())

	for s in range(2):
		if _one_timer_t[s] > 0.0:
			_one_timer_t[s] += delta
			if _one_timer_t[s] > ClassicRules.ONE_TIMER_WINDOW:
				_one_timer_t[s] = 0.0
	# 0x40B2B1: snapshot everyone's angle to the ball every 4 ticks (always, dead ball too).
	_snap_clock += delta
	if _snap_clock >= ClassicRules.KEEPER_SNAPSHOT_PERIOD:
		_snap_clock -= ClassicRules.KEEPER_SNAPSHOT_PERIOD
		for p in _home_players + _away_players:
			p.take_snapshot(_ball.position)
		_home_keeper.take_snapshot(_ball.position)
		_away_keeper.take_snapshot(_ball.position)
	for p in _home_players + _away_players:
		p.classic_possession_t = p.classic_possession_t + delta if _ball.owner_player == p else 0.0
	if _dead_ball:
		_classic_step_dead_ball(delta)
		if _phase != MatchPhase.PLAYING:
			return
	_step_all_players(delta)
	_ball.goals_enabled = not _dead_ball
	if _dead_ball and not _dead_placed:
		_ball.vel = Vector3.ZERO
	else:
		_ball.step_physics(delta)
	_check_loose_ball_pickup()

	var home_diff: GameState.Difficulty = _get_team_difficulty(0)
	var away_diff: GameState.Difficulty = _get_team_difficulty(1)
	var is_classic: bool = GameState.is_classic_mode()
	var home_human: bool = not _is_ai_vs_ai() and not is_classic
	var away_human: bool = GameState.game_mode == GameState.GameMode.FRIENDLY_2P and not is_classic
	_home_keeper.step_keeper(delta, _ball, _home_players, home_diff == GameState.Difficulty.KID_EASY, _away_players, home_human, _get_move_vec("p1") if home_human else Vector3.ZERO)
	_away_keeper.step_keeper(delta, _ball, _away_players, away_diff == GameState.Difficulty.KID_EASY, _home_players, away_human, _get_move_vec("p2") if away_human else Vector3.ZERO)
	if _p1_keeper_ctrl and _ball.owner_player != _home_keeper:
		_on_keeper_outlet_thrown(_home_keeper, null)
	if _p2_keeper_ctrl and _ball.owner_player != _away_keeper:
		_on_keeper_outlet_thrown(_away_keeper, null)

	# Clock countdown (Classic: stopped while the ball is dead, 0x40B7AE)
	if not _sudden_death and not _dead_ball:
		var prev_sec: int = int(ceilf(_clock))
		_clock -= delta
		var cur_sec: int = int(ceilf(_clock))
		if cur_sec <= 5 and cur_sec >= 1 and cur_sec != prev_sec:
			AudioManager.play_sfx("tick", -2.0)
		if _clock <= 0.0:
			_clock = 0.0
			_on_period_ended()


func _step_all_players(delta: float) -> void:
	_ai_decision_t += delta
	for s in range(2):
		if _cpu_shoot_delay[s] > 0.0:
			_cpu_shoot_delay[s] -= delta
		if _cpu_pass_delay[s] > 0.0:
			_cpu_pass_delay[s] -= delta

	var ai_vs_ai: bool = _is_ai_vs_ai()
	var is_classic: bool = GameState.is_classic_mode()
	var home_diff: GameState.Difficulty = _get_team_difficulty(0)
	var away_diff: GameState.Difficulty = _get_team_difficulty(1)
	var home_speed_mult: float
	var away_speed_mult: float
	if is_classic:
		# Speed comes from the effective stat5 (FieldPlayer.step_movement / ClassicRules.run_speed).
		_refresh_classic_stats()
		home_speed_mult = 1.0
		away_speed_mult = 1.0
	else:
		if ai_vs_ai:
			home_speed_mult = 0.78 if home_diff == GameState.Difficulty.KID_EASY else (1.06 if home_diff == GameState.Difficulty.PRO else 0.94)
		else:
			home_speed_mult = 1.12 if home_diff == GameState.Difficulty.KID_EASY else 1.0
		away_speed_mult = 0.78 if away_diff == GameState.Difficulty.KID_EASY else (1.06 if away_diff == GameState.Difficulty.PRO else 0.94)

	var p1_move: Vector3 = _get_move_vec("p1") if not ai_vs_ai else Vector3.ZERO
	var p2_move: Vector3 = _get_move_vec("p2") if GameState.game_mode == GameState.GameMode.FRIENDLY_2P else Vector3.ZERO

	var is_loose: bool = (_ball.owner_player == null)
	var home_exclude: FieldPlayer = null if (ai_vs_ai or _p1_keeper_ctrl) else _p1_ctrl
	var away_exclude: FieldPlayer = null if (ai_vs_ai or _p2_keeper_ctrl or GameState.game_mode != GameState.GameMode.FRIENDLY_2P) else _p2_ctrl
	var home_chaser: FieldPlayer = _find_closest_player(_home_players, _ball.position, home_exclude, is_loose)
	var away_chaser: FieldPlayer = _find_closest_player(_away_players, _ball.position, away_exclude, is_loose)
	_last_home_chaser = home_chaser
	_last_away_chaser = away_chaser

	if is_classic:
		_classic_ticks += delta * 40.0
		_classic_build_avoidance()

	for hp in _home_players:
		var move: Vector3 = Vector3.ZERO
		if not ai_vs_ai and not _p1_keeper_ctrl and hp == _p1_ctrl and _classic_cpu_drives_selected():
			move = _classic_dead_ball_move(hp, 0)
		elif not ai_vs_ai and not _p1_keeper_ctrl and hp == _p1_ctrl:
			move = p1_move
			hp.set_ai_state("HUMAN_P1", hp.position + move)
		else:
			move = _compute_ai_move(hp, 0, hp == home_chaser, delta)
		hp.step_movement(delta, move, _ball.owner_player == hp, home_speed_mult)

	for ap in _away_players:
		var move: Vector3 = Vector3.ZERO
		if not ai_vs_ai and not _p2_keeper_ctrl and GameState.game_mode == GameState.GameMode.FRIENDLY_2P and ap == _p2_ctrl \
				and _classic_cpu_drives_selected():
			move = _classic_dead_ball_move(ap, 1)
		elif not ai_vs_ai and not _p2_keeper_ctrl and GameState.game_mode == GameState.GameMode.FRIENDLY_2P and ap == _p2_ctrl:
			move = p2_move
			ap.set_ai_state("HUMAN_P2", ap.position + move)
		else:
			move = _compute_ai_move(ap, 1, ap == away_chaser, delta)
		ap.step_movement(delta, move, _ball.owner_player == ap, away_speed_mult)

	# Player-to-player soft separation (Enhanced; Classic steers instead, see above)
	var all_fp: Array[FieldPlayer] = []
	if not is_classic:
		all_fp = _home_players + _away_players
	for i in range(all_fp.size()):
		for j in range(i + 1, all_fp.size()):
			var a: FieldPlayer = all_fp[i]
			var b: FieldPlayer = all_fp[j]
			var diff: Vector3 = a.position - b.position
			diff.y = 0.0
			var dist: float = diff.length()
			if dist < 0.75 and dist > 0.001:
				var push: Vector3 = diff.normalized() * ((0.75 - dist) * 0.5)
				a.position += push
				b.position -= push
				a.clamp_to_rink()
				b.clamp_to_rink()


## Classic: while the ball is dead and the restart is not ready yet, a human team's selected
## player is driven by the CPU routine too (0x40D86A: dead flag 0x45E28C set and ready flag
## 0x45E188 clear -> 0x40E13B calls 0x40EFD0 for him), so he walks to the faceoff / ball by
## himself; the human takes over once the restart is ready.
func _classic_cpu_drives_selected() -> bool:
	return GameState.is_classic_mode() and _dead_ball and not _dead_ready


func _find_closest_player(list: Array[FieldPlayer], pos: Vector3, exclude: FieldPlayer = null, skip_stunned: bool = false) -> FieldPlayer:
	var best: FieldPlayer = null
	var best_d: float = 9999.0
	for fp in list:
		if fp == exclude:
			continue
		if skip_stunned and fp.steal_stun_timer > 0.0:
			continue
		var d: float = fp.position.distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best = fp
	if best == null and skip_stunned:
		return _find_closest_player(list, pos, exclude, false)
	return best


func _steer_around_goals(from_pos: Vector3, target_pos: Vector3) -> Vector3:
	var dz: float = target_pos.z - from_pos.z
	if absf(dz) < 0.05:
		return target_pos
	for sgn in [-1.0, 1.0]:
		var z_front: float = sgn * FloorballBall.GOAL_Z
		var z_back: float = sgn * FloorballBall.GOAL_BACK_Z
		var z_mid: float = (z_front + z_back) * 0.5
		var z_min: float = minf(z_front, z_back) - 0.30
		var z_max: float = maxf(z_front, z_back) + 0.30
		var from_in_or_behind: bool = (from_pos.z <= z_mid and target_pos.z > z_mid) or (from_pos.z >= z_mid and target_pos.z < z_mid)
		var straddles_band: bool = (minf(from_pos.z, target_pos.z) <= z_max and maxf(from_pos.z, target_pos.z) >= z_min)
		if from_in_or_behind and straddles_band:
			var t: float = clampf((z_mid - from_pos.z) / dz, 0.0, 1.0)
			var cross_x: float = lerpf(from_pos.x, target_pos.x, t)
			if absf(cross_x) < FloorballBall.GOAL_HALF_W + 0.55:
				var side_x: float = 1.65 if from_pos.x >= 0.0 else -1.65
				return Vector3(side_x, 0.0, z_mid)
	return target_pos


func _find_open_ai_pass_target(side: int, actor: FieldPlayer, opps: Array[FieldPlayer]) -> FieldPlayer:
	var mates: Array[FieldPlayer] = _home_players if side == 0 else _away_players
	var attack_z: float = 1.0 if side == 0 else -1.0
	var opp_goal_z: float = attack_z * FloorballBall.GOAL_Z
	var best_mate: FieldPlayer = null
	var best_score: float = -1.0
	var a := Vector2(actor.position.x, actor.position.z)

	for m in mates:
		if m == actor:
			continue
		var dist: float = actor.position.distance_to(m.position)
		if dist < 2.0:
			continue
		var b := Vector2(m.position.x, m.position.z)
		var ab := b - a
		var len_sq: float = ab.length_squared()

		var min_opp_d: float = 999.0
		var min_lane_d: float = 999.0
		for opp in opps:
			var od: float = opp.position.distance_to(m.position)
			if od < min_opp_d:
				min_opp_d = od
			if len_sq > 0.001:
				var p := Vector2(opp.position.x, opp.position.z)
				var proj: float = (p - a).dot(ab) / len_sq
				if proj > 0.05 and proj < 0.95:
					var ld: float = p.distance_to(a + ab * proj)
					if ld < min_lane_d:
						min_lane_d = ld

		var crease_penalty: float = 0.0
		if len_sq > 0.001:
			var g := Vector2(0.0, opp_goal_z)
			var g_proj: float = (g - a).dot(ab) / len_sq
			if g_proj > 0.05 and g_proj < 0.95:
				var g_dist: float = g.distance_to(a + ab * g_proj)
				if g_dist < 1.4:
					crease_penalty = (1.4 - g_dist) * 4.0

		var forward_gain: float = (m.position.z - actor.position.z) * attack_z
		var score: float = clampf(forward_gain * 0.25, -1.5, 2.5) + minf(min_opp_d, 5.0) * 0.7 - crease_penalty
		if min_lane_d < 1.3:
			score -= (1.3 - min_lane_d) * 5.0
		if score > best_score:
			best_score = score
			best_mate = m

	return best_mate


func _compute_ai_move(fp: FieldPlayer, side: int, is_chaser: bool, delta: float) -> Vector3:
	var attack_z: float = 1.0 if side == 0 else -1.0
	var goal_pos := Vector3(0.0, 0.0, attack_z * 16.5)
	var team_diff: GameState.Difficulty = _get_team_difficulty(side)

	var is_classic_ai: bool = GameState.is_classic_mode()

	if fp.cpu_btn >= 0 and is_classic_ai:
		if _classic_tick_cpu_button(fp, side, delta):
			return Vector3.ZERO
	elif fp.cpu_btn >= 0:
		fp.cpu_btn = -1

	if is_classic_ai and _dead_ball and _ball.owner_player != fp:
		return _classic_dead_ball_move(fp, side)

	# CPU owns the ball!
	if _ball.owner_player == fp and is_classic_ai:
		fp.ai_tackle_timer = 0.0
		var c_threat: Array = _classic_threat_for(fp)
		# 0x40F6C1..0x40F7A5: dribble heading first, then the decisions.
		var c_goal := Vector3(0.0, 0.0, attack_z * ClassicRules.GOAL_LINE_Z)
		var goal_sector: int = ClassicRules.sector_of(fp.position, c_goal)
		var behind: bool = absf(fp.position.z) > ClassicRules.GOAL_LINE_Z \
				and fp.position.distance_to(c_goal) < ClassicRules.DRIBBLE_BEHIND_GOAL_DIST
		var c_sector: int = ClassicRules.dribble_sector(c_threat, goal_sector, behind)
		var c_dir: Vector3 = ClassicRules.sector_dir(c_sector)
		fp.classic_wanted_heading = float(c_sector) * TAU / ClassicRules.SECTORS
		if fp.cpu_btn < 0:
			var k: int = posmod(c_sector - goal_sector + 16, ClassicRules.SECTORS) - 16
			_classic_cpu_carrier_decide(fp, side, goal_pos, c_threat, k)
		fp.set_ai_state("CARRY_DRIVE" if fp.cpu_btn < 0 else ("CARRY_SHOOT" if fp.cpu_btn == 0 else "CARRY_PASS"), fp.position + c_dir * 3.0)
		return c_dir

	if _ball.owner_player == fp:
		fp.ai_tackle_timer = 0.0
		var dist_to_goal: float = fp.position.distance_to(goal_pos)
		var in_front_of_goal: bool = (side == 0 and fp.position.z < 15.6) or (side == 1 and fp.position.z > -15.6)
		var shoot_z: float = 8.5
		var shoot_dist: float = 7.5
		var in_slot: bool = in_front_of_goal and ((side == 0 and fp.position.z > shoot_z) or (side == 1 and fp.position.z < -shoot_z))
		var blocker: FieldPlayer = _enhanced_shot_blocker(fp, goal_pos)
		if in_front_of_goal and (in_slot or dist_to_goal < shoot_dist) and blocker == null:
			if _cpu_shoot_delay[side] <= 0.0:
				fp.set_ai_state("CARRY_SHOOT", goal_pos)
				var aim_corner: float = randf_range(-0.55, 0.55)
				var pwr: float = 0.25 if team_diff == GameState.Difficulty.KID_EASY else randf_range(0.35, 0.85)
				if team_diff == GameState.Difficulty.NORMAL:
					aim_corner = randf_range(-0.88, 0.88)
				elif team_diff == GameState.Difficulty.PRO:
					var opp_gk: Goalkeeper = _away_keeper if side == 0 else _home_keeper
					var open_side: float = -1.0 if opp_gk.position.x >= 0.0 else 1.0
					aim_corner = open_side * randf_range(0.55, 0.95)
				_release_shot(fp, pwr, Vector3(aim_corner, 0.0, attack_z))
				_cpu_shoot_delay[side] = 0.6
				return Vector3.ZERO
		# Pass if pressured by opponent and an open lane exists
		var opps: Array[FieldPlayer] = _away_players if side == 0 else _home_players
		var nearest_opp: FieldPlayer = _find_closest_player(opps, fp.position)
		var in_own_zone: bool = (side == 0 and fp.position.z < -8.0) or (side == 1 and fp.position.z > 8.0)
		var pass_press_dist: float = 4.5 if in_own_zone else 2.6
		var pass_rate: float = 6.0 if in_own_zone else 2.8
		if nearest_opp != null and nearest_opp.position.distance_to(fp.position) < pass_press_dist and _cpu_pass_delay[side] <= 0.0:
			if randf() < pass_rate * delta:
				var open_mate: FieldPlayer = _find_open_ai_pass_target(side, fp, opps)
				if open_mate != null:
					fp.set_ai_state("CARRY_PASS", open_mate.position)
					var aim_dir: Vector3 = open_mate.position - fp.position
					aim_dir.y = 0.0
					_handle_pass_or_switch(side, fp, aim_dir.normalized())
					_cpu_pass_delay[side] = 0.65
					return Vector3.ZERO
		var drive_x: float = clampf(-fp.position.x * 0.3, -2.5, 2.5)
		if in_own_zone and nearest_opp != null and nearest_opp.position.distance_to(fp.position) < 5.0:
			drive_x = clampf(fp.position.x + (3.2 if fp.position.x >= nearest_opp.position.x else -3.2), -6.5, 6.5)
		var drive_target := Vector3(drive_x, 0.0, attack_z * 12.5)
		if blocker != null and in_front_of_goal and dist_to_goal < 9.0:
			# Shooting lane blocked close to goal: step sideways past the blocker instead of
			# firing into him (avoids a block -> steal -> block loop).
			var away: float = 1.0 if fp.position.x >= blocker.position.x else -1.0
			if absf(fp.position.x + away * 2.5) > 5.5:
				away = -away
			drive_target = Vector3(fp.position.x + away * 2.5, 0.0, fp.position.z)
		var steer_target: Vector3 = _steer_around_goals(fp.position, drive_target)
		fp.set_ai_state("CARRY_DRIVE", steer_target)
		var drive: Vector3 = steer_target - fp.position
		drive.y = 0.0
		return drive.normalized() if drive.length() > 0.2 else Vector3.ZERO

	# Defending or chasing loose ball
	var owner_side: int = -1
	if _ball.owner_player != null and _ball.owner_player.has_method("get_team_side"):
		owner_side = _ball.owner_player.get_team_side()

	if is_chaser and owner_side != side and is_classic_ai:
		# 0x40FB1F: the CPU's selected player heads along his delayed snapshot of the angle to
		# the ball (whoever has it, the opposing keeper included); goals are left to the
		# avoidance pass. 0x40FB5B: an opposing field player has it and the ball is < 1.5 m
		# away -> hold button 2.
		var a: float = fp.snapshot_angle()
		var c_dir := Vector3(cos(a), 0.0, sin(a))
		var c_carrier: FieldPlayer = _ball.owner_player as FieldPlayer
		if c_carrier != null and fp.cpu_btn < 0 \
				and Vector2(_ball.position.x - fp.position.x, _ball.position.z - fp.position.z).length() < ClassicRules.TACKLE_REACH:
			# 0x40FBD6 reads the carrier's field 0x451828: his distance to the goal at
			# z = +16.5 (goal table 0x43D2A8, 32-byte stride) whatever his team, so the
			# away CPU tackles hardest near its own goal, the home CPU near the far one.
			var hold_goal := Vector3(0.0, 0.0, 16.5)
			_classic_start_cpu_button(fp, 2, ClassicRules.cpu_tackle_hold(c_carrier.position.distance_to(hold_goal)), c_carrier)
		fp.set_ai_state("CHASE_BALL", fp.position + c_dir * 2.0)
		return c_dir

	if is_chaser and owner_side != side:
		if _ball.owner_player is Goalkeeper:
			fp.ai_tackle_timer = 0.0
			var backoff_z: float = -12.0 if owner_side == 0 else 12.0
			var backoff_pt := Vector3(clampf(fp.position.x, -3.5, 3.5), 0.0, backoff_z)
			var to_b: Vector3 = backoff_pt - fp.position
			to_b.y = 0.0
			if to_b.length() > 0.6:
				fp.set_ai_state("BACKOFF_CREASE", backoff_pt)
				return to_b.normalized() * 0.9
			fp.set_ai_state("WAIT_OUTLET", backoff_pt)
			return Vector3.ZERO

		if _ball.owner_player is FieldPlayer:
			var carrier: FieldPlayer = _ball.owner_player
			var chase_pt: Vector3 = _steer_around_goals(fp.position, carrier.position.lerp(_ball.position, 0.35))
			var d: Vector3 = chase_pt - fp.position
			d.y = 0.0
			var reach: float = 1.20
			var carrier_dist: float = Vector2(carrier.position.x - fp.position.x, carrier.position.z - fp.position.z).length()
			if fp.steal_stun_timer <= 0.0 and carrier.possession_shield_timer <= 0.0 and carrier_dist < reach - 0.05 and fp.tackle_cooldown <= 0.0:
				fp.ai_tackle_timer += delta
				var tackle_delay: float = 0.55 if team_diff == GameState.Difficulty.KID_EASY else (0.25 if team_diff == GameState.Difficulty.NORMAL else 0.10)
				if fp.ai_tackle_timer >= tackle_delay:
					fp.ai_tackle_timer = 0.0
					fp.set_ai_state("CHASE_TACKLE", carrier.position)
					_handle_tackle(fp)
					return d.normalized() if d.length() > 0.12 else Vector3.ZERO
			else:
				fp.ai_tackle_timer = maxf(0.0, fp.ai_tackle_timer - delta * 2.0)
			fp.set_ai_state("CHASE_BALL", chase_pt)
			return d.normalized() if d.length() > 0.12 else Vector3.ZERO

		fp.ai_tackle_timer = 0.0
		var loose_pt: Vector3 = _steer_around_goals(fp.position, _ball.position)
		var d_loose: Vector3 = loose_pt - fp.position
		d_loose.y = 0.0
		fp.set_ai_state("CHASE_BALL", loose_pt)
		return d_loose.normalized() if d_loose.length() > 0.08 else Vector3.ZERO

	fp.ai_tackle_timer = 0.0
	if is_classic_ai:
		return _classic_offball_move(fp, side, owner_side)

	# Support positioning shifted toward ball (with hysteresis to prevent state jitter)
	var ball_shift := Vector3(_ball.position.x * 0.28, 0.0, _ball.position.z * 0.42)
	var target: Vector3 = fp.home_anchor + ball_shift
	target.x = clampf(target.x, -8.0, 8.0)
	target.z = clampf(target.z, -14.8, 14.8)
	var to_t: Vector3 = target - fp.position
	to_t.y = 0.0
	var hold_thresh: float = 1.10 if fp.ai_state == "SUPPORT_HOLD" else 0.55
	if to_t.length() < hold_thresh:
		fp.set_ai_state("SUPPORT_HOLD", target)
		return Vector3.ZERO
	fp.set_ai_state("SUPPORT_MOVE", target)
	return to_t.normalized() * 0.85


## Enhanced: the nearest opposing field player standing in the shooting lane from the
## carrier to the goal mouth (within 0.7 m of the line, in front of the shooter), or null.
func _enhanced_shot_blocker(fp: FieldPlayer, goal_pos: Vector3) -> FieldPlayer:
	var a := Vector2(fp.position.x, fp.position.z)
	var b := Vector2(goal_pos.x, goal_pos.z)
	var ab: Vector2 = b - a
	var len2: float = ab.length_squared()
	if len2 < 0.01:
		return null
	var best: FieldPlayer = null
	var best_t: float = 2.0
	for o in (_away_players if fp.team_side == 0 else _home_players):
		var p := Vector2(o.position.x, o.position.z)
		var t: float = (p - a).dot(ab) / len2
		if t <= 0.0 or t >= 1.0:
			continue
		if (a + ab * t).distance_to(p) < 0.7 and t < best_t:
			best_t = t
			best = o
	return best


## Classic off-ball run (0x40FCE8..0x41005D): walk to the formation-0 spot interpolated by
## ball z, shifted by ball x; mates of the carrier whose lane is blocked run 90 deg off it
## for 1.5 s of every 4 s.
## The teammate nearest the selected player covers the selected player's slot (0x40FDA5).
## CLASSIC-APPROX: a human team's chosen formation and tactic shift (0x45FB00) are not
## implemented (formation 0 for everyone).
func _classic_offball_move(fp: FieldPlayer, side: int, owner_side: int) -> Vector3:
	var owner_team: int = owner_side
	if _ball.owner_player == null:
		owner_team = _ball.last_touch_team
	var t: float = ClassicRules.formation_t(_ball.position.z, side, owner_team, _duel_active)
	var slot: int = fp.player_idx
	var sel: FieldPlayer = _classic_selected(side)
	if sel != null and sel != fp:
		var near: Node3D = _home_keeper if side == 0 else _away_keeper
		var near_d: float = near.position.distance_to(sel.position)
		for m in (_home_players if side == 0 else _away_players):
			if m != sel and m.position.distance_to(sel.position) < near_d:
				near = m
				near_d = m.position.distance_to(sel.position)
		if near == fp and near_d < ClassicRules.COVER_SLOT_DIST:
			slot = sel.player_idx
	var target: Vector3 = ClassicRules.formation_target(0, slot, side, t, _ball.position.x)
	var to_t: Vector3 = target - fp.position
	to_t.y = 0.0
	var m: float = ClassicRules.offball_speed_factor(to_t.length())
	if m <= 0.0:
		fp.set_ai_state("SUPPORT_HOLD", target)
		return Vector3.ZERO
	var dir: Vector3 = to_t.normalized()
	var carrier: FieldPlayer = _ball.owner_player as FieldPlayer
	if carrier != null and owner_side == side and carrier != fp \
			and posmod(int(_classic_ticks), ClassicRules.GET_OPEN_PERIOD_TICKS) < ClassicRules.GET_OPEN_ACTIVE_TICKS:
		var threat: Array = _classic_threat_for(carrier)
		if threat[ClassicRules.sector_of(carrier.position, fp.position)] > ClassicRules.GET_OPEN_THREAT:
			var lane: Vector3 = fp.position - carrier.position
			var a: float = atan2(lane.z, lane.x) + PI * 0.5
			var c: float = cos(a)
			if (c < 0.0 and fp.position.x < -ClassicRules.GET_OPEN_EDGE_X) or (c >= 0.0 and fp.position.x > ClassicRules.GET_OPEN_EDGE_X):
				a += PI
			dir = Vector3(cos(a), 0.0, sin(a))
			fp.set_ai_state("GET_OPEN", fp.position + dir * 2.0)
			return dir * m
	fp.set_ai_state("SUPPORT_MOVE", target)
	return dir * m


func _check_loose_ball_pickup() -> void:
	if _ball.owner_player != null or _ball.goal_locked or (_ball.pickup_cooldown > 0.0 and _ball.last_touch_player == null):
		return
	if GameState.is_classic_mode():
		_classic_check_reception()
		return
	if _ball.position.y > 0.55:
		return

	var all_fp: Array[FieldPlayer] = _home_players + _away_players
	var best: FieldPlayer = null
	var best_d: float = 999.0
	var is_classic: bool = GameState.is_classic_mode()
	for fp in all_fp:
		if fp.steal_stun_timer > 0.0:
			continue
		if _ball.pickup_cooldown > 0.0 and fp == _ball.last_touch_player:
			continue
		var is_team_pass: bool = (not is_classic and not _ball.is_shot_in_flight and _ball.last_touch_team == fp.team_side and _ball.last_touch_player != fp)
		var pickup_r: float = 1.05 if is_team_pass else 0.88
		var d: float = Vector2(fp.position.x - _ball.position.x, fp.position.z - _ball.position.z).length()
		if d < pickup_r and d < best_d:
			best_d = d
			best = fp
	if best != null and _ball.is_shot_in_flight and best.team_side != _ball.last_touch_team \
			and Vector2(_ball.vel.x, _ball.vel.z).length() > 12.0:
		# A hard shot into a field player is a block, not a clean take: it bounces off with
		# a random heading and becomes a loose ball.
		var spd: float = Vector2(_ball.vel.x, _ball.vel.z).length() * randf_range(0.2, 0.4)
		var heading: float = atan2(_ball.vel.x, _ball.vel.z) + PI + randf_range(-1.2, 1.2)
		_ball.release_with_velocity(Vector3(sin(heading) * spd, 0.0, cos(heading) * spd), best, false)
		BugReporter.log_event("ball", "block", {"player": best.get_debug_id()})
		AudioManager.play_sfx("bounce", -4.0)
		return
	if best != null:
		_ball.owner_player = best
		_ball.last_touch_player = best
		_ball.last_touch_team = best.team_side
		_ball.is_shot_in_flight = false
		best.possession_shield_timer = 0.0 if is_classic else 0.50
		BugReporter.log_event("ball", "pickup", {
			"player": best.get_debug_id(),
			"team": best.team_side,
			"pos": [snappedf(_ball.position.x, 0.01), snappedf(_ball.position.z, 0.01)],
		})
		if best.team_side == 0 and not _is_ai_vs_ai():
			_set_p1_controlled(best)
		elif GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
			_set_p2_controlled(best)
		if not best.is_human_controlled:
			if is_classic:
				_cpu_pass_delay[best.team_side] = maxf(_cpu_pass_delay[best.team_side], 0.45)
			else:
				var in_own_zone: bool = (best.team_side == 0 and best.position.z < -8.0) or (best.team_side == 1 and best.position.z > 8.0)
				_cpu_pass_delay[best.team_side] = maxf(_cpu_pass_delay[best.team_side], 0.15 if in_own_zone else 0.35)


func _handle_pass_or_switch(side: int, actor: FieldPlayer, aim_vec: Vector3, hold: float = 0.0) -> void:
	var mates: Array[FieldPlayer] = _home_players if side == 0 else _away_players
	if _ball.owner_player == actor:
		# Find best teammate aligned with aim_vec (forgiving cone on KID_EASY)
		var dir: Vector3 = aim_vec if aim_vec.length() > 0.2 else actor.facing_dir
		dir = Vector3(dir.x, 0.0, dir.z).normalized()
		if GameState.is_classic_mode():
			_classic_release_pass(side, actor, dir, hold)
			return
		var best_mate: FieldPlayer = null
		var best_score: float = -999.0
		for m in mates:
			if m == actor:
				continue
			var to_m: Vector3 = m.position - actor.position
			to_m.y = 0.0
			var dist: float = to_m.length()
			if dist < 0.5:
				continue
			var align: float = dir.dot(to_m / dist)
			var score: float = align * 2.2 - dist * 0.05
			if score > best_score:
				best_score = score
				best_mate = m
		var pass_dir: Vector3 = dir
		var pass_spd: float = 15.0
		if best_mate != null:
			var raw_dist: float = actor.position.distance_to(best_mate.position)
			var est_t: float = clampf(raw_dist / 17.0, 0.06, 0.50)
			var target_pt: Vector3 = best_mate.position + best_mate.vel * (est_t * 0.65)
			target_pt.x = clampf(target_pt.x, -(FloorballBall.RINK_HALF_X - 0.8), FloorballBall.RINK_HALF_X - 0.8)
			target_pt.z = clampf(target_pt.z, -(FloorballBall.RINK_HALF_Z - 0.8), FloorballBall.RINK_HALF_Z - 0.8)
			var lead: Vector3 = target_pt - actor.position
			lead.y = 0.0
			pass_dir = lead.normalized() if lead.length() > 0.05 else dir
			pass_spd = clampf(lead.length() * 0.95 + 10.5, 12.5, 22.0)
			if side == 0 and not _is_ai_vs_ai():
				_set_p1_controlled(best_mate)
			elif GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
				_set_p2_controlled(best_mate)
		_stats["passes"][side] += 1
		actor.facing_dir = pass_dir
		actor.trigger_shot_anim("shotlow")
		var pass_vy: float = 0.15
		_ball.release_with_velocity(pass_dir * pass_spd + Vector3(0.0, pass_vy, 0.0), actor, false)
		BugReporter.log_event("player", "pass", {
			"from": actor.get_debug_id(),
			"to": best_mate.get_debug_id() if best_mate != null else "open",
			"speed": snappedf(pass_spd, 0.01),
			"is_human": actor.is_human_controlled,
		})
		AudioManager.play_sfx("shot1", -3.0)
		if randf() < 0.35:
			AudioManager.play_commentator("pass")
	else:
		# Switch to teammate closest to ball (Classic 0x40EF17: closest field player overall,
		# which may be the current one; not during a centre faceoff)
		if _dead_ball and _restart_team < 0:
			return
		var next_fp: FieldPlayer = _find_closest_player(mates, _ball.position, null if GameState.is_classic_mode() else actor)
		if next_fp != null:
			BugReporter.log_event("player", "switch_player", {
				"from": actor.get_debug_id(),
				"to": next_fp.get_debug_id(),
				"slot": 1 if side == 0 else 2,
			})
			if side == 0 and not _is_ai_vs_ai():
				_set_p1_controlled(next_fp)
			elif GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
				_set_p2_controlled(next_fp)


## Classic pass, 0x40EB15..0x40EF31. Speed from stat1 and hold (0x40EC49). A tap
## (hold <= 0.15 s) goes straight along the passer's heading; a held pass aims down the
## lane to the receiver (ClassicRules.pass_receiver, own keeper if none qualifies) and
## leads him. Control stays on the passer until someone receives (0x40EEEC, 0x411AE9).
func _classic_release_pass(side: int, actor: FieldPlayer, dir: Vector3, hold: float) -> void:
	var mates: Array[FieldPlayer] = _home_players if side == 0 else _away_players
	var heading: float = atan2(dir.z, dir.x)
	var spd: float = ClassicRules.pass_speed(actor.classic_stats, hold)
	var receiver: Node3D = null
	if hold > ClassicRules.PASS_LEAD_HOLD:
		receiver = ClassicRules.pass_receiver(actor.position, heading, mates, _classic_threat_for(actor), actor)
		if receiver == null:
			receiver = _home_keeper if side == 0 else _away_keeper
		var to_r := Vector3(receiver.position.x - actor.position.x, 0.0, receiver.position.z - actor.position.z)
		var r_vel: Vector3 = (receiver as FieldPlayer).vel if receiver is FieldPlayer else Vector3.ZERO
		heading = ClassicRules.pass_lead_heading(atan2(to_r.z, to_r.x), r_vel, to_r.length(), spd)
	var pass_dir := Vector3(cos(heading), 0.0, sin(heading))
	_stats["passes"][side] += 1
	actor.facing_dir = pass_dir
	actor.trigger_shot_anim("shotlow")
	_ball.release_with_velocity(pass_dir * spd + Vector3(0.0, ClassicRules.pass_vy(actor.classic_stats, spd, false), 0.0), actor, false)
	BugReporter.log_event("player", "pass", {
		"from": actor.get_debug_id(),
		"to": receiver.get_debug_id() if receiver != null and receiver.has_method("get_debug_id") else "heading",
		"speed": snappedf(spd, 0.01),
		"hold": snappedf(hold, 0.01),
		"is_human": actor.is_human_controlled,
	})
	AudioManager.play_sfx("shot1", -3.0)
	if randf() < 0.35:
		AudioManager.play_commentator("pass")


func _handle_tackle(actor: FieldPlayer, hold: float = -1.0) -> void:
	if _dead_ball:
		return
	if GameState.is_classic_mode() and not actor.classic_stats.is_empty():
		_classic_tackle(actor, hold if hold >= 0.0 else CLASSIC_HUMAN_TACKLE_HOLD)
		return
	if actor.tackle_cooldown > 0.0:
		return
	actor.tackle_cooldown = 0.55
	actor.trigger_shot_anim("shotlow")
	AudioManager.play_sfx("slash", -4.0)

	var hit_victim: String = ""
	var actor_diff: GameState.Difficulty = _get_team_difficulty(actor.team_side)
	var reach: float = 1.20
	if actor.team_side == 0 and not _is_ai_vs_ai() and actor_diff == GameState.Difficulty.KID_EASY:
		reach = 1.45
	if _ball.owner_player != null and _ball.owner_player is FieldPlayer:
		var carrier: FieldPlayer = _ball.owner_player
		if carrier.team_side != actor.team_side and carrier.possession_shield_timer <= 0.0 and carrier.position.distance_to(actor.position) < reach:
			hit_victim = carrier.get_debug_id()
			carrier.steal_stun_timer = 0.65
			actor.possession_shield_timer = 0.0 if GameState.is_classic_mode() else 0.50
			_ball.owner_player = actor
			_ball.last_touch_player = actor
			_ball.last_touch_team = actor.team_side
			_stats["steals"][actor.team_side] += 1
			if actor.team_side == 0 and not _is_ai_vs_ai():
				_set_p1_controlled(actor)
			elif GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
				_set_p2_controlled(actor)
			if not actor.is_human_controlled:
				_cpu_shoot_delay[actor.team_side] = maxf(_cpu_shoot_delay[actor.team_side], 0.35)
				_cpu_pass_delay[actor.team_side] = maxf(_cpu_pass_delay[actor.team_side], 0.45)
			AudioManager.play_sfx("shot1", -2.0)
	BugReporter.log_event("player", "tackle", {
		"actor": actor.get_debug_id(),
		"hit": not hit_victim.is_empty(),
		"victim": hit_victim if not hit_victim.is_empty() else "none",
		"is_human": actor.is_human_controlled,
	})


func _release_shot(shooter: FieldPlayer, charge: float, steer: Vector3, hold_override: float = -1.0) -> void:
	if _ball.owner_player != shooter:
		return
	if GameState.is_classic_mode() and not shooter.classic_stats.is_empty():
		_classic_release_shot(shooter, hold_override if hold_override >= 0.0 else charge * CLASSIC_FULL_HOLD)
		return
	var attack_z: float = 1.0 if shooter.team_side == 0 else -1.0
	var target_x: float = clampf(steer.x * 0.72, -0.72, 0.72)
	var target_pt := Vector3(target_x, 0.0, attack_z * 16.53)
	var flat_dir: Vector3 = (target_pt - shooter.position)
	flat_dir.y = 0.0
	if flat_dir.length() < 0.2:
		flat_dir = Vector3(0.0, 0.0, attack_z)
	else:
		flat_dir = flat_dir.normalized()

	# Blend slight player manual aim if human-controlled and facing away from own half
	if shooter.is_human_controlled and steer.length() > 0.2 and flat_dir.z * attack_z > 0.0:
		flat_dir = flat_dir.lerp(Vector3(steer.x, 0.0, steer.z).normalized(), 0.22).normalized()

	var spd: float = lerpf(16.5, 26.5, charge) * (0.88 + shooter.skill * 0.22)
	var vy: float = lerpf(0.6, 3.6, charge)
	var kind: String = "shotlow"
	if charge > 0.65:
		kind = "shothigh"
	elif charge > 0.30:
		kind = "shotmed"

	_stats["shots"][shooter.team_side] += 1
	shooter.facing_dir = flat_dir
	shooter.trigger_shot_anim(kind)
	_ball.release_with_velocity(flat_dir * spd + Vector3(0.0, vy, 0.0), shooter, true)
	BugReporter.log_event("player", "shot", {
		"shooter": shooter.get_debug_id(),
		"charge": snappedf(charge, 0.01),
		"speed": snappedf(spd, 0.01),
		"is_human": shooter.is_human_controlled,
		"pos": [snappedf(shooter.position.x, 0.01), snappedf(shooter.position.z, 0.01)],
	})
	AudioManager.play_sfx("shot2" if charge > 0.3 else "shot1", -1.0)
	if charge > 0.5 and randf() < 0.45:
		AudioManager.play_commentator("snyggt")


# ---------------------------------------------------------------------------
# Classic (1997) rules — formulas live in ClassicRules with Floorball.exe addresses.
# ---------------------------------------------------------------------------

func _classic_start_cpu_button(fp: FieldPlayer, btn: int, hold: float, target: Node = null) -> void:
	fp.cpu_btn = btn
	fp.cpu_btn_hold = hold
	fp.cpu_btn_t = 0.0
	fp.cpu_btn_target = target


## Advances the CPU's held button (0x40F57F..0x40F603). Returns true when an action fired.
func _classic_tick_cpu_button(fp: FieldPlayer, side: int, delta: float) -> bool:
	var btn: int = fp.cpu_btn
	var owns: bool = _ball.owner_player == fp
	# Shoot/pass need the ball; tackle needs an opponent carrier. Otherwise the press lapses.
	if (btn <= 1 and not owns) or (btn == 2 and (owns or _ball.owner_player == null)):
		fp.cpu_btn = -1
		return false
	fp.cpu_btn_t += delta
	if fp.cpu_btn_t < fp.cpu_btn_hold:
		return false
	var hold: float = fp.cpu_btn_hold
	var target: Node = fp.cpu_btn_target
	fp.cpu_btn = -1
	fp.cpu_btn_target = null
	match btn:
		0:
			_release_shot(fp, 0.0, Vector3.ZERO, hold)
		1:
			# 0x40EB77: the receiver is picked from the carrier's wanted heading (his dribble
			# direction), not from the mate that triggered the press.
			var a: float = fp.classic_wanted_heading
			_handle_pass_or_switch(side, fp, Vector3(cos(a), 0.0, sin(a)), hold)
		2:
			_handle_tackle(fp, hold)
	return true


func _classic_threat_for(fp: FieldPlayer) -> Array:
	var opps: Array = []
	opps.append_array(_away_players if fp.team_side == 0 else _home_players)
	opps.append(_away_keeper if fp.team_side == 0 else _home_keeper)
	return ClassicRules.build_threat_table(fp.position, opps)


## CPU carrier decision, 0x40F855..0x40FB1A: first teammate (index order) whose lane is
## open (ClassicRules.pass_lane_open), within ~100 deg of the facing and 14 m -> pass;
## otherwise shoot when in front of the goal line and within 14.4 m of the goal, or from
## anywhere in the last 3.5 s of a period (not in sudden death).
## The loop runs over player index 0..5, so the own keeper is looked at first; the pass
## itself then goes to the field player best aligned with that direction (0x40EB15).
## A free-hit taker past 6.5 s passes to the first mate that fails the normal test
## (0x40F904 sits inside the loop), which in practice is the keeper's direction.
func _classic_cpu_carrier_decide(fp: FieldPlayer, side: int, goal_pos: Vector3, threat: Array, dribble_k: int) -> void:
	var mates: Array[FieldPlayer] = _home_players if side == 0 else _away_players
	var free_hit: bool = _dead_ball and _dead_ready
	var f: float = 1.0
	if free_hit and _restart_team == side:
		# 0x40F7B5: decide only in the first 0.1 s of every 2 s of the restart timer, with f 1.5.
		if fmod(_dead_t, ClassicRules.CPU_RESTART_DECIDE_PERIOD) >= ClassicRules.CPU_RESTART_DECIDE_WINDOW:
			return
		# CLASSIC-APPROX: the original also runs the taker at stat5 * 8 * 1.5 on these ticks
		# (0x40F50C); that speed factor is not applied here.
		f = ClassicRules.CPU_RESTART_F
	var in_front: bool = absf(fp.position.z) < ClassicRules.GOAL_LINE_Z
	# 0x40F7F1: open play, open dribble lane, in front of the goal line, held <= 4 s -> no pass.
	var skip_pass: bool = not free_hit and absi(dribble_k) <= ClassicRules.CPU_NO_PASS_MAX_K \
			and in_front and fp.classic_possession_t <= ClassicRules.CPU_NO_PASS_POSSESSION_T
	# 0x40F904: forced pass after 6.5 s only on a ball-out restart (match_phase 1).
	var forced_pass: bool = free_hit and not _restart_is_foul and _dead_t > ClassicRules.CPU_FORCE_PASS_HOLD_T
	if not skip_pass:
		var to_goal_a: float = atan2(goal_pos.z - fp.position.z, goal_pos.x - fp.position.x)
		var candidates: Array[Node3D] = [_home_keeper if side == 0 else _away_keeper]
		candidates.append_array(mates)
		for m in candidates:
			if m == fp:
				continue
			var to_m := Vector2(m.position.x - fp.position.x, m.position.z - fp.position.z)
			var dist: float = to_m.length()
			var lane: float = atan2(to_m.y, to_m.x)
			var ok: bool = ClassicRules.pass_lane_open(threat, ClassicRules.sector_of(fp.position, m.position), side, f) \
					and absf(wrapf(to_goal_a - lane, -PI, PI)) < ClassicRules.CPU_PASS_MAX_ANGLE \
					and dist < ClassicRules.CPU_PASS_MAX_DIST * f
			if ok or forced_pass:
				_classic_start_cpu_button(fp, 1, ClassicRules.cpu_pass_hold(dist), m)
				return
	var d_goal: float = fp.position.distance_to(goal_pos)
	var desperate: bool = not _sudden_death and _clock < ClassicRules.CPU_DESPERATION_TIME
	if (in_front and (d_goal < ClassicRules.CPU_SHOOT_DIST or desperate
			or (free_hit and _dead_t > ClassicRules.CPU_FORCE_SHOT_HOLD_T))) \
			or (free_hit and _dead_t > ClassicRules.CPU_FORCE_ANY_HOLD_T):
		_classic_start_cpu_button(fp, 0, ClassicRules.cpu_shot_hold(d_goal))


## Shot, 0x40E1DE..0x40E4D7: aimed from the ball at the goal centre (angle 0x4636A0 - 4*team,
## computed at 0x412882 as atan2(goal_z - ball_z, -ball_x)) with a stat0-dependent error.
## The stick direction does not steer it and the shooter's heading is left alone.
func _classic_release_shot(shooter: FieldPlayer, hold: float) -> void:
	var attack_z: float = 1.0 if shooter.team_side == 0 else -1.0
	var to_goal := Vector3(-_ball.position.x, 0.0, attack_z * ClassicRules.GOAL_LINE_Z - _ball.position.z)
	var spd: float = ClassicRules.shot_speed(shooter.classic_stats, hold)
	# The original's angle runs from +x towards +z; atan2(x, z) runs the other way, so the
	# offset (including its -speed bias) is subtracted for both teams.
	var heading: float = atan2(to_goal.x, to_goal.z) - ClassicRules.shot_aim_offset(shooter.classic_stats, spd)
	var flat_dir := Vector3(sin(heading), 0.0, cos(heading))
	var vy: float = ClassicRules.shot_vy(spd)
	var charge: float = clampf(hold / CLASSIC_FULL_HOLD, 0.0, 1.0)
	var kind: String = "shothigh" if charge > 0.65 else ("shotmed" if charge > 0.30 else "shotlow")
	_stats["shots"][shooter.team_side] += 1
	shooter.trigger_shot_anim(kind)
	_ball.release_with_velocity(flat_dir * spd + Vector3(0.0, vy, 0.0), shooter, true)
	BugReporter.log_event("player", "shot", {
		"shooter": shooter.get_debug_id(),
		"hold": snappedf(hold, 0.01),
		"speed": snappedf(spd, 0.01),
		"is_human": shooter.is_human_controlled,
		"pos": [snappedf(shooter.position.x, 0.01), snappedf(shooter.position.z, 0.01)],
	})
	AudioManager.play_sfx("shot2" if spd > 14.0 else "shot1", -1.0)
	if charge > 0.5 and randf() < 0.45:
		AudioManager.play_commentator("snyggt")


## Tackle, 0x40E4E6..0x40EAD4.
func _classic_tackle(actor: FieldPlayer, hold: float) -> void:
	# No cooldown: the original fires on every button-2 release (0x40E4E6).
	actor.trigger_shot_anim("shotlow")
	AudioManager.play_sfx("slash", -4.0)
	var outcome: String = "miss"
	var carrier: FieldPlayer = _ball.owner_player as FieldPlayer
	# 0x40E586: no tackle while a restart is on (0x45E180).
	if carrier != null and not _dead_ball and carrier.team_side != actor.team_side \
			and Vector2(_ball.position.x - actor.position.x, _ball.position.z - actor.position.z).length() < ClassicRules.TACKLE_REACH:
		var actor_cpu: bool = not _classic_side_is_human(actor.team_side)
		if ClassicRules.tackle_connects(actor.classic_stats, hold, actor_cpu, _classic_side_holding(carrier.team_side)):
			if ClassicRules.tackle_steals(actor.classic_stats, actor_cpu, not _classic_side_is_human(carrier.team_side)):
				outcome = "steal"
				_ball.owner_player = actor
				_ball.last_touch_player = actor
				_ball.last_touch_team = actor.team_side
				_stats["steals"][actor.team_side] += 1
				if actor.team_side == 0 and not _is_ai_vs_ai():
					_set_p1_controlled(actor)
				elif GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
					_set_p2_controlled(actor)
				AudioManager.play_sfx("shot1", -2.0)
			else:
				# Failed steal: ball poked loose (0x40E72F).
				outcome = "poke"
				var foul_spot: Vector3 = _ball.position  # saved at 0x40E8DE before the ball moves
				var heading: float = atan2(actor.facing_dir.x, actor.facing_dir.z) + ClassicRules.poke_heading_offset()
				var spd: float = ClassicRules.poke_speed(hold)
				_ball.release_with_velocity(Vector3(sin(heading) * spd, minf(ClassicRules.MAX_BALL_VY, spd * 0.7), cos(heading) * spd), actor, false, ClassicRules.ACTION_POKE)
				AudioManager.play_sfx("shot1", -4.0)
				if ClassicRules.poke_is_foul(hold):
					# 0x40E8CC: foul -> match_phase 2, free hit at the spot to the fouled team
					# (0x40E91D: 1 - last touch, which is the tackler after the poke).
					outcome = "foul"
					AudioManager.play_sfx("whist", -2.0)
					_classic_begin_dead_ball(ClassicRules.faceoff_spot(foul_spot), carrier.team_side, true)
	BugReporter.log_event("player", "tackle", {
		"actor": actor.get_debug_id(),
		"hit": outcome != "miss",
		"outcome": outcome,
		"hold": snappedf(hold, 0.01),
		"is_human": actor.is_human_controlled,
	})


## Obstacle lists for ClassicRules.apply_avoidance (0x41074C..0x410B32).
func _classic_build_avoidance() -> void:
	var everyone: Array = []
	everyone.append_array(_home_players)
	everyone.append_array(_away_players)
	everyone.append(_home_keeper)
	everyone.append(_away_keeper)
	var owner_team: int = -1
	if _ball.owner_player != null and _ball.owner_player.has_method("get_team_side"):
		owner_team = _ball.owner_player.get_team_side()
	var restart_on: bool = _dead_ball or (_phase == MatchPhase.FACEOFF and _duel_active)
	for fp in _home_players + _away_players:
		var obs: Array = []
		fp.classic_speed_cap = -1.0
		fp.classic_avoid = obs
		# 0x410776..0x4107A8: the selected player taking the restart (both centres at a
		# centre faceoff) skips the whole avoidance pass.
		var is_taker: bool = fp == _dead_walker[fp.team_side] and (_restart_team < 0 or _restart_team == fp.team_side)
		if restart_on and is_taker:
			continue
		var selected: Node = _classic_selected(fp.team_side)
		for other in everyone:
			if other == fp:
				continue
			var d: float = Vector2(other.position.x - fp.position.x, other.position.z - fp.position.z).length()
			# 0x4107D9: anyone within 0.8 m; the own team's selected player within 2.4 m.
			if d < ClassicRules.AVOID_PLAYER_R or (other == selected and d < ClassicRules.AVOID_CONTROLLED_R):
				obs.append(other.position)
		# 0x4108F8: a goal within 2 m; both goals at any distance while the opposing keeper
		# holds the ball (owner index 0) and the player is within 3.5 m of the goal his team
		# attacks (field 0x451828 - 8*team).
		var attack_goal := Vector3(0.0, 0.0, ClassicRules.GOAL_LINE_Z * (1.0 if fp.team_side == 0 else -1.0))
		var near_attack: bool = owner_team == 1 - fp.team_side and _ball.owner_player is Goalkeeper \
				and Vector2(fp.position.x - attack_goal.x, fp.position.z - attack_goal.z).length() < ClassicRules.AVOID_GOAL_DEFEND_R
		for gz in [-ClassicRules.GOAL_LINE_Z, ClassicRules.GOAL_LINE_Z]:
			var g := Vector3(0.0, 0.0, gz)
			if near_attack or Vector2(fp.position.x, fp.position.z - gz).length() < ClassicRules.AVOID_GOAL_R:
				obs.append(g)
		# 0x410A67: during a restart everyone but the taker steers clear of the ball and
		# walks at most 1.5 m/s inside 3.5 m.
		if _dead_ball and Vector2(_ball.position.x - fp.position.x, _ball.position.z - fp.position.z).length() < ClassicRules.RESTART_CLEAR_R:
			obs.append(Vector3(_ball.position.x, 0.0, _ball.position.z))
			fp.classic_speed_cap = ClassicRules.RESTART_CLEAR_SPEED


func _classic_begin_dead_ball(spot: Vector3, team: int, is_foul: bool = false) -> void:
	_restart_is_foul = is_foul
	_dead_ball = true
	_dead_t = 0.0
	_dead_placed = false
	_dead_ready = false
	_restart_team = team
	_dead_spot = Vector3(spot.x, 0.0, spot.z) if team >= 0 else Vector3.ZERO
	_p1_charging = false
	_p1_charge = 0.0
	_p2_charging = false
	_p2_charge = 0.0
	_cpu_shoot_delay = [0.0, 0.0]
	_cpu_pass_delay = [0.0, 0.0]
	var prev_owner: FieldPlayer = _ball.owner_player as FieldPlayer
	if _ball.owner_player is FieldPlayer:
		_ball.owner_player = null
	for fp in _home_players + _away_players:
		fp.cpu_btn = -1
	for side in range(2):
		var mates: Array[FieldPlayer] = _home_players if side == 0 else _away_players
		if _classic_side_is_human(side):
			_dead_walker[side] = _p1_ctrl if side == 0 else _p2_ctrl
		elif prev_owner != null and prev_owner.team_side == side:
			# A CPU team's selected player is its carrier (0x411AE9) ...
			_dead_walker[side] = prev_owner
		else:
			# ... otherwise its player closest to the ball (0x40FC9C); the selection then
			# stays fixed through the dead ball (auto-switch off, 0x40FC82).
			_dead_walker[side] = _find_closest_player(mates, _ball.position)
	var sub_txt: String = "SUDDEN DEATH!" if _sudden_death else "PERIOD %d" % _period
	_hud.show_banner("FRISLAG!" if team >= 0 else "TEKNING!", sub_txt, 3)
	BugReporter.log_event("match", "dead_ball", {"team": team, "spot": [snappedf(_dead_spot.x, 0.01), snappedf(_dead_spot.z, 0.01)]})


func _classic_end_dead_ball() -> void:
	_dead_ball = false
	_dead_ready = false
	_hud.hide_banner()
	BugReporter.log_event("match", "free_hit", {"team": _restart_team})


func _classic_step_dead_ball(delta: float) -> void:
	_dead_t += delta
	if _dead_ready:
		if _ball.owner_player == null or not (_ball.owner_player is FieldPlayer) \
				or (_ball.owner_player as FieldPlayer).team_side != _restart_team:
			_classic_end_dead_ball()
		return
	if not _dead_placed and _dead_t >= ClassicRules.FACEOFF_DELAY:
		_dead_placed = true
		_ball.reset_center()
		_ball.position = Vector3(_dead_spot.x, 0.0, _dead_spot.z)
		_ball.vel = Vector3.ZERO
		# The banner would hide the spot once the ball is out.
		_hud.hide_banner()
	if _dead_placed and _restart_team < 0 and _dead_t >= ClassicRules.CENTRE_FACEOFF_WAIT:
		for side in range(2):
			if _classic_side_is_human(side):
				_dead_walker[side] = _p1_ctrl if side == 0 else _p2_ctrl
		var ready: bool = true
		for side in range(2):
			var w: FieldPlayer = _dead_walker[side]
			if w == null or Vector2(w.position.x - _ball.position.x, w.position.z - _ball.position.z).length() >= ClassicRules.CENTRE_FACEOFF_REACH:
				ready = false
		if ready:
			_dead_ball = false
			_phase = MatchPhase.FACEOFF
			_duel_active = true
			_duel_whistled = true
			_duel_t = 0.0
			_duel_pressed = [false, false]
			_duel_cpu_at = [-1.0, -1.0]
			_duel_reg = [0.0, 0.0]
			_duel_cpu_hold = [0.0, 0.0]
			_hud.hide_banner()
			AudioManager.play_sfx("whist", -2.0)
			BugReporter.log_event("match", "faceoff_whistle", {"period": _period})


## CPU movement while the ball is dead (0x40F343..0x40F483): the selected player of the
## restart team (both teams at a centre faceoff) walks to the spot, at a centre faceoff to
## z = -0.5 / +0.5 and turns to face the opponent within 0.3 m; everyone else takes the
## formation spot.
func _classic_dead_ball_move(fp: FieldPlayer, side: int) -> Vector3:
	if fp == _dead_walker[side] and (_restart_team < 0 or _restart_team == side):
		var target: Vector3 = _dead_spot
		if _restart_team < 0:
			target.z = float(side) - 0.5
		var to_t := Vector3(target.x - fp.position.x, 0.0, target.z - fp.position.z)
		var m: float = ClassicRules.offball_speed_factor(to_t.length())
		if m <= 0.0:
			if _restart_team < 0:
				fp.facing_dir = Vector3(0.0, 0.0, 1.0 if side == 0 else -1.0)
				fp.position.z = target.z
			fp.set_ai_state("RESTART_SET", target)
			return Vector3.ZERO
		fp.set_ai_state("RESTART_WALK", target)
		return to_t.normalized() * m
	return _classic_offball_move(fp, side, -1)


## The team's selected player (0x45EF90): the human's player, the carrier (0x411AE9), the
## dead-ball walker, else the player closest to the ball (CPU auto-switch, 0x40FC9C).
func _classic_selected(side: int) -> FieldPlayer:
	if _classic_side_is_human(side):
		return _p1_ctrl if side == 0 else _p2_ctrl
	if _dead_ball:
		return _dead_walker[side]
	var carrier: FieldPlayer = _ball.owner_player as FieldPlayer
	if carrier != null and carrier.team_side == side:
		return carrier
	return _find_closest_player(_home_players if side == 0 else _away_players, _ball.position)


## Whether a team is holding its pass or shoot button (the original keeps these timers
## per team, 0x451798 + 24 * team).
func _classic_side_holding(side: int) -> bool:
	if _classic_side_is_human(side):
		var slot: String = "p1" if side == 0 else "p2"
		var charging: bool = _p1_charging if side == 0 else _p2_charging
		return charging or _classic_btn_down.has(slot + "_pass")
	for fp in (_home_players if side == 0 else _away_players):
		if fp.cpu_btn == 0 or fp.cpu_btn == 1:
			return true
	return false


func _classic_side_is_human(side: int) -> bool:
	if _is_ai_vs_ai():
		return false
	return side == 0 or GameState.game_mode == GameState.GameMode.FRIENDLY_2P


## Centre faceoff duel (see ClassicRules.cpu_faceoff_reaction) between the two selected
## players, started from _classic_step_dead_ball once both are in place (0x40C1A3).
func _classic_step_faceoff_duel(delta: float) -> void:
	if not _duel_whistled:
		_phase_timer -= delta
		if _phase_timer > 0.0:
			return
		_duel_whistled = true
		_duel_t = 0.0
		_hud.hide_banner()
		AudioManager.play_sfx("whist", -2.0)
		BugReporter.log_event("match", "faceoff_whistle", {"period": _period})
	_duel_t += delta
	# 0x40B7C0: the period clock runs during a centre faceoff once the referee has whistled.
	if not _sudden_death:
		_clock = maxf(0.0, _clock - delta)
	# CPU (0x40F488..0x40F689): wait (1.3 - stat3)(0.5 + 0.8U) s, press pass for 0.2 s, draw a
	# new wait the tick after, and so on.
	for side in range(2):
		if _classic_side_is_human(side):
			continue
		if _duel_cpu_hold[side] > 0.0:
			_duel_cpu_hold[side] = maxf(0.0, _duel_cpu_hold[side] - delta)
		if _duel_cpu_at[side] < 0.0:
			_duel_cpu_at[side] = _duel_t + ClassicRules.cpu_faceoff_reaction(_duel_centre(side).classic_stats)
		elif _duel_t >= _duel_cpu_at[side] and _duel_cpu_hold[side] <= 0.0:
			_duel_pressed[side] = true
			_duel_cpu_hold[side] = ClassicRules.CPU_FACEOFF_PRESS_HOLD
			_duel_cpu_at[side] = -1.0
	# 0x4103B8: a press only registers on a free register.
	var fresh: Array[bool] = [false, false]
	for side in range(2):
		if _duel_pressed[side] and _duel_reg[side] == 0.0:
			fresh[side] = true
			_duel_reg[side] = ClassicRules.TICK * 0.4  # 0.01
		_duel_pressed[side] = false
	# 0x41042F: a team wins on its fresh press if the other's is not fresh in the same tick and
	# its centre (player 5, field 0x451EC8) is within 1 m of the ball.
	for side in range(2):
		var c: FieldPlayer = _duel_centre(side)
		if fresh[side] and not fresh[1 - side] \
				and Vector2(c.position.x - _ball.position.x, c.position.z - _ball.position.z).length() < ClassicRules.CENTRE_FACEOFF_REACH:
			_classic_win_faceoff(side)
			return
	# 0x40BE97 / 0x4103E3: registers count up and free after 1 s with the button up.
	for side in range(2):
		if _duel_reg[side] > 0.0:
			_duel_reg[side] += delta
			if _duel_reg[side] > 1.0 and not _duel_button_held(side):
				_duel_reg[side] = 0.0


func _duel_centre(side: int) -> FieldPlayer:
	return _dead_walker[side] if _dead_walker[side] != null else (_home_players if side == 0 else _away_players)[2]


func _duel_button_held(side: int) -> bool:
	if _classic_side_is_human(side):
		return Input.is_action_pressed("p1_pass" if side == 0 else "p2_pass")
	return _duel_cpu_hold[side] > 0.0


func _classic_win_faceoff(side: int) -> void:
	var centre: FieldPlayer = _duel_centre(side)
	var own_dir: float = -1.0 if side == 0 else 1.0
	var heading: float = (PI if side == 0 else 0.0) + ClassicRules.faceoff_win_heading_offset()
	var spd: float = ClassicRules.faceoff_win_speed()
	_ball.position = Vector3(_ball.position.x, 0.0, _ball.position.z + own_dir * 1.0)
	_ball.release_with_velocity(Vector3(sin(heading) * spd, 0.0, cos(heading) * spd), centre, false, ClassicRules.ACTION_PASS)
	_duel_active = false
	_phase = MatchPhase.PLAYING
	AudioManager.play_sfx("shot1", -4.0)
	BugReporter.log_event("match", "faceoff_won", {"team": side, "t": snappedf(_duel_t, 0.01)})


## Ball reception for field players, 0x411420..0x411B0B (keepers roll in Goalkeeper).
func _classic_check_reception() -> void:
	if _dead_ball and (not _dead_placed or _restart_team < 0):
		return
	var candidates: Array = []
	for fp in _home_players + _away_players:
		if _dead_ball and fp.team_side != _restart_team:
			continue
		if fp.steal_stun_timer > 0.0:
			continue
		if _ball.pickup_cooldown > 0.0 and fp == _ball.last_touch_player:
			continue
		if not _ball.can_roll_reception(fp):
			continue
		if ClassicRules.reception_blocked(_ball.flight_time, _ball.last_action, fp == _ball.last_touch_player, false):
			continue
		var to_ball := Vector2(_ball.position.x - fp.position.x, _ball.position.z - fp.position.z)
		var d: float = to_ball.length()
		if d >= ClassicRules.reception_reach(_ball.position.y, false):
			_ball.clear_reception(fp)
			continue
		# During a dead ball the angle is not required (0x411515).
		var face := Vector2(fp.facing_dir.x, fp.facing_dir.z)
		if not _dead_ball and d > 0.001 and absf(face.angle_to(to_ball)) >= ClassicRules.reception_half_angle(false):
			_ball.clear_reception(fp)
			continue
		candidates.append([d, fp])
	candidates.sort_custom(func(a, b): return a[0] < b[0])
	for c in candidates:
		var fp: FieldPlayer = c[1]
		_ball.mark_reception_rolled(fp)
		var same_team: bool = _ball.last_touch_team == fp.team_side
		if not ClassicRules.field_player_receives(_ball.position.y, _ball.last_action, same_team, _ball.flight_time):
			continue
		if ClassicRules.own_shot_too_fresh(_ball.flight_time, _ball.last_action, same_team):
			continue
		var own_pass: bool = same_team and _ball.last_action == ClassicRules.ACTION_PASS
		if ClassicRules.reception_deflects(_ball.flight_time, own_pass):
			var spd: float = Vector2(_ball.vel.x, _ball.vel.z).length() * 0.45
			var heading: float = atan2(_ball.vel.x, _ball.vel.z) + ClassicRules.deflect_heading_offset()
			_ball.release_with_velocity(Vector3(sin(heading) * spd, minf(ClassicRules.MAX_BALL_VY, spd * 0.7), cos(heading) * spd), fp, false, ClassicRules.ACTION_POKE)
			BugReporter.log_event("ball", "deflect", {"player": fp.get_debug_id()})
			return
		_ball.owner_player = fp
		_ball.last_touch_player = fp
		_ball.last_touch_team = fp.team_side
		_ball.is_shot_in_flight = false
		_ball.vel = Vector3.ZERO
		fp.possession_shield_timer = 0.0
		fp.cpu_btn = -1
		if _dead_ball:
			_dead_ready = true
		BugReporter.log_event("ball", "pickup", {
			"player": fp.get_debug_id(),
			"team": fp.team_side,
			"pos": [snappedf(_ball.position.x, 0.01), snappedf(_ball.position.z, 0.01)],
		})
		if fp.team_side == 0 and not _is_ai_vs_ai():
			_set_p1_controlled(fp)
		elif fp.team_side == 1 and GameState.game_mode == GameState.GameMode.FRIENDLY_2P:
			_set_p2_controlled(fp)
		if not _dead_ball and _one_timer_t[fp.team_side] > 0.0:
			# 0x411B5D: one-timer - the receiver shoots at once with hold 0.7.
			_one_timer_t[fp.team_side] = 0.0
			BugReporter.log_event("player", "one_timer", {"player": fp.get_debug_id()})
			_release_shot(fp, 0.0, Vector3.ZERO, ClassicRules.ONE_TIMER_HOLD)
		return


func _on_goal_scored(scoring_team: int, was_top_corner: bool) -> void:
	if _phase != MatchPhase.PLAYING or _dead_ball:
		return
	_phase = MatchPhase.GOAL_CELEBRATION
	_phase_timer = ClassicRules.GOAL_CELEBRATION_T if GameState.is_classic_mode() else 3.0

	if GameState.is_classic_mode():
		_pending_goal_team = scoring_team  # counted when the celebration ends (0x40BAD3)
	elif scoring_team == 0:
		_home_score += 1
	else:
		_away_score += 1

	var scorer_txt: String = ""
	if _ball.last_touch_player != null and _ball.last_touch_player is FieldPlayer:
		var fp: FieldPlayer = _ball.last_touch_player
		if fp.team_side == scoring_team:
			fp.trigger_celebrate(3.0)
			_last_scorer_node = fp
			scorer_txt = "#%d %s" % [fp.jersey_number, fp.player_name]

	if scorer_txt.is_empty():
		var t: Dictionary = GameState.get_team(GameState.home_team_idx if scoring_team == 0 else GameState.away_team_idx)
		scorer_txt = str(t.get("name", ""))

	var title_txt: String = "MÅÅÅL!  KRYSSET!" if was_top_corner else "MÅÅÅL!"
	_hud.show_banner(title_txt, scorer_txt, 1)
	BugReporter.log_event("match", "goal_scored", {
		"team": scoring_team,
		"top_corner": was_top_corner,
		"scorer": scorer_txt,
		"score": "%d-%d" % [_home_score + (1 if _pending_goal_team == 0 else 0), _away_score + (1 if _pending_goal_team == 1 else 0)],
	})

	AudioManager.play_sfx("goal", -1.0)
	AudioManager.play_sfx("queen", -5.0)
	if was_top_corner:
		AudioManager.play_commentator("kryss", true)
	else:
		AudioManager.play_commentator("vmaal" if randf() < 0.45 else "maal", true)


## Sudden death after a tied third period only in knockout matches: the original sets it
## when the tournament match number 0x463024 > 10, i.e. in the playoffs (0x40B82B); our
## tournament is knockout only, friendlies end tied.
func _on_period_ended() -> void:
	AudioManager.play_sfx("whis2", -1.0)
	if _period < 3:
		_period += 1
		_clock = float(GameState.period_seconds)
		_phase = MatchPhase.PERIOD_BREAK
		_phase_timer = ClassicRules.PERIOD_BREAK_T if GameState.is_classic_mode() else 3.2
		_hud.show_banner("PERIODPAUS!", "NÄSTA: PERIOD %d" % _period, 2, true, "STARTA PERIOD %d" % _period)
		AudioManager.play_sfx("jumbo", -4.0)
		AudioManager.play_commentator("pvila", true)
		BugReporter.log_event("match", "period_end", {
			"next_period": _period,
			"score": "%d-%d" % [_home_score, _away_score],
		})
	else:
		if _home_score == _away_score and (GameState.tournament_active or _period >= 3):
			# Offer Sudden Death if tied!
			if GameState.tournament_active:
				_sudden_death = true
				_phase = MatchPhase.PERIOD_BREAK
				_phase_timer = 3.2
				_hud.show_banner("SUDDEN DEATH!", "NÄSTA MÅL VINNER!", 0, true, "STARTA SUDDEN DEATH")
				AudioManager.play_sfx("jumbo", -4.0)
				BugReporter.log_event("match", "sudden_death", {"score": "%d-%d" % [_home_score, _away_score]})
				return
		_finish_match()


func _on_period_break_continue() -> void:
	if _phase != MatchPhase.PERIOD_BREAK:
		return
	AudioManager.play_menu("sel1")
	_hud.hide_banner()
	_setup_faceoff(false)


func _finish_match() -> void:
	_phase = MatchPhase.FULL_TIME
	AudioManager.play_sfx("whis2", 0.0)
	AudioManager.play_commentator("mslut", true)
	GameState.record_match_result(_home_score, _away_score)
	BugReporter.log_event("match", "full_time", {"score": "%d-%d" % [_home_score, _away_score]})

	var hn: String = str(GameState.get_team(GameState.home_team_idx).get("name", "HEMMA"))
	var an: String = str(GameState.get_team(GameState.away_team_idx).get("name", "BORTA"))
	var title: String = "OAVGJORT!"
	if _home_score > _away_score:
		title = "%s VINNER!" % hn
	elif _away_score > _home_score:
		title = "%s VINNER!" % an
	_hud.show_match_end(title, "%s  %d - %d  %s" % [hn, _home_score, _away_score, an])


func _on_match_end_continue() -> void:
	AudioManager.play_menu("sel1")
	if GameState.tournament_active:
		get_tree().change_scene_to_file("res://scenes/playoff_screen.tscn")
	else:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _snap_camera() -> void:
	var target: Vector3 = _ball.position if _ball != null else Vector3.ZERO
	if GameState.camera_view == GameState.CameraView.WIDTH:
		_camera.global_position = Vector3(-17.5, 9.2, clampf(target.z * 0.72, -10.5, 10.5))
		_cam_look_target = Vector3(0.0, 0.8, clampf(target.z * 0.82, -12.0, 12.0))
	else:
		_camera.global_position = Vector3(clampf(target.x * 0.45, -4.5, 4.5), 7.8, clampf(target.z - 12.5, -24.5, 4.0))
		_cam_look_target = Vector3(target.x * 0.55, 0.8, clampf(target.z + 5.0, -10.0, 17.5))
	_camera.look_at(_cam_look_target, Vector3.UP)


func _update_camera(delta: float) -> void:
	var focus: Vector3 = _ball.position
	if _phase == MatchPhase.GOAL_CELEBRATION and _last_scorer_node != null and is_instance_valid(_last_scorer_node):
		focus = _last_scorer_node.position

	var desired_pos: Vector3
	var desired_look: Vector3
	if _phase == MatchPhase.PERIOD_BREAK:
		# Lift camera upward and look gently across mid-height so both jumbotron and arena stay in view
		desired_pos = Vector3(-16.5, 11.2, 5.5) if GameState.camera_view == GameState.CameraView.WIDTH else Vector3(5.5, 11.2, -16.5)
		desired_look = Vector3(0.0, 6.2, 0.0)
	elif GameState.camera_view == GameState.CameraView.WIDTH:
		var zoom_in: float = 5.5 if _phase == MatchPhase.GOAL_CELEBRATION else 0.0
		desired_pos = Vector3(-17.5 + zoom_in, 9.2 - (2.8 if _phase == MatchPhase.GOAL_CELEBRATION else 0.0), clampf(focus.z * 0.72, -11.5, 11.5))
		desired_look = Vector3(focus.x * 0.3, 0.85, clampf(focus.z * 0.85, -13.5, 13.5))
	else:
		desired_pos = Vector3(clampf(focus.x * 0.45, -4.5, 4.5), 7.8, clampf(focus.z - 12.5, -24.5, 4.0))
		desired_look = Vector3(focus.x * 0.55, 0.8, clampf(focus.z + 5.0, -10.0, 17.5))

	var cam_speed: float = 3.8 if _phase == MatchPhase.PERIOD_BREAK else 5.5
	var look_speed: float = 3.8 if _phase == MatchPhase.PERIOD_BREAK else 6.5
	_camera.global_position = _camera.global_position.lerp(desired_pos, clampf(delta * cam_speed, 0.0, 1.0))
	_cam_look_target = _cam_look_target.lerp(desired_look, clampf(delta * look_speed, 0.0, 1.0))
	_camera.look_at(_cam_look_target, Vector3.UP)


func get_debug_snapshot() -> Dictionary:
	var p1_in: Vector3 = _get_move_vec("p1")
	var p2_in: Vector3 = _get_move_vec("p2") if GameState.game_mode == GameState.GameMode.FRIENDLY_2P else Vector3.ZERO

	var owner_id: String = "none"
	if _ball != null and _ball.owner_player != null and is_instance_valid(_ball.owner_player):
		if _ball.owner_player.has_method("get_debug_id"):
			owner_id = _ball.owner_player.get_debug_id()
		else:
			owner_id = str(_ball.owner_player.name)

	var ball_dict: Dictionary = {}
	if _ball != null:
		ball_dict = {
			"pos": [snappedf(_ball.position.x, 0.01), snappedf(_ball.position.y, 0.01), snappedf(_ball.position.z, 0.01)],
			"vel": [snappedf(_ball.vel.x, 0.01), snappedf(_ball.vel.y, 0.01), snappedf(_ball.vel.z, 0.01)],
			"owner": owner_id,
			"last_touch_team": _ball.last_touch_team,
			"pickup_cooldown": snappedf(_ball.pickup_cooldown, 0.01),
			"is_shot_in_flight": _ball.is_shot_in_flight,
			"goal_locked": _ball.goal_locked,
		}

	var keepers: Dictionary = {}
	if _home_keeper != null:
		keepers["home"] = _home_keeper.get_debug_dict(_ball)
	if _away_keeper != null:
		keepers["away"] = _away_keeper.get_debug_dict(_ball)

	var players_arr: Array[Dictionary] = []
	for fp in _home_players + _away_players:
		if fp != null and is_instance_valid(fp):
			players_arr.append(fp.get_debug_dict())

	var cam_pos := []
	if _camera != null:
		cam_pos = [snappedf(_camera.global_position.x, 0.01), snappedf(_camera.global_position.y, 0.01), snappedf(_camera.global_position.z, 0.01)]

	return {
		"phase": MatchPhase.keys()[clampi(int(_phase), 0, MatchPhase.size() - 1)],
		"phase_timer": snappedf(_phase_timer, 0.01),
		"period": _period,
		"sudden_death": _sudden_death,
		"clock": snappedf(_clock, 0.01),
		"home_score": _home_score,
		"away_score": _away_score,
		"camera_view": "WIDTH" if GameState.camera_view == GameState.CameraView.WIDTH else "LENGTH",
		"camera_pos": cam_pos,
		"p1_ctrl": _home_keeper.get_debug_id() if _p1_keeper_ctrl else (_p1_ctrl.get_debug_id() if (_p1_ctrl != null and is_instance_valid(_p1_ctrl)) else "none"),
		"p1_input": [snappedf(p1_in.x, 0.01), snappedf(p1_in.z, 0.01)],
		"p1_charge": snappedf(_p1_charge, 0.01),
		"p1_charging": _p1_charging,
		"p2_ctrl": _away_keeper.get_debug_id() if _p2_keeper_ctrl else (_p2_ctrl.get_debug_id() if (_p2_ctrl != null and is_instance_valid(_p2_ctrl)) else "none"),
		"p2_input": [snappedf(p2_in.x, 0.01), snappedf(p2_in.z, 0.01)],
		"p2_charge": snappedf(_p2_charge, 0.01),
		"p2_charging": _p2_charging,
		"ball": ball_dict,
		"keepers": keepers,
		"players": players_arr,
	}
