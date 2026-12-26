class_name TerrainStreamer
extends Node3D
## Planet-local cube sphere. Quadtree selection is driven by motion, coverage
## by completed sibling groups, collision by the player's actual ground clearance.
const Patch = preload("res://scripts/explore/TerrainPatch.gd")
const MAX_WORKERS := 2
const MAX_COLLIDERS := 16
const SIDES := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]

class Chunk extends RefCounted:
	var node: MeshInstance3D
	var children: Array[Vector4i]
	var neighbours: Array[Vector4i]
	var stitches := Vector4.ZERO
	var surface := PackedVector3Array()
	var body: StaticBody3D

var planet: PlanetDefinition
var chunks: Dictionary[Vector4i, Chunk] = {}
var wanted: Dictionary[Vector4i, float] = {}
var jobs: Dictionary[Vector4i, Patch] = {}
var material: ShaderMaterial
var focus := Vector3.ZERO
var refresh := 0.0
var max_upload_ms := 0.0
var ready_roots := false
var generated_count := 0
var collision_count := 0

var _sampler: PlanetSampler
var _grid: Patch.Grid
var _relief: ImageTexture
var _basin: ImageTexture
var _last_focus := Vector3.INF
var _subpoint := Vector3.ZERO
var _clearance := 0.0
var _split_scale := 1.4
var _finest := 12
var _pending: Array[Vector4i] = []
var _leaves: Dictionary[Vector4i, Chunk] = {}
var _physical: Dictionary[Vector4i, Chunk] = {}
var _near: Array[Vector4i] = []
var _coverage_dirty := false
var _collision_dirty := false

func setup(definition: PlanetDefinition) -> void:
	planet = definition
	_sampler = PlanetSampler.new(planet)
	var quality := clampi(int(Game.settings.preset), 0, Game.CINEMA)
	_grid = Patch.Grid.new([20, 28, 32, 36, 44][quality])
	_split_scale = [1.23, 1.39, 1.54, 1.67, 1.86][quality]
	_finest = clampi(ceili(log(2.0 * planet.radius / 46.0) / log(2.0)), 4, 14)
	material = ShaderMaterial.new()
	if planet.is_moon:
		material.shader = preload("res://shaders/explore/lunar.gdshader")
	else:
		material.shader = preload("res://shaders/explore/terrain.gdshader")
	var texture := NoiseTexture2D.new()
	texture.width = 512
	texture.height = 512
	texture.seamless = true
	texture.generate_mipmaps = true
	var noise := FastNoiseLite.new()
	noise.seed = planet.terrain_seed
	noise.frequency = 0.024
	noise.fractal_octaves = 6
	texture.noise = noise
	_load_relief()
	bind_relief(material)
	material.set_shader_parameter("micro_texture", texture)
	material.set_shader_parameter("lunar", planet.is_moon)
	material.set_shader_parameter("arid", _sampler.arid)
	material.set_shader_parameter("quality", quality)
	material.set_shader_parameter("planet_radius", planet.radius)
	material.set_shader_parameter("ground_albedo", preload("res://assets/textures/explore/forest_ground_04_diff_1k.jpg"))
	material.set_shader_parameter("ground_normal", preload("res://assets/textures/explore/forest_ground_04_nor_gl_1k.jpg"))
	material.set_shader_parameter("cliff_albedo", preload("res://assets/textures/explore/cliff_side_diff_1k.jpg"))
	material.set_shader_parameter("cliff_normal", preload("res://assets/textures/explore/cliff_side_nor_gl_1k.jpg"))
	material.set_shader_parameter("meadow_albedo", preload("res://assets/textures/explore/leafy_grass_diff_1k.jpg"))
	material.set_shader_parameter("meadow_normal", preload("res://assets/textures/explore/leafy_grass_nor_gl_1k.jpg"))
	set_process(false)

func _load_relief() -> void:
	_relief = null
	_basin = null
	var path := "res://assets/textures/explore/%s_height.res" % planet.id
	if not ResourceLoader.exists(path):
		return
	var field := load(path) as Image
	if not field or field.get_format() != Image.FORMAT_RH:
		return
	if field.get_meta("signature", []) != _sampler.relief_signature():
		return
	if field.get_width() != field.get_height() * 2:
		return
	if planet.is_moon:
		var dust := field.get_meta("regolith", null) as Image
		var chips := field.get_meta("chips", null) as Image
		var rays := field.get_meta("ejecta", null) as Image
		if not dust or not rays or not chips:
			return
		material.set_shader_parameter("regolith", ImageTexture.create_from_image(dust))
		material.set_shader_parameter("chips", ImageTexture.create_from_image(chips))
		material.set_shader_parameter("ejecta", ImageTexture.create_from_image(rays))
	_relief = ImageTexture.create_from_image(field)
	var local := field.get_meta("basin", null) as Image
	if local and local.get_format() == Image.FORMAT_RH:
		_basin = ImageTexture.create_from_image(local)

