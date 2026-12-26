class_name Turret
extends Subsystem
## Articulated defence turret: tracks, leads, fires; doubles as point-defence.

var battle: Node
var team := 1
var wpn_id := "e_turret"
var yoke: Node3D = null
var barrels: Node3D = null
var target: Node3D = null
var _cd := 0.0
var _burst := 0
var _retarget := 0.0
var slew := 1.8                    # rad/s
var pd_capable := true

func build(batl: Node, own_team: int, weapon := "e_turret", ship: Node3D = null) -> void:
	battle = batl
	team = own_team
	wpn_id = weapon
	owner_ship = ship
	setup("turret", 140.0, ship, "Defence Turret")
	collision_layer = 4
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.2, 3.6, 3.2)
	cs.shape = box
	cs.position.y = 1.6
	add_child(cs)
	if ResourceLoader.exists("res://assets/models/turret.glb"):
		var inst: Node3D = (load("res://assets/models/turret.glb") as PackedScene).instantiate()
		add_child(inst)
		HullMaterial.apply(inst, {
			"glow": Color(1.0, 0.3, 0.12) if team == Combatant.TEAM_HOSTILE else Color(0.4, 0.75, 1.0),
			"plate_scale": 1.6, "wear": 0.6, "grime": 0.55, "bolts": 0.8,
			"stripe_amount": 0.0, "rim_strength": 0.8,
		})
		mesh_node = inst
		yoke = inst.find_child("TurretYoke*", true, false)
		if yoke:
			barrels = yoke.find_child("TurretBarrels*", true, false)
	destroyed.connect(_on_destroyed)

func _physics_process(delta: float) -> void:
	if not alive:
		return
	_cd -= delta
	_retarget -= delta
	if _retarget <= 0.0:
		_retarget = 0.5
		_pick_target()
	if target == null or not is_instance_valid(target):
		return
	if "alive" in target and not target.alive:
		target = null
		return
	var w := ShipDB.weapon(wpn_id)
	var tvel: Vector3 = target.get_velocity() if target.has_method("get_velocity") else Vector3.ZERO
	# TurretBarrels points down local -Z. Solve lead from its actual trunnion.
	# Adding a half-turn here put the bore opposite the fire control solution.
	var pivot := barrels.global_position if barrels else global_position
	var aim := Projectiles.lead_point(pivot, Vector3.ZERO,
		target.global_position, tvel, Vector3.ZERO, w.speed)
	var local := global_basis.transposed()*(aim-pivot)
	if local.length_squared()<.001: return
	var want_yaw := atan2(-local.x,-local.z)
	var want_pitch := atan2(local.y,Vector2(local.x,local.z).length())
	if yoke: yoke.rotation.y = rotate_toward(yoke.rotation.y,want_yaw,slew*delta)
	if barrels: barrels.rotation.x = rotate_toward(barrels.rotation.x,clampf(want_pitch,-.035,1.46),slew*delta)
	if _cd>0. or local.length()>float(w.range) or want_pitch<-.035: return
	var axis := -barrels.global_basis.z if barrels else -global_basis.z
	if axis.angle_to(aim-pivot)>deg_to_rad(6.5): return
	# Alternate the two physical bores and check again at the moment of fire.
	var muzzle := barrels.to_global(Vector3(-.406 if _burst%2==0 else .406,0.,-3.23)) if barrels else pivot+axis*3.23
	if _clear(muzzle,target) and _in_arc(target):
		var dir := muzzle.direction_to(aim)
		_burst += 1
		_cd = 1.0 / w.rof
		if target is Missile:
			# point defence: chance to kill the missile
			battle.projectiles.fire_bullet(self, muzzle, dir, w, team, Vector3.ZERO)
			if randf() < 0.22:
				(target as Missile)._detonate(false)
				target = null
		else:
			battle.projectiles.fire_bullet(self, muzzle, dir, w, team, Vector3.ZERO)

func _in_arc(candidate: Node3D) -> bool:
	var pivot := barrels.global_position if barrels else global_position
	return global_basis.y.dot(pivot.direction_to(candidate.global_position))>=-.035

func _clear(origin: Vector3, candidate: Node3D) -> bool:
	var query := PhysicsRayQueryParameters3D.create(origin,candidate.global_position)
	var ignore: Array[RID] = [get_rid()]
	if owner_ship is CollisionObject3D: ignore.append(owner_ship.get_rid())
	query.exclude = ignore
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var body := hit.get("collider") as Node
	return hit.is_empty() or body==candidate or (body!=null and candidate.is_ancestor_of(body))

func _pick_target() -> void:
	var best: Node3D
	var reach := float(ShipDB.weapon(wpn_id).range)
	var best_d := reach*reach
	var eye := barrels.global_position if barrels else global_position+global_basis.y*1.8
	if pd_capable:
		for m in get_tree().get_nodes_in_group("missiles"):
			if m is Missile and m.team!=team and _in_arc(m):
				var d := global_position.distance_squared_to(m.global_position)
				if d<500.*500. and _clear(eye,m):
					target = m
					return
	var cands: Array = battle.friendly_targets() if team == Combatant.TEAM_HOSTILE else battle.hostile_targets()
	for c in cands:
		if not is_instance_valid(c) or not _in_arc(c): continue
		var d2 := eye.distance_squared_to(c.global_position)
		if d2<best_d and _clear(eye,c):
			best_d = d2
			best = c
	target = best

func _on_destroyed(_s) -> void:
	FX.explosion(battle, global_position, 1)
	if mesh_node:
		mesh_node.visible = false
	set_physics_process(false)
	collision_layer = 0
