extends Node3D
## Encounters live beside the ship in one planetary coordinate frame.
## No scene loads, mission wins, time resets or teleports on a rules change.
const GUNS := preload("res://scripts/patrol/FlightGuns.gd")
const WING := preload("res://scripts/patrol/RaiderWing.gd")
const SORTIES := 3
const PERIMETER := 240.
const CALLS := ["Outer picket","Pursuit wing","Orbital blockade"]
var world: Node
var ship: ExploreShip
var wing := WING.new()
var guns := GUNS.new()
var bubble: ShieldBubble
var hull := 0.
var shield := Vector2.ZERO
var last_attack := Vector3.ZERO
var hit_time := 0.
var damage_time := 0.
var repair_time := 0.
var respawn := 2.4
var down_time := 0.
var wave := 0
var kills := 0
var earned := 0
var battles := {}
var wave_live := false
var _planet := ""
var _last_landed := false
var _safety := true
var _entered := false
var _manage_pointer := true
var _arm_delay := .0

func setup(context: Node) -> void:
	world = context
	_manage_pointer = DisplayServer.get_name()!="headless" and get_tree().get_first_node_in_group("scripted_view")==null
	ship = world.ship
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(wing)
	wing.setup(world)
	world.roots.append(wing)
	add_child(guns)
	guns.setup(ship,wing)
	var memory: Dictionary = Game.explore_options.get("patrol",{})
	battles = memory.get("battles",{}).duplicate(true)
	kills = int(memory.get("kills",0))
	earned = int(memory.get("earned",0))
	guns.confirmed.connect(_confirmed)
	guns.incoming.connect(_struck)
	guns.disabled.connect(func(label: String): world.notify(label+" disabled",1.3))
	wing.struck.connect(_struck)
	if Game.cap("shield"):
		bubble = ShieldBubble.attach(ship,ship.hull_bounds,Game.loadout_for(ship.ship_id).glow)
	_service()
	Game.enemies_changed.connect(_rules)

func _service() -> void:
	hull = guns.specification.hull
	shield = Vector2.ONE * float(guns.specification.shield)
	guns.service()
	repair_time = 0.
	down_time = 0.

func _rules(active: bool) -> void:
	_clear()
	respawn = 1.15
	_arm_delay = 0.
	ship.handling.cancel_motion()
	damage_time = 0.
	hit_time = 0.
	world.notify("Enemies on   /   Patrols active" if active else "Enemies off   /   Airspace clear",2.0)

func _clear() -> void:
	guns.disengage()
	wing.clear()
	wing.position = Vector3.ZERO
	ship.pursuit = Vector3.ZERO
	wave_live = false
	_safety = true

func _confirmed(kill: bool, label: String) -> void:
	hit_time = .19
	if kill:
		kills += 1
		world.notify(label+" destroyed",1.3)
		AudioMgr.play_ui("ui_target",-10.,.79)
	else:
		AudioMgr.play_ui("hitmarker",-13.)

func _struck(damage: float, source: Vector3) -> void:
	if _safety or not Game.settings.enemies or not wave_live or down_time>0.: return
	if not is_finite(damage) or damage<=0.: return
	last_attack = (source-ship.global_position).normalized()
	var face := 0 if last_attack.dot(-ship.basis.z) >= 0. else 1
	var before := shield[face]
	var blocked := minf(damage,before)
	shield[face] -= blocked
	hull = maxf(0.,hull-(damage-blocked)*(1.-float(guns.specification.armor)*.74))
	repair_time = 4.
	damage_time = .65
	if blocked>0.:
		if bubble:
			if shield[face]<=0.: bubble.collapse()
			else: bubble.register_hit(ship.global_position+last_attack*8.,shield[face]/float(guns.specification.shield))
		AudioMgr.play_ui("shield_down" if shield[face]<=0. else "hv_shield",-12.)
	else: AudioMgr.play_ui("hv_armor",-10.)
	if hull<=0.:
		# A rescue burns this wave, never the pilot's discoveries. Finish
		# iterating incoming shots before retiring the formation.
		down_time = 6.
		wave = 0
		battles[_planet] = 0
		_safety = true
		ship.arrest()
		world.notify("Hull breached   /   Emergency recovery   ·   Patrol reset",5.)
		AudioMgr.play_ui("mission_fail",-9.)

