class_name VegetationStreamer
extends Node3D
## Independent cube-sphere grids for understory, walkable forest and the
## distant wooded slopes. A plant retains its seeded transform across LODs.
## One MultiMesh draws all plants of a species within a cell.
const Flora := preload("res://scripts/explore/FloraMeshes.gd")
const Understory := preload("res://scripts/explore/Understory.gd")
const Contacts := preload("res://scripts/explore/ForestContacts.gd")
const Cinema := preload("res://scripts/explore/CinemaPlants.gd")
const Outcrop := preload("res://scripts/explore/OutcropMeshes.gd")
const CELL := 80.0
const COVER_CELL := 10.0
const GROVE_CELL := 320.0
const CELL_SIZES := [CELL, COVER_CELL, GROVE_CELL]
const FOREST_RADIUS := [4, 5, 6, 7, 7]
const GROVE_RADIUS := [3, 5, 7, 9, 10]
const GROUND_RADIUS := [2, 3, 4, 5, 5]
const HERO_DISTANCE := [21.0, 29.0, 39.0, 46.0, 49.0]
const MID_DISTANCE := [58.0, 78.0, 100.0, 124.0, 129.0]
const STAND_DISTANCE := [99.0, 153.0, 205.0, 250.0, 262.0]
const GRASS_DISTANCE := [9.0, 11.0, 14.0, 18.0, 19.0]
const ROCK_RANGE := [92.0, 116.0, 139.0, 139.0, 147.0]
const CORRIDOR_BEGIN := Vector2(0, 14)
const CORRIDOR_END := Vector2(69, 0)
const FJORD := Vector2(-0.548, -0.836)

class Batch:
	var poses: Array[Transform3D] = []
	var tints := PackedColorArray()
	func add(pose: Transform3D, tint: Color) -> void:
		poses.append(pose)
		tints.append(tint)

class Patch:
	var node: Node3D
	var trees: Array[Transform3D] = []
	var feet: Array[Transform3D] = []
	var species := PackedColorArray()
	var levels := PackedByteArray()
	var crowns: Array[MultiMeshInstance3D] = []
	var boulders: Array[Transform3D] = []
	var brush: Array[Contacts.Obstacle] = []
	var ornaments: Array[Cinema.Bed] = []
	var rock_profiles: Array[PackedVector3Array] = []
	var rock_skews := PackedVector2Array()
	var blades: MultiMeshInstance3D
	var count := 0

var sampler: PlanetSampler
var planet: PlanetDefinition
var patches: Dictionary[Vector4i, Patch] = {}
var near_tree: ArrayMesh
var far_tree: ArrayMesh
var grass_mesh: ArrayMesh
var rock_mesh: ArrayMesh
var material: ShaderMaterial
var rock_material: ShaderMaterial
var collision_pool: Array[StaticBody3D] = []
var collision_clock := 0.0
var _brush_pool: Array[StaticBody3D] = []
var _collision_origin := Vector3.INF
var _solids: Dictionary[Vector3,ConvexPolygonShape3D] = {}
var instance_count := 0
var max_build_ms := 0.0
var _preset := 2
var _cinema: Cinema
var _crowns: Array[ArrayMesh] = []
var _shrub: ArrayMesh
var _roots: ArrayMesh
var _copse: ArrayMesh
var _tuft: ArrayMesh
var _fracture: ArrayMesh
var _spall: ArrayMesh
var _pebble: ArrayMesh
var _fern: ArrayMesh
var _daisy: ArrayMesh
var _lupine: ArrayMesh
var _oat: ArrayMesh
var _agave: ArrayMesh
var _flowering: ArrayMesh
var _sorrel: ArrayMesh
var _deadfall: ArrayMesh
var _field := FastNoiseLite.new()
var _site: Vector3
var _to_site: Basis
var _last_cells := [Vector4i(-1, 0, 0, 0), Vector4i(-1, 0, 0, 1), Vector4i(-1, 0, 0, 2)]
var _pending := [[], [], []]
var _lod_origin := Vector3.INF
var _surface_origin := Vector3.INF
var _cover_active := false

func setup(definition: PlanetDefinition) -> void:
	planet = definition
	sampler = PlanetSampler.new(planet)
	_preset = clampi(int(Game.settings.preset), 0, 4)
	_site = planet.survey_direction.normalized()
	_to_site = _aligned(_site).transposed()
	_field.seed = planet.vegetation_seed
	_field.frequency = 0.138
	_field.fractal_octaves = 2
	var texture := NoiseTexture2D.new()
	texture.width = 256
	texture.height = 256
	texture.seamless = true
	texture.generate_mipmaps = true
	var noise := FastNoiseLite.new()
	noise.seed = planet.vegetation_seed
	noise.frequency = 0.13
	noise.fractal_octaves = 5
	texture.noise = noise
	material = ShaderMaterial.new()
	material.shader = preload("res://shaders/explore/vegetation.gdshader")
	material.set_shader_parameter("foliage_noise", texture)
	material.set_shader_parameter("bark_relief", preload("res://assets/textures/explore/bark_relief.png"))
	material.set_shader_parameter("planet_radius", planet.radius)
	material.set_shader_parameter("grove_range", GROVE_CELL * GROVE_RADIUS[_preset])
	material.set_shader_parameter("sprays", preload("res://assets/textures/explore/leaf_sprays.png"))
	material.set_shader_parameter("cover_range", COVER_CELL * GROUND_RADIUS[_preset])
	material.set_shader_parameter("forest_range", CELL * FOREST_RADIUS[_preset])
	rock_material = ShaderMaterial.new()
	rock_material.shader = preload("res://shaders/explore/outcrop.gdshader")
	rock_material.set_shader_parameter("stone_grain", texture)
	rock_material.set_shader_parameter("cliff_albedo", preload("res://assets/textures/explore/cliff_side_diff_1k.jpg"))
	rock_material.set_shader_parameter("cliff_normal", preload("res://assets/textures/explore/cliff_side_nor_gl_1k.jpg"))
	rock_material.set_shader_parameter("geology", 2 if planet.is_moon else (1 if planet.id == "vesper" else 0))
	rock_material.set_shader_parameter("quality", _preset)
	rock_material.set_shader_parameter("rock_range", ROCK_RANGE[_preset])
	var flora := Flora.new()
	_pebble = flora.stone(false)
	if planet.is_moon or planet.id == "vesper":
		rock_mesh = Outcrop.sculpt(Outcrop.BASALT if planet.is_moon else Outcrop.LEDGE)
		_fracture = Outcrop.sculpt(Outcrop.BRECCIA if planet.is_moon else Outcrop.BUTTE)
		_spall = Outcrop.sculpt(Outcrop.SPALL)
	else:
		rock_mesh = flora.stone(true)
		var field := Understory.new()
		material.set_shader_parameter("meadow_sprays", preload("res://assets/textures/explore/meadow_sprays.png"))
		grass_mesh = field.tussock(true)
		_tuft = field.tussock(false)
		_sorrel = field.sorrel()
		_deadfall = field.deadfall()
		near_tree = flora.spruce(true)
		far_tree = flora.horizon()
		_crowns = [near_tree, flora.aspen(true), flora.spruce(false), flora.aspen(false), flora.stand(true), flora.stand(false), far_tree]
		_shrub = flora.shrub()
		_roots = flora.roots()
		_copse = flora.copse()
		_fern = flora.fern()
		_daisy = flora.wildflowers(false)
		_lupine = flora.wildflowers(true)
		_oat = flora.oat()
	if not planet.is_moon:
		_agave = flora.agave()
		if planet.id == "vesper":
			grass_mesh = flora.grass(true)
			_tuft = flora.grass(false)
			_flowering = flora.agave(true)
	if _preset == 4 and not planet.is_moon: _prepare_close_plants()
	Contacts.allocate(self,collision_pool,16)
	if not planet.is_moon: Contacts.allocate(self,_brush_pool,8)

