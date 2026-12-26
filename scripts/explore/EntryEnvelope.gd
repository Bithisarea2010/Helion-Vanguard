class_name EntryEnvelope
extends RefCounted
## Aerothermal wake geometry. Project a sparse sample of the actual hull onto
## the wind plane, trace its convex boundary and sample it by arc length. The
## vertex shader sweeps this section into a shock layer and a trailing wake.
const SECTORS := 112
const STATIONS := 20
var samples := PackedVector3Array()
var center := Vector3.ZERO
var last_flow := Vector3.ZERO
var radius := 0.
var _uv := PackedVector2Array()
var _index := PackedInt32Array()

func setup(ship: ExploreShip) -> void:
	center = ship.hull_bounds.get_center()
	radius = ship.hull_bounds.size.length()*.5
	var occupied: Dictionary[Vector3i,Vector3] = {}
	var to_ship := ship.global_transform.affine_inverse()
	for node: MeshInstance3D in ship.model.find_children("*","MeshInstance3D",true,false):
		var transform := to_ship * node.global_transform
		if not node.mesh: continue
		for i in node.mesh.get_surface_count():
			var points: PackedVector3Array = node.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			var stride := maxi(1,points.size()/2700)
			for j in range(0,points.size(),stride):
				var point := transform * points[j] - center
				var key := Vector3i((point*2.).round())
				if not occupied.has(key) or point.length_squared() > occupied[key].length_squared():
					occupied[key] = point
	for point in occupied.values(): samples.append(point)
	if samples.is_empty():
		for i in 8: samples.append(ship.hull_bounds.get_endpoint(i)-center)
	for i in SECTORS+1:
		for j in STATIONS+1:
			_uv.append(Vector2(float(i)/SECTORS,float(j)/STATIONS))
			if i==SECTORS or j==STATIONS: continue
			var a := i*(STATIONS+1)+j
			var b := a + STATIONS+1
			_index.append_array(PackedInt32Array([a,a+1,b,b,b+1,a+1]))

func build(wake: Vector3) -> ArrayMesh:
	if last_flow.dot(wake)>.992: return null
	last_flow = wake
	var axis := Basis.looking_at(-wake,Vector3.UP if absf(wake.y)<.96 else Vector3.FORWARD)
	var projected := PackedVector2Array()
	var front := 0.
	var depths: Dictionary[Vector2,float] = {}
	for p in samples:
		var q := p * axis
		var point := Vector2(q.x,q.y)
		projected.append(point)
		depths[point] = minf(q.z,depths.get(point,q.z))
		front = minf(front,q.z)
	var outline := Geometry2D.convex_hull(projected)
	if outline.size()<4: return null
	var distance := PackedFloat32Array([0.])
	for i in range(1,outline.size()):
		distance.append(distance[-1]+outline[i-1].distance_to(outline[i]))
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	vertices.resize(_uv.size())
	normals.resize(_uv.size())
	var interval := 0
	for i in SECTORS+1:
		var offset := i*distance[-1]/SECTORS
		while interval < distance.size()-2 and offset>distance[interval+1]: interval += 1
		var weight := inverse_lerp(distance[interval],distance[interval+1],offset)
		var a := outline[interval]
		var b := outline[interval+1]
		var p := a.lerp(b,weight)
		# The detached shock is smoother than a hard trailing corner.
		var radial := axis.x*p.x + axis.y*p.y
		var fillet := radial.normalized() * minf(1.7,radius*.14)
		radial = radial*.88 + fillet*.54
		var z := lerpf(depths[a],depths[b],weight)
		var sheath := center + radial + wake*lerpf(front,z,.86)
		for j in STATIONS+1:
			var index := (STATIONS+1)*i+j
			var t := float(j)/STATIONS
			var rise := smoothstep(0.,.35,t)
			var spread := lerpf(-.205,.045,rise) + t*.128
			vertices[index] = sheath + radial*spread + wake*(-.28+t*t*.48*radius)
			normals[index] = radial.normalized()
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_TEX_UV] = _uv
	data[Mesh.ARRAY_INDEX] = _index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	return mesh
