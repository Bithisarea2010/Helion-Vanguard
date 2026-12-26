extends "res://scripts/explore/BotanicalDetail.gd"
## Individual grass sheaths, fern pinnae, composite flowers and waxy rosettes.

func _form(species: int) -> void:
	match species:
		Species.GRASS: _blades(false)
		Species.DRY: _blades(true)
		Species.FERN: _pinnae()
		Species.DAISY: _disk()
		Species.LUPINE: _palmate()
		Species.SORREL: _wood_sorrel()
		Species.OAT: _spikelets()
		Species.AGAVE: _margins(false)
		Species.AGAVE_BLOOM: _margins(true)

func _blades(dry: bool) -> void:
	var tillers := 13 if mature else 9
	for i in tillers:
		var out := _radial(i*GOLDEN_ANGLE+rng.randf_range(-.42,.4))
		var across := out.cross(UP)
		var base := out*rng.randf_range(.047,.368)-UP*.041
		var h := rng.randf_range(.207,.59) if mature else rng.randf_range(.148,.436)
		var fresh := Color(.038,.121,.043).lerp(Color(.172,.264,.063),rng.randf())
		if dry or (mature and i%5==1):
			fresh = Color(.22,.132,.052).lerp(Color(.41,.297,.127),rng.randf())
		var lean := rng.randf_range(.09,.74)
		var axis := (UP+out*lean)*h
		var arch := (UP*.061-out*.078)*rng.randf_range(.39,1.3)
		var twist := rng.randf_range(-1.32,1.07)
		_anchor(base,.0,rng.randf_range(.78,1.))
		_leaf(base,axis,across*.0072,arch,fresh,.0,.337,3,NEEDLE,twist,.344)
		if i%2: continue
		# A shorter flag leaf climbs the lower sheath before turning outward.
		var knee := base+axis*.25+arch*.75
		var flag := out*h*.475+across*.029+UP*h*.192
		_leaf(knee,flag,across*.008,UP*h*.157,fresh*1.12,.084,.257,2,NEEDLE,-twist)
		if not dry and i%6==0:
			_bud(knee,UP*.006,.0028,Color(.447,.579,.38),.084,WAX)

func _pinnae() -> void:
	# The original curved frond has seven spans. Sit every petiolule on the
	# interpolated midrib, with paired leaflets curling up out of that plane.
	var fronds := _fronds(5)
	for index in fronds.size():
		var start := fronds[index]
		if start+15 >= source.size(): continue
		for j in 7:
			var k := start+j*2
			var a := _axis_at(k)
			var b := _axis_at(k+2)
			var f0 := source_color[k].a
			var f1 := source_color[k+2].a
			var green := Color(.048,.159,.059).lerp(Color(.218,.341,.074),float(index)/14.)
			if not mature: green = green.lerp(Color(.148,.294,.10),.416)
			_anchor(a,f0)
			_cord(a,b,.0027-j*.00023,green*1.47,f0,f1)
			if j == 0: continue
			for turn in 2:
				var u := .24+.449*turn
				var t := (j+u)/7.
				var root := a.lerp(b,u)
				var flex := lerpf(f0,f1,u)
				var spread := source[k+1]-source[k]
				_anchor(root,flex,.937)
				for s: int in [-1,1]:
					var growth := spread*s*(.363-.223*t)+(b-a)*.366+UP*.012
					var cross := growth.cross(UP).normalized()
					var col := green*rng.randf_range(.761,1.224)
					var span := cross*(.014-.007*t)
					var lift := UP*(.028-.021*t)
					_leaf(root,growth,span,lift,col,flex,flex+.067,2,LAMINA,s*.69,.231)
					if not mature or j%3 or turn: continue
					# Young pinnules along the rolled outer edge.
					for m in 3:
						var ratio := .193+.21*m
						var p := root+growth*ratio+lift*(4.*ratio*(1.-ratio))
						var delta := span*1.79+growth*.187
						_leaf(p,delta,growth.normalized()*.006,UP*.004,
							col*1.136,flex+.067*ratio,flex+.082,1)
	# Fine scales follow the inner curl of each tightly wound young crozier.
	for k in range(0,source.size()-1,2):
		if source_tag[k].x!=BLADE or source_uv[k]!=Vector2.ZERO: continue
		if source_color[k].a < .155 or source[k].y < .379 or k%6: continue
		var p := source[k]
		var n := source_normal[k]
		_anchor(p,source_color[k].a,.74)
		_bud(p,n*.008+UP*.007,.0031,Color(.341,.326,.124),.17,NEEDLE)

