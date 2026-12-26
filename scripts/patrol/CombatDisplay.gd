extends RefCounted
## Project the aim ray and each fire-control contact through the live camera.
## Draw inside the expedition HUD transform so eye relief, UI scale, FOV and
## cockpit camera motion affect the flight and ordnance symbols together.
const SKY := Color("89e4ff")
const PAPER := Color("f5faff")
const MARK := Color("ffcb80")
const RED := Color("ff754f")
const MINT := Color("8affce")
const SHADOW := Color(.003,.012,.026,.81)
const TRACK := Color(.23,.36,.45,.79)

static func _line(h: Control, a: Vector2, b: Vector2, ink: Color, width := 2.) -> void:
	h.draw_line(a,b,SHADOW,width+2.6,true)
	h.draw_line(a,b,ink,width,true)

static func _gauge(h: Control, at: Vector2, label: String, fraction: float, ink: Color, w: float) -> void:
	h._text(at,label,18,PAPER)
	var xy := at+Vector2(62,-13)
	h.draw_rect(Rect2(xy-Vector2(2,2),Vector2(w+4,15)),SHADOW)
	h.draw_rect(Rect2(xy,Vector2(w,11)),TRACK)
	h.draw_rect(Rect2(xy,Vector2(w*clampf(fraction,0.,1.),11)),ink)
	for i in 4:
		var s := xy+Vector2((i+1)*w*.2,0)
		h.draw_line(s,s+Vector2(0,11),SHADOW,2.)

static func _brackets(h: Control, xy: Vector2, focus: bool, ink: Color) -> void:
	var outer := 24. if focus else 16.
	for axis in [Vector2(-1,-1),Vector2(-1,1),Vector2(1,1),Vector2(1,-1)]:
		var a: Vector2 = xy+axis*outer
		_line(h,a,a-Vector2(axis.x*outer*.55,0),ink,2.4)
		_line(h,a,a-Vector2(0,axis.y*outer*.55),ink,2.4)

static func _contact(h: Control, flight: Node, t: Node3D, size: Vector2) -> void:
	var cam: Camera3D = flight.world.camera
	var focus: bool = flight.guns.target==t
	if t is Subsystem and not focus: return
	var in_lock: bool = focus and flight.guns.lock>=1.
	var color := MINT if in_lock else (MARK if focus else RED)
	var screen: Vector2 = cam.unproject_position(t.global_position)/h._scale
	var edge := Rect2(Vector2(84,202),size-Vector2(168,459))
	if not cam.is_position_behind(t.global_position) and edge.has_point(screen):
		_brackets(h,screen,focus,color)
		if not focus: return
		var distance := t.global_position.distance_to(flight.ship.global_position)
		var x := clampf(screen.x-125.,40.,size.x-290.)
		h._text(Vector2(x,screen.y-37.),"%s   %d m"%[flight.guns.description(t),roundi(distance)],20,color,false,250.,HORIZONTAL_ALIGNMENT_CENTER)
		var pos := screen+Vector2(-38,34)
		h.draw_rect(Rect2(pos-Vector2.ONE*2.,Vector2(80,9)),SHADOW)
		h.draw_rect(Rect2(pos,Vector2(76.*flight.guns.condition(t),5.)),color)
		if flight.guns.lock>.01:
			h.draw_arc(screen,32.,-PI*.5,-PI*.5+TAU*flight.guns.lock,40,MINT,2.9,true)
		var aim: Vector3 = flight.ship.global_position+flight.guns.lead_dir()*distance
		if not cam.is_position_behind(aim):
			var p: Vector2 = cam.unproject_position(aim)/h._scale
			if screen.distance_to(p)>35. and edge.has_point(p):
				h.draw_dashed_line(screen.lerp(p,.3),p,Color(SKY,.76),1.6,6.)
				h.draw_arc(p,7.,0.,TAU,18,SKY,2.,true)
		return
	var bearing := cam.to_local(t.global_position)
	var direction := Vector2(bearing.x,-bearing.y).normalized()
	if direction.is_zero_approx(): direction = Vector2.DOWN
	var side := direction.orthogonal()
	var center := size*.5
	var arrow := center+direction*(size.y*(.29 if focus else .32))
	h.draw_colored_polygon(PackedVector2Array([arrow+direction*15.,arrow-direction*9.+side*9.,arrow-direction*4.,arrow-direction*9.-side*9.]),color)
	if focus:
		h._text(arrow-direction*28.-Vector2(77,-5),"%d m"%roundi(bearing.length()),20,color,false,154.,HORIZONTAL_ALIGNMENT_CENTER)

