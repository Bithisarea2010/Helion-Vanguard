class_name ExpeditionLighting
extends Node3D
## Shared solar ephemeris and exposure. The same vector feeds the atmosphere,
## volumetric sunlight, ocean glints, direct illumination and terrain shadows.
var field := CloudField.new()
var cloud_field: ImageTexture3D
var environment: Environment
var sky_material: ShaderMaterial
var distant := MeshInstance3D.new()
var aerosol := MeshInstance3D.new()
var air_material := ShaderMaterial.new()
var aerosol_density := 0.
var _drift := Vector3.ZERO
var _last_clock := 0.
var _dust := 0.
var _shafts := false
var foreground := ShaderMaterial.new()
var foreground_density := 0.
var mist_radiance := Vector3.ZERO
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var sunlight := Vector3(-.55,.32,-.8).normalized()
var radiance := Vector3.ONE
var day := 1.0
var _preset := 2

func _ready() -> void:
	_preset = int(Game.settings.preset)
	cloud_field = field.texture()
	environment = Environment.new()
	var sky := Sky.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = preload("res://shaders/explore/atmosphere.gdshader")
	sky.sky_material = sky_material
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.0
	environment.tonemap_white = 7.4
	environment.glow_enabled = _preset > 0
	environment.glow_hdr_threshold = 1.16
	environment.glow_hdr_scale = 1.6
	environment.glow_bloom = .008
	environment.glow_strength = .92
	environment.glow_intensity = .37
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	for i in 7: environment.set_glow_level(i,[.08,.32,.78,.85,.58,.38,.16][i])
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.01
	environment.adjustment_saturation = 0.975
	environment.fog_sky_affect = 0.
	environment.fog_density = 0.
	environment.fog_enabled = true
	environment.ssao_enabled = _preset >= 2
	environment.ssao_radius = 1.25
	environment.ssao_intensity = 1.46
	environment.ssao_power = 1.6
	environment.ssao_detail = .65 if _preset==Game.CINEMA else .48
	environment.ssil_enabled = _preset==Game.CINEMA
	environment.ssil_radius = 2.73
	environment.ssil_intensity = .79
	environment.ssr_enabled = _preset==Game.CINEMA
	environment.ssr_max_steps = 112
	environment.ssr_depth_tolerance = .096
	# Composite a local air column in front of foreign bodies, after their
	# own atmosphere but before the oceans and cloud layer of this world.
	var pane := QuadMesh.new()
	pane.size = Vector2(2.,2.)
	distant.mesh = pane
	distant.name = "AirColumn"
	distant.extra_cull_margin = 64.
	distant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	foreground.shader = preload("res://shaders/explore/aerial.gdshader")
	for mat: ShaderMaterial in [sky_material,foreground]:
		mat.set_shader_parameter("cloud_noise",cloud_field)
		mat.set_shader_parameter("fine_ice",_preset>=2)
	foreground.render_priority = -14
	distant.material_override = foreground
	add_child(distant)
	aerosol.name = "SuspendedAerosols"
	aerosol.mesh = pane
	aerosol.extra_cull_margin = 64.
	aerosol.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	air_material.shader = preload("res://shaders/explore/suspension.gdshader")
	air_material.render_priority = -3
	air_material.set_shader_parameter("field",cloud_field)
	air_material.set_shader_parameter("steps",[4,5,7,10,16][_preset])
	aerosol.material_override = air_material
	aerosol.visible = false
	add_child(aerosol)
	_shafts = _preset>=2 and not "--no-shafts" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless"
	environment.volumetric_fog_length = [46.,68.,89.,122.,166.][_preset]
	environment.volumetric_fog_density = 0.
	environment.volumetric_fog_albedo = Color(.96,.967,1.)
	environment.volumetric_fog_anisotropy = .65
	environment.volumetric_fog_ambient_inject = .27
	environment.volumetric_fog_sky_affect = 0.
	environment.volumetric_fog_detail_spread = 2.
	environment.volumetric_fog_temporal_reprojection_enabled = false
	var env := WorldEnvironment.new()
	env.environment = environment
	add_child(env)
	sun = DirectionalLight3D.new()
	sun.name = "Helion"
	sun.light_cull_mask = 1 | 4 | PathfinderMotion.HELMET_LAYER
	sun.light_specular = .9
	sun.light_volumetric_fog_energy = 1.24
	sun.shadow_enabled = _preset >= 1
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if _preset==Game.CINEMA else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = [45.,90.,155.,240.,396.][_preset]
	sun.directional_shadow_split_1 = .044 if _preset==Game.CINEMA else .22
	sun.directional_shadow_split_2 = .142
	sun.directional_shadow_split_3 = .408
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = .032
	sun.shadow_normal_bias = 1.15
	sun.shadow_blur = 1.35
	add_child(sun)
	fill = DirectionalLight3D.new()
	fill.name = "PlanetBounce"
	fill.light_cull_mask = 1 | 4 | PathfinderMotion.HELMET_LAYER
	fill.light_color = Color(.52,.71,.99)
	fill.light_specular = .18
	fill.light_volumetric_fog_energy = 0.
	add_child(fill)

