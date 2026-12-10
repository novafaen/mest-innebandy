class_name FieldPlayer
extends Node3D

var team_side: int = 0  # 0 = Home (attacks +Z), 1 = Away (attacks -Z)
var player_idx: int = 1
var player_name: String = "PLAYER"
var jersey_number: int = 10
var skill: float = 0.80
## The 6 stats from the team .BIN file, and the effective Classic stats after the
## difficulty/human scaling of Floorball.exe 0x40C970 (set by MatchController).
var base_stats: Array = [0.8, 0.8, 0.8, 0.8, 0.8, 0.8]
var classic_stats: Array = []
## Classic CPU virtual button: -1 none, 0 shoot, 1 pass, 2 tackle. The original CPU holds a
## button for cpu_btn_hold seconds before the action fires (0x40F57F..0x40F603).
var cpu_btn: int = -1
var cpu_btn_hold: float = 0.0
var cpu_btn_t: float = 0.0
var cpu_btn_target: Node = null
## Classic steering obstacles for this tick (positions), set by MatchController.
var classic_avoid: Array = []
## Classic wanted-speed cap in m/s (restart clearance, 0x410A67); < 0 = none.
var classic_speed_cap: float = -1.0
## Reaction snapshots of the angle player -> ball (0x451840 via buffer 0x44C680); see
## ClassicRules.KEEPER_SNAPSHOT_PERIOD. Angle in the original's convention (cos, sin) in x/z.
var snap_latest: float = 0.0
## Classic wanted heading 0x4517D0 of a CPU carrier (original convention), used to pick the
## pass receiver on release (0x40EB77).
var classic_wanted_heading: float = 0.0
## Classic possession time 0x451850: counts while this player holds the ball (0x410F3B).
var classic_possession_t: float = 0.0
var snap_prev: float = 0.0
var home_anchor: Vector3 = Vector3.ZERO  # formation base position when defending

var vel: Vector3 = Vector3.ZERO
var facing_dir: Vector3 = Vector3(0.0, 0.0, 1.0)
var sprint_timer: float = 0.0
var tackle_cooldown: float = 0.0
var ai_tackle_timer: float = 0.0
var steal_stun_timer: float = 0.0
var possession_shield_timer: float = 0.0
var shot_anim_timer: float = 0.0
var shot_anim_type: String = "shotmed"
## Classic backswing: seconds the pass/shot/tackle button has been held (< 0 = not held).
var classic_backswing_hold: float = -1.0
var celebrate_timer: float = 0.0

var is_human_controlled: bool = false
var human_slot: int = 0  # 1 or 2
var ai_state: String = "IDLE"
var ai_target: Vector3 = Vector3.ZERO

var _meshes: Dictionary = {}
var _upper_mi: MeshInstance3D
var _lower_mi: MeshInstance3D
var _shadow_mi: MeshInstance3D
var _marker_mi: MeshInstance3D
var _label_3d: Label3D
var _anim_phase: float = 0.0
var _last_tap_dir: Vector2 = Vector2.ZERO
var _last_tap_time: float = -10.0


func setup(p_team_side: int, p_idx: int, p_data: Dictionary, kit: Dictionary, anchor: Vector3) -> void:
	team_side = p_team_side
	player_idx = p_idx
	player_name = str(p_data.get("name", "SPELARE"))
	jersey_number = int(p_data.get("number", p_idx))
	var stats: Array = p_data.get("stats", [0.8])
	skill = float(stats[0]) if not stats.is_empty() else 0.80
	base_stats = []
	for i in range(6):
		base_stats.append(float(stats[i]) if i < stats.size() else skill)
	home_anchor = anchor
	facing_dir = Vector3(0.0, 0.0, 1.0 if team_side == 0 else -1.0)
	ai_tackle_timer = 0.0

	_meshes = ModelLibrary.get_kit_meshes_player(kit)

	_upper_mi = MeshInstance3D.new()
	_upper_mi.mesh = _meshes.get("still_upper", ArrayMesh.new())
	add_child(_upper_mi)

	_lower_mi = MeshInstance3D.new()
	_lower_mi.mesh = _meshes.get("still_lower", ArrayMesh.new())
	add_child(_lower_mi)

	_shadow_mi = MeshInstance3D.new()
	_shadow_mi.mesh = ModelLibrary.get_field_prop_mesh("player_shadow1")
	_shadow_mi.position = Vector3(0.0, 0.015, 0.0)
	add_child(_shadow_mi)

	_marker_mi = MeshInstance3D.new()
	_marker_mi.mesh = ModelLibrary.get_field_prop_mesh("marker1" if team_side == 0 else "marker2")
	_marker_mi.position = Vector3(0.0, 0.025, 0.0)
	_marker_mi.visible = false
	add_child(_marker_mi)

	_label_3d = Label3D.new()
	_label_3d.text = str(jersey_number)
	_label_3d.position = Vector3(0.0, 2.08, 0.0)
	_label_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label_3d.font_size = 24
	_label_3d.outline_size = 6
	_label_3d.modulate = Color(1.0, 0.95, 0.45) if team_side == 0 else Color(0.75, 0.90, 1.0)
	add_child(_label_3d)

	_apply_facing_rotation()


