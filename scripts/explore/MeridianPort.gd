class_name MeridianPort
extends Node3D
## An orbital science outpost, one berth per world. Guidance waypoints,
## landing checks and the magnetic deck all use the same local coordinates
## as the Blender model. The port moves with its planetary frame on rebase.
const MODEL := preload("res://assets/models/explore/meridian_observatory.glb")
const PAD := Vector3(0.,-16.,69.)
const STAND := Vector3(0.,-12.6,69.)
const HOLD := Vector3(0.,8.,69.)
const ENTRY := Vector3(0.,26.,282.)
const TERMINAL := Vector3(0.,-16.,49.)
const STEP := Vector3(0.,-16.,82.2)
const SERVICE_RADIUS := 3.9
const COLLISION := 32
const PHASES := ["","Clear the array","Align with approach","Centre over pad 14","Settle on the pad","Lift clear of the pad","Depart the berth"]
enum Leg { IDLE, AVOID, ALIGN, CENTRE, LAND, LIFT, DEPART }
var console := PortConsole.new()
var leg := Leg.IDLE
var home: ExpeditionBody
var model: Node3D
var drum: Node3D
var dish: Node3D
var arrays: Array[Node3D] = []
var service_lights: Array[Light3D] = []
var _target := Vector3.ZERO
var _powered := false
var antenna_link := 0.
var _limit := 22000.

func attach(body: ExpeditionBody) -> void:
	home = body
	name = "Meridian"
	var planet := home.definition
	var course := planet.arrival_direction()
	var insertion := course * (planet.radius + planet.orbit_height())
	var track := (insertion+PlanetDefinition.tangent_frame(course)*Vector3(336.,0.,-1015.)).normalized()
	transform = Transform3D(PlanetDefinition.tangent_frame(track),track*(insertion.length()-88.))
	_limit = 10200. if planet.is_moon else 21800.
	model = MODEL.instantiate()
	add_child(model)
	HullMaterial.apply(model,{"authored":true,"wear":.16,"grime":.14,"bolts":.05,
		"panel_detail":.135,"stripe_amount":0.,"plate_scale":.53,"seam_depth":.06})
	drum = model.find_child("HabitatDrum",true,false)
	dish = model.find_child("HighGain",true,false)
	for label in ["ArrayPort","ArrayStarboard"]:
		arrays.append(model.find_child(label,true,false))
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		mesh.lod_bias = 2.8
	var frame := StaticBody3D.new()
	frame.name = "OrbitalStructures"
	frame.collision_layer = COLLISION | 16
	frame.collision_mask = 1 | 4
	add_child(frame)
	_solid(frame,Vector3(0,-18.5,69.),Vector3(45.4,5.,50.2))
	_solid(frame,Vector3(0,-12.1,45.45),Vector3(26.5,8.5,6.42))
	_solid(frame,Vector3(0,-16.,27.1),Vector3(9.4,4.,35.))
	_solid(frame,Vector3(0,-4.,-7.),Vector3(19.2,68.,29.))
	_solid(frame,Vector3(0,39.,0.),Vector3(17.,25.,16.))
	var swept := CollisionShape3D.new()
	var drum_shape := CylinderShape3D.new()
	drum_shape.radius = 44.
	drum_shape.height = 8.44
	swept.shape = drum_shape
	frame.add_child(swept)
	for side in [-1,1]:
		_solid(frame,Vector3(20.9*side,-15.1,69.),Vector3(2.,2.2,44.))
		_solid(frame,Vector3(60.*side,22.,0.),Vector3(92.,18.,4.5))
	_add_deck_edges()
	console.position = Vector3(0.,-14.392,48.916)
	add_child(console)
	_solid(frame,Vector3(0.,-14.392,48.79),Vector3(2.36,1.175,.424))
	for side in [-1,1]:
		_apron_light(Vector3(18.*side,-12.,86.),Vector3(5.*side,-16.,69.),Color(.53,.73,1.),6.4)
		_apron_light(Vector3(17.*side,-11.,51.),Vector3(3.*side,-16.,66.),Color(1.,.78,.53),6.2)
	_apron_light(Vector3(0,-10.,51.8),TERMINAL,Color(1.,.88,.73),1.47)
	visible = false

