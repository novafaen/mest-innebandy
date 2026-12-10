extends Node
## Balance probe: runs a real-time AI-vs-AI match per gameplay mode and prints match stats.
## Usage: Godot_console.exe --headless --path godot res://tests/sim_match.tscn [-- --seconds=40 --classic-only]

var _seconds: float = 40.0
var _modes: Array = [GameState.GameplayMode.CLASSIC, GameState.GameplayMode.ENHANCED]


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--seconds="):
			_seconds = float(str(a).substr(10))
		elif str(a) == "--classic-only":
			_modes = [GameState.GameplayMode.CLASSIC]
	await get_tree().process_frame
	var prev_mode: GameState.GameMode = GameState.game_mode
	var prev_gp: GameState.GameplayMode = GameState.gameplay_mode
	var prev_period: int = GameState.period_seconds
	GameState.game_mode = GameState.GameMode.AI_VS_AI
	GameState.period_seconds = 3600
	for gp in _modes:
		GameState.gameplay_mode = gp
		var m: Node3D = (load("res://scenes/match.tscn") as PackedScene).instantiate()
		get_tree().root.add_child(m)
		await get_tree().create_timer(_seconds).timeout
		var counts: Dictionary = {}
		for e in BugReporter._events:
			var k: String = "%s.%s" % [e.get("cat", "?"), e.get("act", "?")]
			if k == "player.pass":
				var to: String = str(e.get("data", {}).get("to", ""))
				k += ":" + ("keeper" if to.contains("GK") or to.contains("MV") else ("heading" if to == "heading" else "mate"))
			if k.ends_with("state_change"):
				k += ":" + str(e.get("data", {}).get("to", ""))
			counts[k] = int(counts.get(k, 0)) + 1
		var keys: Array = counts.keys()
		keys.sort()
		for k in keys:
			print("  EV %s = %d" % [k, counts[k]])
		print("SIM %s %.0fs: score %d-%d stats %s" % [
			GameState.GameplayMode.keys()[gp], _seconds, m._home_score, m._away_score, str(m._stats)])
		if gp == GameState.GameplayMode.CLASSIC:
			var walkers: Array = []
			for w in m._dead_walker:
				walkers.append("%s@%s" % [w.get_debug_id(), str(Vector2(w.position.x, w.position.z))] if w != null else "-")
			print("  DEAD ball=%s t=%.1f placed=%s ready=%s team=%d phase=%d ballpos=%s owner=%s walkers=%s" % [
				m._dead_ball, m._dead_t, m._dead_placed, m._dead_ready, m._restart_team, m._phase,
				str(Vector2(m._ball.position.x, m._ball.position.z)),
				m._ball.owner_player.get_debug_id() if m._ball.owner_player != null else "-", str(walkers)])
		m.queue_free()
		await get_tree().process_frame
	GameState.game_mode = prev_mode
	GameState.gameplay_mode = prev_gp
	GameState.period_seconds = prev_period
	get_tree().quit()
