class_name LocalPrecipitation
extends MultiMeshInstance3D
## A small, continuously wrapped volume of world-space precipitation. Keeping
## the phase in tangent space avoids GPU precision loss across origin shifts.
const WIDTH := 24.
var emitting := false
var material := ShaderMaterial.new()
var phase := Vector3.ZERO
var last_eye := Vector3.ZERO
var _kind := 0

func _ready() -> void:
	name = "Precipitation"
	visible = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cloud := MultiMesh.new()
	cloud.transform_format = MultiMesh.TRANSFORM_3D
	cloud.use_custom_data = true
	cloud.instance_count = [1800,3900,6200,9400,15400][int(Game.settings.preset)]
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	cloud.mesh = mesh
	cloud.custom_aabb = AABB(-Vector3.ONE*14., Vector3.ONE*28.)
	var rng := RandomNumberGenerator.new()
	rng.seed = 306
	for i in cloud.instance_count:
		cloud.set_instance_transform(i,Transform3D.IDENTITY)
		cloud.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
	multimesh = cloud
	material.shader = preload("res://shaders/explore/precipitation.gdshader")
	material.render_priority = 12
	material_override = material

func advect(dt: float, focus: Vector3, eye: Vector3, wind: Vector3, front: int, strength: float, light: float) -> void:
	emitting = strength > .015
	visible = emitting
	var shift := eye - last_eye
	last_eye = eye
	if not emitting: return
	if front in [4,5,6]: _kind = 0
	if front in [7,8]: _kind = 1
	if front == 9: _kind = 2
	var frame := PlanetDefinition.tangent_frame(eye.normalized())
	var fall: Vector3 = Vector3.DOWN * [18.,1.8,.34][_kind]
	var velocity: Vector3 = fall + frame.inverse()*wind*[.43,.57,.72][_kind]
	var relative: Vector3 = velocity
	if dt > 0. and shift.length_squared() < 400.:
		relative -= frame.inverse()*shift/dt
	phase = (phase + relative * dt).posmod(WIDTH)
	global_transform = Transform3D(frame,focus)
	material.set_shader_parameter("phase",phase)
	material.set_shader_parameter("fall",relative.limit_length(140.))
	material.set_shader_parameter("illumination",light)
	material.set_shader_parameter("amount",strength)
	material.set_shader_parameter("kind",_kind)
