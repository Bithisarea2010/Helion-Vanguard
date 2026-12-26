extends Node3D
## Route planning + fixed-step integration, including origin changes in transit.
var passed := 0
var failed := 0
const STEP := 1.0 / 60.0

func check(result: bool, label: String) -> void:
	if result:
		passed += 1
	else:
		failed += 1
		push_error("[TRANSFER] " + label)

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	for a in 3:
		for b in 3:
			if a == b: continue
			_route(a,b)
	# Launch on the far hemisphere with the departure planet between
	# ship and target. A direct segment would intersect its surface.
	_route(0,1,true)
	_route(1,2,true)
	_route(2,0,true)
	await get_tree().create_timer(.25).timeout
	await Game.finish_benchmark()
	print("[TRANSFER] pass=%d fail=%d" % [passed, failed])
	get_tree().quit(int(failed > 0))

func _route(a: int, b: int, occulted := false) -> void:
	var nav := TransferNavigator.new()
	var frame := OriginFrame.new()
	var bodies: Array[ExpeditionBody] = []
	var ship := ExploreShip.new()
	add_child(ship)
	ship.setup("vanguard")
	var roots: Array[Node3D] = [ship]
	for i in 3:
		var body := ExpeditionBody.new()
		body.definition = ExploreWorld.WORLDS[i]
		body.sampler = PlanetSampler.new(body.definition)
		body.position = ExploreWorld.CENTERS[i]
		bodies.append(body)
		roots.append(body)
		add_child(body)
	var origin := bodies[a]
	var target := bodies[b]
	var id := origin.definition.id + " to " + target.definition.id
	var d := origin.definition.arrival_direction()
	if occulted:
		d = (origin.position-target.position).normalized()
		id += " (occulted)"
	ship.position = origin.position + d * (origin.definition.radius + origin.definition.orbit_height())
	frame.rebase(ship, roots)
	ship.landed = true
	check(not nav.plot(bodies,ship,b), id + " refuses a ground transfer")
	ship.landed = false
	check(nav.plot(bodies,ship,b), id + " computes safe path")
	var count := nav.waypoints.size()
	if occulted: check(count>1,id+" waypoints around globe")
	var closest := 1.0e8
	var elapsed := 0.0
	for tick in 7500:
		if not nav.active or nav.steer(ship): break
		var separation := 1.0e8
		var ref := origin
		for body in bodies:
			var height := body.position.distance_to(ship.position) - body.definition.radius
			closest = minf(closest, height - body.definition.atmosphere_height)
			if height < separation:
				ref = body
				separation = height
		ship.simulate(STEP,ref.definition,ref.sampler,ship.position-ref.position,d,Vector3.ZERO)
		frame.rebase(ship,roots)
		elapsed += STEP
	var error := (ship.position-target.position).distance_to(target.definition.arrival_direction() * (target.definition.radius+target.definition.orbit_height()))
	check(closest > 1000.,id+" no unintended entry")
	check(not nav.active and ship.autopilot==ExploreShip.Mode.MANUAL, id+" returns control")
	check(error < 9., id+" survey insertion")
	check(ship.velocity.length() < 22.,id+" arrival speed")
	check(frame.rebase_count > 60,id+" rebase history")
	print("[TRANSFER] %s waypoints=%d time=%.1fs minimum=%.1fm arrival_error=%.2fm" % [id, count, elapsed, closest, error])
	for root in roots: root.free()
