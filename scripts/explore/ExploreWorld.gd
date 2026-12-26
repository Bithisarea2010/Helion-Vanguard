class_name ExploreWorld
extends Node3D
## Single continuous world. All coordinates here are metres relative to frame.origin.
const WORLDS: Array[PlanetDefinition] = [
	preload("res://data/explore/elysian.tres"), preload("res://data/explore/vesper.tres"),
	preload("res://data/explore/selene.tres")]
const CENTERS := [Vector3.ZERO, Vector3(-210000,63000,-135000), Vector3(78000,80000,-123000)]
var frame := OriginFrame.new()
var bodies: Array[ExpeditionBody] = []
var roots: Array[Node3D] = []
var active_body: ExpeditionBody
var planet: PlanetDefinition
var sampler: PlanetSampler
var terrain: TerrainStreamer
var vegetation: VegetationStreamer
var ship: ExploreShip
var director := CinematicDirector.new()
var local_landing := preload("res://scripts/explore/LocalLanding.gd").new()
var _camera_fov := 58.
var _follow_roll := 0.
var _boom_lag := Vector3.ZERO
var _framing := Vector3.ZERO
var survey_camera := SurveyCamera.new()
var navigator := TransferNavigator.new()
var destination := 1
var mission: SurveyMission
var port: MeridianPort
var journal: ExplorationJournal
var soundscape: ExploreAudio
var weather: WeatherSystem
var optics := CanopyOptics.new()
var effects: FlightEffects
var interior: ShipInterior
var astronaut: AstronautController
var camera: Camera3D
var lighting: ExpeditionLighting
var environment: Environment
var survey_direction: Vector3
var initialized := false
var camera_mode := 0
var time_of_day := 0.045
var hud: ExpeditionHUD
var patrol: Node
var pause_panel: Control
var _scroll: ScrollContainer
var elapsed := 0.0
var altitude := 0.0
var clearance := 0.0
var biome_name := ""
var message := ""
var notification_timer := 0.0
var look_offset := Vector2.ZERO
var _freelook := false
var _head_deflection := Vector3.ZERO
var _seat_velocity := Vector3.ZERO
var _bench_frames := PackedFloat64Array()
var _bench_clock := 0.0
var _bench_previous := 0
var _quit_after := 0.0
var _recorder := FlightRecorder.new()

func _ready() -> void:
	add_to_group("expeditions")
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.apply_video_settings()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var selected := clampi(int(Game.explore_options.get("destination",0)),0,WORLDS.size()-1)
	time_of_day = float(Game.explore_options.time_of_day)
	director.mode = int(Game.explore_options.cinematics)
	planet = WORLDS[selected]
	var start := planet.arrival_direction() * (planet.radius + planet.orbit_height())
	frame.origin = frame.to_world(CENTERS[selected] + start)
	lighting = ExpeditionLighting.new()
	add_child(lighting)
	environment = lighting.environment
	journal = ExplorationJournal.new(not Game._hermetic)
	for i in WORLDS.size():
		var body := ExpeditionBody.new()
		add_child(body)
		roots.append(body)
		bodies.append(body)
		var center: Vector3 = CENTERS[i]
		body.position = frame.to_local(PackedFloat64Array([center.x,center.y,center.z]))
		body.setup(WORLDS[i], lighting.cloud_field)
		body.port = MeridianPort.new()
		body.add_child(body.port)
		body.port.attach(body)
		body.mission = SurveyMission.new()
		body.add_child(body.mission)
		body.mission.setup(self, body, journal)
	_select_body(bodies[selected])
	destination = (selected + 1) % bodies.size()
	ship = ExploreShip.new()
	ship.name = "ExpeditionShip"
	add_child(ship)
	ship.setup(str(Game.explore_options.ship))
	# Let physics build the suit contact surface under the loading curtain.
	# Until the pilot walks out, the skin stays on an inactive layer.
	ship.contact.disembark(ship)
	ship.contact.embark()
	roots.append(ship)
	interior = ShipInterior.new()
	ship.add_child(interior)
	interior.visible = false
	ship.pitch = -.48
	ship.basis = PlanetDefinition.tangent_frame(planet.arrival_direction()) * Basis(Vector3.RIGHT, ship.pitch)
	camera = Camera3D.new()
	camera.name = "ExpeditionCamera"
	add_child(camera)
	camera.near = 0.10
	camera.far = 550000.0
	camera.fov = 62.0
	camera.make_current()
	camera.add_child(optics)
	weather = WeatherSystem.new()
	add_child(weather)
	weather.set_weather(int(Game.explore_options.weather))
	weather.values = WeatherSystem.PROFILES[weather.state]
	effects = FlightEffects.new()
	ship.add_child(effects)
	soundscape = ExploreAudio.new()
	add_child(soundscape)
	patrol = preload("res://scripts/patrol/FlightPatrol.gd").new()
	patrol.name = "Patrol"
	add_child(patrol)
	patrol.setup(self)
	_build_hud()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quitafter="): _quit_after = float(arg.get_slice("=",1))
	_recorder.configure(_quit_after)
	SceneFlow.report(0.4,"ORBITAL REFERENCE FRAME","Plotting Elysian, Vesper and Selene")
	_read_instruments()
	_update_camera(0.0)
	_update_light(0.0)
	# Keep the loading curtain up until every face is covered and our view
	# has the first LOD pass. The worker pool may finish in arbitrary order.
	var deadline := Time.get_ticks_msec() + 8000
	while true:
		_stream(0.10)
		var covered := bodies.all(func(b: ExpeditionBody): return b.terrain.ready_roots)
		if covered and (terrain.jobs.is_empty() or Time.get_ticks_msec() > deadline): break
		await get_tree().process_frame
	SceneFlow.report(0.95,"EXPEDITION READY","Surface telemetry online")
	mission.tick()
	_update_hud()
	director.trigger("Planet reveal")
	director.apply(.01,self)
	await SceneFlow.finish()
	initialized = true
	if Game.explore_options.get("autodescent",false):
		ship.set_guidance(ExploreShip.Mode.DESCEND)
	_bench_previous = Time.get_ticks_usec()
	print("[EXPLORE] ready ship=%s body=%s radius=%.0f renderer=%s preset=%d scale=%.2f startup_ms=%d" % [ship.ship_id,planet.id,planet.radius,RenderingServer.get_current_rendering_method(),Game.settings.preset,get_viewport().scaling_3d_scale,Time.get_ticks_msec()])

