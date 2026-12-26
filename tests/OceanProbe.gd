extends Node3D
## godot --headless --path . tests/OceanProbe.tscn -- --defaults
## Check buoyancy, contact history, wake clearance and body-frame stability.
const WATER := preload("res://shaders/explore/water.gdshader")
const PORTS := [Vector4(3.95,-1.60,-2.813,.715),Vector4(3.95,-1.60,3.717,.715)]
const STEP := 1./60.
var passed := 0
var failed := 0

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[OCEAN_TEST] "+label)

func _run() -> void:
	var uniforms := WATER.get_shader_uniform_list().map(func(d: Dictionary):return d.name)
	_check("pulses" in uniforms and "jets" in uniforms and "camera_level" in uniforms,"motion uniforms")
	for id in ["elysian","vesper"]:
		var path := "res://data/explore/%s.tres" % id
		if not ResourceLoader.exists(path): continue
		_test(load(path) as PlanetDefinition)
		await get_tree().process_frame
	print("[OCEAN_TEST] pass=%d fail=%d" % [passed,failed])
	await Game.finish_benchmark()
	get_tree().quit(1 if failed>0 else 0)

func _test(planet: PlanetDefinition) -> void:
	var terrain := TerrainStreamer.new()
	add_child(terrain)
	terrain.setup(planet)
	var sampler := PlanetSampler.new(planet)
	var frame := sampler.survey_frame()
	var up := (frame.y*planet.radius-frame.z*266.).normalized()
	var sea := up*(planet.radius+planet.ocean_level)
	var eye := sea+up*1.1
	var water := ShaderMaterial.new()
	water.shader = WATER
	terrain.bind_relief(water)
	water.set_shader_parameter("wind_strength",.76)
	var motion := OceanDynamics.new(planet,sampler,water)
	_check(sampler.height(up)<planet.ocean_level,"wet test position")
	_check(water.get_shader_parameter("has_basin")==true,"bound near chart")
	_check(water.get_shader_parameter("breaker_data") is Texture2D,"bound focusing and foam map")
	var pose := Transform3D(frame,sea+up*7.)
	var boots := sea-up*.38
	var clock := 0.
	var bounded := true
	var crest := -INF
	var trough := INF
	var wrong_pressure := false
	var maximum := 0
	for i in 720:
		clock += STEP
		water.set_shader_parameter("cloud_time",clock)
		var walk := i>=70 and i<250
		var swim := i>=250 and i<417
		var velocity := frame.x*3.4 if walk else (-frame.x*2.15 if swim else Vector3.ZERO)
		boots += velocity*STEP
		if i==250: boots -= up*.85
		var pilot := boots if i<417 else Vector3.ZERO
		var lift := .92 if i>=152 and i<516 else 0.
		motion.tick(STEP,eye,pilot,velocity,pose,Vector3.ZERO,lift,PORTS)
		var count := int(water.get_shader_parameter("pulse_count"))
		maximum = maxi(maximum,count)
		if i==30: _check(count>0,"standing disturbance")
		if i==340: _check(count>3,"swimming wake")
		if i==515:
			_check(int(water.get_shader_parameter("jet_count"))==4,"projected paired nozzles")
		if i==719: _check(count==0,"residual wake expires")
		var fans := int(water.get_shader_parameter("jet_count"))
		if (fans>0) != (lift>0.): wrong_pressure = true
		var h := motion.surface_height(up)-planet.ocean_level
		var camera_h := float(water.get_shader_parameter("camera_level"))
		bounded = bounded and is_finite(h) and absf(h)<.65 and absf(camera_h-h)<.004
		crest = maxf(h,crest)
		trough = minf(h,trough)
	_check(bounded,"eye level agrees with the buoyancy field")
	_check(maximum==OceanDynamics.MAX_PULSES,"bounded history fills under sustained motion")
	_check(not wrong_pressure,"takeoff and shutdown")
	_check(crest-trough>.05,"moving gravity waves")
	# An observer shift must not translate a wave already on the surface.
	water.set_shader_parameter("cloud_time",clock+STEP)
	motion.tick(STEP,eye,sea-up*.28,Vector3.ZERO,pose,Vector3.ZERO,0.)
	var before: PackedVector4Array = water.get_shader_parameter("pulses")
	motion.tick(0.,eye+frame.x*14.,sea-up*.28,Vector3.ZERO,pose,Vector3.ZERO,0.)
	_check(before==water.get_shader_parameter("pulses"),"planet-relative disturbance")
	water.set_shader_parameter("cloud_time",clock+20.)
	motion.tick(STEP,eye,Vector3.ZERO,Vector3.ZERO,pose,Vector3.ZERO,0.)
	_check(int(water.get_shader_parameter("pulse_count"))==0,"return from another body")
	# Each contact tracks an individual nozzle. A high or sideways jet
	# cannot keep pushing a static crater into the sea.
	clock += 20.
	var routine := Transform3D(frame,sea+up*4.)
	motion.tick(0.,eye,Vector3.ZERO,Vector3.ZERO,routine,frame.x*7.,1.,PORTS)
	var low := float(water.get_shader_parameter("jet_power"))
	var jets: PackedVector4Array = water.get_shader_parameter("jets")
	var socket := Vector3(jets[0].x,jets[0].y,jets[0].z)
	var pair := Vector3(jets[1].x,jets[1].y,jets[1].z)
	_check(absf(socket.length()-sea.length())<.015 and absf(pair.length()-sea.length())<.015,
			"nozzles projected onto the sphere")
	_check(absf(socket.distance_to(pair)-2.*PORTS[0].x)<.02,"preserve port spacing")
	routine.origin = sea+up*41.
	motion.tick(0.,eye,Vector3.ZERO,Vector3.ZERO,routine,Vector3.ZERO,1.,PORTS)
	var high := float(water.get_shader_parameter("jet_power"))
	_check(low>.76 and high>0. and high<low*.15,"propwash fades with height")
	routine.basis = frame.rotated(frame.x,PI*.49)
	motion.tick(0.,eye,Vector3.ZERO,Vector3.ZERO,routine,Vector3.ZERO,1.,PORTS)
	_check(int(water.get_shader_parameter("jet_count"))==0,"reject sideways thrust")
	water.set_shader_parameter("cloud_time",clock+4.)
	motion.tick(STEP,eye,sea-up*4.,Vector3.ZERO,pose,Vector3.ZERO,0.)
	_check(int(water.get_shader_parameter("pulse_count"))==0,"deep swim leaves no surface wake")
	water.set_shader_parameter("quality",4)
	_check(water.get_shader_parameter("quality")==4,"cinema uniform")
	terrain.queue_free()
