extends "res://tests/SortieProbe.gd"
## Rendered campaign scenario. Time gates are advanced and the ship is placed
## at checkpoints. The director chooses the next stage. Damage goes through
## the actual ships, shield pools, subsystems and kill handlers.
var op: Node
var visited := PackedInt32Array()

func at_stage(goal: int) -> bool:
	var ok := await until(func():return op.stage==goal and op._spawn_queue.is_empty(),6.,"campaign stage "+str(goal))
	if ok: visited.append(goal)
	else: finish()
	return ok

func clear_fighters() -> void:
	for enemy in get_tree().get_nodes_in_group("hostiles"):
		if is_instance_valid(enemy) and enemy is EnemyShip and enemy.alive:
			enemy.take_hit(20000.,enemy.global_position,Vector3.FORWARD,1.,1.,1.,op.player)
	await until(func():return op.hostile_fighters_alive()==0,5.,"wave destroyed")

func move_to(checkpoint: Vector3) -> void:
	# A render readback can resume after the current physics step. Move the
	# body at the start of the next simulation step so its transform sticks.
	await get_tree().physics_frame
	op.player.freeze = true
	op.player.linear_velocity = Vector3.ZERO
	op.player.global_position = checkpoint
	op.player.reset_physics_interpolation()
	await get_tree().physics_frame
	await get_tree().process_frame
	check(op.player.global_position.distance_to(checkpoint)<2.,"checkpoint "+str(checkpoint))
	op.player.freeze = false

func destroy(ship: CapitalShip, role: String) -> void:
	var count := ship.subs_alive(role)
	check(count>0,ship.cap_id+" has "+role)
	for part in ship.subsystems:
		if part.alive and part.kind==role:
			part.take_hit(12000.,part.global_position,Vector3.FORWARD,1.,1.,1.,op.player)
	check(ship.subs_alive(role)==0,"clear "+role)
	await get_tree().process_frame

func _start() -> void:
	reparent(Game)
	op = await launch("main")
	if not op: return
	if not await at_stage(0): return
	await move_to(Vector3(0,20,-3740))
	if not await at_stage(1): return
	op.stage_t = 5.
	await clear_fighters()
	if not await at_stage(2): return
	await pause_for(.3)
	check(op._convoy.size()==3 and op.hud._obj_marker_pos.distance_to(op.player.global_position)<1500.,"supply route within reach")
	for hauler in op._convoy:
		check(hauler.civilian and hauler.state==EnemyShip.S.PATROL,"convoy stays on route")
	op.player.missiles_left = 0
	op.player.cm_left = 0
	for wave in [1,2]:
		op._spawn_cd = 0.
		if not await until(func():return op._wave_no==wave and op._spawn_queue.is_empty(),6.,"convoy raid "+str(wave)):
			finish()
			return
		await clear_fighters()
	op.stage_t = 31.
	if not await at_stage(3): return
	check(op.player.missiles_left==op.player.sdef.missile_cap and op.player.cm_left==op.player.sdef.cm_count,"haulers replenish pilot")
	op.stage_t = 5.1
	await clear_fighters()
	if not await at_stage(4): return
	check(op._turret_line.size()==4,"outer defence line")
	for gun in op._turret_line:
		gun.take_hit(1000.,gun.global_position,Vector3.FORWARD,1.,1.,1.,op.player)
	if not await at_stage(5): return
	await clear_fighters()
	var corvette: CapitalShip = op._capitals[-1]
	check(corvette.cap_id=="kraken" and corvette.alive,"picket deployed")
	op.stage_t = 6.1
	corvette.take_hit(40000.,corvette.global_position,Vector3.FORWARD,1.,1.,1.,op.player)
	if not await at_stage(6): return
	await move_to(Vector3(0,0,-10500))
	if not await at_stage(7): return
	var fort: CapitalShip = op._bastion
	await tap("tactical_map")
	op.player.set_target(null)
	await tap("cycle_target")
	check(is_instance_valid(op.player.target) and op.player.target is Subsystem and op.player.target.kind=="shieldgen","scope selects generator")
	await capture("campaign-scope")
	await tap("tactical_map")
	await destroy(fort,"shieldgen")
	if not await at_stage(8): return
	check(fort.shield_pool==0. and fort.shieldgens_alive==0,"generator collapse")
	await destroy(fort,"hangar")
	op._spawn_cd = 0.
	await pause_for(.25)
	check(op.hostile_fighters_alive()==0,"hangar loss stops reinforcements")
	await destroy(fort,"radar")
	await destroy(fort,"launcher")
	if not await at_stage(9): return
	await move_to(Vector3(110,-42,-12190))
	await pause_for(.64)
	await capture("bastion")
	var score_before: int = op.score
	await destroy(fort,"reactor")
	if not await at_stage(10): return
	check(not fort.alive and op.score>=score_before+fort.score_value,"lethal hit scored before extraction")
	check(op.hud._obj_marker_pos==Vector3(0,400,-6500),"correct extraction marker")
	await pause_for(3.8)
	await capture("escape")
	await move_to(op.hud._obj_marker_pos)
	if not await at_stage(11): return
	await until(func():return op._debrief_panel!=null,20.,"campaign debrief")
	check(op.victory and op.over and op.player.alive and visited.size()==12,"campaign complete")
	check(Game.save.missions_done.has("main") and Game.save.missions_done.main.score==op.score,"final score persisted in hermetic profile")
	await pause_for(.12)
	await capture("sunfall")
	finish()