func _select_body(body: ExpeditionBody) -> void:
	active_body = body
	planet = body.definition
	terrain = body.terrain
	vegetation = body.vegetation
	sampler = body.sampler
	mission = body.mission
	port = body.port
	survey_direction = planet.survey_direction.normalized()
	survey_camera.stop(self)
	director.seen.clear()
	director.skip()
	if initialized: notify("Entered the vicinity of " + planet.display_name.capitalize())

func _stream(dt: float) -> void:
	var focus := astronaut.global_position if astronaut != null else ship.position
	for body in bodies:
		body.stream(focus, dt, body == active_body)

func _physics_process(dt: float) -> void:
	if not initialized or get_tree().paused: return
	if navigator.steer(ship):
		_select_body(bodies[navigator.target])
		notify("Orbit established · " + planet.display_name.capitalize())
		destination = (navigator.target + 1) % bodies.size()
		director.trigger("Planet reveal")
	var best := ship.position.distance_to(active_body.position) - planet.radius
	if best > planet.orbit_height() + 2000.0:
		for body in bodies:
			var separation := ship.position.distance_to(body.position) - body.definition.radius
			if separation < best - 1500.0:
				_select_body(body)
				best = separation
	var relative := ship.position - active_body.position
	var airborne := not ship.landed
	var previous := ship.global_position
	port.steer(ship)
	ship.camera_control = survey_camera.active()
	patrol.steer(dt)
	var initial_velocity := ship.velocity
	var destination_dir := local_landing.track(self,dt)
	ship.simulate(dt,planet,sampler,relative,destination_dir,weather.wind)
	_seat_response(ship.velocity-initial_velocity,dt)
	if port.contact(ship,previous):
		notify("Meridian   /   Pad 14 secured   ·   "+Game.action_hint("exp_leave")+" to leave seat")
	elif airborne and ship.landed and not ship.berthed: mission.register_landing()
	var shift := Vector3.ZERO
	if astronaut != null:
		var radial := astronaut.global_position - active_body.position
		var up := radial.normalized()
		var height := radial.length() - planet.radius
		astronaut.magnetic_boots = ship.berthed and not astronaut.inside and port.on_deck(astronaut.global_position)
		var deck := astronaut.inside or astronaut.magnetic_boots
		astronaut.camera_control = survey_camera.active()
		astronaut.simulate(dt,ship.basis.y if deck else up,
			9.81 if deck else planet.gravity_at(height),height,sampler.height(up),planet,active_body.waterline(radial))
		var exit_z := 6.5 if ship.landed else 5.86
		if astronaut.inside and interior.open and astronaut.position.z>exit_z and astronaut.velocity.dot(ship.basis.z)>.2:
			if not ship.landed: astronaut.velocity = astronaut.velocity.slide(ship.basis.y)
			astronaut.reparent(self,true)
			astronaut.inside = false
			roots.append(astronaut)
			director.trigger("First step")
		elif not astronaut.inside and interior.open:
			var local := ship.to_local(astronaut.global_position)
			if local.z<5.73 and local.z>4.5 and absf(local.x)<.904 and local.y>-1.125 and local.y<-.34:
				_come_aboard()
		shift = frame.rebase(ship if astronaut.inside else astronaut, roots)
	else:
		shift = frame.rebase(ship, roots)
	patrol.tick(dt,shift)

