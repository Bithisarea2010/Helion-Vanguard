extends Node3D
## A squadron shares one attack lane and one bank of visible ballistic rounds.
## The flight director owns the encounter clock and the player damage model.
## This root must participate in OriginFrame.rebase with the planet and pilot.

signal struck(damage: float, from_position: Vector3)

const Raider := preload("res://scripts/patrol/RaiderFlight.gd")
const Effects := preload("res://scripts/patrol/RaiderEffects.gd")
const ROLES := ["razor", "jackal", "mauler"]
const LANES := [Vector2(.028,.016),Vector2(-.26,.084),Vector2(.31,-.058),
		Vector2(.51,.21),Vector2(-.50,-.13),Vector2(-.17,.29),Vector2(.17,-.28)]
const PILOT_RADIUS := 6.4
const BOLT_CAP := 32
const PORT_LAYER := 32

class Bolt:
	var point: Vector3
	var origin: Vector3
	var velocity: Vector3
	var direction: Vector3
	var damage: float
	var life: float
	var heavy: bool

var _world: Node
var _ship: Node3D
var _planet: PlanetDefinition
var _sampler: PlanetSampler
var _center := Vector3.ZERO
var _station: Node3D
var _models: Dictionary = {}
var _live: Array[Raider] = []
var _shots: Array[Bolt] = []
var _effects: Effects
var _lead: Raider
var _pilot_then := Vector3.ZERO
var _salvo_rest := 0.
var _serial := 0
var _rng := RandomNumberGenerator.new()
var _accuracy := 1.
var _aggression := 1.

func setup(world: Node) -> void:
	_world = world
	_ship = _world.ship
	_effects = Effects.new()
	add_child(_effects)
	# Keep the three original imports resident throughout an expedition.
	for id: String in ROLES:
		_models[id] = load(ShipDB.ENEMIES[id].model) as PackedScene
	_refresh_frame()

func _refresh_frame() -> void:
	_planet = _world.planet
	_sampler = _world.sampler
	_center = _world.active_body.global_position
	if "port" in _world: _station = _world.port

func targets() -> Array:
	# Player projectiles can remove a contact during a caller's iteration.
	return _live.duplicate()

func clear() -> void:
	_serial += 1
	_cancel_fire()
	_lead = null
	for fighter in _live:
		fighter.alive = false
		fighter.visible = false
		fighter.queue_free()
	_live.clear()
	if is_instance_valid(_effects): _effects.reset()

func deploy(count: int, wave: int) -> void:
	if not _live.is_empty(): clear()
	_refresh_frame()
	_cancel_fire()
	_serial += 1
	_rng.seed = _planet.terrain_seed + 817*wave
	var difficulty := Game.difficulty_scale()
	_accuracy = float(difficulty.accuracy)
	_aggression = float(difficulty.aggression)
	var pilot := _ship.global_position
	var speed: Vector3 = _ship.velocity
	_pilot_then = to_local(pilot)
	var view := _ship.global_basis
	var up := _center.direction_to(pilot)
	_salvo_rest = .87
	for i in maxi(count,0):
		var id: String = ROLES[(i+maxi(0,wave-1))%ROLES.size()]
		var fighter := Raider.new()
		add_child(fighter)
		fighter.assemble(id,i,wave,_models[id],_rng)
		var lane: Vector2 = LANES[i%LANES.size()]
		var bearing := (-view.z + view.x*lane.x + view.y*lane.y).normalized()
		var distance := 367.+fmod(i*113.+_rng.randf_range(.0,36.),255.)
		var where := pilot+bearing*distance
		# Preserve a surface pilot's view of the launch. Raise the flight
		# above intervening cliffs before exposing it as a valid target.
		for tries in 3:
			var adjustment := maxf(0.,87.-clearance(where))
			for part: float in [.21,.42,.64,.85]:
				var gap := clearance(pilot.lerp(where,part))
				adjustment = maxf(adjustment,(12.-gap)/part)
			if adjustment<.01: break
			where += up*minf(325.,adjustment)
		if is_instance_valid(_station):
			var offset := where-_station.global_position
			if offset.length()<245.:
				where = _station.global_position+offset.normalized()*248.+up*12.
		fighter.global_position = where
		var towards := where.direction_to(pilot)
		fighter.velocity = speed+towards*(72.+i*3.)+view.x*(16. if i%2 else -16.)
		fighter.global_basis = fighter.face(towards,up)
		_live.append(fighter)
	if not _live.is_empty(): _lead = _live[0]

