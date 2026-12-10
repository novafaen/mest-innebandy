class_name FloorballBall
extends Node3D

signal goal_scored(scoring_team: int, was_top_corner: bool)
signal shot_saved_by_keeper(keeper_team: int)
signal ball_out_of_play(pos: Vector3)

# Inner board face of the original FIELD model (inre_band): 20 x 40 with 1 m corner radius.
const RINK_HALF_X: float = 10.0
const RINK_HALF_Z: float = 20.0
const CORNER_R: float = 1.0
const BALL_R: float = 0.11

const GOAL_Z: float = 16.53
const GOAL_BACK_Z: float = 17.18
const GOAL_HALF_W: float = 0.80
const GOAL_H: float = 1.15

var vel: Vector3 = Vector3.ZERO
var owner_player: Node = null  # FieldPlayer or null
var last_touch_team: int = -1
var last_touch_player: Node = null
var pickup_cooldown: float = 0.0
var is_shot_in_flight: bool = false
var goal_locked: bool = false
## Classic: no goal can be scored while a restart is on (0x4121F1: dead flag 0x45E28C skips
## straight to the cage walls). Set by the match controller.
var goals_enabled: bool = true
## Seconds since the ball was last released (0 = not in flight). Original 0x462FC0.
var flight_time: float = 0.0
## Always-running clock for the reception re-roll rhythm (flight_time stops at rest).
var _roll_clock: float = 0.0
## Last release type: ClassicRules.ACTION_SHOT / _PASS / _POKE. Original 0x45E2B4.
var last_action: int = 0
## Players that already rolled for reception during the current flight (Classic).
var reception_rolled: Dictionary = {}

var _ball_mesh: MeshInstance3D
var _shadow_mesh: MeshInstance3D
var _last_board_log_t: float = -10.0


func _ready() -> void:
	_ball_mesh = MeshInstance3D.new()
	_ball_mesh.mesh = ModelLibrary.get_field_prop_mesh("ball")
	add_child(_ball_mesh)

	_shadow_mesh = MeshInstance3D.new()
	_shadow_mesh.mesh = ModelLibrary.get_field_prop_mesh("ball_shadow")
	_shadow_mesh.top_level = true
	add_child(_shadow_mesh)


func reset_center() -> void:
	position = Vector3(0.0, 0.02, 0.0)
	vel = Vector3.ZERO
	owner_player = null
	last_touch_player = null
	pickup_cooldown = 0.25
	is_shot_in_flight = false
	goal_locked = false
	flight_time = 0.0
	reception_rolled.clear()
	_sync_shadow()


## Classic reception rolls (per-player flag 0x451908): a player in reach rolls, the flag is
## set (0x411530); on the next simulation call the set flag is cleared instead of rolling
## (0x4114D8 -> 0x411C59); leaving reach or the angle also clears it. So a player in reach
## rolls every other call: 2 / ClassicRules.vertical_calls_per_second() seconds.
func can_roll_reception(node: Node) -> bool:
	if not reception_rolled.has(node):
		return true
	var interval: float = 2.0 / ClassicRules.vertical_calls_per_second()
	return _roll_clock - float(reception_rolled[node]) >= interval - 0.001


func clear_reception(node: Node) -> void:
	reception_rolled.erase(node)


func mark_reception_rolled(node: Node) -> void:
	reception_rolled[node] = _roll_clock


func release_with_velocity(v: Vector3, shooter: Node, is_shot: bool, action: int = -1) -> void:
	flight_time = 0.01  # 0x40E237: set to 0.01 on release, counts up while free
	last_action = action if action >= 0 else (ClassicRules.ACTION_SHOT if is_shot else ClassicRules.ACTION_PASS)
	reception_rolled.clear()
	owner_player = null
	last_touch_player = shooter
	if shooter != null and shooter.has_method("get_team_side"):
		last_touch_team = shooter.get_team_side()
	vel = v
	pickup_cooldown = 0.16 if is_shot else 0.12
	is_shot_in_flight = is_shot


