class_name EnemyShip
extends Combatant
## AI fighter/bomber/drone: state machine with predicted aim, evasion, countermeasures.

enum S { PATROL, PURSUE, ATTACK, BREAK, EVADE, RETREAT, ESCORT, FLANK }

## Hull shading options for an AI ship. Static and shared so `Battle._prewarm()`
## can cache exactly the material signatures a real spawn will ask for — if the
## two drifted apart the prewarm would populate the cache with keys nobody uses
## and the spawn spike would come straight back.
static func hull_opts(hostile: bool) -> Dictionary:
	return {
		"glow": Color(1.0, 0.30, 0.14) if hostile else Color(0.35, 0.72, 1.0),
		"plate_scale": 0.85,
		"wear": 0.55,          # raider fleet: scruffier than the player's ship
		"grime": 0.55,
		"bolts": 0.55,
		"stripe": Color(0.85, 0.10, 0.06) if hostile else Color(0.25, 0.6, 1.0),
		"stripe_amount": 0.45,
		"rim": Color(0.55, 0.25, 0.28) if hostile else Color(0.28, 0.45, 0.85),
		"rim_strength": 0.9,
		"glass_tint": Color(0.14, 0.05, 0.05) if hostile else Color(0.08, 0.14, 0.20),
	}

var eid := "jackal"
var edef: Dictionary
var battle: Node
var weapons: WeaponSystem
var state: int = S.PATROL
var target: Node3D = null
var escort: Node3D = null           # ship to protect (bomber escort duty)
var patrol_center := Vector3.ZERO
var accel_estimate := Vector3.ZERO
var _vel_prev := Vector3.ZERO

var _think := 0.0
var _state_t := 0.0
var _break_dir := Vector3.ZERO
var _jink := Vector3.ZERO
var _jink_t := 0.0
var _aim_point := Vector3.ZERO
var _aim_refresh := 0.0
var _msl_cd := 8.0
var cm_left := 6
var _cm_cd := 0.0
var _has_token := false
var formation_index := 0
var civilian := false
var _sight_refresh := 0.0
var _clear_shot := false
var _blocked_time := 0.
var _cover_distance := 0.
var _flank_point := Vector3.ZERO
var _flank_commit := 0.
var _flank_cooldown := 0.
var _pass_time := 0.0
var _reserve_side := 1.0
var _acc := 0.65
var _reaction := 0.5
var _aggression := 1.0
var _model_root: Node3D
var _avoid_timer := 0.0
var _avoid_push := Vector3.ZERO
var _emp_t := 0.0                   # seconds of EMP soft-kill remaining
## Retreat is bounded — see `_decide()`. `_retreat_t` runs while disengaging,
## `_retreat_cool` blocks another retreat for a while afterwards.
const RETREAT_TIME := 7.0
const RETREAT_COOLDOWN := 14.0
var _retreat_t := 0.0
var _retreat_cool := 0.0

func _init() -> void:
	team = TEAM_HOSTILE

func setup(id: String, batl: Node, spawn_team := TEAM_HOSTILE) -> void:
	eid = id
	battle = batl
	team = spawn_team
	edef = ShipDB.ENEMIES[id]
	var diff: Dictionary = Game.difficulty_scale()
	combat_setup(edef.hull, edef.shield, edef.shield_regen, 0.2)
	cm_left = edef.cm_count
	score_value = edef.score
	display_name = edef.label
	_acc = edef.acc * diff.accuracy
	_reaction = clampf(0.35 * diff.reaction / maxf(edef.acc, 0.2), 0.12, 1.4)
	_aggression = diff.aggression
	mass = 10.0 * edef.scale
	gravity_scale = 0.0
	can_sleep = false
	linear_damp = 0.0
	angular_damp = 2.0
	collision_layer = 1
	collision_mask = 1 | 2 | 4 | 8
	add_to_group("hostiles" if team == TEAM_HOSTILE else "friendlies")
	_load_model()
	weapons = WeaponSystem.new()
	add_child(weapons)
	var ma: Array[Vector3] = []
	for v in edef.get("muzzles", [Vector3(0.7, 0, -6.0), Vector3(-0.7, 0, -6.0)]):
		ma.append(v)
	weapons.setup(self, battle.projectiles, edef.weapon, edef.weapon, ma, ma)
	weapons.group = 0
	_msl_cd = randf_range(6.0, 14.0)
	patrol_center = global_position
	_reserve_side = -1. if formation_index % 2 == 0 else 1.
	# Stagger decision and obstruction queries across frames even on a wave spawn.
	_think = fmod(formation_index * 0.077, 0.18)
	_avoid_timer = fmod(formation_index * 0.031, 0.075)

