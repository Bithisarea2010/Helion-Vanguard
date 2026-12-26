extends SceneTree
## Original impact surfaces, clasts and mineral growths for Helion Vanguard.
## Run offline with Godot --headless --path . --script res://tools/AsteroidBake.gd -- --defaults
##
## Four geological histories share a closed icosahedral tessellation. Every
## vertex carries all four radii, normals and cavity values. The material
## interpolates them per rock, so a sector needs just one instanced draw.
const PATH := "res://assets/models/belt_relief.res"
const SIDE := 512
const LAST := 6
const HISTORY := 4

var directions := PackedVector3Array()
var triangles := PackedInt32Array()
var edge_map := {}
var parents := PackedInt32Array()
var split := 0
var profiles: Array[History] = []
var strata: Array[ArrayMesh] = []
var radii := PackedFloat32Array()
var chips := PackedByteArray()
var min_radius := INF
var max_radius := -INF
var mean_radius := 0.
var normals := PackedVector3Array()
var parent_normals := PackedVector3Array()
var ao := PackedColorArray()
var offsets := PackedByteArray()

static func noise(seed_value: int, frequency: float, octaves: int, ridged := false) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = seed_value
	n.frequency = frequency
	n.fractal_type = FastNoiseLite.FRACTAL_RIDGED if ridged else FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	n.fractal_gain = .51
	n.fractal_lacunarity = 2.12
	return n

static func direction(rng: RandomNumberGenerator) -> Vector3:
	var z := rng.randf_range(-1.,1.)
	var az := rng.randf()*TAU
	var d := sqrt(1.-z*z)
	return Vector3(cos(az)*d,sin(az)*d,z)

class History:
	var shape: Vector3
	var facets := PackedVector4Array()
	var bowls := PackedVector4Array()
	var plate: FastNoiseLite
	var faults: FastNoiseLite
	var fines: FastNoiseLite
	var fold: Vector3
	var bias: float

	func _init(index: int, random_dir: Callable, generator: Callable) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 713748+index*4237
		shape = [Vector3(1.097,.982,.762),Vector3(.76,1.103,.991),
			Vector3(.978,.771,1.125),Vector3(1.079,1.021,.975)][index]
		plate = generator.call(rng.randi(),1.29,4)
		faults = generator.call(rng.randi(),4.87,4,true)
		fines = generator.call(rng.randi(),27.7,3)
		fold = random_dir.call(rng)
		for i in 17:
			var d: Vector3 = random_dir.call(rng)
			d = (d.lerp(fold,.36) if i<6 else d).normalized()
			facets.append(Vector4(d.x,d.y,d.z,rng.randf_range(.779,1.101)))
		# Impact ejecta, overlapping small bowls and an asymmetric basin.
		for i in 52:
			var d: Vector3 = random_dir.call(rng)
			var r := .036+.135*pow(rng.randf(),2.)
			if i==0: r = .548
			elif i<6: r = rng.randf_range(.18,.413)
			bowls.append(Vector4(d.x,d.y,d.z,r))

	func surface(p: Vector3) -> float:
		var axes := p/shape
		var r := 1./axes.length()
		var broad := plate.get_noise_3dv(p)
		var ridges := faults.get_noise_3dv(p)
		var fine := fines.get_noise_3dv(p)
		for a in facets:
			var dot := a.x*p.x+a.y*p.y+a.z*p.z
			if dot>.745: r = minf(r,a.w/dot)
		# Parallel beds split along planes of weakness under the impact.
		var layer := p.dot(fold)*9.+broad*.86+ridges*.105
		var grain := absf(fposmod(layer+.5,1.)-.5)
		var seam := 1.-smoothstep(.0,.072,grain)
		var terrace := smoothstep(.02,.17,grain)-.7
		r += broad*.169 + (ridges-.38)*.032 + fine*.013
		r += terrace*.008 - seam*.003
		bias = .53 + (ridges-.38)*.25 + .16*fine - seam*.21
		for a in bowls:
			var d2 := 2.-2.*(a.x*p.x+a.y*p.y+a.z*p.z)
			if d2>2.65*a.w*a.w: continue
			var u := sqrt(maxf(0.,d2))/a.w
			u *= 1.+broad*.126 + ridges*.05 + fine*.056
			var floor := 1.-smoothstep(.26,.921,u)
			var ejecta := smoothstep(.58,.959,u)*(1.-smoothstep(.96,1.49,u))
			var peak := 1.-smoothstep(.02,.24,u)
			r += a.w*(-.318*floor+.099*ejecta+.103*peak*smoothstep(.15,.43,a.w))
			bias += .38*ejecta-.43*floor
		# Soften both limits. At a cut face or crater floor a hard clip
		# would erase even the small fractures on the surface.
		if r>1.003: r = 1.003+.047*tanh((r-1.003)/.047)
		if r<.80: r = .8+.062*tanh((r-.8)/.062)
		r += .006*terrace+.009*fine + .009*(ridges-.38)
		return clampf(r,.73,1.058)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game := root.get_node("Game")
	game.set("_hermetic",true)
	await process_frame
	var begin := Time.get_ticks_msec()
	for i in HISTORY:
		profiles.append(History.new(i,direction,noise))
	_icosahedron()
	for level in range(1,LAST+1):
		_subdivide()
		if level<2: continue
		_surface()
		_normals()
		_build_mesh(level)
	print("[BELT_BAKE] core radius=",min_radius,"..",max_radius," mean=",mean_radius,
			" elapsed=",Time.get_ticks_msec()-begin," ms")
	var result := Resource.new()
	result.set_meta("levels",strata)
	var tile := _aggregate()
	result.set_meta("aggregate",tile)
	result.set_meta("gradient",_gradient(tile))
	var error := ResourceSaver.save(result,PATH,ResourceSaver.FLAG_COMPRESS)
	print("[BELT_BAKE] ",error_string(error)," elapsed=",Time.get_ticks_msec()-begin," ms")
	game.call("prepare_shutdown")
	await create_timer(.4).timeout
	quit(0 if error==OK else 1)

