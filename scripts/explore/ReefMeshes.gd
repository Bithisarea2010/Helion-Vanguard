extends RefCounted
## Pure geometry builder for the cove. The worker produces packed arrays,
## never SceneTree, GPU or physics objects. One shape per species and age is
## instanced across the reef. Poses supply the final width and height.
enum Species { KELP, BRAIN, ANEMONE, GRASS, SPONGE }
enum Role { STONE, STIPE, BLADE, BLADDER, BRAIN, COLUMN, TENTACLE, MOUTH,
	SPONGE, GRASS, ROOT }
const DRIFT := [.34,.0,.162,.291,.0]
const GOLDEN := 2.39996323
const UP := Vector3.UP
const FORMS := 10

var _positions := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _uv := PackedVector2Array()
var _roles := PackedVector2Array()
var _triangles := PackedInt32Array()
var _rng := RandomNumberGenerator.new()
var _quality: int
var _adult: bool
var _tissue := PackedByteArray()
var _side: int
var kits: Array[Array] = []

func build(quality: int, pixels: PackedByteArray, size: int) -> void:
	_quality = quality
	_tissue = pixels
	_side = size
	for index in FORMS:
		var kind := index/2
		_adult = index%2==1
		_rng.seed = 89602+kind*5781+index*3142
		match kind:
			Species.KELP: _kelp()
			Species.BRAIN: _coral()
			Species.ANEMONE: _anemone()
			Species.GRASS: _seagrass()
			Species.SPONGE: _chimneys()
		kits.append(_pack())
	_tissue.clear()

func _pack() -> Array:
	# A unit enclosing cylinder is also the placement contract. Preserve
	# slopes under anisotropic scaling through the inverse normal transform.
	var radius := .001
	var height := .001
	for p in _positions:
		radius = maxf(radius,Vector2(p.x,p.z).length())
		height = maxf(height,p.y)
	var scale := Vector3(radius,height,radius)
	for i in _positions.size():
		_positions[i] /= scale
		_normals[i] = (_normals[i]*scale).normalized()
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = _positions
	data[Mesh.ARRAY_NORMAL] = _normals
	data[Mesh.ARRAY_COLOR] = _colors
	data[Mesh.ARRAY_TEX_UV] = _uv
	data[Mesh.ARRAY_TEX_UV2] = _roles
	data[Mesh.ARRAY_INDEX] = _triangles
	_positions = PackedVector3Array()
	_normals = PackedVector3Array()
	_colors = PackedColorArray()
	_uv = PackedVector2Array()
	_roles = PackedVector2Array()
	_triangles = PackedInt32Array()
	return data

func _vertex(p: Vector3, n: Vector3, c: Color, uv: Vector2, role: int, flex := .0, mask := .0) -> void:
	_positions.append(p)
	_normals.append(n.normalized())
	_colors.append(Color(c,flex))
	_uv.append(uv)
	_roles.append(Vector2(role,mask))

func _tri(a: int,b: int,c: int) -> void:
	_triangles.append(a)
	_triangles.append(b)
	_triangles.append(c)

func _quad(a: int,b: int,c: int,d: int) -> void:
	_tri(a,b,c)
	_tri(c,b,d)

func _radial(turn: float) -> Vector3:
	return Vector3(cos(turn),0.,sin(turn))

func _scallop(yaw: float) -> float:
	return .066*cos(yaw*4.+.39)+.052*sin(yaw*7.+.61)

