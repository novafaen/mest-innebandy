class_name ClassicRules
extends RefCounted
## Gameplay formulas for Classic (1997) mode, verified against a Capstone disassembly of
## Floorball.exe. Every formula cites the address it was read from.
## Anything not verified is tagged "CLASSIC-APPROX" here or at the call site.
##
## Coordinate note: the original rests the ball at y = 0.05 (centre height). Our floor is
## y = 0, so original_y = our_y + BALL_Y_OFFSET.
## Angles in the original are int32 with 2^32 = 2*PI.

const TICK: float = 0.025                 # 40 Hz fixed step (main loop 0x40A88A)
const BALL_Y_OFFSET: float = 0.05         # rest height 0x40C2DE / 0x4127E3
const BALL_CEILING_Y: float = 1.0 - BALL_Y_OFFSET  # 0x411DE2: y > 1.0 -> y = 1.0
const MAX_BALL_SPEED: float = 19.6        # cap after shot 0x40E289, pass 0x40EC84, poke 0x40E764
const MAX_BALL_VY: float = 5.0            # 0x40E364, 0x41283A..0x41286E

# Difficulty factors per stat, D = 0 (easy) / 1 / 2 (hard). 0x40C99F..0x40CA6A.
# stat0 and stat1 share one factor; stat2..stat5 each have their own.
const DIFF_FACTOR: Array = [
	[0.55, 0.55, 0.50, 0.30, 0.45, 0.70],
	[0.70, 0.70, 0.70, 0.65, 0.70, 0.80],
	[0.85, 0.85, 0.90, 1.00, 0.95, 0.90],
]
# 0x40CAFB: human team (vs CPU) gets flat 0.75. Exception (0x40CAEE): team slot 11 keeps its
# own stats when it was loaded from the user's custom file c:\inneband.ext (0x40C4B0); we
# have no such file, which matches the original without it.
const HUMAN_TEAM_STAT: float = 0.75
const HUMAN_VS_HUMAN_STAT: float = 0.848  # 0x40CA8D: 0.7 + 0.037 * k, k = 4 by default (0x40A378)


## Returns the 6 effective stats for a player, as set up by 0x40C970.
## base: the 6 stats from the team .BIN file (stat block at record +0x104).
static func effective_stats(base: Array, is_cpu: bool, opponent_is_cpu: bool, difficulty: int) -> Array:
	var out: Array = []
	for i in range(6):
		var b: float = float(base[i]) if i < base.size() else 0.8
		if is_cpu and not opponent_is_cpu:
			out.append(b * float(DIFF_FACTOR[clampi(difficulty, 0, 2)][i]))
		elif is_cpu:
			out.append(b)  # CPU vs CPU: base stats unchanged (falls through at 0x40CAE8)
		elif opponent_is_cpu:
			out.append(HUMAN_TEAM_STAT)
		else:
			out.append(HUMAN_VS_HUMAN_STAT)
	return out


## Run speed in m/s. 0x40F524 / 0x40F553: vel = stat5 * 8 with the ball, else stat5 * 10.
## Analog stick to wanted-speed fraction (0x40DBB7): below 20 % stand still, above 70 %
## full speed, proportional in between. Digital input is always full speed.
static func stick_speed_fraction(stick: float) -> float:
	if stick < 0.2:
		return 0.0
	if stick > 0.7:
		return 1.0
	return stick


static func run_speed(stats: Array, has_ball: bool) -> float:
	return float(stats[5]) * (8.0 if has_ball else 10.0)


## --- Ball physics (0x411DB0..0x4128C3) ---

## Horizontal speed after one step: speed * 0.75^(dt) - 0.56 * dt, clamped >= 0.
## 0x412693: speed = pow(0.75, arg*0.025) * speed - 0.014*arg (arg = fraction of a tick).
static func damp_horizontal_speed(speed: float, dt: float) -> float:
	return maxf(0.0, speed * pow(0.75, dt) - 0.56 * dt)


## Vertical velocity after one step. 0x412816: vy = 0.995 * (vy - 0.25) per 0.025 s tick,
## then clamped to [-5, 5]. Applied unless the ball rests exactly on the floor.
static func step_vertical_velocity(vy: float, dt: float) -> float:
	# 0x412816: each call does vy = 0.995 * (vy - 0.25), clamp [-5, 5]. Unlike the position
	# update (0x411DB1, scaled by arg) this ignores arg, and the main loop (0x40A88A) makes
	# floor(T)+1 calls per rendered frame (T = frame ms * 0.04, 0x416E40). Gravity therefore
	# depended on the 1997 frame rate. Closed form of n calls: fixed point -49.75.
	var n: float = vertical_calls_per_second() * dt
	vy = clampf(vy, -MAX_BALL_VY, MAX_BALL_VY)
	vy = VY_FIXED_POINT + (vy - VY_FIXED_POINT) * pow(0.995, n)
	return clampf(vy, -MAX_BALL_VY, MAX_BALL_VY)


