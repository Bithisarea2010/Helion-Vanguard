extends "res://tests/VegetationProbe.gd"
## Deterministic coverage, material and geometry gates for the optional Cinema
## tier. Run Godot --headless --path . tests/CinemaProbe.tscn -- --defaults
const Cinema := VegetationStreamer.Cinema
const Species := Cinema.Species

func _inspect(mesh: ArrayMesh) -> bool:
	var a := mesh.surface_get_arrays(0)
	var xyz: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var tags: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var growth: PackedFloat32Array = a[Mesh.ARRAY_CUSTOM0]
	var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	if xyz.is_empty() or growth.size() != xyz.size()*4: return false
	for i in xyz.size():
		if not xyz[i].is_finite() or not normals[i].is_finite(): return false
		if normals[i].length_squared() < .9 or tags[i].y < 1.: return false
		for k in 4:
			if not is_finite(growth[i*4+k]): return false
	for i in range(0,indices.size(),3):
		var x := indices[i]
		var y := indices[i+1]
		var z := indices[i+2]
		if tags[x] != tags[y] or tags[x] != tags[z]: return false
		if (xyz[y]-xyz[x]).cross(xyz[z]-xyz[x]).length_squared() < 1.e-19: return false
		# Every entire triangle retracts to one attachment on the parent,
		# eliminating dangling single vertices during a distance transition.
		for k in 4:
			if growth[4*x+k] != growth[4*y+k] or growth[4*x+k] != growth[4*z+k]: return false
	return true

func _active(layer: Cinema) -> Vector2i:
	var result := Vector2i.ZERO
	for slot in layer.layers.values():
		if not slot.node.visible: continue
		var mm: MultiMesh = slot.node.multimesh
		result.x += 1
		result.y += mm.visible_instance_count * (mm.mesh.surface_get_array_index_len(0)/3)
	return result

func _setup(planet: PlanetDefinition) -> VegetationStreamer:
	var plants := VegetationStreamer.new()
	add_child(plants)
	var start := Time.get_ticks_usec()
	plants.setup(planet)
	print("[CINEMA] ",planet.id," setup_ms=",(Time.get_ticks_usec()-start)*.001)
	return plants

func _test(planet: PlanetDefinition) -> void:
	var plants := _setup(planet)
	var layer := plants._cinema
	if planet.is_moon:
		_check(layer==null and plants._brush_pool.is_empty(),"No botanical library or brush pool on the moon")
		plants.queue_free()
		await get_tree().process_frame
		return
	var types := [Species.DRY,Species.AGAVE,Species.AGAVE_BLOOM] if planet.id=="vesper" else [
		Species.GRASS,Species.FERN,Species.DAISY,Species.LUPINE,Species.SORREL,Species.OAT,
		Species.LOG,Species.SHRUB,Species.SPRUCE,Species.ASPEN,Species.ROOT,Species.AGAVE]
	for kind: int in types:
		var young := layer.layers[2*kind].node
		var old := layer.layers[2*kind+1].node
		var a := young.multimesh.mesh as ArrayMesh
		var b := old.multimesh.mesh as ArrayMesh
		print("[CINEMA] ",Species.keys()[kind]," triangles=",a.surface_get_array_index_len(0)/3," / ",b.surface_get_array_index_len(0)/3)
		_check(_inspect(a) and _inspect(b),Species.keys()[kind]+" joints, triangles and normals")
		_check(a.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] != b.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			and young.cast_shadow and old.cast_shadow,Species.keys()[kind]+" age variation and self-shadow")
	var up := planet.survey_direction.normalized()
	var home := up*(planet.radius+plants.sampler.height(up))
	plants.position = -home
	var frame := PlanetDefinition.tangent_frame(up)
	var ground := home+up*1.6
	for i in 800:
		plants.update_stream(ground,1./60.)
		if plants._pending.all(func(queue): return queue.is_empty()): break
	var active_material := layer._material
	var controls := active_material.shader.get_shader_uniform_list()
	var weather_ok := true
	for label in Cinema.WEATHER:
		weather_ok = weather_ok and controls.any(func(setting): return setting.name==label)
	plants.material.set_shader_parameter("wind_strength",1.14)
	plants.material.set_shader_parameter("wetness",.68)
	layer.refresh(plants.patches,ground,.033)
	_check(weather_ok and is_equal_approx(active_material.get_shader_parameter("wind_strength"),1.14)
		and is_equal_approx(active_material.get_shader_parameter("wetness"),.68),
		planet.id+" close-up material tracks wind and wetness while stationary")
	var peak := Vector2i.ZERO
	var encountered := {}
	var times := PackedInt32Array()
	for i in 110:
		var local := Vector3(-13.+i*.446,1.56,14.4-19.*sin(.0421*i))
		var eye := home+frame*local
		var axis := eye.normalized()
		eye = axis*(planet.radius+plants.sampler.height(axis)+1.62)
		var started := Time.get_ticks_usec()
		layer.refresh(plants.patches,eye,.069)
		times.append(Time.get_ticks_usec()-started)
		peak = peak.max(_active(layer))
		for key in layer.layers:
			if layer.layers[key].node.visible: encountered[key/2] = true
	times.sort()
	print("[CINEMA] ",planet.id," peak_draws=",peak.x," peak_triangles=",peak.y,
		" refresh_us_p95=",times[104]," seen=",encountered.keys())
	_check(encountered.size() >= (2 if planet.id=="vesper" else 9),
		planet.id+" camera route encounters multiple kinds of close plant detail")
	_check(peak.y>0 and peak.y<600000 and peak.x<=types.size()*2,
		planet.id+" bounds close geometry independently of the size of the forest")
	var active := _active(layer)
	var last_eye := layer._eye
	layer.refresh(plants.patches,last_eye,.02)
	_check(_active(layer)==active,planet.id+" keeps stable detail on a stationary camera")
	layer.refresh(plants.patches,last_eye-frame.x*26.,.16)
	layer.refresh(plants.patches,last_eye,.16)
	_check(_active(layer)==active,planet.id+" restores the same visible geometry on the return path")
	var delta := Vector3(-28.,15.,-32.)
	plants.position += delta
	plants.update_stream(last_eye,.26)
	_check(active_material.get_shader_parameter("planet_center")==plants.global_position,
		planet.id+" keeps the wind field attached to the planet after a rebase")
	plants.update_stream(home+up*7200.,.21)
	_check(_active(layer)==Vector2i.ZERO,planet.id+" releases close draws in orbit")
	plants.queue_free()
	await get_tree().process_frame

func _ready() -> void:
	Game.settings.preset = 4
	var elysian := preload("res://data/explore/elysian.tres")
	await _test(elysian)
	await _test(preload("res://data/explore/vesper.tres"))
	await _test(preload("res://data/explore/selene.tres"))
	Game.settings.preset = 3
	var standard := _setup(elysian)
	_check(standard._cinema==null,"Standard presets never allocate Cinema geometry")
	standard.queue_free()
	await get_tree().process_frame
	print("[CINEMA] pass=",passed," fail=",failed)
	await Game.finish_benchmark()
	get_tree().quit(0 if not failed else 1)
