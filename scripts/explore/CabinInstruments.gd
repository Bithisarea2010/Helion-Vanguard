class_name CabinInstruments
extends Control
## Ship-local engineering, navigation and pressure displays. A single 8 Hz
## instrument atlas keeps all three wall screens in sync at low CPU cost.
const TILE := Vector2i(512,288)
const INK := Color("06141e")
const CYAN := Color("81eef5")
const BLUE := Color("397593")
const PAPER := Color("f5fcfe")
const LIGHT := Color("b0d7e5")
const GOLD := Color("ffbf64")
const MINT := Color("9bffd7")
var world: ExploreWorld
var atlas: SubViewport
var screens: Array[MeshInstance3D] = []
var _delay := 0.
var _profile := PackedVector2Array()
var _grid := PackedVector2Array()
var _from := Vector3.ZERO
var _terrain_id := ""
var _high := 0.
var _low := 0.

func connect_panels(vehicle: ExploreWorld, cabin: Node3D, parent: Node3D) -> void:
	world = vehicle
	atlas = SubViewport.new()
	atlas.name = "EngineeringBuffer"
	atlas.size = Vector2i(TILE.x*3,TILE.y)
	atlas.disable_3d = true
	atlas.render_target_update_mode = SubViewport.UPDATE_DISABLED
	parent.add_child(atlas)
	size = Vector2(atlas.size)
	atlas.add_child(self)
	var names := ["CabinFlight","CabinPower","CabinAir"]
	for i in 3:
		var screen := cabin.find_child(names[i],true,false) as MeshInstance3D
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_texture = atlas.get_texture()
		m.uv1_scale = Vector3((TILE.x-3.)/atlas.size.x,.986,1.)
		m.uv1_offset = Vector3((TILE.x*i+1.5)/atlas.size.x,.007,0.)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		m.disable_fog = true
		screen.material_override = m
		screens.append(screen)

func refresh(dt: float) -> void:
	_delay -= dt
	if _delay > 0. or not world.initialized: return
	_delay = .125
	if world.planet.id != _terrain_id or world.ship.position.distance_to(_from)>80. or _profile.is_empty():
		_ground_profile()
	queue_redraw()
	atlas.render_target_update_mode = SubViewport.UPDATE_ONCE

func _ground_profile() -> void:
	_from = world.ship.position
	_terrain_id = world.planet.id
	_profile.clear()
	_grid.clear()
	var site := world.survey_direction
	var tangent := PlanetDefinition.tangent_frame(site)
	_high = -INF
	_low = INF
	for i in 64:
		var t := float(i)/63.
		var dir := (site + tangent.z*(.25-t)*(4200./world.planet.radius)).normalized()
		var height := world.planet.ground_at(world.sampler,dir)
		_high = maxf(height,_high)
		_low = minf(height,_low)
		_profile.append(Vector2(24.+t*462.,height))
	for i in 64:
		_profile[i].y = 190.-99.*(_profile[i].y-_low)/maxf(_high-_low,1.)
	_grid.append_array(_profile)
	_grid.append(Vector2(486.,197.))
	_grid.append(Vector2(24.,197.))

func _print(value: String,x: float,y: float,px: int,ink := PAPER,titled := false) -> void:
	draw_string(Styles.title_font() if titled else Styles.body_font(),Vector2(x,y),value,HORIZONTAL_ALIGNMENT_LEFT,-1.,px,ink)

func _header(x: float,id: String,word: String) -> void:
	draw_set_transform(Vector2(x,0))
	draw_rect(Rect2(0,0,512,288),INK)
	draw_rect(Rect2(0,0,512,46),Color("0d334b"))
	draw_rect(Rect2(19,15,12,16),GOLD)
	_print(word,46,33,22,PAPER,true)
	_print(id,417,33,20,CYAN,true)
	for j in 17:
		draw_line(Vector2(25+j*28,49),Vector2(25+j*28,54+(3 if j%4==0 else 0)),BLUE,1.8)