func _load_model() -> void:
	_model_root = Node3D.new()
	add_child(_model_root)
	var aabb := AABB(Vector3(-3, -1, -6), Vector3(6, 2, 12))
	if ResourceLoader.exists(edef.model):
		var inst: Node3D = (load(edef.model) as PackedScene).instantiate()
		_model_root.add_child(inst)
		inst.scale = Vector3.ONE * edef.scale
		aabb = HullMaterial.apply(inst, hull_opts(team == TEAM_HOSTILE))
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = aabb.size * edef.scale * 0.6
	cs.shape = box
	add_child(cs)
	# engine stripe (hostile red / friendly blue)
	var sock := Node3D.new()
	add_child(sock)
	sock.position = Vector3(0, 0, (aabb.position.z + aabb.size.z) * edef.scale * 0.9)
	var tcol := Color(1.0, 0.25, 0.12) if team == TEAM_HOSTILE else Color(0.35, 0.7, 1.0)
	EngineTrail.attach(battle, sock, tcol, 0.45 * edef.scale, self)
	# hostile shields are hot orange, friendly ones the fleet blue
	setup_shield_visual(AABB(aabb.position * edef.scale, aabb.size * edef.scale),
		Color(1.0, 0.42, 0.20) if team == TEAM_HOSTILE else Color(0.35, 0.68, 1.0))

func consume_fire_cost(_e: float, _h: float) -> bool:
	return true

# ================================================================ THINK
func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not alive:
		return
	_think -= delta
	_state_t -= delta
	_msl_cd -= delta
	_cm_cd -= delta
	_jink_t -= delta
	_aim_refresh -= delta
	_sight_refresh -= delta
	_flank_commit -= delta
	_flank_cooldown -= delta
	_pass_time -= delta
	_emp_t = maxf(0.0, _emp_t - delta)
	_retreat_t = maxf(0.0, _retreat_t - delta)
	_retreat_cool = maxf(0.0, _retreat_cool - delta)
	if _spiraling:
		# out of control: thrust + tumble, then blow
		_spiral_t -= delta
		linear_velocity += (-global_transform.basis.z) * edef.accel * 0.7 * delta
		if _spiral_t <= 0.0:
			_spiraling = false
			_finish_death(_killer)
		return
	if _think <= 0.0:
		_think = 0.2
		_decide()
	_steer_and_fire(delta)
	accel_estimate = (linear_velocity - _vel_prev) / maxf(delta, 0.001)
	_vel_prev = linear_velocity

func _trackable(ship: Node3D) -> bool:
	return is_instance_valid(ship) and (not "alive" in ship or ship.alive) \
		and (not "targetable" in ship or ship.targetable)

func _assign(ship: Node3D) -> void:
	if is_instance_valid(target) and ship == target: return
	_release_token()
	target = ship
	_aim_refresh = 0.
	_sight_refresh = 0.
	_blocked_time = 0.
	if state in [S.ATTACK,S.FLANK]: state = S.PURSUE

