class_name PlayerShip
extends Combatant
## The player's fighter: arcade 6-DOF flight, weapons, missiles, countermeasures.

signal missile_warning
signal target_changed(t: Node)
signal died_final

const AIM_CONVERGE := 900.0
const THRUST_AXES := Vector3(.8, .7, -1.)  # strafe, lift, forward
const MOUSE_COAST := 0.067             # bridge uneven motion event intervals
const EXPO := 0.45                     # cubic blend: fine near centre, full at the stops

var ship_id := "vanguard"
var sdef: Dictionary
var loadout: Dictionary
var battle: Node = null
var weapons: WeaponSystem
var cam_rig: Node = null
# advanced capabilities (1.2) — each may be null when the switch is off
var ftl: FTLDrive = null
var fcs: TargetingComputer = null

# flight
var flight_assist := true
var boost_on := false
var match_vel_target := false
var mouse_offset := Vector2.ZERO       # smoothed virtual cursor, -1..1 of half-screen
var _cursor_raw := Vector2.ZERO        # what the mouse actually writes, pre-filter
var _cursor_hold := 0.0
var turn_rate_base := 1.7              # rad/s at full deflection
var input_pitch := 0.0                 # exposed for cockpit yoke animation
var input_yaw := 0.0
var input_thrust := 0.0
var _cmd := Vector3.ZERO               # smoothed pitch / yaw / roll demand
var _wish := Vector3.ZERO              # smoothed strafe / lift / thrust demand
var _accel_prev := Vector3.ZERO
var accel_estimate := Vector3.ZERO
var _vel_prev := Vector3.ZERO
var _ang_prev := Vector3.ZERO
var model_aabb := AABB(Vector3(-2, -1, -7), Vector3(4, 2, 14))  # hull bounds, for the camera

# resources
var energy := 100.0
var heat := 0.0
var overheated := false
var missiles_left := 8
var cm_left := 10
var _cm_cd := 0.0
var _msl_cd := 0.0

# targeting
var target: Node3D = null
var lock_progress := 0.0
var locked := false
var incoming: Array = []

# fx
var _plumes: Array[ExhaustPlume] = []
var _trails: Array[EngineTrail] = []
var _smoke: GPUParticles3D = null
var model_root: Node3D
var _engine_snd: AudioStreamPlayer
var _boost_was := false

func _init() -> void:
	team = TEAM_FRIEND

func setup(id: String, batl: Node) -> void:
	ship_id = id
	battle = batl
	sdef = ShipDB.SHIPS[id]
	loadout = Game.loadout_for(id)
	combat_setup(sdef.hull, sdef.shield, sdef.shield_regen, sdef.armor)
	energy = sdef.energy
	missiles_left = sdef.missile_cap
	cm_left = sdef.cm_count
	turn_rate_base = 1.7 * sdef.turn
	mass = sdef.mass
	display_name = sdef.label
	score_value = 0
	gravity_scale = 0.0
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 4
	# The flight computer owns deceleration. World damping otherwise steals
	# momentum even in free drift and reduces the published turn rate.
	flight_assist = not bool(Game.settings.momentum_mode)
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0
	continuous_cd = true
	collision_layer = 1
	collision_mask = 1 | 2 | 4 | 8
	add_to_group("player")
	_load_model()
	_setup_weapons()
	_setup_capabilities()
	body_entered.connect(_on_body_entered)
	# continuous engine loop, pitch/volume follow throttle
	_engine_snd = AudioStreamPlayer.new()
	_engine_snd.bus = "SFX"
	if ResourceLoader.exists("res://assets/audio/sfx/engine_loop.wav"):
		var st: AudioStreamWAV = load("res://assets/audio/sfx/engine_loop.wav")
		st.loop_mode = AudioStreamWAV.LOOP_FORWARD
		st.loop_end = st.data.size() / 2
		_engine_snd.stream = st
	add_child(_engine_snd)
	_engine_snd.volume_db = -18.0
	_engine_snd.play()

func shutdown_audio() -> void:
	if is_instance_valid(ftl):
		ftl.shutdown()
	if is_instance_valid(_engine_snd):
		_engine_snd.stop()
		_engine_snd.stream = null
		_engine_snd.free()
	_engine_snd = null

func _exit_tree() -> void:
	shutdown_audio()

