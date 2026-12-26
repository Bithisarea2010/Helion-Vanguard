extends Node3D
## Deterministic integration with CharacterBody3D, without a renderer or time scaling.
var passed := 0
var failed := 0
const STEP := 1.0 / 60.0

func check(result: bool, label: String) -> void:
	if result:
		passed += 1
	else:
		failed += 1
		push_error("[DYNAMICS] " + label)

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	var earth: PlanetDefinition = load("res://data/explore/elysian.tres")
	var moon: PlanetDefinition = load("res://data/explore/selene.tres")
	var dust: PlanetDefinition = load("res://data/explore/vesper.tres")
	var model := AtmosphericFlightModel.new()
	var force := model.step(STEP, earth, 0, Vector3.FORWARD * 300, Vector3.ZERO, Vector3.UP, Basis.IDENTITY)
	check(is_equal_approx(model.dynamic_pressure, 55125.0), "dynamic pressure in Pa")
	check(force.dot(Vector3.FORWARD) < 0, "drag opposes relative flow")
	check(is_zero_approx(model.lift.dot(model.air_velocity)), "lift cannot add kinetic energy")
	var heat := model.heating
	model.step(STEP, earth, 0, Vector3.FORWARD * 600, Vector3.ZERO, Vector3.UP, Basis.IDENTITY)
	check(absf(model.heating / heat - 8.0) < 0.0001, "convective heating follows cube of airspeed")
	var naked := model.drag.length()
	model.step(STEP, earth, 0, Vector3.FORWARD * 600, Vector3.ZERO, Vector3.UP, Basis.IDENTITY, 14000, 1)
	check(model.drag.length() > naked, "gear adds drag")
	model.step(STEP, earth, 0, Vector3.RIGHT * 45, Vector3.RIGHT * 45, Vector3.UP, Basis.IDENTITY)
	check(model.heating == 0.0 and model.dynamic_pressure==0.0, "matching wind suppresses load")
	var impulse := model.step(0.25, earth, 0, Vector3.DOWN * 2200, Vector3.ZERO, Vector3.UP, Basis.IDENTITY, 9000.0)
	check((Vector3.DOWN * 2200 + impulse * 0.25).dot(Vector3.DOWN) > 0, "quadratic drag cannot reverse velocity")
	for i in 200:
		model.step(STEP,earth,0.0,Vector3.FORWARD*1200,Vector3.ZERO,Vector3.UP,Basis.IDENTITY)
	check(model.thermal_limit > 0.95 and model.hull_temperature < 2800.0, "thermal protection trips")
	var peak := model.hull_temperature
	for i in 120:
		model.step(STEP,moon,60,Vector3.FORWARD*1200,Vector3.ZERO,Vector3.UP,Basis.IDENTITY)
	check(model.hull_temperature < peak and model.heating==0 and model.mach==0 and model.lift.is_zero_approx(), "vacuum cooling and no Mach")
	for body in [earth, dust, moon]:
		for id in ShipDB.SHIPS:
			_fly(body, id, 0.0 if id == "vanguard" else 38.0)
	_ground_test(earth)
	print("[DYNAMICS] pass=%d fail=%d" % [passed,failed])
	await get_tree().create_timer(0.35).timeout
	await Game.finish_benchmark()
	get_tree().quit(0 if failed == 0 else 1)

func _build_ship(body: PlanetDefinition, id: String) -> ExploreShip:
	var ship := ExploreShip.new()
	add_child(ship)
	ship.setup(id)
	ship.basis = PlanetDefinition.tangent_frame(body.survey_direction.normalized())
	return ship

func _fly(body: PlanetDefinition, id: String, wind: float) -> void:
	var sampler := PlanetSampler.new(body)
	var d := body.survey_direction.normalized()
	var ship := _build_ship(body,id)
	var radius := body.radius
	var center := -body.arrival_direction() * (radius + body.orbit_height())
	var high := 0.0
	var max_t := 0.0
	var label := "%s %s" % [body.id, id]
	ship.pitch = -.48
	ship.basis = PlanetDefinition.tangent_frame(body.arrival_direction()) * Basis(Vector3.RIGHT,ship.pitch)
	ship.set_guidance(ExploreShip.Mode.DESCEND)
	var ticks := 0
	for i in 3600:
		ticks += 1
		var rel := ship.position - center
		var before := ship.position
		ship.simulate(STEP,body,sampler,rel,d,Vector3.RIGHT * wind * clampf(1.0 - (rel.length()-radius)/4500,0,1))
		if before.distance_to(ship.position)>23.0:
			check(false,label + " discontinuous descent")
			break
		high = maxf(high,ship.flight.heating)
		max_t = maxf(max_t,ship.flight.hull_temperature)
		if ship.landed: break
	var landed_alt := (ship.position-center).length()-radius
	print("[DYNAMICS] %s descent=%.2fs peak=%.3f / %.1f K landing=%.3fm vel=%s" % [label,ticks*STEP,high,max_t,landed_alt,ship.velocity])
	check(ship.landed, label+" reaches ground")
	check(absf(landed_alt - sampler.height(d) - ExploreShip.STRUT_HEIGHT) < 0.08, label+" foot contact")
	check(ship.gear_extension > 0.95 and ship.velocity.is_zero_approx(), label+" stable gear")
	check(high == 0.0 if body.is_moon else high > 0.04, label+" heating envelope")
	ship.set_guidance(ExploreShip.Mode.ASCEND)
	for i in 3200:
		ship.simulate(STEP,body,sampler,ship.position-center,d,Vector3.ZERO)
		if ship.autopilot == 0: break
	check(absf((ship.position-center).length()-radius-body.orbit_height()) < 4.0, label+" captures orbit")
	check(not ship.landed and ship.velocity.length() < 3 and not ship.gear_down and ship.autopilot==0,label+" settles in orbit")
	ship.free()

func _ground_test(body: PlanetDefinition) -> void:
	var ship := _build_ship(body,"vanguard")
	var sampler := PlanetSampler.new(body)
	var d := body.survey_direction.normalized()
	var rel := d * (body.radius + sampler.height(d) + 3.42)
	ship.velocity = -d * 4.0
	ship.simulate(STEP,body,sampler,rel,d,Vector3.ZERO)
	check(not ship.landed and ship.contact_time > 0, "gear-up landing refused")
	ship.gear_down = true
	ship.gear_extension = 1.0
	ship.velocity = -d * 55.0
	ship.simulate(STEP,body,sampler,rel,d,Vector3.ZERO)
	check(not ship.landed and ship.last_impact > 0.8, "hard landing bounces")
	ship.velocity = -d * 2.0
	ship.simulate(STEP,body,sampler,rel,d,Vector3.ZERO)
	check(ship.landed, "gentle manual landing")
	ship.free()