func _prepare_close_plants() -> void:
	const Species := Cinema.Species
	_cinema = Cinema.new(self,material)
	var blade := Species.DRY if planet.id == "vesper" else Species.GRASS
	_cinema.register(grass_mesh,blade)
	_cinema.species_by_mesh[_tuft] = blade
	_cinema.register(_agave,Species.AGAVE)
	_cinema.register(_flowering,Species.AGAVE_BLOOM)
	if planet.id == "vesper": return
	_cinema.register(_fern,Species.FERN)
	_cinema.register(_daisy,Species.DAISY)
	_cinema.register(_lupine,Species.LUPINE)
	_cinema.register(_oat,Species.OAT)
	_cinema.register(_sorrel,Species.SORREL)
	_cinema.register(_deadfall,Species.LOG)
	_cinema.register(_shrub,Species.SHRUB)
	_cinema.register(_roots,Species.ROOT,false)
	_cinema.register(near_tree,Species.SPRUCE,false)
	_cinema.register(_crowns[1],Species.ASPEN,false)

func _close_plants(focus: Vector3, clearance: float, dt: float) -> void:
	if clearance > 44.:
		_cinema.retire()
		return
	var camera := get_viewport().get_camera_3d()
	var eye := focus
	if camera:
		var candidate := camera.global_position-global_position
		if candidate.distance_squared_to(focus) < 52.*52.: eye = candidate
	_cinema.refresh(patches,eye,dt)

func _aligned(up: Vector3) -> Basis:
	var tangent := Vector3.FORWARD if absf(up.z) < 0.999 else Vector3.RIGHT
	return Basis.looking_at(tangent.slide(up).normalized(), up)

func update_stream(focus: Vector3, dt: float) -> void:
	if focus.is_zero_approx(): return
	var direction := focus.normalized()
	var altitude := focus.length() - planet.radius
	var clearance := altitude - sampler.height(direction) if altitude < planet.terrain_amplitude + 1800 else altitude
	visible = clearance < 1800.0
	if not visible:
		for body in collision_pool: body.collision_layer = 0
		for body in _brush_pool: body.collision_layer = 0
		_solids.clear()
		if _cinema: _cinema.retire()
		collision_clock = 0.
		return
	if global_position != _surface_origin:
		_surface_origin = global_position
		material.set_shader_parameter("planet_center", _surface_origin)
	var uv := _cube_uv(direction)
	# Airless and desert worlds need the geology ring only.
	var radius: int = 4 if planet.is_moon or planet.id == "vesper" else FOREST_RADIUS[_preset]
	_schedule(uv, 0, radius)
	if not planet.is_moon and planet.id != "vesper":
		_schedule(uv, 2, GROVE_RADIUS[_preset])
	if clearance < 70.0:
		_schedule(uv, 1, GROUND_RADIUS[_preset])
		_cover_active = true
	elif _cover_active:
		_schedule(uv, 1, 0)
		_cover_active = false
	# Prioritize the first steps and nearby collision. Refresh existing LODs only
	# when the eye has moved a useful distance, never every frame while idle.
	if focus.distance_squared_to(_lod_origin) > 16.0:
		_lod_origin = focus
		for patch: Patch in patches.values():
			var distance := patch.node.position.distance_to(focus)
			if not patch.trees.is_empty() and (distance < STAND_DISTANCE[_preset] * 1.14 + CELL or patch.levels.has(0) or patch.levels.has(1) or patch.levels.has(2)):
				_update_crowns(patch, focus)
			if patch.blades != null:
				var lod := grass_mesh if distance < GRASS_DISTANCE[_preset] else _tuft
				if patch.blades.multimesh.mesh != lod:
					patch.blades.multimesh.mesh = lod
					var shadows := lod == grass_mesh and _preset >= 2
					patch.blades.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var started := Time.get_ticks_usec()
	if not _pending[0].is_empty() and (_pending[1].is_empty() or _pending[0].back().w < 4):
		_build_patch(_pending[0].pop_back(), 0, focus)
	elif not _pending[1].is_empty():
		_build_patch(_pending[1].pop_back(), 1, focus)
	# Give the coarse forest its own budget. A far shore can be populated
	# while the denser interactive forest is still streaming in.
	if not _pending[2].is_empty() and Time.get_ticks_usec() - started < 2500:
		_build_patch(_pending[2].pop_back(), 2, focus)
	if _cinema: _close_plants(focus,clearance,dt)
	max_build_ms = maxf(max_build_ms, (Time.get_ticks_usec() - started) / 1000.0)
	collision_clock -= dt
	if collision_clock <= 0.0 or focus.distance_squared_to(_collision_origin) > 16.:
		collision_clock = 0.2
		_update_collision(focus, clearance)

## Queue a sorted ring only on an actual cell change. Keys belong to the
## dominant cube face even across seams, preventing duplicate trunks there.
func _schedule(uv: Vector3, layer: int, radius: int) -> void:
	var size: float = CELL_SIZES[layer]
	var divisions := maxi(1, roundi(2.0 * planet.radius / size))
	var current := _cell(uv, divisions, layer)
	if current == _last_cells[layer] and radius: return
	_last_cells[layer] = current if radius else Vector4i(-1, 0, 0, layer)
	var wanted := {}
	var queue: Array = _pending[layer]
	queue.clear()
	if radius:
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				var r2 := x * x + y * y
				if r2 > (radius + 1) * (radius + 1): continue
				var key := current + Vector4i(0, x, y, 0)
				if key.y < 0 or key.z < 0 or key.y >= divisions or key.z >= divisions:
					var d := _direction(key, 0.5, 0.5, 2.0 / divisions)
					key = _cell(_cube_uv(d), divisions, layer)
				if wanted.has(key): continue
				wanted[key] = true
				if not patches.has(key):
					key.w = r2
					queue.append(key)
	for key: Vector4i in patches.keys():
		if key.w != layer or wanted.has(key): continue
		instance_count -= patches[key].count
		patches[key].node.queue_free()
		patches.erase(key)
	queue.sort_custom(func(a: Vector4i, b: Vector4i): return a.w > b.w)

func _cell(uv: Vector3, divisions: int, layer: int) -> Vector4i:
	return Vector4i(int(uv.x), clampi(floori((uv.y + 1) * 0.5 * divisions), 0, divisions - 1),
		clampi(floori((uv.z + 1) * 0.5 * divisions), 0, divisions - 1), layer)

func _direction(key: Vector4i, x: float, y: float, step: float) -> Vector3:
	return PlanetSampler.cube_direction(key.x, (key.y + x) * step - 1.0, (key.z + y) * step - 1.0)