func _decide() -> void:
	if civilian:
		# The ore convoy is an escort objective. Its haulers stay on their route.
		state = S.PATROL
		return
	var guarding := is_instance_valid(escort) and _trackable(escort)
	if not guarding:
		escort = null
		if not is_instance_valid(target) or not _trackable(target):
			_assign(_pick_target())
		# A wingman whose leader has gone down must not keep chasing an
		# empty formation slot, even outside the normal patrol radius.
		if state==S.ESCORT: state = S.PURSUE if target else S.PATROL
	elif not is_instance_valid(target) or not _trackable(target):
		_assign(null)
	if state == S.EVADE or state == S.BREAK:
		if _state_t > 0.0 or _emp_t > 0.0: return
		state = S.PURSUE if target else S.PATROL
	if state == S.RETREAT:
		# Only the separation/time limit in steering ends an active retreat.
		return
	if target and hull_frac() < (1.0 - edef.brave) * 0.6 and _retreat_cool <= 0.0:
		state = S.RETREAT
		_retreat_t = RETREAT_TIME
		_release_token()
		return
	if guarding:
		var threat := _screen_threat()
		if not threat:
			if is_instance_valid(target): _assign(null)
			_release_token()
			state = S.ESCORT
			return
		_assign(threat)
		if state not in [S.ATTACK,S.FLANK]: state = S.PURSUE
	if state==S.FLANK:
		# A hypothetical clear lane is never permission to fire. Test
		# again from the flying ship, then request a fresh attack token.
		if _flank_commit>0.: return
		if not _has_clear_shot():
			if _state_t<=0. or global_position.distance_to(_flank_point)<27.:
				_start_break()
			return
		state = S.PURSUE
	if not target:
		_release_token()
		state = S.PATROL
		return
	var d := global_position.distance_to(target.global_position)
	var reach := 1420. if eid == "stinger" or eid == "mauler" else 880.
	if state == S.PATROL or state == S.ESCORT:
		if d < 2600.0 * _aggression: state = S.PURSUE
	if state == S.ATTACK:
		if d > reach + 310.:
			_release_token()
			state = S.PURSUE
		elif _pass_time <= 0. or d < 150. + 55. * edef.scale:
			_start_break()
	elif state == S.PURSUE and d < reach and _has_attack_permission():
		state = S.ATTACK
		_pass_time = 5.2 + 1.7 * edef.scale
		_blocked_time = 0.
		_aim_refresh = 0.
		_sight_refresh = 0.

func _stealth(contact: Node3D) -> float:
	if not contact.is_in_group("player") or not "sdef" in contact: return 0.
	return float(contact.sdef.get("stealth",0.))

func _detected(distance_sq: float, stealth: float) -> bool:
	var reach := 2600.*(1.-stealth*.62)
	return stealth<=0. or distance_sq<=reach*reach

func _screen_threat() -> Node3D:
	# Measure the incoming pass against the protected bomber, not against
	# the guard. A distant closing fighter can beat a nearby crossing ship
	# to the bomber. A receding fighter shouldn't drag both escorts away.
	var contacts: Array = battle.friendly_targets() if team==TEAM_HOSTILE else battle.hostile_targets()
	var leader_speed: Vector3 = escort.get_velocity() if escort.has_method("get_velocity") else Vector3.ZERO
	var best: Node3D
	var cheapest := INF
	for contact in contacts:
		if not is_instance_valid(contact) or not _trackable(contact): continue
		var separation: Vector3 = contact.global_position-escort.global_position
		var distance := separation.length()
		if distance>1750.: continue
		var stealth := _stealth(contact)
		if not _detected(global_position.distance_squared_to(contact.global_position),stealth): continue
		var speed: Vector3 = contact.get_velocity() if contact.has_method("get_velocity") else Vector3.ZERO
		var motion := speed-leader_speed
		var eta := clampf(-separation.dot(motion)/maxf(1.,motion.length_squared()),0.,3.8)
		var miss := (separation+motion*eta).length()
		var holding: bool = contact==target
		if distance>(1180. if holding else 1030.) and miss>(920. if holding else 790.): continue
		var cost := (miss+distance*.21+eta*41.)*(1.+stealth*.69)
		if contact is Combatant and contact.is_capital: cost += 620.
		if "target" in contact and contact.target==escort: cost -= 185.
		if holding: cost -= 105.
		if cost<cheapest:
			cheapest = cost
			best = contact
	return best