func bind_relief(surface: ShaderMaterial) -> void:
	# The ocean and terrain must agree on every island and submerged shelf.
	surface.set_shader_parameter("has_relief", _relief != null)
	if _relief:
		surface.set_shader_parameter("relief_atlas", _relief)
	if surface != material or planet.is_moon:
		surface.set_shader_parameter("has_basin", _basin != null)
		if _basin:
			surface.set_shader_parameter("basin_depth", _basin)
			surface.set_shader_parameter("basin_frame", _sampler.survey_frame().transposed())
			surface.set_shader_parameter("basin_scale", Vector2(planet.radius, PlanetSampler.SURVEY_OFFSET) / PlanetSampler.SURVEY_WIDTH)

func update_stream(planet_relative_focus: Vector3, dt: float) -> void:
	focus = planet_relative_focus
	refresh -= dt
	var tolerance := maxf(2.0, _clearance * 0.036)
	if refresh <= 0.0 and focus.distance_squared_to(_last_focus) >= tolerance * tolerance:
		_refresh_selection()
	_consume_ready()
	while jobs.size() < MAX_WORKERS and not _pending.is_empty():
		var tile: Vector4i = _pending.pop_back()
		var job := Patch.new()
		job.planet = planet
		job.grid = _grid
		job.impacts = _sampler.impact
		job.tile = tile
		job.task = WorkerThreadPool.add_task(job.generate, false, "Planet terrain")
		jobs[tile] = job
	if _coverage_dirty:
		_refresh_coverage()
	if _collision_dirty:
		_select_collision()
	if not _near.is_empty():
		_add_collision(_near.pop_back())

func _refresh_selection() -> void:
	refresh = 0.16
	_last_focus = focus
	var direction := focus.normalized()
	_subpoint = direction * planet.radius
	_clearance = absf(focus.length() - planet.radius - _sampler.height(direction))
	wanted.clear()
	_pending.clear()
	for face in 6:
		_select(Vector4i(face, 0, 0, 0))
	for tile in chunks.keys():
		if not wanted.has(tile):
			chunks[tile].node.queue_free()
			chunks.erase(tile)
			_coverage_dirty = true
	# Parents before children. Sort only on a selection change, and use the
	# priority already calculated for each tile instead of resampling its centre.
	_pending.sort_custom(func(a: Vector4i, b: Vector4i):
		return a.y > b.y if a.y != b.y else wanted[a] > wanted[b])
	_collision_dirty = true

func _select(tile: Vector4i) -> void:
	var size := 2.0 / float(1 << tile.y)
	var u := -1.0 + (tile.z + 0.5) * size
	var v := -1.0 + (tile.w + 0.5) * size
	var center := PlanetSampler.cube_direction(tile.x, u, v) * planet.radius
	var d2 := center.distance_squared_to(_subpoint)
	wanted[tile] = d2
	if not chunks.has(tile) and not jobs.has(tile):
		_pending.append(tile)
	if tile.y >= _finest: return
	# Smaller physical footprints at cube corners. Altitude is measured above
	# the sampled terrain, so climbing to a 1 km summit keeps metre-scale detail.
	var span := size * planet.radius / sqrt(1.0 + u*u + v*v)
	var threshold := span * _split_scale
	# Keep extra samples on the skyline, where a coarse vertex changes the
	# silhouette. This leaves the number of near physics patches unchanged.
	if span > 765.0 and span < 3900.0:
		threshold *= 1.27
	if d2 + _clearance * _clearance * 0.51 < threshold * threshold:
		for child in _children(tile):
			_select(child)

static func _children(tile: Vector4i) -> Array[Vector4i]:
	var first := Vector4i(tile.x, tile.y + 1, tile.z * 2, tile.w * 2)
	return [first, first + Vector4i(0,0,1,0), first + Vector4i(0,0,0,1), first + Vector4i(0,0,1,1)]

static func _parent(tile: Vector4i) -> Vector4i:
	return Vector4i(tile.x, tile.y - 1, tile.z >> 1, tile.w >> 1)

static func _neighbour(tile: Vector4i, side: Vector2i) -> Vector4i:
	var count := 1 << tile.y
	var p := Vector2i(tile.z, tile.w) + side
	if p.x >= 0 and p.x < count and p.y >= 0 and p.y < count:
		return Vector4i(tile.x, tile.y, p.x, p.y)
	# Project a point just over the edge onto the adjacent cube face. The
	# major axis selects that face with the same signs as cube_direction().
	var uv := (Vector2(p) + Vector2(0.5, 0.5)) * (2.0 / count) - Vector2.ONE
	var d := PlanetSampler.cube_direction(tile.x, uv.x, uv.y)
	var a := d.abs()
	var face: int
	if a.x > maxf(a.y, a.z):
		face = 0 if d.x > 0 else 1
		uv = Vector2(-d.z * signf(d.x), d.y) / a.x
	elif a.y > a.z:
		face = 2 if d.y > 0 else 3
		uv = Vector2(d.x, -d.z * signf(d.y)) / a.y
	else:
		face = 4 if d.z > 0 else 5
		uv = Vector2(d.x * signf(d.z), d.y) / a.z
	p = Vector2i((uv + Vector2.ONE) * (count * 0.5))
	return Vector4i(face, tile.y, p.x, p.y)

