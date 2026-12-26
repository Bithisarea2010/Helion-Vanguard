class_name AstronautController
extends CharacterBody3D
var inside := true
var camera_control := false
var yaw := 0.0
var pitch := 0.0
var third_person := false
var flashlight: SpotLight3D
var avatar: PathfinderMotion
var shape_node: CollisionShape3D
var suit_oxygen := 100.0
var crouching := false
var zero_gravity := false
var magnetic_boots := false
var tether: ExploreShip
var boarding: BoardingLock
var boarding_time := 0.
var at_hatch := false
var swimming := false
var water := SuitBuoyancy.new()
var eye_height := 1.58
var steps := 0.0
var _bob := 0.0

const STEP_HEIGHT := .225
const BOOT_RADIUS := .28
const FLOOR_SNAP := .265
var _step_view := 0.
var _ground_grace := 0.
var _jump_request := 0.
var _on_stream_floor := false
var _riser := KinematicCollision3D.new()
var _headroom := PhysicsShapeQueryParameters3D.new()
var _landing := PhysicsRayQueryParameters3D.new()
var _coil := 0.
var _coil_speed := 0.
var _boom_length := INF
var _boom_step := 0.
var _boom_obstructed := false
var _boom_probe := PhysicsRayQueryParameters3D.new()

func _ready() -> void:
	name="Astronaut"
	collision_layer=4; collision_mask=2|16
	floor_max_angle = deg_to_rad(48.)
	floor_snap_length = FLOOR_SNAP
	floor_constant_speed = true
	# A stationary deck may be rebased with the world. No platform launch
	# velocity is appropriate on crossing from this deck into free space.
	platform_on_leave = PLATFORM_ON_LEAVE_DO_NOTHING
	shape_node=CollisionShape3D.new()
	var capsule := CapsuleShape3D.new(); capsule.radius=BOOT_RADIUS; capsule.height=1.75
	shape_node.shape=capsule; shape_node.position.y=0.88; add_child(shape_node)
	# Only test the extension above a crouched helmet. A whole standing
	# capsule can overlap the uphill side of a ramp and pin a player low.
	var extension := CapsuleShape3D.new()
	extension.radius = BOOT_RADIUS
	extension.height = 1.21
	_headroom.shape = extension
	_headroom.exclude = [get_rid()]
	_landing.exclude = [get_rid()]
	avatar = PathfinderMotion.new()
	add_child(avatar)
	flashlight=SpotLight3D.new(); flashlight.light_energy=2.5; flashlight.spot_range=35.0
	flashlight.spot_angle=32.0; flashlight.position=Vector3(0,1.5,-0.3); flashlight.visible=false; add_child(flashlight)

