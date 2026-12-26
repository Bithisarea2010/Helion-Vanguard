extends RefCounted
## Angular joint planes intersect each contour of the stone. The same fissures
## continue through successive layers and across a tilted, chipped cap.
enum { GRANITE, LEDGE, BUTTE, BASALT, BRECCIA, SPALL, GRAVEL }
# Each section lists radius, height, and the light reaching recesses. Lower
# rings are buried below the sampled slope to tolerate terrain LOD changes.
const PROFILES := [
	# Mossy granite
	[Vector3(.80, -.71, .62), Vector3(1., -.12, .66), Vector3(.99, .16, .79),
	 Vector3(.96, .39, .94), Vector3(.93, .60, .97), Vector3(.83, .78, .95),
	 Vector3(.71, .86, .96), Vector3(.46, .93, .97), Vector3(.22, .96, 1.)],
	# Sandstone ledge
	[Vector3(.82, -.63, .65), Vector3(.98, -.10, .75), Vector3(1., .04, .87),
	 Vector3(.99, .17, .93), Vector3(.86, .23, .69), Vector3(.81, .29, .45),
	 Vector3(.89, .34, .57), Vector3(.94, .39, .92), Vector3(.94, .45, .96),
	 Vector3(.86, .53, .73), Vector3(.78, .63, .54), Vector3(.77, .70, .53),
	 Vector3(.87, .75, .98), Vector3(.85, .82, 1.), Vector3(.77, .86, .92),
	 Vector3(.60, .88, .97), Vector3(.42, .91, .98), Vector3(.18, .92, 1.)],
	# Undercut butte
	[Vector3(.85, -.56, .65), Vector3(1., -.02, .72), Vector3(.98, .13, .86),
	 Vector3(.89, .24, .89), Vector3(.83, .29, .65), Vector3(.83, .48, .86),
	 Vector3(.79, .52, .79), Vector3(.70, .58, .47), Vector3(.72, .67, .53),
	 Vector3(.78, .71, .89), Vector3(.80, .82, .97), Vector3(.80, .88, .94),
	 Vector3(.69, .94, .98), Vector3(.50, .95, .97), Vector3(.24, .96, .99)],
	# Basalt slab
	[Vector3(.85, -.62, .65), Vector3(1., -.08, .68), Vector3(.96, .21, .94),
	 Vector3(.92, .33, .79), Vector3(.89, .44, .94), Vector3(.83, .53, .89),
	 Vector3(.79, .71, .87), Vector3(.68, .81, .94), Vector3(.54, .91, .97),
	 Vector3(.34, .95, .95), Vector3(.18, .97, 1.)],
	# Broken breccia
	[Vector3(.69, -.74, .61), Vector3(.88, -.15, .66), Vector3(1., .08, .82),
	 Vector3(.94, .29, .94), Vector3(.92, .44, .88), Vector3(.81, .49, .59),
	 Vector3(.78, .61, .72), Vector3(.785, .67, .95), Vector3(.71, .82, .89),
	 Vector3(.68, .86, .98), Vector3(.42, .93, .96), Vector3(.19, .95, .98)],
	# Detached spall
	[Vector3(.82, -.70, .57), Vector3(1., .09, .77), Vector3(.92, .43, .85),
	 Vector3(.85, .73, .96), Vector3(.63, .86, .99), Vector3(.25, .91, .98)],
	# Gravel
	[Vector3(.83, -.68, .56), Vector3(1., .15, .84), Vector3(.68, .79, .96)]
]
const SIDES := [21, 21, 19, 20, 23, 11, 6]
const JOINTS := [7, 7, 6, 6, 8, 6, 5]
const SLOPE := [Vector2(.23, -.16), Vector2(.28, .12), Vector2(-.209, -.122),
	Vector2(.34, -.19), Vector2(-.12, -.37), Vector2(-.23, -.13), Vector2(.14, -.27)]