func get_team_side() -> int:
	return team_side


func _r2(v: float) -> float:
	return snappedf(v, 0.01)


func get_debug_id() -> String:
	return "%s#%d" % ["H" if team_side == 0 else "A", jersey_number]


func set_ai_state(state: String, target: Vector3 = Vector3.ZERO) -> void:
	ai_target = target
	if state != ai_state:
		var prev: String = ai_state
		ai_state = state
		BugReporter.log_event("ai", "state_change", {
			"player": get_debug_id(),
			"from": prev,
			"to": state,
			"pos": [_r2(position.x), _r2(position.z)],
			"target": [_r2(target.x), _r2(target.z)],
		})


func get_debug_dict() -> Dictionary:
	var ctrl: String = "AI"
	if is_human_controlled:
		ctrl = "P1" if human_slot == 1 else "P2"
	var timers: Dictionary = {}
	if sprint_timer > 0.0:
		timers["sprint"] = _r2(sprint_timer)
	if tackle_cooldown > 0.0:
		timers["tackle_cd"] = _r2(tackle_cooldown)
	if steal_stun_timer > 0.0:
		timers["stun"] = _r2(steal_stun_timer)
	if possession_shield_timer > 0.0:
		timers["shield"] = _r2(possession_shield_timer)
	if shot_anim_timer > 0.0:
		timers["shot_anim"] = _r2(shot_anim_timer)
	if celebrate_timer > 0.0:
		timers["celebrate"] = _r2(celebrate_timer)
	var d: Dictionary = {
		"id": get_debug_id(),
		"name": player_name,
		"ctrl": ctrl,
		"pos": [_r2(position.x), _r2(position.z)],
		"vel": [_r2(vel.x), _r2(vel.z)],
		"facing": [_r2(facing_dir.x), _r2(facing_dir.z)],
		"ai_state": ai_state,
		"ai_target": [_r2(ai_target.x), _r2(ai_target.z)],
	}
	if not timers.is_empty():
		d["timers"] = timers
	return d


func set_controlled(controlled: bool, p_human_slot: int = 1) -> void:
	is_human_controlled = controlled
	human_slot = p_human_slot
	if _marker_mi != null:
		_marker_mi.visible = controlled
	if _label_3d != null:
		_label_3d.modulate = Color(1.0, 0.92, 0.2) if controlled else (Color(0.95, 0.72, 0.72) if team_side == 0 else Color(0.72, 0.85, 1.0))


func take_snapshot(ball_pos: Vector3) -> void:
	snap_prev = snap_latest
	snap_latest = atan2(ball_pos.z - position.z, ball_pos.x - position.x)


## The delayed angle to the ball this player reacts to (0x40F002 index by stat3).
func snapshot_angle() -> float:
	return snap_latest if ClassicRules.keeper_uses_latest_snapshot(classic_stats) else snap_prev


func get_stick_ball_pos() -> Vector3:
	if GameState.is_classic_mode():
		return position + ClassicRules.carry_offset(facing_dir, ClassicRules.CARRY_DIST, ClassicRules.CARRY_ANGLE)
	# Ball rests slightly ahead and to the stick side of player
	var fwd: Vector3 = facing_dir.normalized()
	var right: Vector3 = Vector3(-fwd.z, 0.0, fwd.x)
	return position + fwd * 0.62 + right * 0.14


