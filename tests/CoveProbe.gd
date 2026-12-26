extends "res://tests/ExploreProbe.gd"
## Walk the continuous route from the cabin around the wing, down to the
## inlet, into its deeper channel, then swim out and board the same ship.
var frame: Basis
var avatar: AstronautController
var render := false
var _max_penetration := .0

func start() -> void:
	reparent(Game)
	var id := "vanguard"
	render = DisplayServer.get_name()!="headless"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ship="): id = arg.get_slice("=",1)
	Game.start_explore({"ship":id,"cinematics":2,"destination":0,"time_of_day":.112,"autodescent":true,"weather":0})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,105.,"warm start"):
		finish()
		return
	world = get_tree().current_scene
	frame = world.sampler.survey_frame()
	if not await wait_until(func():return world.ship.landed,96.,"ground contact"):
		finish()
		return
	await key(KEY_H)
	await hold("thrust_back",2.)
	await key(KEY_F)
	if not await wait_until(func():return world.interior.lock.deployment>.999 and world.interior.lock.aperture>.999,5.,"airlock open"):
		finish()
		return
	await hold("thrust_back",3.42)
	avatar = world.astronaut
	check(not avatar.inside,"leave cabin")
	await key(KEY_B)
	check(world.mission.trail==SurveyMission.Trail.COVE and world.mission.trail_marker().distance_to(avatar.global_position)<23.,"select inlet trail")
	var path: Array[Vector2] = []
	for local in [Vector3(-14.,-3.4,16.), Vector3(-14.,-3.4,-12.)]:
		path.append(_map(world.ship.to_global(local)))
	for z in range(24,136,6): path.append(Vector2(PlanetSampler.cove_path(z),z))
	path.append(Vector2(-14,144))
	for i in path.size():
		if not await _walk(path[i],1.28):
			finish()
			return
		if i in [3,11,18,20]: await _picture("trail"+str(i))
	await _settle(2.)
	check(avatar.water.swimming and avatar.water.eye_depth<.08,"positive buoyancy on entry")
	await _picture("float")
	if not await _walk(Vector2(-14,179),1.2):
		finish()
		return
	await _settle(.7)
	await hold("move_down",3.0)
	await _settle(1.7)
	var depth := avatar.water.eye_depth
	print("[COVE] ",_map(avatar.global_position)," depth ",depth," pressure ",avatar.water.pressure," bottom ",avatar.water.bottom)
	check(world.weather.over_water and depth>5. and depth<9.5,"swimmer submerged")
	check(world.weather.column.visible and not world.active_body.cloud_shell.visible,"suspended particles below the surface")
	check(avatar.water.pressure>48. and avatar.water.pressure<98.,"dive pressure")
	_face(Vector2(-14,187),-.31,PI)
	await _settle(.6)
	await _picture("diver")
	await _settle(.9)
	check(absf(avatar.water.eye_depth-depth)<.12,"neutral dive trim")
	await key(KEY_L)
	await key(KEY_R)
	check(world.mission.scanned,"scan reef bed")
	check(world.mission.hydrophone and world.active_body.reef.connected and world.journal.data.signals.has("elysian/echo_7"),"recover acoustic record")
	await _settle(.85)
	await _picture("scan")
	await key(KEY_C)
	await _settle(1.6)
	await _picture("submerged")
	await key(KEY_C)
	await key(KEY_L)
	for kind in [SurveyCamera.Subject.MOONVEIL,SurveyCamera.Subject.SUNFIN]:
		await key(KEY_T)
		var animal: String = SurveyCamera.SPECIES[kind]
		await _settle(.72)
		check(world.survey_camera.subject==kind and world.weather.over_water,"underwater tracker "+animal)
		var pose := world.active_body.reef.subject_pose(world.survey_camera._target)
		check(world.camera.is_position_in_frustum(pose.origin),"tracker framing "+animal)
		await _picture(animal.to_snake_case())
		if render:
			await key(KEY_P)
			await wait_until(func():return not world.mission._photographing,4.,"shutter "+animal)
			check(world.journal.data.wildlife.has("elysian/"+animal.to_snake_case()),"journal "+animal)
	await key(KEY_T)
	check(not world.survey_camera.active(),"leave underwater camera")
	if render: check(world.mission.expedition_complete and world.journal.data.missions.has("elysian/linnet"),"Linnet Cove study complete")
	await hold("move_up",4.55)
	await _settle(1.5)
	check(world.weather.column._used>0 and not world.weather.column.visible,"pressure release and surface cutoff")
	check(not world.weather.over_water and avatar.swimming and avatar.water.eye_depth<.02,"float restored")
	await _picture("return")
	path.reverse()
	for i in path.size():
		if not await _walk(path[i],1.38):
			finish()
			return
		if i in [3,11,18]: await _picture("home"+str(i))
	if not await _walk(_map(world.ship.to_global(world.interior.lock.foot+Vector3.BACK*1.03)),.56):
		finish()
		return
	await _settle(.64)
	_face(_map(world.ship.global_position),0.,PI)
	check(world.interior.can_board(world.ship.to_local(avatar.global_position)),"in boarding envelope")
	await key(KEY_F)
	if not await wait_until(func():return avatar.inside,6.,"board from inlet"):
		finish()
		return
	await hold("thrust_forward",2.84)
	await key(KEY_F)
	check(world.astronaut==null,"secure cockpit")
	var effects := world.soundscape.event_count
	print("[COVE] 3D terrain lag max ",_max_penetration," effects ",effects)
	for clip in ["step_deck","pressure_door","splash","fin_stroke","regulator","oleo"]:
		check(effects.has(clip),"physical sound "+clip)
	check(effects.get("step_loam",0)+effects.get("step_grit",0)>30,"ground footsteps")
	finish()