func simulate(dt: float,up: Vector3,gravity: float,altitude: float,terrain_height: float,planet: PlanetDefinition, waterline := NAN) -> void:
	up_direction=up
	collision_mask = 2|16 if inside else 2|16|AirframeContact.OUTSIDE
	zero_gravity=not inside and not magnetic_boots and altitude>maxf(3500.0,planet.atmosphere_height)
	var surface := planet.ocean_level if is_nan(waterline) else waterline
	if inside or planet.is_moon or magnetic_boots: surface = -INF
	water.sample(dt,surface,altitude,terrain_height,eye_height,gravity,planet.id=="vesper",suit_oxygen)
	swimming = water.swimming
	var walking := not swimming and not zero_gravity
	var supported := walking and (is_on_floor() or _on_stream_floor)
	_on_stream_floor = false
	floor_snap_length = FLOOR_SNAP if walking else 0.
	motion_mode = MOTION_MODE_FLOATING if zero_gravity else MOTION_MODE_GROUNDED
	# On the pad the right stick controls the helmet. The left stick
	# walks and the triggers handle vertical thrust, swimming and crouch.
	var pad := Game.pad_active
	var climb := "thrust_forward" if pad else "move_up"
	var crouch := "thrust_back" if pad else "move_down"
	var look := Input.get_vector("strafe_left","strafe_right","move_up","move_down") if pad else Input.get_vector("yaw_left","yaw_right","pitch_down","pitch_up")
	if camera_control: look = Vector2.ZERO
	yaw = wrapf(yaw-look.x*dt*2.35,-PI,PI)
	pitch = clampf(pitch-look.y*dt*1.8,-1.4,1.4)
	var base := PlanetDefinition.tangent_frame(up)*Basis(Vector3.UP,yaw)
	flashlight.rotation.x = pitch
	flashlight.position.y = eye_height-.12
	global_basis=base
	var speed := 7.0 if Input.is_action_pressed("boost") else 3.5
	if inside: speed = minf(4.5,speed)
	var want_crouch := crouching if camera_control else Input.is_action_pressed(crouch) and not zero_gravity and not swimming
	if crouching and not want_crouch:
		_headroom.transform = Transform3D(global_basis,global_position+up*1.155)
		_headroom.collision_mask = collision_mask
		want_crouch = not get_world_3d().direct_space_state.intersect_shape(_headroom,1).is_empty()
	if crouching != want_crouch:
		crouching = want_crouch
		(shape_node.shape as CapsuleShape3D).height = 1.1 if crouching else 1.75
		shape_node.position.y = .555 if crouching else .88
	if crouching: speed=1.7
	eye_height=move_toward(eye_height,1.02 if crouching else 1.58,dt*4.0)
	var wish := Input.get_vector("yaw_left","yaw_right","pitch_down","pitch_up") if pad else Input.get_vector("strafe_left","strafe_right","thrust_forward","thrust_back")
	if camera_control: wish = Vector2.ZERO
	var move := base*Vector3(wish.x,0,wish.y)*speed
	if is_instance_valid(boarding):
		var carrier := boarding.get_parent() as ExploreShip
		var point := carrier.to_local(global_position)
		var aim := Vector3(0.,-.97,4.92)
		# Come to the ramp from its toe, never cut through the side rails.
		if point.z>=boarding.foot.z-.25 and absf(point.x)>.59:
			aim = boarding.foot+Vector3.BACK*.23
		var to_gate := (carrier.to_global(aim)-global_position).slide(up)
		move = to_gate.normalized()*minf(4.24,to_gate.length()*4.)
		yaw = lerp_angle(yaw,carrier.heading,1.-exp(-5.4*dt))
		pitch = lerpf(pitch,-.09,1.-exp(-4.*dt))
		boarding_time -= dt
		if boarding_time<=0. or not boarding.target or not carrier.landed:
			boarding = null
	var before_move := global_position
	var landing_speed := -velocity.dot(up)
	if not walking:
		_ground_grace = 0.
		_jump_request = 0.
	if zero_gravity and is_instance_valid(tether):
		_retrieve(dt)
	elif swimming:
		var ballast := 0. if camera_control else Input.get_action_strength(climb)-Input.get_action_strength(crouch)
		velocity = water.integrate(dt,velocity,base,wish,pitch,ballast,Input.is_action_pressed("boost"),gravity)
	elif zero_gravity:
		var lift := 0. if camera_control else Input.get_action_strength(climb)-Input.get_action_strength(crouch)
		var aim := base*Basis(Vector3.RIGHT,pitch)
		var thrust := (aim*Vector3(wish.x,0.,wish.y)+up*lift).limit_length(1.)
		if camera_control or Input.is_action_pressed("exp_brake"):
			velocity = velocity.move_toward(Vector3.ZERO,dt*15.)
		elif thrust.is_zero_approx():
			# Short glides, followed by suit stabilisation. Explicit braking
			# still works while the pilot is holding a translation key.
			velocity *= exp(-1.06*dt)
			if velocity.length_squared()<.0009: velocity = Vector3.ZERO
		else:
			velocity = velocity.move_toward(thrust*speed,dt*8.6)
	else:
		var jump := not camera_control and not is_instance_valid(boarding) and Input.is_action_just_pressed(climb)
		_walk(dt,move,gravity,supported,jump)
	# One and only one velocity integration, including when climbing a lip.
	move_and_slide()
	var rise := (global_position-before_move).dot(up)
	if not inside and not magnetic_boots and not zero_gravity and not is_on_floor():
		# The sampler describes the location *before* this tick. Bridge an
		# absent tile using the post-motion height, and never lift the boots
		# off a valid physics contact to match a slightly different sample.
		var gap := altitude-terrain_height+rise
		if gap<(-.12 if swimming else 0.) and velocity.dot(up)<=0.:
			global_position -= up*gap
			velocity = velocity.slide(up)
			_on_stream_floor = not swimming
			rise -= gap
	var grounded := walking and (is_on_floor() or _on_stream_floor)
	var distance := (global_position-before_move).slide(up).length()
	if grounded: steps += distance
	_bob = lerpf(_bob,float(grounded)*minf(1.,distance/(4.*dt)),1.-exp(-9.*dt))
	# Keep physical contacts immediate; filter only the helmet's vertical
	# response to abrupt steps, with a damped landing compression.
	if supported and velocity.dot(up)<=.001 and absf(rise)>maxf(.026,distance*1.13):
		_step_view = clampf(_step_view-rise,-STEP_HEIGHT,FLOOR_SNAP)
	_step_view = move_toward(_step_view,0.,dt*1.52)
	if grounded and not supported and landing_speed>2.:
		_coil_speed = -minf(2.6,(landing_speed-2.)*.46)
	var decay := exp(-16.*dt)
	var slope := _coil_speed+16.*_coil
	_coil = (_coil+slope*dt)*decay
	_coil_speed = (_coil_speed-16.*slope*dt)*decay
	_boom_step = minf(.15,_boom_step+dt)
	if not third_person:
		_boom_length = INF
		_boom_obstructed = false
	avatar.animate(dt,self)
	var demand := .016+.004*velocity.length()
	if swimming: demand += .031+.021*water.strokes
	if zero_gravity: demand += .009
	suit_oxygen=move_toward(suit_oxygen,100.0,dt*3.0) if inside else maxf(0.,suit_oxygen-dt*demand)