static func render(h: Control, flight: Node) -> void:
	if not flight.combat_view() or flight.world._freelook: return
	var ship: ExploreShip = flight.ship
	var gun: Node = flight.guns
	var size := Vector2(h._width,h._height)
	var mid := size*.5
	var cam: Camera3D = flight.world.camera
	var armed: bool = not gun.inhibited
	if armed and (flight.wave_live or gun.trigger):
		var aim := ship.global_position - ship.global_basis.z*500.
		if not cam.is_position_behind(aim):
			var p: Vector2 = cam.unproject_position(aim)/h._scale
			var ink := MINT if flight.hit_time>0. else PAPER
			for i in 4:
				var radial := Vector2.RIGHT.rotated(i*PI*.5)
				var gap: float = 10.+gun.battery.last_spread_mult*2.
				_line(h,p+radial*gap,p+radial*(gap+10.),ink)
			h.draw_circle(p,3.,SHADOW)
			h.draw_circle(p,1.8,ink)
		for contact in gun.hostile_targets(): _contact(h,flight,contact,size)
	if flight.damage_time>0. and float(Game.settings.flash_intensity)>0.:
		var bearing: Vector3 = cam.global_basis.inverse()*flight.last_attack
		var angle := atan2(-bearing.y,bearing.x)
		h.draw_arc(mid,size.y*.21,angle-.35,angle+.35,26,Color(RED,clampf(flight.damage_time*2.*Game.settings.flash_intensity,0.,1.)),8.,true)
	if not armed and flight.down_time<=0.: return
	if not flight.wave_live and not gun.trigger and flight.down_time<=0. and gun.heat<.5: return
	var spec: Dictionary = gun.specification
	var x := mid.x-276.
	var y := 61. if h._seated else size.y-180.
	var main: String = gun.battery.group_label()
	if gun.tripped: main = "Cooling"
	if flight.down_time>0.: main = "Recovery   %ds"%ceili(flight.down_time)
	var aux := "%s  ×%d"%[str(gun.rack.label).trim_suffix(" Missiles"),gun.missiles]
	if gun.reload_time>0.: aux = "Cycling   %.1fs"%gun.reload_time
	elif gun.lock>=1.: aux = "LOCKED   /   "+aux
	if gun.warning>0.:
		var action := "RB + B" if Game.pad_active else Game.action_hint("exp_flares")
		aux = "INBOUND   /   %s  Flares ×%d"%[action,gun.decoys]
	var a := Vector2(x,y)
	h.draw_rect(Rect2(a-Vector2(18,25),Vector2(588,96)),Color(SHADOW,.7))
	h.draw_line(a-Vector2(18,25),a+Vector2(570,-25),Color(SKY,.52),1.5)
	h._text(a,main,20,RED if gun.tripped else SKY,false,275.)
	h._text(a+Vector2(285,0),aux,20,RED if gun.warning>0. else MINT if gun.lock>=1. else MARK,false,267.,HORIZONTAL_ALIGNMENT_RIGHT)
	var defense: Vector2 = flight.shield/float(spec.shield)
	_gauge(h,a+Vector2(0,31),"FWD",defense.x,SKY,104.)
	_gauge(h,a+Vector2(189,31),"AFT",defense.y,SKY,104.)
	_gauge(h,a+Vector2(378,31),"HULL",flight.hull/spec.hull,MINT if flight.hull>spec.hull*.35 else RED,112.)
	_gauge(h,a+Vector2(0,58),"PWR",gun.charge/spec.energy,SKY,193.)
	_gauge(h,a+Vector2(285,58),"HEAT",gun.heat/spec.heat_cap,MARK if not gun.tripped else RED,205.)
