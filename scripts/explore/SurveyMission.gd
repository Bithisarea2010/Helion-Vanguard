class_name SurveyMission
extends Node3D
## Each world's journal is independent. A saved observation restores just that
## objective. To return the data the player must still fly up from the surface.
const RELAY := preload("res://assets/models/explore/survey_relay.glb")
const RANGE := 12.
var journal: ExplorationJournal
var world: ExploreWorld
var body: ExpeditionBody
var planet: PlanetDefinition
var title: String
var _photographing := false
var signal_marker: Node3D
var signal_direction := Vector3.ZERO
var scanned := false
var recovered := false
var photographed := false
var landed_once := false
var complete := false
var status := ""
var reading := ""
var sample := ""
var scan_age := 10.
var _scan_origin: Vector3
var _optic: MeshInstance3D
var _beacon: OmniLight3D
var _wave: MeshInstance3D
var _sensor_material: ShaderMaterial
var _on_visit := false
enum Trail { RELAY, COVE, RAMP }
var trail := Trail.RELAY
var hydrophone := false
var expedition_complete := false
var _turns := PackedVector3Array()


func setup(expedition: ExploreWorld,home: ExpeditionBody,logbook: ExplorationJournal) -> void:
	world = expedition
	journal = logbook
	body = home
	planet = body.definition
	title = planet.display_name.capitalize()
	if body.reef:
		hydrophone = journal.data.signals.has("elysian/echo_7")
		body.reef.connected = hydrophone
		expedition_complete = journal.data.missions.has("elysian/linnet")
		if Game.explore_options.get("cove",false): trail = Trail.COVE
		_plan_path()
	landed_once = journal.data.planets.has(planet.id)
	complete = journal.data.missions.has(planet.id + "_survey")
	recovered = journal.data.signals.has(planet.id + "/survey_01")
	photographed = journal.data.get("objectives",{}).has(planet.id + "/surface_photo")
	for key in journal.data.biomes.keys():
		if str(key).begins_with(planet.id + "/"): scanned = true
	var center := planet.survey_direction.normalized()
	var right := Vector3.RIGHT.slide(center).normalized()
	signal_direction = (center+right*69./planet.radius).normalized()
	var point := signal_direction*(planet.radius+body.sampler.height(signal_direction))
	signal_marker = RELAY.instantiate()
	signal_marker.name = "WeatherStation"
	signal_marker.position = point
	signal_marker.basis = PlanetDefinition.tangent_frame(signal_direction)
	signal_marker.visible = false
	add_child(signal_marker)
	HullMaterial.apply(signal_marker,{"authored":true,"panel_detail":.135,"wear":.22,"seam_depth":.06})
	_optic = signal_marker.find_child("RelayOptic",true,false) as MeshInstance3D
	_optic.position = Vector3(0,1.708,0)
	_beacon = OmniLight3D.new()
	_beacon.omni_range = 4.8
	_beacon.position = Vector3(0,2.095,0)
	_beacon.light_color = Color(.96,.41,.109)
	signal_marker.add_child(_beacon)
	var base := StaticBody3D.new()
	base.collision_layer = 16
	base.collision_mask = 4
	var collider := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = .359
	shape.height = 2.
	collider.shape = shape
	collider.position.y = .985
	base.add_child(collider)
	signal_marker.add_child(base)

func _create_sweep() -> void:
	_sensor_material = ShaderMaterial.new()
	_sensor_material.shader = preload("res://shaders/explore/survey.gdshader")
	_sensor_material.render_priority = 60
	var quad := QuadMesh.new()
	quad.size = Vector2(2.,2.)
	_wave = MeshInstance3D.new()
	_wave.mesh = quad
	_wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wave.material_override = _sensor_material
	_wave.extra_cull_margin = 100.
	add_child(_wave)

func register_landing() -> void:
	landed_once = true
	_on_visit = true
	journal.record("planets",planet.id,planet.display_name,"First landing")