func _build_patch(key: Vector4i, layer: int, focus: Vector3) -> void:
	key.w = layer
	var size: float = CELL_SIZES[layer]
	var step := 2.0 / maxi(1, roundi(2.0 * planet.radius / size))
	var random := RandomNumberGenerator.new()
	random.seed = planet.vegetation_seed + key.x * 193939 + key.y * 17713 + key.z * 37217 + layer * 612331
	var center := _direction(key, 0.5, 0.5, step)
	var patch := Patch.new()
	patch.node = Node3D.new()
	patch.node.position = center * (planet.radius + sampler.height(center))
	add_child(patch.node)
	if layer == 2:
		_build_groves(key, step, random, patch)
	elif layer == 1:
		_build_cover(key, step, random, patch, focus)
	elif planet.is_moon or planet.id == "vesper":
		_build_geology(key, step, random, patch)
	else:
		_build_canopy(key, step, random, patch, focus)
	patches[key] = patch
	if _cinema and layer < 2 and patch.node.position.distance_squared_to(focus) < (6400. if layer == 0 else 484.):
		_cinema.dirty = true
	instance_count += patch.count
	if layer == 0 and patch.node.position.distance_to(focus) < CELL:
		collision_clock = 0.0

func _local(direction: Vector3) -> Vector2:
	var offset := _to_site * ((direction - _site) * planet.radius)
	return Vector2(offset.x, offset.z)

func _trail_distance(p: Vector2) -> float:
	if planet.id!="elysian": return INF
	var z := p.dot(FJORD)
	if z<19. or z>141.: return INF
	return absf(-p.cross(FJORD)-PlanetSampler.cove_path(z))

func _kept_clear(p: Vector2) -> bool:
	# Leave the landing gear, rear access, landing camera and direct walk to
	# the signal unobstructed. A wedge of open low plants frames the inlet.
	if p.length_squared() > 200.0 * 200.0: return false
	if p.length_squared() < 12.0 * 12.0: return true
	if _trail_distance(p)<2.5: return true
	# The approach leaves the aft ramp to port and turns around the wing.
	if planet.id=="elysian" and (absf(p.x+14.)<2.1 and absf(p.y-2.)<16.7 or absf(p.y-16.)<2.1 and p.x> -15. and p.x<1.): return true
	if p.y > 0 and p.y < 32.0 and absf(p.x) < 4.5: return true
	if p.y < 0 and p.y > -33.0 and absf(p.x) < 4.0: return true
	return Geometry2D.get_closest_point_to_segment(p, CORRIDOR_BEGIN, CORRIDOR_END).distance_squared_to(p) < 16.

func _reserved(p: Vector2) -> bool:
	if p.length_squared() > 200.0 * 200.0: return false
	if _kept_clear(p): return true
	var along := p.dot(FJORD)
	return along > 0 and absf(p.cross(FJORD)) < 3.2 + along * 0.38

func _build_groves(key: Vector4i, step: float, random: RandomNumberGenerator, patch: Patch) -> void:
	# Select an irregular stand using the local climate and slope. Ground
	# each tree separately to keep the waterline and cliff edges feathered.
	const ROWS := 14
	var group := Batch.new()
	var spacing := GROVE_CELL / ROWS
	var last := PackedFloat32Array()
	last.resize(ROWS)
	var center := patch.node.position
	for j in ROWS:
		var left := 0.0
		for i in ROWS:
			var x := (i + random.randf_range(.15, .85)) / ROWS
			var y := (j + random.randf_range(.15, .85)) / ROWS
			var d := _direction(key, x, y, step)
			var h := sampler.height(d)
			var grade := Vector2(h-left if i else 0., h-last[i] if j else 0.).length() / spacing
			left = h
			last[i] = h
			var altitude := h - planet.ocean_level
			if altitude <= 5.0 or altitude > 650.0 or grade > 1.15: continue
			if sampler.biome(d, h) not in ["Temperate forest", "Coast"]: continue
			var point := d * (planet.radius+h)
			var humid := _field.get_noise_3dv(point * .042)
			var grove := _field.get_noise_3dv(point * .128)
			var foliage := .34 + .68*smoothstep(-.46, .21, humid*.74 + grove)
			foliage *= smoothstep(4.0, 24.0, altitude) * (1.-smoothstep(382., 652., altitude))
			foliage *= 1.0 - smoothstep(.47, 1.15, grade)
			if random.randf() > foliage: continue
			var broadleaf := clampf(.32+humid*.57,.07,.63)
			var axes := _aligned(d)
			var warmth := smoothstep(.16,.68,grove+humid*.28)
			var amount := random.randi_range(5,11)
			var angle := random.randf()*TAU
			for member in amount:
				var radial := spacing*.66*sqrt((member+.17)/amount)
				var heading := angle + member*2.39996323
				var offset := (axes.x*cos(heading)+axes.z*sin(heading))*radial
				var axis := (point+offset).normalized()
				var ground := sampler.height(axis)
				if ground-planet.ocean_level < 3.8 or absf(ground-h) > 2.4+radial*.875: continue
				var base := axis*(planet.radius+ground)
				var size := random.randf_range(.66,1.52)*(.74+foliage*.39)
				var width := size*random.randf_range(.84,1.39)
				var pose := axes.scaled_local(Vector3(width,size,width))
				var tint := Color(.69,.91,1.08).lerp(Color(1.31,1.02,.71),random.randf())
				var deciduous := random.randf() < broadleaf
				if deciduous: tint = tint.lerp(Color(2.26,.69,.43),warmth)
				tint *= random.randf_range(.66,1.17)
				tint.a = 2.0 if deciduous else 1.0
				group.add(Transform3D(pose,base-center),tint)
	patch.count = group.poses.size()
	_add_batch(patch, _copse, group, material, 0., false)

