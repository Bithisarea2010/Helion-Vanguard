extends Node3D
## Contact tests against the live physics server, separate from the Blender
## solid-geometry audit. Run once for each deployed survey variant.
var passed := 0
var failed := 0
var ship: ExploreShip
var space: PhysicsDirectSpaceState3D

func _ready() -> void:
	Game._hermetic = true
	space = get_world_3d().direct_space_state
	_run.call_deferred()

func _run() -> void:
	for id in ShipDB.SHIPS:
		ship = ExploreShip.new()
		add_child(ship)
		ship.setup(id)
		ship.gear_down = true
		ship.landed = true
		ship._move_gear(1.)
		var t0 := Time.get_ticks_usec()
		ship.contact.disembark(ship)
		var cook := (Time.get_ticks_usec()-t0)/1000.
		await get_tree().physics_frame
		await get_tree().physics_frame
		var shape := ship.contact.wing.shape as ConvexPolygonShape3D
		print("[AIRFRAME] ",id," extent ",ship.hull_bounds)
		check(ship.hull_bounds.size.x>12. and ship.hull_bounds.size.z>13.,"mesh coordinates")
		var has_material := false
		for surface: MeshInstance3D in ship.model.find_children("*","MeshInstance3D",true,false):
			if surface.mesh and surface.mesh.get_surface_count() and surface.get_surface_override_material(0)!=null:
				has_material = true
		check(has_material,"coated mesh")
		var tinted := false
		for part: MeshInstance3D in ship.pilot_pod.find_children("*","MeshInstance3D",true,false):
			for i in part.mesh.get_surface_count():
				if part.mesh.surface_get_material(i).resource_name=="Tycho | frame":
					tinted = (part.get_active_material(i) as BaseMaterial3D).vertex_color_use_as_albedo
		check(tinted,"authored launch chair pigment")
		var wingtip := Vector3.ZERO
		for point in shape.points:
			if point.x>wingtip.x: wingtip = point
		var center := ship.contact.wing.position
		# The old box ended at 1.75 m either side. Fire through the
		# actual outboard support point slightly inboard of the silhouette.
		var probe := wingtip*.91+center
		check(absf(wingtip.x+center.x-ship.hull_bounds.end.x)<.25,"wing bounds")
		check(ray(probe+Vector3.UP*15.,probe+Vector3.DOWN*15.,1),"wingtip swept contact")
		check(ray(Vector3(-16,.1,0),Vector3(16,.1,0),AirframeContact.OUTSIDE),"pressure shell solid")
		for strut in ship.gear_parts:
			var p := strut.position
			p.y = -2.54
			check(ray(p+Vector3.FORWARD,p+Vector3.BACK,AirframeContact.OUTSIDE),"strut solid")
		var capsule := CapsuleShape3D.new()
		capsule.height = 1.75
		capsule.radius = .28
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = capsule
		query.collision_mask = AirframeContact.OUTSIDE
		var clear := true
		for j in 35:
			var p := Vector3(0.,-.10,5.52+j*.235)
			p.y -= maxf(0.,p.z-6.02)*.32
			query.transform = Transform3D(Basis.IDENTITY,p)
			if not space.intersect_shape(query,1).is_empty():
				print("[AIRFRAME] ",id," blocked at ",p)
				clear = false
				break
		check(clear,"boarding corridor clear")
		var vent_count := 2*ExploreShip.DRIVE_PORTS[id].size() as int
		check(vent_count==4 if id in ["aegis","hammer","paladin"] else vent_count==2,"installed drives")
		check(not ship.contact.envelope.samples.is_empty() and ship.contact.envelope.build(Vector3.BACK)!=null,"aerodynamic outline")
		print("[AIRFRAME] %s / %d supports / %.1f ms shell / tip %.2f m"%[id,shape.points.size(),cook,wingtip.x+center.x])
		ship.contact.embark()
		await get_tree().physics_frame
		check(not ray(Vector3(-16,.1,0),Vector3(16,.1,0),AirframeContact.OUTSIDE),"exterior inactive while flying")
		ship.free()
	await Game.finish_benchmark()
	print("[AIRFRAME] pass=%d fail=%d"%[passed,failed])
	get_tree().quit(0 if failed==0 else 1)

func ray(a: Vector3,b: Vector3,layer: int) -> bool:
	var query := PhysicsRayQueryParameters3D.create(a,b,layer)
	return not space.intersect_ray(query).is_empty()

func check(ok: bool, test: String) -> void:
	if ok: passed += 1
	else:
		failed += 1
		push_error("[AIRFRAME] "+ship.ship_id+" "+test)