func _tube(path: PackedVector3Array, widths: PackedFloat32Array, sides: int,
		base: Color, tip: Color, role: int, flex0: float, flex1: float,
		mask := .0, round_tip := false) -> void:
	# Parallel transport keeps a tube's seam from spinning at a tight turn.
	var across := Vector3.ZERO
	var tangent := Vector3.ZERO
	var last := path.size()-1
	for j in path.size():
		var lower := maxi(j-1,0)
		var upper := mini(j+1,last)
		var d := path[upper]-path[lower]
		tangent = d.normalized()
		across = across.slide(tangent)
		# Match the rim coordinates of the oral disc even after a bend.
		if across.length_squared()<.0001 or (j==last and role==Role.COLUMN):
			across = tangent.cross(UP if absf(tangent.y)<.8 else Vector3.RIGHT)
		across = across.normalized()
		var lateral := tangent.cross(across)
		var taper := (widths[lower]-widths[upper])/maxf(.0001,d.length())
		var t := float(j)/last
		var c := base.lerp(tip,t)
		var flex := lerpf(flex0,flex1,t)
		for i in sides+1:
			var u := float(i)/sides
			var out := across*cos(u*TAU)+lateral*sin(u*TAU)
			var n := (out+tangent*taper).normalized()
			if j==last and round_tip: n = n.lerp(tangent,.42)
			var p := path[j]+out*widths[j]
			if role==Role.COLUMN:
				var ripple := _scallop(atan2(out.z,out.x))
				p += (out*.051+UP*.497)*ripple*t*t
			_vertex(p,n,c,Vector2(u,t),role,flex,mask)
			var k := _positions.size()-1
			if i and j: _quad(k-sides-2,k-sides-1,k-1,k)
	if not round_tip: return
	var centre := _positions.size()
	_vertex(path[last]+tangent*widths[last]*.594,tangent,tip,
		Vector2(.5,1.),role,flex1,mask)
	for i in sides: _tri(centre,centre-i-1,centre-i-2)

func _stone(centre: Vector3, size: Vector3, sides: int, phase: float) -> void:
	# Low eroded limestone with recessed strata. The fluted skirt starts
	# below grade and each shoulder recedes at a slightly different angle.
	var cream := Color(.159,.102,.056)
	var dark := Color(.031,.033,.021)
	var rounds := 4 if sides>=8 else 3
	for row in rounds:
		var t := float(row)/(rounds-1)
		var span := 1.-.716*t*t+.138*sin(t*PI)
		for i in sides+1:
			var u := float(i)/sides
			var theta := u*TAU+.169*t
			var out := _radial(theta)
			var flute := .173*cos(5.*theta+phase)+.157*sin(3.*theta+phase)
			var height := .72*t+.31*t*t-.224+.214*flute+.151*cos(theta*4.-phase+t)
			var p := centre+(out*span*(1.+flute)+UP*height)*size
			var n := (out*(1.27-t)+UP*t*t+out.cross(UP)*flute)/size
			var c := dark.lerp(cream,t*(.803+.174*cos(theta*3.+phase)))
			_vertex(p,n,c,Vector2(u,t),Role.STONE,.0,t)
			var k := _positions.size()-1
			if i and row: _quad(k-sides-2,k-sides-1,k-1,k)
	var cap := _positions.size()
	_vertex(centre+UP*size.y*.959,UP,cream,Vector2(.5,1.),Role.STONE,.0,1.)
	for i in sides: _tri(cap,cap-1-i,cap-2-i)

func _footing(extent: float, height: float) -> void:
	_stone(Vector3.ZERO,Vector3(extent,height,extent*.811),
		[7,8,10,12,15][_quality],.7 if _adult else 1.77)
	for i in [1,2,3,4,5][_quality]:
		var radius := extent*(.241+.136*cos(i*63.))
		var centre := _radial(.716+i*GOLDEN)*extent*.833
		_stone(centre,Vector3(radius,height*.791,radius*.844),5,i*1.7)

func _blade(base: Vector3,out: Vector3, reach: float, lift: float, width: float, phase: float,
		green: Color, flex0: float, flex1: float, grass := false) -> void:
	# Undulate the edges independently from the midrib. Rotation around
	# the curved tangent gives the viewer both fluted front and underside.
	var across := out.cross(UP)
	var delta := out*reach+UP*lift
	var bend := out*(lift*(.37 if not grass else -.239))+UP*reach*.17
	var sway := across*width*.634
	var curl := 1.04*sin(phase)+.362
	var rows: int = [4,5,7,9,13][_quality] if _adult else [3,4,5,7,9][_quality]
	if grass: rows = [2,3,4,5,7][_quality] if _adult else [2,2,3,4,5][_quality]
	var half := _quality>=2 and (_adult or not grass or _quality>2)
	var columns := 3 if half else 2
	var role := Role.GRASS if grass else Role.BLADE
	var root := _positions.size()
	for j in rows:
		var t := float(j)/rows
		var wave := t*TAU+phase
		var arc := delta*t+bend*sin(t*PI)+sway*t*sin(wave)
		var tangent := (delta+bend*(PI*cos(t*PI))+sway*(sin(wave)+t*TAU*cos(wave))).normalized()
		var lateral := across.rotated(tangent,curl*t+.23*sin(wave)).slide(tangent).normalized()
		var n := tangent.cross(lateral)
		var girth := width*(.052+1.013*pow(sin(PI*t),.866))*(.848+.163*t)
		if grass: girth = width*(.71+.715*pow(sin(PI*t),.69))*(1.-.73*t)
		var level := lerpf(flex0,flex1,t)
		var tint := green*(.439+.63*t+.164*sin(t*PI))
		for i in columns:
			var u := float(i)/(columns-1)
			var s := u*2.-1.
			var crinkle := sin(23.*t+phase*2.+s*1.14)*(.117 if grass else .207)
			var pleat := s*s*(.483+crinkle)
			var p := base+arc+girth*(s*lateral+n*pleat)
			var normal := n-lateral*s*(.472+crinkle)
			_vertex(p,normal,tint*(1.-.184*s*s),Vector2(u,t),role,level,phase)
			var k := _positions.size()-1
			if i and j: _quad(k-columns-1,k-columns,k-1,k)
	var tip := _positions.size()
	_vertex(base+delta+sway*sin(phase),_normals[-1]+UP*.32,green*1.173,
		Vector2(.5,1.),role,flex1,phase)
	for i in columns-1:
		var a := root+(rows-1)*columns+i
		_tri(a,a+1,tip)

func _kelp() -> void:
	_stone(Vector3.ZERO,Vector3(.482,.345,.317),8,.413)
	for i in [2,3,4,6,9][_quality]:
		var radius := .116+.036*cos(i*4.186)
		_stone(_radial(i*GOLDEN)*.418,Vector3(radius,.163,radius*.89),5,i*6.417)
	var hold := Color(.101,.069,.021)
	for i in [3,4,6,8,11][_quality]:
		var out := _radial(i*GOLDEN)
		var tip := out*(.32+.094*sin(i*1.482))-UP*.054
		var elbow := out*.241+UP*.114+out.cross(UP)*.041
		_tube([UP*.289,elbow,tip],[.031,.021,.0046],4,hold,hold*.59,Role.ROOT,.0,.0)
		if _quality>=2 and i%2==0:
			_tube([elbow,tip+out.cross(UP)*.126],[.014,.0039],3,hold,hold*.46,Role.ROOT,.0,.0)
	var stipes := 2 if _adult else 1
	var lengths: int = [8,10,12,15,19][_quality] if _adult else [7,8,10,11,13][_quality]
	var sides: int = [3,4,4,5,7][_quality]
	for branch in stipes:
		var yaw := 1.961*branch+.061 if _adult else .93
		var out := _radial(yaw)
		var ac := out.cross(UP)
		var length := 3.82 if not branch else 2.076
		var path := PackedVector3Array()
		var radii := PackedFloat32Array()
		var olive := Color(.176,.206,.038) if _adult else Color(.132,.251,.061)
		for j in lengths+1:
			var t := float(j)/lengths
			var axis := out*(.161*sin(t*7.23+yaw)+t*(.376 if not branch else .596))
			var lateral := ac*(.204*sin(t*5.41+yaw)-.06)
			var p := UP*(.034+length*t)+axis+(.25+t*.75)*lateral
			path.append(p)
			radii.append(.028-.021*t)
		_tube(path,radii,sides,hold,olive,Role.STIPE,.0,.918)
		for j in range(1,lengths+1):
			var t := float(j)/lengths
			var p := path[j]
			var count := 1 if j<3 else 2
			for turn in count:
				var phase := _rng.randf_range(.0,TAU)
				var radial := _radial(yaw+j*GOLDEN+turn*2.813+.217*sin(phase))
				var breadth := (.061+.078*sin(t*PI))*_rng.randf_range(.661,1.284)
				var reach := (.301+.378*sin(t*PI))*(1.25-.541*t)*_rng.randf_range(.617,1.213)
				var lift := .21+_rng.randf_range(-.031,.453)+.28*t+.116*cos(j*2.7+turn)
				var hue := Color(.042,.129,.054).lerp(olive,_rng.randf_range(.063,.91))
				hue = hue.lerp(Color(.396,.299,.061),.46*t*t)
				var axis := radial*.057+UP*.066
				var tip := p+axis
				var f := t*.918
				if _quality>=2 or (turn==0 and j%2):
					var radius := .029+.009*cos(phase)
					_tube([p,p+axis*.56,tip],[.007,radius,.009],sides,
						Color(.192,.156,.036),Color(.447,.272,.058),Role.BLADDER,f,f+.031,phase)
				else:
					tip = p
				_blade(tip,radial,reach,lift,breadth,phase,hue,f+.031,minf(1.,f+.291))

