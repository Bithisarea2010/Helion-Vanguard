extends RefCounted
## Low-poly collision lofts in the same ship-local metres as battle_capitals.py.
## Keep separate convex solids for keels, flight decks, fins and island towers.
## Joining those in one convex hull would put armour *over* mission targets.
## Frozen capitals share the immutable resources, including duplicate escorts.

const SIDES := [-1., 1.]
const SEAT_RADIUS := {"kraken":1.31, "talon":1.31, "warden":1.43, "carrier":2.24,
		"sovereign":2.42, "leviathan":2.69, "bastion":2.50}
static var _cache: Dictionary = {}
var _parts: Array[ConvexPolygonShape3D] = []

func attach(body: CollisionObject3D, profile: String, pivots := PackedVector3Array()) -> void:
	if not _cache.has(profile):
		_parts = []
		match profile:
			"kraken": _kraken()
			"talon": _talon()
			"warden": _warden()
			"sovereign": _sovereign()
			"carrier": _carrier()
			"leviathan": _leviathan()
			"bastion": _bastion()
			"reactor_ring": _reactor_ring()
			_:
				push_error("Missing capital collision profile " + profile)
				return
		# Turret feet stay behind on the deck when a gun is destroyed. The
		# Sovereign's central ventral seat belongs to its reactor assembly.
		for pivot in pivots:
			if profile=="sovereign" and pivot.distance_to(Vector3(0,-16,60))<.1:
				continue
			_seat(pivot, SEAT_RADIUS[profile])
		_cache[profile] = _parts
	# All parts use the same local coordinate frame. A single owner avoids
	# per-piece nodes, transform updates and separate physics bodies.
	var owner_id := body.create_shape_owner(body)
	for piece: ConvexPolygonShape3D in _cache[profile]:
		body.shape_owner_add_shape(owner_id, piece)

func _piece(points: PackedVector3Array) -> void:
	var shape := ConvexPolygonShape3D.new()
	shape.margin = .015
	shape.points = points
	_parts.append(shape)

func _plate(center: Vector3, size: Vector3, angle := 0.) -> void:
	var points := PackedVector3Array()
	var frame := Basis(Vector3.UP, angle)
	for x: float in SIDES:
		for y: float in SIDES:
			for z: float in SIDES:
				points.append(center + frame * (Vector3(x,y,z) * size * .5))
	_piece(points)

## Each transverse station specifies Z, half-beam, keel and deck height.
## Octagonal sections match the chamfered armour, leaving out the panel gaps.
func _keel(stations: Array, x := 0.) -> void:
	var prev := PackedVector3Array()
	for row: Array in stations:
		var z: float = row[0]
		var w: float = row[1]
		var floor_y: float = row[2]
		var roof_y: float = row[3]
		var cut := minf(w, roof_y - floor_y) * .30
		var ring := PackedVector3Array()
		for k: float in SIDES:
			ring.append(Vector3(x + k * (w-cut),floor_y,z))
			ring.append(Vector3(x + k * w,floor_y+cut,z))
			ring.append(Vector3(x + k * w,roof_y-cut,z))
			ring.append(Vector3(x + k * (w-cut),roof_y,z))
		if not prev.is_empty():
			_piece(prev + ring)
		prev = ring

func _fork(x: float, tip: float, root: float, y: float, rise: float, w: float) -> void:
	_keel([[tip,w*.21,y-rise*.18,y+.231*rise],
			[lerpf(tip,root,.172),w*.451,y-rise*.425,y+.418*rise],
			[lerpf(tip,root,.68),w*.61,y-rise*.55,y+.531*rise],
			[root,w*.53,y-rise*.54,y+.435*rise]], x)

