extends RefCounted
## A long-winged, copper-throated sea bird. Mesh coordinates are metres with
## the bill toward -Z. UV2 contains a part identifier and a feather index.
## Both levels use the same wing joints and the same silhouette landmarks.

const BODY := 0
const MANTLE := 1
const PRIMARY := 2
const SECONDARY := 3
const TAIL := 4
const CREST := 5
const EYE := 6
const BILL := 7
const COVERT := 8
const BUTTERFLY := 9
const THORAX := 10

# Sections along the dorsal midline: z, vertical centre, width and height radii.
const TRUNK := [
	Vector4(-.510,.111,.008,.010),
	Vector4(-.488,.118,.049,.048),
	Vector4(-.454,.119,.078,.073),
	Vector4(-.402,.118,.089,.084),
	Vector4(-.345,.117,.088,.083),
	Vector4(-.284,.093,.083,.086),
	Vector4(-.238,.050,.091,.102),
	Vector4(-.169,.012,.116,.127),
	Vector4(-.075,.005,.137,.139),
	Vector4(.039,.004,.141,.129),
	Vector4(.133,.008,.127,.106),
	Vector4(.239,.016,.100,.078),
	Vector4(.343,.029,.068,.046),
	Vector4(.437,.035,.035,.025),
	Vector4(.478,.037,.005,.005),
]
# Airfoil sections: span, leading edge, trailing edge and upper camber.
const WING := [
	Vector4(.063,-.192,.239,.064),
	Vector4(.148,-.205,.218,.074),
	Vector4(.319,-.172,.191,.081),
	Vector4(.473,-.155,.171,.071),
	Vector4(.627,-.190,.137,.062),
	Vector4(.793,-.249,.106,.064),
	Vector4(.925,-.268,.079,.062),
	Vector4(1.067,-.237,.046,.048),
	Vector4(1.179,-.199,.023,.040),
	Vector4(1.30,-.140,-.007,.034),
	Vector4(1.426,-.063,-.039,.025),
]
# Finger-like primaries. Outer quills part near the ends.
const FINGERS := [
	Vector2(.939,.355), Vector2(1.058,.328), Vector2(1.187,.315),
	Vector2(1.321,.294), Vector2(1.477,.261), Vector2(1.585,.202),
	Vector2(1.659,.128), Vector2(1.719,.041), Vector2(1.681,-.048),
	Vector2(1.582,-.131), Vector2(1.444,-.205),
]

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _uv := PackedVector2Array()
var _kind := PackedVector2Array()
var _c := PackedColorArray()
var _i := PackedInt32Array()
var _fine := false

# Linear reflectances. A pale underside is visible against the forest and a
# dark dorsal saddle keeps the outline readable against sky and snow.
const INK := Color(.012,.017,.024)
const SLATE := Color(.042,.077,.102)
const STEEL := Color(.100,.158,.185)
const IVORY := Color(.806,.768,.621)
const RUSSET := Color(.381,.115,.032)
const HONEY := Color(.605,.256,.038)

func _point(p: Vector3, n: Vector3, u: float, v: float, color: Color, part: int, k := 0.) -> void:
	_v.append(p)
	_n.append(n.normalized())
	_uv.append(Vector2(u,v))
	_kind.append(Vector2(part,k))
	_c.append(color)

func _bridge(a: int, b: int) -> void:
	_i.append(a)
	_i.append(a+1)
	_i.append(b)
	_i.append(b)
	_i.append(a+1)
	_i.append(b+1)

func _plumage(z: float, top: float) -> Color:
	var cap := smoothstep(.49,.74,top)
	var face := IVORY.lerp(INK,cap)
	var bib := smoothstep(-.344,-.207,z)*(1.-smoothstep(-.172,.003,z))
	face = face.lerp(RUSSET,bib*(1.-smoothstep(-.75,.15,top))*.98)
	var saddle := IVORY.lerp(STEEL,smoothstep(-.44,.2,top))
	saddle = saddle.lerp(SLATE,smoothstep(-.04,.59,top))
	saddle = saddle.lerp(INK,smoothstep(.193,.444,z)*smoothstep(.0,.48,top))
	return face.lerp(saddle,smoothstep(-.259,-.098,z))