func _settle(seconds: float) -> void:
	for i in roundi(seconds*Engine.physics_ticks_per_second): await get_tree().physics_frame

func _picture(tag: String) -> void:
	if render: await capture(tag)

func _map(point: Vector3) -> Vector2:
	var q := frame.transposed()*(point-world.active_body.position)
	return Vector2(q.x,-q.z)*(world.planet.radius/q.y)

func _face(target: Vector2, pitch: float, limit: float) -> void:
	var direction := target-_map(avatar.global_position)
	var up := (avatar.global_position-world.active_body.position).normalized()
	var goal := PlanetDefinition.tangent_frame(up).transposed()*(frame.x*direction.x-frame.z*direction.y)
	var angle := atan2(-goal.x,-goal.z)
	var change := Vector2(wrapf(angle-avatar.yaw,-PI,PI),pitch-avatar.pitch)
	avatar.mouse_look(-change.limit_length(limit)/(.0022*Game.settings.mouse_sens))

func _walk(target: Vector2, range_m: float) -> bool:
	var start := _map(avatar.global_position)
	var elapsed := 0.
	var max_time := 5.+start.distance_to(target)/1.93
	var previous := start
	var stuck := 0.
	var reached := false
	var step := 1./Engine.physics_ticks_per_second
	while elapsed<max_time:
		var p := _map(avatar.global_position)
		var distance := p.distance_to(target)
		if distance<range_m:
			reached = true
			break
		_face(target,-.115,step*5.)
		var d := target-p
		var forward := -avatar.global_basis.z
		var projected := Vector2(forward.dot(frame.x),forward.dot(-frame.z))
		if projected.normalized().dot(d.normalized())<.71:
			Input.action_release("thrust_forward")
		else: Input.action_press("thrust_forward")
		if distance>2.65: Input.action_press("boost")
		else: Input.action_release("boost")
		var point := avatar.global_position-world.active_body.position
		_max_penetration = maxf(_max_penetration,world.sampler.height(point.normalized())+world.planet.radius-point.length())
		await get_tree().physics_frame
		elapsed+=step
		if p.distance_to(previous)>.23:
			stuck = 0.
			previous = p
		else:
			stuck += step
			if stuck>2.7: break
	Input.action_release("thrust_forward")
	Input.action_release("boost")
	if not reached:
		print("[COVE] stuck start ",start," target ",target," pos ",_map(avatar.global_position)," yaw ",avatar.yaw," floor ",avatar.is_on_floor()," swimming ",avatar.swimming," count ",avatar.get_slide_collision_count())
		for j in avatar.get_slide_collision_count():
			var hit := avatar.get_slide_collision(j)
			print("[COVE] hit ",hit.get_collider()," at ",hit.get_position()," normal ",hit.get_normal())
	check(reached,"reach "+str(target))
	return reached