const VY_FIXED_POINT: float = -0.24875 / 0.005  # v = 0.995 * (v - 0.25)
## CLASSIC-APPROX: the original had no frame limiter, so the reference frame rate cannot be
## read from the exe. Any rate in 20..39 fps gives 2 calls per frame; 30 fps -> 60 calls/s,
## i.e. ~15 m/s^2 effective gravity (vs 10 at one call per tick).
const REFERENCE_FPS: float = 30.0


static func vertical_calls_per_second() -> float:
	var ticks_per_frame: float = (1.0 / TICK) / REFERENCE_FPS
	return REFERENCE_FPS * (floorf(ticks_per_frame) + 1.0)


## Carried ball (0x411CD8..0x411DAC), relative to the movement heading H (the model heading
## 0x45F250 is H - 90 deg, 0x410D49): a field player holds it 0.75 m out at H + 55 deg on the
## floor; a keeper 0.4 m out at H - 30 deg at orig height 0.35.
const CARRY_DIST: float = 0.75
const CARRY_ANGLE: float = deg_to_rad(55.0)
const KEEPER_CARRY_DIST: float = 0.4
const KEEPER_CARRY_ANGLE: float = deg_to_rad(-30.0)
const KEEPER_CARRY_Y: float = 0.35 - BALL_Y_OFFSET


## Offset from the carrier for a heading direction (x, z) and a rotation towards +z.
static func carry_offset(fwd: Vector3, dist: float, angle: float) -> Vector3:
	var a: float = atan2(fwd.z, fwd.x) + angle
	return Vector3(cos(a) * dist, 0.0, sin(a) * dist)


## Swerve of a fast high ball (0x4126E5..0x412729): when speed > 9.8 and orig y > 0.15 the
## heading turns by speed * 53261 angle units per tick (2^32 units = 2 pi), towards +z of +x.
const SWERVE_MIN_SPEED: float = 9.8
const SWERVE_MIN_Y: float = 0.15 - BALL_Y_OFFSET
const SWERVE_RAD_PER_SPEED_TICK: float = 53261.0032 * TAU / 4294967296.0


static func swerve_angle(speed: float, our_y: float, dt: float) -> float:
	if speed <= SWERVE_MIN_SPEED or our_y <= SWERVE_MIN_Y:
		return 0.0
	return speed * SWERVE_RAD_PER_SPEED_TICK * dt / TICK


## Floor bounce, 0x412769..0x4127ED: vy *= -0.7, then |vy| < 0.6 -> 0.
static func floor_bounce_vy(vy: float) -> float:
	var nv: float = -vy * 0.7
	return 0.0 if absf(nv) < 0.6 else nv


## --- Rink and goal geometry (physics, ball centre) ---
## The boards bound the ball centre at +-rink_width/2, +-rink_length/2 (0x411E4B..0x41209F,
## rink 20 x 40 set at 0x40D382): a plain rectangle, the ball is clamped to the bound and the
## normal velocity multiplied by -0.7.
const RINK_HALF_X: float = 10.0
const RINK_HALF_Z: float = 20.0
const BOARD_RESTITUTION: float = 0.7
## Goal table 0x43D290 (per end: post x, post x, back z, goal line z).
const POST_X: float = 0.74
const GOAL_LINE_Z: float = 16.5
const GOAL_BACK_Z: float = 17.04


## Restart spot after the ball left play, 0x40BFD6..0x40C151 (applied when the dead-ball
## timer 0x45F840 reaches 1.4 s, 0x40BF65): clamp to |x| <= rink_width/2 - 1.5 and
## |z| <= goal line, then push out to 5.5 m from either goal centre (0, +-16.5).
## After a goal / period start (match_phase 3) the restart is at centre instead.
## Centre faceoff: whistle once the dead-ball timer is >= 4 s and both selected players
## are within 1 m of the ball (0x40C1A3).
const CENTRE_FACEOFF_WAIT: float = 4.0
## After a goal: the goal timer 0x45FB10 runs 6 s (0x40BA0A), only then the score is counted
## (0x45F7D0[team]++, 0x40BAD3) and the centre faceoff set up with the dead-ball timer
## 0x45F840 starting at 0.55 (0x40BB10). The 20 s wait 0x45EE50 in between only runs when
## flag 0x44BED8 is set (otherwise it starts at 20 and passes at once).
const GOAL_CELEBRATION_T: float = 6.0
## Period end: timer 0x45F818 starts at 0.01 when the clock hits 0 and the next period (or
## the intermission screen) comes at > 7.8 s (0x40BB88).
const PERIOD_BREAK_T: float = 7.8
const POST_GOAL_DEAD_T0: float = 0.55
## Keeper z: (2*team - 1) * 16.1 at match start (0x40C81E, also 0x4175F7); the keeper's z
## never changes afterwards (0x410C00).
const KEEPER_Z: float = 16.1
## Match start line-up (0x40C829): field player i (1..5) at x = (i - 3) * 1.5,
## z = -2.5 / +2.5; player 5 is selected (0x40C42D) and walks in for the faceoff.
const LINEUP_X_STEP: float = 1.5
const LINEUP_Z: float = 2.5
const CENTRE_FACEOFF_REACH: float = 1.0
const FACEOFF_DELAY: float = 1.4
const FACEOFF_GOAL_CLEARANCE: float = 5.5