func hit(target: Node3D, damage: float, point: Vector3) -> bool:
	if not is_instance_valid(target) or not target is Raider or not _live.has(target):
		return false
	if not is_finite(damage) or damage<=0.: return false
	var f := target as Raider
	if not f.alive: return false
	var up := _world.active_body.global_position.direction_to(f.global_position) as Vector3
	f.damage(damage,_ship.global_position,up)
	if f.alive:
		_effects.impact(f,point if point.is_finite() else f.global_position)
		return false
	if _lead==f: _lead = null
	_live.erase(f)
	_effects.breach(f)
	f.visible = false
	f.queue_free()
	return true

func clearance(point: Vector3) -> float:
	var offset := point-_center
	var altitude := offset.length()-_planet.radius
	# Avoid expensive noise at orbital distances. The guard becomes exact
	# well above the highest navigable terrain on all three worlds.
	if altitude>maxf(5200.,_planet.terrain_amplitude*3.5): return altitude
	return altitude-_planet.ground_at(_sampler,offset.normalized())

# The final breakup can outlast the last valid target. Keep ticking only
# active debris and let the next patrol start with empty instance buffers.
func finish_pass(dt: float) -> void:
	if not _shots.is_empty(): _cancel_fire()
	if not _effects.fading(): return
	_effects.begin_frame(dt,_ship.global_position)
	_effects.finish_frame(dt)

func step(dt: float, weapons_free: bool) -> void:
	if dt<=0. or not is_instance_valid(_ship): return
	_refresh_frame()
	var pilot := _ship.global_position
	var motion: Vector3 = _ship.velocity
	var view := _ship.global_basis
	# The world director also suppresses attacks on approach and in menus.
	# Always retire live rounds on foot, even during the first exit frame.
	var armed := weapons_free and not bool(_ship.landed) and bool(_ship.piloted)
	if "astronaut" in _world and is_instance_valid(_world.astronaut): armed = false
	if not armed: _cancel_fire()
	_effects.begin_frame(dt,pilot)
	_salvo_rest = maxf(0.,_salvo_rest-dt)
	_coordinate(pilot,dt,armed)
	for f in _live:
		var relative := f.global_position-_center
		var air := _planet.density_at(relative.length()-_planet.radius)
		var avoid := _separate(f,pilot,motion)
		f.fly(dt,self,_lead==f,pilot,motion,view,air,relative.normalized(),avoid)
		if armed and f==_lead: _engage(f,pilot,motion)
	var serial := _serial
	if armed: _advance_rounds(dt,to_local(pilot))
	if serial!=_serial: return # a lethal impact may have ended the engagement
	_pilot_then = to_local(pilot)
	for f in _live:
		_effects.wake(f,dt,f.global_position.distance_to(pilot))
	_effects.finish_frame(dt)

func _coordinate(pilot: Vector3, dt: float, armed: bool) -> void:
	if is_instance_valid(_lead):
		if armed: _lead.attack_time += dt
		if _lead.leg in [Raider.Leg.EXTEND,Raider.Leg.JINK] or _lead.attack_time>6.8:
			_lead.attack_time = 0.
			_lead.burst = 0
			_lead.cooldown = maxf(_lead.cooldown,.80)
			_lead = null
	if is_instance_valid(_lead): return
	var best := -INF
	for f in _live:
		if f.leg in [Raider.Leg.EXTEND,Raider.Leg.JINK]: continue
		var range_m := f.global_position.distance_to(pilot)
		var alignment := -f.global_basis.z.dot(f.global_position.direction_to(pilot))
		var score := 3.*alignment-absf(range_m-315.)*.003-maxf(f.cooldown,0.)
		if score>best:
			best = score
			_lead = f

func _separate(f: Raider, pilot: Vector3, motion: Vector3) -> Vector3:
	var push := _avoid_contact(f.global_position-pilot,f.velocity-motion,58.,f.global_basis.x)
	for other in _live:
		if other==f: continue
		var delta := f.global_position-other.global_position
		if delta.length_squared()>350.*350.: continue
		push += _avoid_contact(delta,f.velocity-other.velocity,66.,
				Vector3.RIGHT if other.slot>f.slot else Vector3.LEFT)
	if is_instance_valid(_station):
		var separation := f.global_position-_station.global_position
		push += _avoid_contact(separation,f.velocity,252.,_station.global_basis.y)*2.6
	return push.limit_length(470.)

func _avoid_contact(delta: Vector3, approach: Vector3, radius: float, lateral: Vector3) -> Vector3:
	var t := clampf(-delta.dot(approach)/maxf(1.,approach.length_squared()),0.,1.24)
	var closest := delta+approach*t
	var urgency := 1.-smoothstep(.24*radius,1.42*radius,closest.length())
	if urgency<=0.: return Vector3.ZERO
	var evade := closest.normalized() if closest.length_squared()>4. else lateral
	return evade*(urgency*155./(.78+.36*t))