func _load_model() -> void:
	model_root = Node3D.new()
	add_child(model_root)
	var scn: PackedScene = load(sdef.model) if ResourceLoader.exists(sdef.model) else null
	var aabb := AABB(Vector3(-2, -1, -7), Vector3(4, 2, 14))
	if scn:
		var inst := scn.instantiate()
		model_root.add_child(inst)
		aabb = _tint_and_measure(inst)
		CombatCrew.seat(inst,ship_id)
	model_aabb = aabb
	# collision approximated with 3 boxes (body + wings)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(aabb.size.x * 0.35, aabb.size.y * 0.6, aabb.size.z * 0.85)
	cs.shape = box
	add_child(cs)
	var cs2 := CollisionShape3D.new()
	var box2 := BoxShape3D.new()
	box2.size = Vector3(aabb.size.x * 0.9, aabb.size.y * 0.25, aabb.size.z * 0.4)
	cs2.shape = box2
	cs2.position.z = aabb.position.z + aabb.size.z * 0.6
	add_child(cs2)
	_add_thrusters()

func _tint_and_measure(inst: Node) -> AABB:
	# hero ship: strongest procedural detail budget in the game
	return HullMaterial.apply(inst, {
		"authored": bool(sdef.get("authored", false)),
		"paint": loadout.paint,
		"glow": loadout.glow,
		"plate_scale": 0.78, "panel_detail": .115, "seam_depth": .05,
		"wear": 0.42,
		"grime": 0.34,
		"bolts": 0.7,
		"stripe": loadout.glow,
		"stripe_amount": 0.55,
		"rim": Color(0.34, 0.48, 0.85),
		"rim_strength": 1.0,
	})

func _add_thrusters() -> void:
	# Measured throat Z and clear radius. Antennas and tail fins can extend
	# far beyond the exit plane on a swept or multi-engine airframe.
	var aperture: Vector2 = sdef.nozzle
	var rear_z := aperture.x
	var offs: Array = sdef.get("thrusters", [Vector3(0.8, 0, 0), Vector3(-0.8, 0, 0)])
	var glow: Color = loadout.glow
	var rad := aperture.y
	var haze: bool = int(Game.settings.preset) >= 2
	for o in offs:
		var plume := ExhaustPlume.create(self, Vector3(o.x, o.y, rear_z), glow, rad, 3.1 + rad * 5.1)
		if haze:
			plume.enable_haze()
		_plumes.append(plume)
		# sleek ribbon "jet stripe" behind each engine
		_trails.append(EngineTrail.attach(battle, plume, glow, rad * 1.08, self))

func _setup_weapons() -> void:
	weapons = WeaponSystem.new()
	add_child(weapons)
	var ma: Array[Vector3] = []
	var mb: Array[Vector3] = []
	for v in sdef.get("muzzles_a", [Vector3(0.4, -0.1, -7.0), Vector3(-0.4, -0.1, -7.0)]):
		ma.append(v)
	for v in sdef.get("muzzles_b", [Vector3(3.5, -1.0, 0.0), Vector3(-3.5, -1.0, 0.0)]):
		mb.append(v)
	weapons.setup(self, battle.projectiles, loadout.primary, loadout.primary2, ma, mb)

## Advanced capabilities are opt-in per system, so each block builds only when
## its own switch is on. Nothing else in the ship assumes they exist.
func _setup_capabilities() -> void:
	if Game.cap("ftl"):
		ftl = FTLDrive.new()
		add_child(ftl)
		ftl.setup(self)
	if Game.cap("targeting"):
		fcs = TargetingComputer.new()
		add_child(fcs)
		fcs.setup(self, battle.projectiles)
	setup_shield_visual(model_aabb, loadout.glow)

# ============================================================= INPUT + FLIGHT
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# hold Alt in cockpit: the mouse moves your HEAD, not the ship
		if cam_rig and cam_rig.mode == CameraRig.Mode.COCKPIT \
				and Input.is_action_pressed("look_around"):
			cam_rig.head_look += (event as InputEventMouseMotion).relative * 0.0032
			cam_rig.head_look.x = clampf(cam_rig.head_look.x, -2.2, 2.2)
			cam_rig.head_look.y = clampf(cam_rig.head_look.y, -0.5, 0.85)
			return
		var motion := (event as InputEventMouseMotion).relative
		if motion.is_zero_approx():
			return
		var vp := get_viewport().get_visible_rect().size
		var sens: float = Game.settings.mouse_sens * 2.2
		# raw target only; _flight filters it into mouse_offset
		_cursor_raw += motion * sens / maxf(vp.y, 1.)
		_cursor_raw = _cursor_raw.limit_length(1.0)
		_cursor_hold = MOUSE_COAST