static func faceoff_spot(out_pos: Vector3) -> Vector3:
	var x: float = clampf(out_pos.x, -(RINK_HALF_X - 1.5), RINK_HALF_X - 1.5)
	var z: float = clampf(out_pos.z, -GOAL_LINE_Z, GOAL_LINE_Z)
	for gz in [GOAL_LINE_Z, -GOAL_LINE_Z]:
		var d := Vector2(x, z - gz)
		if d.length() < FACEOFF_GOAL_CLEARANCE:
			var a: float = atan2(d.y, d.x)
			x = cos(a) * FACEOFF_GOAL_CLEARANCE
			z = gz + sin(a) * FACEOFF_GOAL_CLEARANCE
			break
	return Vector3(x, 0.0, z)


## Centre faceoff duel (match_phase 3), 0x40C1A3 + 0x410397..0x410589: when both centres
## are within 1 m of the ball the referee whistles; the first team to press pass wins
## (a press in the same tick as the opponent does not count, and a used press locks the
## team out until 1 s has passed with the button released). The CPU presses after
## (1.3 - stat3) * (0.5 + 0.8U) seconds (0x40F4BF..0x40F689).
const CPU_FACEOFF_PRESS_HOLD: float = 0.2  # 0x40F665: target hold 0.2 s
static func cpu_faceoff_reaction(stats: Array) -> float:
	return (1.3 - float(stats[3])) * (0.5 + 0.8 * randf())


## Faceoff win: the ball goes back towards the winner's own goal, +-20 deg, at
## (0.40..0.55) * 19.6 m/s, from 1 m into the winner's half (0x4104B0..0x410559).
static func faceoff_win_speed() -> float:
	return (0.4 + 0.15 * randf()) * MAX_BALL_SPEED


static func faceoff_win_heading_offset() -> float:
	return deg_to_rad(randf_range(-20.0, 20.0))


## Ball hitting the boards while high goes out of play (faceoff at that spot).
## Sides 0x411E68/0x411EDE and +z end 0x411F9A: y > 0.6 and y - 0.5 > rand.
## The -z end (0x41203A) is "y > 0.7 always out" — an asymmetry in the original, kept.
static func ball_goes_over_boards(our_y: float, minus_z_end: bool) -> bool:
	var y: float = our_y + BALL_Y_OFFSET
	if minus_z_end:
		return y > 0.7
	return y > 0.6 and (y - 0.5) > randf()


## Acceleration, 0x410620..0x41070E: each axis of the actual velocity moves towards the
## wanted velocity by at most stat4 per tick, i.e. stat4 * 40 m/s^2.
static func acceleration(stats: Array) -> float:
	return float(stats[4]) / TICK


## Player bounds, 0x41073A / 0x410C0D: field players stay within rink/2 - 0.5 (velocity on
## that axis *= 0.001 at the bound). Keepers: |x| <= post - 0.1 and z never changes.
const PLAYER_BOUND_X: float = RINK_HALF_X - 0.5
const PLAYER_BOUND_Z: float = RINK_HALF_Z - 0.5
const KEEPER_BOUND_X: float = POST_X - 0.1


## Keeper speed factor m, 0x40F20A / 0x40F04C: 0.18 if |d| > 0.09, 2|d| if |d| > 0.05, else 0.
static func keeper_speed_m(d: float) -> float:
	var ad: float = absf(d)
	return 0.18 if ad > 0.09 else (2.0 * ad if ad > 0.05 else 0.0)


## Keeper lateral speed, 0x40F20A..0x40F262 + 0x40F553: wanted speed = stat5 * 10 * m along
## the wanted heading 0 or pi (dx = target - keeper x).
static func keeper_wanted_vx(stats: Array, dx: float) -> float:
	return signf(dx) * float(stats[5]) * 10.0 * keeper_speed_m(dx)


## Keeper reaction: the target comes from a snapshot buffer of 5 frames (0x44C680, stride
## 0x1008) taken when int(sim_time) % 4 == 0 (0x40B2B1), i.e. every 4 ticks = 0.1 s at the
## nominal 0.025 s tick. The shift loop at 0x40B2CF copies upwards in place, so frames 1..4
## all hold the previous snapshot. Frame index int(4.99 - 4.98*stat3) (0x40F002): 0 = the
## latest snapshot, anything else = the one before it.
const KEEPER_SNAPSHOT_PERIOD: float = 4.0 * TICK
static func keeper_uses_latest_snapshot(stats: Array) -> bool:
	return int(4.99 - 4.98 * float(stats[3])) == 0


## Keeper lateral target, 0x40F1D4: |goal post x| * cos(snapshot angle keeper -> ball).
static func keeper_target_from_angle(angle: float) -> float:
	return POST_X * cos(angle)


