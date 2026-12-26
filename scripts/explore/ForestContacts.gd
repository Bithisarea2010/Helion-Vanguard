extends RefCounted
## Compact obstacle descriptions, independent of plant LOD. Only a fixed
## number of physical bodies exist, even while several biomes are loaded.
enum Form { BOLE, STONE, STEM, FALLEN }

class Obstacle:
	var pose: Transform3D
	var form: Form
	var radius: float
	var extent: float
	var distance_sq := INF
	var profile := PackedVector3Array()
	var skew := Vector2.ZERO

	func _init(transform: Transform3D, kind: Form, width: float, length: float) -> void:
		pose = transform
		form = kind
		radius = width
		extent = length

	func in_reach(focus: Vector3, limit: float) -> bool:
		# Compare the nearest occupied edge. In particular a broad slab beside
		# a player must outrank a smaller rock with a slightly nearer centre.
		var delta := focus-pose.origin
		if form == Form.STONE:
			var local := pose.basis.orthonormalized().transposed()*delta
			var size := pose.basis.get_scale()
			var ex := maxf(absf(local.x)-size.x,.0)
			var ez := maxf(absf(local.z)-size.z,.0)
			var ey := maxf(local.y-size.y,-local.y-.24)
			distance_sq = ex*ex+ez*ez+maxf(ey,.0)*maxf(ey,.0)
		else:
			var fallen := form == Form.FALLEN
			var axis := pose.basis.x.normalized() if fallen else pose.basis.y.normalized()
			var low := -.5*extent if fallen else -.18
			var high := .5*extent if fallen else extent
			var closest := axis*clampf(delta.dot(axis),low,high)
			var gap := maxf(delta.distance_to(closest)-radius,.0)
			distance_sq = gap*gap
		return distance_sq < limit*limit

static func allocate(parent: Node3D, pool: Array[StaticBody3D], count: int) -> void:
	for i in count:
		var body := StaticBody3D.new()
		body.collision_layer = 0
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		shape.shape = CylinderShape3D.new()
		body.add_child(shape)
		parent.add_child(body)
		pool.append(body)

static func _seat(body: StaticBody3D, obstacle: Obstacle, hull: ConvexPolygonShape3D) -> void:
	var shape := body.get_child(0) as CollisionShape3D
	var pose := obstacle.pose
	var pivot := Transform3D.IDENTITY
	if obstacle.form == Form.STONE:
		shape.shape = hull
	elif obstacle.form == Form.FALLEN:
		# A capsule lies along the longitudinal X axis. Its crown stays below
		# the boot's 24 cm step and its ends are rounded to avoid toe snags.
		var capsule := shape.shape as CapsuleShape3D
		if not capsule:
			capsule = CapsuleShape3D.new()
			shape.shape = capsule
		capsule.radius = obstacle.radius
		capsule.height = obstacle.extent
		pivot.basis = Basis(Vector3.FORWARD,PI*.5)
		pivot.origin = Vector3(0.,.056,.032)
	else:
		var cylinder := shape.shape as CylinderShape3D
		if not cylinder:
			cylinder = CylinderShape3D.new()
			shape.shape = cylinder
		var buried := .60 if obstacle.form == Form.BOLE else .087
		cylinder.radius = obstacle.radius
		cylinder.height = obstacle.extent+buried
		pivot.origin.y = cylinder.height*.5-buried
	shape.transform = pivot
	body.transform = Transform3D(pose.basis.orthonormalized(),pose.origin)
	body.collision_layer = 2

static func reconcile(pool: Array[StaticBody3D], contacts: Array[Obstacle],
		hulls: Dictionary[Vector3,ConvexPolygonShape3D], make_hull: Callable) -> void:
	contacts.sort_custom(func(a: Obstacle, b: Obstacle): return a.distance_sq < b.distance_sq)
	var wanted: Dictionary[Vector3, Obstacle] = {}
	for i in mini(contacts.size(),pool.size()):
		var entry := contacts[i]
		wanted[entry.pose.origin] = entry
	var spare: Array[StaticBody3D] = []
	# Retain a body, shape and physics RID when its distance ranking swaps.
	# This matters most while a capsule is already in contact on a slope.
	for body in pool:
		if body.collision_layer and wanted.has(body.position):
			wanted.erase(body.position)
			continue
		if body.collision_layer:
			hulls.erase(body.position)
			body.collision_layer = 0
		spare.append(body)
	for entry: Obstacle in wanted.values():
		var hull: ConvexPolygonShape3D
		if entry.form == Form.STONE:
			hull = make_hull.call(entry.profile,entry.skew,entry.pose.basis.get_scale())
			hulls[entry.pose.origin] = hull
		_seat(spare.pop_back(),entry,hull)
