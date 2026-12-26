extends "res://scripts/explore/FloraMeshes.gd"
## Cinema inserts. Read branch and leaf attachment points directly from the
## corresponding source mesh. No replicated RNG draws or approximate roots.
## CUSTOM0 stores each growth's common attachment point and wind coefficient.
## UV2.y is its maximum viewing distance. The shader retracts complete shoots
## into the parent before the streaming layer releases an instance.
enum Species { GRASS, FERN, DAISY, LUPINE, SORREL, OAT, LOG, SHRUB, ROOT, SPRUCE,
	ASPEN, AGAVE, AGAVE_BLOOM, DRY }
const RANGE := [3.84,5.63,4.89,5.38,4.81,4.49,7.37,7.24,8.03,14.28,14.44,7.2,7.6,4.28]
const MATURITY := [1.11,1.,1.,.96,.98,1.,1.,1.22,1.,.99,.89,.83,.82,.77]
# The remaining codes are inherited from FloraMeshes.
enum { LAMINA = 12, BANNER, NEEDLE, SCALE, CAP, POLLEN, WAX }
var segments := PackedFloat32Array()
var source := PackedVector3Array()
var source_normal := PackedVector3Array()
var source_uv := PackedVector2Array()
var source_tag := PackedVector2Array()
var source_color := PackedColorArray()
var mature := false
var distance := 0.
var _origin := Vector3.ZERO
var _root_flex := 0.
var _reach := 0.

func bake(mesh: ArrayMesh, species: int, older: bool) -> ArrayMesh:
	var a := mesh.surface_get_arrays(0)
	source = a[Mesh.ARRAY_VERTEX]
	source_normal = a[Mesh.ARRAY_NORMAL]
	source_uv = a[Mesh.ARRAY_TEX_UV]
	source_tag = a[Mesh.ARRAY_TEX_UV2]
	source_color = a[Mesh.ARRAY_COLOR]
	mature = older
	distance = RANGE[species]
	_reach = distance
	rng.seed = 4813 + 11597*species + (31751 if older else 0)
	_form(species)
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = points
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_COLOR] = colors
	data[Mesh.ARRAY_TEX_UV] = uvs
	data[Mesh.ARRAY_TEX_UV2] = tags
	data[Mesh.ARRAY_CUSTOM0] = segments
	data[Mesh.ARRAY_INDEX] = indices
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data,[],{},
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return surface

func _form(_species: int) -> void:
	pass

func _anchor(base: Vector3, flex := .0, reach := 1.) -> void:
	_origin = base
	_root_flex = flex
	_reach = distance*reach

func _vertex(pos: Vector3, n: Vector3, tint: Color, flex: float, uv: Vector2, kind: int) -> void:
	super._vertex(pos,n,tint,flex,uv,kind)
	tags[-1] = Vector2(kind,_reach)
	segments.append(_origin.x)
	segments.append(_origin.y)
	segments.append(_origin.z)
	segments.append(_root_flex)

class Stem:
	var foot := Vector3.ZERO
	var tip := Vector3.ZERO
	var root_flex := 0.
	var flex := 0.
	var width := 0.
	func point(t: float) -> Vector3: return foot.lerp(tip,t)
	func motion(t: float) -> float: return lerpf(root_flex,flex,t)

func _stems(tag: int) -> Array[Stem]:
	# A tube consists of vertex pairs, one at the root and one at the tip,
	# with a duplicated seam column. Average all unique radial samples.
	var stems: Array[Stem] = []
	for i in source.size()-2:
		if int(source_tag[i].x) != tag or source_uv[i] != Vector2.ZERO: continue
		if source_uv[i+1].x != 0. or source_uv[i+1].y <= .0: continue
		if source_uv[i+2].x < .06 or source_uv[i+2].x > .34: continue
		var sides := roundi(1./source_uv[i+2].x)
		if i+2*sides+1 >= source.size() or source_uv[i+2*sides].x != 1.: continue
		var stem := Stem.new()
		for j in sides:
			stem.foot += source[i+2*j]
			stem.tip += source[i+2*j+1]
		stem.foot /= sides
		stem.tip /= sides
		stem.width = stem.foot.distance_to(source[i])
		stem.root_flex = source_color[i].a
		stem.flex = source_color[i+1].a
		stems.append(stem)
	return stems