## Steering avoidance, 0x4107AE..0x410B32. For each obstacle, if the movement heading is
## within 95 deg of the direction to it, the heading turns to (direction +- 95 deg) and the
## position step is scaled by (1 + sin|diff|) / 2. Obstacles, in the original's order:
## - any other player within 0.8 m, the team's controlled player within 2.4 m
## - each goal (0, +-16.5) within 2.0 m — or any distance while the opponents own the
##   ball and the player is within 3.5 m of the goal his team attacks (as coded)
## - during a restart, the ball within 3.5 m for everyone but the taker (wanted speed
##   is then capped at 1.5 m/s)
const AVOID_HALF_ANGLE: float = 1.13339415e9 * TAU / 4294967296.0  # 95 deg
const AVOID_PLAYER_R: float = 0.8
const AVOID_CONTROLLED_R: float = 2.4
const AVOID_GOAL_R: float = 2.0
const AVOID_GOAL_DEFEND_R: float = 3.5
const RESTART_CLEAR_R: float = 3.5
const RESTART_CLEAR_SPEED: float = 1.5


## Applies the avoidance to a horizontal velocity; returns the position step scale.
static func apply_avoidance(pos: Vector3, vel: Vector3, obstacles: Array, out_vel: Array) -> float:
	var f: float = 1.0
	var v := Vector2(vel.x, vel.z)
	var spd: float = v.length()
	for o in obstacles:
		var to := Vector2(o.x - pos.x, o.z - pos.z)
		if spd < 0.0001 or to.length() < 0.0001:
			continue
		var a_to: float = atan2(to.x, to.y)
		var diff: float = wrapf(atan2(v.x, v.y) - a_to, -PI, PI)
		if absf(diff) >= AVOID_HALF_ANGLE:
			continue
		f = (sin(absf(diff)) + 1.0) * 0.5
		var na: float = a_to + (AVOID_HALF_ANGLE if diff > 0.0 else -AVOID_HALF_ANGLE)
		v = Vector2(sin(na), cos(na)) * spd
	out_vel.append(Vector3(v.x, 0.0, v.y))
	return f


## --- Lane threat table (0x45E070), built for the ball carrier at 0x4110D1..0x411244 ---
## 32 sectors around the carrier (angle measured like the original: 0 = +x, 90 deg = +z).
## Each opponent at distance d adds w = 1.5 / (d + 1) to its sector with the kernel
## [0.1, 0.2, 0.5, 1, 0.5, 0.2, 0.1]. High = blocked.
const SECTORS: int = 32
const THREAT_KERNEL: Array = [0.1, 0.2, 0.5, 1.0, 0.5, 0.2, 0.1]
## Direction preference for passes, 0x43D190 (index = sector relative to attack direction
## rotated so team 0's attack direction +z is sector 8).
const PASS_PREF: Array = [0.042, 0.052, 0.062, 0.072, 0.082, 0.092, 0.102, 0.112, 0.112,
	0.102, 0.092, 0.082, 0.072, 0.062, 0.052, 0.042, 0.032, 0.022, 0.012, 0.012, 0.012,
	0.012, 0.012, 0.012, 0.012, 0.012, 0.012, 0.012, 0.012, 0.012, 0.022, 0.032]
## Carrier dribble: first sector with threat below this, searching out from the goal
## direction (0x40F740).
const DRIBBLE_OPEN_THREAT: float = 0.14


## Sector of the direction from -> to (truncating like the original's sar/ftol).
static func sector_of(from_pos: Vector3, to_pos: Vector3) -> int:
	var a: float = atan2(to_pos.z - from_pos.z, to_pos.x - from_pos.x)
	return posmod(int(a / (TAU / SECTORS)), SECTORS)


static func sector_dir(sector: int) -> Vector3:
	var a: float = float(sector) * TAU / SECTORS
	return Vector3(cos(a), 0.0, sin(a))


static func build_threat_table(carrier_pos: Vector3, opponents: Array) -> Array:
	var t: Array = []
	t.resize(SECTORS)
	t.fill(0.0)
	for o in opponents:
		var p: Vector3 = o.position
		var w: float = 1.5 / (Vector2(p.x - carrier_pos.x, p.z - carrier_pos.z).length() + 1.0)
		var s: int = sector_of(carrier_pos, p)
		for k in range(7):
			var idx: int = posmod(s + k - 3, SECTORS)
			t[idx] = float(t[idx]) + w * float(THREAT_KERNEL[k])
	return t


## Pass lane open, 0x40F898: preference of the (team-relative) sector beats its threat.
## f = 1 in open play, 1.5 on a restart taker's decision ticks (0x40F7D2, 0x40F89F).
static func pass_lane_open(threat: Array, sector: int, team: int, f: float = 1.0) -> bool:
	return float(PASS_PREF[posmod(sector - team * 16, SECTORS)]) * f > float(threat[sector])


