extends "res://tests/ExploreProbe.gd"
## Real-time optical tests after a controlled surface placement.
func start() -> void:
	reparent(Game)
	Game.start_explore({"ship":"vanguard","cinematics":2,"weather":1,"time_of_day":.035})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,105.,"field lens ready"):
		finish()
		return
	world = get_tree().current_scene
	await key(KEY_F3)
	check(world.survey_camera.subject==SurveyCamera.Subject.SHIP,"survey camera deploys in orbit")
	await get_tree().create_timer(.45).timeout
	await capture("exterior")
	await key(KEY_ESCAPE)
	check(not world.survey_camera.active() and not get_tree().paused,"Esc closes field camera")
	var direction := world.survey_direction
	world.ship.position = world.active_body.position+direction*(world.planet.radius+world.sampler.height(direction)+ExploreShip.STRUT_HEIGHT)
	world.ship.pitch = 0.
	world.ship.basis = PlanetDefinition.tangent_frame(direction)
	world.ship.landed = true
	world.ship.gear_down = true
	world.mission.register_landing()
	world.frame.rebase(world.ship,world.roots)
	if not await wait_until(func():return world.active_body.colony.visible and world.terrain.collision_count>0,15.,"coastal gliders and colliders"):
		finish()
		return
	await get_tree().create_timer(1.0).timeout
	await key(KEY_H)
	await hold("thrust_back",2.)
	print("[LENS] lock ",world.astronaut.position)
	await key(KEY_F)
	check(world.interior.open,"reached the airlock")
	await get_tree().create_timer(1.1).timeout
	await hold("thrust_back",3.9)
	check(not world.astronaut.inside,"standing outside")
	if world.astronaut.inside:
		finish()
		return
	await key(KEY_F3)
	check(world.survey_camera.subject==SurveyCamera.Subject.PILOT,"self portrait enabled")
	await get_tree().create_timer(.48).timeout
	await capture("portrait")
	await key(KEY_2)
	await key(KEY_F2)
	await get_tree().create_timer(.47).timeout
	check(world.survey_camera.framing==SurveyCamera.Framing.PORTRAIT,"upper body framing")
	if int(Game.settings.preset)>=2 and DisplayServer.get_name()!="headless":
		await wait_until(func():return world.survey_camera.local_glass,3.,"local six-face visor panorama")
		check(not is_instance_valid(world.survey_camera._mirror),"capture target released")
	await capture("upper-body")
	await key(KEY_3)
	await get_tree().create_timer(.37).timeout
	var head := world.astronaut.avatar.joints[&"Neck"]
	check(world.survey_camera.framing==SurveyCamera.Framing.VISOR and world.camera.is_position_in_frustum(head.to_global(Vector3(0.,.157,-.059))),"visor in frame")
	await capture("visor")
	world.survey_camera.azimuth = 1.06
	world.survey_camera.range_m = 2.71
	world.survey_camera.lens = 31.5
	world.astronaut.pitch = .62
	await get_tree().create_timer(.41).timeout
	check(head.position.y>.49,"diaphragm travel")
	await capture("pack")
	world.astronaut.pitch = .0
	await key(KEY_1)
	await key(KEY_F2)
	await get_tree().create_timer(.18).timeout
	check(head.position.y<.46 and world.survey_camera.framing==SurveyCamera.Framing.FULL,"return to natural stance")
	await key(KEY_U)
	check(not world.survey_camera.blur and world.camera.attributes==null,"optical focus switches off")
	await key(KEY_U)
	if not await wait_until(func():return world.active_body.colony._time-world.active_body.colony._pass_start>14.1,18.,"first pass"):
		finish()
		return
	await key(KEY_T)
	check(world.survey_camera.subject==SurveyCamera.Subject.GLIDER,"glider acquired")
	await get_tree().create_timer(.45).timeout
	await capture("acquired")
	await key(KEY_F2)
	await get_tree().create_timer(.85).timeout
	check(not world.survey_camera.local_glass and not is_instance_valid(world.survey_camera._mirror),"pilot only panorama released")
	await capture("glide")
	await key(KEY_P)
	var bird := world.active_body.colony.bird_pose(world.survey_camera._target)
	var point := world.camera.unproject_position(bird.origin)
	check(point.distance_to(get_viewport().get_visible_rect().get_center())<1.,"glider centre stays under the lens on the shutter frame")
	if not await wait_until(func():return world.journal.data.photographs.size()==1,7.,"photograph recorded"):
		finish()
		return
	var item: Dictionary = world.journal.data.photographs.back()
	var image := Image.load_from_file(item.path)
	check(image!=null and image.get_size()==get_viewport().get_texture().get_image().get_size(),"full resolution photo on disk")
	check(world.journal.data.wildlife.size()==1 and item.biome=="Coastal glider","species saved in field journal")
	await key(KEY_F2)
	await get_tree().create_timer(1.1).timeout
	await capture("glide2")
	await key(KEY_ESCAPE)
	check(world.camera.attributes==null and not world.survey_camera.active(),"exit clears focal depth")
	world._toggle_pause(true,true)
	await get_tree().process_frame
	var gallery := world.pause_panel.find_child("FieldGallery",true,false) as FieldGallery
	check(gallery and gallery.photo.texture!=null,"field journal reads the saved frame")
	await capture("album")
	await key(KEY_ESCAPE)
	finish()
