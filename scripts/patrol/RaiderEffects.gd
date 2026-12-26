extends Node3D
## Two instanced draws for all incandescent streaks and flying armour.
## Every stored position is local to the rebasing wing. No world-space
## particle simulation, independent timers or physical debris can survive
## an encounter reset.

const Raider := preload("res://scripts/patrol/RaiderFlight.gd")
const TRACER := preload("res://shaders/tracer.gdshader")
const FIRE := preload("res://shaders/fireball.gdshader")
const AMBER := Color(1.,.186,.026)

class Ember:
	var point: Vector3
	var speed: Vector3
	var spin: Vector3
	var size: Vector3
	var tint: Color
	var intensity: float
	var life: float
	var age := 0.
	var fragment := false

class Puff:
	var point: Vector3
	var speed: Vector3
	var duration: float
	var extent: float
	var age: float
	var skin: ShaderMaterial
	var volume: MeshInstance3D

class Handoff:
	var model: Node3D
	var velocity: Vector3
	var axis: Vector3
	var timer: float
	var scale: float

class Parcel:
	var p: Vector3
	var v: Vector3
	var age := 0.

var _hot: MultiMesh
var _plates: MultiMesh
var _debris: Array[Ember] = []
var _puffs: Array[Puff] = []
var _hulks: Array[Handoff] = []
var _wakes: Dictionary = {}
var _light_count := 0
var _shard_count := 0
var _rng := RandomNumberGenerator.new()
var _detail := 2

func _ready() -> void:
	_detail = clampi(int(Game.settings.preset),0,4)
	_rng.seed = 910394
	var capsule := CapsuleMesh.new()
	capsule.radius = .21
	capsule.height = 1.
	capsule.radial_segments = 8
	capsule.rings = 2
	var mat := ShaderMaterial.new()
	mat.shader = TRACER
	capsule.material = mat
	_hot = _batch(capsule,448,true)
	var plate := PrismMesh.new()
	plate.size = Vector3.ONE
	plate.left_to_right = .24
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.metallic = .48
	metal.roughness = .56
	metal.cull_mode = BaseMaterial3D.CULL_DISABLED
	plate.material = metal
	_plates = _batch(plate,72,false)

