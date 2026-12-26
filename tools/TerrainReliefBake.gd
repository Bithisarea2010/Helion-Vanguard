extends SceneTree
## Build the visual far-field relief data in metres above sea level.
## godot --headless --path . --script res://tools/TerrainReliefBake.gd -- --defaults
## Optionally pass planet .tres paths after --defaults to rebuild just those.
## Use --verify to check existing assets against live sampling without writes.

const Regolith = preload("res://tools/TerrainRegolithBake.gd")

class Band extends RefCounted:
	var job: int
	var sampler: PlanetSampler
	var first: int
	var end: int
	var size: Vector2i
	var local := false
	var pixels := PackedByteArray()

	func sample() -> void:
		pixels.resize((end - first) * size.x * 2)
		if local:
			_sample_basin()
			return
		var equator := PackedVector2Array()
		equator.resize(size.x)
		for x in size.x:
			var azimuth := ((x + 0.5) / size.x - 0.5) * TAU
			equator[x] = Vector2(sin(azimuth), cos(azimuth))
		var i := 0
		for y in range(first, end):
			var latitude := ((y + 0.5) / size.y - 0.5) * PI
			var z := sin(latitude)
			var radius := cos(latitude)
			for xy in equator:
				var up := Vector3(xy.x * radius, xy.y * radius, z)
				pixels.encode_half(i, sampler.height(up) - sampler.definition.ocean_level)
				i += 2

	func _sample_basin() -> void:
		var frame := sampler.survey_frame()
		var step := PlanetSampler.SURVEY_WIDTH / size.x
		var corner := frame.y * sampler.definition.radius - frame.z * PlanetSampler.SURVEY_OFFSET
		corner += (frame.x-frame.z) * ((0.5-size.x*0.5)*step)
		var i := 0
		for y in range(first, end):
			var row := corner - frame.z * (step*y)
			for x in size.x:
				var up := (row + frame.x*(step*x)).normalized()
				pixels.encode_half(i, sampler.height(up) - sampler.definition.ocean_level)
				i += 2

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game := root.get_node("Game")
	game.set("_hermetic", true)
	var paths: Array[String] = []
	var verify_only := "--verify" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.ends_with(".tres"):
			paths.append(arg)
	if paths.is_empty():
		for body in ["elysian","vesper","selene"]:
			var path := "res://data/explore/%s.tres" % body
			if ResourceLoader.exists(path):
				paths.append(path)
	var failed := paths.is_empty()
	for path in paths:
		var planet := load(path) as PlanetDefinition
		if not planet or (not verify_only and not _bake(planet)) or not _verify(planet):
			push_error("Cannot build or verify relief for " + path)
			failed = true
	game.call("prepare_shutdown")
	await create_timer(0.35).timeout
	quit(1 if failed else 0)