# Outcrops occupy the existing canopy cells on airless and arid worlds.
# A common rock spine sets the bedding direction of adjacent blocks. Fallen
# chips lie downslope, each sampled on the actual terrain below its centre.
func _build_geology(key: Vector4i, step: float, random: RandomNumberGenerator, patch: Patch) -> void:
	var shelves := Batch.new()
	var stacks := Batch.new()
	var rubble := Batch.new()
	var moon := planet.is_moon
	const ROWS := 11
	for j in ROWS:
		for i in ROWS:
			var d := _direction(key,(i+random.randf())/ROWS,(j+random.randf())/ROWS,step)
			var site := _local(d)
			if _kept_clear(site): continue
			var sample_point := d*planet.radius
			var vein := _field.get_noise_3dv(sample_point*.161)
			var fold := _field.get_noise_3dv(sample_point*.047)
			var beds := smoothstep(-.43,.44,vein+fold*.54)
			if random.randf() > .076+.441*beds: continue
			var h := sampler.height(d)
			if not moon and h < planet.ocean_level-.3: continue
			var point := d*(planet.radius+h)
			var axis := sampler.surface_normal(d,1.8)
			if axis.dot(d) < .711: continue
			var pitch := fold*4.85+vein*.78+random.randf_range(-.35,.35)
			var plane := _aligned(axis).rotated(axis,pitch)
			var broken := random.randf() < .32+fold*.29
			var span := .39+pow(random.randf(),1.72)*(2.18 if moon else 2.71)
			var thickness := span*random.randf_range(.27,.64)
			var depth := span*random.randf_range(.56,.94)
			if broken:
				span *= .79
				thickness *= 1.48 if moon else 2.01
			# Keep a low bank towards open water without carving an empty wedge
			# out of the scatter. The moon continues uninterrupted to its basin.
			if not moon and site.dot(FJORD) > 0. and absf(site.cross(FJORD)) < 3.2+site.dot(FJORD)*.38:
				thickness *= .37
			var size := Vector3(span,thickness,depth)
			var tone := _stratum(vein,random)
			if not broken and span < 1.04:
				_place_rock(patch,rubble,point,plane,size,tone,_spall)
			else:
				_place_rock(patch, stacks if broken else shelves,point,plane,size,tone,_fracture if broken else rock_mesh)
			var downhill := -d.slide(axis)
			if downhill.length_squared() < .0004: downhill = plane.z
			else: downhill = downhill.normalized()
			var count := random.randi_range(1,5)+roundi(span*.79)
			for k in count:
				var fall := plane.x*random.randf_range(-1.,1.)+plane.z*random.randf_range(-1.,1.)
				fall = (fall+downhill*.36).normalized()
				var radius := span*random.randf_range(.85,1.56)+random.randf_range(.21,.89)
				var offset := (point+fall*radius).normalized()
				if _kept_clear(_local(offset)): continue
				var ground := sampler.height(offset)
				if not moon and ground < planet.ocean_level-.44: continue
				var base := offset*(planet.radius+ground)
				if absf((base-point).dot(axis)) > .57: continue
				var fragment := clampf(span*random.randf_range(.077,.25),.11,.66)
				var piece := Vector3(fragment,fragment*random.randf_range(.38,.86),fragment*random.randf_range(.56,.97))
				var face := plane.rotated(axis,random.randf_range(-1.32,1.32))
				var chip := Color(tone*random.randf_range(.59,1.28),0.)
				if k == 0 and span > 1.25 and random.randf() < .60:
					# A paired slab has split away from the principal formation.
					piece = size*random.randf_range(.36,.66)
					piece.y = minf(piece.y,thickness*.57)
					face = plane.rotated(axis,random.randf_range(-.23,.23))
					_place_rock(patch,shelves,base,face,piece,chip,rock_mesh)
				else:
					_place_rock(patch,rubble,base,face,piece,chip,_spall)
	# Fine detached fans extend beyond the foot of the parent beds. An
	# independent sequence keeps major placements stable as the scree changes.
	var fall_rng := RandomNumberGenerator.new()
	fall_rng.seed = random.seed+9091
	for i in (38 if moon else 23):
		var d := _direction(key,fall_rng.randf(),fall_rng.randf(),step)
		var site := _local(d)
		if _kept_clear(site): continue
		var point := d*planet.radius
		var rock := _field.get_noise_3dv(point*.23)
		if rock < -.34: continue
		var axis := sampler.surface_normal(d,1.53)
		if axis.dot(d) < .78: continue
		var face := _aligned(axis).rotated(axis,rock*11.2)
		var tone := _stratum(rock,fall_rng)
		var size := fall_rng.randf_range(.47,1.34)
		for j in fall_rng.randi_range(2,5):
			var p := point+face.x*fall_rng.randf_range(-2.8,2.8)+face.z*fall_rng.randf_range(-1.,1.)
			var offset := p.normalized()
			if _kept_clear(_local(offset)): continue
			var h := sampler.height(offset)
			if not moon and h < planet.ocean_level-.3: continue
			var r := size*fall_rng.randf_range(.52,1.14)/(1.+j*.49)
			var dimensions := Vector3(r,minf(.42,r*fall_rng.randf_range(.31,.59)),r*.72)
			var angle := face.rotated(axis,fall_rng.randf_range(-1.51,1.51))
			_place_rock(patch,rubble,offset*(planet.radius+h),angle,dimensions,tone,_spall)
	patch.count = shelves.poses.size()+stacks.poses.size()+rubble.poses.size()
	# Individual rocks have receded before the cell vanishes, including
	# blocks on its nearest edge. Keep identical physical shapes on all tiers.
	var range_end: float = ROCK_RANGE[_preset] + CELL*.79
	_add_batch(patch, rock_mesh, shelves, rock_material, range_end, true)
	_add_batch(patch, _fracture, stacks, rock_material, range_end, true)
	_add_batch(patch, _spall, rubble, rock_material, range_end*.67, _preset >= 1)

func _place_rock(patch: Patch, group: Batch, point: Vector3, plane: Basis, size: Vector3, tint: Color, mesh: Mesh) -> void:
	var stone := Transform3D(plane.scaled_local(size),point-plane.y*(.074*size.y+.013))
	# Preserve step-high rubble, but give larger, detached ledges a solid face.
	if size.y > .316:
		patch.boulders.append(stone)
		patch.rock_profiles.append(mesh.get_meta(&"solid_profile"))
		# Match the cut through the bedding plane in outcrop.gdshader.
		var shear := Vector2(fposmod(tint.r*54.1,1.)-.5,fposmod(tint.b*93.6,1.)-.5)
		patch.rock_skews.append(shear*(.21 if planet.id == "vesper" else .41))
	stone.origin -= patch.node.position
	group.add(stone,tint)

func _stratum(vein: float, random: RandomNumberGenerator) -> Color:
	var amount := smoothstep(-.52,.62,vein+random.randf_range(-.38,.38))
	var tint: Color
	if planet.is_moon:
		tint = Color(.049,.052,.059).lerp(Color(.197,.192,.193),amount)
	else:
		tint = Color(.267,.092,.041).lerp(Color(.469,.243,.134),amount)
	return Color(tint*random.randf_range(.69,1.28),0.)