func _read_instruments() -> void:
	var relative := ship.position - active_body.position
	var up := relative.normalized()
	altitude = relative.length() - planet.radius
	clearance = altitude - planet.ground_at(sampler,up)
	if astronaut != null and not astronaut.inside:
		up = (astronaut.global_position - active_body.position).normalized()
	biome_name = "Meridian" if ship.berthed else sampler.biome(up,sampler.height(up))

func _update_light(dt: float) -> void:
	var eye := camera.position - active_body.position
	var cabin := (astronaut != null and astronaut.inside) or (astronaut == null and camera_mode == 1 and not survey_camera.active())
	weather.tick(dt,self,eye,cabin)
	lighting.tick(camera,active_body,time_of_day,weather)
	optics.tick(dt,self)
	for body in bodies:
		body.illuminate(camera,lighting,weather,body == active_body)
		if body==active_body: body.disturb(dt,eye,astronaut,ship)
		body.port.animate(elapsed,dt,camera.global_position,body == active_body)

func _process(dt: float) -> void:
	if is_instance_valid(_scroll) and _scroll.visible:
		var amount := Input.get_axis("move_up","move_down") if Game.pad_active else float(Input.is_physical_key_pressed(KEY_PAGEDOWN))-float(Input.is_physical_key_pressed(KEY_PAGEUP))
		if absf(amount)>.01: _scroll.scroll_vertical += roundi(amount*dt*700.)
	if not initialized or get_tree().paused: return
	elapsed += dt
	notification_timer = maxf(0., notification_timer - dt)
	_stream(dt)
	_read_instruments()
	time_of_day = fposmod(time_of_day + dt / planet.rotation_period,1.)
	effects.tick(ship,clearance,biome_name)
	_update_camera(dt)
	if not survey_camera.active() and astronaut == null and camera_mode == 0 and not _freelook and (ship.autopilot == ExploreShip.Mode.DESCEND or (ship.landed and not ship.berthed)):
		if ship.flight.heating > 0.12: director.trigger("Atmosphere entry")
		if altitude < 2400 and not planet.is_moon: director.trigger("Cloud penetration")
		if clearance < 1000: director.trigger("Surface reveal")
		if ship.landed: director.trigger("Landing")
	director.apply(dt,self)
	# Advance the flock before resolving the subject, so even a frame with
	# a slow disk capture has the correct shutter pose.
	if active_body.colony:
		var eye := camera.position-active_body.position
		active_body.colony.tick(dt,eye,lighting.day,weather.wind,weather.values.y,ship.position-active_body.position)
		var boots := astronaut.global_position-active_body.position if astronaut!=null and not astronaut.inside else Vector3.ZERO
		active_body.reef.tick(dt,eye,boots,lighting.day)
		active_body.garden.tick(dt,eye,weather.clock,lighting.sunlight)
	survey_camera.tick(dt,self)
	_update_light(dt)
	soundscape.tick(dt,self)
	mission.tick(dt)
	_update_hud()
	if _recorder.enabled:
		_recorder.sample(self)
		_benchmark()
	if _quit_after > 0 and elapsed > _quit_after:
		initialized = false
		var status := _recorder.result(self)
		await Game.finish_benchmark()
		get_tree().quit(status)

## Closed form for a critically damped pilot restraint. The input is a
## change in velocity, not position, so moving the origin adds no force.
func _seat_response(change: Vector3, dt: float) -> void:
	var local := ship.basis.inverse()*change/maxf(.001,dt)
	var target := -local.limit_length(78.)*Vector3(.00052,.00043,.00083)
	var frequency := 13.5
	var decay := exp(-frequency*dt)
	var x := _head_deflection-target
	var step := (_seat_velocity+x*frequency)*dt
	_head_deflection = target+(x+step)*decay
	_seat_velocity = (_seat_velocity-step*frequency)*decay

