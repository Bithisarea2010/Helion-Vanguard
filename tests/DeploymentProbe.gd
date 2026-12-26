extends "res://tests/ExploreProbe.gd"
## Deploy from a live patrol, then recall to the same planet with enemies off.
func ready_flight() -> bool:
	var s := get_tree().current_scene
	return s is ExploreWorld and s.initialized and not SceneFlow._busy

func ready_mission() -> bool:
	var s := get_tree().current_scene
	return is_instance_valid(s) and s.has_method("mission_complete") and not s._initializing and not SceneFlow._busy

func start() -> void:
	reparent(Game)
	Game.set_enemies(true)
	Game.start_explore({"ship":"raptor","destination":1,"cinematics":2,"weather":2,
		"patrol":{"earned":100,"kills":2,"battles":{"vesper":1}}})
	if not await wait_until(ready_flight,120.,"flight ready"):
		finish()
		return
	world = get_tree().current_scene
	var stored := Game.save.credits as int
	await key(KEY_ESCAPE)
	await get_tree().process_frame
	var launch := world.pause_panel.find_child("Deploy",true,false) as Button
	check(launch!=null and not launch.disabled,"launch available in flight")
	if not launch:
		finish()
		return
	launch.pressed.emit()
	if not await wait_until(ready_mission,110.,"fleet mission running"):
		finish()
		return
	var battle := get_tree().current_scene
	check(battle.mission_id==MissionDefs.ORDER[1] and battle.player.ship_id=="raptor","selected operation and ship")
	check(not get_tree().paused and Game.return_plan.destination==1,"return vector established")
	await get_tree().create_timer(1.).timeout
	await capture("deployed")
	await key(KEY_Y)
	await get_tree().process_frame
	check(get_tree().paused and Game.settings.enemies and battle._pause_panel!=null,"confirm before abandoning deployment")
	if not battle._pause_panel:
		finish()
		return
	await capture("recall")
	var recall := battle._pause_panel.find_child("RecallPeaceful",true,false) as Button
	check(recall.has_focus(),"keyboard focus on peaceful recall")
	var accept := InputEventAction.new()
	accept.action = "ui_accept"
	accept.pressed = true
	Input.parse_input_event(accept)
	await get_tree().process_frame
	accept = InputEventAction.new()
	accept.action = "ui_accept"
	accept.pressed = false
	Input.parse_input_event(accept)
	await get_tree().process_frame
	if get_tree().current_scene==battle and not battle.over:
		check(false,"keyboard recall")
		finish()
		return
	if not await wait_until(ready_flight,120.,"back in flight"):
		finish()
		return
	world = get_tree().current_scene
	await get_tree().create_timer(3.).timeout
	check(not get_tree().paused and not Game.settings.enemies and not world.patrol.wave_live,"peaceful orbit")
	check(world.planet.id=="vesper" and world.ship.ship_id=="raptor" and world.weather.state==2,"return destination, ship and conditions")
	check(Game.save.credits==stored and world.patrol.kills==2 and world.patrol.earned==100 and world.patrol.wave==1,"no free credits or lost progress")
	await capture("home")
	finish()