## Dribble direction, 0x40F6E6..0x40F7A0: search out from the goal sector (+8 sectors when
## within 6 m of the attacked goal *and* behind its line, 0x40F6C1) for threat < 0.14; the
## offset found is applied to the goal sector itself (as coded). With nothing open after
## 16 steps the result is goal sector + 16.
const DRIBBLE_BEHIND_GOAL_DIST: float = 6.0
static func dribble_sector(threat: Array, goal_sector: int, behind_goal_line: bool) -> int:
	var start: int = goal_sector + (8 if behind_goal_line else 0)
	var k: int = 0
	while k < 16:
		if float(threat[posmod(start + k, SECTORS)]) < DRIBBLE_OPEN_THREAT:
			break
		if float(threat[posmod(start - k, SECTORS)]) < DRIBBLE_OPEN_THREAT:
			k = -k
			break
		k += 1
	return posmod(goal_sector + k, SECTORS)


## CPU keeper with the ball, 0x40F03C..0x40F1B4 / 0x41125C: throws to the nearest teammate
## whose sector threat is below 0.06 (hold cpu_keeper_pass_hold), and is forced to pass
## (hold 0.5) after 5 s of possession. While holding the ball the wanted speed is
## stat5 * 8 * m(|x|) along the wanted heading (0x40F51C).
const KEEPER_HOLD_SPEED_FACTOR: float = 8.0
const KEEPER_OPEN_THREAT: float = 0.06
const KEEPER_MAX_HOLD_T: float = 5.0
const KEEPER_FORCED_PASS_HOLD: float = 0.5


## --- Shot (button 0), 0x40E1DE..0x40E4D7 ---

## speed = (0.28 + 0.25*stat0) * (hold + 1) * 19.6, capped at 19.6.
static func shot_speed(stats: Array, hold: float) -> float:
	return minf(MAX_BALL_SPEED, (0.28 + 0.25 * float(stats[0])) * (hold + 1.0) * 19.6)


## vy = speed * (0.22 + U*0.1), capped at 5. 0x40E33F.
static func shot_vy(speed: float) -> float:
	return minf(MAX_BALL_VY, speed * (0.22 + randf() * 0.1))


## Aim error in radians around the line to the goal centre. 0x40E2BA:
## (rand - 16384) * (1.2 - stat0) * 14563.6 angle units => up to +-0.349*(1.2-stat0) rad,
## minus a speed-dependent bias of speed * 1217394 units (~0.00178 rad per m/s).
static func shot_aim_offset(stats: Array, speed: float) -> float:
	var spread: float = (randf() * 2.0 - 1.0) * 0.349 * (1.2 - float(stats[0]))
	return spread - speed * 0.001781


## --- Pass (button 1), 0x40EAE4..0x40EF96 ---

## speed = ((0.2 + 0.15*stat1) * hold + 0.55 + 0.2*stat1) * 19.6, capped. 0x40EC49.
static func pass_speed(stats: Array, hold: float) -> float:
	var s1: float = float(stats[1])
	return minf(MAX_BALL_SPEED, ((0.2 + 0.15 * s1) * hold + 0.55 + 0.2 * s1) * 19.6)


## Field player: vy = (1 - stat1) * speed * 0.16 (0x40EE9C). Keeper: released at y = 0.5
## with vy = -0.1 * speed (0x40EE7E).
static func pass_vy(stats: Array, speed: float, is_keeper: bool) -> float:
	if is_keeper:
		return -0.1 * speed
	return minf(MAX_BALL_VY, (1.0 - float(stats[1])) * speed * 0.16)


## Button hold timers count up 0.025*arg per tick and stop at 1.0 s (0x40B511..0x40B593).
const MAX_HOLD: float = 1.0
## One-timer (human only): press shoot while holding pass (0x40E0F7) arms the team; the next
## pass starts a timer (0x40ECA5) that runs out after 1 s (0x40B5FE); a teammate receiving
## while it runs shoots at once with hold 0.7 (0x411B5D..0x411BAF).
const ONE_TIMER_WINDOW: float = 1.0
const ONE_TIMER_HOLD: float = 0.7

## Hold time above which the pass leads the receiver (0x40ECD1).
const PASS_LEAD_HOLD: float = 0.15


## --- Tackle (button 2), 0x40E4E6..0x40EAD4 ---

## The selected player's distance to the *ball* (0x451838, set at 0x410EA6) must be < 1.5.
const TACKLE_REACH: float = 1.5           # 0x40E5B0

## Whether the tackle "connects" at all: rand * stat2 * hold > T.
## T = 0.2, times 0.25 for a human team (0x44BECC[team] == 0, 0x40E546..0x40E561), and 0
## while the carrier's team is holding its pass or shoot button (0x40E4FF..0x40E522).
## actor_is_cpu means the actor's *team* is CPU-controlled.
static func tackle_connects(stats: Array, hold: float, actor_is_cpu: bool, carrier_holding: bool = false) -> bool:
	var t: float = 0.0 if carrier_holding else (0.2 if actor_is_cpu else 0.05)
	return randf() * float(stats[2]) * hold > t


## Whether a connecting tackle wins the ball (team types from 0x44BECC):
## human vs human carrier: rand*1.5 < stat2 (0x40E625); vs a CPU carrier: rand < stat2
## (0x40E66F); a CPU team tackling a human carrier never wins it outright - it always pokes
## (0x40E651 -> 0x40E72F).
static func tackle_steals(stats: Array, actor_is_cpu: bool, victim_is_cpu: bool) -> bool:
	if not actor_is_cpu and not victim_is_cpu:
		return randf() * 1.5 < float(stats[2])
	if not victim_is_cpu:
		return false
	return randf() < float(stats[2])


