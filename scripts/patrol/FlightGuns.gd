extends Node3D
## Bridge between the spherical flight model and the weapons used in fleet
## operations. The container stays at the origin for the tracer MultiMesh.
signal confirmed(kill: bool, label: String)
signal incoming(damage: float, point: Vector3)
signal disabled(label: String)
const HOSTILE_LAYER := 1 << 10

# Present just one receiver to the shared beam, splash and ray queries. The
# wing still owns health, AI and break-up. A lethal hit retires this shape
# immediately, even when two rays arrive in the same physics tick.
class Receiver extends StaticBody3D:
	var team := Combatant.TEAM_HOSTILE
	var alive := true
	var rack: Node
	var craft: Node3D

	func get_velocity() -> Vector3:
		return craft.velocity if alive and is_instance_valid(craft) else Vector3.ZERO

	func take_hit(damage: float, point: Vector3, _dir: Vector3, _pen: float, _sh: float,
			hull_factor: float, _source: Node = null, _normal := Vector3.ZERO) -> void:
		if not alive or not is_instance_valid(craft) or not Game.settings.enemies: return
		var label: String = craft.callsign
		var killed: bool = rack.wing.hit(craft,damage*clampf(hull_factor,.55,1.35),point)
		if killed:
			alive = false
			collision_layer = 0
		rack.confirmed.emit(killed,label)

var ship: ExploreShip
var wing: Node
var battery := WeaponSystem.new()
var projectiles := Projectiles.new()
var flagship: CapitalShip
var engaging := false
var flares: Array = []
var decoys := 0
var decoy_delay := 0.
var warning := 0.
var contacts: Array = []
var target: Node3D
var specification: Dictionary
var rack: Dictionary
var missiles := 0
var reload_time := 0.
var charge := 0.
var heat := 0.
var tripped := false
var lock := 0.
var shots := 0
var salvos := 0
var trigger := false
var inhibited := true
var _left := false

func setup(pilot: ExploreShip, foes: Node) -> void:
	ship = pilot
	wing = foes
	ship.armament = self
	ship.add_to_group("player")
	specification = ShipDB.SHIPS[ship.ship_id]
	var kit := Game.loadout_for(ship.ship_id)
	var a: String = kit.primary if kit.primary in ShipDB.selectable_weapons() else "pulse"
	var b: String = kit.primary2 if kit.primary2 in ShipDB.selectable_weapons() else "autocannon"
	var missile: String = kit.missile if kit.missile in ShipDB.selectable_missiles() else "heatseeker"
	rack = ShipDB.MISSILES[missile]
	add_child(projectiles)
	add_child(battery)
	var mounts: Array[Vector3] = [Vector3(-1.85,-.54,-8.6),Vector3(1.85,-.54,-8.6)]
	var pylons: Array[Vector3] = [Vector3(-4.3,-.54,-4.8),Vector3(4.3,-.54,-4.8)]
	battery.setup(ship,projectiles,a,b,mounts,pylons)
	battery.group = 0
	service()

func service() -> void:
	charge = specification.energy
	heat = 0.
	tripped = false
	missiles = specification.missile_cap
	decoys = specification.cm_count
	decoy_delay = 0.
	reload_time = 0.
	for id in battery.ammo: battery.ammo[id] = ShipDB.weapon(id).ammo

func acquire(cap_id := "", port: Node3D = null) -> void:
	contacts.clear()
	for craft in wing.targets():
		var receiver := Receiver.new()
		receiver.craft = craft
		receiver.rack = self
		receiver.collision_layer = HOSTILE_LAYER
		receiver.collision_mask = 0
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = craft.hit_radius
		shape.shape = sphere
		receiver.add_child(shape)
		craft.add_child(receiver)
		contacts.append(receiver)
	if not cap_id.is_empty(): _blockade(cap_id,port)
	cycle(true)

