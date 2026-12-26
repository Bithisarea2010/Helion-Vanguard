extends Node3D
## Fixed-step tests including high-energy and misaligned contact cases.
var passed := 0
var failed := 0
const STEP := 1./60.

func verify(ok: bool, label: String) -> void:
	if ok: passed += 1
	else:
		failed += 1
		push_error("[BERTH] "+label)

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	for planet in ExploreWorld.WORLDS:
		for origin in ["insertion","ascent","array","pad"]:
			trial(planet,origin)
	await get_tree().create_timer(.25).timeout
	await Game.finish_benchmark()
	print("[BERTH] pass=%d fail=%d" % [passed,failed])
	get_tree().quit(int(failed>0))

func trial(planet: PlanetDefinition, origin: String) -> void:
	var body := ExpeditionBody.new()
	body.definition = planet
	body.sampler = PlanetSampler.new(planet)
	add_child(body)
	var port := MeridianPort.new()
	body.add_child(port)
	port.attach(body)
	port.visible = true
	var ship := ExploreShip.new()
	add_child(ship)
	ship.setup("hammer" if origin=="ascent" else "vanguard")
	ship.position = planet.arrival_direction()*(planet.radius+planet.orbit_height())
	ship.basis = PlanetDefinition.tangent_frame(planet.arrival_direction())
	if origin=="ascent": ship.position = planet.survey_direction.normalized()*(planet.radius+planet.orbit_height())
	if origin=="array": ship.position = port.to_global(Vector3(0.,2.,-860.))
	if origin=="pad": ship.position = port.to_global(MeridianPort.HOLD)
	var frame := OriginFrame.new()
	var roots: Array[Node3D] = [body,ship]
	frame.rebase(ship,roots)
	var nameplate := planet.id+" "+origin
	ship.velocity = Vector3.RIGHT*184.
	verify(not port.engage(ship).is_empty(),nameplate+" refuses fast intercept")
	ship.velocity = Vector3.ZERO
	verify(port.engage(ship).is_empty(),nameplate+" accepts approach")
	var seconds := 0.
	var hardest := 0.
	var impact := false
	var minimum := INF
	for i in 5600:
		if ship.berthed: break
		port.steer(ship)
		var prev := ship.position
		ship.simulate(STEP,planet,body.sampler,ship.position-body.position,planet.survey_direction,Vector3.ZERO)
		hardest = maxf(hardest,ship.load_g)
		minimum = minf(minimum,ship.position.distance_to(body.position)-planet.radius-planet.atmosphere_height)
		impact = impact or ship.contact_time>0.
		port.contact(ship,prev)
		frame.rebase(ship,roots)
		seconds += STEP
	var error := port.to_local(ship.position)-MeridianPort.STAND
	print("[BERTH] %s t=%.1f peak=%.1f g error=%s leg=%d impact=%s" % [nameplate,seconds,hardest,error,port.leg,impact])
	verify(minimum>1400.,nameplate+" no unintended entry")
	verify(not impact,nameplate+" clear approach")
	verify(ship.berthed and ship.landed and error.length()<.24,nameplate+" contact point")
	verify(ship.gear_extension>.99 and ship.velocity==Vector3.ZERO,nameplate+" down and locked")
	verify(hardest<10.,nameplate+" acceleration budget")
	if ship.berthed:
		verify(port.engage(ship).is_empty(),nameplate+" departure")
		for i in 1650:
			if port.leg==MeridianPort.Leg.IDLE: break
			port.steer(ship)
			var prev := ship.position
			ship.simulate(STEP,planet,body.sampler,ship.position-body.position,planet.survey_direction,Vector3.ZERO)
			port.contact(ship,prev)
			frame.rebase(ship,roots)
		verify(port.standoff(ship)>200. and not ship.landed and not ship.berthed and ship.autopilot==ExploreShip.Mode.MANUAL,nameplate+" clear of station")
		for fault in ["speed","gear","angle","offset"]:
			ship.position = port.to_global(MeridianPort.STAND + Vector3(7. if fault=="offset" else 0.,-.04,0.))
			ship.global_basis = port.global_basis * Basis(Vector3.UP,PI if fault=="angle" else 0.)
			ship.velocity = -port.global_basis.y*(14. if fault=="speed" else 2.)
			ship.gear_extension = 0. if fault=="gear" else 1.
			verify(not port.contact(ship,ship.position+port.global_basis.y*.1) and not ship.landed and ship.velocity.dot(port.global_basis.y)>0.,nameplate+" refuses bad "+fault)
	ship.free()
	body.free()