func _seagrass() -> void:
	# Leave individual shoots rising from the sand. A darkened basal
	# sheath and fine, tapering tips keep the contact soft at eye height.
	if _adult:
		_stone(Vector3(-.14,.0,.137),Vector3(.458,.271,.412),7,.43)
		_stone(Vector3(.192,.0,.345),Vector3(.211,.141,.174),5,1.91)
	elif _quality>=1:
		_stone(Vector3(.282,.0,-.061),Vector3(.293,.178,.142),5,2.77)
	for i in [7,9,11,15,19][_quality]+(3 if _adult else 0):
		var g := _rng.randf()
		var radial := _radial(GOLDEN*i+2.148*g)
		var offset := radial*_rng.randf_range(.027,.486)
		var root := offset-UP*.061
		var reach := _rng.randf_range(.146,.463)
		var height := _rng.randf_range(.273,.911)
		var width := _rng.randf_range(.019,.046)
		var hue := Color(.029,.121,.063).lerp(Color(.217,.296,.057),g*.881)
		if i%13==2: hue = Color(.225,.179,.063)
		_blade(root,radial,reach,height,width,g*TAU,hue,.0,.98,true)

func _height(uv: Vector2) -> float:
	var p := uv*_side-Vector2.ONE*.5
	var x := floori(p.x)
	var y := floori(p.y)
	var mask := _side-1
	var a := (y&mask)*_side
	var b := ((y+1)&mask)*_side
	var ia := x&mask
	var ib := (x+1)&mask
	var bottom := lerpf(_tissue[4*(a+ia)],_tissue[4*(a+ib)],p.x-x)
	var top := lerpf(_tissue[4*(b+ia)],_tissue[4*(b+ib)],p.x-x)
	return lerpf(bottom,top,p.y-y)/255.

func _coral() -> void:
	_footing(.934,.368)
	var rows: int = [6,8,11,15,21][_quality] if _adult else [5,6,8,9,13][_quality]
	var sides: int = [13,17,24,32,49][_quality] if _adult else [11,14,15,20,28][_quality]
	if _adult:
		_dome(Vector3(-.133,.39,.066),Vector3(.836,.742,.779),
			.171,rows,sides,.94)
		_dome(Vector3(.549,.321,.387),Vector3(.423,.563,.452),
			.69,maxi(4,rows/2),maxi(8,sides/2),.54)
		_dome(Vector3(-.043,.281,-.654),Vector3(.47,.481,.397),
			1.417,maxi(4,rows/2),maxi(8,sides/2),.49)
	else:
		_dome(Vector3(.028,.346,-.013),Vector3(.89,.719,.834),
			1.2,rows,sides,.76)