func _loft(rings: Array, steps: int, kind: int, color: Color) -> void:
	var start := _v.size()
	for j in rings.size():
		var ring: Vector4 = rings[j]
		var left: Vector4 = rings[maxi(0,j-1)]
		var right: Vector4 = rings[mini(rings.size()-1,j+1)]
		for k in steps+1:
			var u := float(k)/steps
			var x := sin(TAU*u)
			var y := cos(TAU*u)
			var p := Vector3(x*ring.z,ring.y+y*ring.w,ring.x)
			var along := Vector3(x*(right.z-left.z),right.y-left.y+y*(right.w-left.w),right.x-left.x)
			var n := along.cross(Vector3(y*ring.z,-x*ring.w,0.))
			var tint := color
			if kind == BODY:
				tint = _plumage(ring.x,y)
			elif kind == BILL:
				tint = INK.lerp(color,smoothstep(-.628,-.582,ring.x))
			_point(p,n,u,ring.x,tint,kind)
			if k < steps and j > 0:
				var a := start+(j-1)*(steps+1)+k
				_bridge(a,a+steps+1)

func _oval(center: Vector3, size: Vector3, tint: Color, part: int, rings: int, steps: int) -> void:
	var start := _v.size()
	for j in rings+1:
		var r := PI*(float(j)/rings-.5)
		for k in steps+1:
			var s := TAU*float(k)/steps
			var dir := Vector3(cos(r)*cos(s),sin(r),cos(r)*sin(s))
			_point(center+size*dir,dir/size,float(k)/steps,float(j)/rings,tint,part)
			if k < steps and j > 0:
				var a := start+(j-1)*(steps+1)+k
				_bridge(a,a+steps+1)

func _face(sign_x: float) -> void:
	# A dark lachrymal stripe widens behind the amber orbital ring.
	var x := sign_x
	_oval(Vector3(.085*x,.125,-.414),Vector3(.007,.0155,.016),RUSSET.lerp(INK,.53),EYE,6,12)
	_oval(Vector3(.089*x,.125,-.414),Vector3(.005,.011,.0115),HONEY,EYE,6,12)
	_oval(Vector3(.092*x,.126,-.415),Vector3(.004,.008,.008),INK,EYE,6,12)
	_oval(Vector3(.096*x,.130,-.418),Vector3(.001,.0017,.0017),IVORY,EYE,3,6)
	_oval(Vector3(.034*x,.117,-.538),Vector3(.004,.003,.012),INK,BILL,5,8)
	# Paired short swept nape streamers.
	_quill(Vector3(.061*x,.164,-.386),Vector3(.064*x,.143,-.205),.034,.024,INK,CREST,1)
	_quill(Vector3(.034*x,.178,-.375),Vector3(.049*x,.171,-.236),.023,.022,SLATE,CREST,2)
	# Legs and webbed feet tucked against the undertail during flight.
	_oval(Vector3(.046*x,-.069,.223),Vector3(.026,.024,.084),IVORY.lerp(STEEL,.63),BODY,4,8)
	_oval(Vector3(.057*x,-.073,.320),Vector3(.011,.013,.067),RUSSET.lerp(INK,.53),BILL,3,8)
	_quill(Vector3(.056*x,-.077,.355),Vector3(.080*x,-.069,.453),.024,-.007,INK,CREST,3)

