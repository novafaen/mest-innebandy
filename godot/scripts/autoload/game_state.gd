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

enum GraphicsMode {
	MEST_INNEBANDY,
	MER_INNEBANDY,
}

const SETTINGS_CONFIG_PATH := "user://settings.cfg"

var teams: Array[Dictionary] = []

var settings_config_path: String = SETTINGS_CONFIG_PATH
var game_mode: GameMode = GameMode.FRIENDLY_1P
var difficulty: Difficulty = Difficulty.KID_EASY
var ai_home_difficulty: Difficulty = Difficulty.PRO
var ai_away_difficulty: Difficulty = Difficulty.KID_EASY
var debug_mode_enabled: bool = false
var debug_ai_overlay: bool = false
var gameplay_mode: GameplayMode = GameplayMode.ENHANCED
var graphics_mode: GraphicsMode = GraphicsMode.MEST_INNEBANDY
var reopen_settings_on_menu: bool = false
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


func is_mest_graphics() -> bool:
	return graphics_mode == GraphicsMode.MEST_INNEBANDY


func is_mer_graphics() -> bool:
	return graphics_mode == GraphicsMode.MER_INNEBANDY


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(settings_config_path)
	cfg.set_value("graphics", "mode", "mer" if is_mer_graphics() else "mest")
	cfg.save(settings_config_path)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	var err: Error = cfg.load(settings_config_path)
	if err != OK:
		graphics_mode = GraphicsMode.MEST_INNEBANDY
		return
	var mode_str: String = str(cfg.get_value("graphics", "mode", "mest")).strip_edges().to_lower()
	graphics_mode = GraphicsMode.MER_INNEBANDY if mode_str == "mer" else GraphicsMode.MEST_INNEBANDY


func set_graphics_mode(mode: GraphicsMode, persist: bool = true) -> bool:
	if mode == GraphicsMode.MER_INNEBANDY:
		AssetLoader.refresh_root()
		if not AssetLoader.is_ready():
			return false
	graphics_mode = mode
	AssetLoader.clear_caches()
	reload_teams()
	ModelLibrary.reload_models()
	if AssetLoader.is_ready():
		AudioManager.reload_audio()
	if persist:
		save_settings()
	return true


func _ready() -> void:
	load_settings()
	debug_mode_enabled = detect_debug_arg()
	debug_ai_overlay = debug_mode_enabled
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
	if AssetLoader.is_ready():
		var d: Dictionary = AssetLoader.load_json("teams/teams.json")
		if not d.is_empty():
			var raw_teams: Array = d.get("teams", [])
			if not raw_teams.is_empty():
				teams.clear()
				for t in raw_teams:
					if typeof(t) == TYPE_DICTIONARY:
						teams.append(t)
				if not teams.is_empty():
					return
	teams = _build_standalone_teams()