func step_physics(delta: float) -> void:
	_roll_clock += delta
	if pickup_cooldown > 0.0:
		pickup_cooldown = maxf(0.0, pickup_cooldown - delta)

	if owner_player != null and is_instance_valid(owner_player):
		var carried_prev: Vector3 = position
		var stick_pos: Vector3 = owner_player.get_stick_ball_pos()
		position = stick_pos
		vel = owner_player.vel
		is_shot_in_flight = false
		flight_time = 0.0
		# 0x411E38 -> 0x41211C: the goal test runs for a carried ball too, so a player can
		# walk the ball over the goal line.
		if GameState.is_classic_mode() and not goal_locked:
			_check_goal_collisions(carried_prev)
		_sync_shadow()
		return

	var prev_pos: Vector3 = position
	if flight_time > 0.0:
		flight_time += delta
	var is_classic: bool = GameState.is_classic_mode()
	if is_classic:
		# Classic 1997, verified in Floorball.exe (see ClassicRules for addresses):
		# horizontal speed damped always (0x412693), vertical g=10 + 0.5%/tick drag, clamp +-5.
		var h_spd: float = Vector2(vel.x, vel.z).length()
		if h_spd > 0.0:
			var new_spd: float = ClassicRules.damp_horizontal_speed(h_spd, delta)
			var ratio: float = new_spd / h_spd
			vel.x *= ratio
			vel.z *= ratio
			var sw: float = ClassicRules.swerve_angle(new_spd, position.y, delta)
			if sw != 0.0:
				var c: float = cos(sw)
				var s: float = sin(sw)
				vel = Vector3(vel.x * c - vel.z * s, vel.y, vel.x * s + vel.z * c)
		if position.y > 0.0 or vel.y != 0.0:
			vel.y = ClassicRules.step_vertical_velocity(vel.y, delta)
	else:
		# Enhanced gravity & drag
		vel.y -= 9.8 * delta
		var on_floor: bool = position.y <= 0.03
		var drag: float = 0.48 if on_floor else 0.25
		vel.x *= maxf(0.0, 1.0 - drag * delta)
		vel.z *= maxf(0.0, 1.0 - drag * delta)
		if on_floor:
			var h_spd: float = Vector2(vel.x, vel.z).length()
			if h_spd > 0.001:
				var new_spd: float = maxf(0.0, h_spd - 0.65 * delta)
				var ratio: float = new_spd / h_spd
				vel.x *= ratio
				vel.z *= ratio

	position += vel * delta
	if is_classic and position.y > ClassicRules.BALL_CEILING_Y:
		position.y = ClassicRules.BALL_CEILING_Y  # 0x411DE2

	# Spin visual
	if vel.length() > 0.2:
		_ball_mesh.rotate_x(vel.z * delta * 3.0)
		_ball_mesh.rotate_z(-vel.x * delta * 3.0)

	# Floor bounce
	if position.y < 0.0:
		position.y = 0.0
		if is_classic:
			vel.y = ClassicRules.floor_bounce_vy(vel.y)  # 0x412769
			if absf(vel.y) > 1.4:
				AudioManager.play_sfx("bounce", -8.0, randf_range(0.95, 1.08))
		else:
			if absf(vel.y) > 0.7:
				vel.y = -vel.y * 0.42
				if absf(vel.y) > 1.4:
					AudioManager.play_sfx("bounce", -8.0, randf_range(0.95, 1.08))
			else:
				vel.y = 0.0
		is_shot_in_flight = false

	# Rink boards + rounded corners
	_collide_rink_boards()

	# Goals check (both Z = +16.53 and Z = -16.53)
	if not goal_locked:
		_check_goal_collisions(prev_pos)
	else:
		_keep_in_net(prev_pos)

	_sync_shadow()


