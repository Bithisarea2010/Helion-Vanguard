class_name ReefEncounter
extends Node3D
## A small feeding ground on Elysian's continental shelf. The shore datum is
## 184 m along the valley and 14 m to port. All simulation runs in this local
## frame, away from planet-scale coordinates and independent of world rebases.
const RAY := preload("res://assets/models/explore/reef/moonveil.glb")
const SHOAL := preload("res://assets/models/explore/reef/sunfin.glb")
const SKIN := preload("res://shaders/explore/reef_fauna.gdshader")
const SCHOOL_SIZE := [10,16,24,36,48]
const STUDY := 7.6
const ECHO := preload("res://assets/models/explore/reef/echo_array.glb")
var receiver: Node3D
var transducer: Node3D
var link_signal: OmniLight3D
var connected := false
var ray: MeshInstance3D
var shoal: MultiMeshInstance3D
var creatures := 0
var _planet: PlanetDefinition
var _ground: PlanetSampler
var _fin: ShaderMaterial
var _gill: ShaderMaterial
var _batch: MultiMesh
var _positions := PackedVector3Array()
var _velocity := PackedVector3Array()
var _rest := PackedVector3Array()
var _attitudes: Array[Basis] = []
var _avoidance := PackedVector3Array()
var _motion := 0.
var _lap := PI
var _evade := Vector3.ZERO
var _flee := Vector3.ZERO
var _stroke := .0
var _step := 0.
var _leader_speed := 1.81
var _suit := Vector3.INF
var _awake := false

func setup(planet: PlanetDefinition, sampler: PlanetSampler) -> void:
	name = "LinnetCove"
	_planet = planet
	_ground = sampler
	basis = sampler.survey_frame()
	position = (basis.y*planet.radius - basis.x*14. - basis.z*184.).normalized()*(planet.radius+planet.ocean_level)
	visible = false

func _material(mesh: Mesh, wide: bool) -> ShaderMaterial:
	var source := mesh.surface_get_material(0) as BaseMaterial3D
	var m := ShaderMaterial.new()
	m.shader = SKIN
	m.set_shader_parameter("skin",source.albedo_texture)
	m.set_shader_parameter("grain",source.normal_texture)
	m.set_shader_parameter("scales",source.roughness_texture)
	m.set_shader_parameter("moonveil",wide)
	return m

func _instantiate(kit: PackedScene) -> Mesh:
	var scene := kit.instantiate()
	var data := scene.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
	var mesh := data.mesh
	scene.free()
	return mesh

func _wake() -> void:
	_awake = true
	_instrument()
	ray = MeshInstance3D.new()
	ray.name = "Moonveil"
	add_child(ray)
	ray.mesh = _instantiate(RAY)
	_fin = _material(ray.mesh,true)
	ray.material_override = _fin
	ray.extra_cull_margin = .39
	ray.lod_bias = 3.2
	ray.position = _arc(_lap)
	ray.basis = Basis.looking_at(_arc(_lap+.003)-ray.position,Vector3.UP)
	shoal = MultiMeshInstance3D.new()
	shoal.name = "Sunfin"
	add_child(shoal)
	_batch = MultiMesh.new()
	_batch.transform_format = MultiMesh.TRANSFORM_3D
	_batch.use_custom_data = true
	_batch.mesh = _instantiate(SHOAL)
	_gill = _material(_batch.mesh,false)
	shoal.material_override = _gill
	shoal.multimesh = _batch
	shoal.extra_cull_margin = .19
	shoal.lod_bias = 2.
	creatures = SCHOOL_SIZE[int(Game.settings.preset)]
	_batch.instance_count = creatures
	_avoidance.resize(creatures)
	var rng := RandomNumberGenerator.new()
	rng.seed = _planet.wildlife_seed+701
	for i in creatures:
		var theta := float(i)*2.39996323
		var radius := sqrt((i+.5)/creatures)
		var home := Vector3(cos(theta)*radius*2.08,rng.randf_range(-.63,.63),sin(theta)*radius*2.89)
		var initial := _leader(i%2,0.)+home
		_positions.append(initial)
		_velocity.append(Vector3.FORWARD*.8)
		_rest.append(home)
		_attitudes.append(Basis.IDENTITY)
		_batch.set_instance_custom_data(i,Color(rng.randf()*TAU,rng.randf_range(-1.,1.),rng.randf(),rng.randf_range(.73,1.22)))
		_batch.set_instance_transform(i,Transform3D(Basis.IDENTITY,initial))

