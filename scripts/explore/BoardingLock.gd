class_name BoardingLock
extends Node3D
## SF-7 pairs of telescoping leaves and a stowable cargo ramp. The root
## shares the moving vehicle frame and stays visible to exterior cameras.
const MODEL := preload("res://assets/models/explore/pressure_lock.glb")
const SILL := Vector3(0,-1.036,5.94)
const LENGTH := 7.65
const DROP := 2.365
const HALF_LEAF := .2975
var leaves: Array[MeshInstance3D] = []
var lamp: SpotLight3D
var ramp: MeshInstance3D
var ramp_shape: StaticBody3D
var aperture := 0.
var deployment := 0.
var target := false
var foot := Vector3(0,-3.39,13.21)
var _ship: ExploreShip
var _angle := asin(DROP/LENGTH)
var _pulse := 0.

func _ready() -> void:
	name = "PressureLock"
	_ship = get_parent() as ExploreShip
	var fixture := MODEL.instantiate()
	add_child(fixture)
	HullMaterial.apply(fixture,{"authored":true,"panel_detail":.15,"wear":.29,"grime":.25,"seam_depth":.06})
	for key in ["PortSeal","PortSlider","StarboardSeal","StarboardSlider"]:
		var panel := fixture.find_child(key,true,false) as MeshInstance3D
		panel.lod_bias = 3.5
		leaves.append(panel)
		_solid(panel,Vector3(.595,2.44,.115),Vector3.ZERO)
	ramp = fixture.find_child("AccessRamp",true,false) as MeshInstance3D
	ramp.lod_bias = 3.
	ramp_shape = _solid(ramp,Vector3(2.15,.18,LENGTH),Vector3(0,-.086,LENGTH*.5))
	ramp_shape.collision_layer = 0
	ramp.visible = false
	lamp = SpotLight3D.new()
	lamp.light_color = Color(.99,.88,.706)
	lamp.light_energy = 0.
	lamp.light_specular = .38
	lamp.spot_range = 10.5
	lamp.spot_angle = 52.
	lamp.position = Vector3(0,1.30,6.12)
	lamp.rotation = Vector3(-.69,PI,0.)
	add_child(lamp)
	_sync()
	set_physics_process(false)

func _solid(parent: Node3D, size: Vector3, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 16
	body.collision_mask = 4
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	collider.position = pos
	body.add_child(collider)
	parent.add_child(body)
	return body

static func ramp_tip(angle: float) -> Vector3:
	return SILL + Basis(Vector3.RIGHT,angle)*Vector3.BACK*LENGTH

static func contact_angle(craft: Transform3D, sampler: PlanetSampler) -> float:
	# Solve the hinge arc in the planet frame, once per opening. The toe
	# moves horizontally as well as vertically. Reusing the last deployed
	# toe as a reference made successive openings alternate on a slope.
	var shallow := asin(.03)
	var steep := asin(.68)
	for i in 10:
		var angle := (shallow+steep)*.5
		var point := craft*ramp_tip(angle)
		var gap := point.length()-sampler.definition.radius-sampler.height(point.normalized())
		if gap>0.: shallow = angle
		else: steep = angle
	return (shallow+steep)*.5

func command(open: bool) -> void:
	if target == open: return
	target = open
	set_physics_process(true)
	if open and _ship.berthed:
		_angle = asin(DROP/LENGTH)
		foot = ramp_tip(_angle)
	elif open and _ship.landed:
		var world := _ship.get_parent() as ExploreWorld
		var craft := _ship.global_transform
		craft.origin -= world.active_body.global_position
		_angle = contact_angle(craft,world.sampler)
		foot = ramp_tip(_angle)
	AudioMgr.play_ui("hv_transit",-15.,.72)
	_pulse = .8

func _physics_process(dt: float) -> void:
	_pulse = maxf(0.,_pulse-dt)
	var move_ramp := target and _ship.landed
	deployment = move_toward(deployment,float(move_ramp),dt*1.12)
	aperture = move_toward(aperture,float(target and (not move_ramp or deployment>.27)),dt*1.52)
	_sync()
	if _pulse<=0. and aperture==float(target) and deployment==float(move_ramp):
		set_physics_process(false)

func _sync() -> void:
	for i in 4:
		var side := -1. if i<2 else 1.
		var inner := i%2==0
		var travel := smoothstep(.0 if inner else .19,1.,aperture)
		var offset := lerpf(HALF_LEAF*(1. if inner else 3.),1.483,travel)
		leaves[i].position = Vector3(side*offset,.165,5.987 if inner else 5.79)
	ramp.visible = deployment>.005
	ramp_shape.collision_layer = 16 if deployment>.965 else 0
	if ramp.visible:
		var extension := smoothstep(0.,.84,deployment)
		ramp.rotation.x = _angle*smoothstep(.57,1.,deployment)
		ramp.position = SILL + Vector3(0,-.36*(1.-extension),-LENGTH*(1.-extension))
	lamp.light_energy = 3.6*aperture + _pulse*.51
	lamp.visible = lamp.light_energy > .01

func can_board(local: Vector3) -> bool:
	if aperture<.965 or deployment<.965: return false
	if local.z>foot.z-.27 and local.distance_to(foot)<2.21: return true
	var closest := Geometry3D.get_closest_point_to_segment(local,SILL,foot)
	return local.z>4.86 and absf(local.x)<1.07 and absf(local.y-closest.y)<.64 and local.distance_to(closest)<1.29