## Failed steal: ball poked loose. speed = 4.9 + 3.92*hold (capped), heading = player
## heading +- up to 120 deg, vy = 0.7 * speed. 0x40E72F..0x40E81D.
static func poke_speed(hold: float) -> float:
	return minf(MAX_BALL_SPEED, 4.9 + 3.92 * hold)


static func poke_heading_offset() -> float:
	return (randf() * 2.0 - 1.0) * 2.094  # (rand-16384)*87381 units = +-2.094 rad


## Foul on a poke: rand * hold > 0.4 -> whistle, match_phase = 2 (free hit). 0x40E8A2.
static func poke_is_foul(hold: float) -> bool:
	return randf() * hold > 0.4


## --- Ball reception / keeper save (0x411420..0x411B0B) ---

## Reception gate, 0x411433..0x411478: while 0 < t < 0.4 after a release, the player who
## released it cannot take it, and after a poke/deflection only keepers can.
static func reception_blocked(flight_t: float, last_action: int, is_last_toucher: bool, is_keeper: bool) -> bool:
	if flight_t <= 0.0 or flight_t >= 0.4:
		return false
	if is_last_toucher:
		return true
	return last_action == ACTION_POKE and not is_keeper


## Reach to the ball: 1.3 - 0.7*y (0x4114A1). Dead ball (free hit/faceoff): 0.4 (0x411491).
static func reception_reach(our_ball_y: float, dead_ball: bool) -> float:
	if dead_ball:
		return 0.4
	return 1.3 - 0.7 * (our_ball_y + BALL_Y_OFFSET)


## Facing window: |angle(player facing, ball)| must be below this. Keeper 0x55555555
## (120 deg), field player 0x471C71C7 (100 deg). 0x4114AF..0x411511.
static func reception_half_angle(is_keeper: bool) -> float:
	return deg_to_rad(120.0) if is_keeper else deg_to_rad(100.0)


## Keeper save roll, 0x41154C..0x4116E9. Returns true if the keeper stops the ball.
## X = 0.8 * (0.2 + 0.8U) * (1 - 0.3*stat3) * (1 + y/3) * (1 + speed/39.2)
## divided by min(0.5 + 1.2*t, 1) while the ball is in flight (t = time since release).
## Save if X < 1.
static func keeper_saves(keeper_stats: Array, our_ball_y: float, ball_speed: float, flight_t: float) -> bool:
	var y: float = our_ball_y + BALL_Y_OFFSET
	var x: float = 0.8 * (0.2 + 0.8 * randf()) * (1.0 - 0.3 * float(keeper_stats[3])) \
		* (1.0 + y / 3.0) * (1.0 + ball_speed / 39.2)
	if flight_t > 0.0:
		x /= minf(0.5 + 1.2 * flight_t, 1.0)
	return x < 1.0


## Field player reception roll, 0x411606..0x4116E9.
## K = 1.5 own-team pass, 4 opponent pass (0x411606..0x411655: 4 when the last team is
## 1 - receiver's team), 4 after a shot, 3 after a poke.
## X = K * (0.3 + U) * (0.1 + 1.6*(y - 0.05)); in flight and not own team / poke,
## divided by min(0.3 + 2t, 1). Receive if X < 1.
static func field_player_receives(our_ball_y: float, last_action: int, same_team_as_toucher: bool, flight_t: float) -> bool:
	var k: float
	if last_action == ACTION_PASS:
		k = 1.5 if same_team_as_toucher else 4.0
	elif last_action == ACTION_SHOT:
		k = 4.0
	else:
		k = 3.0
	var x: float = k * (0.3 + randf()) * (0.1 + 1.6 * our_ball_y)
	if flight_t > 0.0 and not same_team_as_toucher and last_action != ACTION_POKE:
		x /= minf(0.3 + 2.0 * flight_t, 1.0)
	return x < 1.0


## After a successful reception roll the ball may deflect instead: U * t < 0.05
## (0x4118CA), unless it was a pass to the receiver's own team. Deflection: speed * 0.45,
## heading reversed +- 40 deg, vy = 0.7 * speed (0x411909..0x4119BF).
## 0x4116FA: even after a successful roll, nobody (keeper included) takes his own team's
## shot within 0.25 s of the release.
static func own_shot_too_fresh(flight_t: float, last_action: int, same_team_as_toucher: bool) -> bool:
	return flight_t < 0.25 and last_action == ACTION_SHOT and same_team_as_toucher


static func reception_deflects(flight_t: float, own_team_pass: bool) -> bool:
	if flight_t <= 0.0 or own_team_pass:
		return false
	return randf() * flight_t < 0.05


static func deflect_heading_offset() -> float:
	return PI + (randf() * 2.0 - 1.0) * 0.698


