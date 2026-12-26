extends Node
## A deterministic physical test independent of the windowed flight probes.
## Godot --headless --path . tests/VegetationProbe.tscn -- --defaults
var passed := 0
var failed := 0

func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
		print("[FLORA] PASS ", label)
	else:
		failed += 1
		push_error("[FLORA] " + label)

# The headless dummy renderer returns identity for MultiMesh transforms.
# Capture the actual procedural roots at the point of submission instead.
class ProbeStream:
	extends VegetationStreamer
	var ramp_flowers := 0
	var ramp_obstructions := 0
	var logs := PackedVector3Array()
	var mats := PackedVector3Array()
	var ripening := 0
	var fronds := 0
	var ungrounded := 0
	var blocked_logs := 0


	func _add_batch(patch: Patch, mesh: Mesh, group: Batch, mat: Material, end: float, shadows: bool) -> MultiMeshInstance3D:
		if mesh and (mesh == _deadfall or mesh == _sorrel or mesh == _oat or mesh == _fern):
			for pose in group.poses:
				var point := patch.node.position + pose.origin
				if mesh == _deadfall:
					logs.append(point)
					# Test the whole length, including points between the placement samples.
					for i in 11:
						var foot := point + pose.basis.x * ((i-5)*.303)
						var up := foot.normalized()
						if _reserved(_local(up)): blocked_logs += 1
						if absf(foot.length()-planet.radius-sampler.height(up)) > .115:
							ungrounded += 1
				elif mesh == _sorrel:
					mats.append(point)
					var site := _local(point.normalized())
					if absf(site.x) < 1.65 and site.y > 4. and site.y < 14.:
						ramp_obstructions += 1
				elif point.distance_to(-position) < 25.:
					if mesh == _oat: ripening += 1
					if mesh == _fern: fronds += 1
		if mesh and (mesh == _daisy or mesh == _lupine or mesh == _agave or mesh == _flowering):
			for pose in group.poses:
				var p := _local((patch.node.position+pose.origin).normalized())
				if mesh == _daisy or mesh == _lupine:
					if p.distance_to(Vector2(0,13)) < 7.: ramp_flowers += 1
				elif absf(p.x) < 1.6 and p.y > 4. and p.y < 14.:
					ramp_obstructions += 1
		return super._add_batch(patch,mesh,group,mat,end,shadows)

func _stream(planet: PlanetDefinition) -> ProbeStream:
	var plants := ProbeStream.new()
	add_child(plants)
	plants.setup(planet)
	var up := planet.survey_direction.normalized()
	var ground := up * (planet.radius + plants.sampler.height(up))
	plants.position = -ground
	var timings := PackedInt32Array()
	for i in 750:
		var tick := Time.get_ticks_usec()
		plants.update_stream(ground + up * 1.65, 1.0 / 60.0)
		timings.append(Time.get_ticks_usec()-tick)
		if plants._pending.all(func(queue): return queue.is_empty()): break
	timings.sort()
	print("[FLORA] ",planet.id," streams=",timings.size()," p50_us=",timings[timings.size()/2]," p95_us=",timings[int(timings.size()*.95)])
	return plants

func _trees(plants: VegetationStreamer) -> PackedVector3Array:
	var result := PackedVector3Array()
	for patch: VegetationStreamer.Patch in plants.patches.values():
		for tree in patch.trees: result.append(tree.origin)
	return result

func _all_trees_accounted_for(plants: VegetationStreamer) -> bool:
	for patch: VegetationStreamer.Patch in plants.patches.values():
		if patch.trees.is_empty(): continue
		var represented := 0
		var roots := 0
		for branch in patch.crowns:
			if not branch or not branch.visible: continue
			var multi := branch.multimesh
			var amount := multi.visible_instance_count if multi.visible_instance_count >= 0 else multi.instance_count
			if multi.mesh == plants._roots: roots += amount
			else: represented += amount
		if represented != patch.trees.size() or roots != patch.levels.count(0):
			return false
	return true

