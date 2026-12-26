class_name AvionicsPanel
extends Control
## One instrument atlas in cockpit space, shared by three physical LCDs.
## 400 x 224 port, 512 x 224 centre, 400 x 224 starboard. The bottom
## 40 rows feed the annunciators recessed in the upper glare shields.
const PRIMARY_HEIGHT := 224
const RES := Vector2i(1312, PRIMARY_HEIGHT + 40)
const ICE := Color("9ff9f3")
const WHITE := Color("e6fdff")
const BLUE := Color("4cc3ff")
const DARK := Color("081622")
const LINE := Color("26546c")
const SOFT := Color("7cafca")
const AMBER := Color("ffbe52")
const HOT := Color("ff6043")
var speed := 0.0
var heading := 0.0
var roll := 0.0
var pitch := 0.0
var heat := 0.0
var power := 0.0
var altitude := 0.0
var climb := 0.0
var heat_text := ""
var lower_label := ""
var lower_value := ""
var status := ""
var location := ""
var range_text := ""
var route_text := ""
var combat := false
var shield := 1.0
var hull := 1.0
var contacts: Array[Vector3] = []
var elapsed := 0.0
var switch_mask := 0
var _velocity := Vector3.ZERO
var _closure := 0.
var _lock_progress := 0.
var _intercept := false
var _gear := 0.
var _mach := 0.
var _load_g := 0.
var _atmosphere := false
var _limit := false
var _missiles := 0
var _countermeasures := 0
var _incoming := 0

# These are the five maintained switches under the analogue airspeed dial.
# The same bits drive the physical levers and both banks of telltales.
func _switches(assist: bool, mode: bool, drive: bool, left: bool, right: bool) -> void:
	switch_mask = int(assist) | (int(mode)<<1) | (int(drive)<<2) | (int(left)<<3) | (int(right)<<4)

func update_flight(world: ExploreWorld) -> void:
	var ship := world.ship
	combat = false
	_intercept = world.patrol!=null and world.patrol.wave_live and ship.autopilot==ExploreShip.Mode.MANUAL and ship.piloted
	_gear = ship.gear_extension
	_mach = ship.flight.mach
	_atmosphere = ship.flight.density > .00001
	_load_g = ship.load_g
	_limit = ship.thermal_trip
	_switches(ship.assist,ship.autopilot != ExploreShip.Mode.MANUAL,ship.braking,
			ship.gear_down,ship.lift_thrust > .025)
	speed = ship.velocity.length()
	heading = fposmod(-rad_to_deg(ship.heading),360.)
	roll = ship.bank
	pitch = ship.pitch
	altitude = world.clearance
	climb = ship.vertical_speed
	heat = clampf((ship.flight.hull_temperature-285.0)/1045.0,0.,1.)
	heat_text = "%d K" % roundi(ship.flight.hull_temperature)
	power = ship.input_thrust
	status = ["ASSIST" if ship.assist else "FREE","DESCENT","ASCENT","TRANSIT","DOCK"][ship.autopilot]
	if ship.landed: status = "DOCKED" if ship.berthed else "LANDED"
	location = world.planet.display_name
	lower_label = "AGL"
	lower_value = "%.1f KM" % (altitude*.001) if altitude>9999. else "%d M" % roundi(altitude)
	contacts.clear()
	var local := ship.basis.inverse()
	_velocity = local * ship.velocity
	var distant := world.navigator.active or world.altitude>world.planet.orbit_height()*.80
	if ship.berthed or ship.autopilot==ExploreShip.Mode.BERTH:
		var delta := local*(world.port.to_global(MeridianPort.STAND)-ship.position)
		var point := (Vector2(delta.x,delta.z)/maxf(10.,delta.length())).limit_length(.8)
		contacts.append(Vector3(point.x,point.y,2.))
		route_text = "MERIDIAN"
		range_text = "%.1f M" % delta.length()
		lower_label = "PAD 14"
		lower_value = "%.1f M" % (world.port.to_local(ship.position).y-MeridianPort.STAND.y)
	elif _intercept:
		_patrol_radar(world.patrol.guns,ship,local)
	elif distant:
		for i in world.bodies.size():
			var body := world.bodies[i]
			var delta := local * (body.position-ship.position)
			var dir := Vector2(delta.x,delta.z).normalized()
			if body == world.active_body: dir = Vector2.ZERO
			contacts.append(Vector3(dir.x,dir.y,2.0 if i==world.destination else 1.0)*Vector3(.78,.78,1.))
		route_text = world.bodies[world.destination].definition.display_name
		var distance := world.navigator.remaining if world.navigator.active else ship.position.distance_to(world.bodies[world.destination].position)
		range_text = "%.0f KM" % (distance*.001)
	else:
		var delta := local * (world.mission.signal_marker.global_position-ship.position)
		var track := (Vector2(delta.x,delta.z)/maxf(100.,world.clearance)).limit_length(.88)
		contacts.append(Vector3(track.x,track.y,2.))
		route_text = "RELAY"
		range_text = "%d M" % roundi(delta.length())
	queue_redraw()