func _select_route() -> void:
	if world.planet.id == _planet: return
	_clear()
	_planet = world.planet.id
	wave = int(battles.get(_planet,0))
	respawn = 2.4

func contact_count() -> int:
	return wing.targets().size()+int(guns.capital_live())

func _orbital() -> bool:
	return world.altitude>maxf(3200.,world.planet.atmosphere_height+500.)

func _deploy() -> void:
	var count: int = [2,3,2][wave]
	count = clampi(count + int(Game.settings.difficulty)-1,1,4)
	wing.position = Vector3.ZERO
	wing.deploy(count,wave)
	var capital := ""
	if wave==SORTIES-1: capital = "kraken" if _planet=="elysian" else "warden"
	guns.acquire(capital,world.port)
	wave_live = true
	_arm_delay = 2.6
	AudioMgr.play_ui("ui_target",-9.)
	world.notify("%s   /   %d inbound"%[CALLS[wave],contact_count()],1.9)

func _secured() -> void:
	var credit := 100*(wave+1)
	earned += credit
	Game.save.credits += credit
	Game.mark_save_dirty()
	Game.save_game()
	wave += 1
	battles[_planet] = wave
	wave_live = false
	respawn = 16.
	var message := "Airspace secured" if wave==SORTIES else "Patrol repelled"
	world.notify(message+"   /   +%d credits"%credit,3.8)
	AudioMgr.play_ui("hv_resupply",-13.)

func manual() -> bool:
	return ship.piloted and not ship.landed and ship.autopilot==ExploreShip.Mode.MANUAL and not world.survey_camera.active() and not world.navigator.active and not ship.berthed

func combat_view() -> bool:
	return ship.piloted and not ship.landed and not world.survey_camera.active() and world.camera_mode!=2 and not world.navigator.active and not ship.berthed and world.port.leg==MeridianPort.Leg.IDLE

func _mouse_mode(capture: bool) -> void:
	if not _manage_pointer or not ship.piloted or world.survey_camera.active() or world._freelook: return
	var preferred := Input.MOUSE_MODE_CAPTURED if capture else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != preferred: Input.mouse_mode = preferred

func steer(dt: float) -> void:
	ship.pursuit = Vector3.ZERO
	ship.pursuit_speed = -1.
	var fly: bool = manual() and world.camera_mode!=2 and not world._freelook and down_time<=0.
	_mouse_mode(fly)
	if not fly:
		ship.handling.cancel_motion()
		return
	var hold: bool = Input.is_action_pressed("pursuit") or (Game.pad_active and Game.settings.aim_assist and Input.is_action_pressed("fire_primary"))
	if hold and guns.has_target():
		ship.pursuit = guns.lead_dir()
		ship.handling.cancel_motion()
		# In assisted pursuit, close to weapons range without ploughing
		# through the target. Manual boost overrides the range keeper.
		var gap := guns.target.global_position-ship.global_position
		var drift: Vector3 = guns.target.get_velocity() if guns.target.has_method("get_velocity") else Vector3.ZERO
		var stand_off := 290. if guns.target is CapitalShip or guns.target is Subsystem else 115.
		ship.pursuit_speed = maxf(0.,drift.dot(gap.normalized())+(gap.length()-stand_off)*.98)

