extends Node3D
## Repeatable pilot inputs in a local tangent frame with the real force model.
var body: PlanetDefinition = preload("res://data/explore/elysian.tres")
var ground := PlanetSampler.new(body)
var up := body.survey_direction.normalized()
var site := PlanetDefinition.tangent_frame(up)
var ship: ExploreShip
var origin: Vector3
var dt := 1./60.
var passed := 0
var failed := 0

func check(ok: bool, label: String) -> void:
	if ok: passed += 1
	else:
		failed += 1
		push_error("[HANDLING] "+label)

func reset_ship(alt := 15500., id := "vanguard") -> void:
	for action in ["thrust_forward","thrust_back","strafe_right","move_up","move_down","roll_right","pitch_up","exp_brake","boost","yaw_right","exp_slide_left","exp_slide_right"]:
		Input.action_release(action)
	if ship: ship.free()
	ship = ExploreShip.new()
	add_child(ship)
	ship.setup(id)
	ship.basis = site
	ship.pitch = 0.
	origin = up*(body.radius+alt)

func advance(n: int, wind := Vector3.ZERO) -> void:
	for i in n: ship.simulate(dt,body,ground,origin+ship.position,up,wind)

func bearing() -> float:
	return rad_to_deg(site.z.angle_to(ship.basis.z))

func _ready() -> void:
	Game._hermetic = true
	run.call_deferred()

func run() -> void:
	reset_ship()
	Input.action_press("thrust_forward")
	advance(120)
	var speed := ship.velocity.length()
	var coast := ship.position
	Input.action_release("thrust_forward")
	advance(240)
	print("[MEASURE] thrust2=%.2f coasting4=%.2f speed4=%.2f"%[speed,ship.position.distance_to(coast),ship.velocity.length()])
	check(speed>150. and speed<185.,"accelerates to cruise without overshoot")
	check(ship.position.distance_to(coast)<120. and ship.velocity.length()<.05,"assisted release settles")
	reset_ship()
	Input.action_press("strafe_right")
	advance(6)
	var first := bearing()
	advance(24)
	var at_release := bearing()
	Input.action_release("strafe_right")
	advance(60)
	print("[MEASURE] yaw100ms=%.2f yaw500ms=%.2f yaw_release_overrun=%.2f"%[first,at_release,bearing()-at_release])
	check(first>3. and at_release>35. and at_release<45.,"responsive initial turn")
	check(absf(bearing()-at_release)<5.,"damped turn release")
	reset_ship()
	ship.velocity = -ship.basis.z*120.
	Input.action_press("thrust_forward")
	Input.action_press("exp_brake")
	ship.arrest()
	advance(60)
	print("[MEASURE] brake_against_thrust=%.2f distance=%.2f"%[ship.velocity.length(),ship.position.length()])
	check(ship.velocity.length()<.05 and ship.position.length()<28.,"brake overrides thrust")
	Input.action_release("exp_brake")
	advance(15)
	check(ship.velocity.length()<.05,"no surge from already held thrust")
	Input.action_release("thrust_forward")
	advance(2)
	Input.action_press("thrust_forward")
	advance(15)
	check(ship.velocity.length()>15.,"fresh throttle re-engages")
	reset_ship()
	Input.action_press("thrust_forward")
	advance(120)
	Input.action_press("strafe_right")
	advance(60)
	var slip := rad_to_deg(ship.velocity.angle_to(-ship.basis.z))
	Input.action_release("strafe_right")
	advance(60)
	print("[MEASURE] turn_slip=%.2f slip_one_second_later=%.2f"%[slip,rad_to_deg(ship.velocity.angle_to(-ship.basis.z))])
	check(slip>2. and slip<28. and rad_to_deg(ship.velocity.angle_to(-ship.basis.z))<1.,"bank carries momentum then aligns")
	reset_ship(ground.height(up)+25.)
	advance(480,site.x*22.)
	print("[MEASURE] wind_drift_8s=%.3f"%ship.position.length())
	check(ship.position.length()<.05,"assisted hover counters low speed wind")
	for hz: int in [30,60,120]:
		dt = 1./float(hz)
		reset_ship()
		for i in roundi(hz*.5):
			ship.handling.add_motion(Vector2(180./hz,0.),1.)
			advance(1)
		advance(roundi(hz*.5))
		check(absf(bearing()-rad_to_deg(.00255*90.))<.15,"gesture travel at %d Hz"%hz)
		reset_ship()
		ship.velocity = -site.z*120.
		ship.arrest()
		advance(hz)
		check(ship.velocity.length()<.05 and absf(ship.position.length()-26.)<1.3,"stopping distance at %d Hz"%hz)
		reset_ship()
		ship.assist = false
		ship.velocity = -site.z*100.
		advance(hz)
		check(ship.velocity.dot(-site.z)>99. and ship.velocity.dot(up)<-3.,"inertial momentum and gravity at %d Hz"%hz)
		Input.action_press("roll_right")
		advance(hz)
		check(ship.basis.y.dot(up)<-.4,"unrestricted body roll at %d Hz"%hz)
		reset_ship()
		Input.action_press("exp_slide_right")
		advance(hz)
		check(ship.velocity.dot(site.x)>60. and bearing()<.2,"translate without turning at %d Hz"%hz)
		reset_ship()
		Game.settings.invert_y = true
		Input.action_press("pitch_up")
		advance(roundi(hz*.5))
		check(ship.pitch<-.5,"invert pitch at %d Hz"%hz)
		Game.settings.invert_y = false
	reset_ship()
	print("[HANDLING] pass=%d fail=%d"%[passed,failed])
	await Game.finish_benchmark()
	get_tree().quit(1 if failed else 0)
