class_name ExpeditionHUD
extends Control
## Ship and pressure-suit symbology. The body and flight information change
## with the pilot's task. Nothing from this layer enters a field photograph.
const COMBAT := preload("res://scripts/patrol/CombatDisplay.gd")
const ICE := Color("94e6fd")
const PAPER := Color("effaff")
const TINT := Color("b0c9db")
const GOLD := Color("ffc582")
const RED := Color("ff7752")
const MINT := Color("9bffd7")
const INK := Color(.003,.012,.024,.84)
var world: ExploreWorld
var instruments_off := false
var _width := 1920.
var _height := 1080.
var _scale := 1.
var _suit := false
var _seated := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _text(at: Vector2, value: String, height := 23, color := PAPER, letterhead := false,
		width := -1., alignment := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font := Styles.title_font() if letterhead else Styles.body_font()
	draw_string(font,at+Vector2(1,2),value,alignment,width,height,Color(.002,.006,.02,.88))
	draw_string(font,at,value,alignment,width,height,color)

const HINTS := {
	"Alt":"look_around","LMB":"fire_primary","RMB":"fire_secondary",
	"Z":"pursuit","Y":"toggle_enemies","Swap":"cycle_primary","Target":"cycle_target",
	"F":"exp_use", "R":"exp_scan", "P":"exp_capture", "T":"exp_follow",
	"U":"exp_focus", "F2":"exp_instruments", "Tab":"exp_journal", "Esc":"pause",
	"C":"camera_cycle", "N":"exp_landing", "H":"exp_leave", "X":"exp_brake",
	"B":"exp_route", "J":"exp_transfer", "K":"exp_dock", "G":"exp_gear", "L":"exp_light"
}
const PAD_HINTS := {"WASD":"LS","Mouse":"RS","Drag":"RS","Wheel":"RT / LT","[ ]":"LS"}

func _key(at: Vector2, key: String, hint: String, accent := PAPER) -> float:
	if Game.pad_active:
		if key in ["Alt","F2","Y","Z","Swap","Target"]: return at.x
		key = PAD_HINTS.get(key,key)
	elif key=="WASD":
		key = Game.action_hint("thrust_forward")+Game.action_hint("strafe_left")+Game.action_hint("thrust_back")+Game.action_hint("strafe_right")
	if HINTS.has(key): key = Game.action_hint(HINTS[key])
	var font := Styles.body_font()
	var wide := maxf(36.,font.get_string_size(key,HORIZONTAL_ALIGNMENT_LEFT,-1,22).x+18.)
	var total := wide + 32. + font.get_string_size(hint,HORIZONTAL_ALIGNMENT_LEFT,-1,23).x
	if at.x + total > _width-280.: return at.x
	draw_rect(Rect2(at+Vector2(0,-26),Vector2(wide,34)),Color(.027,.066,.094,.92))
	draw_rect(Rect2(at+Vector2(0,-26),Vector2(wide,34)),Color(accent,.56),false,2.1,true)
	_text(at,key,21,accent,false,wide,HORIZONTAL_ALIGNMENT_CENTER)
	_text(at+Vector2(wide+10,0),hint,23,accent)
	return at.x + total + 15.

func _fade(y: float, depth: float, intensity: float) -> void:
	var a := Color(.002,.009,.023,intensity)
	var b := Color(a,0.)
	draw_polygon(PackedVector2Array([Vector2(0,y),Vector2(_width,y),
		Vector2(_width,y+depth),Vector2(0,y+depth)]),PackedColorArray([a,a,b,b]))

func _draw() -> void:
	if not is_instance_valid(world) or world.mission == null: return
	if get_tree().paused:
		draw_rect(Rect2(Vector2.ZERO,size),Color(.006,.019,.035,.56))
		return
	if instruments_off: return
	_scale = clampf(float(Game.settings.hud_scale)/1.15,.84,1.23)
	_width = size.x / _scale
	_height = size.y / _scale
	draw_set_transform(Vector2.ZERO,0.,Vector2.ONE*_scale)
	_suit = is_instance_valid(world.astronaut)
	_seated = not _suit and world.camera_mode == 1
	var ship := world.ship
	if world.survey_camera.active():
		_camera_controls()
		return
	var cinematic := world.director.strength > .68
	_fade(0.,172.,.78 if not cinematic else .43)
	_fade(_height,-295. if not _seated else -74.,.95 if not cinematic else .54)
	if cinematic:
		var reveal := world.director.active == "Planet reveal"
		_text(Vector2(60,_height-102),world.planet.display_name if reveal else world.director.active.to_upper(),43,PAPER,true)
		var subtitle := "ORBITAL SURVEY    /    %.1f KM" % (world.altitude*.001) if reveal else world.planet.display_name
		_text(Vector2(62,_height-61),subtitle,22,ICE)
		_text(Vector2(_width-439,_height-62),"Flight input skips this view",21,TINT,false,380.,HORIZONTAL_ALIGNMENT_RIGHT)
		return
	_header()
	if _suit: _survey()
	elif not _seated: _telemetry()
	else:
		var key := Game.action_hint("exp_brake")+"    DISENGAGE" if ship.autopilot != ExploreShip.Mode.MANUAL else Game.action_hint("exp_landing")+("    LAUNCH" if ship.landed else "    DESCEND")
		if world.local_landing.available(world):
			var status: String = world.local_landing.status
			key = Game.action_hint("exp_landing")+"    LAND HERE" if status.is_empty() else status.to_upper()
		if not world.patrol.wave_live and not world.patrol.guns.trigger and world.patrol.guns.heat<.5 and world.patrol.down_time<=0.:
			_text(Vector2(_width*.5-235.,46.),key,21,GOLD,false,470.,HORIZONTAL_ALIGNMENT_CENTER)
	if not _suit and world.patrol: COMBAT.render(self,world.patrol)
	if not _seated and bool(Game.settings.flight_hints): _controls()
	if ship.thermal_trip or ship.contact_time > 0. or world.notification_timer > 0.:
		var notice := world.message
		if ship.contact_time>0.: notice = ship.contact_message
		if ship.thermal_trip: notice = "Boost inhibited · hull cooling"
		var w := Styles.body_font().get_string_size(notice,HORIZONTAL_ALIGNMENT_LEFT,-1,24).x+56.
		var at := Vector2((_width-w)*.5,128.)
		draw_rect(Rect2(at,Vector2(w,49)),INK)
		var tint := RED if ship.thermal_trip else GOLD
		draw_line(at,at+Vector2(0,49),tint,3.)
		_text(at+Vector2(0,33),notice,24,tint,false,w,HORIZONTAL_ALIGNMENT_CENTER)
	draw_set_transform(Vector2.ZERO)

func _camera_controls() -> void:
	var cam := world.survey_camera
	var subject: String = SurveyCamera.SPECIES[cam.subject]
	if cam.subject==SurveyCamera.Subject.PILOT: subject += "    /    "+("RB" if Game.pad_active else "1 – 3")+"  Framing"
	if cam.subject==SurveyCamera.Subject.MOONVEIL: subject += "     /     "+Game.action_hint("exp_follow")+"  Sunfin"
	_fade(0.,126.,.74)
	_fade(_height,-141.,.83)
	_text(Vector2(60.,72.),subject.to_upper(),27,PAPER,true)
	var optics := "%.0f°    /    %.1f M    /    %s" % [cam.lens,cam.range_m,"FOCUS" if cam.blur else "DEEP"]
	_text(Vector2(_width-550,72),optics,22,ICE,true,490.,HORIZONTAL_ALIGNMENT_RIGHT)
	var at := Vector2(60.,_height-54.)
	for pair in [["P","Photograph"],["Drag","Orbit"],["Wheel","Zoom"],["[ ]","Distance"],["U","Focus"],["F2","Hide"],["Esc","Close"]]:
		at.x = _key(at,pair[0],pair[1],ICE if pair[0]=="P" else PAPER)
	if world.notification_timer>0.:
		_text(Vector2(_width*.5-435.,72),world.message,23,GOLD,false,870.,HORIZONTAL_ALIGNMENT_CENTER)

func _header() -> void:
	var ship := world.ship
	var stage := "ORBIT"
	if world.altitude < world.planet.atmosphere_height: stage = "ATMOSPHERE"
	if ship.flight.heating > .032: stage = "ENTRY"
	if world.clearance < 250.: stage = "LOW FLIGHT"
	if world.local_landing.overhead(world): stage = "LANDING VIEW"
	if ship.landed: stage = "LANDED"
	if world.navigator.active: stage = "TRANSFER"
	if world.port.leg!=MeridianPort.Leg.IDLE: stage = "MERIDIAN"
	if ship.berthed: stage = "DOCKED"
	if _suit:
		stage = "CABIN" if world.astronaut.inside else ("EVA" if world.astronaut.zero_gravity else ("SUBMERGED" if world.astronaut.swimming else "SURFACE"))
	if _suit and world.astronaut.magnetic_boots: stage = "MAGNETIC BOOTS"
	if _suit and world.astronaut.swimming:
		var water := world.astronaut.water
		stage = "DIVE" if water.eye_depth>.05 else "AFLOAT"
		if water.emergency: stage = "AUTO ASCENT"
	var left := Vector2(59,64)
	# The survey glyph echoes the angled flight-deck engineering marks.
	for i in 3:
		var edge := left+Vector2(i*9.,0.)
		draw_line(edge,edge+Vector2(12.,-23.),GOLD if i==0 else ICE,5.,true)
	_text(left+Vector2(49,0),world.planet.display_name,29,PAPER,true)
	_text(left+Vector2(0,41),_objective(),24,PAPER,false,710.)
	_text(Vector2(_width-526,63),stage,25,ICE,true,467.,HORIZONTAL_ALIGNMENT_RIGHT)
	var detail := world.biome_name
	if world.port.leg!=MeridianPort.Leg.IDLE or ship.berthed:
		detail = "Meridian   /   Pad 14"
		if not ship.berthed: detail = "Pad 14   /   %.1f m" % world.port.standoff(ship)
	elif not _suit and world.altitude > world.planet.atmosphere_height+2000.:
		detail = "Next   /   "+world.bodies[world.destination].definition.display_name.capitalize()
		if world.navigator.active: detail += "    %.1f km" % (world.navigator.remaining*.001)
	elif _suit and world.astronaut.inside: detail = ShipDB.SHIPS[ship.ship_id].label
	elif _suit and world.astronaut.zero_gravity: detail = "Airlock   /   %.1f m" % world.astronaut.global_position.distance_to(ship.to_global(world.interior.airlock))
	elif _suit and world.astronaut.swimming:
		var water := world.astronaut.water
		detail = "%.1f m deep    /    +%.0f kPa    /    %.1f m to bed" % [water.eye_depth,water.pressure,water.bottom]
	elif not world.planet.is_moon: detail += "   /   " + WeatherSystem.NAMES[world.weather.state]
	_text(Vector2(_width-660,104),detail,23,TINT,false,601.,HORIZONTAL_ALIGNMENT_RIGHT)

func _objective() -> String:
	var ship := world.ship
	if world.port.leg!=MeridianPort.Leg.IDLE: return MeridianPort.PHASES[world.port.leg]
	if ship.berthed:
		if not _suit: return Game.action_hint("exp_leave")+" to explore the deck   /   "+Game.action_hint("exp_landing")+" to depart"
		if world.astronaut.inside: return "Pilot seat ahead   /   Airlock aft"
		if world.journal.data.stations.has(world.planet.id): return "Link secured   /   Return to the ramp"
		return "Walk around the ship and link at the terminal"
	if world.navigator.active: return "Transferring to "+world.bodies[world.destination].definition.display_name.capitalize()
	if world.patrol and world.patrol.wave_live and not _suit and ship.autopilot == ExploreShip.Mode.MANUAL:
		var count: int = world.patrol.contact_count()
		return "%s   /   %d of 3    ·    %d %s"%[world.patrol.CALLS[world.patrol.wave],world.patrol.wave+1,count,"contact" if count==1 else "contacts"]
	if ship.autopilot == ExploreShip.Mode.ASCEND: return "Climbing to a stable orbit"
	if ship.autopilot == ExploreShip.Mode.DESCEND: return "Settling onto local terrain" if world.local_landing.active() else "Approaching the survey site"
	if not _suit and not ship.landed and world.local_landing.available(world):
		if world.local_landing.overhead(world): return "Nose at twelve   /   Centre both drift markers"
		return Game.action_hint("camera_cycle")+(" twice" if world.camera_mode==0 else "")+" for landing view   /   "+Game.action_hint("exp_landing")+" to land here"
	if not _suit and not ship.landed and world.mission.landed_once: return "Fly to a clearing or return to the survey site"
	if _suit and world.astronaut.zero_gravity:
		return "Approaching the airlock" if world.astronaut.tether else "Spacewalk   /   "+Game.action_hint("exp_use")+" to retrieve within 300 m"
	if _suit and world.astronaut.swimming:
		if world.astronaut.water.emergency: return "Oxygen reserve   /   Collar inflated   /   Return to ship"
		if world.mission.trail==SurveyMission.Trail.COVE:
			if world.mission.hydrophone:
				if world.mission.expedition_complete: return "Linnet Cove    /    Study complete"
				return "%s follow reef life    /    %s photograph both species" % [Game.action_hint("exp_follow"),Game.action_hint("exp_capture")]
			if world.active_body.reef.in_range(world.astronaut):
				return "Echo-7 in range    /    "+Game.action_hint("exp_scan")+" to recover the recordings"
		var rise := Game.action_hint("thrust_forward" if Game.pad_active else "move_up")
		var dive := Game.action_hint("thrust_back" if Game.pad_active else "move_down")
		return "%s rise    /    %s dive    /    Release to hold depth"%[rise,dive]
	if _suit and world.astronaut.inside and not world.mission.scanned:
		if world.interior.open: return "Walk down the aft ramp"
		return "Walk aft to the airlock   /   "+("LS ↓" if Game.pad_active else Game.action_hint("thrust_back"))+" to back up"
	if not world.mission.landed_once: return "Land at the survey site"
	if _suit and not world.astronaut.inside:
		if world.mission.trail==SurveyMission.Trail.RAMP: return "Return to the boarding ramp"
		if world.mission.trail==SurveyMission.Trail.COVE: return "Follow the inlet trail   /   Dive to Echo-7"
	if world.mission.complete: return "Survey complete   /   Records secured"
	if _suit and not world.astronaut.inside:
		if not world.mission.scanned: return "Scan the ground with "+Game.action_hint("exp_scan")
		if world.mission.photographed and world.mission.recovered: return "Return to the boarding ramp"
	return world.mission.status.get_slice(" · ",0)

func _drift_scope(ship: ExploreShip) -> void:
	# Two scales on either side leave the hull and the landscape visible.
	var center := Vector2(_width,_height)*.5
	var radius := minf(_width*.27,_height*.34)
	var drift := Vector2(ship.velocity.dot(world.camera.basis.x),-ship.velocity.dot(world.camera.basis.y))
	var clear := world.local_landing.status.is_empty()
	var color := MINT if clear else GOLD
	for side: int in [-1,1]:
		var start := 0. if side==1 else PI
		draw_arc(center,radius,start-.68,start+.68,38,Color(INK,.64),6.,true)
		draw_arc(center,radius,start-.68,start+.68,38,Color(color,.86),2.,true)
		for i in range(-4,5):
			var axis := Vector2.from_angle(start+float(i)*.16)
			draw_line(center+axis*radius,center+axis*(radius+(19. if i==0 else 8.)),color,2.,true)
		var pin := center+Vector2(radius*side,0.)
		# Each scale shows one axis of motion, from -8 to +8 m/s.
		var speed := drift.x if side<0 else drift.y
		var point := center+Vector2.from_angle(start+clampf(speed/8.,-1.,1.)*.64*side)*radius
		draw_circle(point,9.,INK)
		draw_circle(point,5.,color)
		_text(pin+Vector2(38. if side>0 else -198.,8.),("FWD " if side>0 else "SIDE ")+("%+.1f"%(-speed if side>0 else speed)),20,color,true,160.,HORIZONTAL_ALIGNMENT_LEFT if side>0 else HORIZONTAL_ALIGNMENT_RIGHT)

func _telemetry() -> void:
	var ship := world.ship
	var temp := ship.flight.hull_temperature
	var danger := smoothstep(690.,1140.,temp)
	var tint := ICE.lerp(RED,danger)
	var base := _height - 127.
	var x := 60.
	_text(Vector2(x,base-52),"VELOCITY    /    M/S",19,TINT)
	_text(Vector2(x,base),"%d" % roundi(ship.velocity.length()),41,PAPER,true)
	var berth := ship.berthed or world.port.leg!=MeridianPort.Leg.IDLE
	var separation := world.clearance
	if berth:
		separation = world.port.to_local(ship.position).y-MeridianPort.STAND.y
		if absf(separation)<.05: separation = 0.
	_text(Vector2(x+234,base-52),"ABOVE PAD    /    M" if berth else "CLEARANCE    /    M",19,TINT)
	_text(Vector2(x+234,base),"%.1f" % separation if absf(separation)<99.9 else "%d" % roundi(separation),41,PAPER,true)
	var r := _width-340.
	_text(Vector2(r,base-53),"HULL   /   %d K" % roundi(temp),21,tint)
	for i in 30:
		var hot := i < (temp-170.)/42.
		draw_rect(Rect2(r+i*9.4,base-38,6.,12.),tint if hot else Color(.36,.5,.61,.54))
	var phase := "GEAR " + ("DOWN" if ship.gear_down else "UP")
	if ship.flight.density > .001: phase += "    /    MACH %.2f" % ship.flight.mach
	_text(Vector2(r,base+5),phase,20,PAPER)
	if ship.landed: return
	if world.local_landing.overhead(world): _drift_scope(ship)
	if not berth and ship.autopilot==ExploreShip.Mode.MANUAL:
		var state := "ASSIST" if ship.assist else "INERTIAL"
		var accent := ICE if ship.assist else GOLD
		if ship.handling.stopping: state = "BRAKING"
		elif ship.handling.boost: state = "BOOST"
		elif ship.assist and ship.handling.approach>.1: state = "PRECISION"
		elif ship.assist and not ship.pursuit.is_zero_approx(): state = "PURSUIT"
		_text(Vector2(x,base-85),state,21,accent,true)
		if world.local_landing.available(world):
			var status: String = world.local_landing.status
			var descent := ship.vertical_speed
			var info := "LAND HERE" if status.is_empty() else status.to_upper()
			var hue := MINT if status.is_empty() and descent>=-ExploreShip.SAFE_VERTICAL else GOLD
			_text(Vector2(x+234,base-85),"%+.1f M/S    /    %s"%[descent,info],20,hue)
		elif ship.velocity.length()>12. and ship.assist:
			_text(Vector2(x+234,base-85),"STOP IN    %.1f M"%ship.handling.braking_distance if ship.handling.braking_distance<10. else "STOP IN    %.0f M"%ship.handling.braking_distance,20,ICE)
	if berth and world.port.standoff(ship)>295.:
		_waypoint(world.port.indicator(ship.position),"MERIDIAN",world.port.standoff(ship))
	var level := Vector2(_width*.5,_height*.49)
	# Actual velocity marker. It remains hidden when the vector is off screen.
	if ship.velocity.length()>9.:
		var along := ship.global_position + ship.velocity.normalized()*900.
		if not world.camera.is_position_behind(along):
			var p := world.camera.unproject_position(along) / _scale
			if p.distance_to(level)<_height*.32:
				draw_arc(p,10.,0.,TAU,24,Color(ICE,.88),2.,true)
				for s in [-1,1]: draw_line(p+Vector2(10*s,0),p+Vector2(24*s,0),ICE,2.)
				draw_line(p-Vector2(0,10),p-Vector2(0,20),ICE,2.)

func _survey() -> void:
	var person := world.astronaut
	var station := world.interior.lock.foot if world.ship.landed else world.interior.airlock
	var d := world.ship.to_local(person.global_position).distance_to(station)
	if not person.inside and world.ship.berthed:
		var linked: bool = world.journal.data.stations.has(world.planet.id)
		var point := world.ship.to_global(station) if linked else world.port.to_global(MeridianPort.TERMINAL)+world.port.global_basis.y*1.73
		var distance := person.global_position.distance_to(point)
		if distance>4.: _waypoint(point,"RAMP" if linked else "TERMINAL",distance)
		else: _text(Vector2(_width*.5-210.,_height-158.),Game.action_hint("exp_use")+"   Board" if linked else Game.action_hint("exp_scan")+"   Link observatory",24,GOLD,false,420.,HORIZONTAL_ALIGNMENT_CENTER)
	elif not person.inside:
		var reading := world.mission
		if reading.scan_age<3.45:
			# Keep the instrument to starboard of the helmet, the ramp
			# handrail and the scan target even with the HUD enlarged.
			var extent := minf(458.,_width*.34)
			var origin := Vector2(_width-extent-54.,_height-243.)
			var progress := clampf(reading.scan_age/1.49,0.,1.)
			draw_rect(Rect2(origin,Vector2(extent,90)),Color(.008,.033,.052,.83))
			draw_line(origin,origin+Vector2(extent*progress,0),ICE,2.4)
			var sampled := "ANALYSING" if progress<.34 else reading.sample.to_upper()
			_text(origin+Vector2(0,36),sampled,22,ICE,true,extent,HORIZONTAL_ALIGNMENT_CENTER)
			_text(origin+Vector2(0,69),reading.reading,24,PAPER,false,extent,HORIZONTAL_ALIGNMENT_CENTER)
		var on_ramp := world.ship.to_local(person.global_position)
		if not person.boarding and not person.zero_gravity and world.interior.can_board(on_ramp) and not bool(Game.settings.flight_hints):
			_text(Vector2(_width*.5-210.,_height-158.),Game.action_hint("exp_use")+"   Board via ramp",24,GOLD,false,420.,HORIZONTAL_ALIGNMENT_CENTER)
		var signal_node := world.mission.signal_marker
		var point := signal_node.global_position + signal_node.global_basis.y*2.35
		if world.mission.trail!=SurveyMission.Trail.RELAY:
			point = world.mission.trail_marker()
		var dist := person.global_position.distance_to(point)
		if not person.zero_gravity and dist<4000. and (dist>3. or world.mission.trail!=SurveyMission.Trail.RAMP):
			_waypoint(point,world.mission.trail_label(),dist)
	_text(Vector2(_width-529,_height-60),"O2   %d%%" % roundi(person.suit_oxygen),23,GOLD if person.water.emergency else MINT,true,470.,HORIZONTAL_ALIGNMENT_RIGHT)

func _waypoint(point: Vector3, title: String, distance: float) -> void:
	var p := world.camera.unproject_position(point)/_scale
	if world.camera.is_position_behind(point):
		p = Vector2(_width-96. if world.camera.to_local(point).x>0 else 96.,_height*.5)
	p.x = clampf(p.x,110.,_width-110.)
	p.y = clampf(p.y,228.,_height-208.)
	var col := MINT if distance < 12. else GOLD
	draw_rect(Rect2(p-Vector2(84.,55.),Vector2(168.,37.)),Color(.003,.012,.024,.68))
	_text(p-Vector2(87.,28.),"%s   %d M" % [title,roundi(distance)],21,col,false,174.,HORIZONTAL_ALIGNMENT_CENTER)
	var diamond := PackedVector2Array([p+Vector2(0,-10),p+Vector2(10,0),p+Vector2(0,10),p+Vector2(-10,0),p+Vector2(0,-10)])
	draw_polyline(diamond,INK,5.,true)
	draw_polyline(diamond,col,2.4,true)

func _controls() -> void:
	var at := Vector2(60.,_height-59.)
	var ship := world.ship
	if _suit:
		var local := ship.to_local(world.astronaut.global_position)
		if world.astronaut.inside:
			if local.distance_to(world.interior.seat)<2.5: at.x = _key(at,"F","Pilot",ICE)
			if local.distance_to(world.interior.airlock)<3.: at.x = _key(at,"F","Seal" if world.interior.open else "Open hatch",ICE)
			at.x = _key(at,"WASD","Walk")
			at.x = _key(at,"Mouse","Look")
		else:
			if world.astronaut.zero_gravity:
				at.x = _key(at,"F","Release" if world.astronaut.tether else "Retrieve",ICE)
				at.x = _key(at,"X","Brake")
			elif world.astronaut.boarding:
				at.x = _key(at,"F","Stop boarding",ICE)
			elif world.interior.can_board(local):
				at.x = _key(at,"F","Board",ICE)
			at.x = _key(at,"R","Link" if ship.berthed else "Scan",ICE)
			at.x = _key(at,"P","Photograph")
			at.x = _key(at,"Tab","Journal")
			if ship.landed and not ship.berthed: at.x = _key(at,"B","Trail")
			var reef := world.active_body.reef
			if reef and world.astronaut.swimming and reef.followable(world.astronaut.global_position):
				at.x = _key(at,"T","Reef")
			elif world.active_body.colony and world.active_body.colony.visible: at.x = _key(at,"T","Glider")
		at.x = _key(at,"C","View")
		at.x = _key(at,"L","Light")
	else:
		if ship.landed:
			at.x = _key(at,"H","Leave seat",ICE)
			at.x = _key(at,"N","Depart" if ship.berthed else "Launch")
		elif ship.autopilot != ExploreShip.Mode.MANUAL:
			at.x = _key(at,"X","Cancel and brake",ICE)
		else:
			if world.patrol and world.patrol.wave_live and world.camera_mode==0:
				at.x = _key(at,"LMB","Fire",ICE)
				if Game.pad_active: at.x = _key(at,"RB + LB","Missile")
				else: at.x = _key(at,"RMB","Missile")
				at.x = _key(at,"Z","Hold to track")
				at.x = _key(at,"Target","Target")
				at.x = _key(at,"Swap","Guns")
				at.x = _key(at,"N","Land")
				at.x = _key(at,"Y","Enemies")
			elif world.altitude >= world.planet.orbit_height()*.80:
				at.x = _key(at,"N","Guided descent",ICE)
				at.x = _key(at,"B","Destination")
				at.x = _key(at,"J","Transfer")
				if world.port.available(ship): at.x = _key(at,"K","Dock")
				at.x = _key(at,"H","Leave seat")
			else:
				at.x = _key(at,"N","Land here" if world.local_landing.available(world) else "Guided descent",ICE)
				at.x = _key(at,"G","Gear")
				at.x = _key(at,"X","Brake")
		at.x = _key(at,"C","View")
		at.x = _key(at,"Alt","Look")
		_text(Vector2(_width-333.,at.y),Game.action_hint("pause")+"    Flight guide",22,TINT,false,272.,HORIZONTAL_ALIGNMENT_RIGHT)