func _build_canopy(key: Vector4i, step: float, random: RandomNumberGenerator, patch: Patch, focus: Vector3) -> void:
	var rocks := Batch.new()
	var shrubs := Batch.new()
	var center := patch.node.position
	var rows := 15
	for j in rows:
		for i in rows:
			var x := (i + random.randf_range(0.08, 0.92)) / rows
			var y := (j + random.randf_range(0.08, 0.92)) / rows
			var d := _direction(key, x, y, step)
			var h := sampler.height(d)
			if not planet.is_moon and h < planet.ocean_level + 0.45: continue
			var biome := sampler.biome(d, h)
			var point := d * (planet.radius + h)
			var site := _local(d)
			if _reserved(site):
				# Low thickets fray the clearing edges. Keep the central
				# sightline from the ramp to open water unobstructed.
				var along := site.dot(FJORD)
				var margin := absf(site.cross(FJORD))
				if biome == "Temperate forest" and along > 21. and margin > 1.6 + along*.064 and _trail_distance(site)>2.38:
					var beds := _field.get_noise_3dv(point*.48)
					if beds > -.33:
						var extent := clampf(.64 + beds*.92,.28,1.31)
						var small := _aligned(d).rotated(d,beds*34.).scaled_local(Vector3(extent,extent*.72,extent))
						shrubs.add(Transform3D(small,point-center),Color(.96,1.08,.88,1.))
				continue
			var grove := _field.get_noise_3dv(point * 0.18)
			var olive := _field.get_noise_3dv(point * 0.046)
			var density := smoothstep(-0.41, 0.28, grove + olive * 0.46)
			var forest := biome in ["Temperate forest", "Coast"] and planet.id != "vesper"
			var chance := random.randf()
			var bank := smoothstep(4.2 + grove*2.7, 22.0 + grove*4.5, h-planet.ocean_level)
			if forest and chance < (0.079 + density * 0.797) * bank:
				# Reject cliff faces. Two one-sided heights reuse the surface sample.
				var basis := _aligned(d)
				var slope := Vector2(sampler.height((point + basis.x * 3.0).normalized()) - h,
					sampler.height((point + basis.z * 3.0).normalized()) - h) / 3.0
				if slope.length_squared() > 0.82: continue
				var deciduous := random.randf() < clampf(0.35 + olive * 0.63, 0.08, 0.78)
				var age := _field.get_noise_3dv(point * .39)
				var scale_factor := random.randf_range(.63, 1.41) * lerpf(.76, 1.15, density)
				scale_factor *= lerpf(.70,1.06,smoothstep(-.49,.22,age))
				var width := scale_factor * random.randf_range(.72, 1.27)
				var orientation := basis.rotated(d, random.randf() * TAU).scaled_local(Vector3(width, scale_factor, width))
				var tint := Color(0.67, 0.88, 1.14).lerp(Color(1.38, 1.1, 0.64), random.randf())
				if deciduous:
					var autumn := smoothstep(0.13, 0.53, grove + random.randf_range(-0.38, 0.28))
					tint = tint.lerp(Color(2.62, 0.71, 0.38), autumn)
				tint *= random.randf_range(0.76, 1.17)
				tint.a = 2.0 if deciduous else 1.0
				patch.trees.append(Transform3D(orientation, point - d * 0.11))
				patch.species.append(tint)
				# Root fans follow the local incline. The trunk and its cylinder
				# remain vertical even on the downhill side of the tree.
				var normal := (d - basis.x * slope.x - basis.z * slope.y).normalized()
				var extent := width * (.74 if deciduous else 1.)
				var foot := _aligned(normal).rotated(normal, age*42.1).scaled_local(Vector3.ONE*extent)
				patch.feet.append(Transform3D(foot,point-center))
				# A second, lower canopy softens the transition from meadow to
				# mature trees. Small shoots are nonblocking, like the bracken.
				if grove > -0.09:
					var root := point + basis.x * (sin(i * 4.6) * 2.1) + basis.z * (cos(j * 3.3) * 1.9)
					var axis := root.normalized()
					if _reserved(_local(axis)): continue
					var ground := axis * (planet.radius + sampler.height(axis))
					var size := 0.83 + (grove + 0.24) * 1.12
					var shrub_pose := Transform3D(basis.rotated(d, i * 0.75).scaled_local(Vector3.ONE * size), ground - center)
					shrubs.add(shrub_pose, Color(0.83, 1.0, 0.89, 1.0) if olive > -0.08 else Color(2.4, 0.70, 0.49, 1.0))
			elif chance > (0.945 if forest else 0.71):
				var scale_factor := random.randf_range(0.37, 1.8) * (1.0 if forest else 1.55)
				var vertical := scale_factor * random.randf_range(0.38, 0.89)
				if biome == "Desert" and grove > 0.24: vertical *= 2.6
				var scale_vec := Vector3(scale_factor, vertical, scale_factor * random.randf_range(0.65, 1.15))
				var normal := sampler.surface_normal(d)
				var plane := _aligned(normal).rotated(normal,random.randf()*TAU)
				_place_rock(patch,rocks,point,plane,scale_vec,_stone_tint(biome,random),rock_mesh)
	patch.count = patch.trees.size() + rocks.poses.size() + shrubs.poses.size()
	if not patch.trees.is_empty(): _update_crowns(patch, focus)
	_add_batch(patch, rock_mesh, rocks, rock_material, ROCK_RANGE[_preset] + CELL*.79, true)
	_plant_cores(patch,shrubs,false)
	_add_batch(patch, _shrub, shrubs, material, 139.0, _preset >= 2)

func _stone_tint(biome: String, random: RandomNumberGenerator) -> Color:
	var tint := Color(0.27, 0.25, 0.23)
	var moss := 0.0
	match biome:
		"Temperate forest": moss = random.randf_range(0.09, 0.96)
		"Polar ice", "Alpine snow": tint = Color(0.59, 0.76, 0.85)
		"Desert": tint = Color(0.46, 0.194, 0.085)
		"Lunar highlands": tint = Color(0.26, 0.27, 0.30)
	if planet.id == "vesper": tint = Color(0.47, 0.182, 0.076)
	return Color(tint * random.randf_range(0.65, 1.24), moss)

func _update_crowns(patch: Patch, focus: Vector3) -> void:
	var fresh := patch.levels.size() != patch.trees.size()
	if fresh:
		patch.levels.resize(patch.trees.size())
		patch.crowns.resize(8)
	var dirty := 255 if fresh else 0
	for i in patch.trees.size():
		var pose := patch.trees[i]
		var tint := patch.species[i]
		var species := int(tint.a - 1.0)
		# Larger trees hold their detail a little longer. Staggering the
		# thresholds avoids swapping a whole row of trees on the same step.
		var size := clampf(.80 + .207 * pose.basis.y.length(), .88, 1.14)
		var distance := pose.origin.distance_to(focus) / size
		var level := 3
		if distance < HERO_DISTANCE[_preset]: level = 0
		elif distance < MID_DISTANCE[_preset]: level = 1
		elif distance < STAND_DISTANCE[_preset]: level = 2
		var old := int(patch.levels[i])
		if old == level: continue
		patch.levels[i] = level
		dirty |= (1 << mini(6,old*2+species)) | (1 << mini(6,level*2+species))
		if level == 0 or old == 0: dirty |= 128
	if not dirty: return
	var batches: Array[Batch] = [Batch.new(), Batch.new(), Batch.new(), Batch.new(), Batch.new(), Batch.new(), Batch.new(), Batch.new()]
	for i in patch.trees.size():
		var tint := patch.species[i]
		var group := mini(6,int(patch.levels[i])*2 + int(tint.a-1.0))
		if dirty & (1 << group):
			var pose := patch.trees[i]
			pose.origin -= patch.node.position
			batches[group].add(pose,tint)
		if dirty & 128 and patch.levels[i] == 0:
			batches[7].add(patch.feet[i],Color(.92,1.,.86,.0))
	for i in batches.size():
		if not (dirty & (1 << i)): continue
		var branch := patch.crowns[i]
		var group := batches[i]
		if not branch:
			var mesh := _roots if i == 7 else _crowns[i]
			var shadows := i < 4 or (i == 7 and _preset >= 2)
			patch.crowns[i] = _add_batch(patch, mesh, group, material, 0., shadows)
		elif group.poses.is_empty():
			branch.visible = false
		else:
			# Preserve the node and grow its allocation only when necessary.
			branch.visible = true
			var multi := branch.multimesh
			var count := group.poses.size()
			if multi.instance_count < count:
				multi.visible_instance_count = -1
				multi.instance_count = count + 4
			multi.visible_instance_count = count
			for j in count:
				multi.set_instance_transform(j,group.poses[j])
				multi.set_instance_custom_data(j,group.tints[j])