# Keep the atmospheric gauges during an intercept. Only the starboard scope
# and two caution strips switch to the shorter, combat-specific range.
func _patrol_radar(guns: Node, ship: ExploreShip, local: Basis) -> void:
	_incoming = 0
	_closure = 0.
	_missiles = guns.missiles
	_lock_progress = guns.lock
	route_text = "SECTOR"
	range_text = "1.2 KM"
	for track: Node3D in guns.hostile_targets():
		var selected: bool = guns.target==track
		if track is Subsystem and not selected: continue
		var offset := track.global_position-ship.global_position
		var relative := local*offset
		var plot := (Vector2(relative.x,relative.z)/1200.).limit_length(.95)
		contacts.append(Vector3(plot.x,plot.y,2. if selected else -1.))
		if selected:
			route_text = "LOCK" if guns.lock>=1. else "TRACK"
			range_text = "%d M"%roundi(offset.length())
			var drift: Vector3 = track.get_velocity() if track.has_method("get_velocity") else Vector3.ZERO
			_closure = offset.normalized().dot(ship.velocity-drift)
	for missile in get_tree().get_nodes_in_group("missiles"):
		if missile is Missile and missile.team!=ship.team and missile.target==ship:
			_incoming += 1
			var rel: Vector3 = local*(missile.global_position-ship.global_position)
			var mark := (Vector2(rel.x,rel.z)/1200.).limit_length(.95)
			contacts.append(Vector3(mark.x,mark.y,-2.))