func _icosahedron() -> void:
	var phi := (1.+sqrt(5.))*.5
	for s in [-1.,1.]:
		for t in [-1.,1.]:
			directions.append(Vector3(s,t*phi,0.).normalized())
			directions.append(Vector3(0.,s,t*phi).normalized())
			directions.append(Vector3(t*phi,0.,s).normalized())
	parents.resize(24)
	for i in 12:
		for j in i:
			for k in j:
				var a := directions[i]
				var b := directions[j]
				var c := directions[k]
				if a.dot(b)<.4 or b.dot(c)<.4 or c.dot(a)<.4: continue
				if (c-a).cross(b-a).dot(a)>0.:
					triangles.append_array([i,j,k])
				else:
					triangles.append_array([i,k,j])
	assert(triangles.size()==60)

func _mid(a: int, b: int) -> int:
	var key := mini(a,b)<<17 | maxi(a,b)
	if edge_map.has(key): return edge_map[key]
	var i := directions.size()
	directions.append((directions[a]+directions[b]).normalized())
	parents.append(a)
	parents.append(b)
	edge_map[key] = i
	return i

func _subdivide() -> void:
	split = directions.size()
	var next := PackedInt32Array()
	edge_map.clear()
	for i in range(0,triangles.size(),3):
		var a := triangles[i]
		var b := triangles[i+1]
		var c := triangles[i+2]
		var ab := _mid(a,b)
		var bc := _mid(b,c)
		var ca := _mid(c,a)
		next.append_array([a,ab,ca, b,bc,ab, c,ca,bc, ab,bc,ca])
	triangles = next

func _surface() -> void:
	for i in range(radii.size()/4,directions.size()):
		var p := directions[i]
		for history in profiles:
			radii.append(history.surface(p))
			chips.append(clampi(roundi(history.bias*255.),0,255))
	min_radius = INF
	max_radius = -INF
	mean_radius = 0.
	# Each new direction meets its parent's straight edge at the harmonic
	# mean of the endpoint radii, projected onto the bisector. Store this
	# correction for gradual refinement of the silhouette on approach.
	offsets.resize(directions.size()*4)
	offsets.fill(128)
	for i in directions.size():
		for j in HISTORY:
			var r := radii[4*i+j]
			min_radius = minf(r,min_radius)
			max_radius = maxf(r,max_radius)
			mean_radius += r
			if i>=split:
				var a := parents[i*2]
				var b := parents[i*2+1]
				var ra := radii[4*a+j]
				var rb := radii[4*b+j]
				var old := directions[i].dot(directions[a])*2.*ra*rb/(ra+rb)
				offsets[4*i+j] = clampi(128+roundi((old-r)*768.),0,255)
	mean_radius /= radii.size()

