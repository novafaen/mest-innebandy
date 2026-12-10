extends Node
## Balance and soak probe: plays matches per gameplay mode and prints stats, flagging stalls.
## Usage: Godot_console.exe --headless --path godot res://tests/sim_match.tscn
##        [-- --seconds=40 --matches=1 --classic-only|--enhanced-only --idle-human --realtime]
## Runs in turbo by default: the match's fixed-step loop advances TURBO_STEPS logic steps
## per rendered frame. --realtime plays at normal speed. Exit code 1 if any match stalled.

## Game seconds without a shot, goal or change of possession before a match counts as stalled.
const STALL_NO_EVENT: float = 45.0
## Game seconds the ball may stay inside a 1.5 m circle while nobody owns it.
const STALL_LOOSE_BALL: float = 20.0
## Game seconds a dead ball (Classic restart) may last.
const STALL_DEAD_BALL: float = 20.0
## Shots in a row without a goal before the run counts as a block/steal loop.
const LOOP_SHOTS: int = 120
## Logic steps per frame in turbo (60 = one game second per frame).
const TURBO_STEPS: int = 120

var _seconds: float = 40.0
var _matches: int = 1
var _modes: Array = [GameState.GameplayMode.CLASSIC, GameState.GameplayMode.ENHANCED]
## Friendly 1P with nobody touching the controls (catches loops against an idle human).
var _idle_human: bool = false
var _realtime: bool = false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var arg: String = str(a)
		if arg.begins_with("--seconds="):
			_seconds = float(arg.substr(10))
		elif arg.begins_with("--matches="):
			_matches = maxi(1, int(arg.substr(10)))
		elif arg == "--classic-only":
			_modes = [GameState.GameplayMode.CLASSIC]
		elif arg == "--enhanced-only":
			_modes = [GameState.GameplayMode.ENHANCED]
		elif arg == "--idle-human":
			_idle_human = true
		elif arg == "--realtime":
			_realtime = true
	await get_tree().process_frame
	var prev_mode: GameState.GameMode = GameState.game_mode
	var prev_gp: GameState.GameplayMode = GameState.gameplay_mode
	var prev_period: int = GameState.period_seconds
	GameState.game_mode = GameState.GameMode.FRIENDLY_1P if _idle_human else GameState.GameMode.AI_VS_AI
	GameState.period_seconds = 3600
	if "--swap" in OS.get_cmdline_user_args():
		var t: int = GameState.home_team_idx
		GameState.home_team_idx = GameState.away_team_idx
		GameState.away_team_idx = t
	var stalls: int = 0
	var t0: int = Time.get_ticks_msec()
	for gp in _modes:
		GameState.gameplay_mode = gp
		var goals: Array = [0, 0]
		var shots: Array = [0, 0]
		for mi in range(_matches):
			var res: Dictionary = await _play_one(gp, mi)
			for side in range(2):
				goals[side] += int(res["score"][side])
				shots[side] += int(res["stats"]["shots"][side])
			if res["stall"] != "":
				stalls += 1
		if _matches > 1:
			print("TOTAL %s %d x %.0fs: goals %s shots %s" % [
				GameState.GameplayMode.keys()[gp], _matches, _seconds, str(goals), str(shots)])
	print("SIM DONE: %d stall(s), %.1f s wall time" % [stalls, (Time.get_ticks_msec() - t0) / 1000.0])
	GameState.game_mode = prev_mode
	GameState.gameplay_mode = prev_gp
	GameState.period_seconds = prev_period
	get_tree().quit(1 if stalls > 0 else 0)