func _airfoil(side: float) -> void:
	var start := _v.size()
	var segments := 12 if _fine else 6
	for j in WING.size():
		var section: Vector4 = WING[j]
		var chord := section.z-section.y
		var thick := minf(.035,chord*.106)
		for k in segments+1:
			var a := float(k)/segments*TAU
			# A rounded leading edge, camber peaked forward of mid-chord and a
			# thin trailing edge where primary and secondary feathers emerge.
			var u := (1.-cos(a))*.5
			var h := section.w + chord*.047*sin(PI*u)
			var y := h+sin(a)*thick*(1.17-.78*u)
			var p := Vector3(section.x*side,y,section.y+chord*u)
			var n := Vector3(.045*side,sin(a),-.25*cos(a)*(1.1-.6*u))
			var tint := SLATE.lerp(STEEL,smoothstep(.06,.68,u))
			tint = tint.lerp(INK,smoothstep(.85,1.3,section.x))
			tint = tint.lerp(IVORY,.67*(1.-smoothstep(.12,.29,u))*(1.-smoothstep(.74,.97,section.x)))
			_point(p,n,section.x,u,tint,MANTLE)
			if k<segments and j>0:
				var i := start+(j-1)*(segments+1)+k
				_bridge(i,i+segments+1)

# Explicit curved vane geometry. The quill and two independently sloped barbs
# form a shallow keel. Edges narrow to individual flexible tips.
func _quill(base: Vector3, tip: Vector3, width: float, bend: float, tint: Color, part: int, index: int) -> void:
	var n_steps := 8 if _fine else 2
	var n_cols := 2 if _fine else 1
	var delta := tip-base
	var edge := delta.cross(Vector3.UP).normalized()
	var start := _v.size()
	for j in n_steps+1:
		# Spend most stations on the rounded distal margin. The longer
		# primaries taper earlier than the overlapping inner vanes.
		var v := 1.-pow(1.-float(j)/n_steps,1.66) if _fine else float(j)/n_steps
		var bulge := sin(v*PI)
		var taper := 6. if part==PRIMARY or part==CREST else 22.
		var breadth := width*(.73+.29*bulge)*sqrt(maxf(.008,1.-pow(v,taper)))
		var p := base+delta*v+Vector3.UP*(bend*bulge)
		for k in n_cols+1:
			var u := float(k)/n_cols
			var lateral := 2.*u-1.
			var keel := .12*breadth*(1.-absf(lateral)) if _fine else 0.
			var n := Vector3.UP+edge*(lateral*.18)-delta.normalized()*(bend*cos(PI*v)*PI/maxf(.05,delta.length()))
			var pos := p+edge*(breadth*lateral)+Vector3.UP*keel
			_point(pos,n,u,v,tint,part,float(index))
			if k<n_cols and j>0:
				var a := start+(j-1)*(n_cols+1)+k
				_bridge(a,a+n_cols+1)

func _fan(side: float) -> void:
	for i in FINGERS.size():
		var u := float(i)/(FINGERS.size()-1)
		var end: Vector2 = FINGERS[i]
		var base := Vector3(side*(.669+.424*u),.065-.035*u,-.037-.114*u)
		var tip := Vector3(side*end.x,.014+.092*u*u,end.y)
		var tint := STEEL.lerp(INK,.52+.4*u)
		_quill(base,tip,.097-.015*u,.015-.025*u,tint,PRIMARY,i)
	var count := 11 if _fine else 6
	for i in count:
		var u := float(i)/(count-1)
		var base := Vector3(side*(.105+u*.591),.079-u*.023,.028-u*.088)
		var tip := Vector3(side*(.168+.687*u),.022-.014*u,.297+.071*sin(u*2.35)+.003*sin(float(i)*2.65))
		_quill(base,tip,.069 if _fine else .129,.021,STEEL.lerp(SLATE,u),SECONDARY,i)
	if _fine:
		for i in 15:
			var u := float(i)/14.
			var base := Vector3(side*(.107+.792*u),.115-.033*u,-.092-.042*u)
			var tip := Vector3(side*(.191+.886*u),.083-.032*u,.234-.087*u*u)
			_quill(base,tip,.062,.010,STEEL.lerp(SLATE,u),COVERT,i)
		# Slotted leading feathers by the wrist.
		for i in 2:
			_quill(Vector3(side*.74,.082,-.21),Vector3(side*(1.02+i*.065),.092-i*.007,-.292+i*.034),.043,.018,INK,COVERT,15+i)

