extends "res://tests/ExploreProbe.gd"
## Use the flight and suit controls to dock, walk around the hull, register the
## terminal, reboard, depart and return to orbit. No camera or pose teleports.

func start() -> void:
	reparent(Game)
	var args := OS.get_cmdline_user_args()
	var id := 0
	var vehicle := "vanguard"
	var day := .035
	for arg in args:
		if arg.begins_with("--world="): id = ["elysian","vesper","selene"].find(arg.get_slice("=",1))
		if arg.begins_with("--day="): day = arg.get_slice("=",1).to_float()
		if arg.begins_with("--ship="): vehicle = arg.get_slice("=",1)
	Game.start_explore({"destination":id,"time_of_day":day,"ship":vehicle,"cinematics":2})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,120.,"insertion"):
		finish()
		return
	world = get_tree().current_scene
	var port := world.port
	var craft := world.ship
	check(port.visible and port.drum and port.dish and port.arrays.size()==2,"observatory at insertion")
	await image("insertion")
	await key(KEY_K)
	await get_tree().create_timer(.58).timeout
	await key(KEY_X)
	await get_tree().create_timer(1.05).timeout
	check(port.leg==MeridianPort.Leg.IDLE and craft.autopilot==ExploreShip.Mode.MANUAL and craft.velocity.length()<2.,"break off approach")
	await key(KEY_K)
	check(port.leg==MeridianPort.Leg.ALIGN,"lane assigned")
	if not await wait_until(func():return port.standoff(craft)<480.,32.,"arrive on final"):
		finish()
		return
	await image("approach")
	await key(KEY_C)
	if await wait_until(func():return port.leg==MeridianPort.Leg.CENTRE,16.,"gear comes down"):
		await image("display")
		await get_tree().create_timer(1.27).timeout
		await image("shortfinal")
	await key(KEY_C)
	await get_tree().create_timer(.91).timeout
	await image("alignment")
	if not await wait_until(func():return craft.berthed,20.,"pad contact"):
		print("[PORT] failed docking ",port.leg," ",port.to_local(craft.position)," ",craft.velocity)
		finish()
		return
	check(craft.landed and craft.velocity.is_zero_approx(),"landing struts holding")
	check(not world.mission.landed_once and world.journal.data.planets.is_empty(),"orbital landing cannot complete surface objective")
	await image("touchdown")
	await key(KEY_C)
	await key(KEY_H)
	check(world.astronaut and world.astronaut.inside,"leave seat")
	if not world.astronaut: finish(); return
	var person := world.astronaut
	await hold("thrust_back",2.0)
	await key(KEY_F)
	await get_tree().create_timer(1.14).timeout
	check(world.interior.open and world.interior.lock.deployment>.99,"pad ramp deployed")
	await hold("thrust_back",3.26)
	print("[PORT] deck ",port.to_local(person.global_position))
	await key(KEY_C)
	await image("apron")
	check(not person.inside and person.magnetic_boots and not person.zero_gravity,"boots attach on the apron")
	if not person.magnetic_boots: finish(); return
	await move_to(16.,50.6)
	await image("terminal-approach")
	await move_to(0.,50.6)
	await key(KEY_C)
	await image("terminal")
	print("[PORT] gate ",port.to_local(person.global_position))
	await key(KEY_R)
	check(world.journal.data.stations.has(world.planet.id),"remote link in the journal")
	check(not world.mission.scanned and not world.mission.recovered,"station terminal differs from surface relay")
	if DisplayServer.get_name()!="headless":
		await get_tree().create_timer(.6).timeout
		check(port.console.ui and port.console.ui.link_time>0. and port.console._up,"working pressure gate display")
		await image("network")
	await key(KEY_R)
	check(world.journal.data.stations.size()==1,"repeated registration is idempotent")
	if "--short" in args: finish(); return
	await key(KEY_C)
	await move_to(-16.,83.1)
	await move_to(0.,83.1)
	print("[PORT] ramp ",port.to_local(person.global_position))
	await image("return")
	await key(KEY_F)
	check(person.boarding!=null and not person.inside,"boarding begins outside")
	await wait_until(func():return is_instance_valid(world.astronaut) and world.astronaut.inside,6.,"crosses aft threshold")
	check(person.inside,"board on the ramp")
	if not person.inside: finish(); return
	await hold("thrust_forward",2.67)
	await key(KEY_F)
	check(world.astronaut==null and craft.piloted,"pilot seated")
	if not craft.piloted: finish(); return
	await key(KEY_N)
	if await wait_until(func():return port.leg==MeridianPort.Leg.DEPART,9.,"clears deck"):
		await image("departure")
	check(await wait_clear(),"manual control in orbit")
	check(not craft.berthed and not craft.landed and not craft.gear_down,"retracts gear")
	finish()

func wait_clear() -> bool:
	return await wait_until(func():return world.port.leg==MeridianPort.Leg.IDLE and world.ship.velocity.length()<2.,22.,"departure complete")

func move_to(x: float,z: float) -> void:
	# Keep the pilot looking towards the terminal. Move parallel to a
	# marked edge until the wingtip is clear, then along the second axis.
	await walk_axis(0,x)
	await walk_axis(2,z)

func walk_axis(axis: int,goal: float) -> void:
	var position_on_deck := world.port.to_local(world.astronaut.global_position)
	var delta := goal-position_on_deck[axis]
	var action := ("strafe_left" if delta<0. else "strafe_right") if axis==0 else ("thrust_forward" if delta<0. else "thrust_back")
	if absf(delta)<.25: return
	Input.action_press("boost")
	Input.action_press(action)
	for i in 560:
		await get_tree().physics_frame
		var point := world.port.to_local(world.astronaut.global_position)
		if (goal-point[axis])*signf(delta)<.95: break
	Input.action_release(action)
	Input.action_release("boost")
	for i in 21: await get_tree().physics_frame
	var after := world.port.to_local(world.astronaut.global_position)[axis]
	check(absf(after-goal)<.84,"deck axis %s to %.1f, measured %.2f" % [axis,goal,after])

func image(label: String) -> void:
	if DisplayServer.get_name()!="headless":
		await get_tree().create_timer(.15).timeout
		await capture(label)
