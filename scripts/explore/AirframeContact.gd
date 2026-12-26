class_name AirframeContact
extends RefCounted
## Flight uses the exterior support points of the airframe. On foot the
## precise mesh has an open stern, so the pilot can climb the ramp through
## the interior of what would otherwise be a solid convex volume.
const OUTSIDE := 64
var envelope := EntryEnvelope.new()
var exterior: StaticBody3D
var wing: CollisionShape3D
var _struts: StaticBody3D

func attach(ship: ExploreShip) -> void:
	envelope.setup(ship)
	# Support points over a cube of sampled directions bound the nose,
	# winglets, fin and nacelles without feeding Jolt thousands of coplanar
	# points. The flow envelope uses the same metre-scale hull samples.
	var extreme := PackedVector3Array()
	for x in range(-2,3):
		for y in range(-2,3):
			for z in range(-2,3):
				if maxi(maxi(absi(x),absi(y)),absi(z)) != 2: continue
				var direction := Vector3(x,y,z)
				var projection := -INF
				var best := Vector3.ZERO
				for point in envelope.samples:
					var d := point.dot(direction)
					if d>projection:
						projection = d
						best = point
				if not extreme.has(best): extreme.append(best)
	var shape := ConvexPolygonShape3D.new()
	shape.points = extreme
	shape.margin = .028
	wing = CollisionShape3D.new()
	wing.name = "SweptHull"
	wing.position = envelope.center
	wing.shape = shape
	ship.add_child(wing)

func disembark(ship: ExploreShip) -> void:
	if not is_instance_valid(exterior):
		exterior = _guard(ship,"ExteriorSkin")
		var part := CollisionShape3D.new()
		part.shape = load("res://assets/collision/%s_skin.res"%ship.ship_id)
		exterior.add_child(part)
		_struts = _guard(ship,"DeployedGear")
		for leg: MeshInstance3D in ship.gear_parts:
			var shape := CollisionShape3D.new()
			var ab := leg.get_aabb()
			var box := BoxShape3D.new()
			box.size = ab.size*Vector3(.88,1.061,.84)
			shape.shape = box
			shape.position = leg.position+ab.get_center()*Vector3(1.,1.061,1.)
			_struts.add_child(shape)
	exterior.collision_layer = OUTSIDE
	_struts.collision_layer = OUTSIDE if ship.landed else 0

func _guard(ship: ExploreShip, id: String) -> StaticBody3D:
	var frame := StaticBody3D.new()
	frame.name = id
	frame.collision_layer = 0
	frame.collision_mask = 0
	ship.add_child(frame)
	return frame

func embark() -> void:
	if is_instance_valid(exterior):
		exterior.collision_layer = 0
		_struts.collision_layer = 0