func trigger_shot_anim(kind: String) -> void:
	shot_anim_type = kind
	shot_anim_timer = 0.28


func trigger_celebrate(dur: float = 2.6) -> void:
	celebrate_timer = dur


func register_direction_tap(dir_2d: Vector2) -> void:
	if dir_2d.length_squared() < 0.25 or GameState.is_classic_mode():
		return
	var norm_d: Vector2 = dir_2d.normalized()
	var now: float = Time.get_ticks_msec() / 1000.0
	if _last_tap_dir.dot(norm_d) > 0.7 and (now - _last_tap_time) < 0.28:
		sprint_timer = 0.55
		BugReporter.log_event("input", "double_tap_sprint", {
			"player": get_debug_id(),
			"slot": human_slot,
			"dir": [_r2(norm_d.x), _r2(norm_d.y)],
		})
	_last_tap_dir = norm_d
	_last_tap_time = now


func step_movement(delta: float, move_input: Vector3, has_ball: bool, speed_mult: float = 1.0) -> void:
	if tackle_cooldown > 0.0:
		tackle_cooldown = maxf(0.0, tackle_cooldown - delta)
	if steal_stun_timer > 0.0:
		steal_stun_timer = maxf(0.0, steal_stun_timer - delta)
	if possession_shield_timer > 0.0:
		possession_shield_timer = maxf(0.0, possession_shield_timer - delta)
	if sprint_timer > 0.0:
		sprint_timer = maxf(0.0, sprint_timer - delta)
	if shot_anim_timer > 0.0:
		shot_anim_timer = maxf(0.0, shot_anim_timer - delta)
	if celebrate_timer > 0.0:
		celebrate_timer = maxf(0.0, celebrate_timer - delta)

	var base_speed: float
	if GameState.is_classic_mode() and not classic_stats.is_empty():
		# Floorball.exe 0x40F524 / 0x40DFFE: stat5 * 10 m/s, stat5 * 8 with the ball. The
		# original has no sprint (no other factor on the human wanted speed, 0x40DB7E..0x40E055).
		base_speed = ClassicRules.run_speed(classic_stats, has_ball)
	else:
		base_speed = (5.4 + skill * 1.45) * speed_mult
		if has_ball:
			base_speed *= 0.94
		if sprint_timer > 0.0:
			base_speed *= 1.24

	var target_vel: Vector3 = Vector3.ZERO
	if move_input.length() > 0.08:
		var dir: Vector3 = Vector3(move_input.x, 0.0, move_input.z).normalized()
		var min_frac: float = 0.0 if GameState.is_classic_mode() else 0.25
		var frac: float = clampf(move_input.length(), min_frac, 1.0)
		if GameState.is_classic_mode() and is_human_controlled:
			frac = ClassicRules.stick_speed_fraction(move_input.length())
		target_vel = dir * base_speed * frac
		if GameState.is_classic_mode() and classic_speed_cap >= 0.0 and target_vel.length() > classic_speed_cap:
			target_vel = target_vel.normalized() * classic_speed_cap
		facing_dir = facing_dir.lerp(dir, clampf(delta * 16.0, 0.0, 1.0)).normalized()

	if GameState.is_classic_mode() and not classic_stats.is_empty():
		var acc: float = ClassicRules.acceleration(classic_stats) * delta
		vel.x = move_toward(vel.x, target_vel.x, acc)
		vel.z = move_toward(vel.z, target_vel.z, acc)
		vel.y = 0.0
		var step_scale: float = 1.0
		if not classic_avoid.is_empty():
			var out_v: Array = []
			step_scale = ClassicRules.apply_avoidance(position, vel, classic_avoid, out_v)
			vel = out_v[0]
		position += vel * step_scale * delta
		position.y = 0.0
		var bx: float = ClassicRules.PLAYER_BOUND_X
		var bz: float = ClassicRules.PLAYER_BOUND_Z
		if absf(position.x) > bx:
			position.x = signf(position.x) * bx
			vel.x *= 0.001
		if absf(position.z) > bz:
			position.z = signf(position.z) * bz
			vel.z *= 0.001
	else:
		vel = vel.lerp(target_vel, clampf(delta * 14.0, 0.0, 1.0))
		position += vel * delta
		position.y = 0.0
		# Keep inside rink boards (rounded corners)
		clamp_to_rink()
	_apply_facing_rotation()
	_update_animation(delta)