func _update_camera(dt: float) -> void:
	if not _freelook: look_offset = look_offset.lerp(Vector2.ZERO,1. - exp(-dt * 6.))
	camera.near = .05 if astronaut != null else .10
	if astronaut != null:
		camera.fov = 70.0
		camera.global_transform = astronaut.camera_transform()
		ship.model.visible = not astronaut.inside
		interior.visible = astronaut.inside or interior.open
		return
	var up := (ship.position - active_body.position).normalized()
	var motion := float(Game.settings.camera_shake)*(1.-.91*float(Game.settings.get("reduced_motion",false)))
	var sway := _head_deflection * motion
	var view := Basis(Vector3.UP, look_offset.x) * Basis(Vector3.RIGHT, look_offset.y)
	ship.model.visible = camera_mode != 1
	interior.visible = camera_mode == 1 or interior.open
	if camera_mode == 1:
		_framing = Vector3.ZERO
		camera.fov = 68.0
		var cushion := Basis(Vector3.RIGHT,sway.z*.23) * Basis(Vector3.BACK,-sway.x*.34)
		camera.transform = ship.transform * Transform3D(cushion*view,FlightDeck.EYE+sway)
	else:
		# Follow the nose, but keep the horizon readable through a bank. The
		# camera spring is stored in hull space, independent of world rebases.
		var assisted := ship.assist and ship.autopilot==ExploreShip.Mode.MANUAL and not ship.landed
		var reduce: bool = Game.settings.reduced_motion
		var cancel_roll := -ship.bank*(.98 if reduce else .76) if assisted else 0.
		_follow_roll = lerp_angle(_follow_roll,cancel_roll,1.-exp(-dt*28.))
		var rear := ship.basis * Basis(Vector3.BACK,_follow_roll) * view
		var orbital := smoothstep(1800.,planet.orbit_height(),altitude) if not navigator.active else 0.
		var berth := ship.berthed or ship.autopilot == ExploreShip.Mode.BERTH
		if berth:
			# Keep the arrival ring framed during alignment, then look down
			# onto the pad as the gear settles on its reference point.
			orbital = .58*(1.-smoothstep(44.,176.,port.standoff(ship)))
		var gap := clampf(float(Game.settings.cam_distance),.72,1.5)
		var boom := lerpf(28.,24.,orbital) * gap
		var flight := not berth and not ship.landed and ship.autopilot==ExploreShip.Mode.MANUAL
		var high_rise := lerpf(15.,6.4,clampf((-ship.pitch-.15)*3.,0.,1.))
		var elevation := lerpf(5.5,high_rise,orbital)*gap
		var tilt := lerpf(-.048,-.46+clampf(-ship.pitch-.15,0.,.39),orbital)
		if flight:
			# Keep the boresight in the same part of the screen through a
			# pitch change. Previously nose-up moved it almost off screen.
			var swoop := smoothstep(25.,370.,ship.velocity.length())
			boom = (26.5+swoop*2.6*motion)*gap
			tilt = lerpf(-.111,-.061,ship.handling.approach)
			elevation = tan(.182-tilt)*boom
		# Ease changes to the chase rig on takeoff and guidance handoffs.
		# Do this in local space so steering and origin shifts have no lag.
		var framing := Vector3(boom,elevation,tilt)
		var snap := dt<=0. or _framing.is_zero_approx()
		_framing = framing if snap else _framing.lerp(framing,1.-exp(-dt*8.))
		boom = _framing.x
		elevation = _framing.y
		tilt = _framing.z
		var slip := Vector3.ZERO
		if flight and not reduce and not _freelook:
			var body_velocity := rear.transposed()*ship.velocity
			slip = (Vector3(-body_velocity.x,-body_velocity.y,0.)*.006).limit_length(.68)*motion
		_boom_lag = _boom_lag.lerp(slip,1.-exp(-dt*7.8))
		var target := ship.position+rear*(sway*8.2+_boom_lag+Vector3(0.,elevation,boom))
		var overhead := local_landing.overhead(self)
		if overhead:
			target = ship.position+up*maxf(39.,gap*39.)
		elif camera_mode == 2:
			target = ship.position + rear.z * 26.0 + rear.x * 30.0 + up * 15.0
		var nominal := target
		var offset := target - active_body.position
		var floor_height := planet.radius + planet.ground_at(sampler,offset.normalized()) + 1.15
		if offset.length() < floor_height:
			target = active_body.position + offset.normalized() * floor_height
		camera.position = target
		var dynamic_fov := 0. if reduce else float(Game.settings.fov_motion)
		var lens := 54.+smoothstep(200.,1700.,ship.velocity.length())*8.*dynamic_fov
		if flight: lens = 58.+smoothstep(45.,540.,ship.velocity.length())*10.*dynamic_fov
		_camera_fov = lerpf(_camera_fov,lens,1.-exp(-dt*6.4)) if dt>0. else lens
		camera.fov = _camera_fov
		if camera_mode == 0:
			camera.basis = rear * Basis(Vector3.RIGHT,tilt)
			if not target.is_equal_approx(nominal):
				# The boom has risen to clear a hill. Pitch back down to keep
				# the craft in frame instead of staring above the ridge.
				var dir := (nominal-camera.basis.z*boom-target).normalized()
				if absf(dir.dot(rear.y))<.995: camera.basis = Basis.looking_at(dir,rear.y)
		elif overhead:
			# Put the projected nose at twelve o'clock. The navigation
			# heading stays defined even when the nose points vertically.
			var level := PlanetDefinition.tangent_frame(up)*Basis(Vector3.UP,ship.heading)
			camera.basis = Basis(level.x,-level.z,up)
		else:
			var to_ship := (ship.position-target).normalized()
			camera.look_at(ship.position,up if absf(to_ship.dot(up))<.998 else rear.x)
	if effects != null and effects.stress > 0.01:
		var amplitude := effects.stress * (.028 if camera_mode == 1 else .115) * motion
		var buffet := .65*sin(elapsed*37.)+.28*sin(elapsed*48.7)+.21*cos(elapsed*21.)
		camera.position += (camera.basis.x*buffet+up*(cos(elapsed*29.)*.48+sin(elapsed*43.)*.23))*amplitude

