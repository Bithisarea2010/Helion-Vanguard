class_name FlightRecorder
extends RefCounted
## Diagnostics for hermetic, timed flights of the actual exported game.
## Normal play never writes these frames. Screenshot capture is optional
## because the readback has a measurable effect on frame timings.
var enabled := false
var validate := false
var output := ""
var peak := 0.
var temperature := 0.
var max_speed := 0.
var top := 0.
var nearest := INF
var milestones := {}
var _in_flight := false
var _io_error := false

func configure(duration: float) -> void:
	var args := OS.get_cmdline_user_args()
	enabled = Game._hermetic and ("--uncapped" in args or "--benchmark" in args or duration>0.)
	if not enabled or duration<=0. or "--explore" not in args: return
	validate = "--verify-descent" in args
	for arg in args:
		if not arg.begins_with("--shotdir="): continue
		var folder := arg.trim_prefix("--shotdir=")
		if folder.is_absolute_path() and folder.begins_with("/") and DisplayServer.get_name()!="headless":
			output = folder.simplify_path()
			if DirAccess.make_dir_recursive_absolute(output)!=OK:
				push_error("Cannot create flight recording directory")
				_io_error = true
		else: _io_error = true

func sample(world: ExploreWorld) -> void:
	var vehicle := world.ship
	var density := vehicle.flight.density
	peak = maxf(peak,vehicle.flight.heating)
	temperature = maxf(temperature,vehicle.flight.hull_temperature)
	max_speed = maxf(max_speed,vehicle.velocity.length())
	top = maxf(top,world.altitude)
	nearest = minf(nearest,world.clearance)
	if _in_flight or world.elapsed<.65: return
	var phase := ""
	if world.altitude>world.planet.atmosphere_height+500.:
		phase = "orbit"
	elif not world.planet.is_moon and vehicle.flight.heating>.073 and density>.001:
		phase = "entry"
	elif world.clearance>140. and world.clearance<920.:
		phase = "approach"
	elif vehicle.landed and vehicle.gear_extension>.99:
		phase = "landed"
	if phase.is_empty() or milestones.has(phase): return
	milestones[phase] = world.elapsed
	print("[FLIGHT] %s t=%.2f alt=%.1f agl=%.1f speed=%.1f heat=%.3f shell=%.1f"%[
		phase,world.elapsed,world.altitude,world.clearance,vehicle.velocity.length(),
		vehicle.flight.heating,vehicle.flight.hull_temperature])
	if not output.is_empty(): _snapshot(world,phase)

func _snapshot(world: ExploreWorld, phase: String) -> void:
	_in_flight = true
	await RenderingServer.frame_post_draw
	if is_instance_valid(world) and world.is_inside_tree():
		var file := output.path_join(phase+".jpg")
		var image := world.get_viewport().get_texture().get_image()
		if not image or image.is_empty() or image.save_jpg(file,.964)!=OK:
			_io_error = true
	else: _io_error = true
	_in_flight = false

func result(world: ExploreWorld) -> int:
	if not enabled: return 0
	var status := true
	if validate:
		var air := milestones.has("entry") and peak>.073
		var vacuum := not milestones.has("entry") and peak==0.
		var descent := milestones.has_all(["orbit","approach","landed"])
		var contact := world.ship.landed and not world.ship.berthed and world.ship.gear_down
		status = descent and contact and (vacuum if world.planet.is_moon else air)
		status = status and absf(world.clearance-ExploreShip.STRUT_HEIGHT)<.13 and world.ship.velocity.length()<.05
		status = status and not _io_error and not _in_flight
	print("[FLIGHT] summary ",JSON.stringify({"body":world.planet.id,"ship":world.ship.ship_id,
		"peak_heat":peak,"max_skin_kelvin":temperature,"max_speed":max_speed,"orbit_m":top,
		"min_agl_m":nearest,"landed":world.ship.landed,"steps":milestones,"validated":validate and status,
		"capture_error":_io_error}))
	return 0 if status and not _io_error else 1
