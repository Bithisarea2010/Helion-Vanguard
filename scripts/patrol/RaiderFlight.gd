extends Node3D
## A non-physical flight contact. Chases are flown in the pilot's translating
## frame, while entry, bank, obstacle prediction and ballistic aim use metres
## and metres per second in the current world frame.

enum Leg { APPROACH, FLANK, EXTEND, JINK }
const PORTS := { # nozzle centre and exit radius before ShipDB scaling
	"razor": Vector4(.984, .012, 6.63, .49),
	"jackal": Vector4(1.322, .107, 7.416, .63),
	"mauler": Vector4(1.753, .152, 8.438, .85),
}
const WINGS := {
	"razor": [72., 6.5, 159., 137., 2.26, 4, .144, 5., 755.],
	"jackal": [115., 7.6, 133., 116., 1.94, 3, .197, 7., 685.],
	"mauler": [175., 9.5, 105., 88., 1.52, 2, .30, 8., 510.],
}

var velocity := Vector3.ZERO
var callsign := ""
var health := 0.
var max_health := 0.
var hit_radius := 0.
var alive := true
var model: Node3D
var role := ""
var slot := 0
var leg := Leg.APPROACH
var cooldown := 0.
var burst := 0
var cycle := 0.
var shot_speed := 0.
var shot_damage := 0.
var shot_interval := 0.
var burst_length := 0
var aim_error := Vector3.ZERO
var shot_index := 0
var sockets := PackedVector3Array()
var guns := PackedVector3Array()
var exhaust := 0.
var entry := 0.
var deck_height := 0.
var hurt_time := 0.
var wake_clock := 0.
var leak_time := 0.
var hit_clock := 0.
var attack_time := 0.
var _jets: Array[ExhaustPlume] = []
var _skin: Array[MeshInstance3D] = []
var _turn := 0.
var _speed := 0.
var _thrust := 0.
var _timer := 0.
var _pass := Vector3.ZERO
var _sign := 1.
var _bank := 0.
var _phase := 0.
var _scan := 0.
var _lift := 0.
var _danger := 0.
var _dodge_lock := 0.
var _trail_glow := 0.

func assemble(id: String, number: int, wave: int, scene: PackedScene, rng: RandomNumberGenerator) -> void:
	role = id
	slot = number
	var spec: Dictionary = ShipDB.ENEMIES[id]
	var p: Array = WINGS[id]
	max_health = p[0]
	health = max_health
	hit_radius = p[1]
	_speed = p[2]
	_thrust = p[3]
	_turn = p[4]
	burst_length = p[5]
	shot_interval = p[6]
	shot_damage = p[7]
	shot_speed = p[8]
	callsign = "%s %02d" % [id.to_upper(),maxi(0,wave-1)*8+slot+1]
	name = callsign.replace(" ","")
	var model_scale := float(spec.scale)
	model = scene.instantiate() as Node3D
	add_child(model)
	model.scale = Vector3.ONE * model_scale
	HullMaterial.apply(model, EnemyShip.hull_opts(true))
	for panel: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		_skin.append(panel)
	var port: Vector4 = PORTS[id]
	for k: float in [-1.,1.]:
		var place := Vector3(k*port.x,port.y,port.z-.12)*model_scale
		sockets.append(place)
		var nozzle := ExhaustPlume.create(self,place,Color(1.,.165,.028),
				port.w*model_scale,port.w*10.4*model_scale)
		nozzle.set_power(.69)
		_jets.append(nozzle)
	for muzzle: Vector3 in spec.get("muzzles",[Vector3(-.72,-.2,-5.51),Vector3(.72,-.2,-5.51)]):
		guns.append(muzzle)
	_phase = rng.randf_range(0., TAU)
	_sign = -1. if slot%2 else 1.
	_scan = .019*slot
	cooldown = .92+slot*.49
	leg = Leg.APPROACH if slot==0 else Leg.FLANK

func face(vector: Vector3, up: Vector3) -> Basis:
	var heading := vector.normalized()
	if heading.length_squared()<.9: return global_basis
	var horizon := up.slide(heading)
	if horizon.length_squared()<.018:
		horizon = global_basis.y.slide(heading)
	if horizon.length_squared()<.001:
		horizon = Vector3.RIGHT if absf(heading.x)<.8 else Vector3.FORWARD
	return Basis.looking_at(heading,horizon.normalized())

