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
var handling := preload("res://scripts/explore/PilotDynamics.gd").new()
var pursuit_speed := -1.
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
	handling.cruise = float(spec.speed)*1.42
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
	handling.reset()
	autopilot = mode
	braking = false
	if mode == Mode.DESCEND:
		contact_time = 0.0
	if mode == Mode.ASCEND and landed:
		gear_down = true

func arrest() -> void:
	autopilot = Mode.MANUAL
	braking = not landed
	handling.brake_inhibit = braking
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

func _steer(dt: float, up: Vector3, clearance: float, target_direction: Vector3) -> void:
	if autopilot==Mode.MANUAL:
		if piloted and not camera_control:
			handling.attitude(self,up,clearance,dt)
		else:
			handling.reset()
		return
	input_roll = 0.
	input_pitch = 0.
	input_yaw = 0.
	var ref := PlanetDefinition.tangent_frame(up)
	if autopilot in [Mode.ASCEND,Mode.DESCEND]:
		var auto_pitch := -.46*smoothstep(90.,3300.,clearance)
		if autopilot==Mode.ASCEND:
			auto_pitch = .42*smoothstep(5.,800.,clearance)
		else:
			# Face the actual course to the pad, even when starting a
			# descent after flying around the far side of the planet.
			var course := ref.transposed()*target_direction
			if Vector2(course.x,course.z).length()>.00085 and clearance>100.:
				var yaw := atan2(-course.x,-course.z)
				heading = rotate_toward(heading,yaw,dt*turn_rate*1.35)
		pitch = lerpf(pitch,auto_pitch,1.-exp(-dt*2.5))
	bank = lerp_angle(bank,0.,1.-exp(-dt*3.2))
	var aim := ref * Basis(Vector3.UP,heading) * Basis(Vector3.RIGHT,pitch) * Basis(Vector3.BACK,bank)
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
			handling.reset()
		else: return
	_steer(dt, up, clearance, target_direction)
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
		var air := flight.drag+flight.lift
		acceleration += handling.thrust(self,up,clearance,dt,air)
		if assist or not piloted: acceleration += up*gravity
	velocity += acceleration * dt
	if autopilot==Mode.MANUAL:
		if braking and (velocity.dot(previous)<=0. or velocity.length()<.05):
			velocity = Vector3.ZERO
			braking = false
		elif assist and velocity.length_squared()<.0004 and input_thrust==0. and handling.slide==0.:
			velocity = Vector3.ZERO
	if autopilot != Mode.TRANSFER:
		velocity = velocity.limit_length(maxf(2400.0,previous.length() - dt * 1450.0))
	load_g = lerpf(load_g, (velocity-previous).length() / maxf(dt * 9.81,0.001), 1.0-exp(-dt*5.0))
	vertical_speed = velocity.dot(up)
	var before := position
	# Split only low passes that could skip over a whole patch of the
	# analytic terrain in a single step. Solid geometry always uses a sweep.
	var samples := 1
	var travel := velocity.length()*dt
	if travel>3. and clearance<32.+travel*4.:
		samples = clampi(ceili(travel/3.),1,12)
	var step := dt/samples
	for i in samples:
		contact.sweep(self,step)
		var offset := relative+(position-before)
		if clearance<36.+travel*4.:
			contact.surface(self,step,planet,sampler,offset)
		if landed: break
	vertical_speed = velocity.dot((relative+(position-before)).normalized())

func _impact(speed: float, message: String) -> void:
	if speed > 9.0 and last_impact < 0.1: AudioMgr.play_ui("hv_armor", -6.0, 0.70)
	last_impact = maxf(last_impact, clampf(speed / 40.0, 0.0, 1.0))
	contact_message = message
	contact_time = 2.0
