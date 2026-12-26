extends "res://tests/ExploreProbe.gd"
## Keep a single composition while moving the lens from a gas giant to its moon.
func start() -> void:
	var settings := int(Game.settings.preset)
	var density: Texture2D = preload("res://assets/textures/shear.png")
	check(density.get_size()==Vector2(4096,2048),"periodic storm atlas")
	for shader in [preload("res://shaders/planet.gdshader"),preload("res://shaders/giant_haze.gdshader"),preload("res://shaders/rings.gdshader")]:
		check(shader.get_shader_uniform_list().size()>=4,"parameters "+shader.resource_path)
	var env := SpaceEnv.new()
	add_child(env)
	var cfg: Dictionary = MissionDefs.MISSIONS.instant_action.env.duplicate(true)
	cfg.planets[0].rings = true
	cfg.planets[0].tilt = -22.
	cfg.planets[0].meridian = -.035
	cfg.deep_sky = []
	cfg.sun_dir = Vector3(.65,-.67,-.36).normalized()
	env.build(cfg)
	var cam := Camera3D.new()
	cam.fov = 46.
	cam.far = 60000.
	add_child(cam)
	var rock: MeshInstance3D
	var giant: MeshInstance3D
	for child in env.get_children():
		if not child.has_meta("quality_planet"): continue
		if child.material_override.get_shader_parameter("rocky")<.5: giant = child
		else: rock = child
	check(giant!=null and rock!=null,"planet and moon")
	if not giant or not rock: finish(); return
	var haze := giant.get_node("ScatteringLimb") as MeshInstance3D
	check(haze.mesh==giant.mesh and is_equal_approx(haze.scale.x,1.034),"shared silhouette and limb")
	check((giant.material_override as ShaderMaterial).get_shader_parameter("giant_weather")==density,"pressure field attached")
	cam.look_at(giant.global_position)
	for quality in Game.CINEMA+1:
		Game.settings.preset = quality
		env.apply_preset()
		check(int(giant.material_override.get_shader_parameter("weather_detail"))==quality,"live storm quality "+str(quality))
		check((haze.mesh as SphereMesh).radial_segments==Game.preset().planet_segments,"shared ring tessellation "+str(quality))
		await settle()
		if DisplayServer.get_name()!="headless" and quality in [0,2,4]: await capture("gas"+str(quality))
	Game.settings.preset = settings
	env.apply_preset()
	if DisplayServer.get_name()!="headless":
		cam.fov = 20.
		await settle()
		await capture("detail")
		cam.look_at(rock.global_position)
		await settle()
		await capture("moon")
	finish()

func settle() -> void:
	for i in 12: await get_tree().process_frame