func _cancel_fire() -> void:
	_shots.clear()
	_salvo_rest = .47
	for f in _live:
		f.burst = 0
		f.attack_time = 0.
		f.cooldown = maxf(f.cooldown,.30)

func _engage(f: Raider, pilot: Vector3, motion: Vector3) -> void:
	if f.leg!=Raider.Leg.APPROACH or f.cycle>0. or f.cooldown>0. or _salvo_rest>0.: return
	if _shots.size()>=BOLT_CAP: return
	var muzzle := f.muzzle()
	var delta := pilot-muzzle
	var distance := delta.length()
	if distance>725. or distance<86.: return
	# Solve the intercept in relative coordinates. The projectile retains
	# launch velocity, so an orbital chase doesn't outrun its own gunfire.
	var drift := motion-f.velocity
	var dot := delta.dot(drift)
	var disc := dot*dot+(f.shot_speed*f.shot_speed-drift.length_squared())*delta.length_squared()
	if disc<=0.: return
	var eta := delta.length_squared()/maxf(.001,sqrt(disc)-dot)
	if eta>1.55: return
	var aim := delta+drift*eta
	if -f.global_basis.z.dot(aim.normalized())<.986: return
	if not _clear_line(muzzle,pilot): return
	if f.burst==0:
		f.burst = f.burst_length
		var spread := (4.3+distance*.007)/maxf(.5,_accuracy)
		f.aim_error = (f.global_basis.x*_rng.randfn()+f.global_basis.y*_rng.randfn())*spread
	var jitter := f.global_basis.x*_rng.randfn()+f.global_basis.y*_rng.randfn()
	var direction := (aim+f.aim_error+jitter*1.6).normalized()
	var round_live := Bolt.new()
	round_live.origin = to_local(muzzle)
	round_live.point = round_live.origin
	round_live.direction = direction
	round_live.velocity = f.velocity+direction*f.shot_speed
	round_live.damage = f.shot_damage
	round_live.life = 1.8
	round_live.heavy = f.role=="mauler"
	_shots.append(round_live)
	f.shot_index += 1
	f.burst -= 1
	f.cycle = f.shot_interval
	AudioMgr.play_3d("plasma" if round_live.heavy else "elaser",muzzle,-3.,.94,1250.)
	if f.burst==0:
		f.attack_time = 0.
		f.cooldown = 2.8/_aggression
		_salvo_rest = 1.22/_aggression
		f.extend(pilot.direction_to(f.global_position),_center.direction_to(pilot))
		_lead = null

func _clear_line(a: Vector3, b: Vector3) -> bool:
	var near := minf(a.distance_to(_center),b.distance_to(_center))-_planet.radius<4800.
	var at_port := is_instance_valid(_station) and a.distance_squared_to(_station.global_position)<1800.*1800.
	if not (near or at_port): return true
	# Terrain meshes are streamed in a ring. Test the analytic height too
	# so a gun cannot shoot through a ridge outside the collision radius.
	if near:
		for i in range(1,8):
			if clearance(a.lerp(b,float(i)*.125))<1.: return false
	var ray := PhysicsRayQueryParameters3D.create(a,b,2|PORT_LAYER)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _advance_rounds(dt: float, pilot: Vector3) -> void:
	var serial := _serial
	for i in range(_shots.size()-1,-1,-1):
		var shot := _shots[i]
		var start := shot.point
		shot.point += shot.velocity*dt
		shot.life -= dt
		if shot.life<=0.:
			_shots.remove_at(i)
			continue
		# Continuous relative segment prevents tunnelling even when a
		# rebase and an entry-speed crossing happen on the same tick.
		var a := start-_pilot_then
		var step_relative := shot.point-pilot-a
		var t := clampf(-a.dot(step_relative)/maxf(.000001,step_relative.length_squared()),0.,1.)
		var hit_player := (a+step_relative*t).length_squared()<=PILOT_RADIUS*PILOT_RADIUS
		var end := start.lerp(shot.point,t) if hit_player else shot.point
		var world_end := to_global(end)
		var blocked := clearance(world_end)<.12
		if not blocked and is_instance_valid(_station) and world_end.distance_squared_to(
				_station.global_position)<345.*345.:
			var ray := PhysicsRayQueryParameters3D.create(to_global(start),world_end,PORT_LAYER)
			blocked = not get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
		if blocked or hit_player:
			_shots.remove_at(i)
			if not blocked:
				struck.emit(shot.damage,to_global(shot.origin))
				if serial!=_serial: return
			continue
		var hue := Color(1.,.34,.045) if shot.heavy else Color(1.,.043,.014)
		var width := .46 if shot.heavy else .28
		_effects.stroke(shot.point,shot.point-shot.direction*(13. if shot.heavy else 9.),
				width,hue,4.35)