# A detached capital has a lighter shield and armour fit than its counterpart
# in a fleet battle. Its geometry, turret AI, magazine and damage model are shared.
func _blockade(id: String, port: Node3D) -> void:
	var basis_ship := ship.global_basis
	var offset := -basis_ship.z*665.+basis_ship.y*75.+basis_ship.x*132.
	var place := ship.global_position+offset
	if is_instance_valid(port) and place.distance_to(port.global_position)<485.:
		place += port.global_position.direction_to(ship.global_position)*80.-basis_ship.x*575.
	flagship = CapitalShip.new()
	add_child(flagship)
	flagship.global_transform = Transform3D(Basis.looking_at(basis_ship.x,basis_ship.y)*Basis(Vector3.FORWARD,.37),place)
	flagship.setup(id,self,Combatant.TEAM_HOSTILE)
	var factor := (.85+float(Game.settings.difficulty)*.15)*(1.14 if id=="warden" else 1.)
	flagship.combat_setup(460.*factor,80.*factor,4.,.20)
	flagship.damaged.connect(func(_value: float,_point: Vector3,_shield: bool):
		confirmed.emit(false,""))
	contacts.append(flagship)
	for sub in flagship.subsystems:
		sub.hp_max *= .54
		sub.hp = sub.hp_max
		contacts.append(sub)
	for gun in flagship.turrets:
		gun.display_name = "Turret %d"%(flagship.turrets.find(gun)+1)
		contacts.append(gun)

func capital_live() -> bool:
	return is_instance_valid(flagship) and flagship.alive

func on_subsystem_destroyed(_owner: CapitalShip, sub: Subsystem) -> void:
	disabled.emit(sub.display_name)

func on_kill(victim: Node, _killer: Node) -> void:
	if victim==flagship:
		ship.set_collision_mask_value(3,false)
		confirmed.emit(true,victim.display_name)

func friendly_targets() -> Array:
	return [ship] if engaging and Game.settings.enemies else []

func valid_contact(t: Variant) -> bool:
	if not is_instance_valid(t) or not t.alive or not t.is_inside_tree(): return false
	if t is Receiver: return is_instance_valid(t.craft) and t.craft.alive
	return capital_live()

func description(t: Node3D) -> String:
	if t is Receiver: return t.craft.callsign
	return str(t.display_name).trim_prefix("VEX ")

func condition(t: Node3D) -> float:
	if t is Receiver: return t.craft.health/t.craft.max_health
	if t is Subsystem: return t.hp_frac()
	return t.hull_frac()

func hostile_targets() -> Array:
	return contacts.filter(valid_contact)

func has_target() -> bool:
	return valid_contact(target)

func cycle(best := false) -> void:
	lock = 0.
	var pool := hostile_targets()
	if pool.is_empty():
		target = null
		return
	if best:
		var high := -INF
		for candidate in pool:
			# Hand steering can select each weapon and engine. Automatic
			# pursuit prioritizes defending fighters, then the main hull.
			if candidate is Subsystem: continue
			var delta: Vector3 = candidate.global_position-ship.position
			var score := -ship.basis.z.dot(delta.normalized()) - delta.length()*.00016
			if candidate is CapitalShip: score -= 2.5
			if score > high:
				high = score
				target = candidate
	else:
		var current := pool.find(target) if has_target() else -1
		target = pool[(current+1)%pool.size()]

func lead_dir() -> Vector3:
	if not has_target(): return -ship.basis.z
	var intercept := Projectiles.lead_point(ship.position,ship.velocity,target.global_position,
		target.get_velocity() if target.has_method("get_velocity") else Vector3.ZERO,Vector3.ZERO,battery.current_speed())
	return (intercept-ship.position).normalized()

func consume(power: float, thermal: float) -> bool:
	if inhibited or tripped or charge < power: return false
	shots += 1
	charge -= power
	heat += thermal
	if heat >= specification.heat_cap:
		tripped = true
		AudioMgr.play_ui("alarm_heat",-10.)
	return true