func _disk() -> void:
	# The disk is a pair of opposed Fibonacci spirals of tubular florets,
	# ringed below by green involucral bracts and narrow second-row petals.
	for stem in _stems(BLADE):
		var head := stem.tip
		var flex := stem.flex
		_anchor(head,flex)
		var count := 41 if mature else 31
		for i in count:
			var u := sqrt(float(i)/count)
			var dir := _radial(i*GOLDEN_ANGLE)
			var p := head+dir*(u*.019)+UP*(.017-.011*u)
			var yellow := Color(.177,.065,.009).lerp(Color(.896,.484,.038),u*u)
			var core := UP*(.008+.0016*cos(3.47*i))+dir*.0023
			_bud(p,core,.00274,yellow,flex,POLLEN)
			if i%2==1:
				_bud(p+core*.731,UP*.0034,.00122,Color(.923,.62,.074),flex,POLLEN)
		for j in 9:
			var side := _radial((j+.46)*TAU/9.)
			var lateral := side.cross(UP)
			var col := Color(.094,.174,.052)
			_leaf(head-UP*.008,side*.026-UP*.011,lateral*.0063,UP*.005,col,
				flex,flex-.009,2)
			var reach := rng.randf_range(.046,.065)
			var curl := rng.randf_range(.009,.028)
			_leaf(head,side*reach+UP*curl,lateral*.0111,-UP*.0058,Color(.851,.771,.673),
				flex,flex+.014,5,BANNER,rng.randf_range(-.413,.493),.397)
		var p := stem.point(.23)
		_anchor(p,stem.motion(.23),.91)
		for j in 3:
			var side := _radial(j*GOLDEN_ANGLE)
			_leaf(p,side*.124+UP*.176,side.cross(UP)*.021,UP*.061,
				Color(.082,.154,.034),stem.motion(.23),.217,4,LAMINA,.441)

func _palmate() -> void:
	for stem in _stems(BLADE):
		for j in (5 if mature else 3):
			var t := .158+j*.094
			var side := _radial(j*GOLDEN_ANGLE+stem.foot.z*13.)
			var p := stem.point(t)
			var flex := stem.motion(t)
			var pivot := p+side*rng.randf_range(.082,.15)+UP*.058
			_anchor(p,flex)
			var color := Color(.041,.125,.043).lerp(Color(.161,.253,.061),j*.156)
			_cord(p,pivot,.0031,color,flex,flex+.047)
			for k in 7:
				var f := side.rotated(UP,k*TAU/7.)
				var span := .094+.028*f.dot(side)
				var axis := f*span+UP*(.033+.011*cos(2.61*k))
				_leaf(pivot,axis,f.cross(UP)*(.126*span),UP*.022,
					color*rng.randf_range(.88,1.32),flex+.047,flex+.092,3,LAMINA,.31,.34)
		# Pale pollen lies inside the banner, with a green sepal beneath.
		var spike := _spike_index(stem.foot)
		for j in 21:
			var u := j/21.
			var t := .59+.407*u
			var out := _radial((j+spike*.27)*GOLDEN_ANGLE)
			var r := .046-.027*u*u
			var p := stem.point(t)
			var flex := stem.motion(t)
			_anchor(p,flex,.89)
			var cup := p+(out*.701+UP*.51)*r
			_bud(cup,out*.0042+UP*.0043,.0021,Color(.93,.712,.253),flex,POLLEN)
			# The keel curves up between two wings. A central fold and a
			# tiny eye contrast with the violet, fan-veined standard petal.
			var purple := Color(.259,.083,.446).lerp(Color(.792,.637,.923),u*.88)
			var axis := out.cross(UP)
			for s: int in [-1,1]:
				var side := axis*s
				var wing := (out*1.173+side*.36+UP*.67)*r
				var arch := (side*.23-UP*.136)*r
				_leaf(p,wing,(UP*.891-side*.49)*r*.269,arch,
					purple*(.874+s*.063),flex,flex,3,BANNER,s*.64,.376)
			var keel := (out*1.321+UP*.439)*r
			_leaf(p,keel,axis*r*.18,-UP*r*.15,Color(.613,.456,.891),
				flex,flex,3,BANNER,.1,.521)
			_leaf(p,out*r*.68-UP*.004,out.cross(UP)*r*.23,UP*.008,
				Color(.049,.143,.029),flex,flex,2)

func _spike_index(p: Vector3) -> int:
	# Match the angle of the three pre-existing inflorescences.
	var best := -2.
	var match_index := 0
	for i in 3:
		var value := p.slide(UP).normalized().dot(_radial(i*GOLDEN_ANGLE))
		if value > best:
			match_index = i
			best = value
	return match_index

func _wood_sorrel() -> void:
	for stem in _stems(BLADE):
		if stem.width < .003: continue
		var p := stem.point(.47)
		var flex := stem.motion(.47)
		var n := p.slide(UP).normalized()
		var end := p+(n*.094+UP*.057)
		var color := Color(.067,.182,.047) if mature else Color(.154,.263,.077)
		_anchor(p,flex)
		_cord(p,end,.0029,color,flex,.126)
		for j in 3:
			var axis := n.rotated(UP,j*TAU/3.)
			var across := axis.cross(UP)
			# Heart-shaped leaflets split at their distal notch.
			for s: int in [-1,1]:
				var lobe := axis*.061+across*(s*.022)+UP*.029
				_leaf(end,lobe,across*.0179,UP*.009,
					color*(.97+s*.108),.126,.149,4,BANNER,s*.71,.26)
		if not mature: continue
		var head := stem.tip+UP*.049+n*.072
		_anchor(stem.tip,stem.flex,.843)
		_cord(stem.tip,head,.0018,color,stem.flex,.142)
		_bud(head,n*.012+UP*.021,.0085,Color(.36,.306,.054),.142,POLLEN)
		for j in 5:
			var side := _radial(j*TAU/5.)
			_leaf(head,side*.015+UP*.024,side.cross(UP)*.008,UP*.004,
				Color(.79,.663,.584),.142,.15,3,BANNER)