## Cubic expo blend — precise around centre, still reaches full deflection.
static func _curve(x: float) -> float:
	var a := absf(x)
	return signf(x) * ((1.0 - EXPO) * a + EXPO * a * a * a)

## The action strength already includes the InputMap dead zone.
func _stick(pos: String, neg: String) -> float:
	return Input.get_axis(neg, pos)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not alive:
		return
	_flight(delta)
	_resources(delta)
	_weapons_input(delta)
	_lock_update(delta)
	_cleanup_incoming()
	accel_estimate = (linear_velocity - _vel_prev) / maxf(delta, 0.001)
	_vel_prev = linear_velocity
	_ang_prev = angular_velocity

func _steer(delta: float, smooth: float, in_tunnel: bool) -> void:
	# Keep turning during a sweep. After the final mouse sample, settle the
	# reticle quickly enough to acquire a target without a counter-swipe.
	var held := minf(_cursor_hold, delta)
	_cursor_hold -= held
	_cursor_raw *= exp(-.85 * held - 5.7 * (delta - held))
	mouse_offset = mouse_offset.lerp(_cursor_raw, 1.0 - exp(-lerpf(64., 24., smooth) * delta))
	var inv := -1.0 if Game.settings.invert_y else 1.0
	var pitch := (_curve(-mouse_offset.y) + _curve(_stick("pitch_up", "pitch_down"))) * inv
	var yaw := _curve(-mouse_offset.x) - _curve(_stick("yaw_right", "yaw_left"))
	# Pitch and yaw share the turn envelope. Roll is independent.
	var tilt := Vector2(pitch, yaw).limit_length()
	var demand := Vector3(tilt.x, tilt.y, _stick("roll_right", "roll_left"))
	var response := lerpf(56., 17., smooth)
	_cmd = _cmd.lerp(demand, 1.0 - exp(-response * delta))
	input_pitch = _cmd.x
	input_yaw = _cmd.y
	var tr := turn_rate_base * (.55 if boost_on else 1.)
	if in_tunnel:
		tr *= .08
	var target_ang := global_basis * Vector3(_cmd.x, _cmd.y, -_cmd.z * 1.6) * tr
	angular_velocity = angular_velocity.lerp(target_ang, 1.0 - exp(-48. * delta))

## Cancel cross-track slip with the manoeuvring jets independently of
## main-engine thrust. All rates are in m/s². Counter-thrust brakes first
## and only accelerates in reverse after the current motion is arrested.
func _assisted_velocity(relative: Vector3, wish: Vector3, throttle: float, delta: float) -> Vector3:
	var accel: float = sdef.accel
	var brake := accel * 1.9
	var magnitude := wish.length()
	if magnitude < .001:
		return relative.move_toward(Vector3.ZERO, brake * delta)
	var axis := wish / magnitude
	var along := relative.dot(axis)
	var slip := relative - axis * along
	var cruise: float = sdef.speed * (sdef.boost_mult if boost_on else 1.)
	# Spool engine force, not the speed target. Reapplying power at speed
	# must never brake the ship while its engines are spinning back up.
	var goal := cruise * throttle
	var drive := accel * magnitude * (1.6 if boost_on else 1.)
	if along < 0.:
		along = move_toward(along, 0., 2.1 * accel * delta)
	else:
		along = move_toward(along, goal, (drive if along < goal else brake) * delta)
	# At rated speed a sustained turn needs v * omega lateral acceleration.
	# Leave a short, controlled skid and let boosted turns take a wider arc.
	var lateral: float = maxf(brake, sdef.speed * turn_rate_base * 1.04)
	slip = slip.move_toward(Vector3.ZERO, minf(lateral * delta, slip.length() * (1. - exp(-5.6 * delta))))
	# A collision or boost exit can carry us above cruise. Bleed the excess
	# at a finite rate instead of snapping to a different speed limit.
	var limit := maxf(cruise, relative.length() - brake * delta)
	return (axis * along + slip).limit_length(limit)

