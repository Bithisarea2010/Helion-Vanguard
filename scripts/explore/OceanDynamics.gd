class_name OceanDynamics
extends RefCounted
## The expedition clock drives dispersion, swash, footfalls and nozzle pressure.
## All positions are relative to the planet, so rebasing the world leaves the
## disturbance at the same place on the water. One instance per liquid body.
const MAX_PULSES := 8
const MAX_JETS := 4
const DEFAULT_PORTS := [Vector4(1.42,-1.68,.87,.14),Vector4(1.42,-1.70,-.44,.21)]
const PERIOD := 256.
const WAVE_NUMBER := TAU/PERIOD

static var _foam: ImageTexture

var _planet: PlanetDefinition
var _terrain: PlanetSampler
var _surface: ShaderMaterial
var _radius: float
var _time := 0.
var _wind := .72
var _frame: Basis
var _basin := false
var _events := PackedVector4Array()
var _profiles := PackedVector2Array()
var _count := 0
var _jets := PackedVector4Array()
var _jet_count := 0
var _pressure := 0.
var _pilot_wait := 0.
var _blast_wait := 0.
var _last_boot := Vector3.ZERO
var _last_blast := Vector3.ZERO
var _foot := 1.
var _contact := false
var _last_height := 0.

func _init(definition: PlanetDefinition, sampler: PlanetSampler, surface: ShaderMaterial) -> void:
	_planet = definition
	_terrain = sampler
	_surface = surface
	_radius = definition.radius + definition.ocean_level
	_frame = sampler.survey_frame()
	_basin = surface.get_shader_parameter("has_basin") == true
	_events.resize(MAX_PULSES)
	_profiles.resize(MAX_PULSES)
	_jets.resize(MAX_JETS)
	_surface.set_shader_parameter("liquid_dynamics",true)
	_surface.set_shader_parameter("ocean_gravity",definition.surface_gravity)
	_surface.set_shader_parameter("breaker_data",_breaker_texture())

static func _breaker_texture() -> ImageTexture:
	if not _foam:
		var data := preload("res://assets/textures/explore/breakers.res") as Image
		_foam = ImageTexture.create_from_image(data)
	return _foam

func tick(dt: float, local_eye: Vector3, local_pilot: Vector3, pilot_velocity: Vector3,
		local_ship: Transform3D, ship_velocity: Vector3, lift: float, ports: Array = []) -> void:
	var clock_value: Variant = _surface.get_shader_parameter("cloud_time")
	var wind_value: Variant = _surface.get_shader_parameter("wind_strength")
	var now := float(clock_value) if clock_value != null else _time + dt
	_wind = clampf(.31 + .64*(float(wind_value) if wind_value != null else .65),.38,1.96)
	var elapsed := maxf(dt,now-_time)
	if elapsed>3.5 or now<_time:
		# A return from another planetary frame cannot leave a stationary wake.
		_count = 0
		_last_boot = Vector3.ZERO
		_last_blast = Vector3.ZERO
		_contact = false
		_blast_wait = 0.
		_pilot_wait = 0.
		_foot = 1.
		_last_height = 0.
	_time = now
	_expire(elapsed)
	_pilot(dt,local_pilot,pilot_velocity)
	_downwash(dt,local_ship,ship_velocity,lift,ports)
	_surface.set_shader_parameter("pulse_count",_count)
	if _count:
		_surface.set_shader_parameter("pulses",_events)
		_surface.set_shader_parameter("pulse_profiles",_profiles)
	_surface.set_shader_parameter("jet_count",_jet_count)
	if _jet_count:
		_surface.set_shader_parameter("jets",_jets)
		_surface.set_shader_parameter("jet_power",_pressure)
	var level := 0.
	if absf(local_eye.length()-_radius)<2.5:
		level = surface_height(local_eye) - _planet.ocean_level
	_surface.set_shader_parameter("camera_level",level)

func _expire(elapsed: float) -> void:
	var keep := 0
	for i in _count:
		var event := _events[i]
		event.w += elapsed
		if event.w >= 2.85: continue
		_events[keep] = event
		if keep != i: _profiles[keep] = _profiles[i]
		keep += 1
	_count = keep