func _play_one(gp: GameState.GameplayMode, index: int) -> Dictionary:
	BugReporter._events.clear()
	var m: Node3D = (load("res://scenes/match.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(m)
	if not _realtime:
		m.turbo_steps_per_frame = TURBO_STEPS
	await get_tree().process_frame
	var t: float = 0.0
	var prev_logic_t: float = 0.0
	var last_event_t: float = 0.0
	var last_owner: Node = null
	var last_shots: int = 0
	var last_goals: int = 0
	var shots_since_goal: int = 0
	var loose_anchor: Vector3 = Vector3.INF
	var loose_t: float = 0.0
	var dead_t: float = 0.0
	var stall: String = ""
	while t < _seconds:
		await get_tree().process_frame
		var dt: float = m.logic_time - prev_logic_t
		prev_logic_t = m.logic_time
		t = m.logic_time
		if _idle_human and GameState.is_classic_mode():
			_idle_human_restart(m, dt)
		var ball: FloorballBall = m._ball
		var shots: int = int(m._stats["shots"][0]) + int(m._stats["shots"][1])
		var goals: int = m._home_score + m._away_score
		shots_since_goal = 0 if goals != last_goals else shots_since_goal + (shots - last_shots)
		if ball.owner_player != last_owner or shots != last_shots or goals != last_goals:
			last_event_t = t
		last_owner = ball.owner_player
		last_shots = shots
		last_goals = goals
		if ball.owner_player == null and not ball.goal_locked:
			if loose_anchor == Vector3.INF or ball.position.distance_to(loose_anchor) > 1.5:
				loose_anchor = ball.position
				loose_t = 0.0
			loose_t += dt
		else:
			loose_anchor = Vector3.INF
			loose_t = 0.0
		dead_t = dead_t + dt if m._dead_ball else 0.0
		# In Classic only the selected player chases the ball, so an idle human team never
		# defends; there only restart stalls (the walk-in) are meaningful.
		var idle_classic: bool = _idle_human and GameState.is_classic_mode()
		if idle_classic:
			if dead_t > STALL_DEAD_BALL:
				stall = "dead ball for %.0f s (placed=%s ready=%s team=%d)" % [STALL_DEAD_BALL, m._dead_placed, m._dead_ready, m._restart_team]
		elif t - last_event_t > STALL_NO_EVENT:
			stall = "no shot/goal/possession change for %.0f s" % STALL_NO_EVENT
		elif loose_t > STALL_LOOSE_BALL:
			stall = "loose ball parked at %s for %.0f s" % [str(Vector2(ball.position.x, ball.position.z)), STALL_LOOSE_BALL]
			if GameState.is_classic_mode() and absf(ball.position.z) > 16.5 and absf(ball.position.x) < 2.5:
				# Original behaviour: players steer clear of the goal (radius 2 m, 0x4108FC),
				# so a ball resting right behind the net is out of reach in Floorball.exe too.
				print("SIM %s #%d %.0fs: KNOWN ORIGINAL STALL: %s" % [
					GameState.GameplayMode.keys()[gp], index + 1, t, stall])
				stall = ""
				break
		elif dead_t > STALL_DEAD_BALL:
			stall = "dead ball for %.0f s (placed=%s ready=%s team=%d)" % [STALL_DEAD_BALL, m._dead_placed, m._dead_ready, m._restart_team]
		elif shots_since_goal >= LOOP_SHOTS:
			stall = "%d shots in a row without a goal" % LOOP_SHOTS
		if stall != "":
			break
	var res: Dictionary = {
		"score": [m._home_score, m._away_score],
		"stats": m._stats.duplicate(true),
		"stall": stall,
	}
	print("SIM %s #%d %.0fs: score %d-%d stats %s%s" % [
		GameState.GameplayMode.keys()[gp], index + 1, t, m._home_score, m._away_score, str(m._stats),
		("  ** STALL: %s" % stall) if stall != "" else ""])
	if stall != "":
		_dump_state(m)
	m.queue_free()
	await get_tree().process_frame
	return res


## Classic walks the human to a restart (0x40E13B) but leaves the free hit to him (no forced
## pass for a human), and the away CPU can hardly tackle deep in the home end (0x40FBD6), so a
## truly idle human would keep the ball forever. The "idle" human taps a pass after 2 s.
var _idle_hold_t: float = 0.0


func _idle_human_restart(m: Node3D, dt: float) -> void:
	if m._ball.owner_player != m._p1_ctrl:
		_idle_hold_t = 0.0
		return
	_idle_hold_t += dt
	if _idle_hold_t > 2.0:
		_idle_hold_t = 0.0
		m._handle_pass_or_switch(0, m._p1_ctrl, Vector3(0.0, 0.0, 1.0), 0.1)


func _dump_state(m: Node3D) -> void:
	var ball: FloorballBall = m._ball
	var owner_id: String = "-"
	if ball.owner_player != null and ball.owner_player.has_method("get_debug_id"):
		owner_id = ball.owner_player.get_debug_id()
	print("  STATE phase=%d dead=%s ball=%s vel=%s owner=%s" % [
		m._phase, m._dead_ball, str(ball.position), str(ball.vel), owner_id])
	for fp in m._home_players + m._away_players:
		print("    %s %s pos=%s" % [fp.get_debug_id(), fp.ai_state, str(Vector2(fp.position.x, fp.position.z))])
	var evs: Array = BugReporter._events
	for i in range(maxi(0, evs.size() - 12), evs.size()):
		var e: Dictionary = evs[i]
		if e.get("cat", "") != "ai":
			print("    EV %s.%s %s" % [e.get("cat", ""), e.get("act", ""), str(e.get("data", {}))])
