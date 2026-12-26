class_name AsteroidField
extends Node3D
## Colliders and visual detail share a spatial hash. Collision stays bound to
## the seeded asteroid, independent of observer, graphics preset and camera.
const PHYS_POOL := 26
const PHYS_RANGE := 700.0
const HASH_CELL := 700.0
const CHUNK_CELL := 2400.0
const SHAPES := 4
const BOUND := 1.1
const FAR := 9000.0
const ROCK := preload("res://shaders/asteroid.gdshader")
const RELIEF := preload("res://assets/models/belt_relief.res")

# Thresholds are apparent radii in pixels. Each pass has its own budget so
# even a cinematic close-up in a dense cluster has bounded geometry cost.
const GATES := [
	Vector4(23.,68.,181.,1.e6),Vector4(17.,46.,122.,280.),
	Vector4(13.,34.,92.,204.),Vector4(11.,26.,76.,163.),Vector4(8.,19.,57.,126.)]
const CAPACITY := [
	Vector4i(12,5,1,0),Vector4i(30,10,3,1),Vector4i(55,19,7,2),
	Vector4i(80,32,10,4),Vector4i(113,55,15,6)]
const UPDATE := .071
const LARGE := 12.

class Batch:
	var node: MultiMeshInstance3D
	var mesh: MultiMesh
	var center := Vector3.ZERO
	var ids := PackedInt32Array()

var player: Node3D
var _meshes: Array[Mesh] = []
var _mm_nodes: Array[MultiMeshInstance3D] = []
var _rocks: Array = []
var _grid := {}
var _phys: Array[AsteroidBody] = []
var _phys_timer := 0.0
var _materials: Array[ShaderMaterial] = []
var _sectors: Array[Batch] = []
var _detail: Array[Batch] = []
var _sector_id := PackedInt32Array()
var _slot := PackedInt32Array()
var _large := PackedInt32Array()
var _selected := {}
var _quality := 0
var _focus := Vector3.INF
var _magnification := 0.
var _thresholds := Vector4()
var _refresh := 0.
static var _aggregate: ImageTexture
static var _gradient: ImageTexture

func _ready() -> void:
	_meshes.assign(RELIEF.get_meta("levels"))
	if not _aggregate:
		_aggregate = ImageTexture.create_from_image(RELIEF.get_meta("aggregate") as Image)
		_gradient = ImageTexture.create_from_image(RELIEF.get_meta("gradient") as Image)
	for i in _meshes.size():
		var surface := ShaderMaterial.new()
		surface.shader = ROCK
		surface.set_shader_parameter("aggregate",_aggregate)
		surface.set_shader_parameter("slopes",_gradient)
		surface.set_shader_parameter("level",i)
		_materials.append(surface)
	_profile()
	Game.settings_changed.connect(_profile)
	set_process(false)
	for i in PHYS_POOL:
		var sb := AsteroidBody.new()
		sb.setup(self)
		var cs := CollisionShape3D.new()
		cs.shape = SphereShape3D.new()
		sb.add_child(cs)
		add_child(sb)
		sb.position = Vector3(0, -100000 - i * 200, 0)
		_phys.append(sb)

func _profile() -> void:
	_quality = clampi(int(Game.settings.preset),0,Game.CINEMA)
	_thresholds = GATES[_quality]
	for i in _materials.size():
		_materials[i].set_shader_parameter("quality",_quality)
		_materials[i].set_shader_parameter("gate",0. if i==0 else GATES[_quality][i-1])
	for tier in _detail.size():
		_shadows(_detail[tier].node,tier+1)
	_focus = Vector3.INF
	_refresh = 0.

func _shadows(node: MultiMeshInstance3D, tier: int) -> void:
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if tier>=2 and _quality>=2 \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## Belt: a thick ring of rocks around center in the XZ plane.
func populate_belt(center: Vector3, radius: float, tube: float, count: int, seed_v := 1) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	count = int(count * Game.preset().ast_density)
	for i in count:
		var a := rng.randf() * TAU
		var r := radius + rng.randfn(0.0, tube * 0.45)
		var y := rng.randfn(0.0, tube * 0.35)
		_push_rock(center + Vector3(cos(a) * r, y, sin(a) * r), rng)

## Cluster: gaussian blob of rocks.
func populate_cluster(center: Vector3, radius: float, count: int, seed_v := 2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	count = int(count * Game.preset().ast_density)
	for i in count:
		_push_rock(center + Vector3(rng.randfn(0, radius * 0.4), rng.randfn(0, radius * 0.3),
			rng.randfn(0, radius * 0.4)), rng)

func _push_rock(pos: Vector3, rng: RandomNumberGenerator) -> void:
	_rocks.append({
		"pos": pos, "scale": _rand_scale(rng), "variant": rng.randi() % SHAPES,
		"rot": Basis(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1),
			rng.randf_range(-1, 1)).normalized(), rng.randf() * TAU),
		# Mineral mix, brightness, profile blend and volatile content.
		"cd": Color(rng.randf(), rng.randf(), rng.randf(), rng.randf())})