func _lock(dt: float) -> void:
	if not has_target():
		lock = 0.
		if not contacts.is_empty(): cycle(true)
		return
	var diff := target.global_position-ship.position
	var cone := deg_to_rad(float(rack.lock_cone))
	if rack.guidance == "none":
		lock = 0.
	elif diff.length_squared() <= float(rack.range)*float(rack.range) and -ship.basis.z.dot(diff.normalized()) >= cos(cone):
		var last := lock
		lock = minf(1.,lock + dt / maxf(.01,rack.lock_time))
		if last < 1. and lock >= 1.: AudioMgr.play_ui("ui_ready",-10.)
	else:
		lock = maxf(0.,lock-dt*1.6)

func release_decoys() -> bool:
	if inhibited or decoys<=0 or decoy_delay>0.: return false
	decoys -= 1
	decoy_delay = 1.2
	for side in [-1.,0.,1.]:
		var origin := ship.to_global(Vector3(side*3.6,-.6,6.8))
		var flare := Flare.deploy(self,origin,ship.velocity,ship.team)
		flare.vel += ship.global_basis*Vector3(side*36.,-8.,26.)
	return true

func release_salvo() -> bool:
	var guided: bool = rack.guidance != "none"
	if inhibited or missiles <= 0 or reload_time > 0. or (guided and (not has_target() or lock < 1.)):
		AudioMgr.play_ui("ui_deny",-12.)
		return false
	missiles -= 1
	salvos += 1
	reload_time = rack.reload
	for i in int(rack.salvo):
		_left = not _left
		var offset := Vector3(-3.55 if _left else 3.55,-1.2,-4.4)
		var heading := -ship.basis.z
		if rack.get("mine",false):
			offset.z = 10.
			heading = ship.basis.z
		var m := Missile.launch(self, ship.to_global(offset),heading,ship.velocity,rack,
			target if guided else null,ship.team,ship)
		if rack.salvo > 1:
			var a := TAU*float(i)/float(rack.salvo)
			m.vel += 19.*(ship.basis.x*cos(a)+ship.basis.y*sin(a))
	lock = 0.
	return true

func tick(dt: float, active: bool, fire: bool) -> void:
	inhibited = not active
	trigger = active and fire
	reload_time = maxf(0.,reload_time-dt)
	decoy_delay = maxf(0.,decoy_delay-dt)
	warning = maxf(0.,warning-dt)
	for i in range(flares.size()-1,-1,-1):
		if not is_instance_valid(flares[i]): flares.remove_at(i)
	charge = minf(specification.energy,charge+dt*float(specification.energy_regen))
	heat = maxf(0.,heat - dt*float(specification.cool)*(1. if trigger else 1.5))
	if tripped and heat < float(specification.heat_cap)*.4: tripped = false
	if active: _lock(dt)
	else: lock = 0.
	var aim := -ship.basis.z
	var assisted: bool = Game.settings.aim_assist and has_target()
	battery.guide_rate = 0.
	battery.guide_target = null
	if assisted:
		var direction := lead_dir()
		# Only assist rounds inside the pilot's acquisition cone.
		if aim.dot(direction) > cos(deg_to_rad(13.)):
			aim = direction
			if Game.cap("targeting"):
				battery.guide_rate = .55
				battery.guide_target = target
	battery.process_fire(dt,trigger,aim)

func rebase(delta: Vector3) -> void:
	if delta.is_zero_approx(): return
	projectiles.shift_origin(delta)
	for node in get_children():
		if node is EngineTrail: node.shift_origin(delta)
		elif node is Node3D and node != projectiles and node != battery: node.position -= delta

func disengage() -> void:
	engaging = false
	warning = 0.
	flares.clear()
	ship.set_collision_mask_value(3,false)
	if is_instance_valid(flagship):
		flagship.process_mode = Node.PROCESS_MODE_DISABLED
		flagship.visible = false
		flagship.queue_free()
		flagship = null
	for contact in contacts:
		if is_instance_valid(contact):
			contact.alive = false
			contact.collision_layer = 0
	contacts.clear()
	target = null
	lock = 0.
	battery.guide_target = null
	battery.process_fire(0.,false,-ship.basis.z)
	projectiles.cease_fire()
	for child in get_children():
		if child is Missile or child is Flare or child is EngineTrail:
			child.process_mode = Node.PROCESS_MODE_DISABLED
			child.visible = false
			child.queue_free()