# A measured swimming speed, rather than a constant angular velocity,
# keeps the manta moving through the tight turns at both ends of the channel.
static func _arc(p: float) -> Vector3:
	return Vector3(5.25*sin(p)+1.85*sin(p*2.),-4.60-.95*sin(p*2.),-3.-14.*cos(p))

static func _leader(side: int, t: float) -> Vector3:
	var a := t*.101+side*PI
	return Vector3(3.61*sin(a*2.)+sin(a),-2.58+.32*sin(3.*a),1.85+13.54*cos(a))

func tick(dt: float, local_eye: Vector3, diver: Vector3, daylight: float) -> void:
	var range_sq := position.distance_squared_to(local_eye)
	visible = range_sq<104.*104. and local_eye.length()<_planet.radius+42.
	if not visible: return
	if not _awake: _wake()
	_suit = basis.transposed()*(diver-position) if diver!=Vector3.ZERO else Vector3.INF
	_step += minf(dt,.16)
	# Repulsion is sampled at 24–30 Hz. Integrate the visible poses at
	# display rate so photography at 60/120 Hz still follows a smooth body.
	var step := 1./30. if creatures>=24 else 1./24.
	while _step>=step:
		_choose_velocity(step)
		_step -= step
	var elapsed := minf(dt,.16)
	_motion += elapsed
	transducer.rotate_y(elapsed*(.37 if connected else .081))
	link_signal.light_color = Color(.32,1.,.75) if connected else Color(1.,.51,.13)
	var pulse := pow(.5+.5*cos(_motion*4.74),5.)
	link_signal.light_energy = (2.1 if connected else 1.1) + pulse*4.5
	_swim(elapsed)
	_fin.set_shader_parameter("muscle",_stroke)
	_fin.set_shader_parameter("time",_motion)
	_fin.set_shader_parameter("lunar",1.-daylight)
	_gill.set_shader_parameter("time",_motion)
	var blend := 1.-exp(-dt*9.3)
	for i in creatures:
		var v := _velocity[i]
		var orientation := _attitudes[i]
		if v.length_squared()>.004 and absf(v.normalized().y)<.998:
			var bank := clampf(orientation.x.dot(v)*.48,-.4,.4)
			var target := Basis.looking_at(v,Vector3.UP)*Basis(Vector3.BACK,bank)
			orientation = orientation.slerp(target,blend).orthonormalized()
			_attitudes[i] = orientation
		_positions[i] += v*elapsed
		var scale_factor := .97+.137*sin(i*57.81+.76)
		_batch.set_instance_transform(i,Transform3D(orientation.scaled(Vector3.ONE*scale_factor),_positions[i]))

func _swim(dt: float) -> void:
	var p := ray.position
	var direction := _arc(_lap+.01)-_arc(_lap)
	var length := maxf(direction.length()*100.,.5)
	var drift := Vector3.ZERO
	var wary := 0.
	if _suit.is_finite():
		var delta := p-_suit
		wary = 1.-smoothstep(1.59,4.87,delta.length())
		if wary>0.:
			var side := ray.basis.x
			var turn := 1. if side.dot(delta)>=0. else -1.
			drift = (side*turn*1.98+Vector3.UP*signf(delta.y)*.71)*wary
	_leader_speed = lerpf(_leader_speed,1.83+wary*.84,1.-exp(-dt*1.12))
	_lap = fposmod(_lap+dt*_leader_speed/length,TAU)
	_flee = _flee.move_toward(drift,dt*1.78)
	_evade = _evade.lerp(_flee,1.-exp(-dt*1.56))
	_stroke = fposmod(_stroke+dt*(2.27+wary*.84+.17*cos(_lap*3.)),TAU*100.)
	var q := _arc(_lap)+_evade
	if q.distance_squared_to(p)>1.e-10:
		var roll := clampf(ray.basis.x.dot((q-p).normalized())*.94,-.44,.44)
		var desired := Basis.looking_at(q-p,Vector3.UP)*Basis(Vector3.BACK,roll)
		ray.basis = ray.basis.slerp(desired,1.-exp(-dt*5.7)).orthonormalized()
		ray.position = q