func _pick_target() -> Node3D:
	var candidates: Array = battle.friendly_targets() if team == TEAM_HOSTILE else battle.hostile_targets()
	var best: Node3D = null
	var best_d := INF
	for c in candidates:
		if not is_instance_valid(c) or not _trackable(c):
			continue
		var d: float = global_position.distance_squared_to(c.global_position)
		# prefer the player slightly
		if c.is_in_group("player"):
			d *= 0.55
			# A stealth hull is acquired later and, once there is anything else on
			# the scope, shot at less. This is the Specter's whole reason to
			# exist: it changes how the engagement STARTS rather than how it is
			# won, which no other stat in the roster does.
			var st := _stealth(c)
			if not _detected(global_position.distance_squared_to(c.global_position),st): continue
			d *= 1.0 + st * 1.7
		if d < best_d:
			best_d = d
			best = c
	return best

func _has_attack_permission() -> bool:
	if team != TEAM_HOSTILE or _has_token:
		return true
	_has_token = battle.request_attack_token(self)
	return _has_token

func _release_token() -> void:
	if _has_token:
		battle.release_attack_token(self)
		_has_token = false

func _start_break() -> void:
	state = S.BREAK
	_state_t = randf_range(1.8, 3.0)
	var side := global_transform.basis.x * (1.0 if randf() < 0.5 else -1.0)
	var vert := global_transform.basis.y * randf_range(-0.6, 1.0)
	_break_dir = (side + vert).normalized()
	_release_token()

## EMP soft-kill: guns and seekers go down for a few seconds and the ship runs.
## Reversible on purpose — a permanent disable would just be a slow kill.
func apply_emp(seconds: float) -> void:
	if not alive or seconds <= 0.0:
		return
	_emp_t = maxf(_emp_t, seconds)
	_evade(seconds)
	_msl_cd = maxf(_msl_cd, seconds + 2.0)
	FX.arc_bolt(battle, global_position,
		global_position + Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6)),
		Color(0.6, 0.85, 1.0))

func _evade(duration: float) -> void:
	_release_token()
	if civilian: return
	if state == S.RETREAT: _retreat_cool = RETREAT_COOLDOWN
	state = S.EVADE
	_state_t = maxf(_state_t, duration)

func ai_missile_warning(_m: Node) -> void:
	if not alive:
		return
	_evade(randf_range(1.6, 2.6))
	var diff: Dictionary = Game.difficulty_scale()
	if cm_left > 0 and _cm_cd <= 0.0 and randf() < diff.cm:
		cm_left -= 1
		_cm_cd = 2.0
		for i in 2:
			Flare.deploy(battle, global_position, linear_velocity, team)

func take_hit(dmg: float, pos: Vector3, dir: Vector3, pen := 0.2,
		sh_mult := 1.0, hu_mult := 1.0, attacker: Node = null,
		surface_normal := Vector3.ZERO) -> void:
	super.take_hit(dmg, pos, dir, pen, sh_mult, hu_mult, attacker, surface_normal)
	if alive and randf() < 0.35 and state != S.EVADE and state != S.RETREAT:
		_evade(randf_range(0.8, 1.6))
	if alive and attacker and attacker is Node3D and target == null:
		target = attacker
	# scorch the hull and open glowing heat cracks as integrity falls
	var dmg_f := clampf(1.0 - hull_frac(), 0.0, 1.0)
	if dmg_f > 0.25 and _model_root:
		HullMaterial.set_damage(_model_root, (dmg_f - 0.25) / 0.75)