func _sync_shadow() -> void:
	if _shadow_mesh != null:
		_shadow_mesh.global_position = Vector3(position.x, 0.025, position.z)
		var s: float = clampf(1.0 - position.y * 0.22, 0.45, 1.0)
		_shadow_mesh.scale = Vector3(s, 1.0, s)


## Classic boards, 0x411E4B..0x41211C: only for a free ball during play.
func _collide_classic_boards() -> void:
	var hx: float = ClassicRules.RINK_HALF_X
	var hz: float = ClassicRules.RINK_HALF_Z
	var rest: float = ClassicRules.BOARD_RESTITUTION
	var out: bool = false
	var bounced: bool = false
	if absf(position.x) > hx:
		if ClassicRules.ball_goes_over_boards(position.y, false):
			out = true
		else:
			position.x = signf(position.x) * hx
			vel.x = -vel.x * rest
			bounced = true
	if position.z > hz:
		if ClassicRules.ball_goes_over_boards(position.y, false):
			out = true
		else:
			position.z = hz
			vel.z = -vel.z * rest
			bounced = true
	elif position.z < -hz:
		if ClassicRules.ball_goes_over_boards(position.y, true):
			out = true
		else:
			position.z = -hz
			vel.z = -vel.z * rest
			bounced = true
	if out:
		ball_out_of_play.emit(position)
	if bounced:
		is_shot_in_flight = false
		if vel.length() > 2.2:
			AudioManager.play_sfx("bounce", -5.0, randf_range(0.95, 1.05))


func _collide_rink_boards() -> void:
	if GameState.is_classic_mode() and owner_player == null:
		_collide_classic_boards()
		return
	var inner_x: float = RINK_HALF_X - CORNER_R
	var inner_z: float = RINK_HALF_Z - CORNER_R
	var rest: float = 0.70 if GameState.is_classic_mode() else 0.68
	var bounced: bool = false

	if absf(position.x) > inner_x and absf(position.z) > inner_z:
		var cx: float = signf(position.x) * inner_x
		var cz: float = signf(position.z) * inner_z
		var dx: float = position.x - cx
		var dz: float = position.z - cz
		var dist: float = sqrt(dx * dx + dz * dz)
		var max_r: float = CORNER_R - BALL_R
		if dist > max_r and dist > 0.0001:
			var nx: float = dx / dist
			var nz: float = dz / dist
			position.x = cx + nx * max_r
			position.z = cz + nz * max_r
			var vn: float = vel.x * nx + vel.z * nz
			if vn > 0.0:
				vel.x -= (1.0 + rest) * vn * nx
				vel.z -= (1.0 + rest) * vn * nz
				bounced = true
	else:
		if position.x > RINK_HALF_X - BALL_R:
			position.x = RINK_HALF_X - BALL_R
			if vel.x > 0.0:
				vel.x = -vel.x * rest
				bounced = true
		elif position.x < -(RINK_HALF_X - BALL_R):
			position.x = -(RINK_HALF_X - BALL_R)
			if vel.x < 0.0:
				vel.x = -vel.x * rest
				bounced = true

		if position.z > RINK_HALF_Z - BALL_R:
			position.z = RINK_HALF_Z - BALL_R
			if vel.z > 0.0:
				vel.z = -vel.z * rest
				bounced = true
		elif position.z < -(RINK_HALF_Z - BALL_R):
			position.z = -(RINK_HALF_Z - BALL_R)
			if vel.z < 0.0:
				vel.z = -vel.z * rest
				bounced = true

	if bounced:
		is_shot_in_flight = false
		if vel.length() > 6.0:
			var now: float = Time.get_ticks_msec() / 1000.0
			if now - _last_board_log_t > 0.25:
				_last_board_log_t = now
				BugReporter.log_event("ball", "board_bounce", {
					"pos": [snappedf(position.x, 0.01), snappedf(position.z, 0.01)],
					"spd": snappedf(vel.length(), 0.01),
				})
		if vel.length() > 2.2:
			AudioManager.play_sfx("bounce", -5.0, randf_range(0.95, 1.05))