## Horizontal and vertical fins have staggered leading edges and swept tips.
func _wing(root: Vector3, tip: float, fore: float, aft: float, sweep: float, depth: float) -> void:
	var span := tip - root.x
	var points := PackedVector3Array()
	for h: float in [-.64,.87]:
		for v: Vector2 in [Vector2(0,fore), Vector2(.61,fore*.61+sweep*.62),
				Vector2(1,sweep), Vector2(.976,sweep+aft*.255),
				Vector2(.42,sweep+aft*.749), Vector2(0,aft)]:
			points.append(root + Vector3(span*v.x, h*depth, v.y))
	_piece(points)

func _fin(root: Vector3, y: float, chord: float, tip: float, sweep: float, thickness: float) -> void:
	var points := PackedVector3Array()
	for k: float in SIDES:
		for v: Vector2 in [Vector2(0,-chord*.52),Vector2(.674,-chord*.19),Vector2(1,sweep),
				Vector2(.931,sweep+tip),Vector2(.297,.572*chord),Vector2(0,.529*chord)]:
			points.append(root + Vector3(k*thickness*.557, (y-root.y)*v.x, v.y))
	_piece(points)

func _tower(x: float, z: float, bottom: float, top: float, width: float, depth: float) -> void:
	var h := top-bottom
	_plate(Vector3(x,bottom+h*.29,z), Vector3(width*.90,h*.62,depth*.90))
	_plate(Vector3(x,bottom+h*.78,z), Vector3(width*1.04,h*.43,depth))

func _kraken() -> void:
	_keel([[-30,1.3,-.85,1.05],[-23.6,3.4,-1.5,1.7],[-17,4.2,-2,2.5],
			[-9.6,4.7,-2.2,2.4],[5.4,5,-2.3,2.8],[12.5,4.4,-2.3,2.6],
			[19.8,4.2,-1.8,2],[23.8,3.5,-1.5,1.4]])
	for k: float in SIDES:
		_fork(k*1.95,-36.3,-15.3,-.37,2.5,1.83)
		_wing(Vector3(k*3,.12,-6),-9.13 if k<0 else 9.94,-6,13,3.72,1.55)
		_fin(Vector3(k*3.25,-1.48,4.78),-7.45 if k<0 else -6.31,13.4,2.21,2.28,.78)
		_fin(Vector3(k*3.04,1.33,15.73),4.73,9.12,1.41,2.5,.65)
		_plate(Vector3(k*2.6,0,22.2),Vector3(3.35,3.35,4.4))
	_plate(Vector3(0,3.47,8.77),Vector3(4.58,2.17,6.28))
	_plate(Vector3(0,2.4,-9.6),Vector3(3.82,.52,10.43))
	_plate(Vector3(0,-2.14,1.31),Vector3(3.49,.62,12.37))
	_plate(Vector3(1.17,4.96,10.48),Vector3(.34,1.41,.34))

func _talon() -> void:
	_keel([[-45,.6,-.75,.6],[-36.5,1.7,-1.3,1.6],[-25,3.85,-2.65,2.8],
			[-18,5.75,-3.2,3.2],[-11,6.4,-3.8,3.7],[4,6.55,-3.2,3.65],
			[12.6,5.25,-3.3,3.1],[29,5.6,-2.7,2.7],[34.7,4.9,-2.2,2.2]])
	for k: float in SIDES:
		_wing(Vector3(k*3.83,.77,1.94),-12.31 if k<0 else 21.46,-15,19,2.2,1.69)
		_wing(Vector3(k*3.71,-.22,24.8),k*9.58,-7.41,5.81,.66,1.17)
		_fin(Vector3(k*4.17,1.85,23.1),6.28,9.17,1.38,1.1,.66)
	_plate(Vector3(0,4.35,7.63),Vector3(5.85,2.18,8.31))
	_plate(Vector3(0,3.7,-5.7),Vector3(6.37,1,19.65))
	_plate(Vector3(-1.59,6.4,9.38),Vector3(.44,2.17,.44))
	_plate(Vector3(0,-4.1,11.44),Vector3(1.83,1.94,12.41))

