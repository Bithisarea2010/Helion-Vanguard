class_name ExploreShip
extends CharacterBody3D
## Powered VTOL. Guidance commands thrust through the same force integrator as
## manual flight. Only the landing contact solver may correct a penetration.
enum Mode { MANUAL, DESCEND, ASCEND, TRANSFER, BERTH }
# Per-side X/Y/Z and clear nozzle radius in metres. Only the axes and
# thrust areas change between kits. The injector follows the actual engine.
const DRIVE_PORTS := {
	"vanguard":[Vector4(3.95,.13,9.32,.84)],
	"wasp":[Vector4(3.313,.205,8.483,.638)],
	"hammer":[Vector4(3.465,-.725,9.966,.613),Vector4(3.465,1.029,9.966,.613)],
	"raptor":[Vector4(3.087,.332,8.976,.762)],
	"specter":[Vector4(3.612,.213,8.528,.279)],
	"paladin":[Vector4(3.44,-.824,8.759,.585),Vector4(3.44,.898,8.759,.585)],
	"peregrine":[Vector4(3.37,.252,9.443,.584)],
	"aegis":[Vector4(3.327,.17,9.26,.615),Vector4(5.234,.17,8.72,.615)]
}
const LIFT_PORTS := {
	"vanguard":[Vector4(3.95,-1.60,-2.813,.715),Vector4(3.95,-1.60,3.717,.715)],
	"hammer":[Vector4(3.638,-1.393,-2.782,.434),Vector4(3.638,-1.393,1.966,.434)],
	"paladin":[Vector4(3.431,-1.863,1.229,.379),Vector4(3.431,-1.863,5.810,.379)],
	"shared":[Vector4(1.423,-1.677,.867,.136),Vector4(1.423,-1.699,-.444,.209)]
}
const PILOT := preload("res://assets/models/explore/survey_pilot.glb")
const BOGIES := preload("res://assets/models/explore/landing_gear.glb")
const STRUT_HEIGHT := 3.40
const SAFE_VERTICAL := 7.0
const SAFE_LATERAL := 6.0
const ORBIT_SPEED := 1550.0
# Keep the normal WeaponSystem's shooter contract so ballistic inheritance,
# energy costs, ammunition, beams and weapon groups are shared across flights.
var team := Combatant.TEAM_FRIEND
var armament: Node
var helm := Vector2.ZERO
var pursuit := Vector3.ZERO

func incoming_missile(_missile: Node) -> void:
	if is_instance_valid(armament) and armament.engaging and armament.warning<.15:
		armament.warning = 2.6
		AudioMgr.play_ui("alarm_missile",-9.)

func take_hit(damage: float, point: Vector3, _dir: Vector3, _pen := .2, _sh := 1., _hu := 1.,
		attacker: Node = null, _normal := Vector3.ZERO) -> void:
	if is_instance_valid(armament) and armament.engaging and is_instance_valid(attacker) and attacker!=self:
		armament.incoming.emit(damage*.18,point)

func consume_fire_cost(power: float, thermal: float) -> bool:
	return is_instance_valid(armament) and armament.consume(power,thermal)

var model: Node3D
var pilot_pod: Node3D
var hull_bounds := AABB()
var contact := AirframeContact.new()
var flight := AtmosphericFlightModel.new()
var landed := false
var berthed := false
var berth_aim := Basis.IDENTITY
var gear_down := false
var gear_extension := 0.0
var piloted := true:
	set(value):
		piloted = value
		_sync_pilot()
var camera_control := false
var autopilot := Mode.MANUAL
var ship_id := "vanguard"
var heading := 0.0
var pitch := -0.15
var bank := 0.0
var mass_kg := 14000.0
var thrust_scale := 1.0
var turn_rate := 1.0
var input_thrust := 0.0
var lift_thrust := 0.0
var input_pitch := 0.0
var input_yaw := 0.0
var input_roll := 0.0
var braking := false
var assist := true
var thermal_trip := false
var last_impact := 0.0
var contact_message := ""
var contact_time := 0.0
var vertical_speed := 0.0
var load_g := 0.0
var gear_parts: Array[Node3D] = []
var transfer_velocity := Vector3.ZERO
var transfer_target := Vector3.ZERO
var _spring := 0.0

