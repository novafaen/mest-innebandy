class_name Goalkeeper
extends Node3D

signal ball_caught(keeper: Goalkeeper)
signal outlet_thrown(keeper: Goalkeeper, target_mate: FieldPlayer)
signal shot_saved(keeper: Goalkeeper)

var team_side: int = 0  # 0 defends Z = -16.25 (faces +Z), 1 defends Z = +16.25 (faces -Z)
var player_name: String = "GOALKEEPER"
var jersey_number: int = 1
var skill: float = 0.80
var base_stats: Array = [0.8, 0.8, 0.8, 0.8, 0.8, 0.8]
var classic_stats: Array = []
var opponent_keeper: Node3D = null
var _classic_hold_t: float = 0.0
## Wanted heading 0x4517D0 in the original's convention (direction (cos, sin) in x/z).
## CLASSIC-APPROX: start value (straight up the rink) not taken from the exe.
var _classic_heading: float = 0.0
var _classic_press_t: float = 0.0
var _classic_press_target: float = 0.0
## Keeper reaction snapshots of the keeper -> ball angle (see ClassicRules.KEEPER_SNAPSHOT_PERIOD),
## taken for everyone at once by the match controller.
var _snap_latest: float = 0.0
var _snap_prev: float = 0.0
var vel: Vector3 = Vector3.ZERO

var is_human_controlled: bool = false
var human_slot: int = 0

var _meshes: Dictionary = {}
var _upper_mi: MeshInstance3D
var _lower_mi: MeshInstance3D
var _shadow_mi: MeshInstance3D
var _marker_mi: MeshInstance3D
var _label_3d: Label3D

var _crease_z: float = -16.15
var _save_pose_timer: float = 0.0
var _hold_timer: float = 0.0
var _has_ball: bool = false
var ai_state: String = "TRACK"
var ai_target_x: float = 0.0


func setup(p_team_side: int, p_data: Dictionary, kit: Dictionary) -> void:
	team_side = p_team_side
	player_name = str(p_data.get("name", "MÅLVAKT"))
	jersey_number = int(p_data.get("number", 1))
	var stats: Array = p_data.get("stats", [0.8])
	skill = float(stats[0]) if not stats.is_empty() else 0.80
	base_stats = []
	for i in range(6):
		base_stats.append(float(stats[i]) if i < stats.size() else skill)

	_crease_z = -16.12 if team_side == 0 else 16.12
	position = Vector3(0.0, 0.0, _crease_z)
	# KEEPER.L3D faces +Z in local model space -> Home faces +Z (rot=0), Away faces -Z (rot=PI)
	rotation.y = 0.0 if team_side == 0 else PI

	_meshes = ModelLibrary.get_kit_meshes_keeper(kit)

	_lower_mi = MeshInstance3D.new()
	_lower_mi.mesh = _meshes.get("gk1_lower", ArrayMesh.new())
	add_child(_lower_mi)

	_upper_mi = MeshInstance3D.new()
	_upper_mi.mesh = _meshes.get("gk1_upper", ArrayMesh.new())
	add_child(_upper_mi)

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
	_label_3d.modulate = Color(0.95, 0.72, 0.72) if team_side == 0 else Color(0.72, 0.85, 1.0)
	add_child(_label_3d)


func set_controlled(controlled: bool, p_human_slot: int = 1) -> void:
	is_human_controlled = controlled
	human_slot = p_human_slot
	if _marker_mi != null:
		_marker_mi.visible = controlled
	if _label_3d != null:
		_label_3d.modulate = Color(1.0, 0.92, 0.2) if controlled else (Color(0.95, 0.72, 0.72) if team_side == 0 else Color(0.72, 0.85, 1.0))
	if not controlled:
		rotation.y = 0.0 if team_side == 0 else PI


func get_team_side() -> int:
	return team_side


func _r2(v: float) -> float:
	return snappedf(v, 0.01)


func get_debug_id() -> String:
	return "%s#GK%d" % ["H" if team_side == 0 else "A", jersey_number]


func set_ai_state(state: String) -> void:
	if state != ai_state:
		var prev: String = ai_state
		ai_state = state
		BugReporter.log_event("keeper", "state_change", {
			"keeper": get_debug_id(),
			"from": prev,
			"to": state,
			"x": _r2(position.x),
			"target_x": _r2(ai_target_x),
		})