func _warden() -> void:
	_keel([[-68,2,-1.9,1],[-58.5,5,-3.4,3.2],[-48,8.8,-5,5.5],
			[-37,9.9,-5.3,5.9],[-20,11.3,-5.7,5.9],[-10,12.6,-6.4,6.4],
			[5.6,12.45,-6.5,6.4],[21.7,10.4,-5.3,5.9],[39,9.6,-4.5,5.8],
			[54,8.9,-4.3,4.1],[59.2,7.8,-3.9,3.5]])
	_tower(0,18,5.5,16.1,9.22,15.38)
	_plate(Vector3(-4.33,16.8,21.71),Vector3(.72,8.48,.72))
	_plate(Vector3(0,-5.1,14.4),Vector3(9.3,1.65,30.7))
	for k: float in SIDES:
		_fork(k*4,-75.8,-41.7,-.51,5.41,4.12)
		_wing(Vector3(k*6.43,.04,-9),-26.62 if k<0 else 37.55,-16.69,25.51,5.21,4.1)
		_wing(Vector3(k*6.78,1.61,33.78),k*19.12,-13.21,13.96,3.75,1.79)
		_plate(Vector3(k*8.8,.12,57.11),Vector3(4.6,5.4,22.94))
		_plate(Vector3(k*8.35,5.7,-27.17),Vector3(3.2,2.4,21.7))
		_plate(Vector3(k*9.3,.65,72),Vector3(.75,.79,16.74))
		_fin(Vector3(k*9.14,1.16,46.6),14.88,18.42,3.12,3.86,1.63)
		_fin(Vector3(k*8.12,-1.94,24.36),-9.61,17.11,4.3,1.51,1.63)

func _sovereign() -> void:
	_keel([[-143,4,-3.7,2.9],[-120,10.8,-7.5,7],[-97,15.8,-8.6,9.3],
			[-72,19.2,-10.2,11.4],[-48,22.5,-10.6,11.25],[-2,24.4,-11.2,11.2],
			[22.6,24,-10.7,10.8],[58,21.4,-10.2,10.4],[82,19.7,-10,10.5],
			[117,19,-9.8,10],[128,15.8,-8.9,8.6]])
	_tower(0,44,10.27,30.69,17.81,23.71)
	for k: float in SIDES:
		_fork(k*8.99,-153.9,-75.9,-1.14,14.14,10.78)
		_wing(Vector3(k*16.1,-1.02,-4.49),-51.72 if k<0 else 44.38,-73.14,42.38,-22.3,8.19)
		_wing(Vector3(k*11.98,.48,83.17),k*35.15,-30.83,33.61,1.65,5.26)
		_fin(Vector3(k*19.13,2.19,62.75),35.78 if k<0 else 29.14,48.35,9.42,4.17,4.6)
		_fin(Vector3(k*15.78,-8.63,23.37),-49.65 if k<0 else -35.2,57.78,10.81,10.11,3.54)
		_plate(Vector3(k*11.35,29.3,53.8),Vector3(1.45,17.4,1.45))
		_plate(Vector3(k*6.18,31.8,47.7),Vector3(1.18,18.7 if k<0 else 6.3,1.18))
		_plate(Vector3(k*21,2.78,-56.27),Vector3(6,10.8,39))
		_plate(Vector3(k*26,3.23,3.78),Vector3(5.4,13.6,64))
		_plate(Vector3(k*24,.9,99),Vector3(8.5,11.5,61))
		_plate(Vector3(k*21.67,-3.85,122.25),Vector3(6.78,8.21,46.76))
	_plate(Vector3(0,11.5,-29.4),Vector3(12.8,1.4,58))
	_plate(Vector3(0,-10.2,-73.4),Vector3(9.8,1.6,54))