func action(event: InputEvent, pad: bool) -> bool:
	if not ship.piloted or ship.landed or world.survey_camera.active() or world._freelook or world.camera_mode==2: return false
	if event is InputEventMouseMotion:
		if Input.mouse_mode==Input.MOUSE_MODE_CAPTURED and manual():
			var motion: Vector2 = event.screen_relative if not event.screen_relative.is_zero_approx() else event.relative
			ship.handling.add_motion(motion,Game.settings.mouse_sens)
			if event.relative.length_squared()>4.: world.director.skip()
		return false
	if not event.is_pressed() or event.is_echo() or not combat_view(): return false
	# On a pad, keep navigation on LB and the airlock on RB. Hold the
	# trigger (RB) while pressing LB to launch from a locked rack.
	var chord := pad and wave_live and Input.is_action_pressed("fire_primary")
	if (not pad and world._pressed(event,"exp_flares")) or (chord and world._pressed(event,"countermeasure")):
		if guns.release_decoys(): world.notify("Flares   /   %d remaining"%guns.decoys,1.)
		elif guns.decoys<=0: world.notify("Flares empty   /   Reload on landing",1.3)
		return true
	if world._pressed(event,"fire_secondary") and (not pad or chord):
		world.director.skip()
		if not guns.release_salvo():
			var cause := "Acquire a lock" if guns.missiles>0 else "Reload on landing"
			if guns.reload_time>0.: cause = "Rack cycling"
			if guns.inhibited: cause = "Weapons safe"
			world.notify(cause,1.3)
		return true
	if world._pressed(event,"fire_primary") and (not pad or wave_live):
		world.director.skip()
		return true
	if wave_live and (not pad or chord) and world._pressed(event,"cycle_target"):
		guns.cycle()
		AudioMgr.play_ui("ui_target",-15.)
		return true
	if (not pad and world._pressed(event,"cycle_primary")) or (chord and world._pressed(event,"weapon_group")):
		guns.battery.cycle_group()
		world.notify(guns.battery.group_label(),1.5)
		return true
	return false

func tick(dt: float, shift: Vector3) -> void:
	guns.rebase(shift)
	_select_route()
	hit_time = maxf(0.,hit_time-dt)
	damage_time = maxf(0.,damage_time-dt)
	repair_time = maxf(0.,repair_time-dt)
	if ship.landed and not _last_landed:
		_service()
	_last_landed = ship.landed
	if down_time>0.:
		down_time = maxf(0.,down_time-dt)
		if down_time<=0.:
			_service()
			respawn = 14.
			world.notify("Recovery complete   /   Flight control restored")
	elif repair_time<=0.:
		var cap := float(guns.specification.shield)
		var gain := float(guns.specification.shield_regen)*dt
		shield.x = minf(cap,shield.x+gain)
		shield.y = minf(cap,shield.y+gain)
	var zone: bool = ship.piloted and not ship.landed and not ship.berthed and not world.navigator.active and world.port.leg==MeridianPort.Leg.IDLE and world.clearance>PERIMETER
	var ready := zone and down_time<=0.
	var visible_orders: bool = ready and Game.settings.enemies
	if not visible_orders:
		if wave_live or _entered:
			_clear()
			respawn = 3.2
		_entered = false
	else:
		_entered = true
		if not wave_live: wing.finish_pass(dt)
		var blockade := wave==SORTIES-1
		if wave_live and blockade and (not _orbital() or (guns.capital_live() and guns.flagship.global_position.distance_to(ship.global_position)>4650.)):
			# Breaking orbit abandons this encounter, keeping earlier clears.
			_clear()
			respawn = 12.
		if not wave_live and wave<SORTIES and world.director.active.is_empty() and manual() and (not blockade or _orbital()):
			respawn -= dt
			if respawn<=0.: _deploy()
		if wave_live:
			_arm_delay = maxf(0.,_arm_delay-dt)
			_safety = _arm_delay>0. or not manual() or not world.director.active.is_empty() or world.camera_mode==2
			guns.engaging = not _safety
			ship.set_collision_mask_value(3,guns.capital_live() and manual())
			wing.step(dt,not _safety)
			if down_time>0.:
				_clear()
			elif contact_count()==0:
				guns.engaging = false
				_secured()
	var active: bool = ready and manual() and combat_view() and not world._freelook and world.director.active.is_empty() and down_time<=0.
	var fire: bool = active and Input.is_action_pressed("fire_primary") and (not Game.pad_active or wave_live)
	guns.tick(dt,active,fire)
