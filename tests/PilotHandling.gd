extends Node3D
## Deterministic mission-fighter control steps, independent of render frame rate.
var projectiles := Projectiles.new()
var passed := 0
var failed := 0

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	for id: String in ShipDB.SHIPS:
		for hz: int in [30, 60, 120]:
			_measure(id, hz)
	await _in_space()
	await Game.finish_benchmark()
	print("[PILOT] pass=%d fail=%d" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)

func _measure(id: String, hz: int) -> void:
	var ship := PlayerShip.new()
	add_child(ship)
	ship.set_physics_process(false)
	ship.sdef = ShipDB.SHIPS[id]
	ship.turn_rate_base = 1.7 * ship.sdef.turn
	var rated: float = ship.sdef.speed
	var dt := 1.0 / hz
	var label := "%s %d Hz " % [id, hz]
	Input.action_press("thrust_forward")
	for tick in hz * 6:
		ship._flight(dt)
	var cruise := -ship.linear_velocity.z
	# A quarter turn in one second, or at the hull's rated yaw if slower.
	var arc_steps := maxi(hz, ceili(.5 * PI * hz / ship.turn_rate_base))
	for tick in arc_steps:
		ship.rotation.y = .5 * PI * (tick + 1) / arc_steps
		ship._flight(dt)
	var slip := rad_to_deg(ship.linear_velocity.angle_to(-ship.global_basis.z))
	var corner_speed := ship.linear_velocity.length()
	Input.action_release("thrust_forward")
	ship.linear_velocity = -ship.global_basis.z * rated
	for tick in int(hz * 1.5):
		ship._flight(dt)
	var residual := ship.linear_velocity.length()
	ship.rotation = Vector3.ZERO
	ship.linear_velocity = Vector3.FORWARD * rated
	Input.action_press("thrust_back")
	for tick in hz:
		ship._flight(dt)
	var reversing := -ship.linear_velocity.z
	Input.action_release("thrust_back")
	Input.action_press("yaw_right")
	for tick in hz:
		ship._flight(dt)
	var full_yaw := -ship.angular_velocity.y
	Input.action_release("yaw_right")
	for tick in int(hz / 6.0):
		ship._flight(dt)
	var yaw_tail := absf(ship.angular_velocity.y / full_yaw)
	ship.steer_to(Vector2(.8, 0.))
	for tick in int(hz * .6):
		ship._flight(dt)
	var cursor := ship.mouse_offset.length()
	Input.action_press("pitch_up")
	Input.action_press("yaw_right")
	for tick in hz:
		ship._flight(dt)
	_check(absf(ship.angular_velocity.length() - ship.turn_rate_base) < .01, label + "diagonal turn limit")
	Input.action_release("pitch_up")
	Input.action_release("yaw_right")
	ship.flight_assist = false
	ship.linear_velocity = Vector3(40, 4, -18)
	var drift := ship.linear_velocity
	for tick in hz:
		ship._flight(dt)
	_check(ship.linear_velocity.distance_to(drift) < .001, label + "ballistic drift")
	_check(absf(cruise - rated) < .05, label + "rated cruise")
	_check(slip < 24.0 and corner_speed > .72 * rated, label + "powered turn")
	_check(residual < .05, label + "neutral braking")
	_check(reversing < rated * .24, label + "counter thrust")
	_check(absf(ship.turn_rate_base - full_yaw) < .01 and yaw_tail < .03, label + "yaw arrest")
	_check(cursor < .085, label + "mouse return")
	if id == "vanguard":
		print("[PILOT] %scruise %.2f of %.0f, turn slip %.2f deg at %.1f, brake %.2f, reverse %.2f m/s, yaw residual %.4f, cursor %.4f" % [label, cruise, rated, slip, corner_speed, residual, reversing, yaw_tail, cursor])
	ship.free()

func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[PILOT] " + label)

