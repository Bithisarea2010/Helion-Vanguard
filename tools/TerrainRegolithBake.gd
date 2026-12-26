extends RefCounted
## Original lunar surface data, generated offline by TerrainReliefBake.
## The two packed gradients are in height-per-pixel units so they can be
## projected on a different physical scale at each observing distance.
const SIDE := 512

static func regolith(seed_value: int, near_field: bool = false) -> Image:
	if near_field: seed_value += 2718
	var grit := FastNoiseLite.new()
	grit.seed = seed_value
	grit.frequency = .057
	grit.fractal_octaves = 5
	grit.fractal_gain = .58
	grit.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	var noise := grit.get_seamless_image(SIDE,SIDE,false,false,.17)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 781
	var height := PackedFloat32Array()
	var value := PackedFloat32Array()
	height.resize(SIDE*SIDE)
	value.resize(SIDE*SIDE)
	for y in SIDE:
		for x in SIDE:
			var stone := noise.get_pixel(x,y).r-.5
			var sand := rng.randf()-.5
			var index := y*SIDE+x
			height[index] = stone*(1.15 if near_field else .69) + sand*.21
			value[index] = .46 + stone*.46 + sand*.21
	# Wrap at both boundaries. Broad, older depressions are overwritten
	# locally by the smaller and sharper secondary impacts.
	if near_field:
		_chips(height,value,rng)
	else:
		_impacts(height,value,rng)
	return _pack(height,value)

static func _impacts(height: PackedFloat32Array, value: PackedFloat32Array, rng: RandomNumberGenerator) -> void:
	for i in 773:
		var radius := rng.randf_range(.8,2.7)
		if i<3: radius = rng.randf_range(14.,21.)
		elif i<14: radius = rng.randf_range(8.,13.)
		elif i<84: radius = rng.randf_range(2.85,7.)
		var x := rng.randi_range(0,SIDE-1)
		var y := rng.randi_range(0,SIDE-1)
		var extent := ceili(1.5*radius)
		var age := rng.randf()
		for j in range(-extent,extent+1):
			for k in range(-extent,extent+1):
				var index := posmod(y+j,SIDE)*SIDE+posmod(x+k,SIDE)
				var radial := Vector2(k,j).length()/radius
				if radial > 1.49: continue
				var r := radial + (value[index]-.5)*.24
				var rise := PlanetSampler.ImpactField.bowl(r,0.,age)*radius
				var wall := smoothstep(.56,.98,r)*(1.-smoothstep(.97,1.42,r))
				var interior := 1.-smoothstep(0.,1.16,r)
				height[index] = height[index]*(1.-interior*.45) + rise
				value[index] += (.065+.135*age)*wall - interior*.094

# Angular fragments set in finer dust. Intersect oblique planes for chipped
# faces, then use a thin contact depression where each shard meets the soil.
static func _chips(height: PackedFloat32Array, value: PackedFloat32Array, rng: RandomNumberGenerator) -> void:
	for i in 2800:
		var radius := rng.randf_range(.65,2.7)
		if i<8: radius = rng.randf_range(9.,18.)
		elif i<93: radius = rng.randf_range(4.,8.)
		elif i<460: radius = rng.randf_range(2.8,4.4)
		var x := rng.randi_range(0,SIDE-1)
		var y := rng.randi_range(0,SIDE-1)
		var extent := ceili(1.44*radius)
		var forward := Vector2.from_angle(rng.randf()*TAU)
		var side := forward.orthogonal()*rng.randf_range(1.08,2.01)
		var tip := rng.randf_range(-.45,.45)
		var rock := rng.randf_range(.18,.67)
		var tint := rng.randf_range(-.29,.21)
		var slope := rng.randf_range(.83,1.81)
		for j in range(-extent,extent+1):
			for k in range(-extent,extent+1):
				var index := posmod(y+j,SIDE)*SIDE+posmod(x+k,SIDE)
				var p := Vector2(k,j)/radius
				var a := p.dot(forward)
				var b := p.dot(side)
				var r := maxf(absf(a)+absf(b)*.18,absf(b)+absf(a)*.09)
				r = maxf(r,maxf(a*.83+b*.79,b*.73-a*.64))
				r += (value[index]-.46)*.29
				if r>1.3: continue
				var rise := minf(rock + a*tip + b*.12,maxf(0.,1.-r)*slope)
				var contact := 1.-smoothstep(.0,.32,absf(r-1.))
				var core := 1.-smoothstep(.79,1.04,r)
				height[index] = height[index]*(1.-core*.31) + maxf(0.,rise)*radius - contact*.26
				value[index] += core*(tint-.175*b) - contact*.18