func _plant_meshes(plants: VegetationStreamer) -> bool:
	# Verify the tag that selects an optical mask is constant on each
	# triangle. A mixed tag can turn a solid branch into a cutout.
	for mesh: ArrayMesh in [plants.grass_mesh, plants._tuft, plants._sorrel, plants._deadfall,
			plants._oat, plants._fern, plants._daisy, plants._lupine,
			plants._crowns[1], plants.near_tree, plants._roots]:
		if mesh == null or mesh.get_surface_count() != 1: return false
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var kinds: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in vertices.size():
			if not vertices[i].is_finite() or not uv[i].is_finite(): return false
			if not normals[i].is_finite() or normals[i].length_squared() < .9: return false
			if kinds[i].x == VegetationStreamer.Flora.BED and not Rect2(0,0,1,1).has_point(uv[i]):
				return false
		for i in range(0,indices.size(),3):
			var a := indices[i]
			var b := indices[i+1]
			var c := indices[i+2]
			if kinds[a] != kinds[b] or kinds[a] != kinds[c]: return false
			var area := (vertices[b]-vertices[a]).cross(vertices[c]-vertices[a])
			if area.length_squared() < 1.e-16: return false
	return true

func _valid_stone(mesh: ArrayMesh) -> bool:
	var arrays := mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0,indices.size(),3):
		var a := positions[indices[i]]
		var b := positions[indices[i+1]]
		var c := positions[indices[i+2]]
		var n := (c-a).cross(b-a)
		if not n.is_finite() or n.length_squared() < 1.e-14: return false
		for j in 3:
			var corner := normals[indices[i+j]]
			if not corner.is_finite() or n.dot(corner) <= 0.: return false
	return true

func _body_at(pool: Array[StaticBody3D], origin: Vector3) -> StaticBody3D:
	for body in pool:
		if body.collision_layer == 2 and body.position == origin: return body
	return null

func _probe_cores(plants: VegetationStreamer) -> void:
	const Contacts := VegetationStreamer.Contacts
	var nearest: Contacts.Obstacle
	var closest := INF
	var stems := 0
	var clear := true
	for patch: VegetationStreamer.Patch in plants.patches.values():
		for candidate in patch.brush:
			if candidate.form == Contacts.Form.STEM: stems += 1
			if plants._reserved(plants._local(candidate.pose.origin.normalized())): clear = false
			if (candidate.form == Contacts.Form.FALLEN) != (plants.planet.id == "elysian"): continue
			var distance := candidate.pose.origin.distance_to(-plants.position)
			if distance < closest:
				nearest = candidate
				closest = distance
	_check(stems > 0 and clear, plants.planet.id+" woody cores respect the landing and survey corridors")
	if not nearest:
		_check(false,plants.planet.id+" has a physical plant in reach")
		return
	var pose := nearest.pose
	var point := PhysicsPointQueryParameters3D.new()
	point.collision_mask = 2
	var origin := pose.origin
	var lateral := pose.basis.x.normalized()
	var up := pose.basis.y.normalized()
	plants._update_collision(origin+up*1.6,1.6)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var body := _body_at(plants._brush_pool,origin)
	var valid := body != null
	var fallen := nearest.form == Contacts.Form.FALLEN
	# Both ends of the log, not simply the middle, should have support.
	for offset: float in ([-.35,0.,.35] if fallen else [.0]):
		point.position = plants.position + origin + up*.11 + lateral*(offset*nearest.extent)
		var contacts := get_viewport().world_3d.direct_space_state.intersect_point(point,8)
		if not contacts.any(func(hit): return hit.collider == body): valid = false
	if valid:
		var shape := body.get_child(0) as CollisionShape3D
		if fallen:
			valid = shape.shape is CapsuleShape3D and shape.position.y + shape.shape.radius < .24
		else:
			valid = shape.shape is CylinderShape3D and shape.shape.radius < .22
	# Use the actual 28 cm radius EVA capsule at standing height. A boot
	# should clear the log after a 24 cm step and leave spiny leaf tips soft.
	var suit := CapsuleShape3D.new()
	suit.radius = .28
	suit.height = 1.75
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = suit
	query.collision_mask = 2
	var standing := Transform3D(pose.basis.orthonormalized(),plants.position+origin+up*.875)
	query.transform = standing
	var state := get_viewport().world_3d.direct_space_state
	var first := state.intersect_shape(query,16)
	query.transform = standing.translated(up*.24 if fallen else lateral*.55)
	var cleared := state.intersect_shape(query,16)
	_check(body != null and first.any(func(hit): return hit.collider == body)
		and not cleared.any(func(hit): return hit.collider == body),
		"An EVA capsule clears a log after one step" if fallen else "An EVA capsule brushes leaves beyond a rosette core")
	_check(valid, "Fallen wood supports the boot below step height" if fallen else "Vesper rosette cores leave the surrounding blades flexible")
	plants._update_collision(origin+up*1.6+lateral*1.17,1.6)
	_check(body != null and body == _body_at(plants._brush_pool,origin),
		plants.planet.id+" retains a nearby plant body while changing distance order")