func _build_standalone_teams() -> Array[Dictionary]:
	var defs := [
		{"id": "ibka", "name": "IBK ALBA", "rating": 0.84, "shirt": "shwhite", "shorts": "trwhite", "socks": "sowhite", "primary": "#EEEEEE", "secondary": "#1D4ED8", "gk": "LINUS BERG", "p": ["ERIK NYMAN", "ANDERS HOLM", "MATTIAS EK", "JOHAN LIND", "PER NORBERG"]},
		{"id": "ibk", "name": "LOCKERUD", "rating": 0.88, "shirt": "shwhite", "shorts": "trblack", "socks": "sowhite", "primary": "#EEEEEE", "secondary": "#1F2937", "gk": "MIKAEL STRÖM", "p": ["PATRIK FORS", "DANIEL ÅBERG", "FREDRIK DAHL", "HENRIK SAND", "TOMAS KVIST"]},
		{"id": "ibke", "name": "IBK SUCCÉ", "rating": 0.78, "shirt": "shredwhi", "shorts": "trred", "socks": "sored", "primary": "#DC2626", "secondary": "#F8FAFC", "gk": "OSKAR FALK", "p": ["JOAKIM LUND", "MARTIN GRÖN", "PONTUS KRAFT", "SIMON VIK", "JONAS BLOM"]},
		{"id": "ibks", "name": "IBK SUNDSVALL", "rating": 0.80, "shirt": "shyelpur", "shorts": "trpurple", "socks": "sopurple", "primary": "#EAB308", "secondary": "#7E22CE", "gk": "RICKARD ALN", "p": ["MAGNUS RASK", "NIKLAS STÅHL", "STEFAN BORG", "TOBIAS KÄRR", "ROBERT FRI"]},
		{"id": "ifk", "name": "IFK VÄSTERÅS", "rating": 0.82, "shirt": "shred", "shorts": "trred", "socks": "sored", "primary": "#DC2626", "secondary": "#FFFFFF", "gk": "PETER HÄGG", "p": ["OLA WESTER", "DAVID ASP", "KRISTER SUND", "LARS ENGBERG", "EMIL KRON"]},
		{"id": "uci", "name": "UMEÅ CITY", "rating": 0.85, "shirt": "shblue", "shorts": "trblack", "socks": "soblue", "primary": "#2563EB", "secondary": "#111827", "gk": "ANDREAS PALM", "p": ["CHRISTIAN RO", "JAKOB SÖDER", "VIKTOR NORDIN", "FILIP BRANT", "ADAM ÖST"]},
		{"id": "jik", "name": "JÖNKÖPING", "rating": 0.83, "shirt": "shyellow", "shorts": "trwhite", "socks": "sowhite", "primary": "#FACC15", "secondary": "#1E3A8A", "gk": "KALLE RING", "p": ["ULRIK FRISK", "JESPER WALL", "MÅRTEN GRAN", "OLLE SVAHN", "PELLE SKOG"]},
		{"id": "osk", "name": "ÖRNSKÖLDSVIK", "rating": 0.81, "shirt": "shblue", "shorts": "trwhite", "socks": "soblue", "primary": "#2563EB", "secondary": "#F8FAFC", "gk": "STAFFAN MOD", "p": ["BENGT RYDBERG", "KENNETH LAR", "MORGAN VEST", "ROBIN KLING", "TORSTEN BO"]},
		{"id": "nbk", "name": "NB-87", "rating": 0.77, "shirt": "shred", "shorts": "trblue", "socks": "sowhite", "primary": "#DC2626", "secondary": "#1D4ED8", "gk": "SAMUEL LOO", "p": ["ANTON KALL", "GUSTAV ERIK", "HÅKAN BÄCK", "KLAS FRÖJD", "LENNART KALL"]},
		{"id": "fib", "name": "FORNUDDEN", "rating": 0.86, "shirt": "shwhite", "shorts": "trred", "socks": "sowhite", "primary": "#F3F4F6", "secondary": "#DC2626", "gk": "DENNIS ÅHL", "p": ["MATS KORS", "JONATAN NY", "RASMUS PIL", "SEBASTIAN RO", "KENT SÄV"]},
		{"id": "pix", "name": "PIXBO", "rating": 0.89, "shirt": "shwhite", "shorts": "trwhite", "socks": "sowhite", "primary": "#F3F4F6", "secondary": "#B91C1C", "gk": "PETER SVEN", "p": ["JOHANNES FÄLT", "CARL EKSTRÖM", "ANDERS KÄLL", "MIKAEL BORG", "HENRIK DAHL"]},
		{"id": "boik", "name": "BALROG", "rating": 0.90, "shirt": "shblue", "shorts": "trblue", "socks": "soblue", "primary": "#1D4ED8", "secondary": "#FACC15", "gk": "NICKLAS OLOFSSON", "p": ["ADAM SUNDIN", "CHRISTOFFER HOLM", "JOHAN KOHONEN", "MATTIAS BERG", "JONAS SVAN"]},
	]
	var out: Array[Dictionary] = []
	var jersey_nums: Array[int] = [4, 7, 11, 14, 19]
	for d in defs:
		var players: Array[Dictionary] = [
			{"number": 1, "role": "GK", "name": str(d["gk"]), "stats": [float(d["rating"])]},
		]
		var pnames: Array = d["p"]
		for i in range(pnames.size()):
			var stat_val: float = clampf(float(d["rating"]) + (0.04 if i < 2 else -0.02), 0.70, 0.95)
			players.append({"number": jersey_nums[i], "role": "F", "name": str(pnames[i]), "stats": [stat_val]})
		out.append({
			"id": str(d["id"]),
			"name": str(d["name"]),
			"rating": float(d["rating"]),
			"logo": "logos/%s.png" % str(d["id"]),
			"primary": str(d["primary"]),
			"secondary": str(d["secondary"]),
			"kit": {
				"shirt": str(d["shirt"]),
				"shorts": str(d["shorts"]),
				"socks": str(d["socks"]),
			},
			"players": players,
		})
	return out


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
