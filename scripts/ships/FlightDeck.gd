class_name FlightDeck
extends Node3D
## The glTF root is the design eye. All gauges stay bolted to the vehicle while
## the camera turns, including in the walking compartment.
const MODEL := preload("res://assets/models/flightdeck_v2.glb")
const EYE := Vector3(0,.485,-3.8)
var fighter: PlayerShip
var expedition: ExploreWorld
var atlas: SubViewport
var panel: AvionicsPanel
var yoke: Node3D
var wheel: Node3D
var throttle: Node3D
var needles: Array[Node3D] = []
var screens: Array[MeshInstance3D] = []
var _cooldown := 0.0
var _heat_lamp: OmniLight3D
var _render := true
var _interval := .05
# Keep the two runtime meshes with their owner until their render instances
# are gone, including when a hidden combat cockpit is unloaded mid-frame.
var _annunciators: ArrayMesh
var _toggles: MultiMesh
var _positions := -1

func _ready() -> void:
	name = "Tycho"
	var instrument := MODEL.instantiate()
	add_child(instrument)
	# All solid parts already use their imported vertex colours. Only the
	# LCDs opt out. Give each a single viewport override below, with no
	# additional per-surface copy of the dormant glass underneath it.
	for node: MeshInstance3D in instrument.find_children("*","MeshInstance3D",true,false):
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.lod_bias = 4.0
	yoke = instrument.find_child("Yoke",true,false)
	wheel = instrument.find_child("YokeWheel",true,false)
	throttle = instrument.find_child("Throttle",true,false)
	for suffix in ["spd","pwr","heat"]:
		needles.append(instrument.find_child("Needle_"+suffix,true,false))
	_render = DisplayServer.get_name() != "headless"
	_interval = 1.0 / [12.,16.,24.,30.,60.][int(Game.settings.preset)]
	if _render:
		atlas = SubViewport.new()
		atlas.name = "InstrumentBuffer"
		atlas.disable_3d = true
		atlas.size = AvionicsPanel.RES
		atlas.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(atlas)
		panel = AvionicsPanel.new()
		panel.size = Vector2(atlas.size)
		atlas.add_child(panel)
		var start := 0.0
		for surface in ["ScreenPort","ScreenCenter","ScreenStarboard"]:
			var screen := instrument.find_child(surface,true,false) as MeshInstance3D
			var width := 512. if surface == "ScreenCenter" else 400.
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.disable_fog = true
			mat.albedo_texture = atlas.get_texture()
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
			mat.uv1_scale = Vector3((width-2.)/atlas.size.x,(AvionicsPanel.PRIMARY_HEIGHT-2.)/atlas.size.y,1.)
			mat.uv1_offset = Vector3((start+1.)/atlas.size.x,1./atlas.size.y,0.)
			screen.material_override = mat
			screens.append(screen)
			start += width
		_build_annunciators()
	_lamp(Vector3(-.25,.25,.32), Color(.72,.86,1), .78, 2.45)
	_lamp(Vector3(.30,-.055,-.45), Color(.42,.71,.99), .27, 1.52)
	_heat_lamp = _lamp(Vector3(-.23,.25,-.68),Color(1.,.34,.09),.08,2.1)

func _lamp(pos: Vector3, color: Color, energy: float, distance: float) -> OmniLight3D:
	var lamp := OmniLight3D.new()
	lamp.light_color = color
	lamp.light_energy = energy
	lamp.light_specular = .62
	lamp.omni_range = distance
	lamp.position = pos
	add_child(lamp)
	return lamp

# Thin removable instrument cassettes on the existing Tycho glare shields.
# All coordinates are local to the corresponding optical plane. The tallest
# face ends 151 mm above the LCD centre, inside the original roof profile.
const FRAME := Color("394e62")
const STEEL := Color("a6b6bf")
const RECESS := Color("101b24")
const BRASS := Color("d6954b")
const SAFETY := Color("fd7926")

