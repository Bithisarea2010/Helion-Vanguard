extends "res://tests/ExploreProbe.gd"
## Inject actions at the input boundary. This exercises the active scene and the
## engine's action map. Device enumeration and calibration require a real pad.
func button(code: JoyButton) -> void:
	for down in [true,false]:
		var event := InputEventJoypadButton.new()
		event.button_index = code
		event.pressed = down
		event.device = 0
		Input.parse_input_event(event)
		await get_tree().process_frame

func axis(index: JoyAxis, amount: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = index
	event.device = 0
	event.axis_value = amount
	Input.parse_input_event(event)
	await get_tree().physics_frame

func wait_ticks(amount: int) -> void:
	for step in amount: await get_tree().physics_frame

func start() -> void:
	reparent(Game)
	Game.start_explore({"ship":"raptor","cinematics":0})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,105.,"orbital arrival"):
		finish()
		return
	world = get_tree().current_scene
	var render := DisplayServer.get_name()!="headless"
	var ship := world.ship
	var route := world.destination
	var change := InputEventKey.new()
	change.physical_keycode = KEY_Z
	Game.rebind_action("exp_route",change)
	await key(KEY_B)
	check(world.destination==route,"old key retired after remap")
	check(Game.action_hint("pursuit")!="Z","new shortcut respects a custom legacy key")
	await key(KEY_Z)
	check(world.destination!=route and Game.action_hint("exp_route")=="Z","remap reaches guidance and changes hint")
	await button(JOY_BUTTON_DPAD_DOWN)
	check(world.destination==route and Game.action_hint("exp_route")=="D-pad ↓","remap preserves alternate device")
	Game.reset_bindings()
	await key(KEY_B)
	check(world.destination!=route and Game.action_hint("exp_route")=="B","restored route key")
	world.director.skip()
	await wait_ticks(185)
	var patrol: Node = world.patrol
	check(patrol.wave_live and patrol.guns.has_target(),"pad patrol acquired")
	if patrol.guns.has_target():
		var target := patrol.guns.target as Node3D
		var first := int(patrol.guns.battery.group)
		var fire := InputEventJoypadButton.new()
		fire.button_index = JOY_BUTTON_RIGHT_SHOULDER
		fire.pressed = true
		Input.parse_input_event(fire)
		await wait_ticks(3)
		await button(JOY_BUTTON_X)
		check(patrol.guns.target!=target and ship.assist,"RB + X advances track without switching assist")
		await button(JOY_BUTTON_DPAD_UP)
		check(patrol.guns.battery.group!=first and world.port.leg==MeridianPort.Leg.IDLE,"RB + Up switches guns without docking")
		await button(JOY_BUTTON_LEFT_SHOULDER)
		check(not world.navigator.active,"missile chord cannot start transfer")
		var gear := ship.gear_down
		await button(JOY_BUTTON_B)
		check(patrol.guns.flares.size()==3 and gear==ship.gear_down,"countermeasure chord preserves gear")
		fire = InputEventJoypadButton.new()
		fire.button_index = JOY_BUTTON_RIGHT_SHOULDER
		fire.pressed = false
		Input.parse_input_event(fire)
		await wait_ticks(3)
		check(patrol.guns.shots>0 and ship.piloted,"RB fires during patrol")
	Game.set_enemies(false)
	await button(JOY_BUTTON_START)
	check(get_tree().paused and world.pause_panel!=null,"Start opens guide")
	if render: await capture("pad-guide")
	await button(JOY_BUTTON_START)
	check(not get_tree().paused,"Start resumes")
	await key(KEY_TAB)
	check(get_tree().paused,"Tab opens journal")
	await key(KEY_TAB)
	check(not get_tree().paused,"Tab closes journal")
	await button(JOY_BUTTON_DPAD_UP)
	check(world.port.leg!=MeridianPort.Leg.IDLE,"D-pad up begins approach")
	await button(JOY_BUTTON_LEFT_STICK)
	await wait_ticks(4)
	check(world.port.leg==MeridianPort.Leg.IDLE,"left click cancels docking")
	await button(JOY_BUTTON_LEFT_SHOULDER)
	check(world.navigator.active,"LB selects transfer in flight")
	await button(JOY_BUTTON_LEFT_STICK)
	await wait_ticks(5)
	check(not world.navigator.active,"left click cancels transfer")
	await button(JOY_BUTTON_BACK)
	check(world.camera_mode==1,"Back enters cockpit")
	await button(JOY_BUTTON_RIGHT_STICK)
	check(world.survey_camera.subject==SurveyCamera.Subject.SHIP,"right click selects airframe")
	var heading := ship.heading
	var optic := world.survey_camera
	var start_zoom := optic.lens
	var start_bearing := optic.azimuth
	var start_radius := optic.range_m
	await axis(JOY_AXIS_LEFT_Y,.78)
	await axis(JOY_AXIS_TRIGGER_RIGHT,1.)
	await axis(JOY_AXIS_RIGHT_X,.86)
	await wait_ticks(19)
	await axis(JOY_AXIS_LEFT_Y,0.)
	await axis(JOY_AXIS_TRIGGER_RIGHT,0.)
	await axis(JOY_AXIS_RIGHT_X,0.)
	check(absf(heading-ship.heading)<.01,"lens controls cannot steer craft")
	check(optic.lens<start_zoom and optic.azimuth<start_bearing and optic.range_m>start_radius,"sticks and triggers compose shot")
	await button(JOY_BUTTON_X)
	check(not optic.blur and ship.assist,"focus independent of assist")
	if render: await capture("pad-camera")
	await button(JOY_BUTTON_B)
	check(not optic.active(),"B closes camera")
	await button(JOY_BUTTON_Y)
	check(ship.autopilot==ExploreShip.Mode.DESCEND,"Y commands landing")
	if not await wait_until(func():return ship.landed,98.,"guided touchdown"):
		finish()
		return
	await button(JOY_BUTTON_RIGHT_SHOULDER)
	if not is_instance_valid(world.astronaut):
		check(false,"right shoulder exits seat")
		finish()
		return
	var pilot := world.astronaut
	check(pilot.inside and Game.pad_active,"right shoulder enters cabin")
	await axis(JOY_AXIS_RIGHT_X,.8)
	await wait_ticks(10)
	await axis(JOY_AXIS_RIGHT_X,0.)
	check(absf(pilot.yaw)>.14,"right stick controls helmet")
	await axis(JOY_AXIS_RIGHT_X,-.8)
	await wait_ticks(10)
	await axis(JOY_AXIS_RIGHT_X,0.)
	await axis(JOY_AXIS_LEFT_Y,1.)
	await wait_ticks(118)
	await axis(JOY_AXIS_LEFT_Y,0.)
	await button(JOY_BUTTON_RIGHT_SHOULDER)
	check(world.interior.open,"left stick walk and contextual hatch")
	await wait_ticks(54)
	await axis(JOY_AXIS_LEFT_Y,1.)
	await wait_ticks(149)
	await axis(JOY_AXIS_LEFT_Y,0.)
	check(not pilot.inside,"physical ramp egress")
	await button(JOY_BUTTON_X)
	check(world.mission.scanned,"X scans on foot")
	await button(JOY_BUTTON_B)
	check(pilot.flashlight.visible,"B turns on suit light")
	await button(JOY_BUTTON_Y)
	check(get_tree().paused and ship.landed,"Y reads journal on foot")
	await button(JOY_BUTTON_B)
	check(not get_tree().paused,"B closes journal")
	if render:
		await button(JOY_BUTTON_LEFT_SHOULDER)
		await wait_ticks(12)
		check(world.mission.photographed,"LB records surface photo")
		await capture("pad-walk")
	await button(JOY_BUTTON_RIGHT_STICK)
	check(optic.subject==SurveyCamera.Subject.PILOT,"right click selects pilot")
	var eye := pilot.yaw
	var point := pilot.global_position
	await axis(JOY_AXIS_RIGHT_X,1.)
	await axis(JOY_AXIS_LEFT_Y,-1.)
	await wait_ticks(30)
	await axis(JOY_AXIS_RIGHT_X,0.)
	await axis(JOY_AXIS_LEFT_Y,0.)
	check(absf(pilot.yaw-eye)<.01 and pilot.global_position.distance_to(point)<.12,"lens does not walk or turn pilot")
	await button(JOY_BUTTON_START)
	check(not optic.active() and not get_tree().paused,"Start closes lens first")
	finish()