func get_debug_dict(ball: FloorballBall) -> Dictionary:
	return {
		"id": get_debug_id(),
		"name": player_name,
		"pos": [_r2(position.x), _r2(position.z)],
		"ai_state": ai_state,
		"target_x": _r2(ai_target_x),
		"has_ball": (ball != null and ball.owner_player == self),
		"save_pose_t": _r2(_save_pose_timer),
		"hold_t": _r2(_hold_timer),
	}


func get_stick_ball_pos() -> Vector3:
	var fwd: Vector3 = Vector3(sin(rotation.y), 0.0, cos(rotation.y))
	if GameState.is_classic_mode():
		return position + ClassicRules.carry_offset(fwd, ClassicRules.KEEPER_CARRY_DIST, ClassicRules.KEEPER_CARRY_ANGLE) \
			+ Vector3(0.0, ClassicRules.KEEPER_CARRY_Y, 0.0)
	return position + fwd * 0.45 + Vector3(0.0, 0.04, 0.0)


func reset_crease() -> void:
	var cz: float = ClassicRules.KEEPER_Z if GameState.is_classic_mode() else 16.12
	_crease_z = -cz if team_side == 0 else cz
	position = Vector3(0.0, 0.0, _crease_z)
	rotation.y = 0.0 if team_side == 0 else PI
	set_controlled(false, 0)
	_save_pose_timer = 0.0
	_hold_timer = 0.0
	_has_ball = false
	ai_state = "TRACK"
	ai_target_x = 0.0
	_classic_heading = PI * 0.5 if team_side == 0 else -PI * 0.5
	_classic_press_t = 0.0
	# Snapshots start pointing up the rink (target x = 0) until the first real one.
	_snap_latest = _classic_heading
	_snap_prev = _classic_heading
	_set_pose(1)


func _set_pose(idx: int) -> void:
	if _lower_mi == null or _upper_mi == null:
		return
	var prefix: String = "gk2" if idx == 2 else "gk1"
	_lower_mi.mesh = _meshes.get(prefix + "_lower", ArrayMesh.new())
	_upper_mi.mesh = _meshes.get(prefix + "_upper", ArrayMesh.new())


