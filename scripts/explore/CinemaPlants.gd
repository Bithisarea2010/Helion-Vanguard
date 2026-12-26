extends RefCounted
## Camera-local plant detail. Preserve the existing streamed meshes, collision
## and seeded transforms. One instanced draw per visible species and age class
## supplies the individual leaves, scales, flowers and spines around the viewer.
const Detail := preload("res://scripts/explore/BotanicalDetail.gd")
const Canopy := preload("res://scripts/explore/CanopyDetails.gd")
const Meadow := preload("res://scripts/explore/MeadowDetails.gd")
const Species := Detail.Species
const MARGIN := 1.21

class Bed:
	var species: int
	var poses: Array[Transform3D]
	var tints: PackedColorArray

class Layer:
	var node: MultiMeshInstance3D
	var poses: Array[Transform3D] = []
	var tints := PackedColorArray()

	func _init(parent: Node3D, model: Mesh, material: ShaderMaterial) -> void:
		node = MultiMeshInstance3D.new()
		node.visible = false
		parent.add_child(node)
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		node.multimesh.use_custom_data = true
		node.multimesh.mesh = model
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		node.extra_cull_margin = .62

	func append(pose: Transform3D, color: Color) -> void:
		poses.append(pose)
		tints.append(color)

	func submit(origin: Vector3) -> void:
		node.visible = not poses.is_empty()
		if not node.visible: return
		node.position = origin
		var mm := node.multimesh
		if mm.instance_count < poses.size():
			mm.visible_instance_count = -1
			mm.instance_count = nearest_po2(maxi(poses.size(),4))
		mm.visible_instance_count = poses.size()
		for i in poses.size():
			mm.set_instance_transform(i,poses[i])
			mm.set_instance_custom_data(i,tints[i])
		poses.clear()
		tints.clear()

var layers: Dictionary[int, Layer] = {}
var species_by_mesh: Dictionary[Mesh, int] = {}
var dirty := true
var _eye := Vector3.INF
var _refresh_clock := 0.
var _parent: Node3D
var _material: ShaderMaterial
var _source: ShaderMaterial
const WEATHER := [&"planet_center",&"wind_strength",&"sun_direction",&"wetness"]

func _init(parent: Node3D, material: ShaderMaterial) -> void:
	_parent = parent
	_source = material
	_material = ShaderMaterial.new()
	_material.shader = preload("res://shaders/explore/botanical_detail.gdshader")
	_material.set_shader_parameter("foliage_noise",_source.get_shader_parameter("foliage_noise"))
	_material.set_shader_parameter("bark_relief",_source.get_shader_parameter("bark_relief"))

func register(mesh: ArrayMesh, species: int, track := true) -> void:
	if not mesh: return
	if track: species_by_mesh[mesh] = species
	for age in 2:
		var forest := species in [Species.LOG,Species.ROOT,Species.SHRUB,Species.SPRUCE,Species.ASPEN]
		var maker: Detail = Canopy.new() if forest else Meadow.new()
		var model := maker.bake(mesh,species,age == 1)
		layers[2*species+age] = Layer.new(_parent,model,_material)

func record(mesh: Mesh, poses: Array[Transform3D], colors: PackedColorArray, beds: Array[Bed]) -> void:
	if not species_by_mesh.has(mesh): return
	var bed := Bed.new()
	bed.species = species_by_mesh[mesh]
	# Reuse the CPU placement arrays. In particular, never read MultiMesh
	# instance data back from a busy graphics queue during a camera pan.
	bed.poses = poses
	bed.tints = colors
	beds.append(bed)

func retire() -> void:
	if not _eye.is_finite(): return
	for layer in layers.values(): layer.node.visible = false
	_eye = Vector3.INF
	dirty = true

func refresh(patches: Dictionary, eye: Vector3, dt: float) -> void:
	# Atmospheric parameters are supplied only to the base material by
	# ExpeditionBody. Copy those stable names here without changing its API.
	for property in WEATHER:
		_material.set_shader_parameter(property,_source.get_shader_parameter(property))
	_refresh_clock += dt
	if _eye.distance_squared_to(eye) < .36 and (not dirty or _refresh_clock < .064): return
	_eye = eye
	_refresh_clock = 0.
	dirty = false
	var origin := eye.snapped(Vector3.ONE*4.)
	var relative_eye := eye-origin
	for patch in patches.values():
		if patch.ornaments.is_empty() and patch.trees.is_empty(): continue
		var center: Vector3 = patch.node.position
		var delta := center-origin
		var d2 := delta.distance_squared_to(relative_eye)
		if d2 > 80.*80.: continue
		if not patch.trees.is_empty():
			for i in patch.trees.size():
				var p: Transform3D = patch.trees[i]
				var range_sq := p.origin.distance_squared_to(eye)
				if range_sq > 16.*16.: continue
				var tint: Color = patch.species[i]
				var kind := Species.ASPEN if tint.a > 1.5 else Species.SPRUCE
				p.origin -= origin
				_append(kind,p,tint)
				if range_sq < 9.31*9.31:
					var root: Transform3D = patch.feet[i]
					root.origin += delta
					_append(Species.ROOT,root,Color(.92,1.,.86,.0))
		for bed: Bed in patch.ornaments:
			var kind := bed.species
			var reach: float = Detail.RANGE[kind]+MARGIN
			if kind!=Species.SHRUB and d2 > (reach+8.)*(reach+8.): continue
			for i in bed.poses.size():
				var p := bed.poses[i]
				p.origin += delta
				if p.origin.distance_squared_to(relative_eye) < reach*reach:
					_append(kind,p,bed.tints[i])
	for layer in layers.values(): layer.submit(origin)

func _append(kind: int, pose: Transform3D, tint: Color) -> void:
	# Size carries developmental age across LODs. A stable offset makes some
	# shorter plants bear fruit as well. Ground logs scale along local X.
	var size := pose.basis.y.length() if kind!=Species.LOG else pose.basis.x.length()
	var age := int(size+pose.basis.x.z*.067 >= Detail.MATURITY[kind])
	layers[2*kind+age].append(pose,tint)