# ================================================================ STEER + FIRE
func _steer_and_fire(delta: float) -> void:
	var desired := -global_transform.basis.z
	var throttle := 0.75
	var want_fire := false
	match state:
		S.PATROL:
			var to_c := patrol_center - global_position
			if civilian and to_c.length() < 140.:
				throttle = 0.
				linear_velocity *= exp(-delta * 1.3)
			elif civilian or to_c.length() > 900.0:
				desired = to_c.normalized()
			else:
				desired = (-global_transform.basis.z).rotated(Vector3.UP, delta * 0.15)
			if not civilian: throttle = 0.45
		S.ESCORT:
			if is_instance_valid(escort):
				# Stagger the pair ahead of the lead's nose. Match its speed
				# on station instead of repeatedly overshooting the slot.
				var row := float(1 + floori(formation_index / 2.) % 3)
				var slot := escort.to_global(Vector3(_reserve_side*(73.+26.*row),24.*row,-80.-21.*row))
				var pace: Vector3 = escort.get_velocity() if escort.has_method("get_velocity") else Vector3.ZERO
				var order := (pace+(slot-global_position)*.65).limit_length(edef.speed)
				desired = order.normalized() if order.length_squared()>4. else -escort.global_basis.z
				var error := order.length()-linear_velocity.length()
				throttle = clampf(error/maxf(1.,edef.accel*.64),0.,1.)
				if error<0.:
					linear_velocity = linear_velocity.move_toward(linear_velocity.limit_length(order.length()),
							float(edef.accel)*delta)
		S.FLANK:
			desired = global_position.direction_to(_flank_point)
			throttle = 1.
		S.PURSUE:
			if is_instance_valid(target):
				var to_target := target.global_position - global_position
				var side := to_target.normalized().cross(Vector3.UP)
				if side.length_squared() < .001: side = global_basis.x
				# Reserve fighters orbit on separate inclined tracks. The track
				# shrinks at range so a full wave can approach a moving target.
				var lateral := side.normalized() * _reserve_side
				var h := float(formation_index % 5 - 2) * 72.
				var spacing := lerpf(590., 125., smoothstep(555., 1260., to_target.length()))
				if is_instance_valid(escort) and target.has_method("get_velocity"):
					# Cut across the predicted approach on opposite sides.
					var time_ahead := clampf(to_target.length()/440.,.25,2.4)
					to_target += target.get_velocity()*time_ahead
					spacing = minf(spacing,123.)
				desired = (to_target + lateral * spacing + Vector3.UP * h).normalized()
				throttle = 1.0
		S.ATTACK:
			if is_instance_valid(target) and _trackable(target):
				_refresh_aim()
				desired = (_aim_point - global_position).normalized()
				throttle = clampf(global_position.distance_to(target.global_position) / 500.0, 0.35, 0.95)
				var ang := (-global_transform.basis.z).angle_to(desired)
				var d := global_position.distance_to(target.global_position)
				# A fast interceptor already banking away from a rock still
				# owes its wingmen the obstructed firing slot.
				var aligned := ang < deg_to_rad(12.)
				if _emp_t <= 0. and (aligned or (_blocked_time>0. and ang<PI*.33)):
					if _has_clear_shot():
						_blocked_time = 0.
						if aligned:
							want_fire = ang < deg_to_rad(4.0 + 8.0 * _acc) and d < ShipDB.weapon(edef.weapon).range
							_try_missile(d, ang)
					elif _flank_cooldown<=0. and d>235. and float(edef.speed)>1.:
						_blocked_time += delta
						if _blocked_time>.34: _flank()
				else:
					_blocked_time = 0.
		S.BREAK:
			desired = _break_dir
			throttle = 1.0
		S.EVADE:
			if _jink_t <= 0.0:
				_jink_t = randf_range(0.35, 0.7)
				_jink = (global_transform.basis.x * randf_range(-1, 1)
					+ global_transform.basis.y * randf_range(-1, 1)).normalized()
			desired = (_jink + -global_transform.basis.z * 0.6).normalized()
			throttle = 1.0
		S.RETREAT:
			if target and is_instance_valid(target):
				desired = (global_position - target.global_position).normalized()
			throttle = 1.0
			# out of the fight long enough, or far enough away to have broken
			# contact — either way, come back around and finish it
			if _retreat_t <= 0.0 or (target and is_instance_valid(target)
					and global_position.distance_to(target.global_position) > 3200.0):
				_retreat_t = 0.0
				_retreat_cool = RETREAT_COOLDOWN
				state = S.PURSUE
	# asteroid avoidance
	desired = _avoid(desired, delta)
	# rotate toward desired
	var fwd := -global_transform.basis.z
	var ang_to := fwd.angle_to(desired)
	var turn_speed: float = 1.6 * edef.turn
	var axis := fwd.cross(desired)
	# Straight astern has no unique rotation axis. Pick a side consistently
	# rather than losing all steering authority in the most urgent turn.
	if axis.length_squared() < .000001:
		axis = global_basis.y * _reserve_side if ang_to > PI*.5 else Vector3.ZERO
	var want_ang := axis.normalized() * minf(ang_to * 3.0, turn_speed)
	# Bank into lateral acceleration, relaxing to the local horizon on exit.
	var horizon := Vector3.UP.slide(fwd)
	if horizon.length_squared() > .08:
		var bank := global_basis.y.signed_angle_to(horizon.normalized(), fwd)
		var lean := clampf(desired.dot(global_basis.x)*1.5, -.84, .84)
		want_ang += fwd * clampf(wrapf(bank+lean, -PI, PI)*2.1, -1.5, 1.5)
	angular_velocity = angular_velocity.lerp(want_ang, 1.0 - exp(-7.0 * delta))
	# thrust
	var max_spd: float = edef.speed
	linear_velocity += (-global_transform.basis.z) * edef.accel * throttle * delta
	if linear_velocity.length() > max_spd:
		linear_velocity = linear_velocity.normalized() * max_spd
	# slight assist damping
	var lateral := linear_velocity - (-global_transform.basis.z) * linear_velocity.dot(-global_transform.basis.z)
	linear_velocity -= lateral * (1.0 - exp(-1.2 * delta))
	# an EMP'd ship still flies — it just cannot shoot
	if _emp_t > 0.0:
		want_fire = false
	weapons.process_fire(delta, want_fire, (_aim_point - global_position).normalized() if want_fire else -global_transform.basis.z)