# Talus and fine grains follow the same bilinear slope as the grass. Their
# footprints vary from a few isolated pebbles to fans of shattered chips.
func _scree(batch: Batch, random: RandomNumberGenerator, a: Vector3, east: Vector3,
		north: Vector3, warp: Vector3, basis: Basis, bed: float, richness: float) -> void:
	var density := smoothstep(-.46,.39,bed+richness*.61)
	if random.randf() > .237+.737*density: return
	var tone := _stratum(bed,random)
	var source := Vector2(random.randf_range(.15,.85),random.randf_range(.15,.85))
	var fragment := random.randf_range(.065,.19) * (.63+.63*density)
	var count := random.randi_range(2,5)+roundi(6.*density)
	for k in count:
		var scatter := Vector2.from_angle(k*2.39+random.randf())*pow(random.randf(),1.42)
		var uv := source + scatter * Vector2(.42,.29)
		var p := a+east*uv.x+north*uv.y+warp*uv.x*uv.y
		var span := fragment*random.randf_range(.38,1.08)*(1.-.72*scatter.length())
		var size := Vector3(span,span*random.randf_range(.31,.82),span*random.randf_range(.46,.93))
		var yaw := basis.rotated(basis.y,random.randf_range(-1.,1.))
		var pose := Transform3D(yaw.scaled_local(size),p-basis.y*.006)
		batch.add(pose,Color(tone*random.randf_range(.64,1.25),0.))

func _intersects_woodland(forest: Patch, center: Vector3, axis: Vector3, extent: float) -> bool:
	# The canopy grid streams one full ring before the ground layer. Reject
	# contact with standing boles and rocks along the length of the log.
	for trunk in forest.trees:
		var offset := trunk.origin - center
		if offset.length_squared() > 12.: continue
		var point := axis * clampf(offset.dot(axis),-extent,extent)
		var radius := .237 + trunk.basis.x.length()*.42
		if point.distance_squared_to(offset) < radius*radius: return true
	for stone in forest.boulders:
		var offset := stone.origin - center
		if offset.length_squared() > 25.: continue
		var point := axis * clampf(offset.dot(axis),-extent,extent)
		var radius := .21 + maxf(stone.basis.x.length(),stone.basis.z.length())
		if point.distance_squared_to(offset) < radius*radius: return true
	return false

func _deadfall_patch(key: Vector4i, step: float, random: RandomNumberGenerator, patch: Patch, group: Batch) -> void:
	# Keep the entire length clear of landing and walking lanes. Test the
	# sampled plane at both ends so the wood never bridges a hollow.
	if random.randf() > .64: return
	var up := _direction(key,random.randf_range(.23,.77),random.randf_range(.23,.77),step)
	var h := sampler.height(up)
	if sampler.biome(up,h) != "Temperate forest": return
	var normal := sampler.surface_normal(up,1.31)
	if normal.dot(up) < .94: return
	var center := up*(planet.radius+h)
	var plane := _aligned(normal).rotated(normal,random.randf()*TAU)
	var size := random.randf_range(.71,1.29)
	var divisions := maxi(1, roundi(2.*planet.radius/CELL))
	var previous: Patch
	for offset: float in [-1.57,-.77,0.,.77,1.57]:
		var p := center+plane.x*(offset*size)
		var d := p.normalized()
		if _reserved(_local(d)): return
		if absf(p.length()-planet.radius-sampler.height(d)) > .087: return
		var forest: Patch = patches.get(_cell(_cube_uv(d),divisions,0))
		if forest == null: return
		if forest != previous and _intersects_woodland(forest,center,plane.x,1.51*size): return
		previous = forest
	var pose := Transform3D(plane.scaled_local(Vector3(size,.95,1.)),center-patch.node.position)
	group.add(pose,Color(.91,1.04,.83,-2.))

func _thin_beside_log(fallen: Transform3D, group: Batch) -> void:
	# Plant roots can tuck beneath the bark at the fringe. Tall stems cannot
	# emerge through the trunk. Remove these after sampling to keep all later
	# random choices, including the rest of the flower patch, unchanged.
	for i in range(group.poses.size()-1,-1,-1):
		var p := fallen * group.poses[i].origin
		if absf(p.x) < 1.59 and absf(p.z) < .57:
			group.poses.remove_at(i)
			group.tints.remove_at(i)

func _root_beds(center: Vector3) -> PackedVector4Array:
	# A ten-metre bed normally lies inside one of the larger canopy patches.
	# Sample the adjacent cells too when close enough to straddle their edge.
	var collars := PackedVector4Array()
	if not _roots: return collars
	var divisions := maxi(1, roundi(2.*planet.radius/CELL))
	var plane := _aligned(center.normalized())
	var visited := {}
	for i: int in [-1,1]:
		for j: int in [-1,1]:
			var corner := center + (plane.x*i+plane.z*j)*10.
			var key := _cell(_cube_uv(corner.normalized()),divisions,0)
			if visited.has(key): continue
			visited[key] = true
			var forest: Patch = patches.get(key)
			if not forest: continue
			for trunk in forest.trees:
				var p := trunk.origin - center
				if p.length_squared() < 116.:
					collars.append(Vector4(p.x,p.y,p.z,clampf(trunk.basis.x.length(),.74,1.53)))
	return collars

func _thin_at_roots(collars: PackedVector4Array, group: Batch, reach := 1.25) -> void:
	for i in range(group.poses.size()-1,-1,-1):
		var p := group.poses[i].origin
		for foot in collars:
			if p.distance_squared_to(Vector3(foot.x,foot.y,foot.z)) < foot.w*foot.w*reach*reach:
				group.poses.remove_at(i)
				group.tints.remove_at(i)
				break

func _plant_cores(patch: Patch, group: Batch, succulent: bool) -> void:
	# Only the compact woody heart is solid. Young offsets, soft shoots and
	# outlying leaves remain flexible underfoot.
	for relative in group.poses:
		var tall := relative.basis.y.length()
		if tall < (.82 if succulent else 1.14): continue
		var pose := relative
		pose.origin += patch.node.position
		if _reserved(_local(pose.origin.normalized())): continue
		var radius := clampf(relative.basis.x.length()*(.159 if succulent else .093),.096,.204)
		var height := clampf(tall*(.362 if succulent else .349),.302,.61)
		patch.brush.append(Contacts.Obstacle.new(pose,Contacts.Form.STEM,radius,height))

func _fallen_cores(patch: Patch, group: Batch) -> void:
	for relative in group.poses:
		var pose := relative
		pose.origin += patch.node.position
		var extent := pose.basis.x.length()*2.68
		patch.brush.append(Contacts.Obstacle.new(pose,Contacts.Form.FALLEN,.126,extent))

