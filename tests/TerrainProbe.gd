extends Node3D
## Run with --headless --path . tests/TerrainProbe.tscn -- --defaults
## Exercises worker uploads, mixed-LOD edges and actual rebased physics rays.
const Patch = preload("res://scripts/explore/TerrainPatch.gd")
const PLANET: PlanetDefinition = preload("res://data/explore/elysian.tres")
const MOON: PlanetDefinition = preload("res://data/explore/selene.tres")
var passed := 0
var failed := 0

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[TERRAIN_TEST] " + label)

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	var sampler := PlanetSampler.new(PLANET)
	var home := PLANET.survey_direction.normalized()
	var forward := Vector3.FORWARD.slide(home).normalized()
	var along := forward.rotated(home, 0.58)
	var right := forward.cross(home)
	check(sampler.biome(home, sampler.height(home)) == "Temperate forest", "survey biome")
	for i in 12:
		var pad := (home * PLANET.radius + forward.rotated(home, TAU * i / 12.0) * 16.0).normalized()
		check(absf(sampler.height(home) - sampler.height(pad)) < 0.01, "level ship clearance")
	var inlet := (home * PLANET.radius + along * 240.0).normalized()
	check(sampler.height(inlet) < PLANET.ocean_level, "survey view opens to water")
	var variant := PLANET.duplicate() as PlanetDefinition
	variant.id = "vesper"
	variant.terrain_seed += 470
	var desert := PlanetSampler.new(variant)
	check(desert.biome(home, desert.height(home)) == "Desert", "arid terrain variant")
	check(desert.height(Vector3.RIGHT) != sampler.height(Vector3.RIGHT), "terrain responds to seeds")
	var moon_sampler := PlanetSampler.new(MOON)
	var repeat := PlanetSampler.new(MOON)
	for i in 10:
		var d := Vector3.UP.rotated(Vector3.RIGHT, 0.61 * i)
		check(moon_sampler.height(d) == repeat.height(d), "repeatable impacts")
	_check_cube_seams()
	var stream := TerrainStreamer.new()
	add_child(stream)
	stream.setup(PLANET)
	await _check_ground(stream, sampler, home, "landing", 0.03)
	await _check_ground(stream, sampler, (home * PLANET.radius + right * 69.0).normalized(), "beacon", 0.065)
	var summit := (home * PLANET.radius + right * 2300.0).normalized()
	check(sampler.height(summit) > 500.0, "test site well above the old 105 m sphere")
	await _check_ground(stream, sampler, summit, "highland", 0.22)
	_check_stitch_rebuild(stream)
	await _check_ground(stream, sampler, Vector3(1,1,1).normalized(), "cube corner", 0.20)
	stream.update_stream(home * (PLANET.radius + 14000.0), 0.5)
	check(stream.collision_count == 0, "orbital flight releases ground bodies")
	stream.queue_free()
	await get_tree().process_frame
	stream = TerrainStreamer.new()
	add_child(stream)
	stream.setup(MOON)
	await _check_ground(stream, moon_sampler, MOON.survey_direction.normalized(), "moon", 0.03)
	stream.queue_free()
	print("[TERRAIN_TEST] pass=%d fail=%d" % [passed, failed])
	Game.prepare_shutdown()
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if failed == 0 else 1)