func _carrier() -> void:
	_keel([[-111.7,5.5,-3.2,1.8],[-102,12.7,-4.5,7.2],[-85,14.7,-6.9,8.3],
			[-62.5,16.9,-7.6,9.4],[-38,17.3,-8.3,9.7],[8.6,19.5,-10.6,9.3],
			[37.8,18.9,-10.5,9.5],[63.6,18,-9.9,9.2],[93.3,17,-8.2,8.5],
			[113.8,14.7,-6.2,6.3]])
	_plate(Vector3(0,9.3,4),Vector3(16.76,3.6,213))
	_plate(Vector3(0,-10.76,18.5),Vector3(16.44,5.64,91.2))
	_tower(16.3,-16.4,6.1,22.5,10.4,18.9)
	_plate(Vector3(-14.1,9,-16.8),Vector3(8.8,9.4,17.2))
	for k: float in SIDES:
		_plate(Vector3(k*12.1,9.4,2.4),Vector3(6.6,1.78,149.2))
		_plate(Vector3(k*18.2,1.34,-27.1),Vector3(13.4,11.9,71))
		_plate(Vector3(k*18.5,1,66),Vector3(5.5,11.7,65.6))
		_plate(Vector3(k*11.9,.45,119),Vector3(10.3,10.4,28.5))
		_plate(Vector3(k*4.21,-2,119),Vector3(8,8,19.4))
		_wing(Vector3(k*12.17,-2.14,36.16),-36.15 if k<0 else 40.43,-16.18,29.57,5.3,4.13)
		_wing(Vector3(k*10.77,-1.18,-64.07),26.34*k,-14.66,11.31,1.07,3.12)
		_fin(Vector3(k*12.77,-4.28,37.88),-32.44 if k<0 else -26.38,36.75,7.38,6.47,2.79)

func _leviathan() -> void:
	# Leave the lift well open between the separate runways.
	_keel([[-231,8.6,-4.5,4.9],[-208.5,17.5,-11,6.2],[-173.7,22.2,-13.5,7.8],
			[-143.2,22,-13.7,6.4],[-118.5,22.1,-13.7,-3.8],[-63.5,24.4,-15.2,-4.5],
			[-9.6,24.1,-15.2,-4.1],[20.4,24.2,-13.1,6.2],[86.5,23.5,-13.5,7],
			[153.2,21.7,-13.4,7.5],[187.2,19.5,-11.7,6.6]])
	for k: float in SIDES:
		_keel([[-218.5,3.3,-2,4.9],[-199.3,8.2,-6.9,8.3],[-173.3,12,-9.8,9.6],
				[-123,12.8,-11.6,9.6],[-81,14.4,-11.9,9.5],[19.3,14.7,-11.9,9.5],
				[96.8,13.1,-10,9.5],[131.4,11.4,-8.6,8.9],[183.6,7.7,-5.8,6.8]],k*25.42)
		_plate(Vector3(k*25.42,9,-20.5),Vector3(19.43,4.45,324))
		_plate(Vector3(k*38,.9,-40),Vector3(7.5,15,253))
		_plate(Vector3(k*25.5,.25,176),Vector3(15,9.2,67))
		_plate(Vector3(k*25.5,.25,207),Vector3(10,6.2,13.9))
		_plate(Vector3(k*22,10.6,120.1),Vector3(11.8,3.9,14))
		_fin(Vector3(k*18.72,-9.17,92.74),-50.24 if k<0 else -43.22,54.1,9.36,9.74,4.43)
	_plate(Vector3(37.3,8.1,8.4),Vector3(16.7,15.6,44.3))
	_tower(35.2,9.4,14.6,28.3,14.9,23.8)
	_plate(Vector3(43.8,22.6,17),Vector3(7.5,22.3,18.2))
	_plate(Vector3(43.8,49,19.6),Vector3(2.4,33,2.4))
	_plate(Vector3(-78,-2.82,-13),Vector3(17.5,17.1,119))
	_plate(Vector3(-77.5,5.97,-12.1),Vector3(11.9,2.35,104.9))
	_plate(Vector3(-88.8,-1.7,-13.4),Vector3(5.85,2.68,5.44))
	for z: float in [-52.9,27.3]:
		_plate(Vector3(-55.3,-3.6,z),Vector3(44,8.2,13.8))
		_plate(Vector3(-55.3,1.75,z),Vector3(44,1.1,15.2))

