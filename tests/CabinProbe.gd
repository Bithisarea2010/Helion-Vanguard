extends "res://tests/ExploreProbe.gd"
## Walk through the ship at orbital insertion. Inspect the true eye point,
## the engineering displays, open the aperture and return after a spacewalk.
func start() -> void:
	reparent(Game)
	var vehicle := "vanguard"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ship="): vehicle = arg.get_slice("=",1)
	Game.start_explore({"ship":vehicle,"cinematics":2})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,105.,"orbital arrival"):
		finish()
		return
	world = get_tree().current_scene
	await key(KEY_C)
	await get_tree().create_timer(.47).timeout
	if is_instance_valid(world.interior.instruments):
		check(world.interior.instruments.screens.size()==3,"all cabin monitors wired")
	await shoot("pilot")
	await key(KEY_H)
	check(world.astronaut!=null and world.astronaut.inside,"H enters the pressurized module")
	if world.astronaut == null:
		finish()
		return
	var pilot := world.astronaut
	await get_tree().create_timer(.95).timeout
	await shoot("seat")
	await hold("thrust_back",.105)
	await turn(PI*.5,-.06,"transect")
	await turn(-PI*.5,-.06,"control")
	await turn(PI,-.13,"aft")
	await turn(0.,-.13,"flight")
	await hold("thrust_back",.65)
	await turn(PI*.5,-.056,"view")
	await turn(0.,-.136,"forward")
	await hold("thrust_back",.81)
	await turn(PI*.5,-.07,"pressure")
	await turn(PI,-.15,"lock")
	await turn(0.,-.08,"cabin")
	await hold("thrust_back",.43)
	await key(KEY_F)
	if not await wait_until(func():return world.interior.lock.aperture>.98,3.,"open in orbit"):
		finish()
		return
	check(not world.interior.lock.ramp.visible,"ground ramp remains stowed in space")
	await turn(PI,-.12,"vacuum")
	await hold("thrust_forward",1.24)
	check(not pilot.inside and pilot.zero_gravity,"crosses into EVA")
	await turn(0.,-.018,"spacewalk")
	await key(KEY_C)
	await shoot("free")
	await hold("strafe_left",.7)
	await key(KEY_F)
	check(pilot.tether==world.ship,"EVA tether engaged")
	await wait_until(func():return pilot.inside,6.,"retrieval crosses the airlock")
	print("[CABIN] EVA return ",world.ship.to_local(pilot.global_position))
	check(pilot.inside,"returns from EVA")
	if not pilot.inside:
		finish()
		return
	await hold("thrust_forward",2.57)
	await key(KEY_F)
	check(world.astronaut==null,"back in pilot seat")
	finish()

func turn(yaw: float,pitch: float,tag: String) -> void:
	world.astronaut.yaw = yaw+world.ship.heading
	world.astronaut.pitch = pitch
	await get_tree().create_timer(.16).timeout
	await shoot(tag)

func shoot(tag: String) -> void:
	if DisplayServer.get_name()!="headless":
		await get_tree().create_timer(.11).timeout
		await capture(tag)
