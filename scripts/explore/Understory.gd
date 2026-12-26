extends "res://scripts/explore/FloraMeshes.gd"
## Elysian undergrowth. The first two layers of the grass clump are identical
## at both distances, retaining coverage as the individual blades recede.

func tussock(detailed: bool) -> ArrayMesh:
	rng.seed = 72613
	for j in (3 if detailed else 2):
		var side := _radial(j*1.954+.31)
		var across := side.cross(UP)
		var base := side*.114-UP*.065
		var axis := UP*(.492-.038*j)+side*(.097+.029*j)
		var color := [Color(.089,.188,.052),Color(.142,.202,.064),Color(.063,.143,.047)]
		_spray(j%2,base,axis,across*(.74-.074*j),-side*.049,color[j],.348,2 if detailed else 1,BED)
	for i in (15 if detailed else 5):
		var out := _radial(i*GOLDEN_ANGLE+rng.randf_range(-.37,.39))
		var radius := sqrt(rng.randf())*.353
		var base := out*radius-UP*.058
		var extent := rng.randf_range(.26,.64)*(1.-radius*.51)
		var bend := out*extent*rng.randf_range(.16,.76)
		var tip := base+UP*extent+bend
		# The second U island describes a grass ribbon, preserving the
		# folded broadleaf coordinates on the first. Keep both LODs in
		# the same material and shadow pass.
		var lateral := out.cross(UP)*rng.randf_range(.0064,.0124)
		var n := (UP*.95+out*.82).normalized()
		var tone := Color(.045,.127,.039).lerp(Color(.237,.304,.081),rng.randf())
		if i%7 == 0: tone = Color(.399,.295,.084)
		var start := points.size()
		if not detailed:
			_vertex(base-lateral*1.56,n,tone*.28,0.,Vector2(2,0),LEAF)
			_vertex(base+lateral*1.56,n,tone*.32,0.,Vector2(3,0),LEAF)
			_vertex(tip,n+UP,tone*1.38,.338,Vector2(2.5,1.),LEAF)
			_triangle(start,start+1,start+2)
			continue
		var twist := rng.randf_range(-1.28,1.52)
		var arch := rng.randf_range(.22,1.15)
		for j in 3:
			var t := j*.35
			var p := base+UP*extent*(t+arch*t*(1.-t))+bend*t*t
			var across := lateral.rotated(UP,t*twist)*(1.-t*.46-t*t*.52)
			var normal := n.rotated(UP,t*twist*.344)+UP*t*.352
			for s: int in [-1,1]:
				var c := tone*(.227+1.23*t+s*.106)
				_vertex(p+across*s,normal+across.normalized()*.31*s,c,.339*t*t,Vector2(2.5+s*.5,t),LEAF)
			if j:
				var k := points.size()-1
				_quad(k-3,k-2,k-1,k)
		_vertex(tip,n+UP,tone*1.42,.352,Vector2(2.5,1.),LEAF)
		_triangle(start+4,start+5,start+6)
	if detailed:
		# Two curled ground leaves bridge the green shoots and last year's thatch.
		for i in 2:
			var out := _radial(i*2.176)
			var base := -UP*.043+out*.13
			var tip := out*.24+UP*(.08+i*.061)
			var hue := Color(.214,.121,.037) if i == 0 else Color(.096,.174,.046)
			_folded(base,tip,out.cross(UP)*.029,UP*.069,hue,.086)
	return _finish()

func sorrel() -> ArrayMesh:
	rng.seed = 5278
	for i in 6:
		var out := _radial(i*GOLDEN_ANGLE)
		var across := out.cross(UP)
		var extent := rng.randf_range(.42,.82)
		var p := out*rng.randf_range(.14,.41)-UP*.036
		var axis := out*extent+UP*rng.randf_range(.11,.35)
		var col := Color(.071,.151,.038).lerp(Color(.153,.227,.05),i/6.)
		_spray(2,p,axis,across*extent,UP*.123,col,.109,3,BED)
		# Young leaves grow in trios from the same petiole.
		var base := out*rng.randf_range(.06,.68)-UP*.054
		var height := rng.randf_range(.17,.34)
		var tip := base+UP*height+across*.042
		_tube(base,tip,.0043,.0021,3,col,.093,BLADE)
		for j in 3:
			var side := _radial(i*.72+j*TAU/3.)
			var leaf := side*rng.randf_range(.054,.092)+UP*.014
			_folded(tip,leaf,side.cross(UP)*.033,UP*.019,col*1.19,.137,.093)
		if i%2 == 0:
			var flower := tip+UP*.094+out*.014
			_tube(tip,flower,.0021,.0013,3,col,.164,BLADE,.093)
			for j in 5:
				var side := _radial(j*TAU/5.)
				_petal(flower,side*.039+UP*.015,side.cross(UP)*.019,Color(.89,.794,.676),.164,BLOOM)
			_petal(flower,UP*.017,across*.011,Color(.92,.44,.047),.164,BLOOM)
	# Dry windblown leaves accumulate beneath the upright stems.
	for i in 9:
		var out := _radial(i*GOLDEN_ANGLE)
		var base := out*rng.randf_range(.04,.76)-UP*.016
		var tint := Color(.127,.069,.021).lerp(Color(.384,.197,.041),rng.randf())
		_folded(base,out*.106+UP*.036,out.cross(UP)*.039,UP*.015,tint,.0)
	return _finish()