func tick(camera: Camera3D, current: ExpeditionBody, time_of_day: float, weather: WeatherSystem) -> void:
	var dt := clampf(weather.clock-_last_clock,0.,.12)
	_last_clock = weather.clock
	_drift += weather.wind*dt*.36
	_dust = move_toward(_dust,float(weather.state==9),dt*.38)
	var planet := current.definition
	var eye := camera.global_position - current.global_position
	var altitude := eye.length() - planet.radius
	var up := eye.normalized()
	var ref := PlanetDefinition.tangent_frame(planet.survey_direction.normalized())
	# The landing fjord faces the sunrise, with long sideways light at dusk.
	var angle := time_of_day * TAU
	var axis := Vector3(-.545,0,-.839).normalized()
	sunlight = (ref * (axis*cos(angle)+Vector3.UP*sin(angle))).normalized()
	var elevation := sunlight.dot(up)
	day = smoothstep(-.105,.18,elevation)
	var low := 1.0 - smoothstep(.16,.68,elevation)
	var air := 0.0 if planet.is_moon else 1.0 - smoothstep(0.,planet.atmosphere_height,altitude)
	var cloud := weather.values.x * smoothstep(.39,1.,weather.values.x) * air
	var front := smoothstep(.67,.995,weather.values.x)*air
	var twilight := Color(1.,.76,.49) if not current.is_arid else Color(1.,.66,.35)
	var sun_color := Color(1.,.945,.863).lerp(twilight, low * air * (1.-.8*front))
	radiance = Vector3(sun_color.r, sun_color.g, sun_color.b)
	var horizon := -sqrt(maxf(0.,1.0-pow(planet.radius/maxf(eye.length(),planet.radius),2.)))
	var vis := smoothstep(horizon-.025,horizon+.015,elevation)
	sun.look_at_from_position(Vector3.ZERO,-sunlight,Vector3.UP if absf(sunlight.y)<.98 else Vector3.RIGHT)
	sun.light_color = sun_color
	sun.light_energy = (2.05 - low*.43*air) * (1.-.84*cloud) * (.055+.945*vis) + weather.lightning*.63*air
	fill.look_at_from_position(Vector3.ZERO, (sunlight+Vector3(.32,.23,.22)).normalized(),Vector3.UP)
	fill.light_energy = lerpf(.24,.17,air) * (.5+.5*day)
	if planet.is_moon: fill.light_energy = .105
	environment.ambient_light_color = Color(.61,.72,.90).lerp(Color(.46,.51,.69), (1.-day)*air)
	environment.ambient_light_energy = lerpf(.20,.49,air) * (1.-.64*(1.-day)*air) + cloud*.024 + weather.lightning*.31*air
	environment.tonemap_exposure = 1.0 + .11*cloud + .15*(1.-day)*air
	distant.visible = air>.003
	distant.global_position = camera.global_position
	foreground_density = air * clampf(.1+.63*day+.24*front,0.,1.)
	sky_material.set_shader_parameter("solar_visibility",vis)
	for mat: ShaderMaterial in [sky_material,foreground]:
		mat.set_shader_parameter("cloud_time",weather.clock)
		mat.set_shader_parameter("sun_direction",sunlight)
		mat.set_shader_parameter("up_direction",up)
		mat.set_shader_parameter("altitude",altitude)
		mat.set_shader_parameter("planet_radius",planet.radius)
		mat.set_shader_parameter("atmosphere_height",planet.atmosphere_height)
		mat.set_shader_parameter("sunlight_color",radiance)
		mat.set_shader_parameter("arid",1.0 if current.is_arid else 0.0)
		mat.set_shader_parameter("overcast",cloud)
	var fog := Color(.50,.63,.77).lerp(Color(.81,.52,.33), low*.42)
	if current.is_arid: fog = Color(.69,.46,.32)
	fog = fog.lerp(Color(.406,.483,.57),front*.94)
	fog = fog.lerp(Color(.672,.481,.346),_dust*.89)
	environment.fog_sky_affect = 0.
	environment.fog_light_color = fog
	environment.fog_light_energy = .14+.74*day+weather.lightning*.48
	var linear := fog.srgb_to_linear()
	mist_radiance = Vector3(linear.r,linear.g,linear.b)*environment.fog_light_energy
	var shallow := 1.-smoothstep(230.,980.,altitude)
	var immersion := weather.cloud_immersion
	var front_density := weather.fog_density(altitude,planet.is_moon)
	var submerged := weather.over_water
	var fraction := .20 if _preset>0 else .30
	environment.fog_density = (.000026 + low*.000019) * air + front_density*fraction
	# Keep the far cloud layer and the far terrain at the same optical depth.
	# The GPU integrates the moving part through the actual view volume.
	aerosol_density = (1.-fraction)*front_density*(1.+_dust*.94+immersion*2.7)
	aerosol.visible = not submerged and aerosol_density>.000006
	if aerosol.visible:
		aerosol.global_position = camera.global_position
		air_material.set_shader_parameter("up",up)
		air_material.set_shader_parameter("origin",eye)
		air_material.set_shader_parameter("drift",_drift)
		air_material.set_shader_parameter("sun",sunlight)
		air_material.set_shader_parameter("illumination",day)
		air_material.set_shader_parameter("sunlight",radiance)
		air_material.set_shader_parameter("mineral",_dust)
		air_material.set_shader_parameter("immersed",immersion)
		air_material.set_shader_parameter("overcast",cloud)
		air_material.set_shader_parameter("water_height",altitude-planet.ocean_level)
		air_material.set_shader_parameter("scattering",aerosol_density)
		air_material.set_shader_parameter("haze",mist_radiance)
	var shafts := _shafts and not planet.is_moon and not submerged and shallow>.01
	if environment.volumetric_fog_enabled!=shafts:
		environment.volumetric_fog_enabled = shafts
	if shafts:
		environment.volumetric_fog_density = (.00021+.00047*low+.00054*cloud)*shallow
	if submerged:
		# The liquid shader integrates absorption, caustics and in-scattering
		# along each submerged ray. Only a trace of silt remains here.
		environment.fog_density = .0028*smoothstep(.16,2.4,weather.water_depth)
		environment.fog_light_color = Color(.028,.22,.265)