const ACTION_SHOT: int = 0   # 0x45E2B4 = 0 after a shot (0x40E223)
const ACTION_PASS: int = 1   # = 1 after a pass (0x40EC10)
const ACTION_POKE: int = 2   # = 2 after a poke/deflection (0x40E775, 0x411941)


## --- Goalkeeper positioning ---

## Lateral target: see keeper_target_from_angle (0x40F1D4); the keeper's position is
## clamped to |x| <= |post_x| - 0.1 = KEEPER_BOUND_X (0x410729), the target is not.


## --- CPU decision hold times (0x40F50C..0x40FC22) ---
## The CPU "holds" a virtual button for this many seconds before the action fires.

## 0x40F9D6: shoot when closer than rink_length * 0.36 while the per-player flag 0x4518F0
## is 0 — it is never set, so this is the normal case. (The 10.4 m branch at 0x40FA02 only
## matters when the flag is set.) With less than 3.5 s left of the period (0x44C0E8 is the
## remaining period time) the CPU shoots from anywhere, except in sudden death (0x40FA17).
const CPU_SHOOT_DIST: float = 14.4
const CPU_SHOOT_DIST_FLAG: float = 10.4   # rink_length * 0.26, unused (flag never set)
const CPU_DESPERATION_TIME: float = 3.5
const CPU_PASS_MAX_DIST: float = 14.0     # rink_width * 0.7 (0x40F8E1)
## 0x40F8C4: 1.19304647e9 units = 100 deg, measured from the angle to the attacked goal
## (0x451834 - 4*team), not from the facing.
const CPU_PASS_MAX_ANGLE: float = 1.19304647e9 * TAU / 4294967296.0
## 0x40F7F1: in open play, a carrier with an open dribble lane (|k| <= 3) in front of the
## goal line who has held the ball <= 4 s (0x451850, possession time) skips the pass loop.
const CPU_NO_PASS_MAX_K: int = 3
const CPU_NO_PASS_POSSESSION_T: float = 4.0
## 0x40F7B5: a restart taker decides only while int(10 t) % 20 == 0 (t = restart timer
## 0x45F840), i.e. the first 0.1 s of every 2 s, and then with f = 1.5.
const CPU_RESTART_DECIDE_PERIOD: float = 2.0
const CPU_RESTART_DECIDE_WINDOW: float = 0.1
const CPU_RESTART_F: float = 1.5
# Free-hit taker only (ready flag + dead-ball timer 0x45F840): forced pass / shot / either.
const CPU_FORCE_PASS_HOLD_T: float = 6.5  # 0x40F91E
const CPU_FORCE_SHOT_HOLD_T: float = 7.5  # 0x40FA40
const CPU_FORCE_ANY_HOLD_T: float = 10.0  # 0x40FAB6


## Shot hold = 0.3 + 0.0583*dist_to_goal, max 0.99 (0x40FACD).
static func cpu_shot_hold(dist_to_goal: float) -> float:
	return minf(0.99, 0.3 + dist_to_goal / 17.142857)


## Pass hold = 0.25 + 0.0441*dist_to_mate, max 0.99 (0x40F98C).
static func cpu_pass_hold(dist_to_mate: float) -> float:
	return minf(0.99, 0.25 + dist_to_mate / 22.666667)


## Keeper outlet hold = 0.3 + 0.7*dist/rink_width, max 0.99 (0x40F16D).
static func cpu_keeper_pass_hold(dist_to_mate: float) -> float:
	return minf(0.99, 0.3 + 0.7 * dist_to_mate / 20.0)


## Tackle hold = 0.25 + U*1.3*(1 - d/40), max 0.99 (0x40FBA5); d is the carrier's distance
## to the goal at z = +16.5 for both teams (field 0x451828).
static func cpu_tackle_hold(carrier_dist_to_goal: float) -> float:
	return minf(0.99, 0.25 + randf() * 1.3 * (1.0 - carrier_dist_to_goal / 40.0))


# --- Off-ball positioning (0x40FCE8..0x41005D) ---------------------------------------
## Formation table copied from .data 0x43D2D0 at match start (0x40C66A). Four formations,
## five field slots (player index 1..5), each [x_back, z_back, x_fwd, z_fwd] in half-rink
## units. CPU teams always use formation 0; a human picks one in the menu (0x409270).
const FORMATIONS: Array = [
	[[-0.45, -0.8, -0.65, 0.2], [0.45, -0.8, 0.65, 0.2], [0.0, -0.7, 0.0, 0.4],
	 [-0.35, -0.55, -0.7, 0.6], [0.35, -0.55, 0.7, 0.6]],
	[[0.0, -0.7, 0.0, 0.2], [-0.5, -0.65, -0.85, 0.4], [0.0, -0.65, 0.0, 0.4],
	 [0.5, -0.65, 0.85, 0.4], [0.0, -0.55, 0.0, 0.6]],
	[[-0.35, -0.8, -0.55, 0.2], [0.35, -0.8, 0.55, 0.2], [-0.4, -0.7, -0.8, 0.4],
	 [0.4, -0.7, 0.8, 0.4], [0.0, -0.55, 0.0, 0.6]],
	[[0.0, -0.7, 0.0, 0.2], [-0.5, -0.65, -0.65, 0.4], [0.5, -0.65, 0.65, 0.4],
	 [-0.35, -0.55, -0.75, 0.6], [0.35, -0.55, 0.75, 0.6]],
]
## Get-open: when the own team has the ball, during the first 60 of every 160 ticks
## (1.5 s of every 4 s) a mate whose lane from the carrier is blocked (threat > 0.1) runs
## 90 deg off that lane, turning back from |x| > 0.4 * rink_width (0x40FEDD..0x40FFD2).
## The teammate nearest the selected player (keeper included in the search) takes the
## selected player's formation slot when within rink_length * 0.14 (0x40FDA5, nearest
## table 0x4518E8 built at 0x410F90).
const COVER_SLOT_DIST: float = 5.6
const GET_OPEN_PERIOD_TICKS: int = 160
const GET_OPEN_ACTIVE_TICKS: int = 60
const GET_OPEN_THREAT: float = 0.1
const GET_OPEN_EDGE_X: float = 8.0


