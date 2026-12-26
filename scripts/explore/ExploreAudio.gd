class_name ExploreAudio
extends Node
## A shared expedition mix with a small voice pool for contact transients.
## Tail-out, footsteps and bubbles follow the physical state of the pilot.
const BEDS := ["engine","wind","rain","surf","forest","orbit_pad","subsurface","buffet"]
const CONTACTS := ["step_deck","step_loam","step_grit","oleo","splash","fin_stroke","regulator","pressure_door"]
var layers: Dictionary = {}
var clips: Dictionary = {}
var voices: Array[AudioStreamPlayer] = []
var last_event := ""
var event_count: Dictionary = {}
var _next := 0
var _distance := 0.
var _stroke := .0
var _breath := .0
var _landing := false
var _underwater := false
var _hatch := false
var _splash_wait := 0.
var _stride := 0

func _ready() -> void:
	add_to_group("expedition_audio")
	AudioMgr.stop_music(1.0)
	for id in BEDS:
		var player := AudioStreamPlayer.new()
		player.bus = "Music" if id=="orbit_pad" else "Ambience"
		var stream := (load("res://assets/audio/explore/%s.wav"%id) as AudioStreamWAV).duplicate() as AudioStreamWAV
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = roundi(stream.get_length()*stream.mix_rate)
		player.stream = stream
		player.volume_db = -64.
		add_child(player)
		player.play()
		layers[id] = player
	for id in CONTACTS:
		clips[id] = load("res://assets/audio/explore/%s.wav"%id)
	for i in 8:
		var player := AudioStreamPlayer.new()
		player.bus = "SFX"
		add_child(player)
		voices.append(player)

func _play(id: String, volume: float, pitch := 1.) -> void:
	var player := voices[_next]
	_next = (_next+1)%voices.size()
	player.stream = clips[id]
	player.volume_db = volume
	player.pitch_scale = pitch
	player.play()
	last_event = id
	event_count[id] = event_count.get(id,0)+1

func tick(dt: float,world: ExploreWorld) -> void:
	if layers.is_empty(): return
	var pilot := world.astronaut
	var ship := world.ship
	var inside := pilot.inside if pilot else world.camera_mode==1 and not world.survey_camera.active()
	var in_air := ship.flight.density>.01
	var speed := ship.velocity.length()
	var heat := smoothstep(.015,.177,ship.flight.heating)
	var load := smoothstep(4500.,53000.,ship.flight.dynamic_pressure)
	var depth := clampf(world.weather.water_depth,0.,20.)
	var below := world.weather.over_water
	var hull_distance := ship.position.distance_to(world.camera.position)
	var alive := not world.planet.is_moon and not ship.berthed
	var exposed := alive and not inside and not below and pilot and not pilot.zero_gravity
	var wind := clampf(speed/1000.+heat*.13,0.,1.)
	var shore := exposed and (world.biome_name in ["Coast","Ocean"] or pilot.water.in_water)
	var targets := {
		"engine":(-20. if pilot==null and not ship.landed else -37.)-minf(32.,hull_distance*.089),
		"wind":lerpf(-38.,-10.,wind)-(11. if inside else 0.) if in_air and not below else -66.,
		"rain":lerpf(-65.,-20. if inside else -13.,world.weather.rainfall) if in_air and world.weather.state not in [7,8,9] else -66.,
		"surf":-16. if shore else -66.,
		"forest":-15. if exposed and world.biome_name=="Temperate forest" else -66.,
		"orbit_pad":(-25. if below else -19.) if AudioMgr.music_enabled() else -80.,
		"buffet":lerpf(-57.,-8.,maxf(heat,.83*load)) if in_air and not pilot else -66.,
		"subsurface":-13.+.12*depth if below else -66.}
	for id in layers:
		var player: AudioStreamPlayer = layers[id]
		var rate := 82. if id in ["subsurface","surf","buffet"] or below else 27.
		player.volume_db = move_toward(player.volume_db,targets[id],dt*rate)
	layers.engine.pitch_scale = .75+minf(speed/1800.,.9)
	layers.buffet.pitch_scale = .69+heat*.34+load*.37
	layers.subsurface.pitch_scale = .94-depth*.008
	if ship.landed and not _landing: _play("oleo",-7.5 if not inside else -11.,1./clampf(ship.mass_kg/16800.,.86,1.26))
	_landing = ship.landed
	if _hatch!=world.interior.open:
		_hatch = world.interior.open
		_play("pressure_door",-12.,1.05 if _hatch else .84)
	_splash_wait = maxf(0.,_splash_wait-dt)
	if _underwater!=below:
		_underwater = below
		if _splash_wait<=0. and pilot and not world.survey_camera.active():
			_play("splash",-13.,.84 if below else 1.13)
			_splash_wait = 1.2
	if not pilot:
		_distance = 0.
		_breath = 0.
		return
	var pace := pilot.velocity.slide(pilot.up_direction).length()
	if pilot.swimming:
		_stroke += dt*pilot.water.strokes
		if _stroke>.74:
			_play("fin_stroke",-15.-maxf(0.,3.-pace),.89+.11*cos(world.elapsed*4.3))
			_stroke = 0.
	elif pilot.is_on_floor() and pace>.06:
		_distance += pace*dt
		var stride := .73+smoothstep(3.1,7.,pace)*.44
		if _distance>stride:
			_distance = fmod(_distance,stride)
			_stride += 1
			var metal := inside or pilot.magnetic_boots or ship.to_local(pilot.global_position).distance_to(Vector3(0,-2.,9.5))<4.2
			var ground := "step_loam" if world.biome_name in ["Temperate forest","Grassland","Coast"] else "step_grit"
			var clip := "step_deck" if metal else ("splash" if pilot.water.in_water else ground)
			var pitch := .92+.12*sin(2.41*_stride)+.12*minf(1.,pace/4.)
			_play(clip,-21.+minf(8.,pace),pitch*(1.34 if clip=="splash" else 1.))
	if not inside and not world.survey_camera.active():
		_breath -= dt*(1.+.054*pace)
		if _breath<=0.:
			_play("regulator",-17. if below else -29.,.83+.09*cos(world.elapsed*.19))
			_breath = 3.84+.32*sin(world.elapsed*.71)

func shutdown_audio() -> void:
	for player: AudioStreamPlayer in layers.values():
		player.stop()
		player.stream = null
	for player in voices:
		player.stop()
		player.stream = null
	voices.clear()
	clips.clear()
	layers.clear()

func _exit_tree() -> void:
	shutdown_audio()