func update_combat(ship: PlayerShip) -> void:
	combat = true
	_intercept = false
	_velocity = ship.global_basis.transposed() * ship.linear_velocity
	_limit = ship.overheated
	_missiles = ship.missiles_left
	_countermeasures = ship.cm_left
	_incoming = 0
	_lock_progress = ship.lock_progress
	_switches(ship.flight_assist,ship.match_vel_target,ship.boost_on,ship.shield_frac()>.01,ship.locked)
	speed = ship.linear_velocity.length()
	heading = fposmod(rad_to_deg(atan2(-ship.global_basis.z.x,ship.global_basis.z.z)),360.)
	roll = ship.global_rotation.z
	pitch = ship.global_rotation.x
	heat = clampf(ship.heat / maxf(.01,float(ship.sdef.heat_cap)),0.,1.)
	heat_text = "%d%%" % roundi(heat*100.)
	power = ship.energy / maxf(.01,float(ship.sdef.energy))
	hull = ship.hull_frac()
	shield = ship.shield_frac()
	status = "BOOST" if ship.boost_on else ("ASSIST" if ship.flight_assist else "FREE")
	location = ship.ship_id.to_upper()
	lower_label = "HULL"
	lower_value = "%d%%" % roundi(hull*100.)
	route_text = "LOCK" if ship.locked else "TRACK" if is_instance_valid(ship.target) else "SECTOR"
	range_text = "%d M" % roundi(ship.global_position.distance_to(ship.target.global_position)) if is_instance_valid(ship.target) else "2.5 KM"
	_closure = 0.
	if is_instance_valid(ship.target):
		var line := ship.global_position.direction_to(ship.target.global_position)
		var drift := Vector3.ZERO
		if ship.target is Combatant: drift = (ship.target as Combatant).get_velocity()
		elif ship.target is RigidBody3D: drift = (ship.target as RigidBody3D).linear_velocity
		_closure = line.dot(ship.linear_velocity-drift)
	contacts.clear()
	if is_instance_valid(ship.battle):
		var local := ship.global_basis.inverse()
		for craft in ship.battle.all_combatants():
			if not is_instance_valid(craft) or craft == ship: continue
			var delta: Vector3 = local * (craft.global_position-ship.global_position)
			if delta.length_squared() > 6250000. and craft!=ship.target: continue
			var track := 1. if craft.team != Combatant.TEAM_HOSTILE else -1.
			var plot := (Vector2(delta.x,delta.z)/2500.).limit_length(1.)
			contacts.append(Vector3(plot.x,plot.y,2. if craft==ship.target else track))
		for threat in ship.incoming:
			if not is_instance_valid(threat): continue
			_incoming += 1
			var delta: Vector3 = local * (threat.global_position-ship.global_position)
			if delta.length() < 2500.: contacts.append(Vector3(delta.x/2500.,delta.z/2500.,-2.))
	queue_redraw()

func _text(x: float, y: float, s: String, px: int, color: Color, width := -1., align := HORIZONTAL_ALIGNMENT_LEFT, wide := false) -> void:
	var font := Styles.title_font() if wide else Styles.body_font()
	if width>0.:
		var needed := font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1.,px).x
		if needed>width: px = maxi(12,floori(px*width/needed))
	draw_string(font, Vector2(x,y), s, align, width, px, color)

func _legend(x: float, width: float, word: String, ink: Color, enabled := true) -> void:
	var y := float(PRIMARY_HEIGHT)
	draw_rect(Rect2(x+2.,y+2.,width-4.,36.), Color(ink,.18) if enabled else Color("102330"))
	if enabled: draw_rect(Rect2(x+3.,y+5.,5.,30.),ink)
	_text(x+10.,y+30.,word,29,ink if enabled else SOFT,width-17.,HORIZONTAL_ALIGNMENT_CENTER)

func _annunciators() -> void:
	var w := 400./3.
	_legend(0.,w,"ASSIST",ICE,(switch_mask & 1) != 0)
	_legend(w,w,"SYNC" if combat else "AUTO",ICE,(switch_mask & 2) != 0)
	_legend(w*2.,w,"BOOST" if combat else "BRAKE",AMBER,(switch_mask & 4) != 0)
	if combat:
		_legend(400.,256.,"MSL   %02d"%_missiles,WHITE if _missiles else AMBER)
		_legend(656.,256.,"INBOUND  %d"%_incoming if _incoming else "CM   %02d"%_countermeasures,
				HOT if _incoming else (ICE if _countermeasures else AMBER))
		_legend(912.,w,"SHIELD" if shield>.01 else "DOWN",ICE if shield>.01 else HOT)
		_legend(912.+w,w,"LOCK",AMBER,(switch_mask & 16) != 0)
	else:
		var sink := altitude<100. and climb < -ExploreShip.SAFE_VERTICAL
		if _intercept:
			_legend(400.,256.,"MSL   %02d"%_missiles,WHITE if _missiles else AMBER)
			_legend(656.,256.,"INBOUND  %d"%_incoming if _incoming else route_text,HOT if _incoming else AMBER)
		else:
			_legend(400.,256.,"MACH  %.2f"%_mach if _atmosphere else "VACUUM",WHITE)
			_legend(656.,256.,"SINK RATE" if sink else "LOAD  %.1f G"%_load_g,HOT if sink else ICE)
		var moving := _gear>.015 and _gear<.98
		_legend(912.,w,"GEAR",AMBER if moving else ICE,moving or _gear>=.98)
		_legend(912.+w,w,"LIFT",ICE,(switch_mask & 16) != 0)
	var caution := heat>.8 if combat else heat>(AtmosphericFlightModel.CAUTION_K-285.)/1045.
	_legend(912.+2.*w,w,"LIMIT" if _limit else "TEMP",HOT if _limit else AMBER,_limit or caution)

