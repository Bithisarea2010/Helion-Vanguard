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

func _ready() -> void:
	name = "Tycho"
	var instrument := MODEL.instantiate()
	add_child(instrument)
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
			mat.uv1_scale = Vector3((width-2.)/atlas.size.x,.99,1.)
			mat.uv1_offset = Vector3((start+1.)/atlas.size.x,.005,0.)
			screen.material_override = mat
			screens.append(screen)
			start += width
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
		atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
		_cooldown = _interval
	var weight := 1.0 - exp(-10.0 * dt)
	yoke.rotation.x = lerpf(yoke.rotation.x, -.16 * axes.x, weight)
	wheel.rotation.z = lerpf(wheel.rotation.z,.35 * axes.y,weight)
	throttle.rotation.x = lerpf(throttle.rotation.x,.34 * axes.z,weight)
	var readings := Vector3(panel.speed/maxf(1.,top_speed),panel.power,panel.heat).clampf(0.,1.)
	for i in 3:
		needles[i].rotation.z = lerpf(needles[i].rotation.z,deg_to_rad(120.0-240.*readings[i]),weight)
