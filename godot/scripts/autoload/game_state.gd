extends Node

enum GameMode {
	FRIENDLY_1P,
	FRIENDLY_2P,
	TOURNAMENT,
	AI_VS_AI,
}

enum Difficulty {
	KID_EASY,
	NORMAL,
	PRO,
}

enum CameraView {
	WIDTH,
	LENGTH,
}

enum CommentatorMode {
	ON,
	SMURF,
	OFF,
}

enum GameplayMode {
	CLASSIC,
	ENHANCED,
}

var teams: Array[Dictionary] = []

var game_mode: GameMode = GameMode.FRIENDLY_1P
var difficulty: Difficulty = Difficulty.KID_EASY
var ai_home_difficulty: Difficulty = Difficulty.PRO
var ai_away_difficulty: Difficulty = Difficulty.KID_EASY
var debug_mode_enabled: bool = false
var debug_ai_overlay: bool = false
var gameplay_mode: GameplayMode = GameplayMode.ENHANCED
var camera_view: CameraView = CameraView.WIDTH
var commentator_mode: CommentatorMode = CommentatorMode.ON
var period_seconds: int = 60  # Default 1 min periods (kid-friendly), selectable: 60, 120, 180, 300
var sfx_volume: float = 0.85

var home_team_idx: int = 11  # BALROG
var away_team_idx: int = 10  # PIXBO

# Tournament bracket state (8 teams: QF -> SF -> F)
var tournament_active: bool = false
var tournament_player_team: int = 11
var tournament_round: int = 0  # 0=QF, 1=SF, 2=Final, 3=Finished
var tournament_eliminated: bool = false
var tournament_champion: int = -1
var bracket_qf: Array[Dictionary] = []
var bracket_sf: Array[Dictionary] = []
var bracket_final: Dictionary = {}

# Last match result summary
var last_home_score: int = 0
var last_away_score: int = 0
var last_match_finished: bool = false


func is_classic_mode() -> bool:
	return gameplay_mode == GameplayMode.CLASSIC


func _ready() -> void:
	debug_mode_enabled = detect_debug_arg()
	debug_ai_overlay = debug_mode_enabled
	if AssetLoader.is_ready():
		reload_teams()


func detect_debug_arg(custom_args: PackedStringArray = PackedStringArray()) -> bool:
	var all_args: PackedStringArray = PackedStringArray()
	if not custom_args.is_empty():
		all_args.append_array(custom_args)
	else:
		all_args.append_array(OS.get_cmdline_args())
		all_args.append_array(OS.get_cmdline_user_args())
	for a in all_args:
		var low: String = str(a).strip_edges().to_lower()
		if low == "-debug" or low == "--debug":
			return true
	return false


func reload_teams() -> void:
	var d: Dictionary = AssetLoader.load_json("teams/teams.json")
	if d.is_empty():
		return
	var raw_teams: Array = d.get("teams", [])
	teams.clear()
	for t in raw_teams:
		if typeof(t) == TYPE_DICTIONARY:
			teams.append(t)


func get_team(idx: int) -> Dictionary:
	if teams.is_empty():
		return {}
	return teams[clampi(idx, 0, teams.size() - 1)]


func get_away_kit_override(h_idx: int, a_idx: int) -> Dictionary:
	var home_t: Dictionary = get_team(h_idx)
	var away_t: Dictionary = get_team(a_idx)
	if home_t.is_empty() or away_t.is_empty():
		return {}
	var h_kit: Dictionary = home_t["kit"]
	var a_kit: Dictionary = away_t["kit"]
	var h_shirt: String = str(h_kit["shirt"])
	var a_shirt: String = str(a_kit["shirt"])
	if h_shirt == a_shirt or (h_shirt.begins_with("shred") and a_shirt.begins_with("shred")):
		if h_shirt == "shwhite":
			return {"shirt": "shblue", "shorts": "trblue", "socks": "soblue"}
		if h_shirt == "shblue":
			return {"shirt": "shwhite", "shorts": "trblue", "socks": "sowhite"}
		return {"shirt": "shwhite", "shorts": "trred", "socks": "sowhite"}
	return {}