func _translate(delta: float, smooth: float, in_tunnel: bool) -> void:
	var demand := Vector3(_stick("strafe_right", "strafe_left"),
		_stick("move_up", "move_down"), _stick("thrust_forward", "thrust_back"))
	if demand.dot(_wish) < 0.:
		_wish = Vector3.ZERO
	_wish = _wish.lerp(demand, 1.0 - exp(-lerpf(35., 13., smooth) * delta))
	# A depleted cell must recharge a little before relighting the boost.
	var reserve: float = 2.0 if boost_on else sdef.energy * .1
	boost_on = not in_tunnel and Input.is_action_pressed("boost") and energy > reserve and demand.z > .1
	if in_tunnel:
		return  # FTLDrive owns cruise speed
	if ftl and ftl.phase == FTLDrive.Phase.FALLBACK:
		# Shed tunnel speed while the collision masks are still suspended.
		var excess: float = maxf(0., linear_velocity.length() - sdef.speed)
		linear_velocity = linear_velocity.limit_length(sdef.speed + excess * exp(-9. * delta))
	if boost_on:
		energy = maxf(0., energy - sdef.boost_drain * delta)
	var wish := (_wish * THRUST_AXES).limit_length()
	if demand.is_zero_approx():
		wish = Vector3.ZERO
	wish = global_basis * wish
	if flight_assist:
		var ref_vel := Vector3.ZERO
		if match_vel_target and is_instance_valid(target) and target.has_method("get_velocity"):
			ref_vel = target.get_velocity()
		var throttle := minf(1., (demand * THRUST_AXES).length())
		linear_velocity = ref_vel + _assisted_velocity(linear_velocity - ref_vel, wish, throttle, delta)
	else:
		var accel: float = sdef.accel * (1.6 if boost_on else 1.)
		# Cap engine power without discarding inherited momentum on a
		# switch to drift or during tunnel deceleration.
		var limit := maxf(linear_velocity.length(), sdef.speed * sdef.boost_mult * 1.3)
		linear_velocity = (linear_velocity + wish * accel * delta).limit_length(limit)

func _flight(delta: float) -> void:
	var smooth: float = clampf(Game.settings.control_smoothing, 0.0, 1.0)
	var in_tunnel := ftl != null and ftl.active()
	_translate(delta, smooth, in_tunnel)
	_steer(delta, smooth, in_tunnel)
	var thrust := _wish.z
	# thruster fx intensity: idle glow at zero throttle, full cone under power
	var plume_power := clampf(0.18 + absf(thrust) * 0.82, 0.0, 1.0)
	var plume_boost := boost_on
	if ftl and ftl.engaged():
		# the coil feeds the mains: spooling ramps the plume, cruising pins it
		plume_power = maxf(plume_power, 0.45 + 0.55 * ftl.charge)
		plume_boost = plume_boost or ftl.active()
	# thrust vectoring: the nozzles gimbal into the turn instead of the whole
	# plume staying rigidly on the ship's axis
	for pl in _plumes:
		if is_instance_valid(pl):
			pl.set_vector(-_cmd.x * 0.16, _cmd.y * 0.16)
			pl.set_power(plume_power, plume_boost)
	for etr in _trails:
		if is_instance_valid(etr):
			etr.boost_gain = lerpf(etr.boost_gain, 1.8 if boost_on else 1.0, 1.0 - exp(-6.0 * delta))
	# engine audio follows throttle; boost whoosh on rising edge
	if _engine_snd and _engine_snd.stream:
		var spd_f := clampf(linear_velocity.length() / maxf(sdef.speed, 1.0), 0.0, 1.6)
		_engine_snd.pitch_scale = lerpf(_engine_snd.pitch_scale, 0.8 + spd_f * 0.5 + (0.25 if boost_on else 0.0), 1.0 - exp(-3.0 * delta))
		var want_db := -26.0 + absf(thrust) * 10.0 + spd_f * 6.0 + (4.0 if boost_on else 0.0)
		_engine_snd.volume_db = lerpf(_engine_snd.volume_db, want_db, 1.0 - exp(-4.0 * delta))
	if boost_on and not _boost_was:
		AudioMgr.play_ui("boost", -8.0)
	_boost_was = boost_on
	input_thrust = thrust