func muzzle() -> Vector3:
	return to_global(guns[shot_index%guns.size()])

func extend(away: Vector3, up: Vector3) -> void:
	# Continue through the merge, then reverse around a displaced turn centre.
	var across := _cross_lane(away,up)
	_pass = (away*.41 + across*_sign + up*.26).normalized()
	_timer = 1.72 if role=="razor" else 2.17
	leg = Leg.EXTEND
	burst = 0
	cooldown = maxf(cooldown,_timer+.3)
	_sign *= -1.

func damage(amount: float, pilot: Vector3, up: Vector3) -> void:
	health = maxf(0.,health-amount)
	alive = health>0.
	HullMaterial.set_damage(model,1.-health/max_health)
	if not alive or _dodge_lock>0. or leg==Leg.EXTEND: return
	# A held trigger cannot restart the dodge on every projectile.
	var away := pilot.direction_to(global_position)
	var side := _cross_lane(away, up)
	_pass = (side*_sign+up*(.48 if deck_height<110. else sin(_phase)*.7)).normalized()
	_sign *= -1.
	leg = Leg.JINK
	_timer = .52 if role=="mauler" else .85
	hurt_time = _timer
	_dodge_lock = 3.2
	burst = 0

func _cross_lane(axis: Vector3, up: Vector3) -> Vector3:
	var across := axis.cross(up)
	if across.length_squared()<.005: return global_basis.x
	return across.normalized()

func _course(attack: bool, pilot: Vector3, speed: Vector3, view: Basis,
		up: Vector3, range_m: float, airflow: float) -> Vector3:
	var toward := global_position.direction_to(pilot)
	var side := _cross_lane(toward,up)
	if _timer<=0. and leg in [Leg.EXTEND,Leg.JINK]:
		leg = Leg.FLANK
	if leg in [Leg.EXTEND,Leg.JINK]:
		if range_m<700.: return _pass*_speed
		_timer = 0.
	if range_m<94.:
		extend(-toward,up)
		return _pass*_speed
	leg = Leg.APPROACH if attack else Leg.FLANK
	# A high dynamic-pressure pass must be fought from an aft quarter.
	# In vacuum the vectoring drives can rotate to fire across the drift.
	if airflow>.42 and speed.length()>120. and -toward.dot(speed.normalized())>-.64:
		var course := speed.normalized()
		var lateral := _cross_lane(course,up)
		var trail := pilot-course*(275.+35.*slot)+lateral*_sign*(132.+.17*range_m)+up*65.
		return ((trail-global_position)*.84).limit_length(_speed*1.5)
	if attack:
		var standoff := 310. if role=="mauler" else 164.
		var closure := clampf((range_m-standoff)*.62,-.51*_speed,_speed)
		var strafe := side*_sign*(26.+sin(_phase*1.43)*11.)
		return toward*closure + strafe + up*12.*sin(_phase*.73)
	# Wingmen move across the canopy, trading sides with the striker.
	# An aft-threat flanker keeps lateral room for the next pursuit pass.
	var angle := _phase*.34 + slot*2.39
	var lane := 182.+slot*35.
	var drift := view.x*cos(angle)*lane + view.y*sin(angle*1.48)*84.
	var anchor := pilot-view.z*(265.+70.*sin(angle*.79))+drift
	if speed.length()>195.:
		anchor = pilot-speed.normalized()*(230.+34.*slot)+drift
	return ((anchor-global_position)*.58).limit_length(_speed*.83)