func _build_cover(key: Vector4i, step: float, random: RandomNumberGenerator, patch: Patch, focus: Vector3) -> void:
	var center := patch.node.position
	var blades := Batch.new()
	var ferns := Batch.new()
	var daisies := Batch.new()
	var lupines := Batch.new()
	var oats := Batch.new()
	var sorrel := Batch.new()
	var deadfall := Batch.new()
	var field_rng := RandomNumberGenerator.new()
	field_rng.seed = random.seed+980173
	if _deadfall: _deadfall_patch(key,step,field_rng,patch,deadfall)
	var collars := _root_beds(center)
	var has_wood := not deadfall.poses.is_empty()
	var fallen := deadfall.poses[0].affine_inverse() if has_wood else Transform3D.IDENTITY
	var rosettes := Batch.new()
	var flowering_rosettes := Batch.new()
	var pebbles := Batch.new()
	# Interpolate roots on a local two-metre grid. Blades follow both plane
	# slopes, with a buried base for the small difference from terrain LOD.
	const GRID := 5
	var grid := PackedVector3Array()
	for y in GRID + 1:
		for x in GRID + 1:
			var d := _direction(key, float(x) / GRID, float(y) / GRID, step)
			grid.append(d * (planet.radius + sampler.height(d)) - center)
	for j in GRID:
		for i in GRID:
			var idx := j * (GRID + 1) + i
			var a := grid[idx]
			var east := grid[idx + 1] - a
			var north := grid[idx + GRID + 1] - a
			var warp := grid[idx + GRID + 2] - a - east - north
			var local := a + (east + north) * 0.5 + warp * 0.25
			var point := local + center
			var d := point.normalized()
			var h := point.length() - planet.radius
			if not planet.is_moon and h < planet.ocean_level + 0.65: continue
			var normal := (east + warp * 0.5).cross(north + warp * 0.5).normalized()
			if normal.dot(d) < 0: normal = -normal
			if normal.dot(d) < 0.63: continue
			var biome := sampler.biome(d, h)
			var arid := planet.id == "vesper" or biome == "Desert"
			var meadow := biome == "Temperate forest" and not arid
			var site := _local(d)
			var at_ship := site.length_squared() < 45.0
			var at_ramp := absf(site.x) < 1.7 and site.y > 0 and site.y < 14.0
			var richness := _field.get_noise_3dv(point)
			var bed := _field.get_noise_3dv(point * 0.45)
			var alignment := _aligned(normal)
			var basis := alignment.rotated(normal, random.randf() * TAU)
			if planet.is_moon or planet.id == "vesper":
				if not (at_ship or at_ramp): _scree(pebbles,random,a,east,north,warp,basis,bed,richness)
			elif not (at_ship or at_ramp) and random.randf() < (0.32 if meadow else 0.72):
				var rubble := random.randf_range(0.055, 0.23)
				var tint := _stone_tint(biome, random)
				for k in random.randi_range(2, 5):
					var size := rubble * random.randf_range(0.21, 1.0)
					var p := local + basis.x * random.randf_range(-0.4, 0.4) + basis.z * random.randf_range(-0.4, 0.4)
					pebbles.add(Transform3D(basis.scaled_local(Vector3(size, size * 0.57, size * 0.81)), p), tint)
			if planet.is_moon or biome in ["Polar ice", "Alpine snow", "Mountains"]: continue
			if not (at_ship or at_ramp):
				var size := random.randf_range(0.63, 1.38)
				var pose := Transform3D(basis.scaled_local(Vector3.ONE * size), local)
				var choice := random.randf()
				var accent := absf(site.x) < 5.2 and site.y > 9.0 and site.y < 17.5
				if arid and (richness > -.04 or accent) and choice < .16+.22*smoothstep(-.49,.47,bed):
					var root := local + basis.x*random.randf_range(-.47,.47)+basis.z*random.randf_range(-.47,.47)
					var offset := _to_site*(root-local)
					if absf(site.x+offset.x) < 2.17 and site.y+offset.z < 14.5 and site.y > 0.: continue
					var span := size*random.randf_range(.58,1.03)
					var spread := span*random.randf_range(.78,1.11)
					var axes := basis.scaled_local(Vector3(spread,span,spread))
					var shade := Color(.69,.94,1.23).lerp(Color(1.21,.89,.73),random.randf())
					var flowering := _flowering and random.randf() < (.32 if accent else .126)
					var flowers := flowering_rosettes if flowering else rosettes
					flowers.add(Transform3D(axes,root),Color(shade,0.))
					# Young offsets gather on just one side of a mature plant.
					if spread > .68 and random.randf() < .47:
						for k in random.randi_range(1,3):
							var spin := basis.rotated(normal,random.randf_range(-1.26,1.26))
							var base := root+spin.x*spread*random.randf_range(.55,1.2)
							var shoot := spin.scaled_local(Vector3.ONE*random.randf_range(.19,.42)*span)
							rosettes.add(Transform3D(shoot,base),Color(shade*1.12,0.))
				elif meadow and (accent or (bed > -0.02 and choice < 0.36)):
					if richness > 0.0 and not accent:
						var tips := smoothstep(-.27,.41,bed+richness*.37)
						var age := Color(.61,.97,1.01).lerp(Color(1.12,1.02,.743),tips)
						ferns.add(pose, Color(age,0.))
					elif random.randf() < 0.41:
						lupines.add(pose, Color(0.68, 0.67, 1.02, -1.0))
					else:
						var petals := Color(1.0, 0.53, 0.046, -1.0) if random.randf() < 0.54 else Color(1.0, 1.0, 1.0, -1.0)
						daisies.add(pose, petals)
				elif not arid and (bed < 0.17 and choice < 0.38):
					oats.add(pose, Color(1.12, 1.05, 0.92, 0.0))
			if meadow and not (at_ship or at_ramp):
				# This independent sequence preserves tree, flower and rock
				# placement when another layer is added to the meadow.
				var shade := smoothstep(-.49,.47,richness-bed*.74)
				var opening := field_rng.randf()
				var u := field_rng.randf_range(.09,.91)
				var v := field_rng.randf_range(.09,.91)
				var p := a+east*u+north*v+warp*u*v
				var offset := _to_site*(p-local)
				var xz := site+Vector2(offset.x,offset.z)
				if absf(xz.x) > 2.28 or xz.y < 0. or xz.y > 14.6:
					var spin := alignment.rotated(normal,field_rng.randf()*TAU)
					if opening < .09+.29*shade:
						var size := field_rng.randf_range(.61,1.29)
						var sprig := Transform3D(spin.scaled_local(Vector3.ONE*size),p)
						sorrel.add(sprig,Color(.86,1.,.79,-2.))
					elif opening > .83-.08*(1.-shade):
						var size := field_rng.randf_range(.79,1.187)
						var stalk := Transform3D(spin.scaled_local(Vector3.ONE*size),p)
						oats.add(stalk,Color(1.09,1.04,.93,.0))
			# Shade near a tree base inhibits tall grasses, revealing the
			# splayed roots and damp litter instead of blades through the bole.
			var bole := Vector3.ZERO
			var root_radius := 0.
			var nearest := 18.
			for foot in collars:
				var anchor := Vector3(foot.x,foot.y,foot.z)
				var d2 := anchor.distance_squared_to(local)
				if d2 < nearest:
					nearest = d2
					bole = anchor
					root_radius = foot.w
			var rows := 3 if _preset < 2 else 4
			var thinning := 0.94 + richness * 0.49 if meadow else (0.06 if arid else 0.37)
			var warm := clampf(.191+bed*.92-richness*.19,.0,.93) if meadow else 1.
			var tone := Color(.69, 1.00, .89).lerp(Color(1.38, .93, .69), warm)
			if meadow: tone = Color(.72,1.06,.92).lerp(Color(1.41,.94,.61),warm)
			if arid: tone = Color(1.7, 0.64, 0.55)
			for k in rows * rows:
				if random.randf() > thinning: continue
				var x := (k % rows + random.randf()) / rows
				var y := (k / rows + random.randf()) / rows
				var p := a + east * x + north * y + warp * x * y
				var offset := _to_site * (p - local)
				var root := site + Vector2(offset.x, offset.z)
				if absf(root.x) < 1.67 and root.y > 4.0 and root.y < 13.9: continue
				var size := random.randf_range(0.62, 1.28) * clampf(1.12 + richness * 0.73, 0.79, 1.39)
				if at_ship and not meadow: size *= 0.32
				if arid: size *= 0.72
				var yaw := alignment.rotated(normal, random.randf() * TAU)
				var width := size
				if meadow:
					width = clampf(size*1.16,.83,1.39)
					# Lower, wind-combed drifts expose flowers and root collars.
					var height_factor := smoothstep(-.381,.319,richness-bed*.425)
					size *= .649+.447*height_factor
					var margin := _trail_distance(root)
					if margin<2.3:
						var trampled := smoothstep(.34,1.93,margin+.41*richness)
						size *= .117+.883*trampled
						width *= .49+.51*trampled
					if root.length_squared() < 18.*18.:
						# Let the short turf beneath the struts grow into the meadow
						# over several metres, with a second low verge beside the ramp.
						var pad := smoothstep(3.92,8.48,root.length()+richness*.69)
						var verge := Vector2(root.x,root.y-clampf(root.y,5.,12.99))
						var lane := smoothstep(1.43,3.54,verge.length()+bed*.49)
						var opening := minf(pad,lane)
						width *= .449+.551*opening
						size *= .252+.748*opening
					if root_radius > 0.:
						var shade := smoothstep(.44,2.38,p.distance_to(bole)/root_radius)
						width *= .51+.49*shade
						size *= .142+.858*shade
					if has_wood:
						var foot := fallen*p
						foot.x -= clampf(foot.x,-1.37,1.37)
						var rim := smoothstep(.21,.89,foot.length())
						width *= .53+.47*rim
						size *= .164+.836*rim
				var pose := Transform3D(yaw.scaled_local(Vector3(width,size,width)),p)
				blades.add(pose, Color(tone * random.randf_range(0.76, 1.12), 0.0))
	if not collars.is_empty():
		for group: Batch in [daisies, lupines, oats]:
			_thin_at_roots(collars,group)
		_thin_at_roots(collars,ferns,.728)
		_thin_at_roots(collars,sorrel,.387)
	if has_wood:
		for group: Batch in [ferns, daisies, lupines, oats, sorrel]:
			_thin_beside_log(fallen,group)
	_fallen_cores(patch,deadfall)
	_plant_cores(patch,rosettes,true)
	_plant_cores(patch,flowering_rosettes,true)
	var range_end: float = COVER_CELL * GROUND_RADIUS[_preset] + COVER_CELL
	var flower_end := minf(32.0, range_end)
	var near: bool = center.distance_to(focus) < GRASS_DISTANCE[_preset]
	patch.blades = _add_batch(patch, grass_mesh if near else _tuft, blades, material, range_end, near and _preset >= 2)
	_add_batch(patch, _fern, ferns, material, flower_end, _preset >= 2)
	_add_batch(patch, _daisy, daisies, material, flower_end, false)
	_add_batch(patch, _lupine, lupines, material, flower_end, false)
	_add_batch(patch, _oat, oats, material, flower_end, false)
	_add_batch(patch, _sorrel, sorrel, material, 24., false)
	_add_batch(patch, _deadfall, deadfall, material, 26., _preset >= 1)
	_add_batch(patch, _agave, rosettes, material, flower_end, true)
	_add_batch(patch, _flowering, flowering_rosettes, material, flower_end, true)
	_add_batch(patch, _pebble, pebbles, rock_material, flower_end, _preset >= 2)
	for group: Batch in [blades, ferns, daisies, lupines, oats, sorrel, deadfall, rosettes, flowering_rosettes, pebbles]:
		patch.count += group.poses.size()