func _probe_ranking() -> void:
	const Contacts := VegetationStreamer.Contacts
	var slab := Transform3D(Basis.IDENTITY.scaled(Vector3(3.2,1.2,1.8)),Vector3(17.6,0.,0.))
	var stone := Contacts.Obstacle.new(slab,Contacts.Form.STONE,0.,0.)
	var near_pose := Transform3D(Basis.IDENTITY,Vector3(15.7,.0,.0))
	var stem := Contacts.Obstacle.new(near_pose,Contacts.Form.BOLE,.21,5.)
	_check(stone.in_reach(Vector3.ZERO,16.) and stem.in_reach(Vector3.ZERO,16.)
		and stone.distance_sq < stem.distance_sq, "A nearby slab edge outranks a nearer but narrower stem")

func _probe_geology(planet: PlanetDefinition) -> void:
	var plants := _stream(planet)
	var blocked := 0
	var buried := 0
	var near := 0
	var photosynthetic := 0
	var rosettes := 0
	var flowering := 0
	var blocks := 0
	var shelves := 0
	var spalls := 0
	var chips := 0
	var closest := Vector3.ZERO
	var distance := INF
	for patch: VegetationStreamer.Patch in plants.patches.values():
		for node: MultiMeshInstance3D in patch.node.get_children():
			var mm := node.multimesh
			if node.material_override == plants.material: photosynthetic += mm.instance_count
			if mm.mesh == plants._agave: rosettes += mm.instance_count
			if mm.mesh == plants._flowering: flowering += mm.instance_count
			if mm.mesh == plants._fracture: blocks += mm.instance_count
			if mm.mesh == plants.rock_mesh: shelves += mm.instance_count
			if mm.mesh == plants._spall: spalls += mm.instance_count
			if mm.mesh == plants._pebble: chips += mm.instance_count
		for pose in patch.boulders:
			var r := pose.origin.distance_to(-plants.position)
			if r > 90.: continue
			if r < 40.: near += 1
			if r < distance:
				distance = r
				closest = pose.origin
			var axis := pose.basis.y.normalized()
			var base := pose.origin+axis*(.074*pose.basis.y.length()+.013)
			var ground := plants.sampler.height(base.normalized())+planet.radius
			if absf(ground-base.length()) > .036: buried += 1
			var p := plants._local(base.normalized())
			var path := Geometry2D.get_closest_point_to_segment(p,Vector2(0,14),Vector2(69,0))
			if p.length() < 11.95 or p.distance_to(path) < 3.95: blocked += 1
	print("[FLORA] ",planet.id," ledges=",shelves," blocks=",blocks," broken=",spalls,
		" scree=",chips," rosettes=",rosettes," flowering=",flowering,
		" within40=",near," closest=",snappedf(distance,.01))
	_check(_trees(plants).is_empty() and blocks > 0 and shelves > 0 and spalls > 0 and chips > 0,
		planet.id+" has varied rock and scree without a forest")
	_check(_valid_stone(plants.rock_mesh) and _valid_stone(plants._fracture)
		and _valid_stone(plants._spall) and _valid_stone(plants._pebble),
		planet.id+" meshes have finite, nondegenerate faces and outward shading normals")
	_check(near > 0 and blocked == 0 and buried == 0,
		planet.id+" has terrain-aligned rocks clear of the landing pad and path")
	_check(plants.logs.is_empty() and plants.mats.is_empty() and not plants._sorrel and not plants._deadfall,
		planet.id+" excludes temperate understory")
	if planet.is_moon:
		_check(photosynthetic == 0,"Airless moon is free of grass and succulents")
	else:
		await _probe_cores(plants)
		_check(rosettes > 0 and flowering > 0 and plants.ramp_obstructions == 0,
			"Vesper has both succulent forms outside the ramp")
	if closest != Vector3.ZERO:
		var up := closest.normalized()
		plants.update_stream(closest+up*1.6,.25)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var point := PhysicsPointQueryParameters3D.new()
		point.position = plants.position + closest + up * .21
		point.collision_mask = 2
		_check(not get_viewport().world_3d.direct_space_state.intersect_point(point,1).is_empty(),
			planet.id+" has a solid nearby rock on the terrain collision layer")
		var body := _body_at(plants.collision_pool,closest)
		var shape := plants._solids.get(closest) as ConvexPolygonShape3D
		var lateral := PlanetDefinition.tangent_frame(up).x
		plants.update_stream(closest+up*1.6+lateral*1.4,.25)
		_check(body != null and _body_at(plants.collision_pool,closest) == body,
			planet.id+" preserves the same rock body during a lateral step")
		_check(shape != null and shape.points.size() > 16 and plants._solids.get(closest) == shape,
			planet.id+" keeps its convex hull as the player steps past a close rock")
		if body:
			var before := body.global_position
			var shift := Vector3(-61.,32.,51.)
			plants.position += shift
			plants.update_stream(closest+up*1.6,.25)
			_check(_body_at(plants.collision_pool,closest)==body and
				body.global_position.distance_to(before+shift)<.013,
				planet.id+" moves the retained ledge with a floating-origin rebase")
	plants.queue_free()
	await get_tree().process_frame

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preset="):
			Game.settings.preset = clampi(int(arg.get_slice("=",1)),0,4)
	var planet := preload("res://data/explore/elysian.tres")
	var plants := _stream(planet)
	var trees := _trees(plants)
	_probe_ranking()
	await _probe_cores(plants)
	var logs := plants.logs.duplicate()
	var mats := plants.mats.duplicate()
	print("[FLORA] fallen_trunks=", logs.size(), " sorrel=", mats.size(), " cereal_grass=", plants.ripening,
		" ferns=", plants.fronds, " obstructions=", plants.blocked_logs, " lifted=", plants.ungrounded)
	_check(not logs.is_empty() and plants.ungrounded == 0 and plants.blocked_logs == 0,
		"Fallen wood follows the soil and clears the routes along its entire length")
	_check(not mats.is_empty() and plants.ramp_obstructions == 0 and plants.ripening > 0 and plants.fronds > 0,
		"Sorrel leaves the ramp clear with nearby ferns and ripening grasses")
	var optics: Texture2D = plants.material.get_shader_parameter("meadow_sprays")
	var loaded := plants.material.shader.get_shader_uniform_list().any(func(entry): return entry.name == "meadow_sprays")
	_check(loaded and optics != null and optics.get_size() == Vector2(2048,1024),
		"Meadow foliage shader binds the full two-row optical atlas")
	_check(_plant_meshes(plants), "Nondegenerate single-surface plant meshes with valid normals and mask tags")
	_check(plants._tuft.surface_get_array_index_len(0) <= 10*3 and plants.grass_mesh.surface_get_array_index_len(0) <= 110*3,
		"Curved foreground blades resolve to ten triangles or fewer at a distance")
	var closest := Vector3.ZERO
	var distance := INF
	var near := 0
	var blocked := 0
	var levels := [0, 0, 0, 0]
	for patch: VegetationStreamer.Patch in plants.patches.values():
		for level in patch.levels: levels[level] += 1
		for pose in patch.trees + patch.boulders:
			var p := plants._local(pose.origin.normalized())
			if p.length() > 84: continue
			var path := Geometry2D.get_closest_point_to_segment(p, Vector2(0, 14), Vector2(69, 0))
			if p.length() < 11.0 or p.distance_to(path) < 3.35: blocked += 1
	for tree in trees:
		var r := tree.distance_to(-plants.position)
		if r < 40.0: near += 1
		if r < distance:
			distance = r
			closest = tree
	print("[FLORA] instances=%d trees=%d within40=%d closest=%.2f levels=%s cells=%d max_build_ms=%.2f" % [
		plants.instance_count, trees.size(), near, distance, levels, plants.patches.size(), plants.max_build_ms])
	_check(blocked == 0, "Ship and direct path to the beacon are clear of obstacles")
	_check(near >= 16 and distance < 25.0, "Forest borders the meadow")
	_check(levels.min() > 0, "All four tree detail levels are represented")
	var farthest := 0.
	var roots := 0
	var groves := 0
	var triangles := 0
	var draws := 0
	for patch: VegetationStreamer.Patch in plants.patches.values():
		for node: MultiMeshInstance3D in patch.node.get_children():
			var mm := node.multimesh
			if mm.mesh == plants._roots: roots += mm.instance_count
			if mm.mesh == plants._copse:
				farthest = maxf(farthest,patch.node.position.distance_to(-plants.position))
				groves += mm.instance_count
			if node.visibility_range_end == 0. or patch.node.position.distance_to(-plants.position) < node.visibility_range_end:
				triangles += mm.mesh.surface_get_array_index_len(0) / 3 * mm.instance_count
				draws += 1
	print("[FLORA] active_before_frustum draws=",draws," triangles=",triangles," groves=",groves," reach=",roundi(farthest),"m")
	_check(roots == levels[0] and roots > 0, "One sloped root collar per close tree")
	_check(groves > 100 and farthest > 2. * plants.material.get_shader_parameter("forest_range"), "Outer groves extend the wooded slopes")
	_check(plants._pending.all(func(queue): return queue.is_empty()), "All three streaming grids complete")
	var petals := plants.ramp_flowers
	var tufts := 0
	for patch: VegetationStreamer.Patch in plants.patches.values():
		if patch.node.position.distance_to(-plants.position) > 24: continue
		for child: MultiMeshInstance3D in patch.node.get_children():
			var mm := child.multimesh
			if mm.mesh == plants.grass_mesh: tufts += mm.instance_count
	print("[FLORA] ramp flowers=", petals, " grass tufts=", tufts)
	_check(tufts > 100 and petals >= 1, "Bladed grass and wildflowers beside the ramp")
	if closest != Vector3.ZERO:
		var up := closest.normalized()
		for i in 4: plants.update_stream(closest + up * 1.5, 0.25)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var point := PhysicsPointQueryParameters3D.new()
		point.position = plants.position + closest + up * 1.0
		point.collision_mask = 2
		_check(not get_viewport().world_3d.direct_space_state.intersect_point(point, 1).is_empty(),
			"Scaled trunk is physically present on the terrain collision layer")
		var lateral := PlanetDefinition.tangent_frame(up).x
		var transitions := true
		for i in 28:
			var next := (closest + lateral*i*6.41).normalized()
			plants.update_stream(next*(planet.radius+plants.sampler.height(next)+1.6),.10)
			transitions = transitions and _all_trees_accounted_for(plants)
		_check(transitions, "No missing or double-rendered trunks after 28 moving LOD updates")
		_check(plants.ungrounded == 0 and plants.blocked_logs == 0 and plants.ramp_obstructions == 0,
			"The walking corridor and terrain contact hold across streamed cover cells")
		# Release and rebuild the ground layer after a climb and a change of
		# cell. Existing woodland and unloaded neighbors should give the same site.
		var home := -plants.position
		plants.update_stream(home + home.normalized()*116., .2)
		plants.logs.clear()
		plants.mats.clear()
		for i in 200:
			plants.update_stream(home + home.normalized()*1.65, 1./60.)
			if plants._pending[1].is_empty(): break
		_check(plants.logs == logs and plants.mats == mats, "Landing again restores the same understory")
		plants.update_stream(up * (planet.radius + 8000.0), 0.25)
		_check(not plants.visible and plants.collision_pool.all(func(body): return body.collision_layer == 0)
			and plants._brush_pool.all(func(body): return body.collision_layer == 0),
			"Orbital flight disables vegetation and surface colliders")
	plants.queue_free()
	await get_tree().process_frame
	var repeated := _stream(planet)
	_check(trees == _trees(repeated), "Same seed recreates every trunk at the same position")
	_check(logs == repeated.logs and mats == repeated.mats, "Same seed recreates fallen wood and sorrel")
	repeated.queue_free()
	await get_tree().process_frame
	var changed := planet.duplicate() as PlanetDefinition
	changed.vegetation_seed += 1
	var variant := _stream(changed)
	_check(_trees(variant) != trees, "A different vegetation seed changes the forest")
	_check(variant.mats != mats, "A new seed changes the ground layer independently")
	variant.queue_free()
	await get_tree().process_frame
	await _probe_geology(preload("res://data/explore/selene.tres"))
	await _probe_geology(preload("res://data/explore/vesper.tres"))
	print("[FLORA] pass=%d fail=%d" % [passed, failed])
	await Game.finish_benchmark()
	get_tree().quit(0 if not failed else 1)