static func _pack(height: PackedFloat32Array, value: PackedFloat32Array) -> Image:
	var rgba := PackedByteArray()
	rgba.resize(SIDE*SIDE*4)
	for y in SIDE:
		for x in SIDE:
			var i := y*SIDE+x
			var left := height[y*SIDE+posmod(x-1,SIDE)]
			var right := height[y*SIDE+(x+1)%SIDE]
			var above := height[posmod(y-1,SIDE)*SIDE+x]
			var below := height[((y+1)%SIDE)*SIDE+x]
			var cavity := (left+right+above+below)*.25 - height[i]
			rgba[4*i] = clampi(roundi(127.5 + (left-right)*67.),0,255)
			rgba[4*i+1] = clampi(roundi(127.5 + (above-below)*67.),0,255)
			rgba[4*i+2] = clampi(roundi(255.*value[i]),0,255)
			rgba[4*i+3] = clampi(roundi(232. - cavity*328.),55,255)
	var field := Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_RGBA8,rgba)
	field.generate_mipmaps()
	return field

class RaySystem extends RefCounted:
	var center: Vector3
	var east: Vector3
	var north: Vector3
	var radius: float
	var phase: float

	func _init(crater: Vector4) -> void:
		center = Vector3(crater.x,crater.y,crater.z)
		east = center.cross(Vector3.UP if absf(center.y)<.96 else Vector3.RIGHT).normalized()
		north = center.cross(east)
		radius = crater.w
		phase = radius*941. + center.z*6.4

	func weight(d: Vector3, dust: float) -> float:
		var r := center.distance_to(d)/radius
		if r>5.1 or r<.78: return 0.
		var a := atan2(d.dot(north),d.dot(east))
		var spray := sin(a*5.+phase) + sin(a*3.+phase*.37)*.5
		var ray := cos(a*13. + phase + spray*3.1 + .21*dust)
		var fine := cos(a*29. + phase*.51 + spray*5.2 + .76*dust)
		ray = maxf(ray, fine*.85)
		var streak := .28 + .72*smoothstep(-.63,.65,dust+cos(r*7.+phase)*.24)
		var fan := .16 + smoothstep(.79,.99,ray) * (.34+.21*spray)*streak
		fan *= smoothstep(.78,1.05,r) * (1.-smoothstep(1.1,4.6,r))
		return maxf(fan*(.68 + dust*.37),0.)

static func ejecta(sampler: PlanetSampler) -> Image:
	var systems: Array[RaySystem] = []
	for crater in sampler.impact.young:
		systems.append(RaySystem.new(crater))
	var frame := sampler.survey_frame()
	var radius := sampler.definition.radius
	var focus := (frame.y*radius + frame.x*128. - frame.z*626.).normalized()
	systems.append(RaySystem.new(Vector4(focus.x,focus.y,focus.z,447./radius)))
	const W := 1536
	const H := 768
	var pixels := PackedByteArray()
	pixels.resize(W*H)
	for y in H:
		var lat := ((y+.5)/H-.5)*PI
		var z := sin(lat)
		var horizontal := cos(lat)
		for x in W:
			var azimuth := ((x+.5)/W-.5)*TAU
			var d := Vector3(sin(azimuth)*horizontal,cos(azimuth)*horizontal,z)
			var crust := sampler.terrain.get_noise_3dv(d*3.5)
			var dust := sampler.climate.get_noise_3dv(d*76.)
			var mare := 1.-smoothstep(-.42,.09,crust+dust*.17)
			var rays := 0.
			for system in systems:
				rays = maxf(rays,system.weight(d,dust))
			var value := .545 + dust*.095 - mare*.21 + rays*.83
			pixels[y*W+x] = clampi(roundi(255.*value),0,255)
	var map := Image.create_from_data(W,H,false,Image.FORMAT_R8,pixels)
	map.generate_mipmaps()
	return map