func _meter(x: float,y: float,frac: float,accent: Color) -> void:
	for i in 22:
		draw_rect(Rect2(x+9*i,y,7,18),accent if float(i)/22.<frac else Color("184056"))

func _draw() -> void:
	if not is_instance_valid(world) or not world.initialized: return
	var ship := world.ship
	_header(0,"01","SURVEY TRANSECT")
	_print(world.planet.display_name,23,81,22,CYAN,true)
	_print("4.20 KM",385,79,20,LIGHT)
	if _grid.size()>3:
		draw_colored_polygon(_grid,Color("15516a"))
		draw_polyline(_profile,CYAN,2.1,true)
		for j in 10: draw_line(Vector2(25+j*51,90),Vector2(25+j*51,194),Color(BLUE,.37),1.)
		var mark := _profile[16]
		draw_line(Vector2(mark.x,97),Vector2(mark.x,196),GOLD,2.)
		draw_circle(mark,5.,GOLD)
		_print("SITE",mark.x+6.,113,18,GOLD,true)
	_print("MIN   %d M          MAX   %d M" % [roundi(_low),roundi(_high)],22,229,22,LIGHT)
	_print("RELAY   /   "+("ONLINE" if world.mission.recovered else "NO LINK"),22,267,23,MINT if world.mission.recovered else GOLD,true)
	_header(TILE.x,"02","THERMAL CONTROL")
	var t := ship.flight.hull_temperature
	_print("%d K" % roundi(t),24,117,49,PAPER,true)
	_print("HULL",27,146,21,CYAN,true)
	var limits := ["COOL","HOT","LIMIT"]
	_print(limits[2 if ship.thermal_trip else (1 if t>700. else 0)],259,96,23,GOLD if t>700 else MINT,true)
	_meter(260,112,clampf(t/1350.,0.,1.),GOLD if t>700. else CYAN)
	for i in 4:
		var x := 81.+i*116.
		draw_arc(Vector2(x,210),33,0,TAU,32,BLUE,5.,true)
		var arc := TAU*ship.gear_extension
		draw_arc(Vector2(x,210),33,-PI*.5,-PI*.5+arc,32,MINT,5.,true)
		_print(["FL","FR","AL","AR"][i],x-16.,219,20,PAPER,true)
	_print("GEAR   /   "+("DEPLOYED" if ship.gear_down else "STOWED"),24,275,19,LIGHT,true)
	_header(TILE.x*2,"03","PRESSURE SYSTEMS")
	var gas_constant := 192.0 if world.active_body.is_arid else 287.05
	var pressure := world.planet.density_at(world.altitude)*gas_constant*288.15*.001
	var lock := world.interior.lock
	var sealed := lock.aperture<.001
	_print("EXTERIOR",22,94,20,LIGHT,true)
	_print("%.2f kPa" % pressure,21,141,42,PAPER,true)
	_print("SUIT",360,94,20,LIGHT,true)
	var reserve := world.astronaut.suit_oxygen if world.astronaut else 100.
	_print("%d%%" % roundi(reserve),351,138,33,MINT,true)
	var open := lock.aperture
	for i in [-1,1]:
		var x: float = 125.+(90.+20.*open)*i
		draw_rect(Rect2(x if i<0 else x-85.,175,85,73),Color("125067"),true)
		draw_rect(Rect2(x if i<0 else x-85.,175,85,73),CYAN,false,2.)
		for j in 5: draw_rect(Rect2(x+8+j*14 if i<0 else x-77+j*14,183,6,13),GOLD)
	_print("AIRLOCK",259,200,20,LIGHT,true)
	_print("SEALED" if sealed else "OPEN",259,241,30,MINT if sealed else GOLD,true)
	_print("LOCAL  %02d   /   %02d" % [int(fposmod(world.time_of_day*24.+6.,24.)),int(fposmod(world.time_of_day*1440.,60.))],22,276,19,LIGHT,true)
	draw_set_transform(Vector2.ZERO)
