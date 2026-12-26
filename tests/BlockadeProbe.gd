extends "res://tests/ExploreProbe.gd"
## Start with two earlier patrols complete. Toggle the blockade twice, then
## clear all its targets with live gunnery. Never bypass hostile HP or player HP.
func frames(ticks: int) -> void:
	for i in ticks: await get_tree().physics_frame

func snap(label: String) -> void:
	if DisplayServer.get_name()!="headless":
		await get_tree().process_frame
		await capture(label)

func start() -> void:
	reparent(Game)
	get_tree().create_timer(230.,true,false,true).timeout.connect(func():
		check(false,"blockade timeout")
		finish())
	var warden := "--warden" in OS.get_cmdline_user_args()
	var id := "vesper" if warden else "elysian"
	var expected := "warden" if warden else "kraken"
	var memory := {"kills":5,"earned":300,"battles":{}}
	memory.battles[id] = 2
	Game.set_enemies(true)
	Game.start_explore({"ship":"vanguard","cinematics":2,"destination":1 if warden else 0,"patrol":memory})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,110.,"orbital arrival"):
		finish()
		return
	world = get_tree().current_scene
	var patrol: Node = world.patrol
	var guns: Node = patrol.guns
	var ship := world.ship
	var initial := Game.save.credits as int
	await frames(175)
	check(patrol.wave==2 and patrol.wave_live and guns.capital_live(),"third patrol fields a capital")
	if not guns.capital_live():
		finish()
		return
	check(guns.flagship.cap_id==expected and patrol.contact_count()==3,"correct flagship and two escorts")
	check(guns.flagship.turrets.size()>=2 and guns.flagship.subsystems.size()>0,"turrets and systems live")
	check(ship.get_collision_mask_value(3),"deck collision active")
	await snap("interdiction")
	var seen := {}
	for i in guns.hostile_targets().size():
		await key(KEY_R)
		if guns.target is Turret: seen.turret = true
		elif guns.target is Subsystem: seen.system = true
		elif guns.target is CapitalShip: seen.hull = true
		else: seen.fighter = true
	check(seen.size()==4,"cycle through emplacements, hull and fighters")
	await key(KEY_Y)
	await frames(6)
	check(not guns.capital_live() and patrol.contact_count()==0 and not ship.get_collision_mask_value(3),"cease fire clears capital and its collision")
	check(Game.save.credits==initial and patrol.wave==2 and patrol.kills==5,"previous clears retained without a bounty")
	await key(KEY_Y)
	await frames(96)
	check(guns.capital_live() and guns.has_target(),"formation redeployed")
	Input.action_press("pursuit")
	Input.action_press("fire_primary")
	var engaged := false
	var fired := 0
	var breached := false
	var salvos := 0
	for i in 3350:
		if patrol.wave!=2: break
		if guns.capital_live():
			for turret in guns.flagship.turrets:
				fired = maxi(fired,turret._burst)
			if not engaged and guns.has_target() and guns.target is CapitalShip:
				engaged = true
				await snap("flagship")
			if not breached and guns.flagship.hull_frac()<.65:
				breached = true
				await snap("under-fire")
		if guns.lock>=1. and guns.reload_time<=0. and salvos<5:
			if guns.release_salvo(): salvos+=1
		await get_tree().physics_frame
	Input.action_release("pursuit")
	Input.action_release("fire_primary")
	print("[BLOCKADE] ",id," wave=",patrol.wave," kills=",patrol.kills," salvos=",salvos," shots=",guns.shots," turret=",fired," remaining=",patrol.hull," shields=",patrol.shield)
	check(fired>0,"active deck batteries")
	check(breached and engaged,"pursuit transfers to armoured hull")
	check(patrol.kills==8 and patrol.wave==3 and patrol.earned==600 and Game.save.credits==initial+300,"orbit secured, one payment")
	await frames(61)
	await snap("detonation")
	await frames(125)
	check(not ship.get_collision_mask_value(3) and not guns.has_target() and patrol.contact_count()==0,"hull and turrets retired after breakup")
	await key(KEY_Y)
	await key(KEY_Y)
	await frames(130)
	check(not guns.capital_live() and not patrol.wave_live and Game.save.credits==initial+300,"no duplicate reward or respawn")
	finish()
