extends Node
## Source project test. Run after Godot imports the meshes.
## Godot --headless --path . tests/FleetGeometry.tscn -- --defaults
##
## Check the live combat assembly against the original hardpoint chart.
## The Blender generator checks its output before replacing production assets.
## This separately checks indexed gameplay objects and the compressed geometry.

const CHART := "res://blender_src/battle_contracts.json"
const EPS := .002
var passed := 0
var failed := 0
var hulls := 0
var mounts := 0
var parts := 0
var bores := 0
var total_triangles := 0
var surfaces := 0
var ray_count := 0
var kinetic_count := 0
var compound_parts := 0
var kills := 0
var killer_id := 0
var breakup_count := 0
var signal_killer := -1

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[FLEET_TEST] "+label)

func _run() -> void:
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CHART))
	for key: String in spec:
		await _vessel(key, spec[key])
		await get_tree().process_frame
	_check(hulls==11 and mounts==41 and parts==34 and bores==4, "incomplete fleet")
	_check(kinetic_count==mounts+parts and ray_count>=166, "incomplete direct-fire coverage")
	print("[FLEET_TEST] pass=%d fail=%d hulls=%d turrets=%d systems=%d bores=%d triangles=%d surfaces=%d" %
			[passed, failed, hulls, mounts, parts, bores, total_triangles, surfaces])
	print("[FLEET_TEST] direct rays=%d ballistic targets=%d hull pieces=%d" %
			[ray_count, kinetic_count, compound_parts])
	await Game.finish_benchmark()
	get_tree().quit(0 if failed==0 else 1)

