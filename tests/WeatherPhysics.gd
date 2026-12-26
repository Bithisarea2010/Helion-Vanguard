extends "res://tests/ExploreProbe.gd"
## Deterministic phase, cloud extinction, exposure, vacuum and thunder timing.
func start() -> void:
	reparent(Game)
	Game.start_explore({"weather":6,"cinematics":0})
	if not await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized,55.,"load environment"):
		finish()
		return
	world = get_tree().current_scene
	world.set_process(false)
	world.set_physics_process(false)
	var field := world.lighting.field
	var weather := world.weather
	var radius := world.planet.radius
	var point := Vector3(-.25,.148,.005)
	var first := field.sample(Vector3.ONE/(2.*CloudField.SIZE))
	check(first.x==float(field.bytes[0])/255. or absf(first.x-float(field.bytes[0])/255.)<.000001,"texel centers")
	check(field.sample(point).distance_to(field.sample(point+Vector3(1.,-2.,1.)))<.00005,"periodic cloud texture")
	var dry := 0
	var wet := 0
	var saturated := 0
	for i in range(512):
		var up := Vector3(cos(i),cos(i*13.72),sin(i)).normalized()
		var p := up*(radius+2190.)
		var a := field.density(p,radius,.25,7.)
		var b := field.density(p,radius,.55,7.)
		var c := field.density(p,radius,1.,7.)
		if b < .001: dry += 1
		if b > .14: wet += 1
		if c>.33 and c>=b and b>=a: saturated += 1
	check(dry>60 and wet>10,"clear and dense pockets at the same altitude")
	check(saturated==512,"storm veil and monotonic coverage")
	var site := world.survey_direction
	weather.tick(.1,world,site*(radius+2190.),false)
	check(weather.cloud_immersion>.8,"storm at cloud altitude")
	weather.tick(.1,world,site*(radius+40.),true)
	check(not weather.precipitation.emitting and weather.rainfall>.9,"sheltered from precipitation")
	var eye := site*(radius+40.)
	world.camera.position = world.active_body.position+eye
	world.camera.basis = PlanetDefinition.tangent_frame(site)
	for i in 200:
		weather.tick(1./60.,world,eye,false)
		if weather.cell.strokes>0: break
	var cell := weather.cell
	check(cell.strokes==1 and weather.lightning>.1 and cell.reports==0,"return stroke before sound")
	check(cell._mesh.mesh!=null and cell._points.size()>200,"branched lightning geometry")
	check(absf(cell.delay*343.-cell.distance)<.1,"time of flight from strike")
	check(weather.precipitation.emitting,"rainfall outdoors")
	var steps := ceili(cell.delay*60.)+1
	for i in steps: weather.tick(1./60.,world,eye,false)
	check(cell.reports==1 and weather.lightning==0.,"thunder after flash")
	Game.settings.flash_intensity = 0.
	cell.strike(world.active_body,eye,world.camera)
	weather.tick(.01,world,eye,false)
	check(weather.lightning==0. and not cell._mesh.visible and not cell._light.visible,"flash accessibility")
	for i in [7,8,9]:
		weather.set_weather(i)
		weather.tick(.1,world,eye,false)
		check(weather.precipitation.emitting and weather.precipitation._kind==(2 if i==9 else 1),"weather particles "+WeatherSystem.NAMES[i])
	weather.tick(.01,world,site*(radius-1.),false)
	check(not weather.precipitation.emitting,"no rain underwater")
	world._select_body(world.bodies[2])
	weather.set_weather(6)
	weather.tick(.01,world,world.survey_direction*(world.planet.radius+2170.),false)
	check(not weather.precipitation.emitting and weather.wind==Vector3.ZERO and weather.cloud_immersion==0. and weather.cell.delay==0.,"vacuum suppresses weather and thunder")
	finish()