static func sculpt(form: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 132655 + form * 612737
	var sides: int = SIDES[form]
	var profile: Array = PROFILES[form]
	var layers := profile.size()
	var small := form == SPALL or form == GRAVEL
	var sandstone := form == LEDGE or form == BUTTE
	var joints: int = JOINTS[form]
	var planes := PackedVector2Array()
	for i in joints:
		var azimuth := TAU * (i + rng.randf_range(-.21, .21)) / joints
		planes.append(Vector2.from_angle(azimuth) / rng.randf_range(.72, 1.05))
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var shift := Vector2.from_angle(rng.randf()*TAU) * (.07 if sandstone else .18)
	var slope: Vector2 = SLOPE[form]
	var scar := rng.randf() * TAU
	for i in sides:
		var angle := TAU * (i + rng.randf_range(-.16, .16)) / sides
		var direction := Vector2.from_angle(angle)
		var clip := 0.001
		for plane in planes:
			clip = maxf(clip, direction.dot(plane))
		var split := smoothstep(.806, 1., cos(angle - scar))
		var split2 := smoothstep(.73, 1., cos(2.*angle + scar))
		var radius := minf(1.19, 1./clip) * (1.-.203*split-.102*split2)
		var lee := smoothstep(-.37, .88, cos(angle*2. + scar))
		var dip := sin(angle*2.7 + scar)*.021 + rng.randf_range(-.029, .029)
		var flow := rng.randf_range(-.028, .028)
		var shade := rng.randf_range(.65, 1.) * (1.-.38*split)
		for j in layers:
			var band: Vector3 = profile[j]
			var lip := sin(angle*3. + band.y*11.) * (1. - band.z)
			var wear := .064*lip + cos(band.y*5.2+angle*3.)*.039
			# Windward faces break across the contours. Undercut beds
			# survive in protected pockets on the lee side.
			var ring := band.x
			if sandstone:
				var falloff := .39 if form == LEDGE else .23
				var face := (1.-maxf(band.y,0.)*falloff)*band.x if j >= layers-3 else 1.-maxf(band.y,0.)*falloff
				ring = lerpf(face, ring,.13+.76*lee)
			var r := radius * ring * (1.+wear+rng.randf_range(-.026, .026))
			var xz := direction * r + shift * band.y
			var edge := dip + flow*band.y + rng.randf_range(-.007, .007)
			var y := band.y + slope.dot(xz) + edge*band.x
			# One side falls away along a broken joint. Preserve the nearly
			# horizontal laminae of the weathered sandstone shelves.
			y -= (.10 if sandstone else .142)*split2*band.x
			y -= maxf(0., xz.x + .26*xz.y - .24)*(.59 if sandstone else .74)
			y -= maxf(0., -.35*xz.x - xz.y - .27)*(.36 if sandstone else .49)
			points.append(Vector3(xz.x, y, xz.y))
			var shade_band := lerpf(.94,band.z,.21+.79*lee) if sandstone else band.z
			colors.append(Color(shade_band, shade, 1.-split*.73, 1.))
			if j > 0:
				var p := i*layers + j-1
				var next := ((i+1)%sides)*layers + j-1
				# Godot's front face is clockwise. Alternating the diagonals
				# keeps each triangular cut local to the original chipped edge.
				if (i+j)%2:
					indices.append_array(PackedInt32Array([p, next, p+1, p+1, next, next+1]))
				else:
					indices.append_array(PackedInt32Array([p, next, next+1, p, next+1, p+1]))
	var bottom := points.size()
	points.append(Vector3(0., -.81, 0.))
	var top := points.size()
	points.append(Vector3(shift.x, .958+slope.dot(shift), shift.y))
	colors.append(Color(.5, .8, 1., 1.))
	colors.append(Color(.98, .91, .93, 1.))
	for i in sides:
		var base := i*layers
		var neighbor := ((i+1)%sides)*layers
		indices.append_array(PackedInt32Array([neighbor, base, bottom, base+layers-1, neighbor+layers-1, top]))
	# Corner-angle weighting keeps long thin cut faces from pinching the
	# cap. A narrow edge at a fracture has its own shading normal.
	normals.resize(points.size())
	for i in range(0, indices.size(), 3):
		for j in 3:
			var vi := indices[i+j]
			var a := points[indices[i+(j+2)%3]] - points[vi]
			var b := points[indices[i+(j+1)%3]] - points[vi]
			normals[vi] += a.cross(b).normalized() * a.angle_to(b)
	for i in normals.size(): normals[i] = normals[i].normalized()
	for i in range(0, indices.size(), 3):
		var face := (points[indices[i+2]]-points[indices[i]]).cross(points[indices[i+1]]-points[indices[i]]).normalized()
		for j in 3:
			var vi := indices[i+j]
			var cosine := normals[vi].dot(face)
			if cosine > (.61 if small else .69): continue
			indices[i+j] = points.size()
			points.append(points[vi])
			colors.append(colors[vi])
			normals.append(face.lerp(normals[vi], clampf(.23+cosine*.16, .04, .32)).normalized())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	if small:
		for i in colors.size(): colors[i].a = 0.
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# A handful of representative rings survives for close collision. Their
	# points share the actual split edges and cap, including the underside of
	# low ledges. Samples stay in mesh space until a player approaches.
	if form != GRAVEL:
		var hull := PackedVector3Array()
		for level: float in [-.6, .12, .43, .80, .936]:
			var ring := 0
			for i in layers:
				if absf(profile[i].y-level) < absf(profile[ring].y-level): ring = i
			for i in range(0, sides, 1 if small else 2):
				hull.append(points[i*layers+ring])
		hull.append(points[bottom])
		hull.append(points[top])
		mesh.set_meta(&"solid_profile", hull)
	return mesh
