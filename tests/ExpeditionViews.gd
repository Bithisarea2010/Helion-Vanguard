extends "res://tests/ExploreProbe.gd"
## Art review. Fixed viewpoints in the real renderer, separate from the
## input-driven traversal and performance tests.
var body_id := 0
var close_only := false
var direction: Vector3
var site: Basis
var ship_id := "vanguard"
var far_only := false
var postcards := false
var measure := false
func start() -> void:
	reparent(Game)
	var day := .035
	var weather := 1
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=",1)
		if arg.begins_with("--world="): body_id = ["elysian","vesper","selene"].find(value)
		if arg.begins_with("--ship="): ship_id = value
		if arg.begins_with("--day="): day = value.to_float()
		if arg.begins_with("--weather="): weather = value.to_int()
		if arg=="--render-bench": measure = true
		if arg=="--surface": close_only = true
		if arg=="--orbit": far_only = true
		if arg=="--postcards": postcards = true
	Game.start_explore({"destination":body_id,"cinematics":2,"weather":weather,"time_of_day":day,"ship":ship_id})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,120.0,"initial coverage"):
		finish()
		return
	world = get_tree().current_scene
	world.set_physics_process(false)
	world.set_process(false)
	world.hud.visible = false
	direction = world.survey_direction
	site = PlanetDefinition.tangent_frame(direction)
	if postcards:
		world.ship.visible = false
		await view("rim",Vector3(10,10,26),Vector3(-6,-8,0),56.)
		await view("surface",Vector3(4,6,16),Vector3(-6,-11,0),49.)
		await place(world.sampler.height(direction)+147.,112)
		await view("ridge",Vector3(10,5,11),Vector3(-45,-15,-111),53.)
		await view("basin",Vector3(10,5,11),Vector3(106,-31,-70),48.)
		close_only = true
	if not close_only:
		await view("reveal",Vector3(-11,20,20),Vector3(-3,-1,0),54.)
		await view("forward",Vector3(17.,8.,-23.),Vector3(0.,2.,0.),49.)
		await view("chase",Vector3(0,14,24),Vector3(0,-2,-4),57.)
		await view("abyss",Vector3(0,28,13),Vector3(0,0,0),67.)
		world.camera_mode = 1
		world._update_camera(.1)
		await settle(8)
		await capture("deck")
		world.camera_mode = 0
		world._update_camera(.1)
		if far_only: finish(); return
		await place(4160.0,45)
		await view("horizon",Vector3(7,7,26),Vector3(0,-2,0),55.)
		await place(860.,95)
		await view("descent",Vector3(8,10,20),Vector3(-5,-4,0),58.)
	var home := world.sampler.height(direction)
	await place(home + ExploreShip.STRUT_HEIGHT,310)
	world.ship.landed = true
	world.ship.gear_down = true
	world.ship._move_gear(1.)
	world._read_instruments()
	world.effects.tick(world.ship,world.clearance,world.biome_name)
	if "--sky-tour" in OS.get_cmdline_user_args():
		world.ship.visible = false
		world.weather.set_weather(0)
		world.weather.values = WeatherSystem.PROFILES[0]
		for step in [["sunrise",.021],["noon",.25],["sunset",.484],["blue",.515],["midnight",.75]]:
			world.time_of_day = step[1]
			await view(step[0],Vector3(-26,12,-40),Vector3(-73,35,-115),63.)
		await view("curtain",Vector3(-4,1,-10),Vector3(-27,37,-61),58.)
		world.ship.visible = true
		await view("night-landing",Vector3(10,2.,19),Vector3(-4,7.,-4.),59.)
		await place(world.planet.orbit_height(),82)
		await view("night-orbit",Vector3(-11,20,20),Vector3(-3,-1,0),54.)
		finish()
		return
	if "--conditions" in OS.get_cmdline_user_args():
		await view("showers",Vector3(14,3,18),Vector3(-1,0,2),58.)
		world.camera_mode = 1
		world._update_camera(.1)
		await settle(11)
		await capture("downpour")
		world.camera_mode = 0
		world._update_camera(.1)
		world.ship.visible = false
		world.camera.position = world.ship.position + site*Vector3(-26,12,-40)
		world.camera.look_at(world.ship.position + site*Vector3(-75,5,-115),direction)
		await settle(12)
		var eye := world.camera.position - world.active_body.position
		world.weather.cell.strike(world.active_body,eye,world.camera)
		await settle(2)
		await capture("lightning")
		await settle(52)
		for index in [5,7,9,0]:
			world.weather.set_weather(index)
			world.weather.values = WeatherSystem.PROFILES[index]
			await view(WeatherSystem.NAMES[index].to_lower().replace(" ","-"),Vector3(-3,-1.7,-13),Vector3(-14,0,-29),60.)
		finish()
		return
	if not postcards: await view("ship",Vector3(16,3,22),Vector3(0,0,0),48.)
	if "--walkaround" in OS.get_cmdline_user_args():
		await view("struts",Vector3(-4,-2.36,8.7),Vector3(-1.6,-2.21,3.8),52.)
		await view("lock",Vector3(1.,.084,10.),Vector3(0.,.21,6.),56.)
		world.interior.visible = true
		world.interior.set_airlock(true)
		await get_tree().create_timer(1.13).timeout
		await view("ramp",Vector3(-.2,-1.685,14.4),Vector3(0.,-.81,6.),58.)
		await view("outside",Vector3(8.,-1.6,15.2),Vector3(3.,.255,4.2),56.)
		var target := site.inverse()*(world.mission.signal_marker.global_position-world.ship.position)
		world.mission.signal_marker.visible = true
		await view("relay",target+Vector3(1.3,1.43,2.4),target+Vector3.UP*1.1,52.)
		world.interior.set_airlock(false)
		await get_tree().create_timer(1.1).timeout
		world.interior.visible = false
	await view("valley",Vector3(0,32,31),Vector3(-36,4,-42),55.)
	world.ship.visible = false
	await view("meadow",Vector3(-3,-1.7,-13),Vector3(-14,0,-29),60.)
	await view("shore",Vector3(-26,12,-40),Vector3(-75,5,-115),47.)
	await view("forest",Vector3(-3,-1.7,-13),Vector3(12,-2,-34),57.)
	if postcards:
		await view("highlands",Vector3(-30,9,10),Vector3(-85,4,91),45.)
		finish()
		return
	world.ship.visible = true
	world.camera_mode = 1
	world._update_camera(.1)
	await settle(10)
	await capture("deck-ground")
	finish()