func _choose_velocity(dt: float) -> void:
	_avoidance.fill(Vector3.ZERO)
	var leads := [_leader(0,_motion),_leader(1,_motion)]
	var ahead := [_leader(0,_motion+.22),_leader(1,_motion+.22)]
	for i in creatures:
		var p := _positions[i]
		# Each pair applies equal and opposite avoidance and alignment.
		for j in range(i):
			var delta := p-_positions[j]
			var d2 := delta.length_squared()
			if d2>1.3: continue
			var radial := maxf(.0,.57-d2)
			var dv := _velocity[i]-_velocity[j]
			var intercept := delta+dv*clampf(-delta.dot(dv)/maxf(.001,dv.length_squared()),0.,.31)
			var avoid := maxf(0.,.54-intercept.length())
			var adjust := delta*radial*4.85-dv*(1.3-d2)*.072+intercept.normalized()*avoid*8.46
			_avoidance[i] += adjust
			_avoidance[j] -= adjust
	for i in creatures:
		var p := _positions[i]
		var leader: Vector3 = leads[i%2]
		var v: Vector3 = (ahead[i%2]-leader)/.22
		var arc := _rest[i].rotated(Vector3.UP,sin(_motion*.29)*.65)
		var home := leader+arc+Vector3(.32*sin(_motion*.93+i),.095*sin(_motion*1.69+i),.38*cos(_motion*.78+i))
		var flow := v+(home-p).limit_length(2.4)*1.13+_avoidance[i]
		var away := p-ray.position
		flow += away.normalized()*(1.-smoothstep(.74,2.4,away.length()))*1.77
		var sprint := 0.
		if _suit.is_finite():
			away = p-_suit
			sprint = 1.-smoothstep(.34,2.71,away.length())
			flow += away.normalized()*sprint*3.4
		flow.y += clampf(-1.32-p.y,-.64,0.)*4.+maxf(0.,-3.68-p.y)*4.
		_velocity[i] = _velocity[i].move_toward(flow.limit_length(1.88+1.64*sprint),dt*(3.25+5.62*sprint))

func followable(eye: Vector3) -> bool:
	return _awake and visible and global_position.distance_to(eye)<64.

func nearest_sunfin(origin: Vector3) -> int:
	if not _awake: return -1
	var index := -1
	var nearest := INF
	var point := to_local(origin)
	for i in creatures:
		var d := point.distance_squared_to(_positions[i])
		if d<nearest:
			nearest = d
			index = i
	return index

func subject_pose(index: int) -> Transform3D:
	if not _awake or not visible: return Transform3D.IDENTITY
	if index<0: return ray.global_transform
	if index>=creatures: return Transform3D.IDENTITY
	return global_transform*Transform3D(_attitudes[index],_positions[index])

func _instrument() -> void:
	receiver = ECHO.instantiate()
	receiver.name = "EchoSeven"
	add_child(receiver)
	var ground := _ground.height(position.normalized())-_planet.ocean_level
	receiver.position = Vector3(0,ground,0)
	HullMaterial.apply(receiver,{"authored":true,"plate_scale":5.,"panel_detail":.173,"wear":.39,"grime":.42,"seam_depth":.12})
	transducer = receiver.find_child("Transducer",true,false) as Node3D
	transducer.position.y = 1.80
	link_signal = OmniLight3D.new()
	link_signal.position = Vector3(0,2.52,.42)
	link_signal.omni_range = 6.5
	link_signal.omni_attenuation = 1.57
	receiver.add_child(link_signal)
	var anchor := StaticBody3D.new()
	anchor.collision_layer = 16
	anchor.collision_mask = 4
	var collision := CollisionShape3D.new()
	var tube := CylinderShape3D.new()
	tube.radius = .64
	tube.height = 2.51
	collision.shape = tube
	collision.position.y = 1.21
	anchor.add_child(collision)
	receiver.add_child(anchor)

func signal_position() -> Vector3:
	if _awake: return receiver.to_global(Vector3(0,1.97,0))
	return to_global(Vector3(0,-10.28,0))

func in_range(pilot: AstronautController) -> bool:
	return _awake and pilot!=null and pilot.swimming and pilot.water.eye_depth>.65 and pilot.global_position.distance_to(signal_position())<STUDY
