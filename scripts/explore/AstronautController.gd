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

func _ready() -> void:
	name="Astronaut"
	collision_layer=4; collision_mask=2|16
	floor_max_angle=deg_to_rad(48); floor_snap_length=0.45
	shape_node=CollisionShape3D.new()
	var capsule := CapsuleShape3D.new(); capsule.radius=0.28; capsule.height=1.75
	shape_node.shape=capsule; shape_node.position.y=0.88; add_child(shape_node)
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
	floor_snap_length = 0. if swimming or zero_gravity else .45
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
		var standing_shape := CapsuleShape3D.new(); standing_shape.height=1.75; standing_shape.radius=0.28
		var query := PhysicsShapeQueryParameters3D.new(); query.shape=standing_shape
		query.transform=Transform3D(global_basis,global_position+up*0.90)
		query.collision_mask=collision_mask; query.exclude=[get_rid()]
		want_crouch=not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()
	crouching=want_crouch
	(shape_node.shape as CapsuleShape3D).height=1.1 if crouching else 1.75
	shape_node.position.y=0.56 if crouching else 0.88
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
	if zero_gravity and is_instance_valid(tether):
		# Two-stage retrieval. Stabilise behind the service collar before
		# crossing into the artificial gravity field. Never enable deck
		# gravity with the boots still unsupported over deep space.
		var local := tether.to_local(global_position)
		var gate := Vector3(0.,-.94,7.36)
		if local.distance_to(gate)<.24 or (local.z<7.4 and local.z>5.6 and absf(local.x)<.5 and absf(local.y+.94)<.15):
			at_hatch = true
		if at_hatch: gate = Vector3(0.,-.98,5.48)
		var delta := tether.to_global(gate)-global_position
		var goal := delta.normalized()*minf(15.,minf(delta.length()*3.8,sqrt(15.*delta.length())))
		velocity = velocity.move_toward(goal,dt*22.)
	elif swimming:
		var ballast := 0. if camera_control else Input.get_action_strength(climb)-Input.get_action_strength(crouch)
		velocity = water.integrate(dt,velocity,base,wish,pitch,ballast,Input.is_action_pressed("boost"),gravity)
	elif zero_gravity:
		if not camera_control: move+=up*(Input.get_action_strength(climb)-Input.get_action_strength(crouch))*speed
		velocity=velocity.move_toward(move,dt*6.0)
	else:
		var radial_velocity := velocity.dot(up)
		var wading := smoothstep(.08,1.22,water.immersion)
		move *= 1.-.52*wading
		velocity=velocity.slide(up).move_toward(move,dt*(25.-11.*wading))+up*radial_velocity
		velocity-=up*gravity*dt*(1.-wading*.48)
		if not camera_control and is_on_floor() and Input.is_action_just_pressed(climb): velocity+=up*5.2
	var before_move := global_position
	move_and_slide()
	# Step over a small deck seam or rock ledge only when both headroom and forward clearance exist.
	if not zero_gravity and not swimming and is_on_floor() and move.length()>0.1:
		if global_position.distance_to(before_move)<move.length()*dt*0.25:
			var step := up*0.24
			if not test_move(global_transform,step) and not test_move(global_transform.translated(step),move.normalized()*0.32):
				global_position+=step
				move_and_slide()
	steps += velocity.slide(up).length()*dt
	_bob = lerpf(_bob,float(is_on_floor() and not swimming and not zero_gravity)*minf(1.,velocity.length()/4.),1.-exp(-9.*dt))
	avatar.animate(dt,self)
	if not inside and altitude-terrain_height<(-.12 if swimming else 0.):
		# Guard a newly streamed region until its collision tiles are ready.
		global_position+=up*(terrain_height-altitude+0.05)
		velocity=velocity.slide(up)+up*maxf(0.,velocity.dot(up))
	var demand := .016+.004*velocity.length()
	if swimming: demand += .031+.021*water.strokes
	if zero_gravity: demand += .009
	suit_oxygen=move_toward(suit_oxygen,100.0,dt*3.0) if inside else maxf(0.,suit_oxygen-dt*demand)

func camera_transform() -> Transform3D:
	var view_basis := global_basis*Basis(Vector3.RIGHT,pitch)
	var bob := 0. if Game.settings.reduced_motion else _bob*float(Game.settings.camera_shake)
	var height := eye_height + .014*bob*sin(avatar.gait*2.)
	var down := smoothstep(.40,1.37,-pitch)
	var eye := to_global(Vector3(.015*bob*sin(avatar.gait),height,-.129-.055*down-.135*avatar.squat))
	var external := third_person
	if external:
		var arm := (1.66 if inside else 3.35)*view_basis.z + global_basis.y*(.25 if inside else .49)
		var shoulder := global_basis.x * (.32 if inside else .57)
		var desired := eye+arm+shoulder
		var query := PhysicsRayQueryParameters3D.create(eye,desired,collision_mask)
		var obstruction := get_world_3d().direct_space_state.intersect_ray(query)
		if not obstruction.is_empty():
			desired = obstruction.position + (eye-desired).normalized()*.22
		if eye.distance_to(desired)<.68: external = false
		else: eye = desired
	avatar.visible = true
	avatar.set_external(external)
	return Transform3D(view_basis,eye)

func mouse_look(relative: Vector2) -> void:
	yaw-=relative.x*0.0022*float(Game.settings.mouse_sens)
	pitch=clampf(pitch-relative.y*0.0022*float(Game.settings.mouse_sens),-1.4,1.4)