func clamp_to_rink() -> void:
	var max_x: float = FloorballBall.RINK_HALF_X - 0.35
	var max_z: float = FloorballBall.RINK_HALF_Z - 0.35
	position.x = clampf(position.x, -max_x, max_x)
	position.z = clampf(position.z, -max_z, max_z)

	var inner_x: float = FloorballBall.RINK_HALF_X - FloorballBall.CORNER_R
	var inner_z: float = FloorballBall.RINK_HALF_Z - FloorballBall.CORNER_R
	if absf(position.x) > inner_x and absf(position.z) > inner_z:
		var cx: float = signf(position.x) * inner_x
		var cz: float = signf(position.z) * inner_z
		var dx: float = position.x - cx
		var dz: float = position.z - cz
		var dist: float = sqrt(dx * dx + dz * dz)
		var max_r: float = FloorballBall.CORNER_R - 0.35
		if dist > max_r and dist > 0.0001:
			position.x = cx + (dx / dist) * max_r
			position.z = cz + (dz / dist) * max_r

	# Also keep outside the interior of goal cages
	for sgn in [-1.0, 1.0]:
		var gz_min: float = minf(sgn * FloorballBall.GOAL_Z, sgn * FloorballBall.GOAL_BACK_Z) - 0.25
		var gz_max: float = maxf(sgn * FloorballBall.GOAL_Z, sgn * FloorballBall.GOAL_BACK_Z) + 0.25
		if position.z > gz_min and position.z < gz_max and absf(position.x) < FloorballBall.GOAL_HALF_W + 0.25:
			if absf(position.z - sgn * FloorballBall.GOAL_Z) < absf(position.z - sgn * FloorballBall.GOAL_BACK_Z):
				position.z = sgn * (FloorballBall.GOAL_Z - 0.28)
			else:
				position.z = sgn * (FloorballBall.GOAL_BACK_Z + 0.28)


func _apply_facing_rotation() -> void:
	# PL_ANIM stick/front faces -Z in local model space -> yaw = atan2(-facing.x, -facing.z)
	rotation.y = atan2(-facing_dir.x, -facing_dir.z)


func _update_animation(delta: float) -> void:
	if _upper_mi == null or _lower_mi == null:
		return
	var speed: float = Vector2(vel.x, vel.z).length()

	if celebrate_timer > 0.0:
		_upper_mi.mesh = _meshes.get("happy_upper", _meshes["still_upper"])
		_lower_mi.mesh = _meshes.get("still_lower", ArrayMesh.new())
		return

	if shot_anim_timer > 0.0:
		_upper_mi.mesh = _meshes.get(shot_anim_type + "_upper", _meshes["still_upper"])
		_lower_mi.mesh = _meshes.get(shot_anim_type + "_lower", _meshes["still_lower"])
		return

	# 0x415CC7: while the pass, shoot or tackle hold timer runs, only the upper body
	# switches to the backswing: frame int(1.99*hold) of {shotmed, shothigh} (0x45EE7C).
	# The legs keep their running animation.
	var backswing: String = ""
	if classic_backswing_hold >= 0.0:
		backswing = "shothigh_upper" if int(classic_backswing_hold * 1.99) >= 1 else "shotmed_upper"

	if speed > 0.65:
		_anim_phase += delta * (speed * 2.2)
		var frame: int = (int(floorf(_anim_phase)) % 8) + 1
		_upper_mi.mesh = _meshes.get("upperbody_%d" % frame, _meshes["still_upper"])
		_lower_mi.mesh = _meshes.get("lowerbody_%d" % frame, _meshes["still_lower"])
	else:
		_upper_mi.mesh = _meshes.get("still_upper", ArrayMesh.new())
		_lower_mi.mesh = _meshes.get("still_lower", ArrayMesh.new())
	if not backswing.is_empty():
		_upper_mi.mesh = _meshes.get(backswing, _upper_mi.mesh)
