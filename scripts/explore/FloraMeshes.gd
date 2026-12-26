extends RefCounted
## Original planetary geometry. Vertex alpha is flexibility. UV2 tags solid leaves,
## bark and cutout sprays so a whole tree can be drawn in one MultiMesh pass.
enum { BLADE, BARK, SPRAY, DISTANT, BLOOM, THICKET, SUCCULENT, BED, LEAF, SEED, HEARTWOOD, TWIG }
const UP := Vector3.UP
const GOLDEN_ANGLE := 2.39996323
var rng := RandomNumberGenerator.new()
var points := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var tags := PackedVector2Array()
var indices := PackedInt32Array()

func _vertex(pos: Vector3, n: Vector3, color: Color, flex: float, uv: Vector2, kind: int) -> void:
	points.append(pos)
	normals.append(n.normalized())
	colors.append(Color(color, flex))
	uvs.append(uv)
	tags.append(Vector2(kind, 0))

func _triangle(a: int, b: int, c: int) -> void:
	indices.append(a)
	indices.append(b)
	indices.append(c)

func _quad(a: int, b: int, c: int, d: int) -> void:
	_triangle(a, b, c)
	_triangle(c, b, d)

func _finish() -> ArrayMesh:
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = points
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_COLOR] = colors
	data[Mesh.ARRAY_TEX_UV] = uvs
	data[Mesh.ARRAY_TEX_UV2] = tags
	data[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	points.clear()
	normals.clear()
	colors.clear()
	uvs.clear()
	tags.clear()
	indices.clear()
	return mesh

func _radial(angle: float) -> Vector3:
	return Vector3(cos(angle), 0, sin(angle))

func _tube(a: Vector3, b: Vector3, r0: float, r1: float, sides: int, color: Color,
		flex := 0.0, kind := BARK, base_flex := 0.) -> void:
	if kind == BARK and r0 < .1: kind = TWIG
	var axis := (b - a).normalized()
	var side := axis.cross(UP if absf(axis.y) < 0.90 else Vector3.RIGHT).normalized()
	var start := points.size()
	for i in sides + 1:
		var u := float(i) / sides
		var n := side.rotated(axis, u * TAU)
		_vertex(a + n * r0, n, color * 0.73, base_flex, Vector2(u, 0), kind)
		_vertex(b + n * r1, n, color, flex, Vector2(u, a.distance_to(b)), kind)
		var k := start + 2 * i
		if i > 0: _quad(k - 2, k - 1, k, k + 1)

## A curved spray carries individual leaflets. V advances from twig to tip.
## Normals follow the crown, so two-sided leaves light as a volume in cross light.
func _spray(tile: int, base: Vector3, axis: Vector3, span: Vector3, arch: Vector3,
		color: Color, flex: float, steps: int, kind := SPRAY, base_flex := 0.) -> void:
	var offset := Vector2(tile % 4, tile / 4)
	var start := points.size()
	var tangent := span.normalized()
	var outward := (axis.normalized() + UP * 0.65).normalized()
	for j in steps + 1:
		var t := float(j) / steps
		# These two sprays end below the atlas edge. Avoid rasterizing the
		# empty upper fifth of green blades on every foreground grass clump.
		if kind == BED and tile < 2: t *= .804 if tile == 0 else .919
		var p := base + axis * t + arch * (4.0 * t * (1.0 - t))
		# Trim empty atlas corners before rasterization. The UV coordinates
		# and geometry contract by the same amount, preserving the silhouette.
		var crop := 1.0
		if kind == BED:
			match tile:
				0: crop -= .418*t*t*t if steps > 1 else .185*t
				1: crop -= .57*t*t*t if steps > 1 else .329*t
				3: crop = .766-.307*t*t
				4: crop = .91-.14*(2.*t-1.)*(2.*t-1.)
				5: crop -= t*t*.55
				6: crop = .41+.55*minf(1.,t*2.7)
				7: crop = .92-.36*t*t
		else:
			if tile in [0,2,6]: crop -= t*t*(.71 if steps > 1 else .44)
			if tile == 3: crop -= t*.61
			if tile in [1,7] and steps > 1: crop -= t*t*t*.39
		for edge in 2:
			var side := float(edge) * 2.0 - 1.0
			var normal := outward + tangent * side * 0.62 + UP * t * 0.32
			if kind == DISTANT or kind == THICKET:
				normal = Vector3(side, t, 0.7)
			var uv := (offset + Vector2(0.03125, 0.03125) + Vector2(.5+side*.5*crop, 1.0 - t) * 0.9375) / Vector2(4, 2)
			_vertex(p + span * (side * .5 * crop), normal, color * (0.71 + 0.48 * t), lerpf(base_flex,flex,t), uv, kind)
		var k := start + j * 2
		if j > 0: _quad(k - 2, k - 1, k, k + 1)

## A folded blade with a raised midrib, veined lamina and independent tip.
func _folded(base: Vector3, axis: Vector3, span: Vector3, arch: Vector3,
		green: Color, flex: float, base_flex := 0.) -> void:
	var start := points.size()
	var n := span.cross(axis).normalized()
	if n.y < 0.: n = -n
	n = (n+UP*.41).normalized()
	_vertex(base,n,green*.49,base_flex,Vector2(.5,0.),LEAF)
	for i in 2:
		var t := .31+.39*i
		var mid := base+axis*t+arch*(4.*t*(1.-t))
		var width := span*(1.-i*.24)
		for j in 3:
			var side := j-1.
			var ridge := .27 if j == 1 else 0.
			var p := mid+width*side+n*ridge*width.length()
			var normal := n+width.normalized()*side*.39
			var col := green*(.66+t*.42+.13*side+ridge*.49)
			_vertex(p,normal,col,lerpf(base_flex,flex,t),Vector2(j*.5,t),LEAF)
	_vertex(base+axis,n+axis.normalized()*.29,green*1.16,flex,Vector2(.5,1.),LEAF)
	for j in 2:
		var k := start+j
		_triangle(start,k+1,k+2)
		_quad(k+1,k+2,k+4,k+5)
		_triangle(k+4,k+5,start+7)

func _broken_limb(base: Vector3, end: Vector3, radius: float, color: Color) -> void:
	# A raised branch collar turns into a dry stub, with split fibres and a
	# recessed centre visible through the broken bark at the far end.
	const SIDES := 7
	var axis := (end-base).normalized()
	var side := axis.cross(UP).normalized()
	var start := points.size()
	for row in 3:
		var t: float = [0.,.26,1.][row]
		var width: float = [1.73,.764,.291][row]
		for i in SIDES+1:
			var u := float(i)/SIDES
			var n := side.rotated(axis,u*TAU)
			var strain := sin(7.54*base.y+3.*u*TAU)
			var split := axis*maxf(0.,strain)*radius*.59 if row==2 else Vector3.ZERO
			var centre := base.lerp(end,t)+UP*radius*sin(t*PI)*.21
			var p := centre+n*radius*(width+strain*.072)+split
			var normal := n+axis*(.93 if not row else .22)
			var c := color*(.76+.18*strain+.14*n.y)
			_vertex(p,normal,c,.0,Vector2(.35*u,t*base.distance_to(end)+base.y),BARK)
			var k := points.size()-1
			if row and i: _quad(k-SIDES-2,k-SIDES-1,k-1,k)
	var core := points.size()
	var exposed := Color(.287,.149,.061)
	_vertex(end-axis*.003,axis,exposed*.86,.0,Vector2.ZERO,HEARTWOOD)
	for i in SIDES+1:
		var rim := points[start+2*(SIDES+1)+i]
		_vertex(rim,axis,exposed,.0,Vector2.from_angle(i*TAU/SIDES),HEARTWOOD)
		if i: _triangle(core,core+i,core+i+1)

func _bole(y: float, height: float) -> Vector3:
	# Bends start above the cylinder used for walking collision. Keeping the
	# same function for boughs and trunk avoids detached limbs at either LOD.
	var f := clampf(y / height, 0., 1.)
	var lean := smoothstep(.06, .82, f)
	var x := sin(f * 6.35) * (0.17 if height > 11. else 0.31)
	return Vector3(x * lean, y, (cos(f * 4.5) + .4) * .19 * lean)

func _trunk(height: float, radius: float, bark: Color, detailed: bool) -> void:
	var sides := 18 if detailed else 7
	var profile := [-0.79, 0.01, 0.17, 0.42, 0.9, 1.77, height*.27, height*.4, height*.54, height*.72, height*.89, height]
	var widths := [1.32, 1.48, 1.42, 1.21, 1.056, 1., .91, .81, .70, .48, .246, .041]
	if not detailed:
		profile = [-0.75, .41, 1.82, height*.36, height*.6, height*.8, height]
		widths = [1.32, 1.19, 1., .84, .64, .36, .053]
	for row in profile.size():
		var y: float = profile[row]
		var core := _bole(y, height)
		for i in sides + 1:
			var u := float(i) / sides
			var a := u*TAU
			var radial := _radial(a)
			var fluting := (sin(a*5.+y*.21) + cos(a*3.0+y*.17)) * .109
			var ridge := smoothstep(-.05, .155, fluting) * exp(-absf(y*2.7))
			var width: float = radius * widths[row] * (1.0 + fluting * .36 + ridge * .44)
			var col := bark * ((1.0 + fluting*.72) * (.49 + smoothstep(-.18, 1.23, y) * .51))
			var n := radial + UP * (.038 + ridge*.36) + radial.cross(UP)*sin(a*6.)*.108
			_vertex(core + radial*width, n, col, 0, Vector2(u, y), BARK)
			var k := points.size() - 1
			if row and i: _quad(k - sides - 2, k - sides - 1, k - 1, k)

func spruce(detailed: bool) -> ArrayMesh:
	rng.seed = 17808
	var bark := Color(.146, .089, .047)
	_trunk(13.3, .29, bark, detailed)
	# Whorls spiral around the trunk. Drooping lower boughs recover at the tip,
	# while the apical whorls become short upward sprays.
	for i in 76:
		var t := (i + rng.randf_range(-.37,.37)) / 76.0
		var side := _radial(i*GOLDEN_ANGLE + rng.randf_range(-.38,.38))
		var across := side.cross(UP)
		var length := (.32+2.86*pow(1.-t,.75)) * rng.randf_range(.66,1.18)
		var start := _bole(2.24 + 10.96*t,13.3)
		var delta := side*length + UP*(1.39*t-rng.randf_range(.31,.91))
		var twist := sin(i*2.82)*.36
		var col := Color(.051,.112,.049).lerp(Color(.143,.205,.064),t*t)
		col *= rng.randf_range(.74,1.23)
		var droop := -UP * length * (.142-.072*t) + across*(twist*.29)
		if not detailed:
			if i % 2 == 0:
				_spray(0, start, delta, (across+UP*(.54+twist))*length*.91, droop, col, .46, 1)
				_spray(0, start, delta, (across-UP*(.69-twist))*length*.81, droop, col, .49, 1)
			continue
		var elbow := start + delta*.53 + droop
		_tube(start, elbow, .017*length, .009*length, 4, bark, .083)
		_tube(elbow, start+delta*.92, .009*length, .005, 3, bark, .21,BARK,.083)
		_spray(0, start, delta, (across+UP*twist)*length*.72, droop, col, .51, 2)
		if i > 24:
			# Short ascending shoots soften the gaps between upper whorls.
			var rise := UP*(.39+.34*t) + side*length*.277 + across*twist
			var offset := elbow.lerp(start+delta*.92,.29)
			_spray(6,offset,rise,across*length*.41+side*.24,-side*.074,
				col*1.15,.42,2,SPRAY,.124)
		for sign_side: int in [-1,1]:
			var fork := delta*.57 + across*(sign_side*.28*length) + UP*(.18+twist*sign_side)
			var span := (across*.47+UP*(.51*sign_side+twist))*length
			_spray(6 if i%4==0 else 0,start+delta*.33+droop*.88,fork,span,-UP*.093,col,.54,2,SPRAY,.057)
			if i%3 != 1:
				# Secondary, pendant fingers break the flat skirt silhouette.
				var tip := elbow.lerp(start+delta*.92,.29)
				var tendril := delta*.26 + across*(sign_side*.194*length) - UP*(.21+.182*length)
				_spray(6,tip,tendril,(across+UP*twist)*length*.47,side*.074,col*1.04,.58,2,SPRAY,.124)
			if i < 36:
				var tip := start+delta*.87-UP*.063
				var growth := delta*.23+across*(sign_side*.13*length)-UP*(.116+.09*length)
				_spray(6,tip,growth,(across*.317+UP*sign_side*.12)*length,
					-UP*.08,col*1.12,.52,2,SPRAY,.194)
	if detailed:
		for i in 8:
			var p := _bole(1.02+i*.38,13.3)
			var side := _radial(i*GOLDEN_ANGLE)
			var end := p + side*rng.randf_range(.32,.93) - UP*.18
			_broken_limb(p+side*.181,end,.074,bark)
			if i%3 == 2:
				_tube(end,end+side*.26+UP*.11,.015,.006,4,bark*.84,.12)
	# A narrow central candle prevents a cut-off top at every level.
	var top := _bole(12.37,13.3)
	for j in 3:
		_spray(0,top,UP*1.638,_radial(1.0472*j)*.936,Vector3.ZERO,Color(.133,.24,.093),.66,1)
	return _finish()

func _silver_limb(base: Vector3, joint: Vector3, elbow: Vector3, end: Vector3,
		radius: float, color: Color) -> void:
	# Continue a flared paper-bark collar across the fork. Averaging the
	# directions at the joints gives both bends a common, closed cross section.
	const SIDES := 6
	var path := [base,base.lerp(joint,.338)-UP*.059,joint,elbow,end]
	var side := (joint-base).cross(UP).normalized()
	var along := 0.
	for row in path.size():
		var p: Vector3 = path[row]
		var axis: Vector3 = (path[mini(row+1,4)]-path[maxi(row-1,0)]).normalized()
		side = side.slide(axis).normalized()
		var width: float = [1.714,1.159,.714,.376,.101][row]
		var chroma: float = [.94,.91,.741,.508,.297][row]
		if row: along += p.distance_to(path[row-1])
		for i in SIDES+1:
			var u := float(i)/SIDES
			var n := side.rotated(axis,u*TAU)
			var curl := .086*cos(3.*u*TAU+.58*row)
			var pos := p+n*radius*(width*(1.+curl))
			var c := color*(chroma+.13*n.y+curl*.41)
			_vertex(pos,n+axis*.065,c,.0,Vector2(.33*u,along+base.y),BARK)
			var k := points.size()-1
			if row and i: _quad(k-SIDES-2,k-SIDES-1,k-1,k)

func aspen(detailed: bool) -> ArrayMesh:
	rng.seed = 21132
	var bark := Color(.353,.31,.243)
	_trunk(9.3,.21,bark,detailed)
	for i in 18:
		var t := (i+rng.randf_range(-.21,.21))/18.
		var side := _radial(i*GOLDEN_ANGLE+rng.randf_range(-.43,.49))
		var across := side.cross(UP)
		var base := _bole(2.51+6.46*t,9.3)
		var reach := (.42+2.35*sin(.75+t*2.08))*rng.randf_range(.66,1.22)
		var rise := rng.randf_range(.83,1.94)
		var joint := base+side*reach*.33+UP*(rise*.58)+across*rng.randf_range(-.31,.31)
		var elbow := joint+side*reach*.38+UP*rise*.19+across*rng.randf_range(-.41,.41)
		var end := elbow+side*reach*.29+UP*rise*.44
		var leaf := Color(.126,.219,.041)*rng.randf_range(.74,1.13)*(.86+.26*t)
		var radius := .086-.057*t
		if not detailed:
			# Preserve the main broken arc as the fine branchlets recede.
			_tube(base,elbow,radius,.024,3,bark*.61)
			_tube(elbow,end,.025,.008,3,bark*.34)
			for s: int in [-1,1]:
				var tilt := UP*1.17+side*.77+across*s*.83
				_spray(1,elbow,tilt,across*1.84+UP*s*.84,UP*.24,leaf,.55,1)
			_spray(7,end,-UP*.97+side*.52,across*1.94,side*.18,leaf,.68,1)
			continue
		_silver_limb(base,joint,elbow,end,radius,bark)
		# Each fork carries both rising shoots and hanging leaflets. Groups
		# branch sideways into gaps instead of forming circular horizontal tiers.
		for j in 4:
			var s := -1. if j%2 else 1.
			var p := joint.lerp(elbow,.43+j*.34) if j<2 else elbow.lerp(end,.36+(j-2)*.61)
			var spread := .61+.19*sin(4.93*i+3.01*j)
			var stem := side*(.27+.11*j)+across*(s*spread)+UP*(.474+.31*cos(i+j))
			var fork := p+stem
			var turn := across*.96-side*.46*s
			_tube(p,fork,.019,.005,3,bark*.34,.132)
			_spray(1,p,stem+UP*.51,turn*1.136+UP*s*.49,UP*.133,leaf,.61,2)
			_spray(7,fork-stem*.21,turn*.49*s+side*.28+UP*.97,side*.73+across*.54*s,
				across*(s*.19),leaf*1.18,.69,2,BED,.104)
			_spray(3,fork,side*.53+across*.23*s-UP*(.72+.24*s),
				turn*.82,side*.172,leaf*.94,.73,3,BED,.132)
			_spray(7,fork,turn*.47*s+UP*.52,side*.51+UP*.42,across*.094,leaf,.48,2,BED,.132)
			if not j%2:
				var apex := fork+side*.43+UP*.27
				_tube(fork,apex,.009,.0023,3,bark*.36,.16,BARK,.132)
				_spray(3,apex,side*.26-UP*.46,turn*.64,side*.047,leaf*1.19,.67,2,BED,.16)
				for k in 2:
					var f := _radial(i+j+k*2.41)
					_folded(apex,f*.116+UP*(.044-.071*k),f.cross(UP)*.039,UP*.018,leaf*1.22,.19,.16)
	# Small dark branches remain visible between the lower patches of foliage.
	if detailed:
		for i in 5:
			var p := _bole(1.24+i*.871,9.3)
			var side := _radial(i*3.717)
			var axis := side*(.32+.177*i)+UP*rng.randf_range(.049,.761)
			_broken_limb(p+side*.124,p+axis,.051,bark*.77)
			if i:
				_spray(3,p+axis*.6,axis*.81,side.cross(UP)*.66,UP*.08,Color(.11,.205,.048),.52,2,BED)
	return _finish()

func shrub() -> ArrayMesh:
	rng.seed = 7026
	for i in 9:
		var out := _radial(i*GOLDEN_ANGLE)
		var base := -UP*.16
		var twig := out*rng.randf_range(.34,.86)+UP*rng.randf_range(.48,1.21)
		_tube(base,twig,.026,.004,3,Color(.121,.065,.029),.14)
		var leaf := Color(.092,.188,.041)*rng.randf_range(.71,1.22)
		var across := out.cross(UP)
		_spray(1,twig*.37,twig*.79+across*.31,across*.76+UP*.32,UP*.09,leaf,.36,2,SPRAY,.052)
		_spray(7,twig*.53,twig*.62-across*.21,across*.78-UP*.41,UP*.1,leaf*1.21,.46,2,BED,.074)
	return _finish()

## Above the immediate shadow range layered boughs keep the trunk
## visible from the side and a canopy footprint visible during descent.
func stand(spruce_tree: bool) -> ArrayMesh:
	_tube(-UP*.78,UP*(12.95 if spruce_tree else 8.86),.272,.037,4,Color(.121,.083,.052))
	for i in 25:
		var side := _radial(i*GOLDEN_ANGLE)
		var across := side.cross(UP)
		var t := i/25.
		if spruce_tree:
			var start := UP*(2.846+10.27*t)
			var radius := 3.2-t*2.52
			var delta := side*radius+UP*(-1.073+1.94*t)
			var width := across*radius*1.52+UP*(1.71*sin(i*1.7))
			var hue := Color(.062,.132,.066)*(.81+.43*t)
			_spray(0,start,delta,width,Vector3.ZERO,hue,.21,1)
		else:
			var start := UP*(3.23+5.73*t)
			var radius := 1.12+1.74*sin(.67+2.48*t)
			var delta := side*radius+UP*(1.76+t*.86)
			var width := across*4.63+UP*(1.74*cos(i*1.41))
			var hue := Color(.14,.213,.062)*(.75+.35*t)
			_spray(1,start,delta,width,Vector3.ZERO,hue,.18,1)
	return _finish()

## One view-aligned canopy costs two triangles. Each mask contains its own
## feathered silhouette and irregular gaps between the branch whorls.
func horizon() -> ArrayMesh:
	# The shader selects the aspen mask, tint and proportions from the
	# instance species. Distant trees thus need just one draw per cell.
	_spray(3,-UP*.55,UP*14.57,Vector3.RIGHT*7.24,Vector3.ZERO,Color(.068,.135,.071),0.,1,DISTANT)
	return _finish()

func copse() -> ArrayMesh:
	_spray(3,-UP*2.7,UP*17.27,Vector3.RIGHT*7.82,Vector3.ZERO,Color(.066,.121,.064),0.,1,THICKET)
	return _finish()

func _herb(base: Vector3, size: float) -> void:
	for i in 8:
		var side := _radial(i*GOLDEN_ANGLE)
		var across := side.cross(UP)
		var extent := size*rng.randf_range(.62,1.05)
		var delta := side*(.91-.052*i)+UP*(.24+.082*i)
		var tip := base+delta*extent
		var knee := base+delta*extent*.58+UP*extent*.172
		var c := Color(.036,.105,.034).lerp(Color(.172,.264,.058),i/9.)
		var start := points.size()
		_vertex(base,UP,c*.48,0.,Vector2.ZERO,BLADE)
		for s: int in [-1,0,1]:
			var n := UP+side*.35+across*.42*s
			var col := c*(1.18 if s==0 else .84)
			var p := knee+across*extent*s*.17+UP*extent*(.039 if s==0 else 0.)
			_vertex(p,n,col,.058,Vector2.ZERO,BLADE)
		_vertex(tip,UP+side*.67,c*1.28,.116,Vector2.ZERO,BLADE)
		for j in 2:
			_triangle(start,start+1+j,start+2+j)
			_triangle(start+1+j,start+4,start+2+j)

func roots() -> ArrayMesh:
	# Splayed buttresses are mapped onto the local slope by VegetationStreamer.
	# Each dark fluted rib passes below the soil at both outer edges.
	rng.seed = 38946
	var oak := Color(.118,.074,.038)
	for i in 8:
		var side := _radial(i*GOLDEN_ANGLE+rng.randf_range(-.29,.29))
		var across := side.cross(UP)
		var span := rng.randf_range(.78,1.58)
		var peak := rng.randf_range(.21,.46)
		var curve := rng.randf_range(-.144,.172)
		var colour := oak.lerp(Color(.125,.124,.058),rng.randf())
		for ring in 8:
			var t := ring/7.
			var rise := peak*(1.-t)*(1.-t)-.053-.082*t+.019*sin(t*16.5+float(i))
			var end := side*(.086+span*t)+across*curve*sin(t*4.15)
			var width := (.133+.04*sin(8.13*t+float(i)))*(1.-t*.79)
			for k in 6:
				var a := PI*k/5.
				var outward := across*cos(a)+UP*sin(a)
				var p := end+outward*width+UP*rise
				if k==0 or k==5: p.y=-.148
				var tint := colour*(.65+.54*sin(a))
				_vertex(p,outward+side*(1.-t),tint,0.,Vector2(k*.051,span*t),BARK)
				var q := points.size()-1
				if ring and k: _quad(q-7,q-6,q-1,q)
		var mat := side*span*.78-UP*.029
		_spray(4,mat-across*.34,across*.68,side*.79,UP*.126,Color(.093,.144,.036),0.,3,BED)
		_spray(2,mat+across*.14,side*.44+UP*.137,across*.48,UP*.041,Color(.112,.177,.034),.16,2,BED)
		if i%2==0:
			_herb(side*span*.8-across*.21-UP*.063,rng.randf_range(.18,.39))
		if i%3==0:
			var p := side*.79+across*.296-UP*.064
			for j in 5:
				var f := _radial(j*GOLDEN_ANGLE)
				if f.dot(side) < -.23: f = (f*.63+side*.597).normalized()
				var axis := f*.39+UP*(.19+j*.064)
				_spray(2,p,axis,f.cross(UP)*.252,UP*.152,Color(.077,.204,.062),.245,3)
	# Maple litter drifts into the lee of the trunk.
	for i in 23:
		var dir := _radial(rng.randf()*TAU)
		var p := dir*rng.randf_range(.386,1.54)-UP*.032
		var a := _radial(rng.randf()*TAU)
		var col := Color(.26,.119,.029).lerp(Color(.139,.086,.036),rng.randf())
		_folded(p,a*.124+UP*.048,a.cross(UP)*.037,UP*.015,col,.0)
	return _finish()

func grass(detailed: bool) -> ArrayMesh:
	rng.seed = 76217
	# A flexible layer of fine shoots fills gaps below the curved blades.
	for i in 2:
		var side := _radial(i*1.9634)
		var axis := UP*(.281+i*.061)+side.cross(UP)*.123
		var p := side*.085-UP*.068
		_spray(5,p,axis,side*.765,Vector3.ZERO,Color(.085,.136,.049),.287,1)
	for i in (19 if detailed else 11):
		var out := _radial(i*GOLDEN_ANGLE+rng.randf_range(-.343,.281))
		var side := out.cross(UP)
		var radius := sqrt(rng.randf())*.371
		var base := out*radius-UP*.071
		var extent := rng.randf_range(.246,.556)*(1.-radius*.56)
		var bend := out*extent*rng.randf_range(.18,.865)
		var tip := base+UP*extent+bend
		var lateral := side*rng.randf_range(.0052,.0101)
		var n := (UP*.93+out*.82).normalized()
		var tone := Color(.069,.145,.041).lerp(Color(.247,.269,.069),rng.randf())
		if i%11==0: tone=Color(.383,.276,.077)
		var k := points.size()
		if not detailed:
			_vertex(base-lateral*1.55,n,tone*.31,0.,Vector2(2,0),LEAF)
			_vertex(base+lateral*1.55,n,tone*.33,0.,Vector2(3,0),LEAF)
			_vertex(tip,UP+n,tone*1.237,.36,Vector2(2.5,1.),LEAF)
			_triangle(k,k+1,k+2)
			continue
		var twist := rng.randf_range(-1.,1.)
		for j in 3:
			var t := j*.35
			var p := base+UP*extent*(1.45*t-.45*t*t)+bend*t*t
			var cross := lateral.rotated(UP,t*twist)*(1.-t*.46-t*t*.52)
			var normal := n.rotated(UP,t*twist*.344)+UP*t*.352
			for side_sign: int in [-1,1]:
				var c := tone*(.26+1.14*t+side_sign*.079)
				var ridge := normal+cross.normalized()*.24*side_sign
				_vertex(p+cross*side_sign,ridge,c,.337*t*t,Vector2(2.5+side_sign*.5,t),LEAF)
			if j:
				var q := points.size()-1
				_quad(q-3,q-2,q-1,q)
		_vertex(tip,UP+n,tone*1.26,.347,Vector2(2.5,1.),LEAF)
		_triangle(k+4,k+5,k+6)
	return _finish()

func _fiddlehead(out: Vector3, height: float) -> void:
	# Continue tangentially from the upright stipe into a tightening spiral.
	var across := out.cross(UP)
	var curve := PackedVector3Array()
	for i in 5:
		var t := i*.25
		curve.append(UP*(height*t-.041)+out*(.105*sin(t*1.57)))
	for i in range(1,17):
		var angle := i*.616
		var radius := .069*exp(-i*.079)
		curve.append(UP*(height-.041+radius*sin(angle))+out*(.174-radius*cos(angle)))
	var start := points.size()
	for i in curve.size():
		var axis := (curve[mini(i+1,curve.size()-1)]-curve[maxi(0,i-1)]).normalized()
		var second := axis.cross(across)
		var radius := .0115-i*.000285
		for j in 4:
			var normal := across*cos(j*PI*.5)+second*sin(j*PI*.5)
			var col := Color(.092,.203,.027).lerp(Color(.309,.381,.066),i*.049)
			_vertex(curve[i]+normal*radius,normal,col,.17*clampf(i*.24,.0,1.),Vector2.ZERO,BLADE)
			var k := start+i*4+j
			var next := start+i*4+(j+1)%4
			if i: _quad(k-4,next-4,k,next)
	for i in range(5,14):
		var s := -1. if i%2 else 1.
		_petal(curve[i],across*.023*s+UP*.012,out*.013,Color(.183,.279,.041),.17,BLADE)

func fern() -> ArrayMesh:
	rng.seed = 1834
	var base := -UP*.069
	for i in 13:
		var out := _radial(i*GOLDEN_ANGLE+rng.randf_range(-.21,.17))
		var across := out.cross(UP)
		var length_m := rng.randf_range(.66,1.14)
		var height := .117+i/16.
		var delta := (out*(.93-height*.56)+UP*height)*length_m
		var span := (across+UP*rng.randf_range(-.31,.31))*.37*length_m
		var tint := Color(.032,.118,.043).lerp(Color(.164,.245,.051),height)
		var arch := UP*(.262*length_m)+across*rng.randf_range(-.064,.075)
		_spray(5,base,delta,span,arch,tint,.356,7,BED)
		# Staggered pinnae rise above the main frond and twist at their tips.
		if i in [3,7,11]:
			for j in 7:
				var t := .19+j*.101
				var p := base+delta*t+arch*(4.*t*(1.-t))
				for side: int in [-1,1]:
					var growth := span*side*(.35-.26*t)+delta*.081+UP*.033
					_petal(p,growth,delta.normalized()*.018,tint*1.23,.356*t,BLADE)
	_fiddlehead(_radial(.6),.61)
	_fiddlehead(_radial(4.29),.43)
	return _finish()

func _petal(base: Vector3, delta: Vector3, cross: Vector3, color: Color, flex: float, kind: int) -> void:
	var k := points.size()
	var n := (UP * 0.94 + delta.normalized()).normalized()
	if kind == BLOOM and delta.length() > .037:
		# Uneven ray lengths and gently twisted sides open into a rolled
		# margin. Keep the same five triangles per petal at every preset.
		var splay := sin(base.x*161.+base.z*176.+cross.x*167.+cross.z*234.)
		var ray := delta*(.969+.088*splay)+UP*(splay*.004)
		var along := ray.normalized()
		var lateral := cross.normalized()
		for j in 3:
			var u: float = [.0,.49,.931][j]
			var width: float = [.14,.744,.612][j]
			for s: int in [-1,1]:
				var p := base+ray*u+cross*s*width*(1.+splay*s*.084)
				p += UP*cross.length()*(u*u*.672-.641*sin(PI*u)+splay*s*u*.233)
				var tint := color.lerp(Color(.626,.249,.029),.71*(1.-u)*(1.-u))
				tint *= (.497+.489*u+.084*s*splay)
				var normal := UP*.94+along*(.57-u*u*1.04)+lateral*(s*.444+splay*u*.44)
				_vertex(p,normal,tint,flex,Vector2(.5+s*.5,u),kind)
			if j:
				var q := points.size()-1
				_quad(q-3,q-2,q-1,q)
		var tip := base+ray+UP*cross.length()*.811+cross*splay*.187
		_vertex(tip,n-along*.89,color,flex,Vector2(.5,1.),kind)
		_triangle(k+4,k+5,k+6)
		return
	var mid := base + delta * 0.66 + UP * cross.length() * 0.28
	_vertex(base, n, color * 0.56, flex, Vector2.ZERO, kind)
	for s: int in [-1, 1]:
		_vertex(mid + cross * s, n + cross.normalized() * 0.16 * s, color * (0.94 + 0.06 * s), flex, Vector2.ZERO, kind)
	_vertex(base + delta, n, color, flex, Vector2.ZERO, kind)
	_triangle(k, k + 1, k + 2)
	_triangle(k + 1, k + 3, k + 2)

func _floret(base: Vector3, out: Vector3, radius: float, purple: Color, flex: float) -> void:
	# Lupine flowers have a raised banner, pale nectar guide and two lateral
	# wings enclosing a narrow keel, all spiralling around the central raceme.
	var across := out.cross(UP)
	var throat := base+(out*.61+UP*.52)*radius
	var n := (out+UP*.45).normalized()
	var start := points.size()
	var ivory := Color(.867,.763,.466)
	_vertex(throat+out*radius*.118,n,ivory,flex,Vector2(2.5,.0),BLOOM)
	for j in 8:
		var angle := (j-3.5)*.686
		var lateral := across*sin(angle)
		var rise := UP*cos(angle)
		var p := throat+(lateral*.572+rise*.59-out*(.07+.088*cos(angle)))*radius
		var rim := purple*(.84+.228*cos(angle)+sin(angle)*.106)
		if j in [3,4]: rim = rim.lerp(Color(.81,.645,.924),.193)
		_vertex(p,n+lateral*.681+rise*.29,rim,flex,Vector2(2.+j/7.,1.),BLOOM)
		if j: _triangle(start,start+j,start+j+1)
	for s: int in [-1,1]:
		var side := across*s
		var k := points.size()
		var a := base+(out*.55+side*.41+UP*.17)*radius
		var b := base+(out*.94+side*.289+UP*.403)*radius
		var tip := base+(out*1.227+side*.053+UP*.289)*radius
		_vertex(base,n,purple*.324,flex,Vector2(2.5,.0),BLOOM)
		_vertex(a,n+side*.89,purple*.527,flex,Vector2(2.,.57),BLOOM)
		_vertex(throat,n,purple*.811,flex,Vector2(3.,.52),BLOOM)
		_vertex(b,n+side*.41,purple*.959,flex,Vector2(2.71,.89),BLOOM)
		_vertex(tip,n+UP*.53,purple*1.24,flex,Vector2(2.4,1.),BLOOM)
		_quad(k,k+1,k+2,k+3)
		_triangle(k+1,k+3,k+4)

func wildflowers(spires: bool) -> ArrayMesh:
	rng.seed = 4394
	for i in (3 if spires else 6):
		var out := _radial(i * GOLDEN_ANGLE)
		var base := out * rng.randf_range(0.06, 0.38) - UP * 0.075
		var height := rng.randf_range(0.59, 0.88) if spires else rng.randf_range(0.40, 0.62)
		var stem := UP * height + out * rng.randf_range(0.01, 0.13)
		var green := Color(.084,.184,.038)
		var flex := 0.47 if spires else 0.34
		_tube(base, base + stem, 0.0065, 0.0035, 4, green, flex, BLADE)
		for j in 6:
			var side := _radial(i + j * GOLDEN_ANGLE)
			var pos := 0.26 + 0.066 * j
			if j%2==0:
				_folded(base+stem*pos,side*.123+UP*.059,side.cross(UP)*.027,UP*.032,green,flex*(pos+.1),flex*pos)
			else:
				_petal(base+stem*pos,side*.102+UP*.039,side.cross(UP)*.023,green,flex*pos,BLADE)
		if spires:
			for j in 21:
				var u := float(j)/21.
				var pos := .59+.407*u
				var side := _radial((j+i*.27)*GOLDEN_ANGLE)
				var extent := .046-.027*u*u
				var purple := Color(.249,.082,.48).lerp(Color(.78,.589,.914),u*.88)
				_floret(base+stem*pos,side,extent,purple,flex*pos)
		else:
			var head := base + stem
			var tilt := out * rng.randf_range(0.044, 0.60)
			for j in 12:
				var side := _radial(j * TAU / 12.0)
				var rise := .013 + side.dot(tilt) * .047
				_petal(head, side * 0.059 + UP * rise, side.cross(UP) * 0.016, Color(.868,.804,.647), flex, BLOOM)
				var k := points.size()
				var gold := Color(0.95, 0.49, 0.04)
				_vertex(head + UP * 0.018, UP, gold, flex, Vector2.ZERO, BLADE)
				_vertex(head + side * 0.022 + UP * 0.006, UP + side, gold * 0.84, flex, Vector2.ZERO, BLADE)
				_vertex(head + _radial((j + 1) * TAU / 12.0) * 0.022 + UP * 0.006, UP + side, gold, flex, Vector2.ZERO, BLADE)
				_triangle(k, k + 1, k + 2)
	return _finish()

func oat() -> ArrayMesh:
	rng.seed = 498
	for i in 7:
		var out := _radial(i*GOLDEN_ANGLE)
		var across := out.cross(UP)
		var root := out*rng.randf_range(.045,.393)-UP*.067
		var stem := UP*rng.randf_range(.477,.798)+out*rng.randf_range(.048,.243)
		var straw := Color(.316,.217,.063).lerp(Color(.483,.386,.134),rng.randf())
		_tube(root,root+stem,.0041,.0024,3,straw,.381,SEED)
		var tip := root+stem
		var bend := out*.094+across*rng.randf_range(-.069,.069)+UP*rng.randf_range(.153,.207)
		var gold := Color(.513,.328,.104).lerp(Color(.734,.548,.224),rng.randf())
		var half := tip+bend*.5+UP*.021
		# The entire rachis remains solid. A cutout supplies fine filaments
		# between the raised spikelets but never supports their weight.
		_tube(tip,half,.0025,.00183,3,straw,.412,SEED,.381)
		_tube(half,tip+bend,.00193,.00109,3,straw,.441,SEED,.412)
		_spray(6,tip,bend,across*.102,UP*.021,gold,.441,2,BED,.381)
		if i%2 == 0:
			for j in 5:
				var dir := _radial(j*GOLDEN_ANGLE)
				var u := .173+.16*j
				var a := tip.lerp(half,u*2.) if u<.5 else half.lerp(tip+bend,u*2.-1.)
				var ear := dir*(.034-.014*u)+UP*.027
				var hue := gold*rng.randf_range(.82,1.08)
				_petal(a,ear,dir.cross(UP)*.0049,hue,.381+u*.06,SEED)
				_petal(a+ear*.761,ear*.716,dir.cross(UP)*.00146,hue,.386+u*.06,SEED)
		else:
			_folded(root+stem*.48,out*.17+UP*.129,across*.009,UP*.046,straw,.24,.186)
	return _finish()

func _corolla(base: Vector3, direction: Vector3, length_m: float, flex: float, tint: Color) -> void:
	var axis := direction.normalized()
	var tangent := axis.cross(UP).normalized()
	var start := points.size()
	# Narrow coral tubes open into a lobed yellow mouth.
	for j in 4:
		var t := [0.,.29,.76,1.][j] as float
		var radius := [0.004,0.013,0.011,0.016][j] as float
		var col := tint.lerp(Color(1.,.61,.062),t*t*.91)
		for i in 6:
			var n := tangent.rotated(axis,i*TAU/6.)
			var rim := .007 if j == 3 and i%2 else 0.
			var p := base+axis*(length_m*t+rim)+n*radius+UP*(sin(t*PI)*.008)
			_vertex(p,n+axis*(t-.41),col*(.47+.51*t),flex,Vector2(4.+(i%2),t),BLOOM)
			if j > 0:
				var k := start+j*6+i
				var next := start+j*6+(i+1)%6
				_quad(k-6,next-6,k,next)
	var throat := points.size()
	_vertex(base+axis*length_m*.83,axis,Color(.17,.027,.005),flex,Vector2(4.5,.11),BLOOM)
	for i in 6: _triangle(throat,start+18+i,start+18+(i+1)%6)
	# A single pollen-tipped filament protrudes past the flared rim.
	var stigma := base+axis*(length_m+.018)
	var stem := points.size()
	_tube(base+axis*length_m*.73,stigma,.0015,.0029,3,Color(.93,.64,.084),flex,BLOOM)
	for k in range(stem,points.size(),2): colors[k].a = flex

func _dry_leaves() -> void:
	for i in 13:
		var out := _radial(i*GOLDEN_ANGLE)
		var side := out.cross(UP)
		var reach := rng.randf_range(.27,.58)
		var arch := rng.randf_range(.074,.21)
		var turn := rng.randf_range(-.19,.19)
		var start := points.size()
		for j in 5:
			var t := j*.25
			var width := .027*(1.12-1.09*t)
			var mid := out*reach*t+side*turn*t*t+UP*(-.031+sin(t*PI)*arch*.84)
			var n := UP+out*(t-.5)*2.
			var gold := Color(.041,.019,.008).lerp(Color(.191,.096,.037),t)
			_vertex(mid-side*width,n-side*.53,gold*.76,.0,Vector2.ZERO,BLADE)
			_vertex(mid+side*width+UP*width*.43,n+side*.37,gold,.0,Vector2.ZERO,BLADE)
			var k := start+2*j
			if j: _quad(k-2,k-1,k,k+1)

## A stiff rosette with fluted leaf margins. Each blade has a cupped section
## and a tapered ochre spine. The flowering morph sends out drooping racemes.
func agave(flowering := false) -> ArrayMesh:
	rng.seed = 17838 if flowering else 34061
	var count := 29 if flowering else 24
	for i in count:
		var u := float(i) / count
		var yaw := i * GOLDEN_ANGLE + rng.randf_range(-.27,.27)
		var out := _radial(yaw)
		var across := out.cross(UP)
		var reach := rng.randf_range(.60,1.08) * (1.-.94*pow(u,1.61))
		var rise := (.17+u*.88) * rng.randf_range(.76,1.07)
		var arch := (.239-u*.37) * rng.randf_range(.62,1.24)
		var breadth := rng.randf_range(.053,.108) * (1.-u*.31) * (.79 if flowering else 1.)
		var twist := rng.randf_range(-.27,.27)
		var green := Color(.035,.117,.075).lerp(Color(.242,.335,.12),u*.77)
		green = green.lerp(Color(.26,.107,.049),maxf(0.,.71-3.74*u))
		if flowering: green = green.lerp(Color(.078,.216,.188),.61)
		var start := points.size()
		for j in 8:
			var t := j * .129
			var x := reach*t*(.57+t*.43) + .054 + .048*(1.-u)
			var y := -.092 + rise*t + arch*sin(t*PI)
			var mid := out*x + UP*y + across*(t*t*twist*.42)
			var forward := (out*reach*(.5+t) + UP*(rise+arch*PI*cos(t*PI))).normalized()
			var n := across.cross(forward).normalized()
			var width := breadth * (.48+.64*sin(t*PI)) * (1.-t*t*.83)
			var ridge := across.rotated(forward,twist*t*1.6)
			for side in 3:
				var s := side-1
				var p := mid + ridge*s*width + n*absf(s)*width*.43
				var normal := n - ridge*s*.43
				var col := green * (.39+.72*smoothstep(.02,.84,t)) * rng.randf_range(.89,1.05)
				_vertex(p,normal,col,.052*t*t,Vector2(.5*side,t),SUCCULENT)
				var k := start + j*3 + side
				if side and j: _quad(k-4,k-3,k-1,k)
		var tip := out * (.054+.048*(1.-u)+reach) + UP*(rise-.092) + across*(twist*.42)
		_vertex(tip,normals[-2],Color(.34,.18,.079),.054,Vector2(.5,1.),SUCCULENT)
		var last := points.size()-1
		_triangle(last-3,last-2,last)
		_triangle(last-2,last-1,last)
	_dry_leaves()
	if flowering:
		var ochre := Color(.174,.132,.039)
		var stalk := UP*1.46 + Vector3(.075,0.,.05)
		_tube(-UP*.047,stalk,.023,.006,7,ochre,.19,BLADE)
		# A terminal cluster is still wrapped in overlapping orange bracts.
		for j in 7:
			var out := _radial(j*GOLDEN_ANGLE)
			var side := out.cross(UP)
			var p := stalk-UP*.028
			var axis := out*(.021-j*.0021)+UP*(.055+j*.005)
			var tip := p+axis
			var color := ochre.lerp(Color(.84,.152,.025),.381+j*.109)
			var k := points.size()
			_vertex(p,out,ochre*.67,.19,Vector2(4.5,.0),BLOOM)
			for i in 6:
				var n := side.rotated(axis.normalized(),i*TAU/6.)
				_vertex(p+axis*.57+n*.0093,n,color,.19,Vector2(4.+(i%2),.59),BLOOM)
			_vertex(tip,axis,color*1.12,.19,Vector2(4.5,1.),BLOOM)
			for i in 6:
				var a := k+1+i
				var b := k+1+(i+1)%6
				_triangle(k,a,b)
				_triangle(k+7,b,a)
		for j in 16:
			var u := float(j)/16.
			var out := _radial(j*GOLDEN_ANGLE)
			var base := stalk*(.69+.302*u)
			var elbow := base + out*(.126-.091*u) + UP*.035
			var flex := (.69+.302*u)*.19
			var branch := points.size()
			_tube(base,elbow,.007,.004,4,ochre,flex,BLADE)
			for k in range(branch,points.size(),2): colors[k].a = flex
			for i in 3:
				var axis := out + out.cross(UP)*(i-1)*.84 + UP*(1.45*u-.86+.09*i)
				var extent := rng.randf_range(.063,.095)*(1.-u*.21)
				var bud := Color(.72,.039,.014).lerp(Color(.93,.18,.022),u)
				_corolla(elbow,axis,extent,flex,bud)
	return _finish()

func stone(detailed: bool) -> ArrayMesh:
	const Outcrop := preload("res://scripts/explore/OutcropMeshes.gd")
	return Outcrop.sculpt(Outcrop.GRANITE if detailed else Outcrop.GRAVEL)