func _verify(planet: PlanetDefinition) -> bool:
	var path := "res://assets/textures/explore/%s_height.res" % planet.id
	var field := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Image
	var sampler := PlanetSampler.new(planet)
	if not field or field.get_format() != Image.FORMAT_RH:
		return false
	if field.get_meta("signature", []) != sampler.relief_signature():
		return false
	var basin := field.get_meta("basin", null) as Image
	if not basin or basin.get_size() != Vector2i(1024,1024) or basin.get_format() != Image.FORMAT_RH:
		return false
	if planet.is_moon:
		var regolith := field.get_meta("regolith", null) as Image
		var chips := field.get_meta("chips", null) as Image
		var albedo := field.get_meta("ejecta", null) as Image
		if not chips or not chips.has_mipmaps() or chips.get_format() != Image.FORMAT_RGBA8:
			return false
		if not regolith or not regolith.has_mipmaps() or regolith.get_format() != Image.FORMAT_RGBA8:
			return false
		if not albedo or not albedo.has_mipmaps() or albedo.get_format() != Image.FORMAT_R8:
			return false
	var frame := sampler.survey_frame()
	for row in range(9,1024,25):
		for col in range(11,1024,31):
			var pos := frame.y*planet.radius + frame.x*((col+.5)/1024.-.5)*PlanetSampler.SURVEY_WIDTH
			pos -= frame.z*(PlanetSampler.SURVEY_OFFSET+((row+.5)/1024.-.5)*PlanetSampler.SURVEY_WIDTH)
			var local := sampler.height(pos.normalized()) - planet.ocean_level
			if absf(basin.get_pixel(col,row).r-local) > maxf(.18,absf(local)*.0015):
				push_error("Basin mismatch at %d, %d" % [col,row])
				return false
	var size := field.get_size()
	if size.x != size.y * 2 or size.y < 1024:
		return false
	# Cover both sides of the wrap and the high-latitude rows explicitly.
	var rng := RandomNumberGenerator.new()
	rng.seed = planet.terrain_seed
	var greatest := 0.0
	for i in 8192:
		var x := rng.randi_range(0, size.x - 1)
		var y := rng.randi_range(0, size.y - 1)
		if i % 16 == 0: x = 0 if i % 32 else size.x - 1
		if i % 16 == 1: y = 0 if i % 32 == 1 else size.y - 1
		var lon := ((x + 0.5) / size.x - 0.5) * TAU
		var lat := ((y + 0.5) / size.y - 0.5) * PI
		var equator := Vector2(sin(lon),cos(lon))
		var d := Vector3(equator.x*cos(lat), equator.y*cos(lat), sin(lat))
		var h := sampler.height(d) - planet.ocean_level
		var err := absf(field.get_pixel(x,y).r - h)
		# Half-precision truncation is relative to the elevation, so there
		# is much finer precision on the shelf than on the highest peaks.
		if not is_finite(err) or err > maxf(0.005, absf(h)*0.001):
			push_error("Relief mismatch at %d, %d (%.4f m vs %.4f m)" % [x,y,field.get_pixel(x,y).r,h])
			return false
		greatest = maxf(greatest, err)
	print("[RELIEF] %s verified 8192 points including both seams, max error %.3f m" % [planet.id, greatest])
	return true

func _bake(planet: PlanetDefinition) -> bool:
	var start := Time.get_ticks_msec()
	var size := Vector2i(4096, 2048) if planet.radius >= 50000.0 else Vector2i(3072, 1536)
	var field := _field(planet,size,false)
	field.set_meta("signature", PlanetSampler.new(planet).relief_signature())
	field.set_meta("basin", _field(planet,Vector2i(1024,1024),true))
	if planet.is_moon:
		field.set_meta("regolith", Regolith.regolith(planet.terrain_seed))
		field.set_meta("chips", Regolith.regolith(planet.terrain_seed,true))
		field.set_meta("ejecta", Regolith.ejecta(PlanetSampler.new(planet)))
	var path := "res://assets/textures/explore/%s_height.res" % planet.id
	var status := ResourceSaver.save(field, path, ResourceSaver.FLAG_COMPRESS)
	print("[RELIEF] %s %dx%d in %.3f s  %s" % [planet.id, size.x, size.y,
		(Time.get_ticks_msec() - start) * 0.001, error_string(status)])
	return status == OK

func _field(planet: PlanetDefinition, size: Vector2i, local: bool) -> Image:
	var strips: Array[Band] = []
	for i in 4:
		var strip := Band.new()
		strip.sampler = PlanetSampler.new(planet)
		strip.size = size
		strip.local = local
		strip.first = size.y * i / 4
		strip.end = size.y * (i + 1) / 4
		strip.job = WorkerThreadPool.add_task(strip.sample, false, "Bake planetary relief")
		strips.append(strip)
	var data := PackedByteArray()
	for band in strips:
		WorkerThreadPool.wait_for_task_completion(band.job)
		data.append_array(band.pixels)
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RH, data)
