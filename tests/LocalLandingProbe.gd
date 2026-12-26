extends "res://tests/ExploreProbe.gd"
## From orbit to a pilot-selected spot. Exercise actual input routing, gear
## interlocks, local landing cancellation, a second approach and the ramp.

func snap(label: String) -> void:
	if DisplayServer.get_name()!="headless":
		await get_tree().process_frame
		await capture(label)

func relative() -> Vector3:
	return world.ship.position-world.active_body.position

func start() -> void:
	reparent(Game)
	Game.set_enemies(false)
	Game.start_explore({"ship":"vanguard","cinematics":2,"destination":0,"time_of_day":.102,"autodescent":true,"weather":0})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,105.,"flight ready"):
		finish()
		return
	world = get_tree().current_scene
	var ship := world.ship
	if not await wait_until(func():return ship.landed,96.,"ground contact at survey site"):
		finish()
		return
	var initial := relative()
	await hold("move_up",1.24)
	await get_tree().create_timer(.6).timeout
	check(not ship.landed and ship.gear_down and world.clearance>9.,"manual takeoff on extended gear")
	await hold("exp_slide_right",1.04)
	await get_tree().create_timer(1.).timeout
	var blocked := world.local_landing.inspect(world)
	print("[PAD] first footprint ",blocked)
	if blocked=="Obstructed":
		await key(KEY_N)
		check(not world.local_landing.active() and ship.autopilot==ExploreShip.Mode.MANUAL,"wing clearance vetoes approach")
		await snap("obstructed")
	await hold("exp_slide_left",.68)
	await get_tree().create_timer(1.).timeout
	var pad := relative().normalized()
	var shift := pad.distance_to(initial.normalized())*world.planet.radius
	print("[PAD] offset %.2f m  clearance %.2f m  speed %.3f m/s"%[shift,world.clearance,ship.velocity.length()])
	check(shift>1.8 and shift<8.,"side jets relocate ship without rotating")
	check(ship.velocity.length()<.4,"hover after releasing side jets")
	check(world.local_landing.available(world) and world.local_landing.inspect(world).is_empty(),"safe local landing site")
	await snap("precision")
	await key(KEY_C)
	await key(KEY_C)
	await get_tree().create_timer(.25).timeout
	check(world.local_landing.overhead(world) and world.camera.basis.z.dot(pad)>.999,"downward landing camera")
	check(world.camera.basis.y.dot(-ship.basis.z)>.99,"heading at twelve")
	await snap("landing-view")
	await key(KEY_N)
	check(world.local_landing.active() and ship.autopilot==ExploreShip.Mode.DESCEND,"local descent via pilot control")
	await get_tree().create_timer(.45).timeout
	await key(KEY_X)
	await get_tree().create_timer(.45).timeout
	check(not world.local_landing.active() and not ship.landed and ship.velocity.length()<.1,"cancel local approach and arrest")
	await key(KEY_N)
	check(world.local_landing.active(),"re-engage local guidance")
	if not await wait_until(func():return ship.landed,12.,"local descent lands"):
		finish()
		return
	await get_tree().create_timer(.45).timeout
	var error := pad.distance_to(relative().normalized())*world.planet.radius
	print("[PAD] target error %.3f m"%error)
	check(error<.5 and not world.local_landing.active(),"settled on pilot-selected ground")
	await key(KEY_C)
	await get_tree().create_timer(.4).timeout
	await snap("parked")
	await key(KEY_H)
	check(world.astronaut!=null and world.astronaut.inside,"leave seat")
	await hold("thrust_back",2.)
	await key(KEY_F)
	if not await wait_until(func():return world.interior.lock.deployment>.999 and world.interior.lock.aperture>.999,5.,"airlock open"):
		finish()
		return
	await hold("thrust_back",2.65)
	check(not world.astronaut.inside,"descend deployed ramp at custom site")
	await key(KEY_C)
	await get_tree().create_timer(.4).timeout
	await snap("surface")
	await hold("thrust_forward",2.65)
	await key(KEY_F)
	if world.astronaut!=null:
		await wait_until(func():return is_instance_valid(world.astronaut) and world.astronaut.inside,6.,"board through the ramp")
		await hold("thrust_forward",2.5)
		await key(KEY_F)
	check(world.astronaut==null and ship.piloted,"return to the flight deck")
	finish()
