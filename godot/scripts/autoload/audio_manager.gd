extends Node

var _streams: Dictionary = {}
var _sfx_players: Array[AudioStreamPlayer] = []
var _commentator_player: AudioStreamPlayer
var _ambient_player: AudioStreamPlayer
var _sfx_idx: int = 0
var _last_comm_time: float = -10.0

const MENU_FILES := {
	"sel1": "res://assets/audio/menu/0_sel1_2.wav",
	"sel2": "res://assets/audio/menu/1_sel2_2.wav",
	"no": "res://assets/audio/menu/2_no.wav",
}

const GAME_FILES := {
	"goal": "res://assets/audio/game/0_goal.wav",
	"loop": "res://assets/audio/game/1_loop.wav",
	"oooh": "res://assets/audio/game/2_oooh.wav",
	"queen": "res://assets/audio/game/3_queen.wav",
	"shot1": "res://assets/audio/game/4_shot1.wav",
	"shot2": "res://assets/audio/game/5_shot2.wav",
	"slash": "res://assets/audio/game/6_slash.wav",
	"bounce": "res://assets/audio/game/7_bounce.wav",
	"tick": "res://assets/audio/game/8_tick.wav",
	"whist": "res://assets/audio/game/9_whist.wav",
	"whis2": "res://assets/audio/game/10_whis2.wav",
	"boo": "res://assets/audio/game/11_boo.wav",
	"cam1": "res://assets/audio/game/13_cam1.wav",
	"cam2": "res://assets/audio/game/14_cam2.wav",
	"cam3": "res://assets/audio/game/15_cam3.wav",
	"jumbo": "res://assets/audio/jumbo/0_m_jum.wav",
}

const MATS_BANKS := {
	"kryss": ["res://assets/audio/mats1/0_kryss.wav", "res://assets/audio/mats2/0_kryss.wav"],
	"mslut": ["res://assets/audio/mats1/1_mslut.wav", "res://assets/audio/mats2/1_mslut.wav"],
	"mstart": ["res://assets/audio/mats1/2_mstart.wav", "res://assets/audio/mats2/2_mstart.wav"],
	"miss": ["res://assets/audio/mats1/3_miss.wav", "res://assets/audio/mats2/3_miss.wav"],
	"maal": ["res://assets/audio/mats1/4_maal.wav", "res://assets/audio/mats2/4_maal.wav"],
	"ojoj": ["res://assets/audio/mats1/5_ojoj.wav", "res://assets/audio/mats2/5_ojoj.wav"],
	"pass": ["res://assets/audio/mats1/6_pass.wav", "res://assets/audio/mats2/6_pass.wav"],
	"pvila": ["res://assets/audio/mats1/7_pvila.wav", "res://assets/audio/mats2/7_pvila.wav"],
	"raddn": ["res://assets/audio/mats1/8_raddn.wav", "res://assets/audio/mats2/8_raddn.wav"],
	"snyggt": ["res://assets/audio/mats1/9_snyggt.wav", "res://assets/audio/mats2/9_snyggt.wav"],
	"vmaal": ["res://assets/audio/mats1/10_vmaal.wav", "res://assets/audio/mats2/10_vmaal.wav"],
}


func _ready() -> void:
	for _i in range(10):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx_players.append(p)

	_commentator_player = AudioStreamPlayer.new()
	add_child(_commentator_player)

	_ambient_player = AudioStreamPlayer.new()
	add_child(_ambient_player)

	if AssetLoader.is_ready():
		reload_audio()


func reload_audio() -> void:
	_streams.clear()
	for k in MENU_FILES:
		_load_stream("menu_" + k, str(MENU_FILES[k]))
	for k in GAME_FILES:
		_load_stream(k, str(GAME_FILES[k]))
	for k in MATS_BANKS:
		var arr: Array = MATS_BANKS[k]
		for i in range(arr.size()):
			_load_stream("mats_%s_%d" % [k, i], str(arr[i]))


func _load_stream(key: String, path: String) -> void:
	var st: AudioStream = AssetLoader.load_wav(path)
	if st != null:
		_streams[key] = st


func play_menu(key: String) -> void:
	play_sfx("menu_" + key, -4.0)


func play_sfx(key: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if not _streams.has(key):
		return
	var p: AudioStreamPlayer = _sfx_players[_sfx_idx]
	_sfx_idx = (_sfx_idx + 1) % _sfx_players.size()
	p.stream = _streams[key]
	p.volume_db = volume_db + linear_to_db(maxf(0.05, GameState.sfx_volume))
	p.pitch_scale = pitch
	p.play()


func play_commentator(key: String, priority: bool = false) -> void:
	if GameState.commentator_mode == GameState.CommentatorMode.OFF:
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	if not priority:
		if _commentator_player.playing:
			return
		if now - _last_comm_time < 2.8:
			return
	var idx: int = randi() % 2
	var skey: String = "mats_%s_%d" % [key, idx]
	if not _streams.has(skey):
		return
	_commentator_player.stream = _streams[skey]
	_commentator_player.volume_db = linear_to_db(maxf(0.05, GameState.sfx_volume)) + 1.5
	_commentator_player.pitch_scale = 1.42 if GameState.commentator_mode == GameState.CommentatorMode.SMURF else 1.0
	_commentator_player.play()
	_last_comm_time = now


func start_crowd_ambient() -> void:
	if not _streams.has("loop"):
		return
	var st: AudioStream = _streams["loop"]
	if st is AudioStreamWAV:
		var wav: AudioStreamWAV = st
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
	_ambient_player.stream = st
	_ambient_player.volume_db = -16.0 + linear_to_db(maxf(0.05, GameState.sfx_volume))
	if not _ambient_player.playing:
		_ambient_player.play()


func stop_crowd_ambient() -> void:
	_ambient_player.stop()


func get_loaded_count() -> int:
	return _streams.size()
