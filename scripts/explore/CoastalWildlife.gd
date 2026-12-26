class_name CoastalWildlife
extends Node3D
## Site-local flight. Parent under the planet centre, then pass positions in
## planet space. Rebasing the planet moves the whole flock in one operation.

const GliderMesh := preload("res://scripts/explore/CoastalGliderMesh.gd")
const FEATHERS := preload("res://shaders/explore/alula.gdshader")
const VIEW_RANGE := [580.,800.,990.,1200.,1440.]
const DETAIL_RANGE := [28.,43.,58.,72.,105.]
const GROUPS := [
	Vector4i(2,2,2,1), Vector4i(2,3,4,2),
	Vector4i(2,5,5,3), Vector4i(2,6,7,5), Vector4i(2,7,9,6)
]
const SPEED := [14.2,12.4,11.8,15.2]
const SPACING := [13.,9.,10.5,15.]
const GRAVITY := 9.81

# Flight lanes in the inlet's own tangent frame, in metres above local sea
# level. The first pair use the tree-free gap between the water and the pad.
const PASS := [
	Vector3(14,3,-221), Vector3(14,13,-182), Vector3(21,30,-132),
	Vector3(19,43,-90), Vector3(12,51,-49), Vector3(5,50,-22),
	Vector3(2,50,-10.1), Vector3(-1,55,-2), Vector3(-7,59,4), Vector3(-25,72,6),
	Vector3(-74,79,-41), Vector3(-142,86,-128), Vector3(-256,77,-246),
	Vector3(-223,58,-391), Vector3(-57,30,-462), Vector3(49,19,-375),
	Vector3(34,8,-263)
]
const SKIM := [
	Vector3(-57,3,-155), Vector3(-122,6,-176), Vector3(-166,9,-230),
	Vector3(-151,16,-298), Vector3(4,32,-381), Vector3(130,24,-324),
	Vector3(141,9,-245), Vector3(60,4,-202), Vector3(-19,3,-159)
]
const LIFT := [
	Vector3(84,84,-128), Vector3(43,78,-74), Vector3(7,71,-54),
	Vector3(-44,72,-68), Vector3(-88,84,-103), Vector3(-116,96,-187),
	Vector3(-46,104,-240), Vector3(48,90,-233), Vector3(111,86,-194)
]
const RIDGE := [
	Vector3(-83,121,-195), Vector3(-22,115,-268), Vector3(97,97,-317),
	Vector3(208,107,-281), Vector3(269,146,-172), Vector3(206,139,-78),
	Vector3(54,118,-64), Vector3(-61,126,-97)
]

class Glider:
	var group: int
	var order: int
	var phase: float
	var size: float
	var beat: float
	var delay: float
	var lane: float
	var rise: float
	var pose: Transform3D
	var custom: Color
	var available := false

var _birds: Array[Glider] = []
var _routes: Array[Curve3D] = []
var _close: MultiMesh
var _far: MultiMesh
var _pollinators: MultiMesh
var _meadow := PackedVector3Array()
var _terrain: PlanetSampler
var _site: Vector3
var _rotation: Basis
var _radius: float
var _quality: int
var _time := 0.
var _pass_apex := 0.
var _pass_start := -1.
var _skim_start := -1.

