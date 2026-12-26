extends RefCounted
## Elysian's shallow sill grades into a channel at Echo Seven. Survey X is
## across the valley, Z is distance down it. All stored poses live in the
## same small, planet-relative frame as the swimming animals.
const Species := preload("res://scripts/explore/ReefMeshes.gd").Species
const DATA := preload("res://scripts/explore/ReefMeshes.gd")
const SITE := Vector2(-14.,184.)
const MIN_X := -21.
const MAX_X := -7.
const MIN_Z := 149.
const MAX_Z := 225.
const PATH_HALF_WIDTH := 2.
const RECEIVER_CLEAR := 5.
const CHANNEL_PAD := .11
const TRACK_POINTS := 128
const GOLDEN := 2.39996323
const K := Species.KELP
const B := Species.BRAIN
const A := Species.ANEMONE
const S := Species.SPONGE
const G := Species.GRASS
# Lateral offset from the swimmer, station along the inlet, outer radius,
# and founder species. Alternate sheltered colonies and windward stands
# with irregular windows onto the swimmers. Do not ring the hydrophone.
const COLONIES := [
	Vector4(-4.1,151.2,.64,A),Vector4(4.3,153.4,.93,B),
	Vector4(-5.3,155.7,1.21,K),Vector4(3.35,157.3,.65,S),
	Vector4(5.5,160.8,1.03,K),Vector4(-3.76,161.4,1.08,B),
	Vector4(-5.12,165.9,1.19,K),Vector4(3.64,166.4,.78,A),
	Vector4(5.61,169.7,.78,B),Vector4(-3.32,171.9,.55,A),
	Vector4(4.26,172.5,1.18,K),Vector4(-5.1,174.8,1.23,B),
	Vector4(-3.27,176.8,.74,S),Vector4(5.45,177.4,1.12,K),
	Vector4(-5.49,179.1,.99,K),Vector4(3.696,178.97,1.037,B),
	Vector4(-4.26,180.14,.54,A),Vector4(5.48,181.16,.71,A),
	Vector4(5.85,185.6,.69,S),Vector4(-5.81,185.72,.79,B),
	Vector4(4.127,189.37,1.04,K),Vector4(-5.41,188.4,.99,K),
	Vector4(-3.79,189.93,1.08,B),Vector4(3.38,190.4,.78,A),
	Vector4(-3.612,193.5,1.07,K),Vector4(4.63,194.7,1.2,B),
	Vector4(5.36,198.8,1.1,K),Vector4(-3.47,199.03,.82,A),
	Vector4(-5.5,194.39,1.17,K),Vector4(4.37,203.5,.92,S),
	Vector4(3.71,205.18,1.11,K),Vector4(-4.95,207.61,1.33,B),
	Vector4(3.62,210.85,.9,A),Vector4(-5.57,210.39,1.05,K),
	Vector4(-3.34,215.18,.74,S),Vector4(4.94,216.27,1.35,K),
	Vector4(5.531,219.19,1.11,K),Vector4(3.49,221.08,.88,B),
	Vector4(-4.49,222.89,.71,A)
]

# Low, sparse offshoots on the outer shoals. Their lateral reach varies with
# the relief. Reserve the tall fronds and anemones for the sheltered banks.
const SHOALS := [
	Vector4(9.24,152.7,.67,S),Vector4(-8.66,154.6,.89,B),
	Vector4(-11.89,158.1,1.08,S),Vector4(9.32,162.6,1.27,B),
	Vector4(11.13,163.8,.74,S),Vector4(-9.24,171.9,1.21,B),
	Vector4(-12.72,173.1,.69,B),Vector4(-10.51,175.3,.96,S),
	Vector4(8.43,179.1,.83,S),Vector4(11.75,180.8,.99,B),
	Vector4(8.37,182.1,1.14,B),Vector4(-8.89,184.9,.76,S),
	Vector4(-10.68,191.3,1.17,B),Vector4(-8.12,192.3,.72,B),
	Vector4(9.92,196.8,1.03,S),Vector4(12.32,200.3,1.26,B),
	Vector4(-8.41,204.7,.82,S),Vector4(9.38,211.5,1.07,B),
	Vector4(8.77,213.2,.92,S),Vector4(-11.34,218.9,.91,B)
]
const SHOAL_WIDTH := 7.

