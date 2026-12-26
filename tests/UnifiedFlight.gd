extends "res://tests/ExploreProbe.gd"
## Change the rules from real controls mid-sortie, aim and fire the normal
## weapons, then descend with the same ship in the same scene.
var render := false
var sim_only := false

func frames(n: int) -> void:
	for i in n: await get_tree().physics_frame

func snap(label: String) -> void:
	if not render: return
	await get_tree().process_frame
	await capture(label)

func click(code: int) -> void:
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = code
		event.pressed = down
		Input.parse_input_event(event)
		await get_tree().process_frame

func start() -> void:
	reparent(Game)
	render = DisplayServer.get_name()!="headless"
	sim_only = "--short" in OS.get_cmdline_user_args()
	get_tree().create_timer(230.,true,false,true).timeout.connect(func():
		check(false,"unified test timeout")
		finish())
	Game.set_enemies(false)
	Game.start_explore({"ship":"vanguard","cinematics":2,"destination":0})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,120.,"flight ready"):
		finish()
		return
	world = get_tree().current_scene
	var original_id := world.get_instance_id()
	var patrol: Node = world.patrol
	var ship := world.ship
	var guns: Node = patrol.guns
	await frames(180)
	check(not Game.settings.enemies and patrol.wing.targets().is_empty(),"peaceful start suppresses formation")
	var p := ship.global_position
	await key(KEY_Y)
	check(Game.settings.enemies and p.distance_to(ship.global_position)<1.,"hot toggle preserves position")
	await frames(83)
	check(patrol.wave_live and patrol.wing.targets().size()==2,"first wave in orbit")
	check(guns.has_target() and guns.hostile_targets().size()==2,"weapon receivers ready")
	if not guns.has_target():
		finish()
		return
	var before: Node = guns.target
	await key(KEY_R)
	check(before!=guns.target,"cycle target in air")
	await key(KEY_R)
	await key(KEY_F)
	check(guns.battery.group==1,"switch to second gun")
	await key(KEY_F)
	check(guns.battery.group==2,"link gun groups")
	await key(KEY_F)
	await snap("intercept")
	await frames(145)
	await snap("crossing")
	await key(KEY_1)
	check(guns.flares.size()==3 and guns.decoys==guns.specification.cm_count-1,"flare salvo consumes one cartridge")
	var stored := Game.save.credits as int
	await key(KEY_ESCAPE)
	await get_tree().process_frame
	check(get_tree().paused and world.pause_panel!=null,"pause for rules")
	if world.pause_panel==null:
		finish()
		return
	var button := world.pause_panel.find_child("Enemies",true,false) as Button
	var deploy := world.pause_panel.find_child("Deploy",true,false) as Button
	var rect := get_viewport().get_visible_rect().grow(1.)
	check(rect.encloses(world.pause_panel.get_global_rect()),"pause fits frame")
	await snap("orders")
	check(button!=null and button.button_pressed and deploy and not deploy.disabled,"pause menu mirrors armed preference")
	button.button_pressed = false
	button.pressed.emit()
	check(not Game.settings.enemies and deploy.disabled,"peace disables deployments")
	check(patrol.wing.targets().is_empty() and not guns.has_target() and patrol.wing._shots.is_empty() and guns.flares.is_empty(),"live cease-fire retires flight and shots")
	check(Game.save.credits==stored and patrol.wave==0,"switch awards no kills or bounty")
	await snap("peace")
	await key(KEY_ESCAPE)
	await frames(12)
	check(not get_tree().paused and world.ship==ship,"resume uninterrupted")
	var reserve: Vector2 = patrol.shield
	await frames(180)
	check(patrol.wing.targets().is_empty() and patrol.shield.x>=reserve.x and patrol.shield.y>=reserve.y,"no hidden damage or respawn")
	await key(KEY_Y)
	await frames(83)
	check(guns.has_target() and patrol.wave_live,"re-enable without scene change")
	Input.action_press("pursuit")
	await frames(80)
	check(guns.lock>=.99,"heat seeker lock")
	await snap("lock")
	await click(MOUSE_BUTTON_RIGHT)
	check(guns.salvos==1,"right mouse launches a real missile")
	Input.action_press("fire_primary")
	await frames(18)
	await snap("guns")
	await key(KEY_C)
	await frames(16)
	await snap("canopy")
	await key(KEY_C)
	await key(KEY_C)
	for i in 840:
		if patrol.wave>=1: break
		await get_tree().physics_frame
	Input.action_release("fire_primary")
	Input.action_release("pursuit")
	await frames(5)
	print("[PATROL] kills=%d shots=%d missiles=%d credits=%d wave=%d"%[patrol.kills,guns.shots,guns.salvos,patrol.earned,patrol.wave])
	check(guns.shots>0,"gun pressure and heat")
	check(patrol.kills>0,"weapon damage destroys a real moving target")
	check(patrol.wave==1 and patrol.earned==100 and Game.save.credits==stored+100,"clearance paid once")
	await snap("cleared")
	await frames(234)
	check(not patrol.wing._effects.fading() and patrol.wing._shots.is_empty(),"last combat debris and shots expire before next pass")
	if sim_only:
		finish()
		return
	await key(KEY_Y)
	await key(KEY_Y)
	await frames(99)
	check(patrol.wave_live and patrol.wave==1 and patrol.wing.targets().size()==3,"next patrol has three contacts")
	await key(KEY_N)
	check(ship.autopilot==ExploreShip.Mode.DESCEND,"from combat into descent")
	var patrol_in_air := false
	var seen_rebases := world.frame.rebase_count
	for step in 3400:
		if ship.landed: break
		if not patrol_in_air and world.altitude<world.planet.atmosphere_height-500.:
			patrol_in_air = patrol.wave_live and not patrol.wing.targets().is_empty()
			await snap("atmosphere")
		await get_tree().physics_frame
	check(patrol_in_air and world.frame.rebase_count>seen_rebases,"wing followed across atmosphere and frame shifts")
	check(ship.landed and not patrol.wave_live and patrol.wing.targets().is_empty(),"safe landing clears raiders")
	check(guns.missiles==guns.specification.missile_cap and patrol.hull==guns.specification.hull,"landed service")
	check(world.get_instance_id()==original_id and world.ship==ship,"continuous combat-to-planet ship")
	await frames(45)
	await snap("touchdown")
	await key(KEY_H)
	check(world.astronaut!=null,"leave the seat after combat")
	await key(KEY_Y)
	await key(KEY_Y)
	await frames(24)
	check(patrol.wing.targets().is_empty() and world.astronaut!=null,"cabin protected")
	await snap("cabin")
	finish()