func _has_clear_shot() -> bool:
	if _sight_refresh > 0.: return _clear_shot
	_sight_refresh = .085
	var query := PhysicsRayQueryParameters3D.create(global_position, target.global_position, 1|2|4|8)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	_clear_shot = hit.is_empty() or hit.collider == target or target.is_ancestor_of(hit.collider)
	if not _clear_shot: _cover_distance = global_position.distance_to(hit.position)
	return _clear_shot

func _flank() -> void:
	# A sustained obstruction warrants a search for another firing lane.
	# Cost is bounded by four two-segment probes per blocked attack. One
	# guard favours port, its partner starboard. Both respect hard cover.
	_release_token()
	_blocked_time = 0.
	_flank_cooldown = 4.5
	var here := global_position
	var sight := here.direction_to(target.global_position)
	var side := sight.cross(Vector3.UP)
	if side.length_squared()<.001: side = global_basis.x.slide(sight)
	if side.length_squared()<.001: side = Vector3.RIGHT.slide(sight)
	side = side.normalized()*_reserve_side
	var climb := side.cross(sight).normalized()
	var reach := clampf(here.distance_to(target.global_position)*.27,96.,194.)
	var advance := sight*clampf(_cover_distance*.38,0.,89.)
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(here,here+side,1|2|4|8,[get_rid()])
	for lateral: Vector3 in [side,-side,climb,-climb]:
		var station := here+advance+lateral*reach
		query.from = here
		query.to = station
		if not space.intersect_ray(query).is_empty(): continue
		query.from = station
		query.to = target.global_position
		var obstruction := space.intersect_ray(query)
		if obstruction and obstruction.collider!=target and not target.is_ancestor_of(obstruction.collider):
			continue
		_flank_point = station
		_avoid_timer = 0.
		_flank_commit = .58
		_state_t = clampf(1.46+reach/float(edef.speed),2.1,4.2)
		state = S.FLANK
		return
	# The wall is too wide. Clear the approach for an unblocked wingman.
	_start_break()

func _refresh_aim() -> void:
	if _aim_refresh > 0.0 or target == null:
		return
	_aim_refresh = _reaction
	var w := ShipDB.weapon(edef.weapon)
	var tvel: Vector3 = target.get_velocity() if target.has_method("get_velocity") else Vector3.ZERO
	var tacc: Vector3 = target.accel_estimate if "accel_estimate" in target else Vector3.ZERO
	_aim_point = Projectiles.lead_point(global_position, linear_velocity,
		target.global_position, tvel, tacc, w.speed)
	# accuracy error, scaled by target speed and skill
	var err := (1.0 - clampf(_acc, 0.05, 0.95)) * 18.0
	_aim_point += Vector3(randf_range(-err, err), randf_range(-err, err), randf_range(-err, err))