func _pulse(at: Vector3, strength: float, scale: float) -> void:
	var i := _count
	if i == MAX_PULSES:
		i = 0
		for j in range(1,MAX_PULSES):
			if _events[j].w > _events[i].w: i = j
	else: _count += 1
	var center := at.normalized()*_radius
	_events[i] = Vector4(center.x,center.y,center.z,0.)
	_profiles[i] = Vector2(strength,scale)

func _pilot(dt: float, boots: Vector3, velocity: Vector3) -> void:
	var h := boots.length()-_radius
	if h>1.8 or h< -3.2:
		_contact = false
		_last_boot = Vector3.ZERO
		return
	var up := boots.normalized()
	var immersion := surface_height(up)-_planet.ocean_level-h
	var entering := _last_boot == Vector3.ZERO or boots.distance_squared_to(_last_boot)>64.
	if entering:
		_contact = false
		_pilot_wait = 0.
	var wet := immersion > (-.065 if _contact else -.009) and immersion<2.22
	if wet:
		var tangent := velocity.slide(up)
		var speed := tangent.length()
		var swim := smoothstep(.47,1.14,immersion)
		var impact := clampf(-velocity.dot(up)/4.,0.,1.4)
		_pilot_wait -= dt
		if not _contact:
			_pulse(boots,.51+impact+.19*swim,1.+.63*swim)
			_pilot_wait = .24
		elif _pilot_wait<=0.:
			# Alternating feet widen into strokes when the suit is afloat.
			var lateral := up.cross(tangent.normalized())
			var offset := lateral*_foot*(.115+.225*swim)
			var moving := smoothstep(.04,1.18,speed)
			var power := lerpf(.20+.15*swim,.69+.26*swim+.26*smoothstep(1.65,5.,speed),moving)
			var lift := absf(velocity.dot(up))
			power += .27*smoothstep(.22,2.4,lift)
			_pulse(boots+offset,power*(1.-smoothstep(1.65,2.22,immersion)),.87+.34*swim)
			_foot = -_foot
			_pilot_wait = lerpf(1.46,clampf((.73+.37*swim)/maxf(speed,.15),.195,.67),moving)
		elif not entering and _last_height<1.6 and immersion>=1.6:
			_pulse(boots,.7+impact*.7,1.39)
	elif _contact and immersion<=0.:
		_pulse(boots,.42+.43*smoothstep(.2,2.,velocity.length()),.87)
	_contact = wet
	_last_boot = boots
	_last_height = immersion

func _downwash(dt: float, pose: Transform3D, velocity: Vector3, lift: float, ports: Array) -> void:
	_jet_count = 0
	var altitude := pose.origin.length()-_radius
	if lift<.001 or altitude>48. or altitude<.1:
		_last_blast = Vector3.ZERO
		return
	var up := pose.origin.normalized()
	var down := -pose.basis.y.normalized()
	var alignment := -up.dot(down)
	if alignment<.21:
		_last_blast = Vector3.ZERO
		return
	var drift := velocity.slide(up)
	_pressure = sqrt(clampf(lift,0.,1.))*smoothstep(.21,.76,alignment)
	_pressure *= (1.-smoothstep(5.,47.,altitude))/(1.+altitude*.026)
	var center := Vector3.ZERO
	var spread := 0.
	var vents := DEFAULT_PORTS if ports.is_empty() else ports
	for port: Vector4 in vents:
		for side in [-1.,1.]:
			if _jet_count == MAX_JETS: break
			var socket := pose*Vector3(port.x*side,port.y,port.z)
			var height := maxf(.2,socket.length()-_radius)
			var impact := socket + down*(height/alignment) - drift*minf(height/83.,.25)
			var point := impact.normalized()*_radius
			var width := .84+port.w*1.65+height*.211
			_jets[_jet_count] = Vector4(point.x,point.y,point.z,width)
			_jet_count += 1
			center += point
			spread += width
	if not _jet_count: return
	center = center.normalized()*_radius
	spread /= _jet_count
	_blast_wait -= dt
	if _blast_wait<=0. or _last_blast.distance_squared_to(center) > maxf(25.,spread*spread*3.):
		# The pressure follows the nozzles. Its longer waves remain behind
		# as the vehicle moves off or ascends.
		if _terrain.height(center.normalized()) < _planet.ocean_level+spread:
			_pulse(center,1.15*_pressure,clampf(1.52+spread*.55,2.,5.6))
		_blast_wait = lerpf(.61,.21,smoothstep(0.,18.,drift.length()))
		_last_blast = center