func _dome(center: Vector3, size: Vector3, phase: float, rows: int, sides: int, span: float) -> void:
	# Equal-area polar coordinates have no pole pinching or seam down the
	# crown. Coarse displacement and the finer light response share a field.
	var base := _positions.size()
	var offset := Vector2(phase,phase*.317)
	var white := Color.WHITE
	var apex := UP*(size.y*(1.022+.063*(_height(offset)-.5)))
	_vertex(center+apex,UP,white,offset,Role.BRAIN,.0,1.)
	for j in range(1,rows+1):
		var theta := 1.968*j/rows
		var arc := sin(theta)
		var rise := cos(theta)
		for i in sides:
			var a := i*TAU/sides+phase
			var out := _radial(a)
			var n := out*arc+UP*rise
			var uv := offset+Vector2(out.x,out.z)*span*sin(.5*theta)
			var ripple := (.086*sin(5.*a+phase)+.073*sin(3.*a+theta*1.14))*arc
			var knit := .063*(_height(uv)-.5)
			var point := center+n*size*(1.+ripple+knit+.022*rise)
			var light := .43+.57*smoothstep(-.26,.62,rise)
			_vertex(point,n/size,white*light,uv,Role.BRAIN,.0,rise)
		for i in sides:
			var k := base+1+(j-1)*sides+i
			var next := base+1+(j-1)*sides+(i+1)%sides
			if j==1: _tri(base,k,next)
			else: _quad(k-sides,next-sides,k,next)

func _disc(center: Vector3, axis: Vector3, radius: float, sides: int, base: Color,
		edge: Color, role: int, flex: float) -> void:
	# A dished oral disc tapers into a recessed aperture. All surfaces are
	# opaque, so the water column can integrate correctly up to each polyp.
	var side := axis.cross(Vector3.RIGHT).normalized()
	var along := axis.cross(side)
	var start := _positions.size()
	_vertex(center-axis*radius*.26,axis,base*.164,Vector2(.5,.5),role,flex,.0)
	for j in 3:
		var r: float = [.156,.62,1.][j]
		var y: float = [-.096,-.031,.0][j]
		var tint := base.lerp(edge,r)
		for i in sides:
			var angle := i*TAU/sides
			var out := side*cos(angle)+along*sin(angle)
			var ripple := _scallop(atan2(out.z,out.x))
			var p := center+axis*radius*y+out*r*radius+(out*.051+axis*.497)*ripple*r
			var uv := Vector2(.5,.5)+Vector2.from_angle(angle)*.5*r
			_vertex(p,axis-out*(1.-r),tint,uv,role,flex,r)
		for i in sides:
			var a := start+1+j*sides+i
			var b := start+1+j*sides+(i+1)%sides
			if not j: _tri(start,a,b)
			else: _quad(a-sides,b-sides,a,b)

