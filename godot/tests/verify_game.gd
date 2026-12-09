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
	while match_node._home_score < 1 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_assert(match_node._home_score == 1,
		"[%s] Real physics shot scored goal (home_score=%d)" % [label, match_node._home_score])
	_assert(match_node._phase == match_node.MatchPhase.GOAL_CELEBRATION,
		"[%s] Entered GOAL_CELEBRATION phase" % label)
	await _wait_seconds(0.2)
	await _save_shot("goal_capture.png")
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
