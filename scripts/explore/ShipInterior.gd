class_name ShipInterior
extends Node3D
## Local coordinates in metres. Only the ship frame moves when the origin
## changes. A separate lock node keeps the outer faces visible in flight.
const CABIN := preload("res://assets/models/explore/tycho_cabin.glb")
const RAMP_FOOT := Vector3(0,-3.2,13.2)
const INTERIOR_LIGHT := 8
var deck: FlightDeck
var lock: BoardingLock
var instruments: CabinInstruments
var open := false
var seat := Vector3(0,-.975,-3.6)
var airlock := Vector3(0,-.975,5.6)
var room: Node3D
var air_indicator: Label3D
var _collider: StaticBody3D
var _side_light: OmniLight3D
var _expedition: ExploreWorld

func _ready() -> void:
	name = "SurveyCompartment"
	_expedition = get_parent().get_parent() as ExploreWorld
	room = CABIN.instantiate()
	add_child(room)
	deck = FlightDeck.new()
	deck.expedition = _expedition
	deck.position = FlightDeck.EYE
	add_child(deck)
	# Interior fixtures have an independent light mask. The sun cannot
	# shine through the hidden portion of the player hull into the cabin.
	for node: MeshInstance3D in find_children("*","MeshInstance3D",true,false):
		node.layers = INTERIOR_LIGHT
		node.lod_bias = 3.2
		if node.get_parent()==room: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for bulb: Light3D in deck.find_children("*","Light3D",true,false):
		bulb.light_cull_mask = INTERIOR_LIGHT
	_add_collisions()
	lock = BoardingLock.new()
	get_parent().add_child.call_deferred(lock)
	_lamp(Vector3(0,1.29,-3.9),Color(.74,.87,1.),.74,2.4)
	_lamp(Vector3(0,1.28,-1.80),Color(1.,.945,.84),1.23,3.8)
	_lamp(Vector3(0,1.28,.28),Color(.76,.88,1.),1.13,3.5)
	_lamp(Vector3(0,1.28,2.50),Color(.94,.97,1.),1.42,3.3)
	_lamp(Vector3(0,1.29,4.79),Color(1.,.822,.598),1.45,3.65)
	_side_light = _lamp(Vector3(-1.35,.54,.27),Color(.57,.84,1.),.59,2.5)
	_label("F L I G H T    D E C K",Vector3(0,1.353,-3.238),0.)
	air_indicator = _label("A I R L O C K    /    SEALED",Vector3(0,1.433,5.682),PI)
	if DisplayServer.get_name()!="headless":
		instruments = CabinInstruments.new()
		instruments.connect_panels(_expedition,room,self)

func _process(dt: float) -> void:
	if not is_visible_in_tree() or not _expedition.initialized or get_tree().paused: return
	if instruments: instruments.refresh(dt)
	_side_light.light_energy = .12+.72*_expedition.lighting.day
	var hatch := "OPEN" if lock.aperture>=.99 else ("CYCLING" if lock.aperture>.001 else "SEALED")
	air_indicator.text = "A I R L O C K    /    "+hatch
	air_indicator.modulate = Color("ffc173") if open else Color("92ede4")

func _lamp(pos: Vector3,colour: Color,energy: float,radius: float) -> OmniLight3D:
	var lamp := OmniLight3D.new()
	lamp.light_cull_mask = INTERIOR_LIGHT | 4
	lamp.light_color = colour
	lamp.light_energy = energy
	lamp.light_specular = .62
	lamp.omni_range = radius
	lamp.omni_attenuation = 1.65
	lamp.position = pos
	add_child(lamp)
	return lamp

func _label(words: String,pos: Vector3,yaw: float) -> Label3D:
	var label := Label3D.new()
	label.text = words
	label.font = Styles.title_font()
	label.font_size = 56
	label.pixel_size = .00133
	label.double_sided = false
	label.position = pos
	label.rotation.y = yaw
	label.modulate = Color("c8fbff")
	add_child(label)
	return label

func _add_collisions() -> void:
	_collider = StaticBody3D.new()
	_collider.name = "PressureShell"
	_collider.collision_layer = 16
	_collider.collision_mask = 4
	add_child(_collider)
	# The aft end of the floor MUST meet the downhill ramp exactly.
	# Protruding it across the slope creates a lip on re-entry.
	_solid(Vector3(3.2,.18,11.28),Vector3(0,-1.12,.29))
	_solid(Vector3(3.5,.15,11.25),Vector3(0,1.565,.275))
	_solid(Vector3(3.5,2.62,.15),Vector3(0,.2,-5.34))
	_solid(Vector3(1.544,2.06,1.58),Vector3(0,.0,-4.145))
	for k in [-1,1]:
		_solid(Vector3(.19,2.63,11.29),Vector3(k*1.72,.21,.28))
		_solid(Vector3(.604,2.46,2.34),Vector3(k*1.368,.18,-2.14))
		_solid(Vector3(.604,2.46,4.26),Vector3(k*1.368,.18,3.42))
		_solid(Vector3(.39,2.39,1.355),Vector3(k*1.514,.18,-.16))
		_solid(Vector3(.541,2.498,.30),Vector3(k*1.393,.152,5.74))
		_solid(Vector3(.95,2.46,1.81),Vector3(k*1.16,.19,-4.227))

func _solid(dims: Vector3,center: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dims
	shape.position = center
	shape.shape = box
	_collider.add_child(shape)

func set_airlock(value: bool) -> void:
	open = value
	lock.command(open)

func can_board(local: Vector3) -> bool:
	return lock.can_board(local)