func start_new_tournament(player_team: int) -> void:
	tournament_active = true
	tournament_player_team = player_team
	tournament_round = 0
	tournament_eliminated = false
	tournament_champion = -1

	var pool: Array[int] = []
	for i in range(teams.size()):
		if i != player_team:
			pool.append(i)
	pool.shuffle()
	var selected: Array[int] = [player_team]
	for i in range(7):
		selected.append(pool[i])

	bracket_qf.clear()
	for i in range(4):
		bracket_qf.append({
			"home": selected[i * 2],
			"away": selected[i * 2 + 1],
			"h_score": -1,
			"a_score": -1,
			"winner": -1,
		})
	bracket_sf = [
		{"home": -1, "away": -1, "h_score": -1, "a_score": -1, "winner": -1},
		{"home": -1, "away": -1, "h_score": -1, "a_score": -1, "winner": -1},
	]
	bracket_final = {"home": -1, "away": -1, "h_score": -1, "a_score": -1, "winner": -1}
	prepare_next_tournament_match()


func prepare_next_tournament_match() -> bool:
	if not tournament_active or tournament_eliminated or tournament_round > 2:
		return false
	if tournament_round == 0:
		for m in bracket_qf:
			if int(m["home"]) == tournament_player_team or int(m["away"]) == tournament_player_team:
				home_team_idx = int(m["home"])
				away_team_idx = int(m["away"])
				return true
	elif tournament_round == 1:
		for m in bracket_sf:
			if int(m["home"]) == tournament_player_team or int(m["away"]) == tournament_player_team:
				home_team_idx = int(m["home"])
				away_team_idx = int(m["away"])
				return true
	elif tournament_round == 2:
		if int(bracket_final["home"]) == tournament_player_team or int(bracket_final["away"]) == tournament_player_team:
			home_team_idx = int(bracket_final["home"])
			away_team_idx = int(bracket_final["away"])
			return true
	return false


func record_match_result(h_score: int, a_score: int) -> void:
	last_home_score = h_score
	last_away_score = a_score
	last_match_finished = true
	if not tournament_active:
		return

	var player_won: bool = (
		(home_team_idx == tournament_player_team and h_score > a_score)
		or (away_team_idx == tournament_player_team and a_score > h_score)
	)

	if tournament_round == 0:
		for m in bracket_qf:
			if int(m["home"]) == tournament_player_team or int(m["away"]) == tournament_player_team:
				m["h_score"] = h_score
				m["a_score"] = a_score
				m["winner"] = home_team_idx if h_score > a_score else away_team_idx
			else:
				_sim_match(m)
		for i in range(2):
			bracket_sf[i]["home"] = int(bracket_qf[i * 2]["winner"])
			bracket_sf[i]["away"] = int(bracket_qf[i * 2 + 1]["winner"])
		if player_won:
			tournament_round = 1
		else:
			tournament_eliminated = true
	elif tournament_round == 1:
		for m in bracket_sf:
			if int(m["home"]) == tournament_player_team or int(m["away"]) == tournament_player_team:
				m["h_score"] = h_score
				m["a_score"] = a_score
				m["winner"] = home_team_idx if h_score > a_score else away_team_idx
			else:
				_sim_match(m)
		bracket_final["home"] = int(bracket_sf[0]["winner"])
		bracket_final["away"] = int(bracket_sf[1]["winner"])
		if player_won:
			tournament_round = 2
		else:
			tournament_eliminated = true
	elif tournament_round == 2:
		bracket_final["h_score"] = h_score
		bracket_final["a_score"] = a_score
		bracket_final["winner"] = home_team_idx if h_score > a_score else away_team_idx
		tournament_champion = int(bracket_final["winner"])
		tournament_round = 3
		if not player_won:
			tournament_eliminated = true


func _sim_match(m: Dictionary) -> void:
	var h_t: Dictionary = get_team(int(m["home"]))
	var a_t: Dictionary = get_team(int(m["away"]))
	var h_rat: float = float(h_t.get("rating", 0.8))
	var a_rat: float = float(a_t.get("rating", 0.8))
	var hs: int = randi_range(1, 5) + (1 if h_rat > a_rat + 0.02 else 0)
	var as_: int = randi_range(1, 5) + (1 if a_rat > h_rat + 0.02 else 0)
	if hs == as_:
		if randf() < 0.5 + (h_rat - a_rat) * 2.0:
			hs += 1
		else:
			as_ += 1
	m["h_score"] = hs
	m["a_score"] = as_
	m["winner"] = int(m["home"]) if hs > as_ else int(m["away"])