func _normals() -> void:
	parent_normals = normals
	normals = PackedVector3Array()
	normals.resize(radii.size())
	normals.fill(Vector3.ZERO)
	ao.resize(directions.size())
	for i in directions.size():
		ao[i] = Color(chips[4*i]/255.,chips[4*i+1]/255.,chips[4*i+2]/255.,chips[4*i+3]/255.)
	for h in HISTORY:
		for i in range(0,triangles.size(),3):
			var a := triangles[i]
			var b := triangles[i+1]
			var c := triangles[i+2]
			var p := directions[a]*radii[4*a+h]
			var q := directions[b]*radii[4*b+h]
			var r := directions[c]*radii[4*c+h]
			var n := (r-p).cross(q-p)
			normals[4*a+h] += n
			normals[4*b+h] += n
			normals[4*c+h] += n
		for i in directions.size():
			normals[4*i+h] = normals[4*i+h].normalized()

# Coordinates on the common unit sphere. For angular clasts and crystals,
# UV and UV2 hold an offset from the same surface so the roots track every
# mixture of the four profiles without detaching at a change of detail.
var vertices := PackedVector3Array()
var face_normals := PackedVector3Array()
var uv := PackedVector2Array()
var uv2 := PackedVector2Array()
var shade := PackedColorArray()
var history_radii := PackedFloat32Array()
var history01 := PackedByteArray()
var history23 := PackedByteArray()
var correction := PackedByteArray()
var indices := PackedInt32Array()
var anchor := 0
var mark := 0.

func _encode(i: int) -> void:
	shade.append(ao[i])
	for h in HISTORY:
		history_radii.append(radii[i*4+h])
		correction.append(offsets[i*4+h])
		var q := normals[i*4+h].octahedron_encode()
		if h<2:
			history01.append(roundi(q.x*255.))
			history01.append(roundi(q.y*255.))
		else:
			history23.append(roundi(q.x*255.))
			history23.append(roundi(q.y*255.))

# Each UV component on the shell holds a parent normal and cavity
# value in 24 bits. Interpolate at the straight edge's intersection
# with the bisector so the lighting also follows the geometric morph.
func _parent_normal(i: int) -> void:
	var lanes := Vector4()
	for h in HISTORY:
		var n: Vector3
		var cavity: int
		if i<split:
			n = parent_normals[4*i+h]
			cavity = chips[4*i+h]
		else:
			var a := 4*parents[i*2]+h
			var b := 4*parents[i*2+1]+h
			var t := radii[a]/(radii[a]+radii[b])
			n = parent_normals[a].lerp(parent_normals[b],t).normalized()
			cavity = roundi(lerpf(chips[a],chips[b],t))
		var p := n.octahedron_encode()
		lanes[h] = (roundi(255.*p.x)+256.*roundi(255.*p.y)+65536.*cavity)/16777216.
	uv[i] = Vector2(lanes.x,lanes.y)
	uv2[i] = Vector2(lanes.z,lanes.w)