func step_keeper(delta: float, ball: FloorballBall, teammates: Array, is_cpu_easy: bool, opponents: Array = [], human_controlled_team: bool = false, aim_vec: Vector3 = Vector3.ZERO) -> void:
	if _save_pose_timer > 0.0:
		_save_pose_timer = maxf(0.0, _save_pose_timer - delta)
		if _save_pose_timer == 0.0:
			_set_pose(1)

	# If keeper caught the ball, hold until human throws or 3s timer expires
	if ball.owner_player == self and GameState.is_classic_mode() and not classic_stats.is_empty() and not is_human_controlled:
		_step_classic_holding(delta, ball, teammates, opponents)
		return
	_classic_hold_t = 0.0
	_classic_press_t = 0.0

	if ball.owner_player == self:
		set_ai_state("HUMAN_HOLD" if is_human_controlled else "HOLDING")
		if is_human_controlled and aim_vec.length() > 0.15:
			var fwd_z: float = 1.0 if team_side == 0 else -1.0
			var clamped := Vector3(aim_vec.x, 0.0, maxf(0.25, aim_vec.z * fwd_z) * fwd_z).normalized()
			rotation.y = atan2(clamped.x, clamped.z)
		_hold_timer -= delta
		if _hold_timer <= 0.0:
			throw_outlet(ball, teammates, opponents, aim_vec, false, 0.5)
		return

	if GameState.is_classic_mode() and not classic_stats.is_empty():
		_step_classic_track_and_save(delta, ball, is_cpu_easy)
		return

	# Track ball laterally across goal mouth
	var is_classic: bool = GameState.is_classic_mode()
	var react_speed: float = (3.1 if is_cpu_easy else (4.2 + skill * 1.1)) if is_classic else (2.4 if is_cpu_easy else (3.9 + skill * 1.0))
	var target_x: float = clampf(ball.position.x * 0.72, -0.68, 0.68)
	ai_target_x = target_x
	position.x = move_toward(position.x, target_x, react_speed * delta)

	# Anticipate incoming shot -> drop to save pose (only when ball is in front of goal line)
	var dist_z: float = absf(ball.position.z - position.z)
	var ball_in_front: bool = (team_side == 0 and ball.position.z > position.z - 0.4) or (team_side == 1 and ball.position.z < position.z + 0.4)
	var toward_goal: bool = (team_side == 0 and ball.vel.z < -2.0) or (team_side == 1 and ball.vel.z > 2.0)
	if ball_in_front and toward_goal and dist_z < 5.0:
		set_ai_state("ANTICIPATE")
		_set_pose(2)
		_save_pose_timer = 0.35
	else:
		set_ai_state("TRACK")

	# Check save collision (respect pickup_cooldown for own rebounds/throws)
	if ball.owner_player == null and not ball.goal_locked and (ball.pickup_cooldown <= 0.0 or ball.last_touch_team != team_side):
		var dx: float = absf(ball.position.x - position.x)
		var dz: float = absf(ball.position.z - position.z)
		var save_reach_x: float
		var save_reach_y: float
		var eff_reach_x: float
		if is_classic:
			save_reach_x = 0.36 if is_cpu_easy else 0.48
			save_reach_y = 0.85 if is_cpu_easy else 1.05
			eff_reach_x = save_reach_x
		else:
			save_reach_x = 0.30 if is_cpu_easy else 0.42
			save_reach_y = 0.80 if is_cpu_easy else 1.00
			eff_reach_x = save_reach_x * (0.72 if ball.vel.length() > 21.0 else 1.0)
		if dx < eff_reach_x and dz < 0.38 and ball.position.y < save_reach_y:
			_set_pose(2)
			_save_pose_timer = 0.55
			if ball.vel.length() > 14.0 and randf() < 0.55:
				# Rebound deflection
				set_ai_state("SAVE_REBOUND")
				var out_dir: Vector3 = Vector3(randf_range(-0.8, 0.8), 0.15, 1.0 if team_side == 0 else -1.0).normalized()
				ball.release_with_velocity(out_dir * randf_range(6.0, 9.5), self, false)
				BugReporter.log_event("keeper", "save", {"keeper": get_debug_id(), "kind": "rebound", "ball_spd": _r2(ball.vel.length())})
			else:
				# Catch & distribute
				set_ai_state("SAVE_CATCH")
				ball.owner_player = self
				ball.last_touch_team = team_side
				ball.is_shot_in_flight = false
				_hold_timer = 3.5 if human_controlled_team else 0.75
				BugReporter.log_event("keeper", "save", {"keeper": get_debug_id(), "kind": "catch", "ball_spd": _r2(ball.vel.length())})
				ball_caught.emit(self)
			AudioManager.play_sfx("slash", -2.0)
			AudioManager.play_sfx("oooh", -5.0)
			AudioManager.play_commentator("raddn", true)
			shot_saved.emit(self)


## Classic CPU keeper holding the ball (see ClassicRules.KEEPER_*): slides back to x = 0
## and throws to the nearest teammate with an open sector, or after 5 s regardless.
func _step_classic_holding(delta: float, ball: FloorballBall, teammates: Array, opponents: Array) -> void:
	set_ai_state("HOLDING")
	_classic_hold_t += delta
	# 0x40F51C: speed stat5 * 8 * m(|x|) along the wanted heading 0x4517D0 - the lane to the
	# last open mate, or the 0/pi left over from tracking. Velocity follows the wanted heading
	# (0x4129F0 polar -> cartesian, stat4 acceleration per axis, 0x410620).
	var want_vx: float = cos(_classic_heading) * float(classic_stats[5]) * ClassicRules.KEEPER_HOLD_SPEED_FACTOR \
			* ClassicRules.keeper_speed_m(position.x)
	vel.x = move_toward(vel.x, want_vx, ClassicRules.acceleration(classic_stats) * delta)
	position.x = clampf(position.x + vel.x * delta, -ClassicRules.KEEPER_BOUND_X, ClassicRules.KEEPER_BOUND_X)
	var opps: Array = []  # untyped copy: opponents may be Array[FieldPlayer]
	opps.append_array(opponents)
	if opponent_keeper != null:
		opps.append(opponent_keeper)
	var threat: Array = ClassicRules.build_threat_table(position, opps)
	# 0x40F0B1: the closest mate whose sector threat is below 0.06.
	var best: FieldPlayer = null
	var best_d: float = 1000.0
	for m in teammates:
		var d: float = Vector2(m.position.x - position.x, m.position.z - position.z).length()
		if d < best_d and float(threat[ClassicRules.sector_of(position, m.position)]) < ClassicRules.KEEPER_OPEN_THREAT:
			best_d = d
			best = m
	if best != null:
		_classic_heading = atan2(best.position.z - position.z, best.position.x - position.x)  # 0x40F128
		if _classic_press_t <= 0.0:
			# 0x40F134: start pressing pass towards hold 0.3 + 0.7 d / rink width.
			_classic_press_t = ClassicRules.TICK * 0.4  # 0.01
			_classic_press_target = ClassicRules.cpu_keeper_pass_hold(best_d)
	if _classic_hold_t >= ClassicRules.KEEPER_MAX_HOLD_T:
		# 0x41125C: forced pass with hold 0.5, fired at once.
		_classic_release(ball, teammates, threat, ClassicRules.KEEPER_FORCED_PASS_HOLD)
		return
	if _classic_press_t > 0.0:
		_classic_press_t = minf(ClassicRules.MAX_HOLD, _classic_press_t + delta)
		if _classic_press_t >= _classic_press_target:  # 0x40F57F
			_classic_release(ball, teammates, threat, _classic_press_t)