func aim_direction() -> Vector3:
	# orbit/cinematic/photo cameras give nonsense aim rays — use boresight
	if cam_rig and cam_rig.mode > CameraRig.Mode.COCKPIT:
		return -global_transform.basis.z
	# aim through the virtual crosshair toward convergence point
	if cam_rig and cam_rig.has_method("aim_ray"):
		var r: Array = cam_rig.aim_ray(crosshair_screen_pos())
		var to: Vector3 = r[0] + r[1] * AIM_CONVERGE
		var dir: Vector3 = (to - global_position).normalized()
		# soft aim assist
		if Game.settings.aim_assist and target and is_instance_valid(target) and "alive" in target and target.alive:
			# A capital SUBSYSTEM is a valid target and has `alive`, but it is a
			# StaticBody3D with no `get_velocity` — targeting a Kraken's engine
			# pod with aim assist on threw here on every frame.
			var tvel: Vector3 = target.get_velocity() \
				if target.has_method("get_velocity") else Vector3.ZERO
			var lead := Projectiles.lead_point(global_position, linear_velocity,
				target.global_position, tvel,
				target.accel_estimate if "accel_estimate" in target else Vector3.ZERO,
				weapons.current_speed())
			var ld := (lead - global_position).normalized()
			if dir.angle_to(ld) < deg_to_rad(3.5):
				dir = dir.slerp(ld, 0.65)
		# the fire-control loop gets the last word: it takes the pilot's own aim
		# and applies whatever correction (or scatter) the hit-rate servo wants
		# same freed-instance trap as _weapons_input: passing a target that died
		# this frame into a typed parameter is an error before the callee runs
		if fcs:
			dir = fcs.aim(dir, target if is_instance_valid(target) else null,
				weapons.current_speed())
		return dir
	return -global_transform.basis.z

## Drive the virtual flight cursor from code (autotest bot, scripted sequences).
##
## Seed both stages so a scripted command reaches the same deflection as a sustained sweep.
func steer_to(offset: Vector2) -> void:
	_cursor_raw = offset.limit_length(1.0)
	_cursor_hold = MOUSE_COAST
	mouse_offset = _cursor_raw

func crosshair_screen_pos() -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	return vp * 0.5 + mouse_offset * vp.y * 0.35

func _weapons_input(delta: float) -> void:
	# hand the smart-round settings to the guns before they fire this frame.
	#
	# `target` is cleared by `_lock_update`, but a target that dies THIS frame
	# leaves a freed instance in it until then, and assigning a freed object into
	# another typed Node3D slot is itself an error in Godot 4 — 300+ of them in a
	# sixteen-second convoy run before this guard.
	var live_target: Node3D = target if is_instance_valid(target) else null
	if fcs:
		fcs.target = live_target
		weapons.guide_rate = fcs.guidance()
		weapons.guide_target = live_target
	# the tunnel is not a firing position: guns and racks are offline in FTL
	var ftl_lock: bool = ftl != null and ftl.blocks_weapons()
	var want_fire: bool = not ftl_lock and Input.is_action_pressed("fire_primary") \
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	# the computer holds the trigger when a rock (or a wingman) is in the way
	if want_fire and fcs and fcs.inhibited():
		want_fire = false
	weapons.process_fire(delta, want_fire, aim_direction())
	_msl_cd = maxf(0.0, _msl_cd - delta)
	_cm_cd = maxf(0.0, _cm_cd - delta)
	if Input.is_action_just_pressed("cycle_primary") and Game.cap("arsenal"):
		var picked := weapons.cycle_primary()
		loadout.primary = picked
		AudioMgr.play_ui("ui_click")
	if Input.is_action_just_pressed("targeting_computer") and fcs:
		fcs.enabled = not fcs.enabled
		AudioMgr.play_ui("ui_ready" if fcs.enabled else "ui_deny", -6.0)
	if ftl_lock:
		return
	if Input.is_action_just_pressed("fire_secondary"):
		_fire_missile()
	if Input.is_action_just_pressed("countermeasure") and cm_left > 0 and _cm_cd <= 0.0:
		cm_left -= 1
		_cm_cd = 1.2
		for i in 3:
			Flare.deploy(battle, global_position - global_transform.basis.z * -2.0, linear_velocity, team)
	if Input.is_action_just_pressed("weapon_group"):
		weapons.cycle_group()
		AudioMgr.play_ui("ui_click")
	if Input.is_action_just_pressed("flight_assist"):
		flight_assist = not flight_assist
		AudioMgr.play_ui("ui_click")
	if Input.is_action_just_pressed("match_velocity"):
		match_vel_target = not match_vel_target
		AudioMgr.play_ui("ui_click")

