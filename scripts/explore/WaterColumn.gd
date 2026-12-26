class_name WaterColumn
extends MultiMeshInstance3D
## Suspended plankton and gas released by a pressure suit. Each vent is stored
## relative to the planet, never in the current camera or floating origin.
const SIDE := 14.
const VENTS := 3
const PER_RELEASE := 44
var _material := ShaderMaterial.new()
var _phase := Vector3.ZERO
var _last_eye := Vector3.ZERO
var _origins := PackedVector3Array()
var _ages := PackedFloat32Array()
var _velocities := PackedVector3Array()
var _emissions := PackedVector4Array()
var _offset := 0
var _breaths := 0
var _used := 0

func _ready() -> void:
	name = "SubmergedMotes"
	visible = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cloud := MultiMesh.new()
	cloud.transform_format = MultiMesh.TRANSFORM_3D
	cloud.use_custom_data = true
	var total: int = [320,650,1140,1780,2430][int(Game.settings.preset)]
	cloud.instance_count = total+VENTS*PER_RELEASE
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	cloud.mesh = mesh
	cloud.custom_aabb = AABB(-Vector3.ONE*11.,Vector3.ONE*22.)
	var random := RandomNumberGenerator.new()
	random.seed = 95087
	for i in cloud.instance_count:
		cloud.set_instance_transform(i,Transform3D.IDENTITY)
		cloud.set_instance_custom_data(i,Color(random.randf(),random.randf(),random.randf(),random.randf()))
	multimesh = cloud
	_material.shader = preload("res://shaders/explore/water_column.gdshader")
	_material.render_priority = 11
	material_override = _material
	_origins.resize(VENTS)
	_velocities.resize(VENTS)
	_emissions.resize(VENTS)
	_ages.resize(VENTS)
	_ages.fill(91.)

func tick(dt: float, world: ExploreWorld, eye: Vector3) -> void:
	var pilot := world.astronaut
	var wet := world.weather.over_water
	var count: int = world.soundscape.event_count.get("regulator",0) if world.soundscape else 0
	if _breaths!=count and pilot!=null and pilot.swimming and pilot.water.eye_depth>.18:
		var side := 1. if count%2==0 else -1.
		_origins[_offset] = pilot.to_global(Vector3(side*.236,1.337,-.173))-world.active_body.global_position
		_velocities[_offset] = pilot.global_basis*Vector3(side*.37,.048,-.26)+pilot.velocity*.26
		_ages[_offset] = 0.
		_offset = (_offset+1)%VENTS
		_used += 1
	_breaths = count
	var frame := PlanetDefinition.tangent_frame(eye.normalized())
	var shift := eye-_last_eye
	_last_eye = eye
	if shift.length_squared()>135.*135.: _ages.fill(91.)
	for i in VENTS: _ages[i] += dt
	visible = wet
	if not wet: return
	var rotation := frame.transposed()
	_phase = (_phase-rotation*shift+Vector3(.044,-.021,.031)*dt).posmod(SIDE)
	global_transform = Transform3D(frame,world.camera.global_position)
	for i in VENTS:
		var age := _ages[i]
		var point := rotation*(_origins[i]-eye+_velocities[i]*(1.-exp(-2.2*age))*.68)
		if age>6.5 or point.length_squared()>140.: point = Vector3(0,98.,0)
		_emissions[i] = Vector4(point.x,point.y,point.z,age)
	_material.set_shader_parameter("breathe",_emissions)
	_material.set_shader_parameter("phase",_phase)
	_material.set_shader_parameter("water",world.weather.water_depth)
	_material.set_shader_parameter("light",world.lighting.day)
	_material.set_shader_parameter("elapsed",world.weather.clock)
	_material.set_shader_parameter("flash",pilot!=null and pilot.flashlight.visible and not world.survey_camera.active())