## Pass button release (0x40EB15): the receiver is the safe lane closest to the wanted
## heading; a keeper with no candidate passes to field player 1.
func _classic_release(ball: FloorballBall, teammates: Array, threat: Array, hold: float) -> void:
	var mate: Node3D = ClassicRules.pass_receiver(position, _classic_heading, teammates, threat, self)
	if mate == null and not teammates.is_empty():
		mate = teammates[0]
	if mate != null:
		_classic_outlet(ball, mate as FieldPlayer, hold)


func take_snapshot(ball_pos: Vector3) -> void:
	_snap_prev = _snap_latest
	_snap_latest = atan2(ball_pos.z - position.z, ball_pos.x - position.x)


## Keeper throw: tap -> random +-20 deg up the rink; held -> lane to the mate, led as for
## field players (0x40ED1E, 0x40ED9F).
func _classic_outlet(ball: FloorballBall, mate: FieldPlayer, hold: float) -> void:
	var spd: float = ClassicRules.pass_speed(classic_stats, hold)
	var heading: float = ClassicRules.keeper_tap_heading(team_side)
	if hold > ClassicRules.PASS_LEAD_HOLD:
		var to_m := Vector3(mate.position.x - position.x, 0.0, mate.position.z - position.z)
		heading = ClassicRules.pass_lead_heading(atan2(to_m.z, to_m.x), mate.vel, to_m.length(), spd)
	var dir := Vector3(cos(heading), 0.0, sin(heading))
	ball.position.y = 0.5 - ClassicRules.BALL_Y_OFFSET  # keeper release height (0x40EE7E)
	ball.release_with_velocity(dir * spd + Vector3(0.0, ClassicRules.pass_vy(classic_stats, spd, true), 0.0), self, false)
	rotation.y = 0.0 if team_side == 0 else PI
	_hold_timer = 0.0
	_classic_hold_t = 0.0
	_classic_press_t = 0.0
	set_ai_state("TRACK")
	BugReporter.log_event("keeper", "outlet_pass", {"keeper": get_debug_id(), "target": mate.get_debug_id(), "hold": _r2(hold)})
	outlet_thrown.emit(self, mate)