func _check_cube_seams() -> void:
	var grid := Patch.Grid.new(8)
	var patches: Array[Patch] = []
	for face in 6:
		var job := Patch.new()
		job.planet = PLANET
		job.grid = grid
		job.tile = Vector4i(face,0,0,0)
		job.generate()
		patches.append(job)
	var continuous := true
	var normals_match := true
	for job in patches:
		for edge in 4:
			var neighbour := TerrainStreamer._neighbour(job.tile, TerrainStreamer.SIDES[edge])
			var adjacent := patches[neighbour.x]
			var other_edge := -1
			for i in 4:
				if TerrainStreamer._neighbour(neighbour, TerrainStreamer.SIDES[i]) == job.tile:
					other_edge = i
			if other_edge < 0:
				continuous = false
				continue
			for i in grid.cells + 1:
				var a := grid.edges[edge][i]
				var b := grid.edges[other_edge][grid.cells - i]
				var p: Vector3 = job.center + job.arrays[Mesh.ARRAY_VERTEX][a]
				var q: Vector3 = adjacent.center + adjacent.arrays[Mesh.ARRAY_VERTEX][b]
				continuous = continuous and p.distance_to(q) < 0.02
				var n: Vector3 = job.arrays[Mesh.ARRAY_NORMAL][a]
				normals_match = normals_match and n.dot(adjacent.arrays[Mesh.ARRAY_NORMAL][b]) > 0.999
	check(continuous, "all twelve cube edges share mesh positions")
	check(normals_match, "cube edges use the same normal frame")

func _check_stitch_rebuild(stream: TerrainStreamer) -> void:
	if stream._physical.is_empty():
		check(false, "missing highland collision patch")
		return
	var tile: Vector4i = stream._physical.keys()[0]
	var chunk := stream._physical[tile]
	var original := chunk.surface.duplicate()
	var saved := chunk.stitches
	stream._remove_collision(tile)
	chunk.stitches = Vector4.ONE
	stream._add_collision(tile)
	var shape := chunk.body.get_child(0) as CollisionShape3D
	var faces := (shape.shape as ConcavePolygonShape3D).get_faces()
	var edge := stream._grid.edges[0]
	var odd := stream._grid.indices.find(edge[1])
	var expected := (original[edge[0]] + original[edge[2]]) * 0.5
	check(faces[odd].distance_to(expected) < 0.001, "collider stitches match the vertex shader")
	check(faces.size() == stream._grid.ground_indices, "collision omits skirts")
	stream._remove_collision(tile)
	chunk.stitches = saved
	stream._add_collision(tile)
	check(chunk.surface == original, "a coarse neighbour cannot permanently deform a tile")

func _check_ground(stream: TerrainStreamer, sampler: PlanetSampler, up: Vector3,
		label: String, tolerance: float) -> void:
	var h := sampler.height(up)
	var focus := up * (stream.planet.radius + h + 2.0)
	stream.position = -focus
	var limit := Time.get_ticks_msec() + 18000
	var bounds_ok := true
	var coverage_ok := true
	var samples := 0
	while Time.get_ticks_msec() < limit:
		stream.update_stream(focus, 0.2)
		bounds_ok = bounds_ok and stream.collision_count <= 16 and stream.jobs.size() <= 2
		if stream.ready_roots and samples % 7 == 0:
			var area := 0.0
			for tile in stream._leaves:
				area += 1.0 / float(1 << (tile.y * 2))
			coverage_ok = coverage_ok and absf(area - 6.0) < 0.00001
		samples += 1
		if stream.ready_roots and stream.chunks.size() == stream.wanted.size() and stream._near.is_empty():
			break
		await get_tree().process_frame
	check(stream.ready_roots and stream.chunks.size() == stream.wanted.size(), label + " completed streaming")
	check(bounds_ok and stream.collision_count > 0, label + " bounded physics and worker counts")
	check(coverage_ok, label + " complete coverage during subdivision")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var query := PhysicsRayQueryParameters3D.create(up * 8.0, -up * 12.0, 2)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var error := INF
	if not hit.is_empty():
		error = (hit.position as Vector3).distance_to(-up * 2.0)
	check(error < tolerance, label + " physics agrees with sampler (m) " + str(error))
	print("[TERRAIN_TEST] %s height=%.2f error=%.4f tiles=%d visible=%d colliders=%d max_upload_ms=%.2f" % [
		label, h, error, stream.chunks.size(), stream._leaves.size(), stream.collision_count, stream.max_upload_ms])