func _walk(dt: float, target: Vector3, gravity: float, supported: bool, jump: bool) -> void:
	var up := up_direction
	var wading := smoothstep(.08,1.22,water.immersion)
	var lateral := velocity.slide(up)
	var vertical := velocity.dot(up)
	_ground_grace = .09 if supported else maxf(0.,_ground_grace-dt)
	_jump_request = .12 if jump else maxf(0.,_jump_request-dt)
	if supported:
		# Brake harder against a reversal, without letting digital diagonal
		# input bypass the radial speed cap of Input.get_vector().
		var traction := 34.
		if lateral.dot(target)<0.: traction = 48.
		elif target.is_zero_approx(): traction = 39.
		lateral = lateral.move_toward(target*(1.-.52*wading),dt*traction*(1.-.49*wading))
		vertical = 0.
	elif not target.is_zero_approx():
		# Releasing the controls mid-leap preserves ballistic motion.
		lateral = lateral.move_toward(target,dt*5.2)
	if _jump_request>0. and _ground_grace>0.:
		_jump_request = 0.
		_ground_grace = 0.
		# Short hops in the pressurised bay, longer low-g arcs on Selene.
		var impulse := 3.05 if inside else clampf(4.78*pow(gravity/9.81,.32),2.6,4.95)
		vertical = impulse*(1.-.38*wading)
	elif supported and not lateral.is_zero_approx():
		_step_up(lateral*dt)
	vertical -= gravity*dt*(1.-wading*.48)
	velocity = lateral+up*vertical