func _build_annunciators() -> void:
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.metallic = .54
	metal.roughness = .33
	var faces := StandardMaterial3D.new()
	faces.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	faces.disable_fog = true
	faces.albedo_texture = atlas.get_texture()
	faces.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	var hardware := SurfaceTool.new()
	var glass := SurfaceTool.new()
	hardware.begin(Mesh.PRIMITIVE_TRIANGLES)
	glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	hardware.set_material(metal)
	glass.set_material(faces)
	for index in [0,2]:
		var wing := screens[index].transform.translated_local(Vector3(0,.135,.021))
		_socket(hardware,wing,.330,.031,.007,FRAME)
		_socket(hardware,wing.translated_local(Vector3.BACK*.006),.277,.027,.003,RECESS)
		_readout(glass,wing.translated_local(Vector3.BACK*.0093),.271,0 if index==0 else 912,400)
		for side in [-1,1]:
			var knob := wing.translated_local(Vector3(.151*side,0,.007))
			_knurl(hardware,knob,.0115,.006,STEEL)
			var cap := knob.translated_local(Vector3.BACK*.0055).rotated_local(Vector3.BACK,.66*side)
			_knurl(hardware,cap,.009,.006,RECESS)
			_socket(hardware,cap.translated_local(Vector3(0,.004,.006)),.0025,.008,.0015,SAFETY)
	var centre := screens[1].transform
	for side in [-1,1]:
		var bank := centre.translated_local(Vector3(.109*side,.134,.0235))
		_socket(hardware,bank,.181,.031,.006,FRAME)
		_socket(hardware,bank.translated_local(Vector3.BACK*.005),.168,.027,.0035,RECESS)
		_readout(glass,bank.translated_local(Vector3.BACK*.0089),.160,400 if side<0 else 656,256)
		for edge in [-1,1]:
			_knurl(hardware,bank.translated_local(Vector3(.086*edge,0,.006)),.0032,.002,BRASS)
	# Captive brass glands in the original five-switch recess, with a pair
	# of raised guards to prevent accidental contact when moving the yoke.
	for j in 5:
		var mount := _switch_base(j)
		_knurl(hardware,mount.translated_local(Vector3.FORWARD*.004),.008,.004,BRASS)
		_knurl(hardware,mount,.006,.003,RECESS)
	for side in [-1,1]:
		var guard := centre.translated_local(Vector3(-.307+side*.055,-.073,-.006))
		_socket(hardware,guard,.004,.034,.015,STEEL)
		_socket(hardware,guard.translated_local(Vector3.BACK*.015),.004,.021,.001,SAFETY)
	var body := MeshInstance3D.new()
	body.name = "Annunciators"
	_annunciators = glass.commit(hardware.commit())
	body.mesh = _annunciators
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)

	# Five identical moving levers use a single draw. Their shafts rock
	# around the gland centres only when the corresponding circuit changes.
	var lever := SurfaceTool.new()
	lever.begin(Mesh.PRIMITIVE_TRIANGLES)
	lever.set_material(metal)
	_knurl(lever,Transform3D.IDENTITY,.0029,.017,STEEL)
	_socket(lever,Transform3D.IDENTITY.translated_local(Vector3.BACK*.013),.011,.008,.009,SAFETY)
	_socket(lever,Transform3D.IDENTITY.translated_local(Vector3.BACK*.022),.008,.003,.001,STEEL)
	_toggles = MultiMesh.new()
	_toggles.transform_format = MultiMesh.TRANSFORM_3D
	_toggles.mesh = lever.commit()
	_toggles.instance_count = 5
	_set_switches(0)
	var levers := MultiMeshInstance3D.new()
	levers.name = "MaintainedSwitches"
	levers.multimesh = _toggles
	levers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if expedition: levers.layers = ShipInterior.INTERIOR_LIGHT
	add_child(levers)

func _switch_base(index: int) -> Transform3D:
	return screens[1].transform.translated_local(Vector3(-.351+.022*index,-.073,-.001))

func _set_switches(mask: int) -> void:
	if mask==_positions: return
	_positions = mask
	for i in 5:
		var angle := -.43 if (mask & (1<<i)) != 0 else .43
		_toggles.set_instance_transform(i,_switch_base(i).rotated_local(Vector3.RIGHT,angle))