func place(height: float, frames: int) -> void:
	world.ship.position = world.active_body.position + direction * (world.planet.radius + height)
	world.ship.basis = site
	world.frame.rebase(world.ship,world.roots)
	world._read_instruments()
	world._update_camera(.1)
	await settle(frames)

func view(label: String, offset: Vector3, target: Vector3, fov: float) -> void:
	world.camera.position = world.ship.position + site*offset
	world.camera.fov = fov
	world.camera.look_at(world.ship.position + site*target,direction)
	await settle(14 if postcards else 7)
	if measure and label in ["reveal","ship","meadow","shore","forest"]:
		await measure_view(label)
	if postcards:
		await RenderingServer.frame_post_draw
		var picture := get_viewport().get_texture().get_image()
		check(picture.save_jpg(output+"/"+label+".jpg",.94)==OK,"postcard "+label)
	else: await capture(label)

func settle(count: int) -> void:
	for i in count:
		world._stream(.033)
		world._update_light(.016)
		await get_tree().process_frame


# Timing excludes resource preparation, the framebuffer readback and PNG encoding.
# This is a fixed-view workload. Full flight timing is logged separately.
func measure_view(label: String) -> void:
	await settle(20)
	var times := PackedFloat64Array()
	var hidden := 0
	var last := Time.get_ticks_usec()
	for i in 120:
		await settle(1)
		var now := Time.get_ticks_usec()
		times.append((now-last)*.001)
		last = now
		if not DisplayServer.window_can_draw(): hidden += 1
	var total := 0.
	for value in times: total+=value
	times.sort()
	print("[VIEW] %s preset=%d scale=%.2f fps=%.2f p50=%.2f p95=%.2f max=%.2f vram=%.1f hidden=%d objects=%d triangles=%d calls=%d" % [
		label,Game.settings.preset,get_viewport().scaling_3d_scale,120000./total,
		times[60],times[114],times[-1],Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.,
		hidden,int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])
