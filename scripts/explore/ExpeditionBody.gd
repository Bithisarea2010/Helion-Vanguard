class_name ExpeditionBody
extends Node3D
## Planet-local render and collision frame. All distant bodies use the same
## geometry as their local landing sites. Nothing swaps to a surface scene.
var definition: PlanetDefinition
var port: MeridianPort
var sampler: PlanetSampler
var terrain: TerrainStreamer
var vegetation: VegetationStreamer
var mission: SurveyMission
var colony: CoastalWildlife
var reef: ReefEncounter
var garden: ReefGarden
var ocean: MeshInstance3D
var dynamics: OceanDynamics
var aurora: PolarLights
var cloud_shell: MeshInstance3D
var atmosphere: MeshInstance3D
var is_arid := false
var visual_cover := 0.0
var _volume: ImageTexture3D
var _quality := 1
var _was_active := false
var _moon := false

func setup(planet: PlanetDefinition, volume: ImageTexture3D) -> void:
	definition = planet
	sampler = PlanetSampler.new(planet)
	_quality = int(Game.settings.preset)
	_volume = volume
	_moon = planet.is_moon
	is_arid = planet.id == "vesper"
	name = planet.display_name.capitalize()
	terrain = TerrainStreamer.new()
	terrain.name = name + "Terrain"
	add_child(terrain)
	terrain.setup(planet)
	terrain.material.set_shader_parameter("cloud_noise", volume)
	vegetation = VegetationStreamer.new()
	vegetation.name = "BiomeVegetation"
	add_child(vegetation)
	vegetation.setup(planet)
	vegetation.visible = false
	if planet.id == "elysian":
		colony = CoastalWildlife.new()
		add_child(colony)
		colony.setup(planet,sampler)
		reef = ReefEncounter.new()
		add_child(reef)
		reef.setup(planet,sampler)
		garden = ReefGarden.new()
		add_child(garden)
		garden.setup(planet,sampler)
	if _moon: return
	aurora = PolarLights.new()
	add_child(aurora)
	aurora.setup(planet,volume,_quality)
	ocean = _shell("LiquidSurface", planet.radius + planet.ocean_level, preload("res://shaders/explore/water.gdshader"), 160, -8)
	terrain.bind_relief(ocean.material_override as ShaderMaterial)
	dynamics = OceanDynamics.new(definition,sampler,ocean.material_override as ShaderMaterial)
	(ocean.material_override as ShaderMaterial).set_shader_parameter("radius",planet.radius+planet.ocean_level)
	cloud_shell = _shell("WeatherVolume", planet.radius+3100.,preload("res://shaders/explore/clouds.gdshader"),128,-6)
	atmosphere = _shell("ScatteringVolume", planet.radius+planet.atmosphere_height+160.,preload("res://shaders/explore/limb.gdshader"),128,-5)
	(atmosphere.material_override as ShaderMaterial).set_shader_parameter("top", planet.atmosphere_height)

func _shell(label: String, r: float, shader: Shader, segments: int, priority: int) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r*2.0
	mesh.radial_segments = segments
	mesh.rings = segments/2
	node.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.render_priority = priority
	mat.set_shader_parameter("cloud_noise", _volume)
	mat.set_shader_parameter("radius", definition.radius)
	mat.set_shader_parameter("arid", 1.0 if is_arid else 0.0)
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

func stream(focus: Vector3, dt: float, active: bool) -> void:
	var local := focus - position
	terrain.update_stream(local,dt)
	if active or _was_active:
		vegetation.update_stream(local,dt)
		if not active:
			vegetation.visible = false
			if colony: colony.visible = false
			if reef: reef.visible = false
			if garden: garden.visible = false
	_was_active = active