## Classic goal cage (0x4124F5..0x41268D, segment test 0x412940): side walls at
## x = +-POST_X from the goal line to the back, back wall between the posts. Crossing a
## side wall mirrors x through it, vx *= -0.1, vz *= 0.25; crossing the back wall mirrors
## z, vz *= -0.1, vx *= 0.25. A ball can only get inside through the goal line.
func _classic_cage_walls(prev_pos: Vector3, front_z: float, back_z: float) -> void:
	var a := Vector2(prev_pos.x, prev_pos.z)
	for wx in [-ClassicRules.POST_X, ClassicRules.POST_X]:
		var b := Vector2(position.x, position.z)
		if _segments_cross(a, b, Vector2(wx, front_z), Vector2(wx, back_z)):
			position.x = 2.0 * wx - position.x
			vel.x *= -0.1
			vel.z *= 0.25
	var b2 := Vector2(position.x, position.z)
	if _segments_cross(a, b2, Vector2(-ClassicRules.POST_X, back_z), Vector2(ClassicRules.POST_X, back_z)):
		position.z = 2.0 * back_z - position.z
		vel.x *= 0.25
		vel.z *= -0.1


static func _segments_cross(p1: Vector2, p2: Vector2, q1: Vector2, q2: Vector2) -> bool:
	var d1: float = (q2 - q1).cross(p1 - q1)
	var d2: float = (q2 - q1).cross(p2 - q1)
	var d3: float = (p2 - p1).cross(q1 - p1)
	var d4: float = (p2 - p1).cross(q2 - p1)
	return ((d1 > 0.0) != (d2 > 0.0)) and ((d3 > 0.0) != (d4 > 0.0))


## After a goal the net catches the ball. Classic: the cage walls keep running while the
## ball is dead (0x4124F5 only needs a free ball), so the ball is mirrored back in.
## Enhanced: clamp inside the cage and let the net soak up the speed.
func _keep_in_net(prev_pos: Vector3) -> void:
	var sgn: float = 1.0 if position.z >= 0.0 else -1.0
	if GameState.is_classic_mode():
		if owner_player == null:
			_classic_cage_walls(prev_pos, sgn * ClassicRules.GOAL_LINE_Z, sgn * ClassicRules.GOAL_BACK_Z)
		return
	if absf(prev_pos.z) < GOAL_Z:
		return
	var lim_x: float = GOAL_HALF_W - BALL_R
	if absf(position.x) > lim_x:
		position.x = signf(position.x) * lim_x
		vel.x = -vel.x * 0.2
	var lim_z: float = GOAL_BACK_Z - BALL_R
	if absf(position.z) > lim_z:
		position.z = sgn * lim_z
		vel.z = -vel.z * 0.2
	elif absf(position.z) < GOAL_Z + BALL_R:
		# Do not let a rebound off the back roll out over the goal line again.
		position.z = sgn * (GOAL_Z + BALL_R)
		vel.z = 0.0
	if position.y > GOAL_H - BALL_R:
		position.y = GOAL_H - BALL_R
		vel.y = minf(vel.y, 0.0)


