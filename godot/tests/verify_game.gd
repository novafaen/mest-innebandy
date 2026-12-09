extends Node

const OUT_DIR := "C:/Users/novafaen/.gemini/antigravity/brain/f426b2fd-262a-4d9c-8981-2c3874ea6261/scratch"


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	await get_tree().process_frame
	await _run_verification()
	get_tree().quit()


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
	else:
		print("OK: " + msg)


func _save_shot(filename: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path: String = OUT_DIR + "/" + filename
	img.save_png(path)
	print("Saved screenshot: " + path)


func _run_verification() -> void:
	_assert(GameState.teams.size() == 12, "Loaded 12 teams")
	_assert(AudioManager.get_loaded_count() == 41, "Loaded 41 audio streams (got %d)" % AudioManager.get_loaded_count())

	# Check all 12 team kits build cleanly
	for t in GameState.teams:
		var kit: Dictionary = t["kit"]
		var pm: Dictionary = ModelLibrary.get_kit_meshes_player(kit)
		var km: Dictionary = ModelLibrary.get_kit_meshes_keeper(kit)
		_assert(pm.has("still_upper") and km.has("gk1_upper"), "Kit meshes built for " + str(t["name"]))

	# 1. Capture Main Menu
	var menu_scene: PackedScene = load("res://scenes/main_menu.tscn")
	var menu: Control = menu_scene.instantiate()
	get_tree().root.add_child(menu)
	await _save_shot("menu_capture.png")

	# 2. Switch to Team Select page
	menu._show_page(menu.Page.TEAM_SELECT)
	await _save_shot("team_select_capture.png")
	menu.queue_free()
	await get_tree().process_frame

	# 3. Capture Match in WIDTH view (Balrog vs Pixbo)
	GameState.home_team_idx = 11
	GameState.away_team_idx = 10
	GameState.camera_view = GameState.CameraView.WIDTH
	var match_scene: PackedScene = load("res://scenes/match.tscn")
	var match_node: Node3D = match_scene.instantiate()
	get_tree().root.add_child(match_node)

	# Let faceoff finish (1.5s) and run a few physics frames
	match_node._phase_timer = 0.05
	for _i in range(25):
		await get_tree().process_frame
	await _save_shot("match_width_capture.png")

	# 4. Capture Match in LENGTH view
	GameState.camera_view = GameState.CameraView.LENGTH
	match_node._snap_camera()
	for _i in range(6):
		await get_tree().process_frame
	await _save_shot("match_length_capture.png")

	# 5. Real physics shot -> goal detection test!
	GameState.camera_view = GameState.CameraView.WIDTH
	match_node._snap_camera()
	match_node._away_keeper.position.x = 0.68
	match_node._ball.owner_player = null
	match_node._ball.position = Vector3(0.0, 0.2, 14.5)
	match_node._ball.release_with_velocity(Vector3(0.0, 0.8, 22.0), match_node._home_players[2], true)
	for _i in range(25):
		await get_tree().process_frame
		if match_node._home_score == 1:
			break
	_assert(match_node._home_score == 1, "Real physics shot scored goal (home_score=%d)" % match_node._home_score)
	_assert(match_node._phase == match_node.MatchPhase.GOAL_CELEBRATION, "Entered GOAL_CELEBRATION phase")
	for _i in range(12):
		await get_tree().process_frame
	await _save_shot("goal_capture.png")
	match_node.queue_free()
	await get_tree().process_frame

	# 6. Capture Playoff Bracket screen
	GameState.start_new_tournament(11)
	var playoff_scene: PackedScene = load("res://scenes/playoff_screen.tscn")
	var playoff: Control = playoff_scene.instantiate()
	get_tree().root.add_child(playoff)
	await _save_shot("playoff_capture.png")
	playoff.queue_free()

	print("VERIFICATION COMPLETE")