func setup(planet: PlanetDefinition, sampler: PlanetSampler) -> void:
	visible = false
	if planet.id != "elysian" or planet.is_moon: return
	_quality = clampi(int(Game.settings.preset),0,Game.CINEMA)
	_terrain = sampler
	var up := planet.survey_direction.normalized()
	_radius = planet.radius+planet.ocean_level
	_site = up*(planet.radius+sampler.clearing_height)
	var along := Vector3.FORWARD.slide(up)
	if along.length_squared()<.001: along = Vector3.RIGHT.slide(up)
	transform = Transform3D(Basis.looking_at(along.normalized().rotated(up,.58),up),up*_radius)
	_rotation = basis.transposed()
	var rng := RandomNumberGenerator.new()
	rng.seed = planet.wildlife_seed
	for points: Array in [PASS,SKIM,LIFT,RIDGE]:
		var group := _routes.size()
		_routes.append(_loop(points))
		for j in GROUPS[_quality][group]:
			var b := Glider.new()
			b.group = group
			b.order = j
			b.size = rng.randf_range(.87,1.08) if group else 1.12-.13*j
			b.phase = rng.randf_range(0.,TAU)
			b.beat = rng.randf_range(1.48,1.78)/sqrt(b.size)
			b.delay = float(j)*SPACING[group]/SPEED[group]+rng.randf_range(0.,.26)
			b.lane = (1. if j%2 else -1.) * (floorf((j+1)*.5)*5.8)
			if not group: b.lane = 3.94*j
			b.rise = rng.randf_range(-.62,.92) if group==1 else rng.randf_range(-1.,1.)*(.73*j)
			if not group: b.rise = 1.4*j
			_birds.append(b)
	_pass_apex = _routes[0].get_closest_offset(PASS[6])
	var feathers := ShaderMaterial.new()
	feathers.shader = FEATHERS
	_close = _batch(feathers,true)
	_far = _batch(feathers,false)
	if _quality>0: _flower_beds(feathers,rng)

func _loop(points: Array) -> Curve3D:
	var path := Curve3D.new()
	path.bake_interval = .48
	# Tangents depend on the neighbouring unit vectors. Tighter bends get
	# shorter handles, keeping the lane smooth without cutting through land.
	for i in points.size()+1:
		var j := i%points.size()
		var p: Vector3 = points[j]
		var incoming: Vector3 = p-points[j-1]
		var outgoing: Vector3 = points[(j+1)%points.size()]-p
		var axis := (incoming.normalized()+outgoing.normalized()).normalized()
		var handle := .34*minf(incoming.length(),outgoing.length())
		path.add_point(p,-axis*handle,axis*handle)
	path.get_baked_length()
	return path

func _batch(mat: ShaderMaterial, close: bool) -> MultiMesh:
	var flock := MultiMesh.new()
	flock.transform_format = MultiMesh.TRANSFORM_3D
	flock.use_custom_data = true
	flock.mesh = GliderMesh.new().build(close)
	flock.instance_count = _birds.size()
	flock.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = "Gliders" if close else "Flock"
	node.multimesh = flock
	node.material_override = mat
	if not close or _quality == 0:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return flock

func tick(dt: float, local_eye: Vector3, daylight: float, wind: Vector3, precipitation: float, local_ship: Vector3) -> void:
	# Leave the simulation asleep outside the site. No instantiation on
	# crossing a cell or re-entering the survey, and no global animation time.
	if _birds.is_empty() or local_eye.distance_squared_to(_site)>4000000.:
		visible = false
		return
	var light := smoothstep(.025,.25,daylight)*(1.-smoothstep(.55,.95,precipitation))
	if light<=.001:
		visible = false
		return
	visible = true
	_time += maxf(0.,dt)
	var eye := _rotation*(local_eye-position)
	var ship := _rotation*(local_ship-position)
	var breeze := _rotation*wind
	var pad := _rotation*(_site-position)
	if _pass_start < 0. and (eye.distance_to(pad)<34. or ship.distance_to(pad)<10.):
		_pass_start = _time
	if _skim_start < 0. and (eye.distance_to(SKIM[0])<97. or (_pass_start>=0. and _time-_pass_start>6.)):
		_skim_start = _time
	var near_count := 0
	var far_count := 0
	var distance_limit: float = VIEW_RANGE[_quality]
	for b in _birds:
		_fly(b,breeze,ship)
		var dist := b.pose.origin.distance_to(eye)
		b.available = false
		if dist>=distance_limit: continue
		var scale_factor := b.size*light*(1.-smoothstep(distance_limit*.68,distance_limit,dist))
		b.available = scale_factor>.12
		var pose := Transform3D(b.pose.basis.scaled(Vector3.ONE*scale_factor),b.pose.origin)
		if dist < DETAIL_RANGE[_quality]:
			_close.set_instance_transform(near_count,pose)
			_close.set_instance_custom_data(near_count,b.custom)
			near_count += 1
		else:
			_far.set_instance_transform(far_count,pose)
			_far.set_instance_custom_data(far_count,b.custom)
			far_count += 1
	_close.visible_instance_count = near_count
	_far.visible_instance_count = far_count
	if _pollinators: _flutter(eye,light,breeze.length(),precipitation)

