class_name BerthShowroom
extends Node3D
## A metre-scale service bay surrounding the selected flight article. The
## carousel and the subject share a pivot, including in the detail views.
const BAY := preload("res://assets/models/explore/meridian_hangar.glb")
enum View { SILHOUETTE, GLASS, DRIVE, FITTINGS, REAR }
var turntable: Node3D
var _bay: Node3D
var _winch: Node3D
var _subject: Node3D
var _article: Node3D
var _hatch: BoardingLock
var _light: SpotLight3D
var _camera: Camera3D
var _id: String
var _survey: bool
var _view := View.SILHOUETTE
var _full := false
var _azimuth := 2.43
var _angle := 2.43
var _pitch := .29
var _tilt := .29
var _focus := Vector3.ZERO
var _length := 32.
var _zoom := 1.
var _lens := 1.
var _cycle := 0.
var _fit := 1.
var _rest := 0.

func _ready() -> void:
	name = "Bay14"
	_bay = BAY.instantiate()
	add_child(_bay)
	turntable = _bay.find_child("Carousel",true,false) as Node3D
	_winch = _bay.find_child("LiftingGear",true,false) as Node3D
	HullMaterial.apply(_bay,{"authored":true,"panel_detail":.078,"wear":.24,
		"seam_depth":.06,"bolts":.15,"grime":.28,"plate_scale":.8})
	for mesh: MeshInstance3D in _bay.find_children("*","MeshInstance3D",true,false):
		mesh.lod_bias = 2.
		mesh.layers = 2
	var quality := int(Game.settings.preset)
	# The warm inspection bank, a soft port fill and the cold door spill
	# paint long highlights on the metal where the source fixtures sit.
	_spot(Vector3(-7.5,12.4,8.), Vector3(1.,-.7,-.8),Color("ffddad"),22.,53.,quality>=1)
	_spot(Vector3(12.,9.2,2.), Vector3(-2.,-.3,0.),Color("abcfff"),12.3,48.,false)
	_spot(Vector3(3.2,9.,-15.), Vector3(-2.,.4,0.),Color("a3d8ff"),28.,49.,quality>=3)
	for side in [-1,1]:
		_flood(self,Vector3(side*15.3,1.95,-1.),Color("ffa959"),4.6,13.)
		_flood(self,Vector3(side*14.,6.,-18.),Color("83caff"),8.3,16.)
		_flood(self,Vector3(side*10.,-.5,16.),Color("7cd8ff"),4.7,14.)
	_light = _spot(Vector3(0,5.,10.),Vector3.ZERO,Color("d9e8ff"),4.,36.,false)
	_light.light_specular = .022
	_light.visible = false