func _spikelets() -> void:
	for stem in _stems(SEED):
		if stem.root_flex < .30: continue
		var step := stem.tip - stem.foot
		for j in 4:
			var t := .137+j*.224
			var p := stem.point(t)
			var f := stem.motion(t)
			var side := _radial(j*GOLDEN_ANGLE+stem.foot.x*11.)
			var hue := Color(.523,.364,.103).lerp(Color(.718,.53,.212),rng.randf())
			if not mature: hue = hue.lerp(Color(.28,.337,.089),.29)
			_anchor(p,f)
			var ear := side*(.015 if mature else .009)+step*(.168 if mature else .143)
			_bud(p,ear,.0043,hue,f,NEEDLE)
			var awn := ear*.62+UP*(.022 if mature else .012)
			_leaf(p+ear*.729,awn,side.cross(UP)*.00128,side*.0019,
				hue*1.191,f,f+.017,1,NEEDLE)

func _margins(flowering: bool) -> void:
	# Each leaf has eight cupped cross-sections plus one shared tip. Follow
	# the actual rolled edge all the way to its spine. No second placement RNG.
	const STRIDE := 25
	for leaf in (29 if flowering else 24):
		var start := leaf*STRIDE
		var point := source[start+24]
		var radial := point.slide(UP).normalized()
		var base_color := Color(.27,.151,.059).lerp(Color(.547,.337,.109),leaf*.024)
		for edge: int in [0,2]:
			var sign_edge := float(edge-1)
			for j in 7:
				var k := start+j*3+edge
				var a := source[k]
				var b := source[k+3]
				var axis := b-a
				var n := source_normal[k]
				var across := (a-source[k+1-edge]).normalized()
				var f0 := source_color[k].a
				var f1 := source_color[k+3].a
				_anchor(a,f0)
				var wax := source_color[k].lerp(base_color,.217)
				var thickness := n*(.0061-.00057*j)
				var s := points.size()
				for row in 2:
					var light := wax*(1.12 if row==1 else .89)
					var p := b if row else a
					var flex := f1 if row else f0
					_vertex(p,n+across*.42,light,flex,Vector2(.5,.2),WAX)
					_vertex(p-thickness,across,light*.51,flex,Vector2(.0,.8),WAX)
				_quad(s,s+1,s+2,s+3)
				if j==0 or (not mature and j%2): continue
				var t := rng.randf_range(.33,.79)
				var node := a+axis*t
				var flex := lerpf(f0,f1,t)
				var barb := across*(.008+.0014*j)+n*.0037-axis.normalized()*.006
				_anchor(node,flex)
				_bud(node,barb,.0035,base_color,flex,WAX)
				if leaf%5 or j!=4: continue
				# A handful of pale filaments peel from the older margins.
				var last := node
				for z in 6:
					var r := float(z+1)/6.
					var p := node+across*(.041*sin(2.31*r))+n*(.042*r)
					p += axis.normalized()*(.061*r+.018*sin(r*4.77))*sign_edge
					_cord(last,p,.00093,Color(.528,.424,.189),flex+.026*(r-1./6.),flex+.026*r,WAX)
					last = p
		var dir := (point-source[start+22]).normalized()
		_anchor(point,.054)
		_bud(point-dir*.008,dir*.037,.0042,Color(.241,.096,.037),.054,WAX)
		# A loose inner leaf only on juvenile offsets.
		if not mature and leaf%4==0:
			var p := radial*.032-UP*.042
			_anchor(p)
			_leaf(p,radial*.15+UP*.59,radial.cross(UP)*.044,-radial*.063,
				Color(.12,.251,.161),.0,.049,6,SUCCULENT,.74,-.591)
	if not flowering: return
	# Filaments end in paired ochre anthers just beyond the coral calyx.
	for stem in _stems(BLOOM):
		var axis := (stem.tip-stem.foot).normalized()
		var lateral := axis.cross(UP).normalized()
		var flex := stem.flex
		_anchor(stem.foot,flex)
		for j in 3:
			var radial := lateral.rotated(axis,j*TAU/3.)
			var tip := stem.tip+radial*.011+axis*(.004*j)
			# A folded lip at the mouth turns back away from the stamens.
			var root := stem.foot+axis*.011+radial*.009
			var edge := axis.cross(radial)
			var lobe := axis*.013+radial*(.016+.0031*cos(j*2.7))
			var hue := Color(.926,.435,.048).lerp(Color(.953,.691,.136),j*.46)
			_leaf(root,lobe,edge*.0097,axis*.0064,hue,flex,flex,3,BANNER,j*.17,.32)
			_cord(stem.foot,tip,.00097,Color(.869,.386,.034),flex,flex,WAX)
			_bud(tip-radial*.0028,radial*.007,.0022,Color(.991,.667,.043),flex,POLLEN)