## The bulk surface in metres above the planet's base radius. Accepts either
## a planet-relative position or a unit direction. Match ocean_motion.gdshaderinc.
func surface_height(local_point: Vector3) -> float:
	var up := local_point.normalized()
	if up==Vector3.ZERO: return _planet.ocean_level
	var point := up*_radius
	var p := point.posmod(PERIOD)
	var h := _swell(p,Vector3(7,2,3),.084,.72)
	h += _swell(p,Vector3(14,-3,-4),.057,-1.61)
	h += _swell(p,Vector3(21,7,16),.034,2.74)
	h += _swell(p,Vector3(38,-4,9),.021,-.11)
	if _basin:
		var d := _frame.transposed()*up
		if d.y>.996:
			var uv := Vector2(d.x,-d.z)*(_planet.radius/d.y) - Vector2(0.,PlanetSampler.SURVEY_OFFSET)
			var flank := maxf(absf(uv.x),absf(uv.y))/PlanetSampler.SURVEY_WIDTH
			if flank<.497:
				var depth := _depth(uv)
				var shore := (1.-smoothstep(.425,.497,flank))*(1.-smoothstep(2.4,6.6,depth))
				shore *= smoothstep(-.37,.11,depth)
				var theta := 8.6*sqrt(maxf(.12,.49+depth)) + _time*2.35
				theta += .68*sin(p.dot(Vector3(7.,2.,3.))*WAVE_NUMBER-_time*.47)
				h = h*(1.-.33*shore) + .083*shore*(sin(theta)-.21*cos(2.*theta))
	h *= _wind
	for i in _count:
		var event := _events[i]
		var profile := _profiles[i]
		var r := point.distance_to(Vector3(event.x,event.y,event.z))/profile.y
		var x := r-(.085+event.w*1.52)
		var u := x/(.175+event.w*.115)
		if absf(u)>3.6: continue
		var envelope := smoothstep(.0,.085,event.w)*(1.-smoothstep(.38,2.85,event.w))
		h += .024*profile.x*profile.y*envelope*exp(-.5*u*u)*sin(x*12.-event.w*1.5)/(1.+.29*r)
	for i in _jet_count:
		var jet := _jets[i]
		var r := point.distance_to(Vector3(jet.x,jet.y,jet.z))/jet.w
		if r>3.5: continue
		h += _pressure*(-.137*exp(-2.87*r*r)+.073*exp(-10.*(r-1.)*(r-1.)))
	return _planet.ocean_level+h

func _swell(p: Vector3, cycles: Vector3, amplitude: float, phase: float) -> float:
	var k := cycles*WAVE_NUMBER
	return amplitude*sin(k.dot(p)-_time*sqrt(_planet.surface_gravity*k.length())+phase)

func _depth(uv: Vector2) -> float:
	# Reconstruct the four CPU texel centres. This follows the exact same
	# bilinear 2 m chart as the GPU without reading a texture back from it.
	var pixel := PlanetSampler.SURVEY_WIDTH/1024.
	var grid := uv/pixel-Vector2.ONE*.5
	var corner := grid.floor()
	var f := grid-corner
	var p := (corner+Vector2.ONE*.5)*pixel
	var origin := _frame.y*_planet.radius + _frame.x*p.x - _frame.z*(PlanetSampler.SURVEY_OFFSET+p.y)
	var east := _frame.x*pixel
	var north := -_frame.z*pixel
	var a := lerpf(_terrain.height(origin.normalized()),_terrain.height((origin+east).normalized()),f.x)
	var b := lerpf(_terrain.height((origin+north).normalized()),_terrain.height((origin+north+east).normalized()),f.x)
	return _planet.ocean_level-lerpf(a,b,f.y)