## Interpolation factor between the back and forward spot, from the team's point of view
## (0 = back, 1 = forward). owner_team: team owning the ball, or the last owner when loose,
## -1 for neither. centre_faceoff pulls both teams back 0.15 (0x40FD3E).
static func formation_t(ball_z: float, team: int, owner_team: int, centre_faceoff: bool) -> float:
	var t: float = 0.5 + 1.2 * ball_z / (2.0 * RINK_HALF_Z)
	if owner_team == 0:
		t += 0.25
	elif owner_team == 1:
		t -= 0.25
	if centre_faceoff:
		t += 0.3 * (float(team) - 0.5)
	t = clampf(t, 0.0, 1.0)
	return 1.0 - t if team == 1 else t


## World target for field slot 1..5. Team 1 is mirrored through the centre; both teams
## then shift 0.14 * ball_x toward the ball side (0x40FE5F).
static func formation_target(formation: int, slot: int, team: int, t: float, ball_x: float) -> Vector3:
	var row: Array = FORMATIONS[formation][clampi(slot - 1, 0, 4)]
	var x: float = lerpf(row[0], row[2], t) * RINK_HALF_X
	var z: float = lerpf(row[1], row[3], t) * RINK_HALF_Z
	if team == 1:
		x = -x
		z = -z
	return Vector3(x + 0.14 * ball_x, 0.0, z)


## Wanted-speed fraction toward the formation target (0x40FFF4): full beyond 1.5 m,
## 2/3 * r beyond 0.3 m, else stand still.
static func offball_speed_factor(r: float) -> float:
	if r > 1.5:
		return 1.0
	if r > 0.3:
		return r * (2.0 / 3.0)
	return 0.0


# --- Pass direction (0x40EB15..0x40EE65) ----------------------------------------------
## Receiver: the field mate (index 1..5) whose lane deviates least from the passer's
## heading, among those with dist * threat[lane] / 40 < 0.025 (0x40EB15..0x40EBDD).
## Returns null when none qualifies; the original then aims at the own keeper.
const PASS_RECEIVER_RISK: float = 0.025

static func pass_receiver(carrier_pos: Vector3, heading: float, mates: Array, threat: Array, exclude: Node) -> Node3D:
	var best: Node3D = null
	var best_diff: float = INF
	for m in mates:
		if m == exclude:
			continue
		var lane: float = atan2(m.position.z - carrier_pos.z, m.position.x - carrier_pos.x)
		var diff: float = absf(wrapf(lane - heading, -PI, PI))
		if diff >= best_diff:
			continue
		var dist: float = Vector2(m.position.x - carrier_pos.x, m.position.z - carrier_pos.z).length()
		if dist * float(threat[sector_of(carrier_pos, m.position)]) / (2.0 * RINK_HALF_Z) < PASS_RECEIVER_RISK:
			best = m
			best_diff = diff
	return best


## Held pass (hold > 0.15 s) aims down the lane to the receiver and leads him (0x40ED1E):
## heading = lane + wrap(recv_heading - lane) * 0.04 * recv_speed * min(0.1 d, 1.7)
## / (1 + ball_speed / 19.6).
static func pass_lead_heading(lane: float, recv_vel: Vector3, dist: float, ball_speed: float) -> float:
	var v: float = minf(Vector2(recv_vel.x, recv_vel.z).length(), 10.0)
	if v < 0.001:
		return lane
	var delta: float = wrapf(atan2(recv_vel.z, recv_vel.x) - lane, -PI, PI)
	return lane + delta * 0.04 * v * minf(0.1 * dist, 1.7) / (1.0 + ball_speed / MAX_BALL_SPEED)


## Keeper tap throw (hold <= 0.15): random +-20 deg around straight up the rink (0x40ED9F);
## a keeper never throws backwards (0x40EE08..0x40EE65: re-rolled within 0..80 deg forward).
static func keeper_tap_heading(team: int) -> float:
	var fwd: float = PI * 0.5 if team == 0 else -PI * 0.5
	return fwd + deg_to_rad(randf_range(-20.0, 20.0))
