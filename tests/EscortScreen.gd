extends Node3D
## Direct fighter decisions plus a moving RigidBody3D with real line-of-sight
## queries. Only target lists and the one-slot engagement director are fixtures.

class Pilot extends Combatant:
	var sdef := {"stealth":0.}
	var target: Node3D

var passed := 0
var failed := 0
var projectiles := Projectiles.new()
var contacts: Array = []
var slot: Node
var pilot: Pilot

func friendly_targets() -> Array:
	return contacts

func hostile_targets() -> Array:
	return []

func request_attack_token(who: Node) -> bool:
	if is_instance_valid(slot) and slot!=who: return false
	slot = who
	return true

func release_attack_token(who: Node) -> void:
	if slot==who: slot = null

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[SCREEN] "+label)

func _fighter(index: int) -> EnemyShip:
	var e := EnemyShip.new()
	e.formation_index = index
	add_child(e)
	e.setup("razor",self)
	e._msl_cd = 60.
	e.set_physics_process(false)
	e.freeze = true
	return e

func _rock(at: Vector3, size: Vector3) -> StaticBody3D:
	var rock := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	rock.collision_layer = 2
	rock.add_child(shape)
	rock.position = at
	add_child(rock)
	return rock

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	seed(37921)
	add_child(projectiles)
	pilot = Pilot.new()
	add_child(pilot)
	pilot.freeze = true
	pilot.combat_setup(100.,50.,.1,.2)
	pilot.add_to_group("player")
	contacts.append(pilot)
	await _bypass()
	await _flight(0)
	await _flight(1)
	await _formation()
	_escort()
	for item in get_children(): item.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	await Game.finish_benchmark()
	print("[SCREEN] pass=%d fail=%d"%[passed,failed])
	get_tree().quit(0 if failed==0 else 1)

func _bypass() -> void:
	var e := _fighter(0)
	var rock := _rock(Vector3(0,0,-200),Vector3(62,500,40))
	var port := _rock(Vector3(-90,0,-40),Vector3(48,100,56))
	pilot.position = Vector3(0,0,-650)
	await get_tree().physics_frame
	await get_tree().physics_frame
	e._decide()
	check(e.state==EnemyShip.S.ATTACK and slot==e,"fighter gets first turn")
	for i in 12: e._physics_process(1./60.)
	check(e.state==EnemyShip.S.ATTACK,"brief occlusion does not change the attack")
	for i in 14: e._physics_process(1./60.)
	check(e.state==EnemyShip.S.FLANK and e._flank_point.x>0.,"takes the clear side")
	check(slot==null and projectiles._active.is_empty(),"yields turn without firing through rock")
	e._decide()
	check(e.state==EnemyShip.S.FLANK,"does not abandon manoeuvre immediately")
	check(request_attack_token(self),"another ship can use the firing slot")
	e.position = e._flank_point
	e._flank_commit = 0.
	e._sight_refresh = 0.
	await get_tree().physics_frame
	e._decide()
	check(e.state==EnemyShip.S.PURSUE and slot==self,"respects cap after clearing the stone")
	release_attack_token(self)
	e._decide()
	check(e.state==EnemyShip.S.ATTACK and slot==e,"reacquires with a fresh slot")
	e.position = Vector3.ZERO
	var wall := _rock(Vector3(0,0,-200),Vector3(1100,1100,50))
	await get_tree().physics_frame
	await get_tree().physics_frame
	e._sight_refresh = 0.
	check(not e._has_clear_shot(),"second pass occluded")
	e._flank()
	check(e.state==EnemyShip.S.BREAK and slot==null,"no route leads to bounded break")
	e.free()
	port.free()
	rock.free()
	wall.free()
	await get_tree().physics_frame