## Radial profiles are triples of elevation, inside radius and outside radius.
func _arc(origin: Vector3, angle: float, half: float, profile: Array) -> void:
	var points := PackedVector3Array()
	for a: float in [angle-half,angle+half]:
		var radius := Vector3(cos(a),0,-sin(a))
		for row: Array in profile:
			points.append(origin + radius * float(row[1]) + Vector3.UP * float(row[0]))
			points.append(origin + radius * float(row[2]) + Vector3.UP * float(row[0]))
	_piece(points)

func _drum(origin: Vector3, profile: Array, count := 20) -> void:
	var points := PackedVector3Array()
	for i in count:
		var a := TAU*i/count
		var radius := Vector3(cos(a),0,-sin(a))
		for row: Array in profile:
			points.append(origin + radius * float(row[1]) + Vector3.UP * float(row[0]))
	_piece(points)

func _seat(pivot: Vector3, r: float) -> void:
	var direction := signf(pivot.y)
	_drum(pivot,[[-direction*1.62*r,.89*r],[-direction*.55*r,r],[-direction*.14,.83*r]],8)

func _bastion() -> void:
	# In the exported station the hub is just over a metre toward the bow.
	var hub := Vector3(0,0,-1.07)
	_drum(hub,[[-43.34,17],[-38,25.7],[-24,35.6],[-11,45.6],[9.2,45.6],
			[22.5,37.5],[31.5,27.7],[35.7,17]])
	_drum(hub,[[34,10],[42,8],[51.8,7.5]],12)
	_plate(hub + Vector3.UP*64.5, Vector3(1.95,26.8,1.95))
	_plate(Vector3(0,-4,52.2),Vector3(25.86,4.73,28.1))
	_tower(0,-30.7,16,41.32,20.37,21.26)
	_tower(0,-60.4,4.61,22.12,16.32,12.64)
	for i in 16:
		var a := TAU*i/16
		var radial := Vector3(cos(a),0,-sin(a))
		if i % 2 == 0:
			_plate(hub + radial*56,Vector3(35.6,13.4,16.2),a)
		if i == 12:
			# The hangar door sits between two guides above an apron.
			_plate(Vector3(0,-7.1,83.8),Vector3(37.9,4.2,35.5))
			for k: float in SIDES:
				_plate(Vector3(k*19,-.4,83),Vector3(5.3,13.7,36))
			continue
		var deck := 5.2 if i%2 else 3.9
		_arc(hub,a,PI/16,[[-8.3,77,78],[-6.3,67,86],[-4.3,67,89.35],
				[1.4,67,89.35],[deck,69,86]])
		if i==2 or i==10:
			_plate(hub + radial*77.64 + Vector3.UP*7,Vector3(13.7,8,15.3),a)
		if i%4==2:
			_plate(hub + radial*20.8 - Vector3.UP*42,Vector3(5.4,20.4,8.7),a)

func _reactor_ring() -> void:
	# The Sovereign's ventral gun sits in the centre of its reactor torus.
	# Expose the hot jacket around the gun without putting a box over its bore.
	for i in 12:
		_arc(Vector3.ZERO, TAU*(i+.5)/12, PI/12,
				[[-8,4.78,5.3],[-7.8,4.65,6.1],[-5,4.56,7.64],[5.62,4.53,8],[8,4.53,7]])
	_drum(Vector3.ZERO,[[.5,3.6],[2.14,5.15],[7.3,5.15]],12)
	_seat(Vector3(0,-3,0), SEAT_RADIUS.sovereign)
