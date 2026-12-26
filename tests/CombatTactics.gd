extends Node3D
## Deterministic exercise of the real fighter decisions, physics ray tests
## and heat deposits. Run after importing the game's actual hulls.
var passed := 0
var failed := 0
var projectiles := Projectiles.new()
var contact: Combatant
var tokens: Array = []
var requested := 0
var flares: Array = []

func friendly_targets() -> Array:
	return [contact] if contact.alive and contact.targetable else []

func hostile_targets() -> Array:
	return []

func request_attack_token(who: Node) -> bool:
	requested += 1
	if tokens.size() >= 1: return false
	tokens.append(who)
	return true

func release_attack_token(who: Node) -> void:
	tokens.erase(who)

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[TACTICS] "+label)

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	seed(52441)
	add_child(projectiles)
	contact = Combatant.new()
	add_child(contact)
	contact.freeze = true
	contact.combat_setup(100.,50.,.1,.2)
	for id: String in ShipDB.ENEMIES:
		var e := EnemyShip.new()
		add_child(e)
		e.setup(id,self)
		e.set_physics_process(false)
		e.freeze = true
		e._msl_cd = 12.
		e._avoid_timer = 4.
		contact.position = Vector3(0,0,-1840)
		requested = 0
		e._decide()
		e._steer_and_fire(.016)
		check(e.state==EnemyShip.S.PURSUE and requested==0,id+" reserves no slot at long range")
		contact.position = Vector3(0,0,-680)
		e._decide()
		check(e.state==EnemyShip.S.ATTACK and tokens==[e],id+" starts attack")
		e.ai_missile_warning(null)
		check(e.state==EnemyShip.S.EVADE and tokens.is_empty(),id+" yields on missile warning")
		e._state_t = 0.
		e._decide()
		check(e.state==EnemyShip.S.ATTACK and tokens==[e],id+" resumes after missile")
		e._pass_time = 0.
		e._decide()
		check(e.state==EnemyShip.S.BREAK and tokens.is_empty(),id+" timed break")
		e._state_t = 0.
		e._decide()
		check(e.state==EnemyShip.S.ATTACK and tokens==[e],id+" returns after break")
		e.apply_emp(3.)
		e._state_t = 0.
		e._decide()
		check(e.state==EnemyShip.S.EVADE and tokens.is_empty(),id+" holds fire to end of EMP")
		e._emp_t = 0.
		e._decide()
		check(e.state==EnemyShip.S.ATTACK,id+" returns after EMP")
		contact.position.z = -170.
		e._decide()
		check(e.state==EnemyShip.S.BREAK and tokens.is_empty(),id+" close break")
		e._state_t = 0.
		contact.position.z = -610.
		e._decide()
		contact.targetable = false
		e._decide()
		check(e.state == EnemyShip.S.PATROL and tokens.is_empty(),id+" loses dead lock")
		contact.targetable = true
		e._decide()
		e.hull = .001
		e._decide()
		if e.edef.brave < 1.:
			e._decide()
			check(e.state==EnemyShip.S.RETREAT and tokens.is_empty(),id+" holds retreat across decisions")
			e._retreat_t = 0.
			e._steer_and_fire(.016)
			e._decide()
			check(e._retreat_cool>0. and e.state==EnemyShip.S.ATTACK,id+" only one retreat per cooldown")
		e._release_token()
		e.state = EnemyShip.S.BREAK
		e._break_dir = Vector3.BACK
		e.angular_velocity = Vector3.ZERO
		e._steer_and_fire(1./60.)
		check(absf(e.angular_velocity.y)>.05 and e.angular_velocity.is_finite(),id+" turns from exactly astern")
		e._break_dir = Vector3.FORWARD
		for i in 90: e._steer_and_fire(1./60.)
		check(e.angular_velocity.length()<.001,id+" damps at alignment")
		e.civilian = true
		e._decide()
		check(e.state==EnemyShip.S.PATROL,id+" civilian stays on task")
		e.free()
	var lead := EnemyShip.new()
	add_child(lead)
	lead.setup("jackal",self)
	lead.freeze = true
	lead.set_physics_process(false)
	lead.target = contact
	contact.position = Vector3(0,0,-490)
	var occluder := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	occluder.collision_layer = 2
	occluder.add_child(shape)
	add_child(occluder)
	occluder.position = Vector3(0,0,-41)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(not lead._has_clear_shot(),"cannot shoot through a rock")
	lead._avoid_timer = 0.
	var avoid := lead._avoid(Vector3.FORWARD,.016)
	check(avoid.x>.3 and avoid.is_normalized(),"tangent escape from normal incidence")
	occluder.free()
	await get_tree().physics_frame
	lead._sight_refresh = 0.
	check(lead._has_clear_shot(),"clear sight after leaving cover")
	lead.free()
	var metal := Node3D.new()
	add_child(metal)
	metal.rotation = Vector3(.3,-.17,.77)
	var start := FX._live_impact_marks
	for size in [.41,1.48]:
		var origin := Vector3(0,2,1)
		var normal := Vector3(.8,.4,-.17).normalized()
		FX.surface_scar(metal, origin, normal, "metal", size, 1.5)
		var mark := metal.get_child(-1) as MeshInstance3D
		check(mark!=null and mark.material_override is ShaderMaterial,"alloy crater")
		check(absf(mark.global_basis.x.length()-size)<.001 and mark.global_basis.z.normalized().dot(normal)>.999,"blast scale & normal")
		var local := mark.position
		metal.position.x += 32
		metal.rotate_y(.2)
		check(mark.global_position.distance_to(metal.to_global(local))<.001,"deposit follows moving hull")
	metal.free()
	check(FX._live_impact_marks==start,"releases marks when hull exits")
	for item in get_children(): item.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	await Game.finish_benchmark()
	print("[TACTICS] pass=%d fail=%d"%[passed,failed])
	get_tree().quit(0 if failed==0 else 1)