func setup(id: String, preview := false) -> void:
	ship_id = id
	var spec: Dictionary = ShipDB.SHIPS[id]
	mass_kg = float(spec.mass) * 1000.0
	thrust_scale = clampf(float(spec.accel) / 60.0, 0.65, 1.4)
	turn_rate = clampf(float(spec.turn) / 1.1, 0.65, 1.4)
	assist = not bool(Game.settings.momentum_mode)
	collision_layer = 1
	collision_mask = 2 | MeridianPort.COLLISION
	model = Node3D.new()
	model.name = "Survey"+id.capitalize()
	if id != "vanguard":
		model.add_child((load("res://assets/models/explore/survey_cell.glb") as PackedScene).instantiate())
	var kit := load("res://assets/models/explore/%s_survey.glb"%id) as PackedScene
	model.add_child(kit.instantiate())
	add_child(model)
	hull_bounds = HullMaterial.apply(model, surface_profile(id))
	_install_pilot()
	_build_gear()
	if not preview: contact.attach(self)

static func surface_profile(id: String) -> Dictionary:
	var paint: Dictionary = Game.loadout_for(id)
	return {"authored":true,"wear":.26,"grime":.205,"panel_detail":.16,
		"bolts":.02,"seam_depth":.06,"plate_scale":1.65,"paint":paint.paint,"glow":paint.glow}

func _install_pilot() -> void:
	# This exterior insert and the playable cabin share the pilot's eye datum.
	# Keep both out of the baked collision shell and only display one at a time.
	pilot_pod = PILOT.instantiate()
	pilot_pod.name = "SeatedPilot"
	HullMaterial.restore_crew_colors(pilot_pod)
	add_child(pilot_pod)
	for part: MeshInstance3D in pilot_pod.find_children("*","MeshInstance3D",true,false):
		part.layers = 4
		part.lod_bias = 2.7
		part.visibility_range_end = 210.
	var bounce := OmniLight3D.new()
	bounce.light_cull_mask = 4
	bounce.position = Vector3(.49,.945,-4.58)
	bounce.omni_range = 2.68
	bounce.light_color = Color(.63,.843,1.)
	bounce.light_energy = .84
	bounce.light_specular = .41
	pilot_pod.add_child(bounce)
	model.visibility_changed.connect(_sync_pilot)
	_sync_pilot()

func _sync_pilot() -> void:
	if is_instance_valid(pilot_pod): pilot_pod.visible = piloted and model.visible

func _build_gear() -> void:
	for z in [-2.7,3.1]:
		var module := BOGIES.instantiate()
		add_child(module)
		HullMaterial.apply(module,{"authored":true,"wear":.28,"grime":.22,"panel_detail":.125,"seam_depth":.05})
		for k in [-1,1]:
			var gear := module.find_child("BogiePort" if k<0 else "BogieStarboard",true,false) as MeshInstance3D
			gear.position = Vector3(k*(1.45 if z<0 else 2.),-1.621,z)
			gear.visible = false
			gear.lod_bias = 3.
			gear_parts.append(gear)

func set_guidance(mode: int) -> void:
	autopilot = mode
	braking = false
	if mode == Mode.DESCEND:
		contact_time = 0.0
	if mode == Mode.ASCEND and landed:
		gear_down = true

func arrest() -> void:
	autopilot = Mode.MANUAL
	braking = not landed
	assist = true

func _move_gear(dt: float) -> void:
	gear_extension = move_toward(gear_extension, 1.0 if gear_down else 0.0, dt * 1.18)
	_spring = move_toward(_spring, 0.0, dt * 1.0)
	for gear in gear_parts:
		gear.visible = gear_extension > 0.015
		if gear.visible:
			var extended := smoothstep(0.0, 1.0, gear_extension)
			gear.rotation.x = (1.0 - extended) * (1.38 if gear.position.z < 0.0 else -1.38)
			gear.scale.y = maxf(0.02, (0.25 + 0.811 * extended) * (1.0 - _spring * 0.062))