func _check_goal_collisions(prev_pos: Vector3) -> void:
	# Away defends Z = +16.53 (Home team 0 scores when ball enters +16.53 from Z < 16.53)
	# Home defends Z = -16.53 (Away team 1 scores when ball enters -16.53 from Z > -16.53)
	var is_classic: bool = GameState.is_classic_mode()
	# Classic uses the physics goal table (0x43D290) on the ball centre; Enhanced the model.
	var half_w: float = ClassicRules.POST_X if is_classic else GOAL_HALF_W
	var pad: float = 0.0 if is_classic else BALL_R
	for defending_team in [0, 1]:
		var sgn: float = -1.0 if defending_team == 0 else 1.0
		var front_z: float = sgn * (ClassicRules.GOAL_LINE_Z if is_classic else GOAL_Z)
		var back_z: float = sgn * (ClassicRules.GOAL_BACK_Z if is_classic else GOAL_BACK_Z)

		# Check crossing front goal plane from front toward goal
		var crossed_front: bool = (
			(sgn > 0.0 and prev_pos.z <= front_z and position.z > front_z)
			or (sgn < 0.0 and prev_pos.z >= front_z and position.z < front_z)
		)
		if crossed_front:
			var scored: bool
			if is_classic:
				# 0x41227B: the segment prev -> now must cross the line between the posts
				# (no height check; the ball never rises above 1.0).
				var t: float = (front_z - prev_pos.z) / (position.z - prev_pos.z)
				scored = absf(lerpf(prev_pos.x, position.x, t)) < half_w
			else:
				scored = absf(position.x) < GOAL_HALF_W - 0.04 and position.y < GOAL_H - 0.04
			if scored and goals_enabled:
				var scoring_team: int = 1 if defending_team == 0 else 0
				var top_corner: bool = position.y > 0.65 or absf(position.x) > 0.45
				goal_locked = true
				vel *= 0.25
				owner_player = null
				BugReporter.log_event("ball", "goal_line_crossed", {
					"scoring_team": scoring_team,
					"top_corner": top_corner,
					"pos": [snappedf(position.x, 0.01), snappedf(position.y, 0.01), snappedf(position.z, 0.01)],
				})
				goal_scored.emit(scoring_team, top_corner)
				return
			# Post or crossbar deflection (Enhanced only — the original has no post/crossbar
			# rebound: the ball either enters between the posts or misses, 0x412138..0x41228E)
			if not GameState.is_classic_mode() and absf(position.x) < GOAL_HALF_W + 0.14 and position.y < GOAL_H + 0.14:
				vel.z = -vel.z * 0.6
				vel.x += randf_range(-1.5, 1.5)
				position.z = front_z - sgn * (BALL_R + 0.03)
				BugReporter.log_event("ball", "post_hit", {
					"defending_team": defending_team,
					"pos": [snappedf(position.x, 0.01), snappedf(position.y, 0.01), snappedf(position.z, 0.01)],
				})
				AudioManager.play_sfx("bounce", -2.0, 1.25)
				if is_shot_in_flight:
					AudioManager.play_sfx("oooh", -4.0)
					AudioManager.play_commentator("miss")
				is_shot_in_flight = false
				return

		if is_classic:
			# 0x4124F5..0x41268D: free ball only; walls are segments, the ball is mirrored
			# through a wall it crossed this step.
			if owner_player == null:
				_classic_cage_walls(prev_pos, front_z, back_z)
			continue

		# Exterior cage collision (sides & back of net so ball can go behind the goal!)
		# The front face is open: the zone starts exactly at the goal line, otherwise a
		# shot landing within BALL_R in front of the line gets teleported behind the net.
		var far_z: float = back_z + sgn * pad
		var min_z: float = minf(front_z, far_z)
		var max_z: float = maxf(front_z, far_z)
		if position.z >= min_z and position.z <= max_z and absf(position.x) <= half_w + pad and position.y <= GOAL_H + pad:
			# Push out along shallowest axis (back or side)
			var dx_side: float = (half_w + pad) - absf(position.x)
			var dz_back: float = absf(position.z - (back_z + sgn * pad))
			if dz_back < dx_side:
				position.z = back_z + sgn * (pad + 0.02)
				if GameState.is_classic_mode():
					vel.z = -vel.z * 0.10
					vel.x *= 0.25
				else:
					vel.z = -vel.z * 0.5
			else:
				var sx: float = 1.0 if position.x >= 0.0 else -1.0
				position.x = sx * (half_w + pad + 0.02)
				if GameState.is_classic_mode():
					vel.x = -vel.x * 0.10
					vel.z *= 0.25
				else:
					vel.x = -vel.x * 0.5
			AudioManager.play_sfx("bounce", -6.0)
