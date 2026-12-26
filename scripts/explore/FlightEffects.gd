class_name FlightEffects
extends Node3D
## The actual vehicle and its relative airflow determine the shock outline.
var plasma: MeshInstance3D
var plasma_material: ShaderMaterial
var heat_light: OmniLight3D
var dust: CPUParticles3D
var stress := 0.0
var was_landed := false
var envelope: EntryEnvelope
var jets: Array[ExhaustPlume] = []
var lift_fans: Array[ExhaustPlume] = []
var _dust_mat: ShaderMaterial
var _hull: Array[MeshInstance3D] = []
var _cooldown := 0.
var _world: ExploreWorld

func _ready() -> void:
	var ship := get_parent() as ExploreShip
	_world = ship.get_parent() as ExploreWorld
	var field := _world.lighting.cloud_field
	envelope = ship.contact.envelope
	for piece: MeshInstance3D in ship.model.find_children("*","MeshInstance3D",true,false):
		_hull.append(piece)
	plasma = MeshInstance3D.new()
	plasma.name = "BowShock"
	plasma_material = ShaderMaterial.new()
	plasma_material.shader = preload("res://shaders/explore/reentry.gdshader")
	plasma_material.set_shader_parameter("turbulence",field)
	plasma_material.set_shader_parameter("span",maxf(10.,ship.hull_bounds.size.z))
	plasma.material_override = plasma_material
	plasma.visible = false
	plasma.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plasma.extra_cull_margin = 30.
	add_child(plasma)
	heat_light = OmniLight3D.new()
	heat_light.light_color = Color(1.,.32,.08)
	heat_light.light_energy = 0.
	heat_light.omni_range = 16.
	add_child(heat_light)
	var glow: Color = Game.loadout_for(ship.ship_id).glow
	for sign_x in [-1,1]:
		for drive: Vector4 in ExploreShip.DRIVE_PORTS[ship.ship_id]:
			var engine := Vector3(sign_x*drive.x,drive.y,drive.z+.025)
			var jet := ExhaustPlume.create(self,engine,glow,drive.w,3.15+drive.w*4.94)
			if int(Game.settings.preset) >= 2: jet.enable_haze()
			jets.append(jet)
		for vent: Vector4 in ExploreShip.LIFT_PORTS.get(ship.ship_id,ExploreShip.LIFT_PORTS.shared):
			var socket := Node3D.new()
			socket.position = Vector3(sign_x*vent.x,vent.y,vent.z)
			socket.rotation.x = PI * .5
			add_child(socket)
			lift_fans.append(ExhaustPlume.create(socket,Vector3.ZERO,glow,vent.w,1.96+vent.w*3.13))
	_build_dust(field)

func _build_dust(field: ImageTexture3D) -> void:
	dust = CPUParticles3D.new()
	dust.name = "SurfaceWash"
	dust.amount = [54,98,155,192,320][int(Game.settings.preset)]
	dust.lifetime = 2.45
	dust.local_coords = true
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	dust.emission_ring_axis = Vector3.UP
	dust.emission_ring_radius = 4.1
	dust.emission_ring_inner_radius = 1.65
	dust.emission_ring_height = .35
	dust.particle_flag_disable_z = false
	dust.direction = Vector3.UP
	dust.spread = 85.
	dust.initial_velocity_min = .32
	dust.initial_velocity_max = 1.36
	dust.radial_accel_min = 1.4
	dust.radial_accel_max = 4.85
	dust.gravity = Vector3(0,-.7,0)
	dust.scale_amount_min = 1.2
	dust.scale_amount_max = 3.8
	var colors := Gradient.new()
	colors.offsets = PackedFloat32Array([0.0,.16,.51,1.0])
	colors.colors = PackedColorArray([Color(0,0,0,0),Color(.25,0,0,.37),Color(.6,0,0,.21),Color(1,0,0,0)])
	dust.color_ramp = colors
	_dust_mat = ShaderMaterial.new()
	_dust_mat.shader = preload("res://shaders/explore/downwash.gdshader")
	_dust_mat.set_shader_parameter("dust_field",field)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = _dust_mat
	dust.mesh = quad
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dust.emitting = false
	add_child(dust)

func tick(ship: ExploreShip, clearance: float, biome: String) -> void:
	var heat := smoothstep(.012,.178,ship.flight.heating)
	var vapour := ship.flight.shock * .90
	var flow := -(ship.global_basis.inverse()*ship.flight.air_velocity).normalized()
	var outside := _world.camera_mode!=1 and not (is_instance_valid(_world.astronaut) and _world.astronaut.inside)
	plasma.visible = outside and (heat>.005 or vapour>.035)
	if plasma.visible:
		var shape := envelope.build(flow)
		if shape: plasma.mesh = shape
		plasma_material.set_shader_parameter("wake",flow)
		plasma_material.set_shader_parameter("heat",heat)
		plasma_material.set_shader_parameter("vapour",vapour)
	heat_light.light_energy = (8.5*heat if outside else 1.65*heat)
	heat_light.visible = heat_light.light_energy > .001
	heat_light.position = envelope.center - flow*3.1 + Vector3.DOWN*1.1
	var skin := smoothstep(450.,1150.,ship.flight.hull_temperature)
	if heat>.001 or skin>.001 or _cooldown > 0.:
		var glow := Vector4(-flow.x,-flow.y,-flow.z,heat*.72 + skin*.42)
		for piece in _hull: piece.set_instance_shader_parameter("entry_glow",glow)
		_cooldown = heat + skin if heat>.001 or skin>.001 else 0.
	stress = clampf(ship.flight.structural_stress*heat+.32*vapour+ship.last_impact*.65,0.,1.)
	var boost := (Input.is_action_pressed("boost") and not ship.thermal_trip and not ship.camera_control) or ship.autopilot==ExploreShip.Mode.TRANSFER
	var fuel := clampf(.13+ship.input_thrust*.77+ship.velocity.length()*.00012,0.,1.)
	if ship.landed or not ship.piloted or not outside: fuel=0.
	for jet in jets:
		jet.set_vector(ship.input_pitch*.21, ship.input_yaw*.18)
		jet.set_power(fuel,boost)
	var lift := clampf(.27*ship.gear_extension+.81*ship.lift_thrust,0.,1.)
	for fan in lift_fans:
		fan.set_power(lift if outside and not ship.landed and ship.piloted else 0.)
	dust.position.y = -minf(24.,clearance)+.36
	dust.emitting = clearance<20. and clearance>2. and not ship.landed and ship.piloted
	var tone := Vector3(.66,.79,.9) if "snow" in biome or "ice" in biome else Vector3(.40,.27,.15)
	if _world.planet.is_moon: tone = Vector3(.21,.23,.26)
	elif _world.active_body.is_arid: tone = Vector3(.61,.195,.057)
	if biome=="Ocean": tone = Vector3(.62,.85,.96)
	_dust_mat.set_shader_parameter("sand",tone*(.21+.79*_world.lighting.day))
	if ship.landed and not was_landed: AudioMgr.play_ui("hv_resupply" if ship.berthed else "hit_rock",-8.,.65)
	was_landed = ship.landed