func _tail() -> void:
	var count := 11 if _fine else 7
	for i in count:
		var angle := 2.*float(i)/(count-1)-1.
		var outer := absf(angle)
		var tip := Vector3(angle*.234,.038+.015*outer,.758+.103*pow(outer,4.0))
		var base := Vector3(angle*.047,.019+outer*.012,.243)
		_quill(base,tip,.049 if _fine else .079,.02,SLATE.lerp(INK,outer),TAIL,i)

func build(close: bool) -> ArrayMesh:
	_fine = close
	if close:
		var rings := []
		for j in TRUNK.size()-1:
			var a: Vector4 = TRUNK[maxi(j-1,0)]
			var b: Vector4 = TRUNK[j]
			var c: Vector4 = TRUNK[j+1]
			var d: Vector4 = TRUNK[mini(j+2,TRUNK.size()-1)]
			rings.append(b)
			rings.append((b+c)*.5625-(a+d)*.0625)
		rings.append(TRUNK[-1])
		_loft(rings,24,BODY,IVORY)
	else:
		_loft(TRUNK.slice(0,TRUNK.size(),2),8,BODY,IVORY)
	_loft([Vector4(-.658,.069,.002,.003),Vector4(-.651,.097,.008,.012),
		Vector4(-.630,.111,.016,.017),Vector4(-.563,.117,.034,.022),
		Vector4(-.475,.116,.044,.035)],14 if close else 5,BILL,HONEY)
	if close:
		_loft([Vector4(-.633,.094,.006,.003),Vector4(-.604,.090,.023,.007),
			Vector4(-.483,.086,.036,.014)],8,BILL,RUSSET)
	for side: float in [-1.,1.]:
		_airfoil(side)
		_fan(side)
		if _fine: _face(side)
	_tail()
	var mesh := _finish()
	# Include the swept tips during the full downstroke for shadow culling.
	mesh.custom_aabb = AABB(Vector3(-1.85,-1.7,-.82),Vector3(3.7,3.4,1.92))
	return mesh

# A much smaller visitor to the meadow next to the ramp. The folded and
# extended silhouettes are real geometry even at a grazing view angle.
func pollinator() -> ArrayMesh:
	_oval(Vector3.ZERO,Vector3(.003,.003,.018),INK,THORAX,4,6)
	_oval(Vector3(0.,0.,-.011),Vector3(.0037,.0037,.005),SLATE,THORAX,3,6)
	var outline := [Vector2(1,-10),Vector2(18,-21),Vector2(39,-29),
		Vector2(51,-28),Vector2(48,-18),Vector2(43,-8),Vector2(38,-5),
		Vector2(41,-1),Vector2(38,7),Vector2(32,12),Vector2(31,23),
		Vector2(25,17),Vector2(20,21),Vector2(12,18),Vector2(1,8)]
	for side: float in [-1.,1.]:
		var start := _v.size()
		_point(Vector3(.017*side,.001,-.003),Vector3.UP,.34,.50,HONEY,BUTTERFLY)
		for j in outline.size()+1:
			var p: Vector2 = outline[j%outline.size()]
			var pos := Vector3(p.x*side,.8*sin(float(j)*1.3),p.y)*.001
			_point(pos,Vector3.UP,p.x/51.,(p.y+29.)/52.,HONEY,BUTTERFLY)
			if j:
				_i.append(start)
				_i.append(start+j)
				_i.append(start+j+1)
		_quill(Vector3(.002*side,0.,-.014),Vector3(.008*side,.004,-.027),.00048,.001,INK,THORAX,0)
	var mesh := _finish()
	mesh.custom_aabb = AABB(Vector3(-.06,-.06,-.05),Vector3(.12,.12,.1))
	return mesh

func _finish() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_TEX_UV2] = _kind
	arrays[Mesh.ARRAY_COLOR] = _c
	arrays[Mesh.ARRAY_INDEX] = _i
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh
