extends "res://scripts/explore/BotanicalDetail.gd"
## Vegetative and reproductive detail around the lower, walkable canopy.
## The trunk, collision and branch structure beneath these additions are
## identical to the interactive trees at other presets.

func _form(species: int) -> void:
	match species:
		Species.SPRUCE:
			_plates(false)
			_whorls()
		Species.ASPEN:
			_plates(true)
			_birch()
		Species.ROOT: _moss()
		Species.LOG: _nursery()
		Species.SHRUB: _thicket()

func _plates(silver: bool) -> void:
	# Barycentric samples follow the actual split of each fluted trunk quad.
	# The peeling strips emerge directly from the existing bark surface.
	const STRIDE := 19
	for i in (84 if silver else 118):
		var row := rng.randi_range(1,5)
		var k := row*STRIDE+rng.randi_range(0,17)
		var u := rng.randf()
		var v := rng.randf()
		var p := source[k]
		if u+v <= 1.:
			p += (source[k+1]-p)*u+(source[k+STRIDE]-p)*v
		else:
			p = source[k+STRIDE+1]
			p += (source[k+STRIDE]-p)*(1.-u)+(source[k+1]-p)*(1.-v)
		var n := source_normal[k].lerp(source_normal[k+1],u).normalized()
		var up := (source[k+STRIDE]-source[k]).normalized()
		var tangent := n.cross(up).normalized()
		var c := source_color[k].lerp(source_color[k+STRIDE],v)
		var uv := Vector2(lerpf(source_uv[k].x,source_uv[k+1].x,u),p.y)
		# Silver bark curls across the grain. Coarser, longer pine scales
		# lift out along the trunk. Keep their texture attached to the bole.
		var size := rng.randf_range(.017,.068) if silver else rng.randf_range(.043,.194)
		var width := rng.randf_range(.0029,.0081) if silver else rng.randf_range(.007,.023)
		var axis := tangent if silver else up
		var across := up if silver else tangent
		var lift := .0047 if silver else .0089
		var twist := rng.randf_range(-.479,.341)
		var change := rng.randf_range(.93,1.22)
		var circumference := TAU*maxf(.17,p.slide(UP).length())
		_anchor(p,.0,.61)
		for j in 5:
			var t := j*.25
			var envelope: float = [.24,.814,1.,.72,.414][j]
			for column in 3:
				var s := column-1.
				var lateral := width*(s*envelope+twist*t)*rng.randf_range(.84,1.11)
				var ledge := size*(t+rng.randf_range(-.076,.076))
				var offset := axis*ledge+across*lateral
				var tex := uv+Vector2(offset.dot(tangent)/circumference,offset.y)
				var edge := lift*(sin(2.42*t)-.28*s*s+.14*t*s)-.0018
				if j==0: edge = -.0032
				var normal := n+across*(s*.427+.074*t)+axis*(.39*t-.143)
				var tint := c*(change+.128*t+.061*s)
				_vertex(p+offset+n*edge,normal,tint,.0,tex,BARK)
				var index := points.size()-1
				if j and column: _quad(index-4,index-3,index-1,index)

func _cone(p: Vector3, axis: Vector3, flex: float, silver: bool) -> void:
	var along := axis.normalized()
	var across := along.cross(Vector3.RIGHT).normalized()
	var tip := p+axis
	var scale := .007 if silver else .029
	var base := Color(.226,.131,.034) if silver else Color(.151,.066,.029)
	var light := Color(.421,.304,.121) if silver else Color(.332,.176,.059)
	_anchor(p,flex,.83)
	_tube(p,tip,scale*.41,scale*.19,5,base,flex+.06,TWIG,flex)
	var rows := 7 if silver else 8
	var sectors := 4 if silver else 6
	for j in rows:
		var t := .114+.789*j/rows
		var radius := scale*pow(sin(t*PI),.64)
		var c := base.lerp(light,t*.49)
		for i in sectors:
			var a := TAU*(i+.48*j)/sectors
			var out := across.rotated(along,a)
			var side := along.cross(out)
			var k := points.size()
			var f := flex+t*.06
			var origin := p+axis*t
			var end := origin+out*radius*.99+axis*.119
			var span := side*radius*.617
			var middle := origin+out*radius*.73+axis*.063
			_vertex(origin,out,c*.313,f,Vector2(.5,.0),SCALE)
			_vertex(middle-span,out-side*.44,c*.751,f+.004,Vector2(.0,.54),SCALE)
			_vertex(middle+span,out+side*.44,c*1.171,f+.004,Vector2(1.,.54),SCALE)
			_vertex(end,out+along*.41,light,f+.007,Vector2(.5,1.),SCALE)
			_triangle(k,k+1,k+2)
			_triangle(k+1,k+2,k+3)

func _whorls() -> void:
	var count := 0
	var cones := 0
	for stem in _stems(TWIG):
		if stem.tip.y > 7.77 or stem.root_flex < .06: continue
		count += 1
		var axis := (stem.tip-stem.foot).normalized()
		var lateral := axis.cross(UP).normalized()
		var t := rng.randf_range(.59,.961)
		var p := stem.point(t)
		var flex := stem.motion(t)
		if mature and cones < 4 and count%6==1:
			_cone(p,Vector3(.013,-.156,.027),flex,false)
			cones += 1
		var tone := Color(.029,.094,.042).lerp(Color(.108,.199,.051),rng.randf())
		for j in (2 if mature else 1):
			var s := -1. if j else 1.
			var direction := axis*.67+lateral*s*.391-UP*rng.randf_range(.1,.69)
			var delta := direction*rng.randf_range(.25,.563)
			var mid := p+delta*.544-UP*.051
			var tip := p+delta+UP*.071
			_anchor(p,flex,rng.randf_range(.747,1.))
			var wood := Color(.104,.063,.029)
			_cord(p,mid,.0054,wood,flex,flex+.113,TWIG)
			_cord(mid,tip,.0041,wood,flex+.113,flex+.206,TWIG)
			for k in 13:
				var u := (k+.51)/13.
				var a := p.lerp(mid,2.*u) if u<.5 else mid.lerp(tip,2.*u-1.)
				var n := lateral.rotated(direction.normalized(),k*GOLDEN_ANGLE)
				var needle := (n*.86+direction*.461+UP*.068)*rng.randf_range(.044,.109)
				var f := flex+u*.211
				var lime := Color(.219,.314,.087)
				var hue := tone.lerp(lime,(.28 if mature else .761)*u*u)
				_leaf(a,needle,needle.cross(axis).normalized()*.0041,UP*.009,
					hue,f,f+.071,1,NEEDLE,s*.46,.19)
			_bud(tip,direction*.027+UP*.034,.0071,Color(.31,.327,.084),flex+.206,NEEDLE)

func _birch() -> void:
	var count := 0
	for stem in _stems(TWIG):
		if stem.tip.y > 8.44 or stem.width < .014 or stem.width > .022: continue
		var tip := stem.tip
		var f := stem.flex
		var out := (tip-stem.foot).normalized()
		var lateral := out.cross(UP).normalized()
		var wood := Color(.137,.086,.038)
		var canopy := Color(.075,.164,.044).lerp(Color(.201,.321,.059),rng.randf())
		if not mature: canopy = canopy.lerp(Color(.194,.317,.071),.28)
		if mature and count%7 == 1: _cone(tip,-UP*.143+lateral*.014,f,true)
		count += 1
		var axis := out*.329+lateral*rng.randf_range(-.24,.23)-UP*(.474 if mature else .291)
		var inner := tip+axis*.5+UP*.061
		_anchor(tip,f,rng.randf_range(.762,1.))
		_cord(tip,inner,.0066,wood,f,f+.143,TWIG)
		_cord(inner,tip+axis,.0043,wood,f+.143,f+.267,TWIG)
		for i in (7 if mature else 5):
			var t := (i+.65)/(7. if mature else 5.)
			var s := -1. if i%2 else 1.
			var foot := tip.lerp(inner,t*2.) if t<.5 else inner.lerp(tip+axis,2.*t-1.)
			var dir := (out*.449+lateral*s*.718+UP*rng.randf_range(-.62,.45)).normalized()
			var p := foot+dir*.034
			var flex := f+t*.271
			var span := dir.cross(UP).normalized()*rng.randf_range(.028,.046)
			_cord(foot,p,.0024,wood,flex,flex+.012,TWIG)
			_leaf(p,dir*rng.randf_range(.081,.138),span,UP*.023,canopy*rng.randf_range(.62,1.24),
				flex+.012,flex+.123,5,LAMINA,rng.randf_range(-.91,.891),.367)

func _thicket() -> void:
	var twig := 0
	var fruit := Color(.37,.046,.023)
	for stem in _stems(TWIG):
		var out := (stem.tip-stem.foot).normalized()
		var along := out.cross(UP).normalized()
		var green := Color(.047,.132,.029).lerp(Color(.137,.237,.044),rng.randf())
		for j in 2:
			var t := .61+j*.371
			var a := stem.point(t)
			var f := stem.motion(t)
			_anchor(a,f)
			var axis := out*.236+along*(j-.5)*.417
			var tip := a+axis
			_cord(a,tip,.0059,Color(.183,.091,.031),f,f+.147,TWIG)
			for k in (6 if mature else 4):
				var u := (k+.79)/(6. if mature else 4.)
				var p := a+axis*u
				var dir := axis.normalized().rotated(UP,(.79 if k%2 else -.79))
				var flex := f+u*.147
				_leaf(p,dir*.137+UP*.019,dir.cross(UP).normalized()*.039,
					UP*.028,green*rng.randf_range(.68,1.17),flex,flex+.086,4,LAMINA,
					rng.randf_range(-.96,.97),.307)
			if not j or twig%3: continue
			for i in 4:
				var lateral := _radial(i*GOLDEN_ANGLE)
				var p := tip+lateral*.021-UP*.031
				_cord(tip,p,.0019,green,f+.147,f+.15)
				_bud(p,-UP*.031,.0161,fruit if mature else green,f+.15,WAX)
				_bud(p-UP*.029,-UP*.004,.0047,Color(.082,.042,.011),f+.15,SCALE)
		twig += 1

func _moss() -> void:
	# Tiny pairs of spore capsules project above a softly tufted leaf mat.
	var count := 0
	for k in source.size():
		if source_tag[k].x!=BARK or source_normal[k].y < .496: continue
		if source[k].y < .017 or k%2: continue
		var p := source[k]
		var n := source_normal[k]
		_anchor(p,.0,.78)
		var color := Color(.034,.079,.014).lerp(Color(.146,.197,.028),rng.randf())
		for j in 7:
			var out := _radial(j*GOLDEN_ANGLE)
			var axis := out*.051+n*rng.randf_range(.019,.074)
			_leaf(p,axis,out.cross(UP)*.009,UP*.013,color,.0,.032,1,NEEDLE)
		if count%7==0:
			for j in 2:
				var capsule := p+UP*(.072+.019*j)+n*.038+Vector3.RIGHT*.014*j
				_cord(p,capsule,.00142,color,.0,.026)
				_bud(capsule,UP*.011+n*.006,.0044,Color(.384,.218,.048),.026,SCALE)
		count += 1

func _cap(foot: Vector3, height: float, radius: float, orange: bool) -> void:
	var p := foot+UP*height
	_anchor(foot,.0,.91)
	var gold := Color(.569,.173,.027) if orange else Color(.276,.113,.048)
	var ivory := Color(.412,.304,.163)
	_tube(foot,p,radius*.169,radius*.111,6,ivory,.0,TWIG)
	var start := points.size()
	const SIDES := 11
	for ring in 6:
		var width: float = [.14,.59,1.,.83,.394,.033][ring]
		var rise: float = [-.07,-.126,-.13,.164,.383,.471][ring]
		for i in SIDES+1:
			var u := float(i)/SIDES
			var out := _radial(u*TAU)
			var center := p+out*width*radius
			var top := center+UP*(rise+.031*cos(6.*u*TAU))*radius
			var n := out*width+UP*(-.78 if ring<2 else .23+.216*(ring-2))
			var tone := ivory if ring<3 else gold*(1.312-.161*(ring-3))
			_vertex(top,n,tone,.0,Vector2(u,ring*.2),CAP)
			var k := points.size()-1
			if i and ring: _quad(k-SIDES-2,k-SIDES-1,k-1,k)
	var center := points.size()
	_vertex(p+UP*radius*.483,UP,gold,.0,Vector2(.5,1.),CAP)
	for i in SIDES: _triangle(center,center-1-i,center-2-i)

func _nursery() -> void:
	# The top of every ring belongs to the broken bole. Attach plates,
	# lacquered caps and spore-bearing moss directly to those ridges.
	for j in range(1,10):
		var center := j*17
		for i in [0,1,2,14,15]:
			var k := center+int(i)
			var p := source[k]
			var n := source_normal[k]
			_anchor(p)
			# Thin curled slivers peel from the ridges of the fallen bole.
			# Continue its cylindrical bark coordinates across their surfaces.
			if j < 9 and rng.randf() < .61:
				var span := Vector3.RIGHT.cross(n).normalized()
				var reach := rng.randf_range(.047,.212)
				var width := rng.randf_range(.009,.027)
				var lift := rng.randf_range(.007,.017)
				var tint := source_color[k]*rng.randf_range(.83,1.083)
				for r in 5:
					var t := r*.25
					var warp := sin(t*2.39)
					for side in 3:
						var s := side-1.
						var lateral := width*(s+rng.randf_range(-.21,.223))*(.59+.42*warp)
						var dx := reach*(t+rng.randf_range(-.061,.079))
						var delta := Vector3.RIGHT*dx+span*lateral
						var offset := lift*(warp-.18-.27*s*s)
						var tex := source_uv[k]+Vector2(lateral/(.964-.031*j),dx)
						_vertex(p+delta+n*offset,n+span*s*.432-UP*.087,tint,.0,tex,BARK)
						var v := points.size()-1
						if r and side: _quad(v-4,v-3,v-1,v)
			if i==0 or i==14:
				for z in 6:
					var f := _radial(z*GOLDEN_ANGLE)
					var axis := f*.036+n*rng.randf_range(.026,.05)
					_leaf(p,axis,f.cross(UP)*.009,UP*.011,Color(.129,.182,.027),
						.0,.033,1,NEEDLE)
		if j in [2,3,7] and mature:
			_cap(source[center+1]-UP*.01,.092,.057,true)
			_cap(source[center+15]-UP*.012,.054,.038,false)
		elif not mature and j in [1,8]:
			_cap(source[center+15]-UP*.012,.069,.049,false)