## Stable flock indices survive detail changes and origin shifts. Resolve the
## pose anew each frame. Its unit-length -Z axis points forward.
func nearest_bird(from_global: Vector3) -> int:
	if not is_visible_in_tree(): return -1
	var observer := to_local(from_global)
	var distance := INF
	var index := -1
	for i in _birds.size():
		if not _birds[i].available: continue
		var d := observer.distance_squared_to(_birds[i].pose.origin)
		if d<distance:
			distance = d
			index = i
	return index

func bird_pose(index: int) -> Transform3D:
	if index<0 or index>=_birds.size() or not is_visible_in_tree() or not _birds[index].available:
		return Transform3D.IDENTITY
	return global_transform*_birds[index].pose

func _fly(b: Glider, wind: Vector3, ship: Vector3) -> void:
	var g := b.group
	var path := _routes[g]
	var v: float = SPEED[g]
	var flight := _time-b.delay
	if g<2:
		var start := _pass_start if g==0 else _skim_start
		flight = maxf(0.,flight-start) if start>=0. else 0.
	var launched := smoothstep(.54,2.4,flight) if g<2 else 1.
	var folding := 1.-smoothstep(.0,.85,flight) if g<2 else 0.
	# Cubic acceleration through the running launch. At cruising speed the
	# packet tracks arc length, so even dense control points fly at full pace.
	var run := minf(1.,flight/2.5)
	var elapsed := (flight-1.25 if flight>2.5 else 2.5*run*run*run*(1.-.5*run)) if g<2 else flight
	var cruise := smoothstep(2.4,6.,flight) if g<2 else 1.
	var wander := sin(_time*.48+b.phase)
	var offset := elapsed*v + cruise*(1.66*wander + 2.06*sin(_time*.23+b.phase*3.))
	if g==2: offset += 57.
	if g==3: offset += 255.
	var length := path.get_baked_length()
	if g==0:
		# Trade speed for lift in the tight turn over the clearing. Apply
		# the derivative of this same distance curve to the banking speed.
		var to_apex := wrapf(offset-_pass_apex,-length*.5,length*.5)
		var k := to_apex*to_apex/(23.*23.)
		var flare := .34*exp(-.5*k)
		offset -= to_apex*flare
		v *= 1.-flare*(1.-k)
	var p := path.sample_baked(fposmod(offset,length))
	var behind := path.sample_baked(fposmod(offset-7.5,length))
	var ahead := path.sample_baked(fposmod(offset+7.5,length))
	var forward := (ahead-behind).normalized()
	var sideways := forward.cross(Vector3.UP).normalized()
	var bend := (p-behind).normalized().cross((ahead-p).normalized()).y/7.5
	var bank := clampf(atan(v*v*bend/GRAVITY),-.83,.83)*launched
	# Corrections are strongest over the exposed water. The birds crab into
	# a crosswind instead of rotating the entire formation with the breeze.
	var gust := clampf(wind.dot(sideways)/32.,-.66,.66)
	var exposed := smoothstep(24.,117.,Vector2(p.x,p.z).length())
	var lane := b.lane*lerpf(.27,1.,exposed) if g==0 else b.lane
	p += sideways*(lane + cruise*(1.7*wander+gust*3.)*exposed)
	p.y += (b.rise+.78*wander+gust*.61)*launched
	p.y -= (p.x*p.x+p.z*p.z)/(_radius*2.)
	if launched<1.:
		var afloat := .056+.022*sin(_time*2.6+b.phase)-(p.x*p.x+p.z*p.z)/(_radius*2.)
		p.y = lerpf(afloat,p.y,launched)
	var phase := fposmod(_time*b.beat*TAU+b.phase,TAU*9.)
	if g<2:
		# Extend upwards before the first downstroke clears the water.
		var opening := minf(1.,flight/.85)
		phase = fposmod(opening*1.5+maxf(0.,flight-.85)*b.beat*TAU,TAU*9.)
	var climb := smoothstep(.035,.31,forward.y)
	var burst := smoothstep(.18,.85,sin(_time*1.08+b.phase*.74+g*1.83))
	var effort := .022+.83*maxf(climb,burst)
	if g<2:
		effort = lerpf(.33+.61*launched,effort,cruise)*(1.-folding)
	# Body heave trails the downstroke, without adding a full-body pitch bob.
	p.y -= .048*effort*sin(phase-.42)*launched
	bank += .045*wander*launched
	var yaw := -gust*(.13+.14*exposed)*launched+.15*sin(.71*_time+b.phase)*folding
	var nose := forward.rotated(Vector3.UP,-yaw)
	if launched<1.:
		nose.y = lerpf(.035,forward.y,launched)+sin(PI*launched)*.27
	# Use the same height field as the shore and protect the low pass from
	# a ship parked elsewhere in the clearing or climbing through its lane.
	var relative := p-ship
	var clearance := relative.length()
	if clearance<12.:
		var away := relative.normalized()
		var avoid := 1.-smoothstep(3.,12.,clearance)
		p += (away+Vector3.UP*.35)*avoid*3.4
		nose += (away-nose*away.dot(nose))*(.29*avoid)
	var planet_point := position+basis*p
	var altitude := planet_point.length()-_radius
	var ground := _terrain.height(planet_point.normalized())-_terrain.definition.ocean_level
	var floor_height := maxf(ground+4.,lerpf(.026,1.96,launched))
	if altitude<floor_height: p.y += floor_height-altitude
	var tilt := Basis(Vector3.BACK,bank)
	b.pose = Transform3D(Basis.looking_at(nose.normalized(),Vector3.UP)*tilt,p)
	b.custom = Color(phase,effort,bank,folding)