## Classic (1997) keeper: positioning 0x40F1B6 / 0x410729, save roll 0x41154C.
func _step_classic_track_and_save(delta: float, ball: FloorballBall, is_cpu_easy: bool) -> void:
	# Target from the delayed snapshot of the angle keeper -> ball (0x451840 via 0x44C6F8).
	var angle: float = _snap_latest if ClassicRules.keeper_uses_latest_snapshot(classic_stats) else _snap_prev
	var target_x: float = ClassicRules.keeper_target_from_angle(angle)
	ai_target_x = target_x
	# Lateral shuffle with the original wanted speed and stat4 acceleration; z stays on the
	# line at ClassicRules.KEEPER_Z (0x410C00 skips z for the keeper).
	var dx: float = target_x - position.x
	if ClassicRules.keeper_speed_m(dx) != 0.0:
		_classic_heading = 0.0 if dx > 0.0 else PI  # 0x40F25C
	var want_vx: float = ClassicRules.keeper_wanted_vx(classic_stats, dx)
	vel.x = move_toward(vel.x, want_vx, ClassicRules.acceleration(classic_stats) * delta)
	vel.z = 0.0
	position.x += vel.x * delta
	if absf(position.x) > ClassicRules.KEEPER_BOUND_X:
		position.x = signf(position.x) * ClassicRules.KEEPER_BOUND_X
		vel.x *= 0.001
	set_ai_state("TRACK")

	if ball.owner_player != null or ball.goal_locked or not ball.can_roll_reception(self):
		return
	if ClassicRules.reception_blocked(ball.flight_time, ball.last_action, ball.last_touch_player == self, true):
		return
	var to_ball := Vector2(ball.position.x - position.x, ball.position.z - position.z)
	var dist: float = to_ball.length()
	if dist >= ClassicRules.reception_reach(ball.position.y, false):
		ball.clear_reception(self)
		return
	var fwd := Vector2(0.0, 1.0 if team_side == 0 else -1.0)
	if dist > 0.001 and absf(fwd.angle_to(to_ball)) >= ClassicRules.reception_half_angle(true):
		ball.clear_reception(self)
		return
	ball.mark_reception_rolled(self)
	var spd: float = Vector2(ball.vel.x, ball.vel.z).length()
	if not ClassicRules.keeper_saves(classic_stats, ball.position.y, spd, ball.flight_time):
		return
	if ClassicRules.own_shot_too_fresh(ball.flight_time, ball.last_action, ball.last_touch_team == team_side):
		return
	_set_pose(2)
	_save_pose_timer = 0.55
	var own_pass: bool = ball.last_touch_team == team_side and ball.last_action == ClassicRules.ACTION_PASS
	if ClassicRules.reception_deflects(ball.flight_time, own_pass):
		set_ai_state("SAVE_REBOUND")
		var heading: float = atan2(ball.vel.x, ball.vel.z) + ClassicRules.deflect_heading_offset()
		var nspd: float = spd * 0.45
		ball.release_with_velocity(Vector3(sin(heading) * nspd, minf(ClassicRules.MAX_BALL_VY, nspd * 0.7), cos(heading) * nspd), self, false, ClassicRules.ACTION_POKE)
		BugReporter.log_event("keeper", "save", {"keeper": get_debug_id(), "kind": "rebound", "ball_spd": _r2(spd)})
	else:
		set_ai_state("SAVE_CATCH")
		ball.owner_player = self
		ball.last_touch_team = team_side
		ball.is_shot_in_flight = false
		_classic_hold_t = 0.0  # outlet decision: _step_classic_holding
		BugReporter.log_event("keeper", "save", {"keeper": get_debug_id(), "kind": "catch", "ball_spd": _r2(spd)})
		ball_caught.emit(self)
	AudioManager.play_sfx("slash", -2.0)
	AudioManager.play_sfx("oooh", -5.0)
	AudioManager.play_commentator("raddn", true)
	shot_saved.emit(self)


func _min_lane_dist(from_pos: Vector3, to_pos: Vector3, opponents: Array) -> float:
	if opponents.is_empty():
		return 999.0
	var a := Vector2(from_pos.x, from_pos.z)
	var b := Vector2(to_pos.x, to_pos.z)
	var ab := b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.001:
		return 999.0
	var best_d: float = 999.0
	for opp in opponents:
		var ofp: FieldPlayer = opp
		if ofp == null or not is_instance_valid(ofp):
			continue
		var p := Vector2(ofp.position.x, ofp.position.z)
		var proj: float = (p - a).dot(ab) / len_sq
		if proj <= 0.05 or proj >= 0.95:
			continue
		var closest := a + ab * proj
		var d: float = p.distance_to(closest)
		if d < best_d:
			best_d = d
	return best_d