func _facet(a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (c-a).cross(b-a).normalized()
	for p in [a,b,c]:
		indices.append(vertices.size())
		vertices.append(directions[anchor]+p)
		face_normals.append(n)
		uv.append(Vector2(p.x,p.y))
		uv2.append(Vector2(p.z,mark))
		_encode(anchor)

func _prism(rng: RandomNumberGenerator, basis: Basis, base: Vector3, width: float,
		height: float, quartz: bool) -> void:
	var count := 6 if quartz else rng.randi_range(4,6)
	var bottom := PackedVector3Array()
	var top := PackedVector3Array()
	var rake := rng.randf_range(-.21,.21)
	var cut := rng.randf_range(-.34,.34)
	var thin := rng.randf_range(.68,1.08) if quartz else rng.randf_range(.39,1.01)
	for i in count:
		var az := TAU*float(i)/count
		var point := Vector2.from_angle(az)
		var d := point*width
		if not quartz: d *= rng.randf_range(.76,1.23)
		d.y *= thin
		bottom.append(base + basis*Vector3(d.x,-minf(width*.71,height*.66),d.y))
		d *= .90 if quartz else rng.randf_range(.42,.91)
		var h := height*(.67 if quartz else .72 + cut*point.x + rake*point.y)
		top.append(base + basis*Vector3(d.x,h,d.y))
	var summit := base + basis*Vector3(width*rake,height,width*cut)
	for i in count:
		var j := (i+1)%count
		_facet(bottom[i],bottom[j],top[i])
		_facet(top[i],bottom[j],top[j])
		_facet(top[i],top[j],summit)
		_facet(bottom[j],bottom[i],base - basis.y*width)

# A root may sit at a different radius on each of the four shells.
# Resize an entire cluster together, preserving facet directions, if
# the most exposed variant would enter a reserved approach lane.
func _fit_cluster(start: int) -> void:
	var fit := 1.
	var d := directions[anchor]
	for h in HISTORY:
		var r := radii[anchor*HISTORY+h]
		for i in range(start,vertices.size()):
			var offset := vertices[i]-d
			var tip := (d*r+offset).length()
			var base := d.dot(offset)
			if tip>1.077: fit = minf(fit,(1.077-r)/(tip-r))
			if r+base<.708: fit = minf(fit,(r-.708)/-base)
	if fit>=1.: return
	for i in range(start,vertices.size()):
		var offset := (vertices[i]-d)*fit
		vertices[i] = d+offset
		uv[i] = Vector2(offset.x,offset.y)
		uv2[i].x = offset.z

func _rubble(level: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7381
	for bucket in range(4,level+1):
		var roots := [0,0,0,0,17,68,186][bucket] as int
		# Use original sphere vertices as anchors. Every finer level retains
		# these vertices, with the exact same four radii and orientation.
		var slots := int(10*pow(4.,bucket-1)+2)
		for j in roots:
			anchor = rng.randi()%slots
			var d := directions[anchor]
			var basis := Basis.looking_at(Vector3.FORWARD.slide(d).normalized(),d) if absf(d.z)<.98 else Basis.looking_at(Vector3.RIGHT.slide(d).normalized(),d)
			basis = basis.rotated(d,rng.randf()*TAU)
			var width := .058*pow(.53,bucket-4)*rng.randf_range(.35,1.)
			var quartz := j%7==4
			var group := rng.randi_range(3,6) if quartz else (3 if j%5==1 else 1)
			var category := 2. if quartz else 1.
			mark = category*10. + float(bucket) + rng.randf_range(.012,.978)
			var start := vertices.size()
			for k in group:
				var size := width*(.52 if quartz else 1.)
				var foot := Vector3.ZERO
				var axis := basis.x
				if k>0:
					size *= rng.randf_range(.48,.85)
					var v := Vector2.from_angle(TAU*k/group)
					var outward := basis*Vector3(v.x,0.,v.y)
					axis = d.cross(outward)
					foot = outward*size*rng.randf_range(.62,.95) - d*size*.14
				var height := size*(rng.randf_range(1.91,2.44) if quartz else rng.randf_range(.32,.89))
				var lean := basis.rotated(axis,rng.randf_range(.29,.72) if k>0 else rng.randf_range(-.26,.26))
				_prism(rng,lean,foot,size,height,quartz)
			_fit_cluster(start)

func _build_mesh(level: int) -> void:
	vertices = directions.duplicate()
	face_normals = directions.duplicate()
	uv = PackedVector2Array()
	uv2 = PackedVector2Array()
	uv.resize(directions.size())
	uv2.resize(directions.size())
	history_radii = PackedFloat32Array()
	history01 = PackedByteArray()
	history23 = PackedByteArray()
	correction = PackedByteArray()
	shade = PackedColorArray()
	indices = triangles.duplicate()
	for i in directions.size():
		_encode(i)
		if level>2: _parent_normal(i)
	_rubble(level)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = vertices
	a[Mesh.ARRAY_NORMAL] = face_normals
	a[Mesh.ARRAY_COLOR] = shade
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_TEX_UV2] = uv2
	a[Mesh.ARRAY_CUSTOM0] = history_radii
	a[Mesh.ARRAY_CUSTOM1] = history01
	a[Mesh.ARRAY_CUSTOM2] = history23
	a[Mesh.ARRAY_CUSTOM3] = correction
	a[Mesh.ARRAY_INDEX] = indices
	var shape := ArrayMesh.new()
	var format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT<<Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a,[],{},format)
	shape.custom_aabb = AABB(-Vector3.ONE*1.1,Vector3.ONE*2.2)
	shape.resource_name = "Impact shell %d" % (level-2)
	strata.append(shape)
	print("[BELT_BAKE] level=",level-2," vertices=",vertices.size()," faces=",indices.size()/3,
			" core=",directions.size()," extras=",indices.size()/3-triangles.size()/3)

# The tile combines basalt cleavage, shattered blocks, grains and secondary
# impact pits. Its opposite edges are exact neighbours, including corners.
func _joints(rng: RandomNumberGenerator, cells: int) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in cells*cells:
		result.append(Vector2(rng.randf_range(.04,.96),rng.randf_range(.04,.96)))
	return result