func _flower_beds(mat: ShaderMaterial, rng: RandomNumberGenerator) -> void:
	# The survey corridor has two beds of lupines and daisies beside the ramp.
	# Convert these two strips from the pad alignment into inlet coordinates.
	for j in _quality+2:
		var root := Vector3(rng.randf_range(2.15,4.7)*(1. if j%2 else -1.),0.,rng.randf_range(10.3,16.3))
		root = root.rotated(Vector3.UP,-.58)
		var d := (position+basis*root).normalized()
		_meadow.append(_rotation*(d*(_terrain.definition.radius+_terrain.height(d))-position))
	_pollinators = MultiMesh.new()
	_pollinators.transform_format = MultiMesh.TRANSFORM_3D
	_pollinators.use_custom_data = true
	_pollinators.mesh = GliderMesh.new().pollinator()
	_pollinators.instance_count = _meadow.size()
	_pollinators.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = "Pollinators"
	node.multimesh = _pollinators
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func _flutter(eye: Vector3, light: float, wind_speed: float, rain: float) -> void:
	var activity := light*(1.-smoothstep(8.,16.,wind_speed))*(1.-smoothstep(.04,.31,rain))
	if activity<.01 or eye.distance_squared_to(_meadow[0])>35.*35.:
		_pollinators.visible_instance_count = 0
		return
	var count := 0
	for j in _meadow.size():
		var t := _time*(.86+.057*j)+j*2.11
		var wander := Vector3(.66*sin(t*1.4),.96+.34*cos(t*1.14)+.087*sin(t*5.2),.48*cos(t*2.6))
		var p := _meadow[j]+wander
		var dist := p.distance_to(eye)
		if dist>19.: continue
		var facing := Vector3(cos(t*1.4),.29,-1.35*sin(t*2.6)).normalized()
		var weight := activity*(1.-smoothstep(11.,19.,dist))
		var pose := Transform3D(Basis.looking_at(facing,Vector3.UP).scaled(Vector3.ONE*weight),p)
		_pollinators.set_instance_transform(count,pose)
		_pollinators.set_instance_custom_data(count,Color(fposmod(t*49.+sin(t*3.),TAU),1.,float(j%2),0.))
		count += 1
	_pollinators.visible_instance_count = count