func _bracket(base: Vector3, out: Vector3, radius: float) -> void:
	# Amber shelf fungi have a dark central disk, bright growth margin and
	# pale pore layer. Small groupings emerge from the shaded side of a log.
	var start := points.size()
	var across := out.cross(UP)
	for j in 4:
		var t: float = [.12,.66,1.,.206][j]
		var y: float = [.21,.27,.11,-.052][j]
		var color: Color = [Color(.13,.049,.015),Color(.382,.14,.032),Color(.66,.391,.131),Color(.338,.212,.109)][j]
		for i in 10:
			var angle := (i/9.-.5)*3.29
			var side := out*cos(angle)+across*sin(angle)
			var p := base+side*t*radius+UP*radius*(y+.038*sin(i*2.17))
			_vertex(p,side*.44+UP*(-.46 if j==3 else .79),color,.0,Vector2.ZERO,BLADE)
			var k := start+j*10+i
			if i and j: _quad(k-11,k-10,k-1,k)

func deadfall() -> ArrayMesh:
	rng.seed = 61824
	const SIDES := 16
	const RINGS := 11
	var bark := Color(.131,.081,.039)
	var timber := Color(.365,.219,.108)
	for row in RINGS:
		var t := row/(RINGS-1.)
		var centre := Vector3((t-.5)*2.71,.066+.024*sin(t*4.77),.061*sin(t*3.09))
		var r := .174-.059*t
		for i in SIDES+1:
			var u := float(i)/SIDES
			var n := Vector3(0,cos(u*TAU),sin(u*TAU))
			var rib := sin(u*TAU*5.+t*.88)*.083 + cos(u*TAU*3.+t)*.051
			var wear := smoothstep(.91,1.,t)*(.11*cos(u*TAU*6.)+.153*maxf(0.,n.y))
			var p := centre+n*r*(1.+rib)
			p.x += wear
			var tint := bark.lerp(timber,smoothstep(.71,.95,t)*smoothstep(-.4,.51,n.y))
			tint *= (.76+.25*n.y+rib)
			_vertex(p,n,tint,.0,Vector2(u,t*2.71),BARK)
			var k := points.size()-1
			if row and i: _quad(k-SIDES-2,k-SIDES-1,k-1,k)
	# The uneven fracture at one end exposes the growth rings.
	for tip in 2:
		var normal := Vector3.RIGHT*(tip*2.-1.)
		var center := Vector3((tip-.5)*2.71,.062,.0)
		var start := points.size()
		_vertex(center,normal,timber*.61,.0,Vector2.ZERO,HEARTWOOD)
		for i in SIDES+1:
			var rim := points[i+tip*(RINGS-1)*(SIDES+1)]
			_vertex(rim,normal,timber,.0,Vector2.from_angle(i*TAU/SIDES),HEARTWOOD)
			if i: _triangle(start,start+i,start+i+1)
	for i in 9:
		var t := rng.randf()
		var sign_z := -1. if i%2 == 0 else 1.
		var out := Vector3(.42,.27,sign_z).normalized()
		var p := Vector3((t-.5)*2.37,.058,.045)
		var elbow := p+out*rng.randf_range(.21,.46)
		_tube(p,elbow,.043,.023,6,bark)
		_tube(elbow,elbow+out*.19-UP*.13,.023,.009,4,bark*.78)
		if i%2 == 0:
			for j in 3:
				var r := rng.randf_range(.042,.112)
				var x := p.x + j*.104
				var u := clampf(x/2.71+.5,.0,1.)
				var trunk := .174-.059*u
				var root := Vector3(x,.066+.024*sin(u*4.77),.061*sin(u*3.09))
				var shelf := root+UP*trunk*rng.randf_range(.21,.56)
				var lateral := Vector3.BACK*sign_z
				_bracket(shelf+lateral*trunk*.731,lateral,r)
	# Hummocks on the lit edge and arched, dry bracts at the soil contact.
	for i in 16:
		var t := rng.randf()
		var r := .174-.059*t
		var y := .066+.024*sin(t*4.77)+r*.129
		var p := Vector3((t-.5)*2.57,y,.061*sin(t*3.09))
		_spray(4,p-Vector3.BACK*r,Vector3.BACK*(2.*r),Vector3.RIGHT*.442,UP*(r*.919),
			Color(.143,.203,.041),.0,4,BED)
		var side := Vector3.BACK if i%2==0 else Vector3.FORWARD
		p.y = -.034
		var col := Color(.148,.211,.052) if i%3 else Color(.293,.143,.039)
		_folded(p+side*.086,side*.31+UP*.11,Vector3.RIGHT*.045,UP*.064,col,.054)
	return _finish()