func _joint(p: Vector2, table: PackedVector2Array, cells: int) -> Vector3:
	p *= float(cells)/SIDE
	var base := p.floor()
	var near := INF
	var other := INF
	var seed := 0.
	for iy in range(int(base.y)-1,int(base.y)+2):
		for ix in range(int(base.x)-1,int(base.x)+2):
			var q := table[posmod(iy,cells)*cells+posmod(ix,cells)]
			var dist := p.distance_squared_to(q+Vector2(ix,iy))
			if dist<near:
				other = near
				near = dist
				seed = q.x
			else:
				other = minf(other,dist)
	var radius := sqrt(near)
	return Vector3(radius,sqrt(other)-radius,seed)

func _seamless(n: FastNoiseLite, x: float, y: float) -> float:
	var a := smoothstep(.0,float(SIDE),x)
	var b := smoothstep(.0,float(SIDE),y)
	var first := lerpf(n.get_noise_2d(x,y),n.get_noise_2d(x-SIDE,y),a)
	var last := lerpf(n.get_noise_2d(x,y-SIDE),n.get_noise_2d(x-SIDE,y-SIDE),a)
	return lerpf(first,last,b)

func _aggregate() -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1683937
	var faults := _joints(rng,9)
	var cracks := _joints(rng,31)
	var gravel := _joints(rng,68)
	var stone := noise(2043,.0124,6)
	var shards := noise(29431,.042,4,true)
	var dust := noise(37390,.254,3)
	var bent := noise(10555,.008,5)
	var data := PackedByteArray()
	data.resize(SIDE*SIDE*4)
	for y in SIDE:
		for x in SIDE:
			var broad := _seamless(stone,x,y)
			var warp := _seamless(bent,x,y)
			var ridges := _seamless(shards,x,y)
			var grit := _seamless(dust,x,y)
			var shift := Vector2(warp,broad)*15.+Vector2(ridges,grit)*1.3
			var p := Vector2(x,y)
			var a := _joint(p+shift,faults,9)
			var b := _joint(p+shift*.43,cracks,31)
			var c := _joint(p,gravel,68)
			var major := smoothstep(.0,.11,a.y)
			var minor := smoothstep(.0,.18,b.y)
			var chip := smoothstep(.0,.38,c.y)
			var crystalline := smoothstep(.145,.63,ridges)
			var dusting := .52+.25*broad + .18*(a.z-.5)
			var flakes := .55*major + .33*minor + .12*chip
			var shape := dusting*.7 + flakes*.34
			shape += (ridges-.38)*.17 + .10*grit + .069*(b.z-.5)
			if b.z>.71:
				var u := b.x/.27
				shape -= .17*(1.-smoothstep(.0,.91,u))
				shape += .059*smoothstep(.71,.95,u)*(1.-smoothstep(.95,1.34,u))
			var fissure := clampf(a.y*2.7,.0,1.)*.79+minor*.21
			var value := .47+.41*broad+.17*(a.z-.5)+.19*(b.z-.5)+.13*grit
			var grain := .21*chip+.29*crystalline+.29*c.z+.21*rng.randf()
			var j := (x+y*SIDE)*4
			data[j] = clampi(roundi(255.*shape),0,255)
			data[j+1] = roundi(255.*fissure)
			data[j+2] = clampi(roundi(255.*value),0,255)
			data[j+3] = roundi(255.*grain)
	var image := Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_RGBA8,data)
	image.generate_mipmaps()
	return image

# The texture stores signed slopes in its local frame. Taking these once
# in rock space prevents screen-space derivative noise during a flyby.
func _gradient(tile: Image) -> Image:
	var source := tile.get_data()
	var height := PackedFloat32Array()
	height.resize(SIDE*SIDE)
	for i in height.size():
		var j := i*4
		height[i] = source[j] + .061*source[j+1]+.045*source[j+3]
	var data := PackedByteArray()
	data.resize(SIDE*SIDE*2)
	for y in SIDE:
		var row := SIDE*y
		var above := SIDE*posmod(y+1,SIDE)
		var below := SIDE*posmod(y-1,SIDE)
		for x in SIDE:
			var dx := height[row+posmod(x+1,SIDE)]-height[row+posmod(x-1,SIDE)]
			var dy := height[above+x]-height[below+x]
			data[(row+x)*2] = clampi(128+roundi(dx),0,255)
			data[(row+x)*2+1] = clampi(128+roundi(dy),0,255)
	var tile_gradient := Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_RG8,data)
	tile_gradient.generate_mipmaps()
	return tile_gradient