func _fire_missile() -> void:
	var mdef: Dictionary = ShipDB.MISSILES[loadout.missile]
	if missiles_left <= 0 or _msl_cd > 0.0:
		AudioMgr.play_ui("ui_deny")
		return
	var need_lock: bool = mdef.guidance != "none"
	var tgt: Node3D = target if (locked and need_lock) else null
	if need_lock and tgt == null:
		AudioMgr.play_ui("ui_deny")
		return
	_msl_cd = mdef.reload
	var salvo: int = int(mdef.salvo)
	missiles_left -= 1
	for i in salvo:
		var off := global_transform.basis.x * (0.8 if i % 2 == 0 else -0.8) + global_transform.basis.y * -0.4
		var m := Missile.launch(battle, global_position + off, aim_direction(),
			linear_velocity, mdef, tgt, team, self)
		if salvo > 1:
			m.vel += global_transform.basis.x * randf_range(-20, 20) + global_transform.basis.y * randf_range(-10, 20)

func _resources(delta: float) -> void:
	energy = clampf(energy + sdef.energy_regen * delta, 0.0, sdef.energy)
	var cool: float = sdef.cool * (1.5 if not Input.is_action_pressed("fire_primary") else 1.0)
	heat = maxf(0.0, heat - cool * delta)
	if overheated and heat < sdef.heat_cap * 0.4:
		overheated = false
		AudioMgr.play_ui("ui_ready")

func consume_fire_cost(e: float, h: float) -> bool:
	if overheated or energy < e:
		return false
	energy -= e
	heat += h
	if heat >= sdef.heat_cap:
		overheated = true
		AudioMgr.play_ui("alarm_heat")
	return true

# ============================================================= TARGETING
func cycle_target() -> void:
	# Never sort Battle's shared cache or read transforms on a freed subsystem.
	var hostiles: Array = battle.hostile_targets().filter(func(n):
		return is_instance_valid(n) and (not "alive" in n or n.alive))
	if hostiles.is_empty():
		set_target(null)
		return
	hostiles.sort_custom(func(a, b):
		return global_position.distance_squared_to(a.global_position) < global_position.distance_squared_to(b.global_position))
	var idx := hostiles.find(target)
	set_target(hostiles[(idx + 1) % hostiles.size()])
	AudioMgr.play_ui("ui_target")

func target_under_crosshair() -> void:
	var dir := aim_direction()
	var best: Node3D = null
	var best_ang := deg_to_rad(10.0)
	for h in battle.hostile_targets():
		if not is_instance_valid(h) or ("alive" in h and not h.alive): continue
		var to: Vector3 = h.global_position - global_position
		if to.length() > 4000.0:
			continue
		var ang := dir.angle_to(to.normalized())
		if ang < best_ang:
			best_ang = ang
			best = h
	if best:
		set_target(best)
		AudioMgr.play_ui("ui_target")

func set_target(t: Node3D) -> void:
	target = t
	lock_progress = 0.0
	locked = false
	target_changed.emit(t)

func _lock_update(delta: float) -> void:
	if is_instance_valid(target) and target is Combatant and not target.targetable:
		set_target(null)
	var mdef: Dictionary = ShipDB.MISSILES[loadout.missile]
	if mdef.guidance == "none" or target == null or not is_instance_valid(target) \
			or ("alive" in target and not target.alive):
		if target and (not is_instance_valid(target) or ("alive" in target and not target.alive)):
			set_target(null)
		lock_progress = 0.0
		locked = false
		return
	var to := target.global_position - global_position
	var in_cone: bool = (-global_transform.basis.z).angle_to(to.normalized()) < deg_to_rad(mdef.lock_cone)
	var in_range: bool = to.length() < float(mdef.range)
	if in_cone and in_range and missiles_left > 0:
		var was := locked
		lock_progress = minf(lock_progress + delta / mdef.lock_time, 1.0)
		locked = lock_progress >= 1.0
		if locked and not was:
			AudioMgr.play_ui("lock_tone")
	else:
		lock_progress = maxf(0.0, lock_progress - delta * 2.0)
		locked = false

