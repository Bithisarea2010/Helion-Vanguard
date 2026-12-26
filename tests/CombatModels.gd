extends Node3D
## Validate actual Godot transforms and imported material flags. No screenshots
## or Battle singleton required. Includes a 30 / 60 / 120 Hz pursuit comparison.
var passed := 0
var failed := 0

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	var relay := NavigationRelay.new()
	add_child(relay)
	relay.build()
	check(relay.encoder!=null and relay.status!=null, "guidance paint attached to rotor")
	relay.free()
	for id: String in ShipDB.SHIPS:
		var ship := PlayerShip.new()
		add_child(ship)
		ship.battle = ship # own the test-only trail children
		ship.ship_id = id
		ship.sdef = ShipDB.SHIPS[id]
		ship.loadout = Game.loadout_for(id)
		ship._load_model()
		var crew := ship.model_root.find_child("CombatPilot",true,false) as MeshInstance3D
		var modern := ship.model_root.find_child("CombatMk2*",true,false)!=null
		check(modern, "new airframe "+id)
		if modern:
			check(crew!=null,"crew "+id)
			if crew:
				check(crew.global_position.distance_to(CombatCrew.VISORS[id])<.001,"visor "+id)
				check(crew.mesh.get_surface_count()==9 and crew.layers==4,"seat "+id)
				for i in crew.mesh.get_surface_count():
					var mat := crew.get_active_material(i) as BaseMaterial3D
					check(mat!=null and mat.vertex_color_use_as_albedo,"colour "+id+" "+str(i))
		var rig := CameraRig.new()
		add_child(rig)
		rig.setup(ship)
		var spans: Array[float] = []
		for rate in [30.,60.,120.]:
			var dt: float = 1./rate
			for speed in [0.,float(ship.sdef.speed),-70.]:
				var low := INF
				var high := -INF
				ship.linear_velocity = Vector3.FORWARD*speed
				for frame in int(rate)*2:
					ship.position += ship.linear_velocity*dt
					rig._chase(dt)
					var at := ship.to_local(rig.global_position)
					low = minf(low,at.z-rig._tail_z)
					high = maxf(high,at.z-rig._tail_z)
				check(low>rig._standoff*.7 and high<rig._standoff+3.7,"clear carriage "+id)
				if speed>0.: spans.append(high)
		print("[COMBAT_MODELS] ",id," standoff ",rig._standoff," cruise ",spans)
		check(absf(spans.max()-spans.min())<.78,"speed invariance "+id)
		rig.free()
		ship.free()
	await Game.finish_benchmark()
	print("[COMBAT_MODELS] pass=%d fail=%d"%[passed,failed])
	get_tree().quit(0 if failed==0 else 1)

func check(ok: bool, label: String) -> void:
	if ok: passed += 1
	else:
		failed += 1
		push_error("[COMBAT_MODELS] "+label)
