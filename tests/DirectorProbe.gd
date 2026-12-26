extends "res://scripts/missions/Battle.gd"
## Cover early/late capital kills with the actual mission director. Score
## persistence and debrief presentation are deliberately suppressed.
var wins := 0
var losses := 0
var passed := 0
var failed := 0

func _ready() -> void:
	Game._hermetic = true
	set_process(false)
	set_process_input(false)
	_exercise.call_deferred()

func mission_complete() -> void:
	wins += 1

func mission_failed(_reason := "") -> void:
	losses += 1

func check(ok: bool, label: String) -> void:
	if ok: passed += 1
	else:
		failed += 1
		push_error("[DIRECTOR] "+label)

func _exercise() -> void:
	hud = HUD.new()
	add_child(hud)
	hud.process_mode = Node.PROCESS_MODE_DISABLED
	hud.hide()
	player = PlayerShip.new()
	add_child(player)
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.freeze = true
	_leviathan = CapitalShip.new()
	add_child(_leviathan)
	_leviathan.process_mode = Node.PROCESS_MODE_DISABLED
	for start in [1,2,3]:
		_sovereign = CapitalShip.new()
		add_child(_sovereign)
		_sovereign.alive = false
		stage = start
		score = 0
		wins = 0
		_dir_fleet_action(.016)
		_dir_fleet_action(.016)
		check(wins==1 and score==3000 and stage==4,"Sovereign bonus once in stage "+str(start))
		_sovereign.free()
	_leviathan.alive = false
	stage = 2
	wins = 0
	_dir_fleet_action(.016)
	check(wins==0 and losses==1,"Leviathan loss has precedence")
	mission_id = "main"
	var carrier := CapitalShip.new()
	add_child(carrier)
	carrier.process_mode = Node.PROCESS_MODE_DISABLED
	carrier.add_to_group("hostiles")
	_bastion = carrier
	for kind in ["hangar","reactor","launcher","radar","shieldgen"]:
		var part := Subsystem.new()
		carrier.add_child(part)
		part.setup(kind,200.,carrier,kind)
		carrier.subsystems.append(part)
	for item in [[6,"shieldgen"],[7,"shieldgen"],[8,"launcher"],[9,"reactor"]]:
		stage = item[0]
		invalidate_target_cache()
		var listed := priority_contacts()
		check(listed[0] is Subsystem and listed[0].kind==item[1] and listed[-1]==carrier,"chart orders stage "+str(stage))
		check(listed.size()==(3 if stage==8 else 2),"chart condenses stage "+str(stage))
	carrier.free()
	invalidate_target_cache()
	for start in [6,7,8,9]:
		_bastion = CapitalShip.new()
		add_child(_bastion)
		_bastion.alive = false
		stage = start
		score = 0
		wins = 0
		player.position = Vector3(0,0,-11500)
		_dir_main(.016)
		check(stage==10 and stage_t==0. and wins==0,"Bastion early extraction "+str(start))
		check(hud._obj_marker_pos == Vector3(0,400,-6500),"visible extraction marker "+str(start))
		player.position = hud._obj_marker_pos
		_dir_main(.016)
		_dir_main(.016)
		check(stage==11 and wins==1 and score==2500,"Bastion extraction once "+str(start))
		_bastion.free()
	var void_target := CapitalShip.new()
	add_child(void_target)
	_bastion = void_target
	void_target.free()
	stage = 7
	_dir_main(.016)
	check(stage==10,"invalidated fortress still routes to extraction")
	for item in get_children(): item.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	await Game.finish_benchmark()
	print("[DIRECTOR] pass=%d fail=%d"%[passed,failed])
	get_tree().quit(0 if failed==0 else 1)