func notify(text: String, seconds := 3.2) -> void:
	message = text
	notification_timer = seconds

func _berth() -> void:
	if navigator.active or port.leg!=MeridianPort.Leg.IDLE: return
	var departure := ship.berthed
	var error := port.engage(ship)
	if not error.is_empty():
		notify(error)
		return
	notify("Departing Meridian" if departure else "Meridian   /   Approach cleared for pad 14")
	AudioMgr.play_ui("hv_resupply",-14.)

func _transfer() -> void:
	if navigator.active: return
	if port.leg!=MeridianPort.Leg.IDLE or ship.berthed:
		notify("Depart Meridian before transferring")
		return
	if not navigator.plot(bodies,ship,destination):
		notify("Launch to orbit before transferring")
		return
	notify("Transfer burn to " + bodies[destination].definition.display_name.capitalize())

func _input(event: InputEvent) -> void:
	if pause_panel and (_pressed(event,"exp_journal") or (event is InputEventJoypadButton and event.button_index==JOY_BUTTON_B and event.pressed)):
		_toggle_pause()
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if not initialized: return
	if event.is_action_pressed("pause"):
		if survey_camera.active() and not get_tree().paused: survey_camera.stop(self)
		else: _toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if get_tree().paused: return
	# Movement axes stream every frame. Edge commands only trigger once
	# on an axis crossing the configured dead zone.
	var pad := event is InputEventJoypadButton or event is InputEventJoypadMotion
	var foot := astronaut!=null
	if _pressed(event,"toggle_enemies"):
		Game.set_enemies(not Game.settings.enemies)
		get_viewport().set_input_as_handled()
		return
	if _pressed(event,"exp_instruments"):
		hud.instruments_off = not hud.instruments_off
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode==KEY_F1:
		_toggle_pause()
		return
	if (foot or not pad) and _pressed(event,"exp_journal"):
		_show_database()
		return
	var follow := (foot or not pad or survey_camera.active()) and _pressed(event,"exp_follow")
	if _pressed(event,"exp_lens") or follow:
		_freelook = false
		survey_camera.toggle(self,follow)
		return
	if survey_camera.input(event,self): return
	if not foot and patrol.action(event,pad):
		get_viewport().set_input_as_handled()
		return
	if not foot and event.is_action("look_around"):
		_freelook = event.is_pressed()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _freelook else Input.MOUSE_MODE_VISIBLE
		director.skip()
		return
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			if foot: astronaut.mouse_look(event.relative)
			elif _freelook:
				var limit := Vector2(.92,.56) if camera_mode==1 else Vector2(PI,1.25)
				look_offset = (look_offset - event.relative*.0035*float(Game.settings.mouse_sens)).clamp(-limit,limit)
		return
	if not event.is_pressed() or event.is_echo(): return
	if event is InputEventJoypadMotion and absf(event.axis_value)<.25: return
	director.skip()
	if _pressed(event,"camera_cycle"):
		if foot: astronaut.third_person = not astronaut.third_person
		else:
			camera_mode = (camera_mode+1)%3
			look_offset = Vector2.ZERO
		return
	if _pressed(event,"exp_weather"):
		if not planet.is_moon:
			weather.set_weather((weather.state+1) % WeatherSystem.NAMES.size())
			notify(WeatherSystem.NAMES[weather.state]+" front approaching")
		else: notify("Selene has no weather system")
		return
	if (foot or not pad) and _pressed(event,"exp_capture"):
		mission.take_photo()
		return
	if (foot or not pad) and _pressed(event,"exp_scan"):
		if ship.berthed and foot and not astronaut.inside: port.link(self)
		else: mission.scan()
		return
	if foot:
		if _pressed(event,"exp_use"): _interact()
		elif _pressed(event,"exp_light"): astronaut.flashlight.visible = not astronaut.flashlight.visible
		elif _pressed(event,"exp_route") and ship.landed and not ship.berthed: mission.select_trail()
		return
	if _pressed(event,"exp_leave"): _leave_seat()
	elif _pressed(event,"exp_dock"): _berth()
	elif _pressed(event,"exp_landing"):
		if ship.berthed: _berth()
		elif navigator.active or port.leg!=MeridianPort.Leg.IDLE: notify("Cancel guidance with "+Game.action_hint("exp_brake"))
		elif local_landing.available(self): local_landing.engage(self)
		else: ship.set_guidance(ExploreShip.Mode.ASCEND if ship.landed else ExploreShip.Mode.DESCEND)
	elif _pressed(event,"exp_route"):
		if not navigator.active:
			destination = (destination+1)%bodies.size()
			if bodies[destination]==active_body: destination = (destination+1)%bodies.size()
			notify("Route set for "+bodies[destination].definition.display_name.capitalize()+" · "+Game.action_hint("exp_transfer")+" to transfer")
	elif _pressed(event,"exp_transfer"): _transfer()
	elif _pressed(event,"exp_gear"):
		if not ship.landed and ship.autopilot==ExploreShip.Mode.MANUAL and port.leg==MeridianPort.Leg.IDLE:
			ship.gear_down = not ship.gear_down
			if ship.gear_down:
				notify("Gear down   /   Precision thrust below 120 m")
			else: notify("Gear up   /   Cruise thrust")
	elif _pressed(event,"exp_assist"):
		ship.assist = not ship.assist
		notify("Flight assist " + ("online" if ship.assist else "offline"))
	elif _pressed(event,"exp_brake"): ship.arrest()

