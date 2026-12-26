extends "res://tests/QualityProbe.gd"
## Play through both Instant Action waves. Damage is injected after the
## opening engagement to ensure both outcomes are tested on every preset.
func until(condition: Callable, seconds: float, label: String) -> bool:
	var start := Time.get_ticks_msec()
	while not condition.call() and Time.get_ticks_msec()-start < seconds*1000.:
		await get_tree().process_frame
	var success := bool(condition.call())
	check(success,label)
	return success

func _start() -> void:
	reparent(Game)
	var battle := await launch("instant_action")
	if not battle: return
	battle._autotest = true
	await pause_for(6.5)
	for h in get_tree().get_nodes_in_group("hostiles"):
		if is_instance_valid(h) and h is EnemyShip and h.alive:
			h.take_hit(20000.,h.global_position,Vector3.FORWARD,1.,1.,1.,battle.player)
	if not await until(func():return battle.stage==1 and battle._spawn_queue.is_empty(),8.,"all reinforcements deployed"):
		finish()
		return
	await pause_for(6.4)
	battle._autotest = false
	for action in ["thrust_forward","fire_primary","fire_secondary","boost","countermeasure"]:
		Input.action_release(action)
	var kraken: CapitalShip = battle._capitals[0]
	check(kraken.alive and kraken.subs_alive("engine")==2,"live corvette with two engines")
	for h in get_tree().get_nodes_in_group("hostiles"):
		if is_instance_valid(h) and h is EnemyShip and h.alive:
			h.take_hit(20000.,h.global_position,Vector3.FORWARD,1.,1.,1.,battle.player)
	if not await until(func():return battle.hostile_fighters_alive()==0,6.,"fighter wave cleared"):
		finish()
		return
	await capture("pursuit")
	var score_before: int = battle.score
	var kills_before: int = battle.kills
	kraken.take_hit(200000.,kraken.global_position,Vector3.FORWARD,1.,1.,1.,battle.player)
	if not await until(func():return battle._debrief_panel!=null,20.,"debrief visible"):
		finish()
		return
	check(battle.over and battle.victory and get_tree().paused,"victory freezes world")
	var stats: Dictionary = Game.save.missions_done["instant_action"]
	check(stats.kills==battle.kills and stats.score==battle.score,"saved score matches")
	check(battle._track.path.size()>=30 and battle._track.distance>50.,"measured route")
	check(battle._track.events.size()==stats.kills,"kill positions agree")
	check(stats.kills==kills_before+1 and stats.score>=score_before+kraken.score_value,"capital score reaches report")
	await pause_for(.25)
	check(get_viewport().gui_get_focus_owner()==battle._track.menu,"victory focus")
	await capture("victory")
	get_window().size = Vector2i(960,540)
	await pause_for(.25)
	await capture("small")
	var old_id := battle.get_instance_id()
	battle._track.again.pressed.emit()
	if not await until(func():
			var scene := get_tree().current_scene
			return is_instance_valid(scene) and scene.get_instance_id()!=old_id and scene.has_method("loading_in_progress") and not scene.loading_in_progress(),48.,"replay from report"):
		finish()
		return
	battle = get_tree().current_scene
	check(not get_tree().paused and battle.score==0 and battle._track.events.is_empty(),"fresh replay")
	battle.mission_failed("The convoy did not reach the jump point.")
	if not await until(func():return battle._debrief_panel!=null,20.,"loss debrief visible"):
		finish()
		return
	await pause_for(.22)
	check(not battle.victory and get_viewport().gui_get_focus_owner()==battle._track.again,"failure focus")
	check(stats==Game.save.missions_done["instant_action"],"lost attempt leaves record")
	await capture("loss")
	await tap("pause")
	await until(func():
		var scene := get_tree().current_scene
		return is_instance_valid(scene) and scene.has_method("_show_explore") and not scene._initializing,45.,"escape returns to menu")
	check(not get_tree().paused,"menu clock restored")
	finish()