func _try_missile(dist: float, ang: float) -> void:
	if edef.missile == "" or _msl_cd > 0.0 or target == null:
		return
	if ang > deg_to_rad(12.0) or dist > 1800.0 or dist < 300.0:
		return
	_msl_cd = randf_range(9.0, 16.0) / maxf(_aggression, 0.3)
	var mdef: Dictionary = ShipDB.MISSILES[edef.missile]
	Missile.launch(battle, global_position - global_transform.basis.z * 3.0,
		-global_transform.basis.z, linear_velocity, mdef, target, team, self)

func _avoid(desired: Vector3, delta: float) -> Vector3:
	_avoid_timer -= delta
	if _avoid_timer > 0.0:
		return (desired + _avoid_push * 2.2).normalized() if _avoid_push.length_squared() > 0.01 else desired
	# Collision geometry moves slowly relative to a fighter; 12 Hz sensing is
	# enough, while removing one physics ray per enemy on five of six ticks.
	_avoid_timer = 0.075 + float(get_instance_id() % 17) * 0.0015
	var space := get_world_3d().direct_space_state
	var motion_dir := linear_velocity.normalized() if linear_velocity.length_squared() > 25.0 \
		else -global_transform.basis.z
	var ahead := global_position + motion_dir * clampf(linear_velocity.length() * 1.8, 60.0, 280.0)
	var q := PhysicsRayQueryParameters3D.create(global_position, ahead)
	q.exclude = [get_rid()]
	q.collision_mask = 1 | 2 | 4 | 8
	var hit := space.intersect_ray(q)
	if hit:
		var away: Vector3 = hit.normal
		# Fighters need much less room than a rock or frigate. Ignore a
		# departing wingman and bias tangent to the obstacle on a head-on.
		if hit.collider is Combatant and (hit.collider.collision_layer & 1) != 0:
			var closing: float = (linear_velocity-hit.collider.linear_velocity).dot(motion_dir)
			var separation: float = global_position.distance_to(hit.position)
			if separation > clampf(24.+closing*.66, 24., 148.):
				_avoid_push = Vector3.ZERO
				return desired
		if away.dot(motion_dir) < -.85:
			# Steer to the selected side. A fixed starboard bias here
			# could fight a port flank until the hull hit the obstacle.
			var tangent := global_basis.x
			if state==S.FLANK:
				tangent = desired.slide(away)
				if tangent.length_squared()<.01: tangent = global_basis.x*_reserve_side
			elif state==S.ATTACK and _blocked_time>0.:
				tangent *= _reserve_side
			away = away * .28 + tangent.normalized()
		if away.length_squared() < 0.1:
			away = global_transform.basis.y
		_avoid_push = away.normalized()
		return (desired + _avoid_push * 2.2).normalized()
	_avoid_push = _avoid_push.lerp(Vector3.ZERO, 0.65)
	return desired

var _spiraling := false
var _spiral_t := 0.0
var _killer: Node = null

func die(killer: Node = null) -> void:
	if not alive or _spiraling:
		return
	# some kills enter a burning death spiral before detonating
	if not _spiraling and randf() < 0.45 and linear_velocity.length() > 25.0:
		_spiraling = true
		targetable = false
		_release_token()
		if battle.has_method("invalidate_target_cache"):
			battle.invalidate_target_cache()
		_spiral_t = randf_range(0.9, 1.6)
		_killer = killer
		hull = 1.0
		state = S.EVADE
		set_physics_process(true)
		FX.fire_emitter(self, Vector3(0, 0.2, 0.5), 0.8 * edef.scale)
		FX.explosion(battle, global_position, 0)
		angular_velocity = Vector3(randf_range(-3, 3), randf_range(-3, 3), randf_range(-4, 4))
		return
	_finish_death(killer)

func _finish_death(killer: Node) -> void:
	_release_token()
	super.die(killer)
	FX.explosion(battle, global_position, 2 if eid == "mauler" else 1)
	# leave a burning wreck drifting for ~15 s
	if _model_root and _model_root.get_child_count() > 0:
		Wreck.spawn(battle, _model_root, global_transform, linear_velocity, edef.scale)
		_model_root = null
	if battle.has_method("on_kill"):
		battle.on_kill(self, killer)
	queue_free()
