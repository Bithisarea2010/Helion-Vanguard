extends Node
## Godot --headless --path . tests/ReefGardenProbe.tscn -- --defaults
## Includes the displacement budget of every plant and both animal routes.
const Growth := ReefGarden.Growth
const Habitat := ReefGarden.Habitat
const ELYSIAN := preload("res://data/explore/elysian.tres")
const MAX_FACES := [44000,89000,195000,366000,708000]
var _passed := 0
var _failed := 0
var _sample := PlanetSampler.new(ELYSIAN)
var _common: Dictionary[Vector2, Transform3D] = {}

func _check(condition: bool, note: String) -> void:
	if condition:
		_passed += 1
		print("[GARDEN] PASS ",note)
	else:
		_failed += 1
		push_error("[GARDEN] FAIL "+note)

func _validate(shape: ArrayMesh) -> bool:
	var a := shape.surface_get_arrays(0)
	var xyz: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var role: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	if xyz.is_empty() or index.is_empty(): return false
	for i in xyz.size():
		if not xyz[i].is_finite() or not n[i].is_finite(): return false
		if not uv[i].is_finite() or not role[i].is_finite(): return false
		if n[i].length_squared()<.96: return false
		if xyz[i].y>1.0001 or Vector2(xyz[i].x,xyz[i].z).length()>1.0001: return false
	for i in range(0,index.size(),3):
		var p := index[i]
		var q := index[i+1]
		var r := index[i+2]
		if role[p].x!=role[q].x or role[p].x!=role[r].x: return false
		if (xyz[q]-xyz[p]).cross(xyz[r]-xyz[p]).length_squared()<1.e-19: return false
	return true

func _inspect_meshes(garden: ReefGarden, quality: int) -> void:
	var seen := {}
	var valid := true
	var faces := 0
	var count := 0
	var synchronized := true
	for item: MultiMeshInstance3D in garden.get_children():
		var mesh := item.multimesh.mesh as ArrayMesh
		var amount := item.multimesh.instance_count
		if not seen.has(mesh):
			if not _validate(mesh):
				valid = false
				print("[GARDEN] bad geometry ",item.name)
			seen[mesh] = true
		faces += amount*(mesh.surface_get_array_index_len(0)/3)
		count += amount
		if item.material_override!=garden._material or item.extra_cull_margin<.5:
			synchronized = false
	print("[REEF] tier=",quality," visible_before_frustum=",count,
		" triangles=",faces," calls=",garden.get_child_count())
	_check(valid and seen.size()==Growth.FORMS,"Ten distinct, finite meshes with bounded displacement")
	_check(faces>15000 and faces<MAX_FACES[quality] and garden.get_child_count()<=40,
		"Total faces and instancing calls within budget")
	_check(synchronized and count==garden._sites.stands.size(),"One shared current, all stands accounted for")

func _placement(garden: ReefGarden) -> void:
	var frame := _sample.survey_frame()
	var inside := true
	var slope := true
	var embedded := true
	var common := 0
	var keypoints: Dictionary[Vector2, Transform3D] = {}
	var limit := INF
	var reserve := INF
	var access := INF
	var station := INF
	var shoal := INF
	var ceiling := -INF
	var tallest := .0
	var arc := PackedVector3Array()
	for i in 512: arc.append(ReefEncounter._arc(i*TAU/512.))
	for stand in garden._sites.stands:
		var pose := stand.pose
		var world := garden.position+frame*pose.origin
		var bed := ELYSIAN.radius+_sample.height(world.normalized())
		var penetration := bed-world.length()
		if penetration<.019 or absf(penetration-stand.burial)>.025: embedded = false
		var p := frame.transposed()*world
		var survey := Vector2(p.x,-p.z)*(ELYSIAN.radius/p.y)
		var radius := pose.basis.x.slide(Vector3.UP).length()
		var width: float = radius*(1.+Growth.DRIFT[stand.kind])
		var gradient := Vector2(pose.basis.x.y,pose.basis.z.y).length()/radius
		var crown := pose.origin.y+pose.basis.y.length()+gradient*width
		if crown>stand.crown or width>stand.envelope: slope = false
		if not pose.basis.is_finite() or pose.basis.determinant()<=.0: slope = false
		if survey.x-width< -21. or survey.x+width> -7.:
			if stand.kind in [Growth.Species.KELP,Growth.Species.ANEMONE]: inside = false
			if stand.age>0 or pose.basis.y.length()>1.131: inside = false
			if survey.x-width< -28. or survey.x+width> .0: inside = false
		if survey.y-width<149. or survey.y+width>225.: inside = false
		ceiling = maxf(ceiling,crown)
		access = minf(access,absf(survey.x+14.)-width)
		station = minf(station,survey.distance_to(Vector2(-14.,184.))-width)
		if survey.y+width>167. and survey.y-width<200.:
			shoal = minf(shoal,-3.5-crown)
		if stand.kind==Growth.Species.KELP: tallest = maxf(tallest,pose.basis.y.length())
		for q in arc:
			var offset := q-pose.origin
			if absf(offset.z)>12.: continue
			var horizontal := maxf(.0,Vector2(offset.x,offset.z).length()-width)
			var vertical := maxf(.0,q.y-crown)
			limit = minf(limit,Vector2(horizontal,vertical).length())
			var margin := Vector2(maxf(.0,horizontal-1.98),maxf(.0,vertical-.71))
			reserve = minf(reserve,margin.length())
		if stand.level==0:
			keypoints[stand.survey] = pose
			if _common.get(stand.survey)==pose: common += 1
	print("[REEF] manta_min=%.3f evasive_min=%.3f fish_min=%.3f access=%.3f station=%.3f crest=%.3f kelp=%.3f" %
		[limit,reserve,shoal,access,station,ceiling,tallest])
	if _common.is_empty(): _common = keypoints
	else:
		_check(common==_common.size() and common==keypoints.size(),
			"Founder positions stable across every quality tier")
	_check(inside and slope and embedded,"Anchors follow the actual terrain on the two banks")
	_check(access>=2. and station>=5.,"Open swimmer corridor and Echo Seven instrument site")
	_check(limit>=1.8 and reserve>=1.8,"Moonveil patrol plus full avoidance manoeuvre")
	_check(shoal>.47 and ceiling< -1.31 and tallest>5.,"Shoal depth and surface swells remain clear")