func _pressed(event: InputEvent, action: String) -> bool:
	return event.is_action_pressed(action) and (not event is InputEventJoypadMotion or Input.is_action_just_pressed(action))

func _leave_seat() -> void:
	if not ship.landed and (ship.autopilot!=ExploreShip.Mode.MANUAL or ship.velocity.length()>2.0 or altitude<maxf(planet.atmosphere_height,3500.0) or navigator.active):
		notify("Stabilize in orbit or land before leaving your seat")
		return
	ship.piloted = false
	ship.contact.disembark(ship)
	ship.autopilot = ExploreShip.Mode.MANUAL
	ship.velocity = Vector3.ZERO
	interior.visible = true
	astronaut = AstronautController.new()
	ship.add_child(astronaut)
	astronaut.position = interior.seat + Vector3(0,0,1.5)
	astronaut.yaw = ship.heading
	_freelook = false
	look_offset = Vector2.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _interact() -> void:
	var local := ship.to_local(astronaut.global_position)
	if astronaut.inside:
		if local.distance_to(interior.seat) < 2.5:
			astronaut.queue_free()
			astronaut = null
			ship.model.visible = camera_mode!=1
			ship.piloted = true
			ship.contact.embark()
			if interior.open: interior.set_airlock(false)
			interior.visible = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif local.distance_to(interior.airlock) < 3.0:
			interior.set_airlock(not interior.open)
		else: notify("Approach the airlock or the pilot seat")
	else:
		if astronaut.zero_gravity:
			if astronaut.tether != null:
				astronaut.tether = null
				notify("Retrieval cancelled")
			elif local.length()<300.:
				astronaut.tether = ship
				astronaut.at_hatch = false
				notify("Retrieval line engaged")
			else: notify("Move within 300 m of the ship to engage the line")
		elif ship.berthed and port.to_local(astronaut.global_position).distance_to(MeridianPort.TERMINAL)<MeridianPort.SERVICE_RADIUS:
			port.link(self)
		elif astronaut.boarding:
			astronaut.boarding = null
		elif interior.can_board(local):
			astronaut.boarding = interior.lock
			astronaut.boarding_time = 5.
			notify("Boarding   /   "+Game.action_hint("exp_use")+" to stop",1.3)
		else: notify("Board from the aft ramp")

func _come_aboard() -> void:
	roots.erase(astronaut)
	astronaut.reparent(ship,true)
	astronaut.inside = true
	astronaut.boarding = null
	astronaut.magnetic_boots = false
	astronaut.zero_gravity = false
	astronaut.tether = null
	if not interior.open: interior.set_airlock(true)

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = ExpeditionHUD.new()
	hud.world = self
	layer.add_child(hud)

func _update_hud() -> void:
	hud.queue_redraw()

func _show_database() -> void:
	_toggle_pause(true)

func _guide_keys(actions: Array) -> String:
	var keys := PackedStringArray()
	for action in actions: keys.append(Game.action_hint(action))
	return "   /   ".join(keys)

func open_pause_menu() -> void:
	if initialized and not Game._hermetic and not get_tree().paused: _toggle_pause()