func _steer(dt: float, up: Vector3, clearance: float, altitude: float) -> void:
	var pilot := piloted and not camera_control and autopilot == Mode.MANUAL
	var yaw_target := 0.0
	var pitch_target := 0.0
	var roll_target := 0.0
	if pilot:
		yaw_target = clampf(Input.get_axis("strafe_left","strafe_right") + Input.get_axis("yaw_left","yaw_right"), -1, 1)
		pitch_target = Input.get_axis("pitch_down", "pitch_up")
		pitch_target += float(Input.is_physical_key_pressed(KEY_UP)) - float(Input.is_physical_key_pressed(KEY_DOWN))
		yaw_target = clampf(yaw_target + helm.x,-1.,1.)
		pitch_target += helm.y
		if Game.settings.invert_y: pitch_target *= -1.0
		if not pursuit.is_zero_approx():
			# Steer towards the lead point at the hull's rated turn speed.
			# Heading and pitch are local to the moving planetary tangent.
			var bearing := PlanetDefinition.tangent_frame(up).inverse()*pursuit
			var azimuth := atan2(-bearing.x,-bearing.z)
			var elevation := asin(clampf(bearing.y,-1.,1.))
			yaw_target = clampf(-angle_difference(heading,azimuth)*4.0,-1.,1.)
			pitch_target = clampf((elevation-pitch)*4.0,-1.,1.)
		roll_target = Input.get_axis("roll_left","roll_right")
	var weight := 1.0 - exp(-dt * (14.0 - 8.0 * float(Game.settings.control_smoothing)))
	input_yaw = lerpf(input_yaw, yaw_target, weight)
	input_pitch = lerpf(input_pitch, clampf(pitch_target,-1,1), weight)
	input_roll = lerpf(input_roll, roll_target, weight)
	if pilot:
		heading = wrapf(heading - input_yaw * dt * 0.95 * turn_rate, -PI, PI)
		pitch = clampf(pitch + input_pitch * dt * turn_rate * 0.84, -1.46, 1.46)
	elif not camera_control and autopilot not in [Mode.TRANSFER,Mode.BERTH]:
		var auto_pitch := -0.46 * smoothstep(90.0, 3300.0, clearance)
		if autopilot == Mode.ASCEND: auto_pitch = 0.42 * smoothstep(5.0, 800.0, clearance)
		if autopilot == Mode.MANUAL: auto_pitch = 0.0
		pitch = lerpf(pitch, auto_pitch, 1.0 - exp(-dt * 2.5))
		if autopilot == Mode.DESCEND:
			heading = lerp_angle(heading, 0.0, 1.0 - exp(-dt * 1.2))
	bank = lerpf(bank, -input_yaw * 0.53 - input_roll * 1.20, 1.0 - exp(-dt * 3.2))
	var ref := PlanetDefinition.tangent_frame(up)
	var aim := ref * Basis(Vector3.UP, heading) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, bank)
	if autopilot == Mode.BERTH: aim = berth_aim
	elif autopilot == Mode.TRANSFER and transfer_target.length_squared() > 0.1:
		var dir := transfer_target.normalized()
		var spare := basis.x.cross(dir).normalized()
		aim = Basis.looking_at(dir, up if absf(dir.dot(up)) < 0.985 else spare)
	basis = basis.slerp(aim, 1.0 - exp(-dt * 5.2)).orthonormalized()