func _step_up(delta: Vector3) -> void:
	# A blocked capsule alone does not imply a step. Require a walkable
	# tread under its leading edge, clearance above, and a clear sweep.
	if not test_move(global_transform,delta,_riser): return
	var normal := _riser.get_normal()
	var up := up_direction
	var forward := delta.normalized()
	if normal.dot(up)>cos(floor_max_angle) or normal.dot(forward)>-.28: return
	var toe := global_position+delta+forward*(BOOT_RADIUS+.025)
	_landing.collision_mask = collision_mask
	_landing.from = toe+up*(STEP_HEIGHT+.015)
	_landing.to = toe+up*.02
	var tread := get_world_3d().direct_space_state.intersect_ray(_landing)
	if tread.is_empty() or tread.normal.dot(up)<cos(floor_max_angle): return
	var rise := (Vector3(tread.position)-global_position).dot(up)
	if rise>STEP_HEIGHT: return
	var lift := up*(rise+.006)
	if test_move(global_transform,lift): return
	if test_move(global_transform.translated(lift),delta): return
	global_position += lift

func _retrieve(dt: float) -> void:
	# Approach the collar from astern. A straight line from the bow can
	# trap the suit against a wing, so first route outside the fairings.
	var local := tether.to_local(global_position)
	var gate := Vector3(0.,-.94,7.36)
	if local.distance_to(gate)<.24 or (local.z<7.4 and local.z>5.6 and absf(local.x)<.5 and absf(local.y+.94)<.15):
		at_hatch = true
	if at_hatch:
		gate = Vector3(0.,-.98,5.48)
	elif local.z<11.85 and (absf(local.x)>1. or absf(local.y+.94)>1. or local.z<5.55):
		# Hold the current side of the hull and avoid crossing the midplane.
		var high := 5. if local.y>-.8 else -6.
		if absf(local.x)<11. and absf(local.y-high)>.65:
			gate = Vector3(local.x,high,local.z)
		else:
			gate = Vector3(local.x,local.y,12.6)
	elif local.z>=11.85 and (absf(local.x)>1. or absf(local.y+.94)>1.):
		gate = Vector3(0.,-.94,12.6)
	var delta := tether.to_global(gate)-global_position
	var speed := minf(15.,minf(delta.length()*3.8,sqrt(15.*delta.length())))
	velocity = velocity.move_toward(delta.normalized()*speed,dt*22.)

func camera_transform() -> Transform3D:
	var view_basis := global_basis*Basis(Vector3.RIGHT,pitch)
	var bob := 0. if Game.settings.reduced_motion else _bob*float(Game.settings.camera_shake)
	var height := eye_height + _step_view + .014*bob*sin(avatar.gait*2.)
	if not Game.settings.reduced_motion: height += _coil*float(Game.settings.camera_shake)
	var down := smoothstep(.40,1.37,-pitch)
	var eye := to_global(Vector3(.015*bob*sin(avatar.gait),height,-.129-.055*down-.135*avatar.squat))
	var external := third_person
	if external:
		var arm := (1.66 if inside else 3.35)*view_basis.z + global_basis.y*(.25 if inside else .49)
		var shoulder := global_basis.x * (.32 if inside else .57)
		var boom := arm+shoulder
		_boom_probe.from = eye
		_boom_probe.to = eye+boom
		_boom_probe.collision_mask = collision_mask
		_boom_probe.hit_from_inside = true
		var obstruction := get_world_3d().direct_space_state.intersect_ray(_boom_probe)
		var length := boom.length()
		if not obstruction.is_empty():
			length = maxf(0.,eye.distance_to(obstruction.position)-.22)
		# Retract immediately for collision safety. Ease out once, even if a
		# frame is rendered several times per tick. Hysteresis keeps a door
		# jamb from repeatedly toggling the helmet and shoulder camera.
		_boom_length = length if _boom_length>=length else lerpf(_boom_length,length,1.-exp(-10.*_boom_step))
		_boom_step = 0.
		_boom_obstructed = _boom_length<(.87 if _boom_obstructed else .68)
		external = not _boom_obstructed
		if external: eye += boom.normalized()*_boom_length
	avatar.visible = true
	avatar.set_external(external)
	return Transform3D(view_basis,eye)

func mouse_look(relative: Vector2) -> void:
	yaw-=relative.x*0.0022*float(Game.settings.mouse_sens)
	pitch=clampf(pitch-relative.y*0.0022*float(Game.settings.mouse_sens),-1.4,1.4)