class Stand:
	var kind: int
	var age: int
	var patch: int
	var level: int
	var survey: Vector2
	var pose: Transform3D
	var tint: Color
	var envelope: float
	var crown: float
	var burial: float

var stands: Array[Stand] = []
var _seed: int
var _planet: PlanetDefinition
var _ground: PlanetSampler
var _basis: Basis
var _origin: Vector3
var _patrol := PackedVector3Array()
var _zones: Array[Array] = []
var _rng := RandomNumberGenerator.new()
var _quality: int

func _init(planet: PlanetDefinition, sampler: PlanetSampler, quality: int,
	origin: Vector3, frame: Basis) -> void:
	_seed = planet.vegetation_seed*86328 + planet.wildlife_seed
	_ground = sampler
	_planet = planet
	_quality = quality
	_origin = origin
	_basis = frame
	for i in TRACK_POINTS:
		_patrol.append(ReefEncounter._arc(i*TAU/TRACK_POINTS))
	for i in 12: _zones.append([])

func _zone(z: float) -> int:
	return clampi(floori((z-MIN_Z)*(12./(MAX_Z-MIN_Z))),0,11)

func _open(p: Vector2, width: float, kind: int, shoreward: bool) -> bool:
	var apron := SHOAL_WIDTH if shoreward else .0
	if p.x<MIN_X+width-apron or p.x>MAX_X-width+apron or p.y<MIN_Z+width or p.y>MAX_Z-width:
		return false
	if absf(p.x-SITE.x)<PATH_HALF_WIDTH+width+CHANNEL_PAD: return false
	if p.distance_to(SITE)<RECEIVER_CLEAR+width+CHANNEL_PAD: return false
	var band := _zone(p.y)
	for n in range(maxi(0,band-1),mini(12,band+2)):
		for other: Stand in _zones[n]:
			# Thin eelgrass can grow between fissures and brush larger
			# specimens. Never let adjacent living heads engulf each other.
			var separation := (.633 if kind==G or other.kind==G else .911)
			var spacing := (width+other.envelope)*separation
			if other.survey.distance_squared_to(p)<spacing*spacing: return false
	return true

func _ceiling(p: Vector2, radius: float) -> float:
	# Leave room for swells at the entrance and for both travelling shoals.
	var ceiling := -1.61
	if p.y+radius>162. and p.y-radius<203.5: ceiling = -4.43
	if p.y+radius<168. or p.y-radius>206.: return ceiling
	var x := p.x-SITE.x
	var z := SITE.y-p.y
	# Moonveil may bank laterally about two metres to avoid the suit.
	# Erode the available space by its possible excursion, then by a ball
	# covering the 1.8 m patrol corridor and half a patrol sampling step.
	const BUFFER := 2.284
	for q in _patrol:
		if absf(q.z-z)>radius+4.38: continue
		var distance := Vector2(q.x-x,q.z-z).length()
		var gap := maxf(.0,distance-radius-2.04)
		if gap<BUFFER:
			ceiling = minf(ceiling,q.y-.742-sqrt(BUFFER*BUFFER-gap*gap))
	return ceiling