func _toggle_pause(database := false, gallery := false) -> void:
	hud.queue_redraw()
	if pause_panel != null:
		pause_panel.queue_free()
		pause_panel = null
		_scroll = null
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if astronaut!=null else Input.MOUSE_MODE_VISIBLE
		_bench_previous = Time.get_ticks_usec()
		return
	_freelook = false
	survey_camera.stop(self)
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_panel = PanelContainer.new()
	pause_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	var box_style := Styles.panel(Color(.016,.039,.061,.975),6,Color(.27,.58,.72,.44))
	box_style.set_content_margin_all(44.)
	pause_panel.add_theme_stylebox_override("panel",box_style)
	hud.add_child(pause_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",19)
	pause_panel.add_child(column)
	var head := HBoxContainer.new()
	column.add_child(head)
	var sector := Styles.label(planet.display_name+"   /   FLIGHT CONTROL",21,Styles.CYAN,true)
	sector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sector.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(sector)
	if not database and not gallery:
		head.add_child(preload("res://scripts/ui/EnemySwitch.gd").new())
	column.add_child(Styles.label("Photographs" if gallery else ("Field journal" if database else "Flight guide"),40))
	if not database and not gallery:
		_orders(column)
	var content := ScrollContainer.new()
	_scroll = content
	content.custom_minimum_size = Vector2(900,450)
	content.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(content)
	var guide := VBoxContainer.new()
	guide.add_theme_constant_override("separation",13)
	content.add_child(guide)
	if gallery:
		content.visible = false
		var viewer := FieldGallery.new()
		viewer.name = "FieldGallery"
		column.add_child(viewer)
		viewer.setup(journal.data.photographs)
	elif database:
		var record := Styles.label(journal.describe(),23)
		record.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		record.custom_minimum_size.x = 800
		guide.add_child(record)
	else:
		var pad := Game.pad_active
		var rows := [
			["RB  /  RB + LB" if pad else _guide_keys(["fire_primary","fire_secondary"]), "In combat, fire guns    /    Launch a locked missile"],
			["RB + X    /    RB + ↑" if pad else _guide_keys(["cycle_target","pursuit","cycle_primary"]), "Cycle target    /    Change group" if pad else "Cycle target    /    Hold to pursue    /    Change group"],
			["Enemies switch" if pad else Game.action_hint("toggle_enemies"), "Toggle enemies at any point in free flight"],
			[_guide_keys(["exp_landing","exp_brake"]), "Guided landing or launch    /    Cancel and brake"],
			[_guide_keys(["exp_route","exp_transfer"]), "Select destination    /    Transfer from orbit"],
			[_guide_keys(["exp_dock","exp_scan"]), "Dock or depart Meridian    /    Link at terminal"],
			["RT LT   /   LS ← →" if pad else _guide_keys(["thrust_forward","thrust_back"])+"    /    "+_guide_keys(["strafe_left","strafe_right"]), "Forward and reverse thrust    /    Turn"],
			["LS ↑ ↓   /   D-pad ← →" if pad else "↑ ↓    /    "+_guide_keys(["roll_left","roll_right"]), "Pitch    /    Roll"],
			["RS ↑ ↓    /    "+Game.action_hint("boost") if pad else _guide_keys(["move_up","move_down","boost"]), "Vertical thrust    /    Boost or run" if pad else "Climb    /    Descend    /    Boost or run"],
			[_guide_keys(["exp_gear","exp_assist"]), "Landing gear    /    Flight assist or inertial flight"],
			[_guide_keys(["exp_gear","exp_landing"]), "Gear down below 225 m, then land here at ≤ 18 m/s"],
			["RS ← →" if pad else _guide_keys(["exp_slide_left","exp_slide_right"]), "Lateral thrust    /    Slide without turning"],
			[_guide_keys(["exp_leave","exp_use"]), "Leave seat    /    Pilot, open airlock or board"],
			["LS    /    RS" if pad else "W A S D   /   Mouse", "Walk    /    Look around on foot"],
			["RT    /    LT" if pad else _guide_keys(["move_up","move_down"]), "Jump or climb    /    Crouch or dive"],
			[Game.action_hint("camera_cycle")+("" if pad else "    /    "+Game.action_hint("look_around")), "Change camera" if pad else "Change camera    /    Look around in flight"],
			[_guide_keys(["exp_scan","exp_capture","exp_journal"]), "Scan    /    Take photograph    /    Field journal"],
			[Game.action_hint("exp_light") if pad else _guide_keys(["exp_light","exp_weather","exp_instruments"]), "Flashlight" if pad else "Flashlight    /    Weather    /    Hide instruments"],
			[_guide_keys(["exp_lens","exp_follow"]), "Orbit camera    /    Follow gliders, rays or fish"],
			[Game.action_hint("exp_route"), "On foot, cycle relay, cove and ramp directions"],
			[Game.action_hint("exp_scan"), "In Linnet Cove, dive to Echo-7 and scan within 7 m"],
			["RS    /    RT LT" if pad else "Drag   /   Wheel", "Frame the subject    /    Zoom the camera"],
			[("LS" if pad else "[   ]")+"    /    "+Game.action_hint("exp_focus"), "Camera distance    /    Background blur"]]
		rows.insert(2,["RB + B" if pad else Game.action_hint("exp_flares"),"Deploy flares against incoming missiles"])
		if pad:
			rows.insert(2,["Hold RB","Track while firing with aim assist" if Game.settings.aim_assist else "Fire with manual aim"])
		for row in rows:
			var line := HBoxContainer.new()
			var keys := Styles.label(row[0],22,Styles.CYAN)
			keys.custom_minimum_size.x = 265
			line.add_child(keys)
			line.add_child(Styles.label(row[1],22))
			guide.add_child(line)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation",20)
	column.add_child(bar)
	var resume := Styles.button("RESUME",20)
	resume.pressed.connect(_toggle_pause)
	bar.add_child(resume)
	if database and not gallery and not journal.data.photographs.is_empty():
		var album := Styles.button("PHOTOS",19)
		album.pressed.connect(func():
			_toggle_pause()
			_toggle_pause(true,true))
		bar.add_child(album)
	var page := Styles.button("FLIGHT GUIDE" if database and not gallery else "JOURNAL",19)
	page.pressed.connect(func():
		_toggle_pause()
		_toggle_pause(gallery or not database))
	bar.add_child(page)
	var back := Styles.button("FLIGHT DECK",20)
	back.pressed.connect(func():
		get_tree().paused = false
		prepare_departure()
		soundscape.shutdown_audio()
		Game.goto_menu())
	bar.add_child(back)
	for button in bar.get_children(): button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER,Control.PRESET_MODE_MINSIZE)
	resume.grab_focus()