func throw_outlet(ball: FloorballBall, teammates: Array, opponents: Array = [], aim_vec: Vector3 = Vector3.ZERO, is_lob: bool = false, power: float = 0.5) -> FieldPlayer:
	if ball.owner_player != self:
		return null
	var fwd_z: float = 1.0 if team_side == 0 else -1.0
	var best_mate: FieldPlayer = null
	var best_score: float = -9999.0
	var best_lane_d: float = 999.0
	var has_aim: bool = aim_vec.length() > 0.2
	var aim_flat: Vector3 = Vector3(aim_vec.x, 0.0, aim_vec.z).normalized() if has_aim else Vector3.ZERO

	for m in teammates:
		var fp: FieldPlayer = m
		var d: float = fp.position.distance_to(position)
		if d <= 2.2 or d >= 18.0:
			continue
		var min_opp_d: float = 6.0
		if not opponents.is_empty():
			min_opp_d = 999.0
			for opp in opponents:
				var ofp: FieldPlayer = opp
				var od: float = ofp.position.distance_to(fp.position)
				if od < min_opp_d:
					min_opp_d = od
		var min_lane_d: float = _min_lane_dist(position, fp.position, opponents)
		var score: float
		if GameState.is_classic_mode():
			score = minf(min_opp_d, 6.0) * 1.8 - absf(d - 7.5) * 0.25
		else:
			var fwd_gain: float = clampf((fp.position.z - position.z) * fwd_z, 0.0, 14.0)
			score = minf(min_opp_d, 6.0) * 1.8 + fwd_gain * 0.14 - absf(d - 9.0) * 0.18
		if min_lane_d < 1.6:
			score -= (1.6 - min_lane_d) * 10.0
		if has_aim:
			var seg := Vector3(fp.position.x - position.x, 0.0, fp.position.z - position.z).normalized()
			score += aim_flat.dot(seg) * 12.0
		if score > best_score:
			best_score = score
			best_mate = fp
			best_lane_d = min_lane_d

	if is_lob:
		var dir: Vector3
		if aim_vec.length() > 0.15:
			dir = Vector3(aim_vec.x, 0.0, maxf(0.25, aim_vec.z * fwd_z) * fwd_z).normalized()
		elif best_mate != null:
			dir = Vector3(best_mate.position.x - position.x, 0.0, best_mate.position.z - position.z).normalized()
		else:
			dir = Vector3(randf_range(-0.35, 0.35), 0.0, fwd_z).normalized()
		var spd: float = lerpf(13.0, 20.0, clampf(power, 0.0, 1.0))
		var vy: float = lerpf(2.2, 4.2, clampf(power, 0.0, 1.0))
		ball.release_with_velocity(dir * spd + Vector3(0.0, vy, 0.0), self, false)
	else:
		var dir: Vector3 = Vector3(randf_range(-0.4, 0.4), 0.0, fwd_z).normalized()
		var spd: float = 14.0
		var vy: float = 0.35
		if best_mate != null:
			var lead: Vector3 = best_mate.position + best_mate.vel * 0.15 - position
			lead.y = 0.0
			var dist: float = lead.length()
			dir = lead.normalized() if dist > 0.1 else Vector3(0.0, 0.0, fwd_z)
			if GameState.is_classic_mode() and not classic_stats.is_empty():
				# 0x40F16D hold + 0x40EC49 pass speed; keeper release at y=0.5, vy=-0.1*speed (0x40EE7E)
				spd = ClassicRules.pass_speed(classic_stats, ClassicRules.cpu_keeper_pass_hold(dist))
				vy = ClassicRules.pass_vy(classic_stats, spd, true)
			else:
				spd = clampf(dist * 0.90 + 10.0, 12.0, 20.5)
				vy = 1.6 if best_lane_d < 1.6 else 0.35
		if GameState.is_classic_mode() and not classic_stats.is_empty():
			ball.position.y = 0.5 - ClassicRules.BALL_Y_OFFSET
		ball.release_with_velocity(dir * spd + Vector3(0.0, vy, 0.0), self, false)

	var was_human: bool = is_human_controlled
	rotation.y = 0.0 if team_side == 0 else PI
	_hold_timer = 0.0
	set_ai_state("TRACK")
	BugReporter.log_event("keeper", "outlet_pass", {
		"keeper": get_debug_id(),
		"target": best_mate.get_debug_id() if best_mate != null else "clear",
		"is_human": was_human,
		"is_lob": is_lob,
	})
	AudioManager.play_sfx("shot1", -3.0)
	outlet_thrown.emit(self, best_mate)
	return best_mate
