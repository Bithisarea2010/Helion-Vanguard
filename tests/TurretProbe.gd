extends Node3D
## Use the same hardpoints, articulated GLB and bullet pool that Battle loads.
## The capital is rotated to catch any world-up assumptions in ventral mounts.
const SOCKETS := {
	"kraken":Vector2i(3,2), "carrier":Vector2i(4,0), "bastion":Vector2i(8,10),
	"leviathan":Vector2i(10,10), "sovereign":Vector2i(8,6),
	"warden":Vector2i(5,4), "talon":Vector2i(3,2)
}
var passed := 0
var failed := 0
var projectiles := Projectiles.new()
var dummy: Node3D

func friendly_targets() -> Array:
	return [dummy]

func hostile_targets() -> Array:
	return []

func check(ok: bool, label: String) -> void:
	if ok: passed += 1
	else:
		failed += 1
		push_error("[TURRET] "+label)

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	dummy = Node3D.new()
	add_child(dummy)
	for id: String in CapitalShip.CAPS:
		var ship := CapitalShip.new()
		add_child(ship)
		ship.rotation = Vector3(.28,-.43,1.08)
		ship.setup(id,self,Combatant.TEAM_HOSTILE)
		ship.process_mode = Node.PROCESS_MODE_DISABLED
		ship.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
		for mount: Turret in ship.turrets:
			mount.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
		await get_tree().physics_frame
		await get_tree().physics_frame
		check(Vector2i(ship.turrets.size(),ship.subsystems.size())==SOCKETS[id],"hardpoints on "+id)
		var total := 0
		for index in ship.turrets.size():
			var mount := ship.turrets[index]
			var key := "%s %d "%[id,index]
			var normal := ship.global_basis.y*signf(mount.position.y)
			check(mount.global_basis.y.dot(normal)>.999,key+"faces open space")
			check(mount.barrels!=null and mount.yoke!=null,key+"articulated joint")
			if not mount.barrels: continue
			var flank := -1. if index%2==0 else 1.
			dummy.global_position = mount.global_position+normal*398.+ship.global_basis.x*flank*350.-ship.global_basis.z*85.
			projectiles._active.clear()
			mount._pick_target()
			check(mount.target==dummy,key+"automatic acquisition")
			mount._retarget = 10.
			for i in 190: mount._physics_process(1./60.)
			var to := mount.barrels.global_position.direction_to(dummy.global_position)
			var angle := rad_to_deg((-mount.barrels.global_basis.z).angle_to(to))
			check(angle<1.,key+"slew error %.1f degrees"%angle)
			check(not projectiles._active.is_empty(),key+"tracks and fires")
			if not projectiles._active.is_empty():
				var first: Dictionary = projectiles._active[0]
				var offset: float = (first.pos-mount.barrels.global_position).length()
				check(offset>3.1 and offset<3.75,key+"muzzle at bore")
				check(first.vel.normalized().dot(to)>.99,key+"round leaves in correct hemisphere")
				total += projectiles._active.size()
			if index==0:
				var barrier := StaticBody3D.new()
				var block := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = Vector3.ONE*50.
				block.shape = box
				barrier.add_child(block)
				add_child(barrier)
				barrier.global_position = mount.global_position.lerp(dummy.global_position,.5)
				await get_tree().physics_frame
				await get_tree().physics_frame
				mount._cd = 0.
				mount._physics_process(.03)
				check(mount._cd<=0.,key+"blocked bore holds fire")
				mount._pick_target()
				check(mount.target==null,key+"cover prevents acquisition")
				barrier.free()
			dummy.global_position = mount.global_position-normal*500.+ship.global_basis.x*680.
			mount._pick_target()
			check(mount.target==null,key+"ignores target below own deck")
		print("[TURRET] ",id," ",ship.turrets.size()," turrets, ",total," rounds")
		ship.free()
	projectiles.free()
	await Game.finish_benchmark()
	print("[TURRET] pass=%d fail=%d"%[passed,failed])
	get_tree().quit(0 if failed==0 else 1)