func _readout(st: SurfaceTool, frame: Transform3D, width: float, start: int, pixels: int) -> void:
	var buffer := Vector2(AvionicsPanel.RES)
	var origin := Vector2(start+1,AvionicsPanel.PRIMARY_HEIGHT+1)
	var extent := Vector2(pixels-2,buffer.y-origin.y-1.)
	st.set_normal(frame.basis.z)
	for uv: Vector2 in [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.ZERO,Vector2.ONE,Vector2.DOWN]:
		st.set_uv((origin+uv*extent)/buffer)
		st.add_vertex(frame*Vector3((uv.x-.5)*width,(.5-uv.y)*.023,0.))

func _socket(st: SurfaceTool, frame: Transform3D, width: float, height: float, depth: float, pigment: Color) -> void:
	var x := width*.5
	var y := height*.5
	var c := minf(.004,minf(x,y)*.42)
	var shape := PackedVector2Array([Vector2(-x,-y+c),Vector2(-x+c,-y),Vector2(x-c,-y),
			Vector2(x,-y+c),Vector2(x,y-c),Vector2(x-c,y),Vector2(-x+c,y),Vector2(-x,y-c)])
	_extrude(st,frame,shape,depth,pigment)

func _knurl(st: SurfaceTool, frame: Transform3D, radius: float, depth: float, pigment: Color) -> void:
	var shape := PackedVector2Array()
	var count := 24 if radius>.008 else 10
	for j in count:
		var r := radius*.89 if count==24 and j%2==1 else radius
		shape.append(Vector2.from_angle(j*TAU/count)*r)
	_extrude(st,frame,shape,depth,pigment)

func _extrude(st: SurfaceTool, frame: Transform3D, shape: PackedVector2Array, depth: float, pigment: Color) -> void:
	var normal := frame.basis.z
	var step := normal*depth
	var centre := frame.origin+step
	var color := pigment.srgb_to_linear()
	for i in shape.size():
		var a := frame*Vector3(shape[i-1].x,shape[i-1].y,0.)
		var b := frame*Vector3(shape[i].x,shape[i].y,0.)
		st.set_normal((b-a).cross(normal).normalized())
		st.set_color(color.darkened(.29))
		for point in [a,b+step,b,a,a+step,b+step]: st.add_vertex(point)
		st.set_normal(normal)
		st.set_color(color)
		for point in [centre,b+step,a+step]: st.add_vertex(point)

func _process(dt: float) -> void:
	if not is_visible_in_tree() or not _render:
		_cooldown = 0.0
		return
	if get_tree().paused: return
	var axes := Vector3.ZERO
	var top_speed := 1650.0
	_cooldown -= dt
	panel.elapsed += dt
	if is_instance_valid(fighter):
		axes = Vector3(fighter.input_pitch, fighter.input_yaw, fighter.input_thrust)
		top_speed = float(fighter.sdef.speed) * float(fighter.sdef.boost_mult)
		if _cooldown <= 0.0: panel.update_combat(fighter)
	elif is_instance_valid(expedition):
		var ship := expedition.ship
		axes = Vector3(ship.input_pitch, -ship.input_yaw, ship.input_thrust)
		if ship.autopilot != ExploreShip.Mode.MANUAL:
			axes.x = clampf(ship.pitch * 1.8,-1.,1.)
			axes.y = clampf(ship.bank * 1.25,-1.,1.)
		_heat_lamp.light_energy = .08 + 2.9 * smoothstep(.018,.28,ship.flight.heating)
		if _cooldown <= 0.0: panel.update_flight(expedition)
	else: return
	if _cooldown <= 0.0:
		_set_switches(panel.switch_mask)
		atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
		_cooldown = _interval
	var weight := 1.0 - exp(-10.0 * dt)
	yoke.rotation.x = lerpf(yoke.rotation.x, -.16 * axes.x, weight)
	wheel.rotation.z = lerpf(wheel.rotation.z,.35 * axes.y,weight)
	throttle.rotation.x = lerpf(throttle.rotation.x,.34 * axes.z,weight)
	var readings := Vector3(panel.speed/maxf(1.,top_speed),panel.power,panel.heat).clampf(0.,1.)
	for i in 3:
		needles[i].rotation.z = lerpf(needles[i].rotation.z,deg_to_rad(120.0-240.*readings[i]),weight)
