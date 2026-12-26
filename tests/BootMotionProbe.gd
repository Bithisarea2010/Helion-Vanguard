extends Node3D
## Metre-scale Jolt fixtures, with actual suit controls and the production capsule.
var suit: AstronautController
var planet := PlanetDefinition.new()
var passed := 0
var failed := 0
var dt := 1. / Engine.physics_ticks_per_second
var gravity := 9.81
var ground := -30.
var orbit := false

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("[BOOTS] PASS ",label)
	else:
		failed += 1
		push_error("[BOOTS] FAIL "+label)

func block(centre: Vector3, size: Vector3, angle := 0.) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 2
	var node := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	node.shape = box
	body.add_child(node)
	body.position = centre
	body.rotation.x = angle
	add_child(body)

func tick() -> void:
	await get_tree().physics_frame
	suit.simulate(dt,Vector3.UP,gravity,12000. if orbit else suit.position.y,ground,planet,-100.)

func advance(count: int) -> void:
	for i in count: await tick()

func _ready() -> void:
	Game.pad_active = false
	block(Vector3(0,-.25,0),Vector3(4,.5,20))
	block(Vector3(0,.095,-3.9),Vector3(4,.19,2.6))
	block(Vector3(0,1.3,-7.2),Vector3(4,2.6,.4))
	var incline := .42
	block(-Basis(Vector3.RIGHT,incline).y*.25+Vector3.RIGHT*5.,Vector3(4,.5,16),incline)
	var sampler := PlanetSampler.new(planet)
	var frame := sampler.survey_frame()
	for slope in [-.09,0.,.09]:
		var origin := frame.y*(planet.radius+sampler.clearing_height+3.4)
		var hull := Transform3D(frame*Basis(Vector3.RIGHT,slope),origin)
		var angle := BoardingLock.contact_angle(hull,sampler)
		var tip := hull*BoardingLock.ramp_tip(angle)
		var gap := tip.length()-planet.radius-sampler.height(tip.normalized())
		check(absf(gap)<.012,"ramp toe gap %.3f m at %.2f rad" % [gap,slope])
	suit = AstronautController.new()
	suit.inside = false
	suit.position.y = .05
	add_child(suit)
	await advance(20)
	ground = .03 # small disagreement between sampled terrain and the physical tile
	var baseline := suit.position.y
	var jitter := 0.
	for i in 45:
		await tick()
		jitter = maxf(jitter,absf(suit.position.y-baseline))
	check(jitter<.005,"supported idle drift %.4f m" % jitter)
	ground = -30.
	Input.action_press("thrust_forward")
	await advance(8)
	check(-suit.velocity.z>3.43,"speed after eight ticks %.2f m/s" % -suit.velocity.z)
	Input.action_release("thrust_forward")
	var stop := suit.position
	await advance(20)
	check(stop.distance_to(suit.position)<.2 and suit.velocity.length()<.05,"walk stopping distance %.3f m" % stop.distance_to(suit.position))
	Input.action_press("thrust_forward")
	var highest := 0.
	var longest := 0.
	var head_step := 0.
	for i in 145:
		var before := suit.position
		var eye := suit.camera_transform().origin
		await tick()
		highest = maxf(highest,suit.position.y)
		longest = maxf(longest,before.z-suit.position.z)
		head_step = maxf(head_step,absf(suit.camera_transform().origin.y-eye.y))
	Input.action_release("thrust_forward")
	check(highest>.165 and highest<.24,"19 cm curb climbed, peak %.3f m" % highest)
	check(longest<=3.5*dt+.005,"one tick travel %.3f m" % longest)
	check(head_step<.085,"vertical eye step %.3f m" % head_step)
	check(suit.position.z> -6.75 and suit.position.z< -6.5,"tall wall blocks traversal at %.3f m" % suit.position.z)
	suit.position = Vector3(5,.12,0)
	suit.velocity = Vector3.ZERO
	await advance(25)
	var rest := suit.position
	await advance(40)
	check(rest.distance_to(suit.position)<.01,"no downhill drift while idle")
	Input.action_press("thrust_forward")
	await advance(20)
	rest = suit.position
	await advance(40)
	var pace := rest.distance_to(suit.position)/(40.*dt)
	check(absf(pace-3.5)<.08 and suit.is_on_floor(),"24 degree uphill speed %.3f m/s" % pace)
	Input.action_release("thrust_forward")
	await advance(15)
	Input.action_press("move_down")
	await advance(11)
	Input.action_release("move_down")
	await advance(11)
	check(not suit.crouching and suit.eye_height>1.55,"stand on the uphill side of a ramp")
	suit.position = Vector3(0,.05,4.)
	suit.velocity = Vector3.ZERO
	await advance(15)
	var jump := await jump_height(9.81,75)
	check(jump>1. and jump<1.28 and suit.is_on_floor(),"Elysian jump %.2f m" % jump)
	var moon_jump := await jump_height(1.62,226)
	check(moon_jump>1.86 and moon_jump<2.8 and suit.is_on_floor(),"Selene low-gravity arc %.2f m" % moon_jump)
	gravity = 9.81
	# Move beyond a streamed tile at speed and jump during the grace period.
	suit.position = Vector3(0,.05,9.)
	await advance(15)
	Input.action_press("thrust_back")
	for i in 42:
		await tick()
		if not suit.is_on_floor(): break
	Input.action_release("thrust_back")
	await advance(2)
	Input.action_press("move_up")
	await tick()
	Input.action_release("move_up")
	var vz := suit.velocity.z
	check(suit.velocity.y>4. and not suit.is_on_floor(),"late edge jump")
	await advance(12)
	check(absf(suit.velocity.z-vz)<.02 and vz>2.9,"midair momentum conserved %.3f m/s" % suit.velocity.z)
	# A missing collision tile must support the suit once, without an
	# oscillating correction or extra height on each subsequent tick.
	suit.position = Vector3(12,-.07,0)
	suit.velocity = Vector3.DOWN*2.
	ground = 0.
	await advance(20)
	check(absf(suit.position.y)<.001 and suit.velocity.is_zero_approx(),"streamed floor holds the boots")
	ground = -30.
	block(Vector3(0,1.3,4.7),Vector3(4,2.6,.18))
	suit.position = Vector3(0,.04,4.)
	suit.velocity = Vector3.ZERO
	await advance(15)
	suit.third_person = true
	suit.camera_transform()
	check(not suit.avatar.third,"tight shoulder camera retracts behind wall")
	suit.yaw = PI
	await tick()
	var reach := suit.camera_transform().origin
	var repeated := suit.camera_transform().origin
	await advance(12)
	var extended := suit.camera_transform().origin
	check(reach.is_equal_approx(repeated) and extended.distance_to(reach)>1. and suit.avatar.third,"camera recovery advances once per physics interval")
	suit.yaw = 0.
	suit.third_person = false
	Input.action_press("move_down")
	await advance(14)
	block(Vector3(0,1.48,4.),Vector3(2,.22,.85))
	Input.action_release("move_down")
	await advance(5)
	check(suit.crouching and suit.eye_height<1.09,"low ceiling prevents standing")
	Input.action_press("thrust_forward")
	await advance(38)
	Input.action_release("thrust_forward")
	check(not suit.crouching,"stand after clearing a low ceiling")
	orbit = true
	suit.position = Vector3(12,10,0)
	suit.velocity = Vector3.ZERO
	suit.pitch = .54
	Input.action_press("thrust_forward")
	await advance(40)
	check(suit.zero_gravity and suit.velocity.y>1.3,"forward EVA follows visor pitch")
	Input.action_press("move_up")
	await advance(40)
	check(suit.velocity.length()<=3.51,"combined thrusters capped %.3f m/s" % suit.velocity.length())
	Input.action_release("move_up")
	Input.action_release("thrust_forward")
	await advance(12)
	check(suit.velocity.length()>1.5,"inertial coast")
	Input.action_press("exp_brake")
	await advance(16)
	Input.action_release("exp_brake")
	check(suit.velocity.length()<.05,"EVA brake %.3f m/s" % suit.velocity.length())
	# Test retrieval against the real, hollow exterior instead of a sphere.
	var craft := ExploreShip.new()
	add_child(craft)
	craft.position = Vector3(30,40,0)
	craft.contact.disembark(craft)
	for start in [Vector3(0,0,-13),Vector3(-13,-1,2),Vector3(4,-4,-1),Vector3(-3,4,0),Vector3(2,-1,9)]:
		suit.position = craft.to_global(start)
		suit.velocity = Vector3.ZERO
		suit.tether = craft
		suit.at_hatch = false
		var reached := false
		for i in 540:
			await tick()
			var local := craft.to_local(suit.position)
			if local.z<5.73 and local.z>4.5 and absf(local.x)<.904 and local.y> -1.125 and local.y< -.34:
				reached = true
				break
		check(reached,"return around hull from %s to %s" % [start,craft.to_local(suit.position)])
	print("[BOOTS] pass=%d fail=%d" % [passed,failed])
	await Game.finish_benchmark()
	get_tree().quit(1 if failed>0 else 0)

func jump_height(g: float, ticks: int) -> float:
	gravity = g
	var start := suit.position.y
	var peak := start
	Input.action_press("move_up")
	await tick()
	Input.action_release("move_up")
	for i in ticks:
		await tick()
		peak = maxf(peak,suit.position.y)
	return peak-start