func tick(dt := 0.) -> void:
	var pilot := world.astronaut
	var eye := pilot.global_position if pilot != null else world.ship.position
	var distance := signal_marker.global_position.distance_to(eye)
	signal_marker.visible = distance<1350.
	if signal_marker.visible:
		_beacon.light_energy = (.32 if recovered else 1.15)*pow(maxf(cos(world.elapsed*4.85),0.),4.)
		_beacon.light_color = Color(.252,.94,.82) if recovered else Color(1.,.345,.093)
		var heading := sin(world.elapsed*1.12)*2.
		if recovered and distance<45.:
			var local := signal_marker.to_local(eye)
			heading = atan2(local.x,local.z)
		_optic.rotation.y = lerp_angle(_optic.rotation.y,heading,1.-exp(-dt*3.1))
	scan_age += dt
	if _wave != null:
		_wave.visible = scan_age<1.94 and pilot!=null and not _photographing
		if _wave.visible:
			_wave.position = _scan_origin
			_sensor_material.set_shader_parameter("center",_wave.global_position)
			_sensor_material.set_shader_parameter("vertical",_scan_origin.normalized())
			_sensor_material.set_shader_parameter("time",scan_age)
	if not complete and _on_visit and scanned and recovered and photographed and world.altitude>planet.atmosphere_height+5000:
		complete = true
		journal.record("missions",planet.id+"_survey",title+" survey complete","Surface telemetry returned to orbit")
		AudioMgr.play_ui("mission_win",-8)
		world.notify(title+" survey secured in the field journal",5.)
	if complete: status = "Survey complete · Records secured in the field journal"
	elif not _on_visit: status = "Land at the survey site · "+Game.action_hint("exp_landing")+" guided descent"
	elif not scanned: status = "Leave the ship and scan the terrain · "+Game.action_hint("exp_scan")+" scanner"
	elif not recovered: status = "Investigate the lost signal · %.0f m · %s scanner" % [distance,Game.action_hint("exp_scan")]
	elif not photographed: status = "Take a photograph on the surface · "+Game.action_hint("exp_capture")+" camera"
	elif pilot != null: status = "Return to the pilot seat"
	else: status = "Ascend to orbit · "+Game.action_hint("exp_landing")+" launch"

func scan() -> void:
	if world.astronaut == null or world.astronaut.inside:
		world.notify("The scanner is on your pressure suit. Use it outside.")
		return
	var relative := world.astronaut.global_position-body.global_position
	var d := relative.normalized()
	var h := body.sampler.height(d)
	if relative.length() - planet.radius - planet.ground_at(body.sampler,d)>RANGE:
		world.notify("Surface outside the 12 m scanner range")
		return
	var biome := body.sampler.biome(d,h)
	var climate := body.sampler.climate_at(d,h)
	if planet.is_moon:
		climate = Vector2(lerpf(planet.temperature_range.x,planet.temperature_range.y,world.lighting.day),0.)
	var deposit := "Basaltic regolith" if planet.is_moon else ("Ferric oxides" if body.is_arid else "Silicate-rich crust")
	if "snow" in biome or "ice" in biome: deposit = "Water ice"
	elif biome == "Ocean": deposit = "Liquid water"
	elif biome == "Temperate forest": deposit = "Organic topsoil"
	var local_gravity := planet.gravity_at(h)
	reading = "%+.0f °C     %.2f m/s²     %.0f m" % [climate.x,local_gravity,h]
	sample = deposit
	scanned = true
	scan_age = 0.
	_scan_origin = relative + d*.42
	if not _wave: _create_sweep()
	world.astronaut.avatar.survey()
	journal.record("biomes",planet.id+"/"+biome,biome,title+"   /   "+reading)
	journal.record("geology",planet.id+"/"+biome,deposit,title+"   /   "+biome)
	if signal_marker.global_position.distance_to(world.astronaut.global_position)<RANGE and not recovered:
		recovered = true
		if trail==Trail.RELAY: trail = Trail.RAMP
		journal.record("signals",planet.id+"/survey_01",title+" survey relay","Telemetry restored")
		world.director.trigger("Discovery")
		world.notify("Signal acquired   /   "+title+" relay online")
	if body.reef and body.reef.in_range(world.astronaut):
		hydrophone = true
		body.reef.connected = true
		sample = "ECHO-7"
		reading = "Hydrophone online   /   %.1f m" % world.astronaut.water.eye_depth
		journal.record("signals","elysian/echo_7","Echo-7 hydrophone","Linnet Cove   /   Acoustic record recovered")
		world.notify("Echo-7 online    /    "+Game.action_hint("exp_follow")+" to track reef life")
		trail = Trail.COVE
		_close_study()
	AudioMgr.play_ui("radar_ping",-7)