func _anemone() -> void:
	_footing(.716,.332)
	var body := Color(.209,.065,.037)
	var blush := Color(.548,.218,.087)
	var white := Color(.916,.717,.484)
	var high := Color(.946,.838,.439)
	var p := Vector3(.031,.374,.039)
	var sides: int = [8,12,16,20,29][_quality]
	_tube([-UP*.02,UP*.171,UP*.262,p-UP*.071,p],
		[.471,.447,.398,.469,.487],sides,body*.267,blush,Role.COLUMN,.0,.12)
	_disc(p,UP,.487,sides,body*.298,blush,Role.MOUTH,.12)
	var rings: int = [2,2,3,3,4][_quality] if _adult else [2,2,2,3,3][_quality]
	var count: int = [7,10,12,14,17][_quality]
	var tube_sides: int = [3,4,4,5,7][_quality]
	for ring in rings:
		# The longest tentacles rise toward the night sky. Shorter outer
		# ones lean across the stone, exposing the pleated column beneath.
		var a := float(ring)/(rings-1)
		var members := count-4+ring*3-(0 if _adult else 1)
		for j in members:
			var yaw := (j+.37*ring)*TAU/members+.047*sin(j*57.31)
			var out := _radial(yaw)
			var lateral := out.cross(UP)
			var phase := _rng.randf()*TAU
			var origin := p+out*(.149+.218*a)-UP*(.036+.012*a)+UP*_scallop(yaw)*.44
			var reach := _rng.randf_range(.089,.243)+a*.269
			var rise := _rng.randf_range(.492,.861)-a*.297
			var span := out*reach+UP*rise+lateral*.113*sin(phase)
			var width := _rng.randf_range(.036,.064)*(1.-.079*a)
			var path := PackedVector3Array()
			var radii := PackedFloat32Array()
			var segments: int = [4,5,6,7,9][_quality]
			for i in segments+1:
				var t := float(i)/segments
				var curl := lateral*sin(t*4.77+phase)*t*.091
				var wave := sin(PI*t)*(UP*(.036+.126*a)-out*.084)
				var tip := t*t*t*(out*.106+UP*.044)*sin(phase)
				path.append(origin+span*t+wave+curl+tip)
				var bulb := smoothstep(.623,.841,t)*(1.-.884*smoothstep(.841,1.,t))
				radii.append(width*(1.-.73*t+.403*bulb))
			var tip_tone := white.lerp(high,_rng.randf())*(.87+.111*a)
			_tube(path,radii,tube_sides,blush*.534,tip_tone,Role.TENTACLE,.12,.973,phase,true)

func _chimneys() -> void:
	# A small filter-feeding colony inhabits the shaded gaps. Each sponge
	# tapers to a rolled lip. Deep recessed oscula stay dark at grazing angles.
	_footing(.781,.279)
	var count: int = [3,4,5,6,8][_quality] if _adult else [2,3,3,4,5][_quality]
	var sides: int = [6,7,8,10,13][_quality]
	var rust := Color(.432,.098,.052)
	var light := Color(.794,.356,.141)
	for tube in count:
		var u := float(tube)/count
		var out := _radial(tube*GOLDEN)
		var axis := (UP+out*(.081+u*.591)).normalized()
		var lateral := axis.cross(Vector3.RIGHT).normalized()
		var foot := out*.41*sqrt(u)
		var height := (1.-.42*u)*_rng.randf_range(.694,1.169)
		var radius := (.235-.067*u)*_rng.randf_range(.76,1.03)
		var upper := foot+axis*height
		for row in 7:
			var r: float = [.67,1.,.844,.861,1.01,.851,.591][row]
			var t: float = [.0,.28,.59,.902,.98,1.,.756][row]
			for j in sides+1:
				var angle := float(j)*TAU/sides
				var dir := lateral.rotated(axis,angle)
				var depth := t*height+cos(angle*3.+t)*.051*r
				var mid := foot+axis*depth
				var p := mid+dir*radius*r*(1.+.093*cos(5.*angle))
				var n := dir
				if row==5: n = axis-dir*.11
				if row==6: n = -dir
				var tone := rust.lerp(light,t*.491)*(.328+t*.471)
				if row==6: tone *= .219
				_vertex(p,n,tone,Vector2(angle/TAU,t),Role.SPONGE,.0,float(row)/6.)
				var k := _positions.size()-1
				if row and j: _quad(k-sides-2,k-sides-1,k-1,k)
		var cavity := _positions.size()
		_vertex(upper-axis*height*.493,axis,rust*.053,Vector2(.5,.53),Role.SPONGE,.0,1.)
		for i in sides: _tri(cavity,cavity-i-1,cavity-i-2)