func _solid(frame: StaticBody3D, centre: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.position = centre
	shape.shape = box
	frame.add_child(shape)

func _add_deck_edges() -> void:
	# The magnetic clamp holds a walking suit on the outer stripe. The
	# aircraft is free to cross it and the section ahead remains flyable.
	var guard := StaticBody3D.new()
	guard.name = "MagneticBoundary"
	guard.collision_layer = 16
	guard.collision_mask = 4
	add_child(guard)
	for k in [-1,1]:
		_solid(guard,Vector3(0,-13.,69.+21.*k),Vector3(42.,6.,.24))
		_solid(guard,Vector3(20.*k,-13.,69.),Vector3(.24,6.,42.))

func _apron_light(at: Vector3, target: Vector3, hue: Color, energy: float) -> void:
	var l := SpotLight3D.new()
	l.visible = false
	l.light_color = hue
	l.light_energy = energy
	l.light_specular = .27
	l.light_cull_mask = 1 | 4 | PathfinderMotion.HELMET_LAYER
	l.spot_range = 42. if energy>2. else 12.
	l.spot_angle = 57.
	l.spot_attenuation = .8
	l.spot_angle_attenuation = 2.3
	add_child(l)
	l.transform = Transform3D(Basis.looking_at(target-at),at)
	service_lights.append(l)

func animate(t: float, dt: float, eye: Vector3, selected: bool) -> void:
	var distance := global_position.distance_to(eye)
	var near := selected and distance<16300.
	if near!=visible: visible = near
	if not near: return
	drum.rotation.y = fmod(t*.079,TAU)
	dish.rotation.y = fmod(t*.047,TAU)
	for i in 2: arrays[i].rotation.x = .33*sin(t*.092+.41*i)
	antenna_link = maxf(0.,antenna_link-dt)
	var powered := distance < 670.
	if powered!=_powered:
		_powered = powered
		for lamp in service_lights: lamp.visible = powered
	# Sunlight can vanish behind a planet. The landing beacons remain lit.
	if powered:
		console.refresh(t,dt,self)
		service_lights[4].light_color = Color(.17,.95,.8) if antenna_link>.01 else Color(1.,.88,.73)

func on_deck(point: Vector3) -> bool:
	var local := to_local(point)-PAD
	return absf(local.x)<21. and absf(local.z)<22. and local.y>-.6 and local.y<6.2

func indicator(point: Vector3) -> Vector3:
	var p := to_local(point)
	return to_global(PAD if p.distance_to(PAD)<152. else Vector3(0,4,0))

func standoff(ship: ExploreShip) -> float:
	return to_local(ship.global_position).distance_to(PAD)

func available(ship: ExploreShip) -> bool:
	var planet := home.definition
	return not ship.landed and ship.piloted and ship.autopilot==ExploreShip.Mode.MANUAL and standoff(ship)<_limit and ship.global_position.distance_to(home.global_position)>planet.radius+maxf(4000.,planet.atmosphere_height+500.)

func engage(ship: ExploreShip) -> String:
	if not ship.piloted: return "Take the pilot seat first"
	if ship.berthed:
		ship.landed = false
		ship.berthed = false
		ship.set_guidance(ExploreShip.Mode.BERTH)
		ship.velocity = global_basis.y*1.6
		leg = Leg.LIFT
		_target = HOLD
		return ""
	if not available(ship): return "Approach Meridian in orbit with flight guidance off"
	if ship.velocity.length()>165.: return "Brake to below 165 m/s for approach"
	var p := to_local(ship.global_position)
	var nearest := Geometry3D.get_closest_point_to_segment(Vector3.ZERO,p,ENTRY)
	if p.z>=57. and p.z<=98. and p.y>=STAND.y-.05 and absf(p.x)<9.:
		leg = Leg.CENTRE
		_target = HOLD
	elif p.length()<152. and (p.z<98. or p.y<-9.):
		return "Move away from the structure before docking"
	elif nearest.length()<180. or (p.z < 65. and p.y<55.):
		var side := -1. if p.x<0. else 1.
		var bypass := Vector3(side*305., maxf(135., minf(250.,p.y*.5)),58.)
		if p.y< -130.: bypass.y = -182.
		leg = Leg.AVOID
		_target = bypass
	else:
		leg = Leg.ALIGN
		_target = ENTRY
	ship.set_guidance(ExploreShip.Mode.BERTH)
	ship.gear_down = false
	ship.contact_time = 0.
	return ""

func steer(ship: ExploreShip) -> void:
	if leg==Leg.IDLE: return
	if ship.autopilot!=ExploreShip.Mode.BERTH:
		leg = Leg.IDLE
		return
	var p := to_local(ship.global_position)
	var delta := _target - p
	var gap := delta.length()
	var speed := ship.velocity.length()
	var capture := 1.65 if leg in [Leg.ALIGN,Leg.AVOID,Leg.DEPART] else .32
	if gap<capture and speed<3.6:
		match leg:
			Leg.AVOID:
				leg = Leg.ALIGN
				_target = ENTRY
			Leg.ALIGN:
				leg = Leg.CENTRE
				_target = HOLD
				ship.gear_down = true
			Leg.CENTRE:
				leg = Leg.LAND
				_target = STAND - Vector3.UP*.15
			Leg.LIFT:
				leg = Leg.DEPART
				_target = ENTRY
			Leg.DEPART:
				leg = Leg.IDLE
				ship.arrest()
				ship.heading = 0.
				ship.pitch = 0.
				return
		delta = _target - p
		gap = delta.length()
	if leg in [Leg.CENTRE,Leg.LAND]: ship.gear_down = true
	if leg==Leg.DEPART: ship.gear_down = false
	var cap := [0.,790.,207.,62.,5.6,9.3,72.][leg] as float
	var rate := minf(cap,minf(sqrt(gap*78.),gap*1.44))
	if leg==Leg.LAND: rate = minf(rate,maxf(.53,gap*.84))
	ship.transfer_velocity = global_basis*(delta.normalized()*rate)
	ship.berth_aim = global_basis
	if leg==Leg.AVOID or (leg==Leg.ALIGN and gap>155.):
		var axis := ship.transfer_velocity.normalized()
		if absf(axis.dot(global_basis.y))<.988 and not axis.is_zero_approx():
			ship.berth_aim = Basis.looking_at(axis,global_basis.y)
	ship.heading = 0.
	ship.pitch = 0.

func contact(ship: ExploreShip, old_point: Vector3) -> bool:
	if ship.landed or not visible: return false
	var p := to_local(ship.global_position)
	if absf(p.x)>20. or absf(p.z-PAD.z)>20. or p.y>STAND.y: return false
	var local_speed := global_basis.inverse()*ship.velocity
	if local_speed.y>0. or to_local(old_point).y<STAND.y-.12: return false
	ship.global_position += global_basis.y*(STAND.y-p.y)
	var aligned := ship.global_basis.z.dot(global_basis.z)>.968 and ship.global_basis.y.dot(global_basis.y)>.976
	var centred := absf(p.x)<4.0 and absf(p.z-PAD.z)<3.
	if not centred or not aligned or ship.gear_extension<.95 or -local_speed.y>5. or Vector2(local_speed.x,local_speed.z).length()>3.5:
		ship._impact(-local_speed.y,"Match the pad markings with gear down   /   K for guidance")
		ship.velocity = ship.velocity.slide(global_basis.y)*.45 + global_basis.y*3.25
		ship.arrest()
		leg = Leg.IDLE
		return false
	# Settle on the contact plane, retaining the actual lateral coordinates.
	ship.berthed = true
	ship.landed = true
	ship.heading = 0.
	ship.pitch = 0.
	ship.bank = 0.
	ship.global_basis = global_basis
	ship.velocity = Vector3.ZERO
	ship.arrest()
	ship.contact_time = 0.
	ship._spring = 1.
	leg = Leg.IDLE
	return true

func link(world: ExploreWorld) -> void:
	var operator := world.astronaut
	if operator==null or operator.inside or not world.ship.berthed: return
	if to_local(operator.global_position).distance_to(TERMINAL)>SERVICE_RADIUS:
		world.notify("Move within 4 m of the Meridian terminal")
		return
	antenna_link = 4.
	operator.avatar.survey()
	var planet := home.definition
	var first := world.journal.record("stations",planet.id,"Meridian   /   "+planet.display_name.capitalize(),
		"Telemetry link secured   /   %.1f km orbit"%(world.altitude*.001))
	var total: int = world.journal.data.stations.size()
	AudioMgr.play_ui("radar_ping",-6.)
	if first and total==3:
		world.journal.record("missions","meridian_net","The Meridian network","Linked all three orbital observatories")
		world.notify("Meridian network complete   /   All three observatories linked",5.2)
	else: world.notify("Meridian link online   /   %d of 3 observatories"%total,4.)
