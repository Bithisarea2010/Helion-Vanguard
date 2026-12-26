class_name StormCell
extends Node3D
## A branched leader with a return stroke and a travelling pressure wave.
## The discharge is anchored to the planet, including during an origin rebase.
var strokes := 0
var reports := 0
var strength := 0.
var delay := 0.
var distance := 0.
var _age := 10.
var _next := 3.
var _anchor := Vector3.ZERO
var _up := Vector3.UP
var _mesh := MeshInstance3D.new()
var _light := OmniLight3D.new()
var _mat := ShaderMaterial.new()
var _sound := AudioStreamPlayer.new()
var _rng := RandomNumberGenerator.new()
var _points := PackedVector3Array()
var _indices := PackedInt32Array()
var _uv := PackedVector2Array()

func _ready() -> void:
	name = "StormCell"
	_rng.seed = 27013317
	_mat.shader = preload("res://shaders/explore/discharge.gdshader")
	_mat.render_priority = 4
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.material_override = _mat
	_mesh.visible = false
	add_child(_mesh)
	_light.visible = false
	_light.light_cull_mask = 1 | 4 | PathfinderMotion.HELMET_LAYER
	_light.light_color = Color(.67,.77,1.)
	_light.omni_range = 1300.
	_light.omni_attenuation = .78
	add_child(_light)
	_sound.stream = preload("res://assets/audio/explore/thunder.wav")
	_sound.bus = "Ambience"
	add_child(_sound)
	add_to_group("expedition_audio")

func shutdown_audio() -> void:
	_sound.stop()

func tick(dt: float, world: ExploreWorld, eye: Vector3, storm: bool, sheltered: bool) -> float:
	var body := world.active_body
	var altitude := eye.length()-body.definition.radius
	if body.definition.is_moon or altitude > 4600.0:
		_next = 3.
		_age = 10.
		if delay > 0. or _sound.playing: _sound.stop()
		delay = 0.
	if delay > 0.:
		delay = maxf(0.,delay-dt)
		if delay <= 0.:
			_sound.volume_db = -4. - 12.*log(maxf(1.,distance/450.)) - (9. if sheltered else 0.)
			_sound.pitch_scale = _rng.randf_range(.85,1.08)
			_sound.play()
			reports += 1
	_age += dt
	if storm and altitude < 1800. and altitude >= body.definition.ocean_level:
		_next -= dt
		if _next <= 0.:
			strike(body,eye,world.camera)
			_next = _rng.randf_range(8.7,16.3)
	strength = 0.
	if _age < .69:
		var factor := float(Game.settings.flash_intensity)
		var pulse := .94*exp(-_age*7.) + .33*exp(-absf(_age-.17)*24.)
		strength = minf(1.,pulse)*factor
		position = body.position+_anchor
		_light.position = _up*156.
		_light.light_energy = strength*13.4
		_mat.set_shader_parameter("strength",strength)
	_light.visible = strength>.019
	_mesh.visible = strength>.014
	return strength

func strike(body: ExpeditionBody, eye: Vector3, camera: Camera3D) -> void:
	var up := eye.normalized()
	var forward := -camera.global_basis.z.slide(up)
	if forward.length_squared()<.001: forward = -PlanetDefinition.tangent_frame(up).z
	var azimuth := _rng.randf_range(-.49,.49) if strokes%3 != 2 else _rng.randf_range(-PI,PI)
	forward = forward.normalized().rotated(up,azimuth)
	var target := eye + forward*_rng.randf_range(455.,1050.)
	_up = target.normalized()
	var base := body.definition.ground_at(body.sampler,_up)
	_anchor = _up*(body.definition.radius+base)
	distance = eye.distance_to(_anchor)
	delay = distance/343.
	_age = 0.
	strokes += 1
	_points.clear()
	_uv.clear()
	_indices.clear()
	var frame := PlanetDefinition.tangent_frame(_up)
	var right := forward.cross(_up).normalized()
	var tip := _up * maxf(180.,1880.-base) + frame.x*_rng.randf_range(-170.,170.)
	_branch(tip,-_up*4.,right,frame,5.9,0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	_mesh.mesh = mesh

func _branch(start: Vector3, end: Vector3, right: Vector3, frame: Basis, width: float, level: int) -> void:
	var count := [91,23,10][level] as int
	var point := start
	var jitter := start.distance_to(end)/float(count)
	var n := _points.size()
	for i in range(count+1):
		var progress := float(i)/count
		if i>0 and i<count:
			point += (end-point)/float(count-i+1)
			point += (frame.x*_rng.randf_range(-.83,.83)+frame.z*_rng.randf_range(-1.,1.))*jitter*minf(1.,(count-i)*.24)
		elif i==count: point = end
		var thick := width * (1.-.7*progress if level>0 else 1.-.27*progress)
		_points.append(point-right*thick)
		_points.append(point+right*thick)
		_uv.append(Vector2(0.,width/5.9))
		_uv.append(Vector2(1.,width/5.9))
		if i==0: continue
		_indices.append_array(PackedInt32Array([n,n+1,n+2,n+2,n+1,n+3]))
		n+=2
	if level>=2: return
	var first := n-2*count
	for j in (11 if level==0 else 2):
		var k := first+2*_rng.randi_range(1,count-2)
		var a := (_points[k]+_points[k+1])*.5
		var reach := minf(a.dot(frame.y)*.87,jitter*_rng.randf_range(4.,16.))
		if reach<20.: continue
		var b := a + (right*_rng.randf_range(.5,1.7)*(1. if j%2==0 else -1.)-frame.y)*reach
		_branch(a,b,right,frame,width*.37,level+1)