func _consume_ready() -> void:
	if jobs.is_empty(): return
	var start := Time.get_ticks_usec()
	for tile in jobs.keys():
		var job := jobs[tile]
		if not WorkerThreadPool.is_task_completed(job.task): continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		jobs.erase(tile)
		if not wanted.has(tile): continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, job.arrays, [], {}, Patch.FORMAT)
		var chunk := Chunk.new()
		chunk.children = _children(tile)
		for side in SIDES:
			chunk.neighbours.append(_parent(_neighbour(tile, side)))
		if tile.y >= _finest - 2:
			chunk.surface = job.arrays[Mesh.ARRAY_VERTEX]
		var instance := MeshInstance3D.new()
		instance.name = "Tile_%d_%d_%d_%d" % [tile.x, tile.y, tile.z, tile.w]
		instance.mesh = mesh
		instance.material_override = material
		instance.position = job.center
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.visible = false
		add_child(instance)
		instance.set_instance_shader_parameter("tile_center", job.center)
		chunk.node = instance
		chunks[tile] = chunk
		generated_count += 1
		if tile.y == 0:
			_coverage_dirty = true
		else:
			var parent := _parent(tile)
			if chunks.has(parent) and _complete(chunks[parent].children):
				_coverage_dirty = true
		var ms := (Time.get_ticks_usec() - start) / 1000.0
		max_upload_ms = maxf(max_upload_ms, ms)
		if ms > 0.80: break

func _complete(group: Array[Vector4i]) -> bool:
	for tile in group:
		if not chunks.has(tile): return false
	return true

func _refresh_coverage() -> void:
	_coverage_dirty = false
	_collision_dirty = true
	ready_roots = true
	var previous := _leaves
	_leaves = {}
	for face in 6:
		var root := Vector4i(face, 0, 0, 0)
		if chunks.has(root):
			_cover(root)
		else:
			ready_roots = false
	for tile in previous:
		if not _leaves.has(tile):
			previous[tile].node.visible = false
	for tile in _leaves:
		var chunk := _leaves[tile]
		if not previous.has(tile):
			chunk.node.visible = true
		var mask := Vector4.ZERO
		for i in 4:
			if _leaves.has(chunk.neighbours[i]):
				mask[i] = 1.0
		if mask != chunk.stitches:
			chunk.stitches = mask
			chunk.node.set_instance_shader_parameter("stitches", mask)
			if chunk.body != null:
				_remove_collision(tile)

func _cover(tile: Vector4i) -> void:
	var chunk := chunks[tile]
	if _complete(chunk.children):
		for child in chunk.children:
			_cover(child)
	else:
		_leaves[tile] = chunk

func _select_collision() -> void:
	_collision_dirty = false
	_near.clear()
	if _clearance < 125.0:
		for tile in _leaves:
			if _leaves[tile].surface.is_empty(): continue
			var width := 2.0 * planet.radius / float(1 << tile.y)
			var range_m := width * 0.72 + 19.0
			if wanted[tile] < range_m * range_m:
				_near.append(tile)
		_near.sort_custom(func(a: Vector4i, b: Vector4i): return wanted[a] < wanted[b])
		if _near.size() > MAX_COLLIDERS:
			_near.resize(MAX_COLLIDERS)
	for tile in _physical.keys():
		if tile in _near:
			_near.erase(tile)
		else:
			_remove_collision(tile)
	_near.reverse()

func _add_collision(tile: Vector4i) -> void:
	var chunk := _leaves[tile]
	# Packed arrays alias on assignment. Preserve full-detail vertices when a
	# coarse neighbour arrives or leaves and the collision body is rebuilt.
	var points := chunk.surface.duplicate() if chunk.stitches != Vector4.ZERO else chunk.surface
	# Apply the same edge correction as the vertex shader. Skip the skirts,
	# which are coverage guards and must never catch a foot or a landing strut.
	for side in 4:
		if chunk.stitches[side] == 0.0: continue
		var edge := _grid.edges[side]
		for i in range(1, _grid.cells, 2):
			points[edge[i]] = (points[edge[i-1]] + points[edge[i+1]]) * 0.5
	var faces := PackedVector3Array()
	faces.resize(_grid.ground_indices)
	for i in faces.size():
		faces[i] = points[_grid.indices[i]]
	var concave := ConcavePolygonShape3D.new()
	concave.set_faces(faces)
	concave.backface_collision = true
	var shape := CollisionShape3D.new()
	shape.shape = concave
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.add_child(shape)
	chunk.node.add_child(body)
	chunk.body = body
	_physical[tile] = chunk
	collision_count = _physical.size()

func _remove_collision(tile: Vector4i) -> void:
	var chunk := _physical[tile]
	chunk.body.queue_free()
	chunk.body = null
	_physical.erase(tile)
	collision_count = _physical.size()

func _exit_tree() -> void:
	for job in jobs.values():
		WorkerThreadPool.wait_for_task_completion(job.task)
	jobs.clear()