func _batch(mesh: Mesh, count: int, hot: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = hot
	mm.use_colors = not hot
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var draw := MultiMeshInstance3D.new()
	draw.multimesh = mm
	draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(draw)
	return mm

func reset() -> void:
	for cloud in _puffs: cloud.volume.free()
	for wreck in _hulks: wreck.model.free()
	_hulks.clear()
	_puffs.clear()
	_debris.clear()
	_wakes.clear()
	_hot.visible_instance_count = 0
	_plates.visible_instance_count = 0

func fading() -> bool:
	return not _hulks.is_empty() or not _puffs.is_empty() or not _debris.is_empty() or _light_count>0 or _shard_count>0

func begin_frame(dt: float, pilot: Vector3) -> void:
	_light_count = 0
	_shard_count = 0
	# Keep the draw bounds local to the action after a long transfer.
	var region := AABB(to_local(pilot)-Vector3.ONE*3600.,Vector3.ONE*7200.)
	_hot.custom_aabb = region
	_plates.custom_aabb = region
	for i in range(_hulks.size()-1,-1,-1):
		var wreck := _hulks[i]
		wreck.timer -= dt
		wreck.model.position += wreck.velocity*dt
		wreck.model.rotate(wreck.axis,dt*4.4)
		if wreck.timer<=0.:
			var point := wreck.model.position
			_disintegrate(point,wreck.velocity,wreck.scale)
			wreck.model.free()
			_hulks.remove_at(i)

func finish_frame(dt: float) -> void:
	for i in range(_debris.size()-1,-1,-1):
		var bit := _debris[i]
		bit.age += dt
		if bit.age>=bit.life:
			_debris.remove_at(i)
			continue
		var fade := 1.-bit.age/bit.life
		bit.point += bit.speed*dt
		if bit.fragment:
			if _shard_count>=_plates.instance_count: continue
			var turn := Basis(bit.spin,bit.age*bit.intensity)*Basis.from_scale(bit.size*minf(1.,fade*4.))
			_plates.set_instance_transform(_shard_count,Transform3D(turn,bit.point))
			_plates.set_instance_color(_shard_count,bit.tint)
			_shard_count += 1
		else:
			var streak := bit.spin * (bit.size.z*(.33+.67*fade))
			stroke(bit.point,bit.point-streak,bit.size.x*fade,bit.tint,bit.intensity*fade)
	for i in range(_puffs.size()-1,-1,-1):
		var cloud := _puffs[i]
		cloud.age += dt
		cloud.point += cloud.speed*dt
		if cloud.age>=cloud.duration:
			cloud.volume.free()
			_puffs.remove_at(i)
			continue
		if cloud.age<0.: continue
		cloud.volume.visible = true
		cloud.volume.position = cloud.point
		var t := cloud.age/cloud.duration
		cloud.skin.set_shader_parameter("life",t)
		cloud.volume.scale = Vector3.ONE*cloud.extent*(1.-.86*exp(-5.4*t))
	_hot.visible_instance_count = _light_count
	_plates.visible_instance_count = _shard_count

func stroke(a: Vector3, b: Vector3, radius: float, tint: Color, power: float) -> void:
	if _light_count>=_hot.instance_count or radius<.008 or power<.009: return
	var delta := b-a
	var length := delta.length()
	if length<.01: return
	var dir := delta/length
	var right := dir.cross(Vector3.UP if absf(dir.y)<.9 else Vector3.RIGHT).normalized()
	var width := radius/.21
	var basis_line := Basis(right*width,delta,right.cross(dir)*width)
	_hot.set_instance_transform(_light_count,Transform3D(basis_line,(a+b)*.5))
	_hot.set_instance_custom_data(_light_count,Color(tint.r,tint.g,tint.b,power))
	_light_count += 1

func wake(f: Raider, dt: float, range_m: float) -> void:
	var key := f.get_instance_id()
	if range_m>2200.:
		_wakes.erase(key)
		return
	if not _wakes.has(key): _wakes[key] = [[],[]]
	var tracks: Array = _wakes[key]
	var vent := f.exhaust
	var heat := f.entry
	var span := lerpf(.26,.45,vent)+heat*.12
	var tint := AMBER.lerp(Color(1.,.48,.21),heat)
	var step_time := [.077,.055,.041,.035,.031][_detail] as float
	var emit := f.wake_clock<=0.
	if emit: f.wake_clock = maxf(step_time+f.wake_clock,.001)
	for k in 2:
		var track: Array = tracks[k]
		var nozzle := f.transform * f.sockets[k]
		var last := nozzle + f.basis.z*1.6
		# Expelled gas retains most of the ship's inertial velocity. Heating
		# broadens the atmospheric wake as its edge entrains local air.
		for i in range(track.size()-1,-1,-1):
			var parcel := track[i] as Parcel
			parcel.age += dt
			parcel.p += parcel.v*dt
			var age := parcel.age/span
			if age>=1. or parcel.p.distance_squared_to(nozzle)>22500.:
				track.remove_at(i)
				continue
			var width := (.32+.19*vent+.43*heat)*(1.-age*.67)
			var intensity := (.64+vent*.37)*(1.-age)*(1.-age)
			stroke(last,parcel.p,width,tint,intensity)
			last = parcel.p
		if emit:
			var parcel := Parcel.new()
			parcel.p = nozzle
			parcel.v = f.velocity*lerpf(.91,.67,heat)+f.basis.z*(73.+vent*55.)
			track.append(parcel)
	if f.health<f.max_health*.37 and f.leak_time<=0.:
		f.leak_time = _rng.randf_range(.135,.29)
		var rear := f.transform*f.sockets[0]
		_puff(rear,f.velocity*.87,1.8,.46,1.1)
		_spall(rear,f.velocity,f.basis.z,4,false)

func impact(f: Raider, point: Vector3) -> void:
	if f.hit_clock>0.: return
	f.hit_clock = .056
	var local_point := to_local(point)
	var normal := f.position.direction_to(local_point)
	if normal.length_squared()<.2: normal = f.basis.y
	_spall(local_point,f.velocity,normal,5+_detail*2,false)
	_puff(local_point,f.velocity,.96,.163,2.1)

func breach(f: Raider) -> void:
	_wakes.erase(f.get_instance_id())
	var wreck := Handoff.new()
	wreck.scale = f.hit_radius/7.
	wreck.velocity = f.velocity
	wreck.axis = Vector3(_rng.randf_range(-1.,1.),.56,_rng.randf_range(-1.,1.)).normalized()
	wreck.timer = _rng.randf_range(.24,.45)
	wreck.model = f.model
	wreck.model.reparent(self,true)
	_hulks.append(wreck)
	_spall(f.position,f.velocity,f.basis.y,14,false)
	_puff(f.position,f.velocity,4.4*wreck.scale,.38,3.8)
	_puff(f.transform*f.sockets[0],f.velocity,3.8*wreck.scale,.52,1.8,.095)
	AudioMgr.play_3d("explosion_small",f.global_position,-3.,1.16,1550.)

func _disintegrate(at: Vector3, speed: Vector3, scale_m: float) -> void:
	_puff(at,speed,13.7*scale_m,.91,2.45)
	_spall(at,speed,Vector3.ZERO,17+_detail*6,false)
	_spall(at,speed,Vector3.ZERO,7+_detail*3,true)
	for j in 2+mini(2,_detail):
		var offset := Vector3(_rng.randf_range(-1.,1.),_rng.randf_range(-1.,1.),
				_rng.randf_range(-1.,1.)).normalized()
		_puff(at+offset*4.6*scale_m,speed+offset*8.2,7.3*scale_m,.72,1.65,.064*j)
	AudioMgr.play_3d("explosion_big",to_global(at),.0,.90,2800.)

func _spall(at: Vector3, speed: Vector3, normal: Vector3, count: int, solid: bool) -> void:
	for j in count:
		if _debris.size()>=164: break
		var bit := Ember.new()
		bit.fragment = solid
		var radial := Vector3(_rng.randf_range(-1.,1.),_rng.randf_range(-1.,1.),
				_rng.randf_range(-1.,1.)).normalized()
		bit.spin = (radial+normal*.69).normalized()
		bit.point = at
		bit.speed = speed + bit.spin*_rng.randf_range(13.,47.)
		if solid:
			bit.size = Vector3(_rng.randf_range(.4,2.2),_rng.randf_range(.12,.48),_rng.randf_range(.47,3.3))
			bit.tint = Color(.48,.16,.10) if j%3==0 else Color(.36,.40,.48)
			bit.life = _rng.randf_range(1.6,3.3)
			bit.intensity = _rng.randf_range(2.,11.)
		else:
			bit.size = Vector3(_rng.randf_range(.065,.19),.0,_rng.randf_range(.67,3.75))
			bit.tint = AMBER.lerp(Color(1.,.88,.42),_rng.randf())
			bit.life = _rng.randf_range(.21,.98)
			bit.intensity = _rng.randf_range(1.5,4.)
		_debris.append(bit)

func _puff(at: Vector3, speed: Vector3, radius: float, duration: float, power: float,
		delay := 0.) -> void:
	if _puffs.size()>=24: return
	var cloud := Puff.new()
	cloud.point = at
	cloud.speed = speed
	cloud.extent = radius
	cloud.duration = duration
	cloud.age = -delay
	cloud.skin = ShaderMaterial.new()
	cloud.skin.shader = FIRE
	cloud.skin.set_shader_parameter("seed",_rng.randf_range(.0,40.))
	cloud.skin.set_shader_parameter("intensity",power)
	cloud.volume = MeshInstance3D.new()
	cloud.volume.mesh = FX.ball_mesh()
	cloud.volume.material_override = cloud.skin
	cloud.volume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloud.volume.visible = false
	cloud.volume.extra_cull_margin = radius*.5
	add_child(cloud.volume)
	_puffs.append(cloud)