func _guidance_velocity(planet: PlanetDefinition, relative: Vector3, target_direction: Vector3,
		clearance: float, altitude: float) -> Vector3:
	var up := relative.normalized()
	if autopilot in [Mode.TRANSFER,Mode.BERTH]:
		return transfer_velocity
	if autopilot == Mode.ASCEND:
		var delta := planet.orbit_height() - altitude
		if delta < 1.5 and absf(delta) < 3.0 and velocity.length() < 3.0:
			autopilot = Mode.MANUAL
			assist = true
			return Vector3.ZERO
		if clearance > 75.0: gear_down = false
		var climb := minf(ORBIT_SPEED, minf(32.0 + clearance * 0.64, sqrt(maxf(0.0, 198.0 * absf(delta)))))
		return up * signf(delta) * minf(climb, absf(delta) * 1.6)
	var axis := target_direction.slide(up)
	var lateral := axis.normalized()
	if axis.length_squared() < 0.0000001 and target_direction.dot(up) < 0.0:
		lateral = -PlanetDefinition.tangent_frame(up).z
	var distance := atan2(axis.length(), target_direction.dot(up)) * relative.length()
	# Cruise at a safe altitude over mountain ranges. Approach along a great
	# circle and flare only when the landing ellipse is directly underneath.
	var error := clearance - STRUT_HEIGHT
	if distance > 58.0:
		error = minf(error, altitude - minf(4800.0, distance * 0.89 + 120.0))
	var inward := signf(error) * minf(1280.0, sqrt(absf(error) * 207.0))
	if absf(error) < 145.0:
		inward = signf(error) * minf(absf(inward), maxf(1.7, absf(error) * 0.70))
	if clearance < 195.0: gear_down = true
	var horizontal := minf(1320.0, minf(distance * 1.2, sqrt(distance * 121.0)))
	return (lateral * horizontal - up * inward).limit_length(1350.0)

func _manual_thrust(up: Vector3) -> Vector3:
	var result := Vector3.ZERO
	var throttle := Input.get_axis("thrust_back", "thrust_forward") if piloted and not camera_control else 0.0
	var vertical := Input.get_axis("move_down", "move_up") if piloted and not camera_control else 0.0
	var push := not camera_control and Input.is_action_pressed("boost") and not thermal_trip
	var boost := lerpf(3.5, 1.0, flight.thermal_limit) if push else 1.0
	input_thrust = maxf(absf(throttle),absf(vertical) * 0.7)
	lift_thrust = maxf(0.,vertical)
	result += (-basis.z * throttle * 60.0 + up * vertical * 52.0) * boost * thrust_scale
	if absf(throttle) + absf(vertical) > 0.1: braking = false
	if braking:
		result -= velocity.normalized() * 175.0
	elif assist:
		# Dampen cross-track drift while retaining momentum during a bank.
		var drift := velocity.slide(up).slide(basis.z.slide(up).normalized())
		result -= (drift * 0.78).limit_length(36.0)
	return result

