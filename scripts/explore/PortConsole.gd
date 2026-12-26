class_name PortConsole
extends Node3D
## A layered, bevelled gate interlock. The physical screen only allocates its
## private viewport when the ship reaches the landing apron.
var ui: PortTelemetry
var display: SubViewport
var bezel := MeshInstance3D.new()
var screen := MeshInstance3D.new()
var _mesh := ArrayMesh.new()
var _metal := StandardMaterial3D.new()
var _status := StandardMaterial3D.new()
var _frame_time := .0
var _up := false
var _builder := SurfaceTool.new()

func _ready() -> void:
	name = "TelemetryInterlock"
	_metal.vertex_color_use_as_albedo = true
	_metal.vertex_color_is_srgb = true
	_metal.metallic = .58
	_metal.roughness = .36
	_metal.cull_mode = BaseMaterial3D.CULL_DISABLED
	_status.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_status.disable_fog = true
	_status.albedo_color = Color(1.1,.71,.24)
	_status.cull_mode = BaseMaterial3D.CULL_DISABLED
	_builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	_builder.set_material(_metal)
	var steel := Color("778290")
	var black := Color("111923")
	var shell := Color("263447")
	var orange := Color("dd802c")
	_plate(0.,0.,-.13,2.38,1.19,.137,.10,.018,black)
	_plate(0.,0.,-.031,2.32,1.14,.127,.097,.012,steel)
	_plate(0.,0.,.004,2.28,1.069,.121,.092,.008,shell)
	_plate(.0,.0,.035,1.928,.925,.063,.035,.01,black)
	_plate(.0,.0,.051,1.875,.865,.026,.031,.004,steel)
	_plate(.0,.0,.068,1.863,.853,.021,.022,.004,black)
	for k in [-1,1]:
		_plate(k*1.04,0.,.017,.154,1.,.115,.056,.012,steel)
		_plate(k*1.04,0.,.053,.145,.70,.079,.025,.008,black)
		for j in 17:
			_plate(k*1.04,-.265+j*.033,.078,.115,.016,.045,.003,.003,shell)
		for side in [-1,1]:
			_plate(k*1.036,side*.408,.083,.073,.073,.032,.021,.006,black)
			_plate(k*1.036,side*.408,.092,.055,.055,.022,.017,.006,steel)
			_plate(k*1.036,side*.408,.104,.033,.011,.006,.003,.002,black)
			_plate(k*.797,side*.48,.044,.281,.038,.021,.01,.004,orange)
			_plate(k*.405,side*.48,.047,.449,.047,.016,.015,.002,black)
		_plate(0.,k*.503,.039,.287,.093,.027,.014,.006,black)
		_plate(0.,k*.503,.064,.243,.07,.029,.012,.005,steel)
	_builder.index()
	_builder.commit(_mesh)
	_builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	_builder.set_material(_status)
	for k in [-1,1]:
		for side in [-1,1]:
			for j in 6:
				_plate(k*(.232+j*.068),side*.48,.058,.053,.019,.008,.003,.001,Color.WHITE)
	_builder.index()
	_builder.commit(_mesh)
	bezel.mesh = _mesh
	add_child(bezel)
	var glass := QuadMesh.new()
	glass.size = Vector2(1.792,.809)
	screen.mesh = glass
	screen.position.z = .081
	screen.visible = false
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(screen)

func _loop_at(x: float, y: float, z: float, w: float, h: float, cut: float) -> PackedVector3Array:
	var a := w*.5
	var b := h*.5
	var c := clampf(cut,.0001,minf(a,b)*.99)
	var ring := PackedVector3Array()
	for p in [Vector2(-a+c,-b),Vector2(a-c,-b),Vector2(a,-b+c),Vector2(a,b-c),
			Vector2(a-c,b),Vector2(-a+c,b),Vector2(-a,b-c),Vector2(-a,-b+c)]:
		ring.append(Vector3(x+p.x,y+p.y,z))
	return ring

func _tri(a: Vector3,b: Vector3,c: Vector3) -> void:
	var n := (b-a).cross(c-a).normalized()
	_builder.set_normal(n)
	_builder.add_vertex(a)
	_builder.add_vertex(c)
	_builder.add_vertex(b)

func _plate(x: float,y: float,z: float,w: float,h: float,d: float,c: float,b: float,tint: Color) -> void:
	_builder.set_color(tint)
	var top := _loop_at(x,y,z+d*.5,w-b*2.,h-b*2.,c-b*.55)
	var ring := _loop_at(x,y,z+d*.5-b,w,h,c)
	var base := _loop_at(x,y,z-d*.5,w,h,c)
	var mid := Vector3(x,y,z+d*.5)
	for i in 8:
		var j := (i+1)%8
		_tri(mid,top[i],top[j])
		_tri(ring[i],ring[j],top[i])
		_tri(ring[j],top[j],top[i])
		_tri(base[i],base[j],ring[i])
		_tri(base[j],ring[j],ring[i])

func _power(world: ExploreWorld) -> void:
	display = SubViewport.new()
	display.name = "GateDisplay"
	display.disable_3d = true
	display.size = PortTelemetry.RES
	display.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(display)
	ui = PortTelemetry.new()
	ui.size = Vector2(PortTelemetry.RES)
	for planet in ExploreWorld.WORLDS: ui.names.append(planet.display_name)
	display.add_child(ui)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.disable_fog = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.albedo_texture = display.get_texture()
	screen.material_override = mat
	screen.visible = true

func refresh(t: float,dt: float,port: MeridianPort) -> void:
	var world := port.home.get_parent() as ExploreWorld
	if world==null or not world.initialized: return
	var eye := world.camera.global_position
	var close := eye.distance_squared_to(global_position)
	if close>100.*100.: return
	var linked: bool = world.journal.data.stations.has(world.planet.id)
	var dirty := linked!=_up
	if dirty:
		_up = linked
		_status.albedo_color = Color(.22,1.15,.85) if _up else Color(1.1,.71,.24)
	if close>60.*60. or DisplayServer.get_name()=="headless": return
	_frame_time -= dt
	if not dirty and _frame_time>0.: return
	_frame_time = .067 if close<13.*13. else .27
	if display==null: _power(world)
	ui.time = t
	ui.index = world.bodies.find(port.home)
	ui.stations = world.journal.data.stations
	ui.link_time = port.antenna_link
	ui.altitude = world.altitude
	ui.vehicle = str(ShipDB.SHIPS[world.ship.ship_id].label).get_slice(" ",0)
	ui.distance = INF
	if world.astronaut and not world.astronaut.inside:
		ui.distance = port.to_local(world.astronaut.global_position).distance_to(MeridianPort.TERMINAL)
	ui.queue_redraw()
	display.render_target_update_mode = SubViewport.UPDATE_ONCE