func _flight(index: int) -> void:
	var e := _fighter(index)
	var side := -1. if index==0 else 1.
	var rock := _rock(Vector3(0,0,-250),Vector3(62,420,50))
	e.freeze = false
	if index==0: e.linear_velocity = Vector3.FORWARD*e.edef.speed
	e.set_physics_process(true)
	var committed := false
	var clear := false
	var fired := false
	var crossed := false
	for i in 360:
		await get_tree().physics_frame
		if e.state==EnemyShip.S.FLANK: committed = true
		if committed and e.position.x*side>31.: crossed = true
		if committed and e.state==EnemyShip.S.ATTACK and e._clear_shot: clear = true
		if not projectiles._active.is_empty():
			fired = true
			break
	check(committed and crossed,"rigid body turns out around obstacle on assigned side")
	check(clear and fired,"live attack resumes after clearing cover")
	projectiles._active.clear()
	e._release_token()
	e.free()
	rock.free()
	await get_tree().physics_frame

func _formation() -> void:
	var lead := Combatant.new()
	add_child(lead)
	lead.freeze = true
	lead.team = Combatant.TEAM_HOSTILE
	lead.velocity_hint = Vector3(0,0,-62)
	pilot.position = Vector3(0,0,-8000)
	var guards: Array[EnemyShip] = []
	for index in 2:
		var e := _fighter(index)
		e.position = Vector3(e._reserve_side*165.,60.,50.)
		e.escort = lead
		e.freeze = false
		e.set_physics_process(true)
		guards.append(e)
	for i in 660:
		await get_tree().physics_frame
		lead.position += lead.velocity_hint/60.
	for guard in guards:
		var offset := guard.position-lead.position
		check(offset.x*guard._reserve_side>75. and offset.z< -75.,"holds forward screen")
		check(guard.linear_velocity.distance_to(lead.velocity_hint)<6.,"matches cruising bomber")
		guard.free()
	lead.free()
	await get_tree().physics_frame

func _escort() -> void:
	var lead := Combatant.new()
	add_child(lead)
	lead.freeze = true
	lead.team = Combatant.TEAM_HOSTILE
	lead.velocity_hint = Vector3(0,0,-60)
	var e := _fighter(0)
	e.escort = lead
	pilot.position = Vector3(0,0,-1530)
	pilot.velocity_hint = Vector3(0,0,-120)
	e._decide()
	check(e.state==EnemyShip.S.ESCORT and not e.target,"guard ignores retreating pilot")
	e._steer_and_fire(.016)
	check(e.angular_velocity.y>0.,"left-hand guard screens on port")
	var other := _fighter(1)
	other.escort = lead
	other._decide()
	other._steer_and_fire(.016)
	check(other.angular_velocity.y<0.,"right-hand guard screens on starboard")
	other.free()
	pilot.velocity_hint = Vector3(0,0,180)
	e._decide()
	check(e.state==EnemyShip.S.PURSUE and e.target==pilot and not slot,"intercepts closing pilot early")
	pilot.sdef.stealth = .82
	e._decide()
	check(e.state==EnemyShip.S.ESCORT and not e.target,"prediction respects stealth")
	pilot.sdef.stealth = 0.
	pilot.position.z = -700.
	var carrier := Combatant.new()
	add_child(carrier)
	carrier.freeze = true
	carrier.is_capital = true
	carrier.position.z = -560.
	contacts.append(carrier)
	pilot.target = lead
	e._decide()
	check(e.state==EnemyShip.S.ATTACK and e.target==pilot and slot==e,"guards bomber ahead of attacking carrier")
	contacts.erase(carrier)
	carrier.free()
	pilot.velocity_hint = Vector3(0,0,-135)
	pilot.position.z = -1100.
	e._decide()
	check(e.target==pilot,"tracking tolerates small changes near the boundary")
	pilot.position.z = -2020.
	e._decide()
	check(e.state==EnemyShip.S.ESCORT and not slot,"returns to formation after disengagement")
	pilot.position.z = -3400.
	lead.free()
	e._decide()
	e._steer_and_fire(.016)
	check(e.state==EnemyShip.S.PURSUE and e.target==pilot and e.angular_velocity.is_finite(),
			"surviving guard reengages after loss of bomber")