func _flood(parent: Node3D, at: Vector3, color: Color, strength: float, reach: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.light_color = color
	lamp.light_energy = strength
	lamp.omni_range = reach
	lamp.omni_attenuation = 1.26
	lamp.light_specular = .23
	lamp.position = at
	parent.add_child(lamp)

func _spot(at: Vector3, target: Vector3, color: Color, strength: float, spread: float, shadows: bool) -> SpotLight3D:
	var lamp := SpotLight3D.new()
	lamp.light_color = color
	lamp.light_energy = strength
	lamp.spot_range = 38.
	lamp.light_specular = .31
	lamp.spot_attenuation = 1.
	lamp.spot_angle = spread
	lamp.spot_angle_attenuation = .69
	lamp.shadow_enabled = shadows
	lamp.shadow_bias = .016
	lamp.shadow_normal_bias = .38
	lamp.light_size = .47
	add_child(lamp)
	lamp.look_at_from_position(at,target,Vector3.UP)
	return lamp

func mount(article: Node3D, camera: Camera3D, ship_id: String, survey: bool, preserve_view := false) -> void:
	_camera = camera
	_subject = article
	_id = ship_id
	_survey = survey
	_article = article.get_child(0)
	_hatch = null
	article.scale = Vector3.ONE
	article.position = Vector3(0,-.055,0)
	if survey:
		var frame := _article as ExploreShip
		frame.gear_down = true
		frame.landed = true
		frame.berthed = true
		frame._move_gear(1.)
		_hatch = frame.get_node("PressureLock") as BoardingLock
		_fit = clampf(maxf(frame.hull_bounds.size.x,frame.hull_bounds.size.z)/21.,.95,1.22)
	else:
		var limit := AABB()
		for mesh: MeshInstance3D in _article.find_children("*","MeshInstance3D",true,false):
			var box := (_subject.global_transform.affine_inverse()*mesh.global_transform)*mesh.get_aabb()
			limit = box if limit==AABB() else limit.merge(box)
		_fit = clampf(maxf(limit.size.x,limit.size.z)/21.,.72,1.15)
		article.position.y = maxf(-.44,-2.67-limit.position.y)
	_rest = article.position.y
	for node: MeshInstance3D in article.find_children("*","MeshInstance3D",true,false):
		node.lod_bias = 5.
		node.set_instance_shader_parameter("service_lights",1.)
	if not preserve_view: select(View.SILHOUETTE,false)
	tick(.016,true)

func select(index: int, full: bool) -> void:
	_full = full
	_view = index
	var spec: Dictionary = ShipDB.SHIPS[_id]
	var point := Vector3.ZERO
	var angles := Vector2(2.435,.32)
	_length = 22.
	_zoom = 1.
	match index:
		View.SILHOUETTE:
			_length = (25.1 if _full else 37.6)*_fit
			angles.y = .325 if _full else .293
			point = _article.to_local(_subject.to_global(Vector3(0,-1.2 if _full else -.35,0)))
		View.GLASS:
			point = Vector3(0,.485,-3.8) if _survey else CombatCrew.VISORS[_id]
			angles = Vector2(2.22 if _survey else 2.045,.239 if _survey else .208)
			_length = 3.94 if _survey else 2.63
		View.DRIVE:
			var port: Vector4 = ExploreShip.DRIVE_PORTS[_id][0]
			point = Vector3(port.x,port.y,port.z) if _survey else spec.thrusters[0]+Vector3.BACK*spec.nozzle.x
			angles = Vector2(-.49,.233)
			_length = 4.3 if _survey else 3.15
		View.FITTINGS:
			point = Vector3(1.45,-2.415,-2.7) if _survey else spec.muzzles_a[0]
			angles = Vector2(-1.92,-.038) if _survey else Vector2(-2.39,.185)
			_length = 4.4 if _survey else 4.14
		View.REAR:
			point = Vector3(0,.05,5.87) if _survey else Vector3(0,0,spec.nozzle.x*.64)
			angles = Vector2(.034,-.047) if _survey else Vector2(.54,.214)
			_length = 9.8 if _survey else 13.8
	if _survey:
		if index==View.REAR and not _article.has_node("InspectionCabin"):
			var cabin := ShipInterior.CABIN.instantiate()
			cabin.name = "InspectionCabin"
			_article.add_child(cabin)
			for z in [-2.,.2,2.54,4.76]:
				_flood(cabin,Vector3(0,1.14,z),Color("ffeacf"),1.69,3.8)
		_hatch.command(index==View.REAR)
	_focus = point
	_azimuth = angles.x
	_pitch = angles.y
	_light.visible = index!=View.SILHOUETTE
	# Detail cuts cross the windscreen, wing roots and engine housing.
	# Stage a new camera directly instead of interpolating through metal.
	tick(0.,true)

func orbit(direction: Vector2, zoom: float = 0.) -> void:
	var max_tilt := .566 if not _full else (.84 if _view==View.SILHOUETTE else 1.34)
	_azimuth = wrapf(_azimuth+direction.x,-PI,PI)
	_pitch = clampf(_pitch+direction.y,-.35,max_tilt)
	_zoom = clampf(_zoom*exp(zoom),.64 if _view==View.SILHOUETTE else .47,1.24 if not _full else 1.55)

func tick(dt: float, snap := false) -> void:
	if not is_instance_valid(_article): return
	var still := bool(Game.settings.get("reduced_motion",false))
	var blend := 1. if snap or still else 1.-exp(-dt*12.5)
	if not still: _cycle += dt
	_angle = lerp_angle(_angle,_azimuth,blend)
	_tilt = lerpf(_tilt,_pitch,blend)
	_lens = lerpf(_lens,_zoom,blend)
	_subject.rotation = Vector3(0,_angle,0)
	if not _survey: _subject.position.y = _rest+.051*sin(_cycle*1.41)
	turntable.rotation.y = _angle
	_winch.position.y = -.22+.17*cos(_cycle*.34)
	var target := _article.to_global(_focus)
	var extent := get_viewport().get_visible_rect().size.aspect()
	var length := _length*_lens
	if _view==View.SILHOUETTE: length *= maxf(1.,1.777/extent)
	var pos := target+Vector3(0,sin(_tilt),cos(_tilt))*length
	pos.y = clampf(pos.y,-3.21,12.86)
	_camera.fov = 43. if _full else 46.5
	_camera.near = .045
	_camera.look_at_from_position(pos,target,Vector3.UP)
	if not _full:
		_camera.basis *= Basis(Vector3.UP,-atan(tan(deg_to_rad(_camera.fov*.5))*extent*.535))
	if _light.visible:
		_light.light_energy = clampf(length*.24,.45,2.4)
		_light.look_at_from_position(pos+_camera.basis.y*.41-_camera.basis.x*.34,target,Vector3.UP)
