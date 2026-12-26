class_name ReefGarden
extends Node3D
## A permanent garden on the two banks of Linnet Cove. Local axes match
## ReefEncounter. The water pass handles absorption, refraction and caustics
## for these opaque surfaces exactly as it does for the floor and swimmers.
const Growth := preload("res://scripts/explore/ReefMeshes.gd")
const Habitat := preload("res://scripts/explore/ReefHabitats.gd")
const FIELD := preload("res://assets/textures/explore/coral_tissue.res")
const SKIN := preload("res://shaders/explore/reef_garden.gdshader")
const STRIPS := 4
const ACTIVE_RANGE := 113.
const PREPARE_RANGE := 158.
const PLACEMENT_BUDGET_US := 845

var _planet: PlanetDefinition
var _quality := 0
var _sites: Habitat
var _builder: Growth
var _strip: Array[Array] = []
var _material: ShaderMaterial
var _job := -1
var _next := 0
var _model := 0
var _assembled := false
var _organized := false

func setup(planet: PlanetDefinition, sampler: PlanetSampler) -> void:
	name = "LinnetGarden"
	visible = false
	if planet.id!="elysian" or planet.is_moon: return
	_planet = planet
	_quality = clampi(int(Game.settings.preset),0,4)
	basis = sampler.survey_frame()
	var site := Habitat.SITE
	var up := (basis.y*planet.radius+basis.x*site.x-basis.z*site.y).normalized()
	position = up*(planet.radius+planet.ocean_level)
	_sites = Habitat.new(planet,sampler,_quality,position,basis)

func _prepare() -> void:
	# The worker operates on immutable input bytes and its own arrays.
	# RenderingServer uploads and the shared sampler stay on the main thread.
	_builder = Growth.new()
	var task := _builder.build.bind(_quality,FIELD.get_data(),FIELD.get_width())
	_job = WorkerThreadPool.add_task(task,false,"Linnet Cove geometry")
	_material = ShaderMaterial.new()
	_material.shader = SKIN
	_material.set_shader_parameter("tissue",ImageTexture.create_from_image(FIELD))
	_material.set_shader_parameter("across",basis.x)
	_material.set_shader_parameter("along",-basis.z)
	for i in Growth.FORMS*STRIPS: _strip.append([])

func _wait() -> void:
	if _job<0: return
	WorkerThreadPool.wait_for_task_completion(_job)
	_job = -1

func _exit_tree() -> void:
	_wait()

func _assemble() -> void:
	var start := Time.get_ticks_usec()
	if not _builder: _prepare()
	var count := Habitat.COLONIES.size()
	var total := 2*count+Habitat.SHOALS.size()
	while _next<total and Time.get_ticks_usec()-start<PLACEMENT_BUDGET_US:
		if _next<count: _sites.founder(_next)
		elif _next<2*count: _sites.settle(_next-count)
		else: _sites.shore(_next-2*count)
		_next += 1
	if _next<total: return
	if _job>=0:
		if not WorkerThreadPool.is_task_completed(_job): return
		_wait()
	if not _organized:
		_organized = true
		for place in _sites.stands:
			_strip[(2*place.kind+place.age)*STRIPS+place.patch].append(place)
	while _model<Growth.FORMS and Time.get_ticks_usec()-start<PLACEMENT_BUDGET_US:
		var shape := ArrayMesh.new()
		shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,_builder.kits[_model])
		for i in STRIPS:
			var group := _strip[_model*STRIPS+i]
			if not group.is_empty(): _install(shape,_model,i,group)
		_model += 1
	if _model==Growth.FORMS:
		_assembled = true
		_strip.clear()
		_builder = null

func _install(shape: ArrayMesh, form: int, zone: int, group: Array) -> void:
	var kind := form/2
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = shape
	batch.instance_count = group.size()
	for i in group.size():
		var place: Habitat.Stand = group[i]
		batch.set_instance_transform(i,place.pose)
		batch.set_instance_custom_data(i,place.tint)
	var node := MultiMeshInstance3D.new()
	node.name = "%s%d_%d" % [Growth.Species.keys()[kind].capitalize(),form%2,zone]
	node.extra_cull_margin = .68
	node.visibility_range_end = 81.
	node.multimesh = batch
	node.material_override = _material
	var reduced := _quality<2 or (_quality==2 and form%2==0)
	if _quality<1 or (reduced and kind!=Growth.Species.KELP) or (_quality<3 and kind==Growth.Species.GRASS):
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func tick(_dt: float, local_eye: Vector3, clock: float, sun: Vector3) -> void:
	if not _planet: return
	var range_sq := position.distance_squared_to(local_eye)
	if range_sq>PREPARE_RANGE*PREPARE_RANGE:
		visible = false
		return
	if not _assembled: _assemble()
	visible = _assembled and range_sq<ACTIVE_RANGE*ACTIVE_RANGE
	if not visible: return
	_material.set_shader_parameter("elapsed",clock)
	_material.set_shader_parameter("daylight",smoothstep(-.143,.211,basis.y.dot(sun)))
	_material.set_shader_parameter("cove_origin",global_position)