func _orders(column: VBoxContainer) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation",14)
	column.add_child(line)
	var options := OptionButton.new()
	options.name = "Order"
	options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	options.add_theme_font_override("font",Styles.body_font())
	options.add_theme_font_size_override("font_size",23)
	options.get_popup().add_theme_font_size_override("font_size",21)
	options.get_popup().add_theme_font_override("font",Styles.body_font())
	options.add_theme_stylebox_override("normal",Styles.panel(Color("122734")))
	for id in MissionDefs.ORDER:
		var record := MissionDefs.get_mission(id)
		options.add_item(record.title+"   /   "+record.mode)
	options.select(1)
	line.add_child(options)
	var launch := Styles.button("DEPLOY",20,Styles.ORANGE)
	launch.name = "Deploy"
	line.add_child(launch)
	var status := Styles.label("",20,Styles.DIM)
	column.add_child(status)
	var possible := ship.piloted and not navigator.active and port.leg==MeridianPort.Leg.IDLE
	var update := func(active: bool):
		launch.disabled = not (possible and active)
		options.disabled = launch.disabled
		status.text = "Your ship returns to orbit after deployment.    /    %d kills    ·    %d credits"%[patrol.kills,patrol.earned]
		if not active: status.text = "Peaceful flight. Enable enemies to accept combat orders."
		elif not possible: status.text = "Return to the pilot seat and finish docking or transfer to deploy."
	update.call(Game.settings.enemies)
	var rules := column.find_child("Enemies",true,false) as Button
	rules.toggled.connect(update)
	launch.pressed.connect(func():
		if not possible or not Game.settings.enemies or SceneFlow._busy: return
		var plan := Game.explore_options.duplicate(true)
		plan.ship = ship.ship_id
		plan.destination = bodies.find(active_body)
		plan.weather = weather.state
		plan.time_of_day = time_of_day
		plan.patrol = {"kills":patrol.kills,"earned":patrol.earned,"battles":patrol.battles}
		prepare_departure()
		soundscape.shutdown_audio()
		Game.dispatch(MissionDefs.ORDER[options.selected],plan))

func prepare_departure() -> void:
	initialized = false
	process_mode = Node.PROCESS_MODE_DISABLED

func _benchmark() -> void:
	var now := Time.get_ticks_usec()
	var ms := float(now-_bench_previous)/1000.0; _bench_previous=now
	_bench_frames.append(ms); _bench_clock+=ms
	if _bench_clock<2000.0: return
	_bench_frames.sort()
	print("[EXPLORE_BENCH] t=%.1f alt=%.1f landed=%s fps=%.1f p95=%.2f worst=%.2f nodes=%d tiles=%d jobs=%d colliders=%d upload_max=%.2f static_mb=%.1f vram_mb=%.1f rebases=%d" % [elapsed,altitude,ship.landed,1000.0/(_bench_clock/_bench_frames.size()),_bench_frames[int(_bench_frames.size()*0.95)],_bench_frames[-1],get_tree().get_node_count(),terrain.chunks.size(),terrain.jobs.size(),terrain.collision_count,terrain.max_upload_ms,OS.get_static_memory_usage()/1048576.0,Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0,frame.rebase_count])
	_bench_frames.clear(); _bench_clock=0.0