func illuminate(camera: Camera3D, sky: ExpeditionLighting, weather: WeatherSystem, active: bool) -> void:
	var eye := camera.global_position - global_position
	var altitude := eye.length() - definition.radius
	visual_cover = 0.0 if _moon else (weather.values.x if active else definition.cloud_coverage)
	if is_arid: visual_cover *= .74
	var mat := terrain.material
	mat.set_shader_parameter("sun_direction", sky.sunlight)
	mat.set_shader_parameter("coverage", visual_cover)
	mat.set_shader_parameter("cloud_time",weather.clock)
	mat.set_shader_parameter("haze_strength", .76 if not _moon else 0.)
	mat.set_shader_parameter("haze_color", Vector3(.43,.239,.155) if is_arid else Vector3(.27,.42,.61))
	mat.set_shader_parameter("wetness", weather.wetness if active and not _moon else 0.0)
	vegetation.rock_material.set_shader_parameter("wetness", weather.wetness if active and not _moon else 0.0)
	vegetation.material.set_shader_parameter("sun_direction", sky.sunlight)
	vegetation.material.set_shader_parameter("wetness", weather.wetness if active and not _moon else 0.0)
	vegetation.material.set_shader_parameter("wind_strength", weather.values.w/12.0 if not _moon else 0.0)
	if _moon: return
	aurora.illuminate(sky.sunlight,weather.clock,active,altitude,visual_cover,sky.day)
	atmosphere.visible = altitude > 980.
	cloud_shell.visible = not active or not weather.over_water
	var sun_rgb := sky.radiance if active else Vector3(1.,.91,.78)
	var quality_samples: int = [5,8,13,20,36][_quality] if active else 5
	var cloud := cloud_shell.material_override as ShaderMaterial
	var limb := atmosphere.material_override as ShaderMaterial
	var water := ocean.material_override as ShaderMaterial
	# The camera can see both sides of the waterline in a swell. Composite
	# the cloud layer first near the surface so it cannot wash over the bed.
	var priority := (-5 if altitude<definition.ocean_level+1. else -8) if active else -24
	if water.render_priority!=priority: water.render_priority = priority
	if (cloud.render_priority == -6) != active:
		cloud.render_priority = -6 if active else -23
		limb.render_priority = -5 if active else -22
	cloud.set_shader_parameter("foreground",0. if active else sky.foreground_density*.35)
	limb.set_shader_parameter("foreground",0. if active else sky.foreground_density)
	cloud.set_shader_parameter("coverage", visual_cover)
	cloud.set_shader_parameter("sunlight_color",sun_rgb)
	cloud.set_shader_parameter("samples",quality_samples)
	cloud.set_shader_parameter("flash",weather.lightning if active else 0.)
	for shell in [ocean, cloud_shell, atmosphere]:
		var shader_mat: ShaderMaterial = shell.material_override
		shader_mat.set_shader_parameter("eye", eye)
		shader_mat.set_shader_parameter("cloud_time",weather.clock)
		shader_mat.set_shader_parameter("sun_direction", sky.sunlight)
	water.set_shader_parameter("mist_density",sky.environment.fog_density if active else 0.)
	water.set_shader_parameter("mist_radiance",sky.mist_radiance)
	water.set_shader_parameter("wind_strength",clampf(weather.values.w/12.,0.35,2.4) if active else 0.65)
	water.set_shader_parameter("sunlight_color",sun_rgb)
	water.set_shader_parameter("coverage",visual_cover)
	water.set_shader_parameter("quality",_quality if active else 0)

func waterline(local: Vector3) -> float:
	if _moon: return -INF
	if absf(local.length()-definition.radius-definition.ocean_level)>3.3: return definition.ocean_level
	return dynamics.surface_height(local)

func disturb(dt: float, eye: Vector3, pilot: AstronautController, ship: ExploreShip) -> void:
	if _moon: return
	var on_foot := pilot!=null and not pilot.inside
	var boots := pilot.global_position-global_position if on_foot else Vector3.ZERO
	var movement := pilot.velocity if on_foot else Vector3.ZERO
	var pose := Transform3D(ship.global_basis,ship.global_position-global_position)
	var wash := 0. if ship.landed or ship.berthed else clampf(.27*ship.gear_extension+.81*ship.lift_thrust+(.14 if ship.assist else 0.),0.,1.)
	dynamics.tick(dt,eye,boots,movement,pose,ship.velocity,wash,ExploreShip.LIFT_PORTS.get(ship.ship_id,ExploreShip.LIFT_PORTS.shared))