func _xyz(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

func _pose(spec: Dictionary) -> Transform3D:
	var q: Array = spec.get("rotation", [0,0,0,1])
	var basis := Basis(Quaternion(q[0],q[1],q[2],q[3]).normalized())
	return Transform3D(basis.scaled_local(_xyz(spec.get("scale",[1,1,1]))),
			_xyz(spec.get("translation",[0,0,0])))

func _matches(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_to(b.origin)<EPS and a.basis.x.distance_to(b.basis.x)<EPS \
			and a.basis.y.distance_to(b.basis.y)<EPS and a.basis.z.distance_to(b.basis.z)<EPS

func _collision(root: Node3D, box: AABB) -> bool:
	if root.position.distance_to(box.get_center())>EPS: return false
	var body := root as CollisionObject3D
	var bounds := AABB()
	for owner_idx in body.get_shape_owners():
		for i in body.shape_owner_get_shape_count(owner_idx):
			var shape := body.shape_owner_get_shape(owner_idx, i)
			if shape is BoxShape3D:
				return shape.size.distance_to(box.size)<EPS
			if not shape is ConvexPolygonShape3D: return false
			for point in shape.points:
				bounds = bounds.expand(point)
	return bounds.size.distance_to(box.size)<EPS and bounds.get_center().length()<EPS

func _compound(ship: CapitalShip, box: AABB) -> bool:
	var count := 0
	for owner_idx in ship.get_shape_owners():
		for i in ship.shape_owner_get_shape_count(owner_idx):
			var piece := ship.shape_owner_get_shape(owner_idx, i) as ConvexPolygonShape3D
			if piece == null or piece.points.size()>192: return false
			count += 1
			for p in piece.points:
				if not box.grow(.03).has_point(p): return false
	compound_parts += count
	return count>=8 and count<=60

## Use the same first-hit query as beams, ballistic rounds and missile sweeps.
## No exclusions, target redirection, shooter assistance or special ray masks.
func _shot(ship: CapitalShip, aim: Vector3, approach: Vector3, expected: Node, label: String) -> void:
	var axis := approach.normalized()
	var start := ship.to_global(aim + axis*850.)
	var end := ship.to_global(aim - axis*500.)
	var query := PhysicsRayQueryParameters3D.create(start,end)
	var hit := ship.get_world_3d().direct_space_state.intersect_ray(query)
	var contact := hit.get("collider") as Node
	var name_hit := "clear"
	if contact == ship:
		name_hit = "armour"
	elif contact is Turret:
		name_hit = "gun "+str(ship.turrets.find(contact))
	elif contact is Subsystem:
		name_hit = str(contact.mesh_node.name)
	ray_count += 1
	_check(contact==expected,ship.cap_id+" "+label+" from "+str(approach)+" hit "+name_hit)

func _direct_fire(ship: CapitalShip) -> void:
	var lanes: Dictionary[Subsystem,Vector3] = {}
	for gun in ship.turrets:
		var side := Vector3.UP*signf(gun.position.y)
		_shot(ship,gun.position,side,gun,"gun "+str(ship.turrets.find(gun)))
		lanes[gun as Subsystem] = side
	for system: Subsystem in ship.subsystems:
		var side := Vector3.UP
		var label := str(system.mesh_node.name)
		if system.kind=="engine" or (system.kind=="hangar" and ship.cap_id=="bastion"):
			side = Vector3.BACK
		elif system.kind=="reactor" or (system.kind=="launcher" and ship.cap_id=="sovereign"):
			side = Vector3.DOWN
		if ship.cap_id=="sovereign" and system.kind=="reactor":
			# From directly below, turret 7 guards the middle. Oblique shots
			# aimed at the same target centre intercept its toroidal jacket.
			_shot(ship,system.position,Vector3.DOWN,ship.turrets[7],"central guard")
			side = Vector3(0,-1,.91)
		lanes[system] = side.normalized()
		for offset: float in [-.16,0.,.16]:
			_shot(ship,system.position,side+Vector3.RIGHT*offset,system,label)
	# Exercise the other half of the contract. Armour blocks the hidden
	# launchers and reactors, but the space under a fin is free.
	_shot(ship,Vector3.ZERO,Vector3.LEFT,ship,"port hull")
	_shot(ship,Vector3.ZERO,Vector3.RIGHT,ship,"starboard hull")
	match ship.cap_id:
		"bastion":
			_shot(ship,ship.reactor.position,Vector3.UP,ship,"shielded core")
			_shot(ship,Vector3(55,14,-55),Vector3.DOWN,ship,"shielded silo")
			_shot(ship,Vector3(54,0,20),Vector3.DOWN,null,"gap between trusses")
		"sovereign":
			_shot(ship,ship.reactor.position,Vector3.UP,ship,"shielded core")
			_shot(ship,Vector3(0,-12,-30),Vector3.UP,ship,"shielded launcher")
			_shot(ship,Vector3(33,0,43),Vector3.DOWN,null,"gap between fins")
		"warden":
			_shot(ship,Vector3(0,7.6,-30),Vector3.DOWN,ship,"shielded launcher")
		"leviathan":
			_shot(ship,Vector3(-56,0,-13),Vector3.UP,null,"open gantry")

	await _ballistics(ship,lanes)

func _ballistics(ship: CapitalShip, lanes: Dictionary[Subsystem,Vector3]) -> void:
	# Fire real, non-piercing rounds at the aim points from 420 m away.
	# First deplete pooled shields exactly, with no overflow into a part.
	var guns := Projectiles.new()
	var shooter := Node3D.new()
	add_child(guns)
	add_child(shooter)
	var round_spec := {"spread":0., "speed":1200., "range":950., "size":1., "color":Color.WHITE,
			"dmg":15., "pen":1., "sh":1., "hu":1.}
	if ship.shieldgens_alive>0:
		var probe := ship.subsystems[0] as Subsystem
		var axis := ship.global_basis * lanes[probe]
		round_spec.dmg = ship.shield_pool
		guns.fire_bullet(shooter,probe.global_position+axis*420.,-axis,round_spec,
				Combatant.TEAM_FRIEND,Vector3.ZERO)
		for _frame in 24: await get_tree().physics_frame
		_check(is_zero_approx(ship.shield_pool) and probe.hp==probe.hp_max,
				ship.cap_id+" shield absorbed calibration shot")
		round_spec.dmg = 15.
	for target: Subsystem in lanes:
		var axis := ship.global_basis * lanes[target]
		guns.fire_bullet(shooter,target.global_position+axis*420.,-axis,round_spec,
				Combatant.TEAM_FRIEND,Vector3.ZERO)
	for _frame in 24: await get_tree().physics_frame
	for target: Subsystem in lanes:
		_check(is_equal_approx(target.hp,target.hp_max-15.),
				ship.cap_id+" one direct hit at "+target.display_name+" "+str(target.position))
		kinetic_count += 1
	_check(guns._active.is_empty() and ship.hull==ship.hull_max,ship.cap_id+" all rounds intercepted")
	if ship.cap_id=="sovereign":
		# When the centre gun is removed, a straight shot reaches the
		# load-bearing hub. Confirm that there is no invisible blocker.
		var guard := ship.turrets[7]
		var axis := ship.global_basis * Vector3.DOWN
		round_spec.dmg = guard.hp
		guns.fire_bullet(shooter,guard.global_position+axis*420.,-axis,round_spec,
				Combatant.TEAM_FRIEND,Vector3.ZERO)
		for _frame in 24: await get_tree().physics_frame
		_check(not guard.alive and guard.collision_layer==0,"ventral gun removed")
		_shot(ship,ship.reactor.position,Vector3.DOWN,ship.reactor,"exposed reactor hub")
	guns.free()
	if ship.cap_id in ["bastion","sovereign"]:
		await _death_sequence(ship,shooter)
	else:
		shooter.free()

func on_kill(victim: Node, killer: Node) -> void:
	kills += 1
	killer_id = killer.get_instance_id() if is_instance_valid(killer) else 0
	# A second hit or callback in the same tick cannot award a second kill.
	if kills==1: (victim as CapitalShip).die(killer)

func _on_died(killer: Node) -> void:
	signal_killer = killer.get_instance_id() if is_instance_valid(killer) else 0

func _on_breakup(_ship: CapitalShip) -> void:
	breakup_count += 1

func _death_sequence(ship: CapitalShip, shooter: Node3D) -> void:
	kills = 0
	killer_id = 0
	breakup_count = 0
	signal_killer = -1
	ship.died.connect(_on_died)
	ship.capital_destroyed.connect(_on_breakup)
	ship.set_physics_process(true)
	for gun in ship.turrets:
		if gun.alive: gun.set_physics_process(true)
	# Test both lethal paths. The recording callback must finish before the
	# campaign director can observe a dead vessel and save the score.
	if ship.cap_id=="sovereign":
		ship.reactor.take_hit(ship.reactor.hp,ship.reactor.global_position,
				Vector3.UP,1.,1.,1.,shooter)
	else:
		ship.take_hit(ship.hull_max*10.,ship.global_position,Vector3.LEFT,1.,1.,1.,shooter)
	_check(kills==1 and killer_id==shooter.get_instance_id(),ship.cap_id+" immediate kill credit")
	_check(ship.dying and not ship.alive and not ship.targetable and
			not ship.is_physics_processing() and ship.collision_layer==0,ship.cap_id+" retired hull")
	_check(breakup_count==0 and ship._model!=null,ship.cap_id+" breakup still pending")
	for sub in ship.subsystems+ship.turrets:
		_check(not sub.alive and not sub.is_physics_processing() and sub.collision_layer==0,
				ship.cap_id+" retired "+sub.display_name)
	ship.die(shooter)
	# A wingman might be lost during the delay. Exercise both outcomes.
	if ship.cap_id=="sovereign":
		shooter.free()
	await get_tree().physics_frame
	_shot(ship,Vector3.ZERO,Vector3.LEFT,null,"no lingering hit boxes")
	await get_tree().create_timer(3.6).timeout
	var wrecks := get_tree().get_nodes_in_group("wrecks")
	_check(signal_killer==(killer_id if is_instance_valid(shooter) else 0),
			ship.cap_id+" delayed signal revalidates the attacker")
	if is_instance_valid(shooter): shooter.free()
	_check(kills==1 and breakup_count==1 and ship._model==null and wrecks.size()==1,
			ship.cap_id+" one award and one delayed wreck")
	for wreck in wrecks: wreck.queue_free()

func _vessel(key: String, spec: Dictionary) -> void:
	var path := "res://assets/models/"+key+".glb"
	var item := (load(path) as PackedScene).instantiate() as Node3D
	var id := key.get_slice("_",1)
	var ship: CapitalShip
	var n_guns := 0
	var n_systems := 0
	var mesh_faces := PackedVector3Array()
	var sockets := PackedVector3Array()
	var face_count := 0
	var draw_count := 0
	hulls += 1
	if not key.begins_with("enemy_"):
		ship = CapitalShip.new()
		add_child(ship)
		ship.position = Vector3(238,60,-12500)
		ship.rotation.y = .43
		ship.setup(id,self,Combatant.TEAM_HOSTILE)
		# Keep real rigid and static bodies in the world. Silence the AI only.
		ship.set_physics_process(false)
		for gun: Turret in ship.turrets:
			gun.set_physics_process(false)
		await get_tree().physics_frame
	_check(item.get_child_count()==spec.size(),key+" original parts")
	var order := spec.keys()
	for i in item.get_child_count():
		var piece := item.get_child(i) as Node3D
		var nm := String(piece.name)
		var label := key+"/"+nm
		_check(nm==order[i],label+" targeting order")
		var entry: Dictionary = spec[nm]
		_check(_matches(piece.transform,_pose(entry)),label+" transform")
		if nm.begins_with("MOUNT"):
			var t := ship.turrets[n_guns]
			_check(t.position.distance_to(piece.position)<EPS,label+" pivot")
			_check(t.yoke!=null and t.barrels!=null and t.yoke.is_ancestor_of(t.barrels),
					label+" articulation")
			sockets.append(piece.position)
			n_guns += 1
			continue
		var mesh := piece as MeshInstance3D
		var box := mesh.get_aabb()
		_check(box.position.distance_to(_xyz(entry.min))<EPS and box.end.distance_to(_xyz(entry.max))<EPS,
				label+" original extents")
		for s in mesh.mesh.get_surface_count():
			var fmt := (mesh.mesh as ArrayMesh).surface_get_format(s)
			_check((fmt & Mesh.ARRAY_FORMAT_COLOR)!=0 and (fmt & Mesh.ARRAY_FORMAT_TEX_UV)!=0,
					label+" UVs and contact occlusion")
			face_count += mesh.mesh.surface_get_array_index_len(s)/3
			draw_count += 1
		mesh_faces.append_array(mesh.transform * mesh.mesh.get_faces())
		box = mesh.transform * box
		if nm.begins_with("SUB_"):
			var live := ship.subsystems[n_systems] as Subsystem
			_check(_collision(live,box),label+" subsystem collider")
			_check(String(live.mesh_node.name)==nm,label+" destructible mesh")
			n_systems += 1
		elif ship:
			_check(_compound(ship,box),label+" permanent structure")
	if ship:
		_check(n_systems==ship.subsystems.size() and n_guns==ship.turrets.size(),key+" live mounts")
		for i in sockets.size():
			_check(_sweep(mesh_faces,sockets[i]),key+" clear yaw and pitch at mount "+str(i))
		await _direct_fire(ship)
		mounts += sockets.size()
		parts += n_systems
		ship.free()
	else:
		var data: Dictionary = ShipDB.ENEMIES[id]
		for muzzle: Vector3 in data.get("muzzles",[]):
			_check(_bore(mesh_faces,muzzle/data.scale),key+" barrel at "+str(muzzle))
			bores += 1
	_check(face_count<=(86000 if n_guns else 16000) and draw_count<=(50 if n_guns else 10),
			key+" geometry budget")
	total_triangles += face_count
	surfaces += draw_count
	item.free()

func _bore(faces: PackedVector3Array, point: Vector3) -> bool:
	# A complete rim at the configured firing plane must surround the muzzle.
	var hits := 0
	var quadrants := 0
	for p in faces:
		var d := p-point
		if absf(d.z)>EPS or d.length_squared()>.161*.161: continue
		quadrants |= 1 << (int(d.x>0.)+2*int(d.y>0.))
		hits += 1
	return hits>=20 and quadrants==15

func _clip(points: PackedVector3Array, level: float, above: bool) -> PackedVector3Array:
	var result := PackedVector3Array()
	if points.is_empty(): return result
	var a := points[-1]
	for b in points:
		if (a.y<level)!=(b.y<level):
			result.append(a.lerp(b,(level-a.y)/(b.y-a.y)))
		if (b.y>=level)==above: result.append(b)
		a = b
	return result

func _overlaps(points: PackedVector3Array, radius: float) -> bool:
	# Test distance to the edges and whether the axis passes through the face.
	if points.is_empty(): return false
	var positive := false
	var negative := false
	var a := Vector2(points[-1].x,points[-1].z)
	for p in points:
		var b := Vector2(p.x,p.z)
		var edge := b-a
		positive = positive or a.cross(b)>0.
		negative = negative or a.cross(b)<0.
		var t := clampf(-a.dot(edge)/maxf(1e-14,edge.length_squared()),0.,1.)
		if a.lerp(b,t).length_squared()<radius*radius: return true
		a = b
	return positive!=negative

func _sweep(faces: PackedVector3Array, pivot: Vector3) -> bool:
	# turret.glb has a 1.5 m foot and its twin barrels pivot 1.8 m up.
	# Reserve a cylinder that contains both barrels at every yaw and pitch.
	var axis := Vector3(1.,signf(pivot.y),1.)
	var contact := false
	for i in range(0,faces.size(),3):
		var a := (faces[i]-pivot)*axis
		var b := (faces[i+1]-pivot)*axis
		var c := (faces[i+2]-pivot)*axis
		if maxf(a.y,maxf(b.y,c.y))<-.07 or minf(a.y,minf(b.y,c.y))>5.18: continue
		if minf(a.x,minf(b.x,c.x))>3.36 or maxf(a.x,maxf(b.x,c.x))< -3.36: continue
		if minf(a.z,minf(b.z,c.z))>3.36 or maxf(a.z,maxf(b.z,c.z))< -3.36: continue
		if not contact:
			contact = Geometry3D.segment_intersects_triangle(Vector3.UP*.049,Vector3.DOWN*.069,a,b,c)!=null
		var tri := PackedVector3Array([a,b,c])
		if _overlaps(_clip(_clip(tri,.06,true),1.21,false),1.53): return false
		if _overlaps(_clip(_clip(tri,1.19,true),5.18,false),3.36): return false
	return contact
