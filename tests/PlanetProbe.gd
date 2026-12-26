extends "res://tests/ExploreProbe.gd"
## Runtime traversal exercising transfers, cancellation and repeated guided
## touchdowns. Real physics inputs, no changes to transforms or velocities.
var current := ""
var seen: Array[String] = []

func start() -> void:
	reparent(Game)
	var vehicle := "vanguard"
	var first := 0
	var count := 3
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=",1)
		if arg.begins_with("--ship="): vehicle = value
		if arg.begins_with("--first="): first = clampi(value.to_int(),0,2)
		if arg.begins_with("--count="): count = clampi(value.to_int(),1,3)
	Game.start_explore({"ship":vehicle,"cinematics":2,"destination":first,"time_of_day":.057})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,105.,"warm start"):
		finish()
		return
	world = get_tree().current_scene
	check(world.ship.pilot_pod.visible,"pressure-suited pilot in the nose")
	check(world.ship.gear_parts.size()==4,"four landing bogies")
	check(world.interior.lock.leaves.size()==4,"paired telescoping leaves")
	check(world.interior.lock.ramp_shape.collision_layer==0,"cargo ramp stowed")
	if vehicle == "vanguard":
		check(world.effects.lift_fans.size()==4,"Vanguard VTOL exhausts")
		check(absf(world.ship.hull_bounds.size.x-20.67)<.08,"survey hull span")
	if count>1:
		var selected := world.destination
		await key(KEY_B)
		check(selected!=world.destination and world.planet!=world.bodies[world.destination].definition,"alternate destination selectable")
		await key(KEY_B)
		await key(KEY_J)
		await get_tree().create_timer(.92).timeout
		await key(KEY_X)
		check(not world.navigator.active and world.ship.autopilot==ExploreShip.Mode.MANUAL, "braking cancels transfer")
		if not await wait_until(func():return world.ship.velocity.length()<3.,21.,"brake arrest"):
			finish()
			return
	var original := world.get_instance_id()
	for i in count:
		current = world.planet.id
		check(not seen.has(current),"first visit to "+current)
		seen.append(current)
		if not await _visit(): break
		if i+1<count:
			var destination := world.bodies[world.destination]
			await key(KEY_J)
			check(world.navigator.active,current+" burn starts")
			await get_tree().create_timer(3.2).timeout
			await _picture("transfer")
			if not await wait_until(func(): return not world.navigator.active,95.,current+" orbit transfer"): break
			check(world.active_body==destination and world.planet!=null,"arrival correct")
			check(world.get_instance_id()==original and get_tree().current_scene==world,"one scene through transfer")
			check(world.altitude > world.planet.atmosphere_height+500.,"orbit above atmosphere")
	check(seen.size()==count and world.journal.data.planets.size()==count,"distinct worlds and first landings")
	finish()

func _visit() -> bool:
	await _picture("orbit")
	await key(KEY_N)
	if not await wait_until(func():return world.clearance<1200.,82.,current+" continuous approach"): return false
	await _picture("approach")
	if not await wait_until(func():return world.ship.landed,45.,current+" touchdown"): return false
	check(world.ship.gear_down and world.ship.gear_extension>.95,current+" gear deployed")
	check(world.journal.data.planets.has(current),current+" first landfall saved")
	if world.planet.is_moon:
		check(world.ship.flight.mach==0. and world.ship.flight.heating==0.,current+" vacuum physics")
		check(world.active_body.ocean==null and world.active_body.cloud_shell==null,current+" dry surface")
	else:
		check(world.ship.flight.hull_temperature>288.,current+" thermal history")
	await _picture("landed")
	await key(KEY_H)
	check(world.astronaut!=null and world.astronaut.inside,current+" internal frame")
	if world.astronaut==null: return false
	check(not world.ship.pilot_pod.visible,current+" pilot left front cockpit")
	await hold("thrust_back",2.)
	print("[EXPLORE_PLAYTEST] %s inside local=" % current, world.ship.to_local(world.astronaut.global_position))
	await key(KEY_F)
	if not await wait_until(func():return world.interior.lock.deployment>.999 and world.interior.lock.aperture>.999,3.,current+" open lock and ramp"):
		return false
	check(world.interior.lock.ramp_shape.collision_layer==16,current+" ramp collision")
	check(not world.interior.can_board(Vector3(4.,-3.,6.1)),current+" cannot board through a nacelle")
	await hold("thrust_back",3.)
	print("[EXPLORE_PLAYTEST] %s foot local=" % current, world.ship.to_local(world.astronaut.global_position))
	check(not world.astronaut.inside,current+" disembark")
	await key(KEY_R)
	await get_tree().create_timer(.7).timeout
	await _picture("ground")
	check(world.mission.scanned and not world.mission.reading.is_empty(),current+" first scan")
	await key(KEY_C)
	await get_tree().create_timer(.34).timeout
	await _picture("suit")
	# Turn the helmet away and sight the hatch again without changing the
	# astronaut pose directly. Use the same sensitivity path as manual play.
	if world.planet.is_moon:
		await hold("yaw_left",.68)
		var walker := world.astronaut
		var up := (walker.global_position-world.active_body.position).normalized()
		var aim := world.ship.to_global(world.interior.airlock)-walker.global_position
		var along := PlanetDefinition.tangent_frame(up).transposed()*aim
		var angle := atan2(-along.x,-along.z)
		var delta := Vector2(wrapf(angle-walker.yaw,-PI,PI),-walker.pitch)
		check(absf(delta.x)>.7,"helmet surveys lunar horizon")
		walker.mouse_look(-delta/(.0022*Game.settings.mouse_sens))
		await get_tree().physics_frame
		await get_tree().physics_frame
		check(-walker.global_basis.z.dot(aim.slide(up).normalized())>.999,"sight lunar ramp")
	await hold("thrust_forward",2.4)
	print("[EXPLORE_PLAYTEST] %s board local=" % current, world.ship.to_local(world.astronaut.global_position))
	await key(KEY_F)
	await wait_until(func():return is_instance_valid(world.astronaut) and world.astronaut.inside,6.,"crosses aft threshold")
	check(world.astronaut!=null and world.astronaut.inside,current+" boarding")
	await hold("thrust_forward",2.84)
	print("[EXPLORE_PLAYTEST] %s seat local=" % current, world.ship.to_local(world.astronaut.global_position))
	await key(KEY_F)
	check(world.astronaut==null,current+" secured pilot")
	if world.astronaut!=null: return false
	check(world.ship.pilot_pod.visible and world.ship.model.visible,current+" pilot back under glass")
	await key(KEY_C)
	for i in 3: await get_tree().process_frame
	check(world.camera_mode==1 and not world.ship.pilot_pod.visible,current+" external crew culled in cockpit")
	await key(KEY_C)
	await key(KEY_C)
	for i in 3: await get_tree().process_frame
	check(world.camera_mode==0 and world.ship.pilot_pod.visible,current+" crew returns in chase")
	await key(KEY_N)
	if not await wait_until(func():return not world.ship.landed and world.ship.autopilot==ExploreShip.Mode.MANUAL,70.,current+" re-establish orbit"): return false
	check(world.interior.lock.aperture==0 and world.interior.lock.ramp_shape.collision_layer==0,current+" launch seal")
	return true

func _picture(tag: String) -> void:
	if DisplayServer.get_name()!="headless": await capture(current+"-"+tag)
