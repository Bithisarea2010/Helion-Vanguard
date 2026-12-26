class_name NavigationRelay
extends Node3D
## Original Blender landmark. The aperture is real navigable space; simple
## static boxes surround it without creating an invisible wall across the ring.

const MODEL := preload("res://assets/models/helion_relay.glb")
const CLEAR_RADIUS := 77.0 # leaves room for every selectable fighter's wings
var battle: Node = null
var traversed := false
var _previous := Vector3.ZERO
var _tracking := false
var encoder: MeshInstance3D
var status: ShaderMaterial
var _transit_time := 0.
var _spool := 0.
var _last_status := -1.

func build(with_collision := true) -> void:
	name = "HelionRelay07"
	var stage := MODEL.instantiate()
	add_child(stage)
	HullMaterial.apply(stage,{"authored":true,"panel_detail":.42,"plate_scale":.37,
		"seam_depth":.19,"wear":.3,"bolts":.4,"grime":.25})
	encoder = stage.find_child("PhaseRotor",true,false) as MeshInstance3D
	for piece: MeshInstance3D in stage.find_children("*","MeshInstance3D",true,false):
		piece.lod_bias = 1.54
		if piece!=encoder: continue
		# Only the moving alignment ring changes colour on clean transit.
		for i in piece.mesh.get_surface_count():
			if piece.mesh.surface_get_material(i).resource_name.ends_with("_relay_phosphor"):
				status = piece.get_active_material(i).duplicate() as ShaderMaterial
				piece.set_surface_override_material(i,status)
	if not with_collision:
		set_physics_process(false)
		return
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	add_child(body)
	for i in 24:
		var a := TAU * float(i) / 24.0
		_box(body, Vector3(cos(a), sin(a), 0) * 102.0,
			Vector3(22, 27, 24), a)
	for i in 4:
		var a := PI * 0.25 + PI * 0.5 * float(i)
		_box(body, Vector3(cos(a), sin(a), 0) * 133.0,
			Vector3(59, 12, 14), a)
	_box(body, Vector3(0, -131, -5), Vector3(61, 26, 30))
	for side in [-1, 1]:
		_box(body, Vector3(side * 83, -142, -7), Vector3(57, 32, 4))

func _box(body: StaticBody3D, pos: Vector3, dimensions: Vector3, angle := 0.0) -> void:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = dimensions
	collision.shape = shape
	body.add_child(collision)
	collision.position = pos
	collision.rotation.z = angle

func _process(dt: float) -> void:
	if not encoder: return
	if traversed: _transit_time += dt
	var approach := .0
	if is_instance_valid(battle) and is_instance_valid(battle.player):
		var offset := to_local(battle.player.global_position)
		var track := 1.-smoothstep(CLEAR_RADIUS,1.8*CLEAR_RADIUS,Vector2(offset.x,offset.y).length())
		approach = (1.-smoothstep(80.,490.,absf(offset.z)))*track
	_spool = lerpf(_spool,approach,1.-exp(-dt*5.))
	if not Game.settings.reduced_motion:
		encoder.rotation.z = wrapf(encoder.rotation.z+dt*(.036+.29*_spool),-PI,PI)
	if not status: return
	var energy := 1.84+_spool*.84
	if traversed: energy = 1.94+exp(-_transit_time*2.)*1.52*float(Game.settings.flash_intensity)
	if absf(energy-_last_status)>.01:
		status.set_shader_parameter("emission_energy",energy)
		_last_status = energy

func _physics_process(_delta: float) -> void:
	if traversed or not is_instance_valid(battle) or battle.loading_in_progress():
		return
	var player: PlayerShip = battle.player
	if not is_instance_valid(player) or not player.alive or battle.over:
		return
	var local := to_local(player.global_position)
	if _tracking and _previous.z > 0.0 and local.z <= 0.0:
		# Intersect the swept path with the plane, so boosting cannot skip it.
		var crossing := _previous.lerp(local, _previous.z / (_previous.z - local.z))
		if Vector2(crossing.x, crossing.y).length() < CLEAR_RADIUS \
				and _previous.distance_to(local) < 150.0:
			traversed = true
			if status: status.set_shader_parameter("emission_color",Color(.18,.95,.56))
			battle.score += 150
			player.energy = minf(player.energy + 25.0, float(player.sdef.energy))
			battle.hud.kill_feed("CLEAN TRANSIT   +150")
			battle.hud.comms("RELAY 07", "Flight corridor cleared. Navigation bonus awarded; capacitor topped up.")
			AudioMgr.play_ui("hv_transit", -6.0)
	_previous = local
	_tracking = true