func _plant(p: Vector2, kind: int, width: float, age: int, level: int, shoreward := false) -> bool:
	if not _open(p,width,kind,shoreward): return false
	var d := (_basis.y*_planet.radius+_basis.x*p.x-_basis.z*p.y).normalized()
	var y := _ground.height(d)
	var depth := _planet.ocean_level-y
	if depth<1.96: return false
	var centre := _basis.transposed()*(d*(_planet.radius+y)-_origin)
	var normal := _basis.transposed()*_ground.surface_normal(d,maxf(.53,width*.86))
	if normal.y<.83: return false
	var drift: float = DATA.DRIFT[kind]
	var radius := (width-.018)/(1.+drift)
	var burial := .039+radius*.061
	var height: float
	var shade := _rng.randf()
	match kind:
		K:
			var length := clampf((depth-.81)*_rng.randf_range(.43,.754),1.32,5.1+2.78*shade)
			height = length*(1. if age else .562)
			if not age: height = minf(height,radius*5.24)
		B: height = radius*_rng.randf_range(.716,1.21)
		A: height = radius*_rng.randf_range(.912,1.382)
		G: height = radius*_rng.randf_range(.968,1.342)
		S: height = radius*_rng.randf_range(.913,1.632)
	if shoreward: height = minf(1.13,height*.781)
	var ceiling := _ceiling(p,width)
	var grade := normal.slide(Vector3.UP).length()/normal.y
	var overhead := centre.y+grade*width+.052
	height = minf(height,ceiling-overhead)
	if height<(.79 if kind==K else .11): return false
	# Shear only the base to the local substrate gradient. Long stipes
	# continue to rise towards the light, including on tilted banks.
	var axes := Basis(Vector3.UP,_rng.randf()*TAU)
	axes.x.y = -axes.x.dot(normal)/normal.y
	axes.z.y = -axes.z.dot(normal)/normal.y
	var stand := Stand.new()
	stand.kind = kind
	stand.age = age
	stand.level = level
	stand.survey = p
	stand.patch = _zone(p.y)/3
	stand.pose = Transform3D(axes.scaled_local(Vector3(radius,height,radius)),
		centre-Vector3.UP*burial)
	stand.envelope = width
	stand.burial = burial
	stand.crown = overhead+height
	stand.tint = Color(shade,_rng.randf(),_rng.randf(),clampf(depth/20.,.0,1.))
	_zones[_zone(p.y)].append(stand)
	if level<=_quality: stands.append(stand)
	return true

func founder(index: int) -> void:
	_rng.seed = _seed+index*21563
	var site: Vector4 = COLONIES[index]
	_plant(Vector2(site.x+SITE.x,site.y),int(site.w),site.z,1,0)

func settle(index: int) -> void:
	# A complete occupancy map is identical at all presets. Density tiers
	# reveal successively smaller shoots without moving existing anchors.
	_rng.seed = _seed+172846+index*1539
	var site: Vector4 = COLONIES[index]
	var parent := int(site.w)
	var centre := Vector2(site.x+SITE.x,site.y)
	var angle := _rng.randf()*TAU
	var recruits := _rng.randi_range(3,6)
	for i in recruits:
		var turn := angle+i*GOLDEN
		var reach := site.z+_rng.randf_range(.283,1.433)
		var nearby := centre+Vector2.from_angle(turn)*reach
		var kind: int = [parent,B,A,S,K][_rng.randi_range(0,4)]
		if parent==K and i<2: kind = K
		var width := _rng.randf_range(.384,.607) if kind!=K else _rng.randf_range(.476,.679)
		var level := 0 if i<2 else (1 if i<4 else 3)
		_plant(nearby,kind,width,0,level)
	for i in _rng.randi_range(11,21):
		var turn := angle+(i+.39)*GOLDEN
		var reach := site.z+_rng.randf_range(.17,2.127)
		var spread := Vector2.from_angle(turn)*reach
		var near := centre+spread*Vector2(.761,1.26)
		var size := _rng.randf_range(.233,.624)
		var level := 0 if i<4 else (1 if i<9 else (2 if i<14 else (3 if i<17 else 4)))
		_plant(near,G,size,int(size>.34),level)

func shore(index: int) -> void:
	_rng.seed = _seed+1526324+index*4253
	var site: Vector4 = SHOALS[index]
	var group := Vector2(SITE.x+site.x,site.y)
	_plant(group,int(site.w),site.z,0,0,true)
	var direction := _rng.randf_range(.0,TAU)
	for i in 6:
		var angle := direction+GOLDEN*i
		var distance := site.z+_rng.randf_range(.11,1.43)
		var d := Vector2.from_angle(angle)*Vector2(1.13,.97)
		var radius := _rng.randf_range(.331,.754)
		_plant(group+d*distance,G,radius,0,i/2,true)
