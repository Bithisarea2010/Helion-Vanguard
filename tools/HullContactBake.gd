extends SceneTree
## Offline exterior skin for suit traversal. The full-detail render meshes
## contain hundreds of thousands of vertices in flush panels and fasteners.
## Weld tiny faces on a 20 cm grid. Preserve every open pressure aperture.
## godot --headless --path . --script res://tools/HullContactBake.gd -- --defaults [--verify]
const DIRECTORY := "res://assets/models/explore/"
const OUTPUT := "res://assets/collision/"
const GRID := .2
const IDS := ["vanguard","wasp","hammer","raptor","specter","paladin","peregrine","aegis"]
var verify := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	verify = "--verify" in OS.get_cmdline_user_args()
	if not verify: DirAccess.make_dir_recursive_absolute(OUTPUT)
	var ok := true
	for id in IDS:
		var files: Array[String] = [id+"_survey"]
		if id!="vanguard": files.append("survey_cell")
		var points := PackedVector3Array()
		for file in files:
			var scene := (load(DIRECTORY+file+".glb") as PackedScene).instantiate()
			gather(scene,Transform3D.IDENTITY,points)
			scene.free()
		var result := reduce(points)
		ok = bake(result,id) and ok
		print("[CONTACT] %s %d → %d triangles%s"%[id,points.size()/3,result.size()/3," verified" if verify and ok else ""])
	await create_timer(.17).timeout
	root.get_node("Game").call("prepare_shutdown")
	await create_timer(.38).timeout
	quit(0 if ok else 1)

func gather(node: Node, parent: Transform3D, points: PackedVector3Array) -> void:
	if node is Node3D: parent *= node.transform
	if node is MeshInstance3D and node.mesh:
		var mesh: Mesh = node.mesh
		points.append_array(parent*mesh.get_faces())
	for child in node.get_children(): gather(child,parent,points)

func reduce(faces: PackedVector3Array) -> PackedVector3Array:
	var indices := PackedInt32Array()
	var weld: Dictionary[Vector3i,int] = {}
	var points := PackedVector3Array()
	var mass := PackedInt32Array()
	for p in faces:
		var cell := Vector3i((p/GRID).round())
		var index: int = weld.get(cell,-1)
		if index<0:
			index = points.size()
			weld[cell] = index
			points.append(p)
			mass.append(1)
		else:
			points[index] += p
			mass[index] += 1
		indices.append(index)
	for i in points.size(): points[i] /= mass[i]
	var unique: Dictionary[Vector3i,bool] = {}
	var result := PackedVector3Array()
	for i in range(0,indices.size(),3):
		var a := indices[i]
		var b := indices[i+1]
		var c := indices[i+2]
		if a==b or b==c or c==a: continue
		var lo := mini(a,mini(b,c))
		var hi := maxi(a,maxi(b,c))
		var tri := Vector3i(lo,a+b+c-lo-hi,hi)
		if unique.has(tri): continue
		unique[tri] = true
		var normal := (points[b]-points[a]).cross(points[c]-points[a])
		if normal.length_squared()<.00021: continue
		result.append(points[a])
		result.append(points[b])
		result.append(points[c])
	return result

func bake(faces: PackedVector3Array, id: String) -> bool:
	var path := OUTPUT+id+"_skin.res"
	if faces.is_empty(): return false
	if verify:
		var existing := ResourceLoader.load(path) as ConcavePolygonShape3D
		if existing==null or not existing.backface_collision: return false
		var prior := existing.get_faces()
		if prior.size()!=faces.size(): return false
		for i in prior.size():
			if prior[i].distance_to(faces[i])>.0001: return false
		return true
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	return ResourceSaver.save(shape,path,ResourceSaver.FLAG_COMPRESS)==OK