# Project the actual flight path onto the same angular scale as the horizon.
# Hide it at rest and when travelling backwards. A stationary reticle would
# incorrectly imply a forward velocity vector during reverse thrust.
func _path_marker(centre: Vector2, radius: float) -> void:
	if speed < 1.0 or _velocity.z >= 0.: return
	var angle := Vector2(atan2(_velocity.x,-_velocity.z),
			atan2(-_velocity.y,Vector2(_velocity.x,_velocity.z).length()))
	var marker := centre + (angle*radius*1.1).limit_length(radius-24.)
	var tint := Color("71ffb4")
	draw_arc(marker,10.,0.,TAU,24,DARK,5.,true)
	draw_arc(marker,10.,0.,TAU,24,tint,3.,true)
	for direction in [Vector2.LEFT,Vector2.UP,Vector2.RIGHT]:
		draw_line(marker+direction*10.,marker+direction*20.,tint,3.,true)

func _meter(x: float,y: float, value: float, col: Color) -> void:
	for i in 16:
		var filled := (i+.5)/16.0 < value
		draw_rect(Rect2(x+10*i,y,7.,16.),col if filled else LINE)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,RES),DARK)
	for y in range(0,224,16): draw_line(Vector2(0,y),Vector2(1312,y),Color(.14,.41,.54,.12),1.)
	for x in range(0,1312,16): draw_line(Vector2(x,0),Vector2(x,224),Color(.14,.41,.54,.1),1.)
	_annunciators()
	# Port engineering strip
	_text(21,43,"V E L",24,ICE)
	_text(102,51,"%d" % roundi(speed),48,WHITE,190,HORIZONTAL_ALIGNMENT_RIGHT,true)
	_text(309,49,"M/S",24,SOFT)
	draw_line(Vector2(18,68),Vector2(377,68),LINE,2.)
	_text(20,103,"BUS" if combat else "THR",23,SOFT)
	_meter(110,84,power,ICE)
	_text(280,103,"%d%%" % roundi(power*100.),23,WHITE,93,HORIZONTAL_ALIGNMENT_RIGHT)
	var thermal := HOT if heat>.84 else AMBER
	_text(20,146,"TEMP",23,SOFT)
	_meter(110,129,heat,thermal)
	_text(253,146,heat_text,23,thermal,121,HORIZONTAL_ALIGNMENT_RIGHT)
	_text(20,201,lower_label,26,BLUE)
	_text(103,201,lower_value,36,WHITE,267,HORIZONTAL_ALIGNMENT_RIGHT,true)
	# Curved attitude indicator centred on the physical navigation display
	var centre := Vector2(656,111)
	var rad := 88.0
	draw_circle(centre,rad+4.,Color("01121b"))
	draw_circle(centre,rad,Color("155880"))
	var normal := Vector2.DOWN.rotated(roll)
	var horizon := clampf(pitch*1.1,-.98,.98)*rad
	var theta := acos(horizon/rad)
	var points := PackedVector2Array()
	for i in 41: points.append(centre+normal.rotated(lerpf(-theta,theta,i/40.0))*rad)
	draw_colored_polygon(points,Color("553d2b"))
	draw_line(points[0],points[-1],ICE,3.,true)
	for i in range(-4,5):
		if not i: continue
		var delta := horizon + i*19.
		if absf(delta)>rad-14: continue
		var pos := centre+normal*delta
		var span := normal.orthogonal()*(26. if i%2==0 else 13.)
		draw_line(pos-span,pos+span,Color(.9,1.,1.,.75),2.,true)
	draw_arc(centre,rad,0,TAU,64,BLUE,2.5,true)
	for i in range(-6,7):
		var axis := Vector2.UP.rotated(i*PI/12.)
		draw_line(centre+axis*(rad-9. if i%2==0 else rad-5.),centre+axis*rad,WHITE,2.,true)
	for side in [-1,1]:
		var inner := centre + Vector2(14*side,0)
		draw_line(inner,centre+Vector2(50*side,0),AMBER,5.,true)
		draw_line(inner,inner+Vector2(0,9),AMBER,4.,true)
	draw_circle(centre,5.,AMBER)
	_path_marker(centre,rad)
	var meridian := -normal
	var across := meridian.orthogonal()
	draw_colored_polygon(PackedVector2Array([centre+meridian*(rad+1.),
			centre+meridian*(rad+14.)+across*7.,centre+meridian*(rad+14.)-across*7.]),WHITE)
	_text(422,48,"HDG",24,SOFT)
	_text(421,100,"%03d" % (roundi(heading)%360),44,WHITE,-1.,HORIZONTAL_ALIGNMENT_LEFT,true)
	_text(421,180,status,23,AMBER,142)
	_text(762,48,"SHIELD" if combat else "V/S",23,SOFT,129,HORIZONTAL_ALIGNMENT_RIGHT)
	_text(755,96,"%d%%" % roundi(shield*100.) if combat else "%+d" % roundi(climb),32,ICE,136,HORIZONTAL_ALIGNMENT_RIGHT)
	_text(735,180,location,22,WHITE,156,HORIZONTAL_ALIGNMENT_RIGHT)
	# Starboard radar with heading-up plan projection and live contacts
	var origin := Vector2(1027,112)
	for ring in 3: draw_arc(origin,31.*(ring+1),0,TAU,64,BLUE if ring==2 else LINE,2.,true)
	for i in 8:
		var ray := Vector2.UP.rotated(i*PI/4.)
		draw_line(origin+ray*9.,origin+ray*93.,LINE,1.)
	if not Game.settings.reduced_motion:
		draw_line(origin,origin+Vector2.UP.rotated(elapsed*1.35)*91.,Color(.27,.96,.96,.35),2.,true)
	for dot in contacts:
		if dot.z!=2.: continue
		var course := Vector2(dot.x,dot.y)*90.
		if course.length()>26.:
			draw_line(origin+course.normalized()*12.,origin+course-course.normalized()*14.,AMBER,2.5,true)
	draw_colored_polygon(PackedVector2Array([origin+Vector2(0,-11),origin+Vector2(-7,8),origin+Vector2(7,8)]),WHITE)
	for dot in contacts:
		var pt := origin+Vector2(dot.x,dot.y)*90.
		var tint := AMBER if dot.z==2. else HOT if dot.z<0. else ICE
		if dot.z<0.:
			var span := 9. if dot.z == -2. else 6.
			draw_colored_polygon(PackedVector2Array([pt+Vector2.UP*span,pt+Vector2.ONE*span,pt+Vector2(-span,span)]),tint)
		else: draw_circle(pt,6. if dot.z==2. else 4.5,tint)
		if dot.z==2.:
			draw_arc(pt,12.,0,TAU,24,WHITE,2.,true)
			if (combat or _intercept) and _lock_progress>.01:
				draw_arc(pt,16.,-PI*.5,-PI*.5+_lock_progress*TAU,28,AMBER,3.8,true)
	_text(1140,48,route_text,25,AMBER,152)
	_text(1140,99,range_text,31,WHITE,158)
	if (combat or _intercept) and route_text!="SECTOR":
		_text(1140,159,"CLOSURE",22,SOFT)
		_text(1140,196,"%+d M/S"%roundi(_closure),27,ICE,154)
	else:
		_text(1140,159,"CONTACTS" if combat else "LINK",21,SOFT)
		_text(1140,196,"%02d" % contacts.size() if combat else "ONLINE",26,ICE,154)