func take_photo() -> void:
	if _photographing: return
	_photographing = true
	var biome := world.biome_name
	var proof := _on_visit and not world.ship.berthed and world.astronaut!=null and not world.astronaut.inside and not world.astronaut.zero_gravity
	var lens := world.survey_camera.subject
	var wildlife := lens>=SurveyCamera.Subject.GLIDER
	var species: String = SurveyCamera.SPECIES[lens]
	var show_hud := world.hud.visible
	world.hud.visible = false
	if _wave: _wave.visible = false
	await RenderingServer.frame_post_draw
	if not is_inside_tree(): return
	var path := "user://expedition_photos"
	if Game._hermetic: path = "/tmp/helion-v2-evidence/photographs"
	DirAccess.make_dir_recursive_absolute(path)
	path += "/%s_%d_%d.png" % [planet.id,int(Time.get_unix_time_from_system()),Time.get_ticks_msec()]
	var result := world.get_viewport().get_texture().get_image().save_png(path)
	world.hud.visible = show_hud
	_photographing = false
	if result==OK:
		photographed = photographed or proof
		if proof: journal.record("objectives",planet.id+"/surface_photo",title+" photograph")
		if wildlife: journal.record("wildlife",planet.id+"/"+species.to_snake_case(),species,title+"   /   Photograph recorded")
		journal.photograph(path,title,species if wildlife else biome)
		world.notify("Photograph saved · "+title)
		if body.reef: _close_study()
		AudioMgr.play_ui("objective",-12)
	else:
		world.notify("Could not save photograph · "+error_string(result))

func _close_study() -> void:
	if expedition_complete or not hydrophone: return
	if journal.data.wildlife.has("elysian/moonveil_ray") and journal.data.wildlife.has("elysian/sunfin"):
		expedition_complete = true
		trail = Trail.RAMP
		journal.record("missions","elysian/linnet","Linnet Cove","Acoustic archive and two species photographed")
		world.notify("Linnet Cove study complete    /    Return to the ramp",5.)
		AudioMgr.play_ui("mission_win",-9)

func select_trail() -> void:
	trail = (trail+1)%3
	if trail==Trail.COVE and not body.reef: trail = Trail.RAMP
	world.notify(["Survey relay","Linnet Cove    /    Echo-7","Ship    /    Aft ramp"][trail],2.2)

func _plan_path() -> void:
	var frame := body.sampler.survey_frame()
	for z in range(24,145,6):
		var unit := (frame.y*planet.radius+frame.x*PlanetSampler.cove_path(z)-frame.z*z).normalized()
		_turns.append(unit*(planet.radius+maxf(0.,body.sampler.height(unit))+1.01))

func trail_label() -> String:
	if trail==Trail.RAMP: return "RAMP"
	if trail==Trail.COVE:
		return "ECHO-7" if world.astronaut.swimming else "COVE"
	return "RELAY"

func trail_marker() -> Vector3:
	var ramp := world.ship.to_global(world.interior.lock.foot)
	if not body.reef: return ramp
	var pilot := world.astronaut.global_position
	var onboard := world.ship.to_local(pilot)
	var home := trail==Trail.RAMP
	var site := body.sampler.survey_frame().transposed()*(pilot-body.global_position)
	var progress := -site.z*planet.radius/maxf(1.,site.y)
	# Route around the wingtip instead of asking the pilot to cross a
	# pressurized hull. The first pair moves with the landed aircraft.
	if progress<23. and absf(site.x)<34.:
		var a := world.ship.to_global(Vector3(-14.,-2.37,16.))
		var b := world.ship.to_global(Vector3(-14.,-2.37,-12.))
		if home:
			if onboard.z>13.: return ramp
			return b if onboard.x> -11.8 and onboard.z< -9. else a
		if onboard.z>10. and onboard.x> -11.8: return a
		if onboard.z> -9.: return b
	if progress>=136. and not home: return body.reef.signal_position()
	if home and progress<23.: return ramp
	var ahead := floori((progress-24.)/6.)+(-2 if home else 3)
	return body.to_global(_turns[clampi(ahead,0,_turns.size()-1)])