func _add_batch(patch: Patch, mesh: Mesh, group: Batch, mat: Material, end: float, shadows: bool) -> MultiMeshInstance3D:
	if group.poses.is_empty(): return null
	if _cinema: _cinema.record(mesh,group.poses,group.tints,patch.ornaments)
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = true
	multi.mesh = mesh
	multi.instance_count = group.poses.size()
	for i in group.poses.size():
		multi.set_instance_transform(i, group.poses[i])
		multi.set_instance_custom_data(i, group.tints[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = mat
	node.visibility_range_end = end
	node.visibility_range_end_margin = 2.0
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows and _preset >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	patch.node.add_child(node)
	return node

func _update_collision(focus: Vector3, clearance: float) -> void:
	_collision_origin = focus
	var nearby: Array[Contacts.Obstacle] = []
	var low: Array[Contacts.Obstacle] = []
	if clearance < 25.0:
		for patch: Patch in patches.values():
			if patch.node.position.distance_squared_to(focus) > 125.*125.: continue
			for i in patch.trees.size():
				var pose := patch.trees[i]
				if pose.origin.distance_squared_to(focus) > 24.*24.: continue
				var radius := .21 if patch.species[i].a > 1.5 else .29
				var trunk := Contacts.Obstacle.new(pose,Contacts.Form.BOLE,
					radius*pose.basis.x.length(),5.7*pose.basis.y.length())
				if trunk.in_reach(focus,16.): nearby.append(trunk)
			for i in patch.boulders.size():
				var pose := patch.boulders[i]
				if pose.origin.distance_squared_to(focus) > 25.*25.: continue
				var stone := Contacts.Obstacle.new(pose,Contacts.Form.STONE,0.,0.)
				if not stone.in_reach(focus,16.): continue
				stone.profile = patch.rock_profiles[i]
				stone.skew = patch.rock_skews[i]
				nearby.append(stone)
			for obstacle in patch.brush:
				if obstacle.pose.origin.distance_squared_to(focus) > 11.*11.: continue
				if obstacle.in_reach(focus,8.): low.append(obstacle)
	Contacts.reconcile(collision_pool,nearby,_solids,_rock_shape)
	if not _brush_pool.is_empty():
		Contacts.reconcile(_brush_pool,low,_solids,_rock_shape)

func _rock_shape(profile: PackedVector3Array, skew: Vector2, dimensions: Vector3) -> ConvexPolygonShape3D:
	var points := profile.duplicate()
	for i in points.size():
		var p := points[i]
		p.y += p.x*skew.x+p.z*skew.y
		points[i] = p*dimensions
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape

func _cube_uv(d: Vector3) -> Vector3:
	var a := d.abs()
	if a.x >= a.y and a.x >= a.z:
		return Vector3(0, -d.z / a.x, d.y / a.x) if d.x > 0 else Vector3(1, d.z / a.x, d.y / a.x)
	if a.y >= a.z:
		return Vector3(2, d.x / a.y, -d.z / a.y) if d.y > 0 else Vector3(3, d.x / a.y, d.z / a.y)
	return Vector3(4, d.x / a.z, d.y / a.z) if d.z > 0 else Vector3(5, -d.x / a.z, d.y / a.z)