func _in_space() -> void:
	add_child(projectiles)
	var ship := PlayerShip.new()
	add_child(ship)
	var previous: bool = Game.settings.momentum_mode
	Game.settings.momentum_mode = true
	ship.setup("vanguard", self)
	Game.settings.momentum_mode = previous
	_check(not ship.flight_assist, "initial drift preference")
	for angle: float in [.19, .26, .35, .50, .7, 1., 0.]:
		var ev := InputEventJoypadMotion.new()
		ev.device = 0
		ev.axis = JOY_AXIS_LEFT_X
		ev.axis_value = angle
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		var expected := maxf(0., (angle - .25) / .75)
		_check(absf(ship._stick("yaw_right", "yaw_left") - expected) < .001, "single mapped dead zone")
	await _check_camera(ship)
	_check_drives(ship)
	ship.flight_assist = false
	var drift := Vector3(40, 4, -18)
	ship.linear_velocity = drift
	for tick in 60:
		await get_tree().physics_frame
	_check(ship.linear_velocity.distance_to(drift) < .001, "one second in the physics solver")
	# A glancing impact with a rotated ship. The lateral component is large
	# enough to exhaust a shield if counted as part of the closing speed.
	var wall := StaticBody3D.new()
	add_child(wall)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2000., 2000., 1.)
	shape.shape = box
	wall.add_child(shape)
	wall.position = ship.position + Vector3.FORWARD * 20.
	ship.rotation.y = .4
	ship.linear_velocity = Vector3(70., 0., -16.)
	for tick in 85:
		await get_tree().physics_frame
	var loss := ship.shield_max - ship.shield_front
	_check(loss > 5. and loss < 8., "single normal impact on the forward shield")
	_check(ship.shield_rear == ship.shield_max and ship.hull == ship.hull_max, "tangential speed excluded")
	print("[PILOT] 70 m/s tangential + 16 m/s normal, front shield cost %.2f, hull %.1f" % [loss, ship.hull])
	wall.free()
	ship.free()
	projectiles.free()

func _check_camera(ship: PlayerShip) -> void:
	var rig := CameraRig.new()
	add_child(rig)
	rig.setup(ship)
	rig.set_process(false)
	rig._chase(1. / 60.)
	var offset := rig.position
	rig.add_shake(1.)
	for tick in 20:
		ship.position += Vector3(.8, .25, -2.)
		rig._chase(1. / 120.)
	rig._shake = 0.
	rig._chase(1. / 120.)
	_check((rig.position - ship.position).distance_to(offset) < .001, "no chase or impact creep")
	var blocker := StaticBody3D.new()
	add_child(blocker)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40., 40., .5)
	shape.shape = box
	blocker.add_child(shape)
	blocker.position = ship.position + Vector3.BACK * (offset.z - 4.)
	await get_tree().physics_frame
	rig._chase(1. / 60.)
	_check(rig.position.z < blocker.position.z - .25, "lens clear of obstruction on first frame")
	blocker.free()
	rig.free()
	ship.cam_rig = null
	ship.position = Vector3.ZERO

func _check_drives(ship: PlayerShip) -> void:
	ship.flight_assist = true
	var wing := Combatant.new()
	add_child(wing)
	wing.linear_velocity = Vector3(-15, 20, -100)
	ship.target = wing
	ship.match_vel_target = true
	for tick in 90:
		ship._translate(1. / 60., .55, false)
	_check(ship.linear_velocity == wing.linear_velocity, "formation velocity matching")
	ship.target = null
	ship.match_vel_target = false
	wing.free()
	ship.linear_velocity = Vector3.FORWARD * 110.
	Input.action_press("thrust_forward")
	ship._translate(1. / 60., .55, false)
	_check(-ship.linear_velocity.z > 110., "resume power without braking")
	Input.action_press("boost")
	for tick in 120:
		ship._translate(1. / 60., .55, false)
	var boosted := ship.linear_velocity.length()
	_check(absf(boosted - ship.sdef.speed * ship.sdef.boost_mult) < .01, "boost speed")
	Input.action_release("boost")
	ship._translate(1. / 60., .55, false)
	_check(boosted - ship.linear_velocity.length() < 2., "bounded boost exit")
	Input.action_release("thrust_forward")
	if ship.ftl:
		ship.ftl.phase = FTLDrive.Phase.CRUISE
		var fast: Vector3 = Vector3.FORWARD * ship.sdef.speed * FTLDrive.CRUISE_MULT
		ship.linear_velocity = fast
		ship._flight(1. / 60.)
		_check(ship.linear_velocity == fast, "tunnel thrust owns cruise")
		ship.ftl.phase = FTLDrive.Phase.FALLBACK
		for tick in int(FTLDrive.FALLBACK_TIME * 60):
			ship._flight(1. / 60.)
		_check(ship.linear_velocity.length() <= ship.sdef.speed, "safe fallback before collision restore")
		ship.ftl.phase = FTLDrive.Phase.IDLE