func simulate(dt: float, planet: PlanetDefinition, sampler: PlanetSampler,
		relative: Vector3, target_direction: Vector3, wind: Vector3) -> void:
	var up := relative.normalized()
	var altitude := relative.length() - planet.radius
	var ground := planet.ground_at(sampler, up)
	var clearance := altitude - ground
	contact_time = maxf(0, contact_time - dt)
	last_impact = move_toward(last_impact, 0.0, dt * 1.4)
	_move_gear(dt)
	var previous := velocity
	var acceleration := flight.step(dt, planet, altitude, velocity, wind, up, basis, mass_kg, gear_extension, braking)
	thermal_trip = flight.hull_temperature > (900.0 if thermal_trip else AtmosphericFlightModel.CRITICAL_K)
	if landed:
		velocity = Vector3.ZERO
		vertical_speed = 0.0
		load_g = 0.0
		input_thrust = 0.0
		lift_thrust = 0.0
		gear_down = true
		if piloted and not berthed and ((not camera_control and Input.is_action_pressed("move_up")) or autopilot == Mode.ASCEND):
			landed = false
			velocity = up * 8.0
		return
	_steer(dt, up, clearance, altitude)
	var gravity := planet.gravity_at(altitude)
	if autopilot != Mode.MANUAL:
		var desired := _guidance_velocity(planet, relative, target_direction, clearance, altitude)
		var cap := 158.0 if clearance > 150.0 else 108.0
		if autopilot == Mode.TRANSFER: cap = 1680.0
		elif autopilot == Mode.BERTH: cap = 89.
		# The flight computer has finite thrust. It anticipates part of the
		# wind load, but cannot bypass lift, drag or the thermal envelope.
		var compensation := 0.90 if clearance < 250.0 else 0.48
		var correction := (desired - velocity) * (6.0 if clearance < 200.0 else 4.1)
		correction += up * gravity - (flight.drag + flight.lift) * compensation
		var command := correction.limit_length(cap)
		acceleration += command
		input_thrust = clampf(command.length() / cap, 0.0, 1.0)
		lift_thrust = clampf(command.dot(up)/58.,0.,1.)
	else:
		acceleration += _manual_thrust(up)
		if assist or not piloted:
			acceleration += up * gravity
			if not piloted: acceleration -= flight.drag + flight.lift
			if braking or input_thrust < 0.01:
				acceleration -= (velocity * (1.8 if braking else 0.42)).limit_length(42.0)
	velocity += acceleration * dt
	if braking and (velocity.dot(previous) <= 0.0 or velocity.length() < 1.5):
		velocity = Vector3.ZERO
		braking = false
	if autopilot != Mode.TRANSFER:
		velocity = velocity.limit_length(maxf(2400.0,previous.length() - dt * 1450.0))
	load_g = lerpf(load_g, (velocity-previous).length() / maxf(dt * 9.81,0.001), 1.0-exp(-dt*5.0))
	vertical_speed = velocity.dot(up)
	var before := position
	var collision := move_and_collide(velocity * dt)
	if collision:
		var n := collision.get_normal()
		var structure := collision.get_collider() as CollisionObject3D
		var orbital := structure!=null and (structure.collision_layer & MeridianPort.COLLISION)!=0
		var vessel := structure is CapitalShip or structure is Subsystem
		if orbital: arrest()
		var surface := "Station contact" if orbital else "Vessel contact" if vessel else "Terrain contact"
		_impact(maxf(0.0, -velocity.dot(n)), surface)
		velocity = velocity.bounce(n) * 0.28
	# Test after movement, against the same analytic field used for rendering.
	# This is also the fallback while a collision patch is still being streamed.
	var next := relative + (position - before)
	var radial := next.normalized()
	var surface := sampler.height(radial)
	var water := not planet.is_moon and surface < planet.ocean_level
	var gap := next.length() - planet.radius - (planet.ocean_level if water else surface)
	if gap > STRUT_HEIGHT or velocity.dot(radial) > 0.0: return
	position += radial * (STRUT_HEIGHT - gap)
	var descent := maxf(-velocity.dot(radial), 0.0)
	var horizontal := velocity.slide(radial)
	var slope := sampler.surface_normal(radial, 3.0).dot(radial)
	if gear_extension > 0.94 and descent < SAFE_VERTICAL and horizontal.length() < SAFE_LATERAL and not water and slope > 0.955:
		landed = true
		autopilot = Mode.MANUAL
		velocity = Vector3.ZERO
		pitch = 0.0
		bank = 0.0
		basis = PlanetDefinition.tangent_frame(radial) * Basis(Vector3.UP, heading)
		_spring = 1.0
		braking = false
		contact_time = 0.0
	else:
		var cause := "Extend landing gear" if gear_extension < 0.94 else "Reduce approach speed"
		if water: cause = "Water below · find a shoreline"
		elif slope <= 0.955: cause = "Slope too steep"
		_impact(descent, cause)
		velocity = horizontal * 0.67 + radial * clampf(descent * 0.18, 0.5, 24.0)

func _impact(speed: float, message: String) -> void:
	if speed > 9.0 and last_impact < 0.1: AudioMgr.play_ui("hv_armor", -6.0, 0.70)
	last_impact = clampf(speed / 40.0, 0.0, 1.0)
	contact_message = message
	contact_time = 2.0
