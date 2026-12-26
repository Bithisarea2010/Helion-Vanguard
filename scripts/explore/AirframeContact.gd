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
var _shell := PackedVector3Array()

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
	for point in extreme: _shell.append(point+envelope.center)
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

# For a unit mass, the normal impulse is the closing speed plus rebound.
# Only this impulse can drive dry friction. Scraping a wall at a shallow
# angle must not erase the flight velocity along the wall.
static func response(incoming: Vector3, normal: Vector3, friction: float, restitution: float) -> Vector3:
	var approach := -incoming.dot(normal)
	if approach<=0.: return incoming
	var rebound := minf(16.,maxf(0.,approach-4.)*restitution)
	var tangent := incoming.slide(normal)
	return tangent.move_toward(Vector3.ZERO,friction*(approach+rebound)) + normal*rebound

func sweep(ship: ExploreShip, dt: float) -> void:
	var remaining := dt
	# Continue through the unused time of impact. A corner may constrain
	# two axes in the same frame. Stop after the third supporting plane.
	for iteration in 3:
		var motion := ship.velocity*remaining
		var hit := ship.move_and_collide(motion)
		if not hit: return
		var n := hit.get_normal()
		if n.length_squared()<.99: return
		var structure := hit.get_collider() as CollisionObject3D
		var orbital := structure!=null and (structure.collision_layer & MeridianPort.COLLISION)!=0
		var vessel := structure is CapitalShip or structure is Subsystem
		var closing := maxf(0.,-ship.velocity.dot(n))
		if orbital and (ship.autopilot==ExploreShip.Mode.BERTH or closing>maxf(10.,ship.velocity.length()*.55)):
			ship.arrest()
		if closing>.65:
			var kind := "Station contact" if orbital else "Vessel contact" if vessel else "Terrain contact"
			ship._impact(closing,kind)
		ship.velocity = response(ship.velocity,n,.16,.12)
		if motion.length_squared()<.000001: return
		remaining *= clampf(hit.get_remainder().dot(motion)/motion.length_squared(),0.,1.)
		if remaining<.00001: return

func _belly(normal_local: Vector3) -> float:
	var reach := 0.
	for point in _shell:
		reach = maxf(reach,-point.dot(normal_local))
	return reach+.028

# The four gear contact patches share the same metre datum as the boarding
# ramp. Check each over actual terrain instead of trusting a centre sample
# across a bank or a shoreline. The struts absorb small local irregularities.
func _footprint(ship: ExploreShip, planet: PlanetDefinition, sampler: PlanetSampler,
		offset: Vector3, grade: float) -> Vector3:
	var low := INF
	var high := -INF
	var wet := 0.
	for bogie in ship.gear_parts:
		var socket := bogie.position
		socket.y = -ExploreShip.STRUT_HEIGHT
		var point := offset+ship.basis*socket
		var floor_height := sampler.height(point.normalized())
		if not planet.is_moon and floor_height<planet.ocean_level:
			wet = 1.
			floor_height = planet.ocean_level
		var distance := (point.length()-planet.radius-floor_height)*grade
		low = minf(low,distance)
		high = maxf(high,distance)
	return Vector3(low,high,wet)