func _visit(quality: int) -> void:
	Game.settings.preset = quality
	var garden := ReefGarden.new()
	add_child(garden)
	garden.setup(ELYSIAN,_sample)
	var up := garden.basis.y
	var at := garden.position
	garden.tick(.016,at+up*512.,.0,up)
	_check(not garden.visible and not garden._builder and not garden.get_child_count(),
		"Remote and orbital cameras do not warm the cove")
	var start := Time.get_ticks_usec()
	var samples := PackedInt32Array()
	var eye := at-up*7.
	while not garden._assembled and Time.get_ticks_usec()-start<5000000:
		var t := Time.get_ticks_usec()
		garden.tick(.016,eye,.03,up)
		samples.append(Time.get_ticks_usec()-t)
		await get_tree().process_frame
	_check(garden.visible and garden._assembled,"Approach builds the regional geometry")
	if not garden._assembled:
		garden.queue_free()
		await get_tree().process_frame
		return
	samples.sort()
	print("[REEF] tier=",quality," build_frames=",samples.size()," peak_main_us=",samples[-1],
		" p95_main_us=",samples[int((samples.size()-1)*.95)])
	_inspect_meshes(garden,quality)
	_placement(garden)
	var mat := garden._material
	var controls := mat.shader.get_shader_uniform_list()
	var found := controls.any(func(pair): return pair.name==&"tissue")
	var sites := garden._sites.stands
	var anchor := sites[0].pose
	var shift := Vector3(-124.3,96.,-38.4)
	garden.position += shift
	garden.tick(.032,eye+shift,9.,-up)
	_check(garden.visible and anchor==sites[0].pose and
		mat.get_shader_parameter("cove_origin")==garden.global_position,
		"Rebasing preserves the current and all anchored plants")
	_check(found and is_equal_approx(mat.get_shader_parameter("daylight"),.0)
		and is_equal_approx(mat.get_shader_parameter("elapsed"),9.),
		"Live tissue material follows the weather clock and local night")
	var hit := garden.get_child(0) as MultiMeshInstance3D
	var previous := hit.multimesh
	garden.tick(.06,at+up*8040.,12.,up)
	_check(not garden.visible,"The whole garden retires in orbit")
	garden.tick(.06,eye+shift,192.4,up)
	_check(garden.visible and previous==hit.multimesh and garden._job<0,
		"Returning reuses the same instanced geometry")
	garden.queue_free()
	await get_tree().process_frame

func _ready() -> void:
	for quality in 5: await _visit(quality)
	for planet: PlanetDefinition in [preload("res://data/explore/selene.tres"),preload("res://data/explore/vesper.tres")]:
		var other := ReefGarden.new()
		add_child(other)
		other.setup(planet,PlanetSampler.new(planet))
		other.tick(.016,Vector3.ZERO,0.,Vector3.UP)
		_check(not other.visible and not other._sites and not other._builder,planet.id+" excludes Elysian life")
		other.free()
	var joining := ReefGarden.new()
	add_child(joining)
	joining.setup(ELYSIAN,_sample)
	joining.tick(.02,joining.position,.0,joining.basis.y)
	remove_child(joining)
	_check(joining._job<0,"Leaving the scene joins a pending worker")
	add_child(joining)
	for attempt in 100:
		if joining._assembled: break
		joining.tick(.02,joining.position,.0,joining.basis.y)
	_check(joining.visible and joining.get_child_count()>0,"Reparenting resumes the incomplete upload")
	joining.free()
	print("[REEF] pass=",_passed," fail=",_failed)
	await Game.finish_benchmark()
	get_tree().quit(0 if not _failed else 1)
