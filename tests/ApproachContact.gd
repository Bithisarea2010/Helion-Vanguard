extends Node3D
## SI-unit probes for the actual flight collision hull, landing gear, ocean
## and an analytic test incline without any streamed terrain underneath it.

class Ramp extends PlanetSampler:
	var height_m := 30.
	var grade := .18
	func height(direction: Vector3) -> float:
		return height_m + direction.x*definition.radius*grade

var passed := 0
var failed := 0
var body: PlanetDefinition = preload("res://data/explore/elysian.tres")
var earth := PlanetSampler.new(body)
var site := body.survey_direction.normalized()

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func verify(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[CONTACT] "+label)

func craft() -> ExploreShip:
	var ship := ExploreShip.new()
	add_child(ship)
	ship.setup("vanguard")
	ship.pitch = 0.
	ship.gear_extension = 1.
	ship.gear_down = true
	return ship

func _run() -> void:
	await _glance()
	_envelope()
	_shore()
	_ramp()
	_first_axle()
	var reference := _runway(60)
	for rate in [30,120]:
		verify(absf(_runway(rate)-reference)<.42,"consistent braking distance %d Hz"%rate)
	print("[CONTACT] pass=%d fail=%d"%[passed,failed])
	await Game.finish_benchmark()
	get_tree().quit(int(failed>0))

func _glance() -> void:
	var ship := craft()
	var wall := StaticBody3D.new()
	wall.collision_layer = MeridianPort.COLLISION
	wall.position.z = -12.3
	var panel := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(130.,60.,1.)
	panel.shape = box
	wall.add_child(panel)
	add_child(wall)
	await get_tree().physics_frame
	await get_tree().physics_frame
	ship.velocity = Vector3(92.,0.,-16.)
	ship.contact.sweep(ship,.1)
	print("[CONTACT] wall velocity ",ship.velocity," displacement ",ship.position)
	verify(ship.contact_message=="Station contact" and not ship.braking,"shallow contact without emergency arrest")
	verify(ship.velocity.x>87. and ship.velocity.z>=0. and ship.velocity.length()<93.4,"glancing impulse")
	verify(ship.position.x>8.7 and ship.position.z> -1.,"slide continues over remaining time")
	ship.position = Vector3.ZERO
	ship.velocity = Vector3.FORWARD*230.
	ship.contact.sweep(ship,.03)
	verify(ship.braking and ship.velocity.z>0. and ship.velocity.length()<17.,"arrest on severe head-on station hit")
	ship.free()
	wall.free()
	await get_tree().physics_frame

func _envelope() -> void:
	var ship := craft()
	var ramp := Ramp.new(body)
	ramp.grade = 0.
	var origin := Vector3.UP*(body.radius+ramp.height_m)
	ship.gear_down = false
	ship.gear_extension = 0.
	ship.velocity = Vector3.DOWN*3.
	ship.contact.surface(ship,.016,body,ramp,origin+Vector3.UP*2.7)
	verify(ship.position.is_zero_approx() and ship.velocity.y<0.,"no phantom wheels when retracted")
	ship.velocity = Vector3.UP*2.
	ship.contact.surface(ship,.016,body,ramp,origin+Vector3.UP*1.6)
	verify(ship.position.y>.1 and is_equal_approx(ship.velocity.y,2.),"separate an outward-moving hull")
	ship.gear_down = true
	ship.gear_extension = 1.
	ship.position = Vector3.ZERO
	ship.basis = Basis(Vector3.RIGHT,-.65)
	ship.velocity = Vector3.DOWN*2.
	ship.contact.surface(ship,.016,body,ramp,origin+Vector3.UP*6.)
	verify(ship.position.y>.3 and not ship.landed and ship.basis.y.y<.85,"nose contact prevents clipping or snap")
	ship.free()

func _shore() -> void:
	var ship := craft()
	var bay := (site*body.radius-earth.survey_frame().z*151.).normalized()
	verify(earth.height(bay)<body.ocean_level,"offshore fixture")
	ship.basis = PlanetDefinition.tangent_frame(bay)
	ship.velocity = ship.basis.x*21.-bay*2.
	ship.contact.surface(ship,.016,body,earth,bay*(body.radius+body.ocean_level+3.36))
	verify(not ship.landed and ship.contact_message.contains("Water"),"liquid surface cannot anchor gear")
	verify(absf(ship.velocity.dot(bay))<.01 and ship.velocity.length()>19.,"skip without perpetual rebound")
	var ramp := Ramp.new(body)
	ramp.height_m = .14
	ship.position = Vector3.ZERO
	ship.contact_time = 0.
	ship.basis = Basis(Vector3.BACK,atan(ramp.grade))
	ship.velocity = -ship.basis.y
	ship.contact.surface(ship,.016,body,ramp,Vector3.UP*(body.radius+ramp.height_m+3.4))
	verify(not ship.landed and ship.contact_message.contains("Water"),"shoreline rejects half-submerged bogies")
	ship.free()

func _ramp() -> void:
	var ramp := Ramp.new(body)
	var ship := craft()
	var centre := Vector3.DOWN*(body.radius+ramp.height_m+4.4)
	ship.velocity = Vector3.DOWN*2.4
	for i in 120:
		ship.simulate(1./60.,body,ramp,ship.position-centre,Vector3.UP,Vector3.ZERO)
		if ship.landed: break
	var surface := ramp.surface_normal((ship.position-centre).normalized())
	print("[CONTACT] banked landing ",ship.landed," alignment ",ship.basis.y.dot(surface)," displacement ",ship.position)
	verify(ship.landed and ship.basis.y.dot(surface)>.999,"settles onto a gentle incline")
	ship.landed = false
	ship.basis = Basis.IDENTITY
	ramp.grade = .80
	ship.velocity = Vector3(15.,3.,1.)
	ship.contact.surface(ship,.016,body,ramp,Vector3.UP*(body.radius+ramp.height_m+5.))
	var n := ramp.surface_normal(Vector3.UP)
	verify(not ship.landed and ship.velocity.dot(n)>=-.01,"climb cannot penetrate steeper terrain")
	ship.free()

func _first_axle() -> void:
	var ship := craft()
	for angle: float in [.1,.2,.27,.325]:
		ship.landed = false
		ship.position = Vector3.ZERO
		ship.velocity = -site*7.5
		ship.pitch = angle
		ship.basis = PlanetDefinition.tangent_frame(site)*Basis(Vector3.RIGHT,angle)
		var centre := -site*(body.radius+earth.height(site)+4.2)
		for i in 60:
			var prior := ship.basis.y
			ship.simulate(1./60.,body,earth,ship.position-centre,site,Vector3.ZERO)
			if prior.angle_to(ship.basis.y)>.07:
				verify(false,"one-frame attitude snap")
				break
			if ship.landed: break
		verify(ship.landed and ship.basis.y.dot(site)>.999,"settles both axles at %.3f rad"%angle)
	ship.free()

func _runway(hz: int) -> float:
	var ship := craft()
	ship.basis = PlanetDefinition.tangent_frame(site)
	var centre := -site*(body.radius+earth.height(site)+3.42)
	ship.velocity = ship.basis.x*9.3-site*8.15
	var lowest := INF
	var ticks := 0
	for i in 3*hz:
		ticks += 1
		ship.simulate(1./hz,body,earth,ship.position-centre,site,Vector3.ZERO)
		if i==0: verify(not ship.landed and ship.velocity.length()>5.,"rollout instead of immediate stop")
		lowest = minf(lowest,(ship.position-centre).length()-body.radius-earth.height(site))
		if ship.landed: break
	var travel := ship.position.slide(site).length()
	print("[CONTACT] %d Hz stop %.3f m in %.3f s, lowest %.3f m"%[hz,travel,float(ticks)/hz,lowest])
	verify(lowest>3.37 and travel>1. and travel<6.,"bounded braking on the gear")
	verify(ship.landed and ship.velocity.is_zero_approx(),"park after braking")
	ship.free()
	return travel