func surface(ship: ExploreShip, dt: float, planet: PlanetDefinition, sampler: PlanetSampler,
		offset: Vector3) -> void:
	var up := offset.normalized()
	var terrain := sampler.height(up)
	var water := not planet.is_moon and terrain<planet.ocean_level
	var gap := offset.length()-planet.radius-(planet.ocean_level if water else terrain)
	if gap>18.: return
	var n := up if water else sampler.surface_normal(up,2.1)
	var grade := n.dot(up)
	var approach := -ship.velocity.dot(n)
	var tangent := ship.velocity.slide(n)
	var gear := ship.gear_extension>.94
	var stable := grade>.955 and ship.basis.y.dot(n)>.94
	var manageable := approach<ExploreShip.SAFE_VERTICAL*1.35 and tangent.length()<ExploreShip.SAFE_LATERAL*2.4
	# Unload pitch and bank gradually on a supported approach. Never level
	# a diving or inverted aircraft just because its centre crossed a plane.
	var relaxed := ship.autopilot==ExploreShip.Mode.DESCEND or (
			absf(ship.input_pitch)+absf(ship.input_roll)<.36 and ship.lift_thrust<.2)
	var settling := gear and stable and manageable and relaxed and not water and approach>=-.04
	if settling and gap<5.4:
		var forward := -ship.basis.z.slide(n).normalized()
		var level := Basis.looking_at(forward,n)
		var tilt := ship.basis.y.angle_to(n)
		ship.basis = ship.basis.slerp(level,minf(1.,dt*1.7/maxf(.0001,tilt))).orthonormalized()
		ship.pitch = move_toward(ship.pitch,0.,dt*1.35)
		ship.bank = move_toward(ship.bank,0.,dt*1.35)
	var local_normal := ship.basis.inverse()*n
	var distance := gap*grade
	var clearance := distance-_belly(local_normal)
	var pads := Vector3(INF,INF,0.)
	if ship.gear_extension>.02:
		if gear and grade>.955 and distance<6. and not water:
			pads = _footprint(ship,planet,sampler,offset,grade)
			clearance = minf(clearance,pads.x)
		else:
			# During retraction the folded feet disappear inside the hull.
			var drop := ExploreShip.STRUT_HEIGHT*smoothstep(.22,.96,ship.gear_extension)
			for leg in ship.gear_parts:
				var p := leg.position
				p.y = -drop
				clearance = minf(clearance,distance+p.dot(local_normal))
	if not gear and ship.piloted and gap<4.2 and approach>.12 and not water and ship.contact_time<=0.:
		ship._impact(0.,"Extend landing gear")
	if clearance>.009: return
	# Correct penetration even while flying outward. A ridge can move
	# underneath a climbing wing faster than the pilot gains altitude.
	if clearance<0.: ship.position -= n*clearance
	if approach<-.04: return
	var wet := water or pads.z>.5
	var supported := settling and not wet and pads.x<=.012
	if supported:
		# A single axle can touch before the opposite pair. As its load
		# levels the airframe, preserve a bounded part of the existing
		# sink rate to seat the remaining struts without bouncing back
		# into a hover. No downward impulse is added.
		var tilt := ship.basis.y.angle_to(n)
		if tilt>.031:
			var sink := clampf(approach,0.,minf(3.2,tilt*24.))
			ship.velocity = tangent.move_toward(Vector3.ZERO,dt*4.3)-n*sink
			return
	if supported and pads.y-pads.x<.25:
		# Tyres first arrest sink, then brake through a short rollout. Never
		# take a moving craft straight from lateral flight to a parked state.
		ship.velocity = tangent.move_toward(Vector3.ZERO,dt*8.6+.17*maxf(0.,approach))
		if ship.velocity.length()>.28: return
		ship.landed = true
		ship.autopilot = ExploreShip.Mode.MANUAL
		ship.velocity = Vector3.ZERO
		ship.pitch = 0.
		ship.bank = 0.
		ship._spring = clampf(approach*.038,0.,.32)
		ship.braking = false
		ship.contact_time = 0.
		return
	var cause := "Extend landing gear" if not gear else "Reduce approach speed"
	if wet: cause = "Water below · find a shoreline"
	elif grade<=.955: cause = "Slope too steep"
	elif not stable: cause = "Level the ship"
	elif gear and manageable: cause = "Uneven ground"
	if approach>.65 or ship.contact_time<=0.: ship._impact(approach,cause)
	ship.velocity = response(ship.velocity,n,.16,.095 if wet else .13)
	if wet:
		ship.velocity *= exp(-dt*1.25)
	elif grade>.955:
		ship.velocity = ship.velocity.move_toward(Vector3.ZERO,dt*5.8)