func _rand_scale(rng: RandomNumberGenerator) -> float:
	# mostly small rocks, a few giants
	var t := rng.randf()
	if t > 0.985:
		return rng.randf_range(28.0, 60.0)
	if t > 0.9:
		return rng.randf_range(12.0, 26.0)
	return rng.randf_range(2.0, 10.0)

## Reserve authored approach lanes before commit, including each rock's radius.
func reserve_sphere(center: Vector3, radius: float) -> void:
	assert(_mm_nodes.is_empty(), "Reserve lanes before committing the asteroid field")
	_rocks = _rocks.filter(func(rock):
		return (rock.pos as Vector3).distance_to(center) > radius + float(rock.scale) * BOUND)

## Build compact sectors once. A nearby rock moves to a higher-detail batch
## by exchanging one slot with the tail of its sector, never by duplicating
## its collider, hiding a second copy in the vertex shader or rebuilding a cell.
func commit() -> void:
	for node in _mm_nodes:
		node.visible = false
		node.queue_free()
	_mm_nodes.clear()
	_grid.clear()
	_large.clear()
	_selected.clear()
	_sectors.clear()
	_detail.clear()
	_slot.resize(_rocks.size())
	_sector_id.resize(_rocks.size())
	_focus = Vector3.INF
	_refresh = 0.
	_phys_timer = 0.
	set_process(not _rocks.is_empty())
	if _rocks.is_empty(): return
	var groups := {}
	for i in _rocks.size():
		var p: Vector3 = _rocks[i].pos
		var cell := _hash_cell(p)
		if not _grid.has(cell): _grid[cell] = PackedInt32Array()
		_grid[cell].append(i)
		if _rocks[i].scale>=LARGE: _large.append(i)
		var key := Vector3i((p/CHUNK_CELL).floor())
		if not groups.has(key): groups[key] = PackedInt32Array()
		groups[key].append(i)
	for ids: PackedInt32Array in groups.values():
		var b := _batch(0,ids.size())
		for j in ids.size():
			_slot[ids[j]] = j
			_sector_id[ids[j]] = _sectors.size()
		_set_members(b,ids)
		_sectors.append(b)
	for tier in range(1,_meshes.size()):
		_detail.append(_batch(tier,CAPACITY[Game.CINEMA][tier-1]))

func _batch(tier: int, capacity: int) -> Batch:
	var b := Batch.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _meshes[tier]
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = _materials[tier]
	node.visibility_range_end = FAR if tier==0 else 0.
	node.visibility_range_end_margin = 500. if tier==0 else 0.
	node.visible = false
	_shadows(node,tier)
	add_child(node)
	_mm_nodes.append(node)
	b.mesh = mm
	b.node = node
	return b

func _write(b: Batch, slot: int, index: int) -> void:
	var rock: Dictionary = _rocks[index]
	var pose := Transform3D(rock.rot.scaled(Vector3.ONE*rock.scale),rock.pos-b.center)
	b.mesh.set_instance_transform(slot,pose)
	# Quarter intervals select an impact profile. The fractional part
	# preserves the individual mineral roll without changing the RNG stream.
	var cd: Color = rock.get("cd",Color(.5,.5,.5,.5))
	cd.r = (rock.variant+cd.r*.99999)*.25
	b.mesh.set_instance_custom_data(slot,cd)
	b.ids[slot] = index

func _set_members(b: Batch, ids: PackedInt32Array) -> void:
	b.ids = ids.duplicate()
	if ids.is_empty():
		b.mesh.visible_instance_count = 0
		b.node.visible = false
		return
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for index in ids:
		var rock: Dictionary = _rocks[index]
		var extents: Vector3 = Vector3.ONE*(rock.scale*BOUND)
		lo = lo.min(rock.pos-extents)
		hi = hi.max(rock.pos+extents)
	b.center = (lo+hi)*.5
	b.node.position = b.center
	for j in ids.size(): _write(b,j,ids[j])
	b.mesh.custom_aabb = AABB(lo-b.center,hi-lo)
	b.mesh.visible_instance_count = ids.size()
	b.node.visible = true

func _take_from_sector(index: int) -> void:
	var b := _sectors[_sector_id[index]]
	var slot := _slot[index]
	var tail := b.mesh.visible_instance_count-1
	if slot!=tail:
		var swap := b.ids[tail]
		_write(b,slot,swap)
		_slot[swap] = slot
	b.mesh.visible_instance_count = tail
	b.node.visible = tail>0
	_slot[index] = -1

func _return_to_sector(index: int) -> void:
	var b := _sectors[_sector_id[index]]
	var slot := b.mesh.visible_instance_count
	_write(b,slot,index)
	_slot[index] = slot
	b.mesh.visible_instance_count = slot+1
	b.node.visible = true