func incoming_missile(m: Node) -> void:
	incoming.append(m)
	missile_warning.emit()
	AudioMgr.play_ui("alarm_missile")

func _cleanup_incoming() -> void:
	incoming = incoming.filter(func(m): return is_instance_valid(m))

## Mission logistics replenish only used stores and never exceed hull/loadout caps.
func resupply(ammo_fraction: float, ordnance: int, repair_fraction: float) -> void:
	if not alive:
		return
	for id in weapons.ammo:
		var capacity := int(ShipDB.weapon(id).get("ammo", 0))
		weapons.ammo[id] = mini(capacity, int(weapons.ammo[id]) + ceili(capacity * ammo_fraction))
	missiles_left = mini(int(sdef.missile_cap), missiles_left + ordnance)
	cm_left = mini(int(sdef.cm_count), cm_left + ordnance)
	hull = minf(hull_max, hull + hull_max * repair_fraction)

# ============================================================= DAMAGE / DEATH
func _on_body_entered(body: Node) -> void:
	# body_entered runs after contact resolution. Use the incoming motion
	# of the contact point and the strongest closing normal, once per body.
	# Sliding past a wall should neither count as a head-on hit nor damage
	# the aft shield just because most of our speed was tangential.
	var state := PhysicsServer3D.body_get_direct_state(get_rid())
	if state == null:
		return
	var closing := 0.
	var contact := Vector3.ZERO
	var normal := Vector3.ZERO
	for i in state.get_contact_count():
		if state.get_contact_collider_object(i) != body:
			continue
		var point := state.get_contact_local_position(i)
		var n := state.get_contact_local_normal(i)
		var incoming_v := _vel_prev + _ang_prev.cross(point - global_position)
		var approach := (state.get_contact_collider_velocity_at_position(i) - incoming_v).dot(n)
		if approach > closing:
			closing = approach
			contact = point
			normal = n
	if closing <= 12.:
		return
	var other_mass := 1000.
	if body is RigidBody3D and not body.freeze:
		other_mass = maxf(body.mass, .1)
	var reduced_mass := mass * other_mass / (mass + other_mass)
	var damage := clampf(.5 * reduced_mass * closing * closing * .0035, 2., 85.)
	take_hit(damage, contact, normal, .9, 1., 1., body, -normal)
	AudioMgr.play_3d("collision", contact, 2.)

func take_hit(dmg: float, pos: Vector3, dir: Vector3, pen := 0.2,
		sh_mult := 1.0, hu_mult := 1.0, attacker: Node = null,
		surface_normal := Vector3.ZERO) -> void:
	super.take_hit(dmg, pos, dir, pen, sh_mult, hu_mult, attacker, surface_normal)
	if cam_rig and cam_rig.has_method("add_shake"):
		cam_rig.add_shake(clampf(dmg * 0.02, 0.05, 0.6))
	if hull_frac() < 0.35 and _smoke == null:
		_smoke = FX.damage_smoke(self, Vector3(0, 0.3, 1.5))
	# scorch the hull and open glowing heat cracks as integrity falls
	var dmg_f := clampf(1.0 - hull_frac(), 0.0, 1.0)
	if dmg_f > 0.15 and model_root:
		HullMaterial.set_damage(model_root, (dmg_f - 0.15) / 0.85)

func die(killer: Node = null) -> void:
	if not alive:
		return
	super.die(killer)
	FX.explosion(battle, global_position, 2)
	model_root.visible = false
	for pl in _plumes:
		if is_instance_valid(pl):
			pl.visible = false
	for etr in _trails:
		if is_instance_valid(etr):
			etr.queue_free()   # otherwise a frozen glow blob hangs at the death spot
	_trails.clear()
	# don't leave the camera inside an invisible hull
	if cam_rig and cam_rig.mode == CameraRig.Mode.COCKPIT:
		cam_rig.mode = CameraRig.Mode.CHASE
		if cam_rig.cockpit_model:
			cam_rig.cockpit_model.visible = false
	set_deferred("freeze", true)
	collision_layer = 0
	collision_mask = 0
	died_final.emit()