func _fronds(tile: int) -> PackedInt32Array:
	var list := PackedInt32Array()
	for i in source.size()-1:
		if int(source_tag[i].x)!=BED: continue
		var grid := source_uv[i]*Vector2(4.,2.)
		if floori(grid.x)+floori(grid.y)*4 != tile: continue
		if absf(fposmod(grid.y,1.)-.96875) > .001: continue
		if fposmod(grid.x,1.) < .5: list.append(i)
	return list

func _axis_at(k: int) -> Vector3:
	return (source[k]+source[k+1])*.5

func _bud(p: Vector3, long: Vector3, width: float, c: Color, flex: float, role: int = POLLEN) -> void:
	var axis := long.normalized()
	var a := axis.cross(UP if absf(axis.y)<.9 else Vector3.RIGHT).normalized()
	var b := axis.cross(a)
	var start := points.size()
	_vertex(p,-axis,c*.48,flex,Vector2(.5,.0),role)
	for i in 4:
		var n := a*cos(i*PI*.5)+b*sin(i*PI*.5)
		var hue := c*(.84+.13*n.y)
		_vertex(p+long*.49+n*width,n+axis*.22,hue,flex,Vector2(.5,.5),role)
	_vertex(p+long,axis,c*1.14,flex,Vector2(.5,1.),role)
	for i in 4:
		var r := start+1+i
		var s := start+1+(i+1)%4
		_triangle(start,r,s)
		_triangle(r,start+5,s)

func _leaf(p: Vector3, delta: Vector3, across: Vector3, arch: Vector3, c: Color,
		base_flex: float, tip_flex: float, rings := 3, kind: int = LAMINA,
		twist := .24, fold := .275) -> void:
	# Two half blades meet at the raised midrib. Twist and a fold varying
	# along the lamina expose different amounts of the waxy upper surface.
	var start := points.size()
	var axis := delta.normalized()
	var width := across.length()
	var side := across.slide(axis).normalized()
	if side.is_zero_approx(): return
	var sign_n := -1. if side.cross(axis).y<0. else 1.
	if kind == SCALE and p.y > .31:
		sign_n = -1. if side.cross(axis).dot(p.slide(UP))<0. else 1.
	var n := side.cross(axis)*sign_n
	_vertex(p,n+UP*.11,c*.49,base_flex,Vector2(.5,.0),kind)
	for j in rings:
		var t := float(j+1)/(rings+1)
		var center := p+delta*t+arch*(4.*t*(1.-t))
		var tangent := (delta+arch*(4.-8.*t)).normalized()
		var lateral := side.rotated(axis,t*twist).slide(tangent).normalized()
		var normal := lateral.cross(tangent)*sign_n
		var envelope := pow(sin(t*PI),.732)*(1.26-.57*t)
		if kind == NEEDLE: envelope = 1.12-.846*t
		elif kind == BANNER: envelope = pow(sin(t*PI),.41)*(.42+.892*t)
		elif rings > 4: envelope *= .923 if j%2 else 1.062
		var extent := width*envelope
		var f := lerpf(base_flex,tip_flex,t)
		var tone := c*(.563+.63*t+.084*sin(4.23*t))
		for k in 3:
			var s := k-1.
			var bulge := fold*extent*(1.-s*s)
			var pos := center+lateral*s*extent+normal*bulge
			var out := normal+lateral*s*fold*1.37+UP*.12
			var color := tone*(1.09 if k==1 else .882+s*.091)
			_vertex(pos,out,color,f,Vector2(k*.5,t),kind)
		var v := points.size()-3
		if j:
			_quad(v-3,v-2,v,v+1)
			_quad(v-2,v-1,v+1,v+2)
		else:
			_triangle(start,v,v+1)
			_triangle(start,v+1,v+2)
	var tip := points.size()
	_vertex(p+delta,n+UP*.34,c*1.27,tip_flex,Vector2(.5,1.),kind)
	_triangle(tip-3,tip-2,tip)
	_triangle(tip-2,tip-1,tip)

func _cord(a: Vector3, b: Vector3, width: float, tone: Color, f0: float, f1: float,
		role: int = BLADE) -> void:
	_tube(a,b,width,width*.761,3,tone,f1,role,f0)