func _process(dt: float) -> void:
	_refresh -= dt
	if _refresh>0.: return
	_refresh = UPDATE
	var camera := get_viewport().get_camera_3d()
	if camera==null: return
	var pixels := clampf(get_viewport().get_visible_rect().size.y,480.,1440.)
	var magnification := absf(camera.get_camera_projection().y.y)*pixels*.5
	var focus := to_local(camera.global_position)
	if absf(magnification-_magnification)<.5 and focus.distance_squared_to(_focus)<1.:
		return
	_select(focus,magnification)

func _consider(index: int, eye: Vector3, pixels: float, gate: float, ranked: Array[Vector2]) -> void:
	var rock: Dictionary = _rocks[index]
	var d2 := (rock.pos as Vector3).distance_squared_to(eye)
	var extent: float = rock.scale*pixels
	if d2>FAR*FAR or d2*gate*gate>extent*extent: return
	var score := extent/sqrt(maxf(.001,d2))
	ranked.append(Vector2(score,index))

func _select(eye: Vector3, pixels: float) -> void:
	_focus = eye
	if absf(pixels-_magnification)>=.5:
		_magnification = pixels
		for surface in _materials:
			surface.set_shader_parameter("magnification",pixels)
	var gates: Vector4 = GATES[_quality]
	var quota: Vector4i = CAPACITY[_quality]
	var ranked: Array[Vector2] = []
	var cell := _hash_cell(eye)
	var gate := gates.x*.89
	# Most rocks never need inspection outside the same 27 cells used by
	# physics. A separate short list catches distant giants through a lens.
	var span := clampi(ceili(10.*pixels/(HASH_CELL*gate)),1,2)
	for x in range(-span,span+1):
		for y in range(-span,span+1):
			for z in range(-span,span+1):
				var key := cell+Vector3i(x,y,z)
				if not _grid.has(key): continue
				for index in _grid[key]:
					if _rocks[index].scale<LARGE: _consider(index,eye,pixels,gate,ranked)
	for index in _large: _consider(index,eye,pixels,gate,ranked)
	ranked.sort_custom(func(a: Vector2,b: Vector2): return a.x>b.x if a.x!=b.x else a.y<b.y)
	var chosen := {}
	var thresholds := gates
	for entry in ranked:
		var id := int(entry.y)
		var previous: int = _selected.get(id,0)
		for j in range(3,-1,-1):
			if quota[j]<=0:
				# A full batch moves the actual boundary inward. Begin the
				# morph at the largest rejected radius to prevent a jump
				# when two rocks swap rank in a dense cluster.
				if entry.x>thresholds[j]: thresholds[j] = minf(entry.x,gates[j]*1.45)
				continue
			if entry.x >= gates[j]*(.89 if previous>j else 1.):
				chosen[id] = j+1
				quota[j] -= 1
				break
		if quota==Vector4i.ZERO and not chosen.has(id): break
	for j in 4:
		if absf(thresholds[j]-_thresholds[j])>.05:
			_thresholds[j] = thresholds[j]
			_materials[j+1].set_shader_parameter("gate",thresholds[j])
	if chosen==_selected: return
	for id in _selected:
		if not chosen.has(id): _return_to_sector(id)
	var active := [PackedInt32Array(),PackedInt32Array(),PackedInt32Array(),PackedInt32Array()]
	for id in chosen:
		if not _selected.has(id): _take_from_sector(id)
		active[chosen[id]-1].append(id)
	# A camera crossing the bisector of two rocks changes their rank.
	# Keep stable instance slots when the membership itself is unchanged.
	for j in _detail.size():
		active[j].sort()
		if _detail[j].ids!=active[j]: _set_members(_detail[j],active[j])
	_selected = chosen

func _hash_cell(p: Vector3) -> Vector3i:
	return Vector3i((p / HASH_CELL).floor())

func _physics_process(delta: float) -> void:
	_phys_timer -= delta
	if _phys_timer > 0.0 or player == null or not is_instance_valid(player):
		return
	_phys_timer = 0.5
	# only the 27 hash cells around the player can hold a rock within PHYS_RANGE
	var ppos: Vector3 = player.global_position
	var base := _hash_cell(ppos)
	var near: Array = []
	var r2 := PHYS_RANGE * PHYS_RANGE
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var ids: PackedInt32Array = _grid.get(base + Vector3i(dx, dy, dz), PackedInt32Array())
				for idx in ids:
					var rk: Dictionary = _rocks[idx]
					var d: float = (rk.pos as Vector3).distance_squared_to(ppos)
					if d < r2:
						near.append([d, rk, idx])
	near.sort_custom(func(a, b): return a[0] < b[0])
	var n := mini(near.size(), _phys.size())
	for i in _phys.size():
		var sb: AsteroidBody = _phys[i]
		if i < n:
			var rk: Dictionary = near[i][1]
			sb.position = rk.pos
			sb.rock_radius = rk.scale
			sb.rock_index = int(near[i][2])
			var cs := sb.get_child(0) as CollisionShape3D
			(cs.shape as SphereShape3D).radius = rk.scale * 0.92
		else:
			sb.position = Vector3(0, -100000 - i * 200, 0)
			sb.rock_index = -1