func fly(dt: float, wing: Node, attack: bool, pilot: Vector3, speed: Vector3,
		view: Basis, air: float, up: Vector3, avoid: Vector3) -> void:
	_phase += dt
	_timer -= dt
	_scan -= dt
	cooldown -= dt
	cycle -= dt
	hurt_time = maxf(0.,hurt_time-dt)
	_dodge_lock -= dt
	leak_time -= dt
	hit_clock -= dt
	wake_clock -= dt
	var here := global_position
	var range_m := here.distance_to(pilot)
	var airspeed := velocity.length()
	var airflow := smoothstep(.001,.12,air)*smoothstep(100.,390.,airspeed)
	var command := _course(attack,pilot,speed,view,up,range_m,airflow)
	# Intercept a distant target without warping to a new slot on descent.
	if range_m>590.:
		var intercept := here.direction_to(pilot)*minf(940.,_speed+.59*(range_m-590.))
		command = command.lerp(intercept,smoothstep(590.,910.,range_m))
	var desired := speed+command+avoid
	deck_height = wing.clearance(here)
	var deck := 44. + 5.*float(slot%3)
	if not attack: deck += 19.
	if _scan<=0.:
		_scan = .082+.006*float(slot%4)
		_lift = -INF
		_danger = 0.
		# Predict the aircraft's path, including the distance required to
		# arrest a dive. Terrain sampling follows planetary curvature.
		if deck_height<maxf(450.,airspeed*1.9):
			for look: float in [.22,.52,.94,1.52]:
				var predicted := here+velocity.lerp(desired,minf(look*.44,.65))*look
				var headroom: float = wing.clearance(predicted)-deck
				if headroom<0.:
					_lift = maxf(_lift,velocity.dot(up)-headroom/look)
					_danger = maxf(_danger,clampf(-headroom/(21.+look*60.),0.,1.))
	if deck_height<deck+35.:
		_lift = maxf(_lift,(deck+12.-deck_height)*1.32)
	if _lift>-INF:
		desired += up*maxf(0.,_lift-desired.dot(up))
	if _danger>.05:
		desired -= desired.slide(up)*_danger*.72
	var to_target := (desired-velocity)
	var max_accel := _thrust+smoothstep(90.,650.,speed.length())*181.
	max_accel += smoothstep(1450.,2650.,maxf(airspeed,speed.length()))*1690.
	max_accel += _danger*395.
	var old := velocity
	velocity = velocity.move_toward(desired,max_accel*dt)
	var proposed := here+velocity*dt
	# The final swept guard is a last resort against thin cliff lips. Retreat
	# to the last safe point instead of snapping to a high plateau.
	if deck_height<maxf(90.,velocity.length()*dt+70.):
		var h: float = wing.clearance(proposed)
		if h<31.:
			proposed = here+up*dt*14.
			velocity = up*maxf(14.,velocity.dot(up))
	global_position = proposed
	var heading := pilot+speed*.25-global_position
	if leg==Leg.APPROACH:
		heading = pilot-global_position+(speed-velocity)*clampf(range_m/shot_speed,0.,1.)
	elif leg in [Leg.EXTEND,Leg.JINK]:
		heading = _pass
	elif (velocity-speed).length()>62.:
		heading = (velocity-speed).normalized()*.74+heading.normalized()*.46
	if range_m>800.: heading = global_position.direction_to(pilot)
	if airflow>.01 or airspeed>2200.:
		heading = heading.normalized().lerp(velocity.normalized(),maxf(airflow,
				smoothstep(2200.,3300.,airspeed)))
	var acceleration := (velocity-old)/maxf(dt,.001)
	var desired_bank := clampf(-global_basis.x.dot(acceleration)/125.,-1.10,1.10)
	if leg==Leg.JINK: desired_bank *= 1.28
	_bank = lerpf(_bank, desired_bank, 1.-exp(-dt*4.9))
	var goal := face(heading,up)*Basis(Vector3.BACK,_bank)
	var angle := global_basis.get_rotation_quaternion().angle_to(goal.get_rotation_quaternion())
	var turn := minf(1.,dt*_turn/maxf(angle,.00001))
	global_basis = global_basis.slerp(goal,turn).orthonormalized()
	exhaust = clampf(.31+acceleration.length()/215.+airspeed*.00043, .28,1.)
	entry = clampf(sqrt(maxf(air,0.))*pow(airspeed/915.,3.)*2.7,0.,1.)
	for jet in _jets:
		jet.set_vector(clampf(-acceleration.dot(global_basis.y)*.0011,-.16,.16),
				clampf(acceleration.dot(global_basis.x)*.0011,-.16,.16))
		jet.set_power(exhaust,leg in [Leg.JINK,Leg.EXTEND] or airspeed>450.)
	if entry>.002 or _trail_glow>.002:
		var wind := global_basis.transposed()*velocity.normalized()
		for skin in _skin:
			skin.set_instance_shader_parameter("entry_glow",Vector4(wind.x,wind.y,wind.z,entry))
		_trail_glow = entry
