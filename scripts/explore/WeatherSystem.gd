class_name WeatherSystem
extends Node3D
## Gradual local weather. The atmosphere, water, vegetation and flight all consume one state.
const NAMES := ["Clear","Partly cloudy","Overcast","Fog","Rain","Heavy rain","Thunderstorm","Snow","Blizzard","Sandstorm"]
# coverage, precipitation, fog density, wind m/s
const PROFILES := [Vector4(0.25,0,0,5),Vector4(0.55,0,0,9),Vector4(0.94,0,0.0004,14),
	Vector4(0.65,0,0.009,3),Vector4(0.85,0.5,0.001,16),Vector4(1,1,0.003,24),
	Vector4(1,1,0.004,35),Vector4(0.85,0.5,0.002,8),Vector4(1,1,0.012,30),Vector4(0.9,0.7,0.015,40)]
var state := 0
var values := Vector4(0.25,0,0,5)
var wetness := 0.0
var wind := Vector3.ZERO
var cloud_immersion := 0.0
var lightning := 0.0
var clock := 0.0
var precipitation := LocalPrecipitation.new()
var cell := StormCell.new()
var column := WaterColumn.new()
var rainfall := 0.
var cloud_water := 0.
var over_water := false # Camera beneath the local wave crest.
var water_depth := 0.

func _ready() -> void:
	add_child(precipitation)
	add_child(cell)
	add_child(column)

func set_weather(index: int) -> void:
	state = clampi(index,0,NAMES.size()-1)

func tick(dt: float, world: ExploreWorld, eye: Vector3, sheltered: bool) -> void:
	var planet := world.planet
	var up := eye.normalized()
	var altitude := eye.length()-planet.radius
	var airless := planet.is_moon
	clock += dt
	values = values.lerp(PROFILES[state],1.0-exp(-dt/8.0))
	var surface := 0. if airless else 1.0-smoothstep(1800.0,4000.0,altitude)
	wetness = move_toward(wetness,values.y if state in [4,5,6] and not airless else 0.0,dt*0.025)
	var tangent := Vector3(0.7,0.1,0.3).slide(up).normalized()
	wind = tangent*values.w*(0.8+sin(clock*0.6)*0.2)*surface
	var cover := values.x*(.74 if world.active_body.is_arid else 1.)
	cloud_water = world.lighting.field.density(eye,planet.radius,cover,clock) if not airless else 0.
	cloud_immersion = smoothstep(.015,.38,cloud_water)
	water_depth = -INF if airless else world.active_body.waterline(eye)-altitude
	over_water = water_depth>.16
	rainfall = 0. if airless or over_water else values.y * (1.-smoothstep(-.25,.12,water_depth)) * (1.-smoothstep(1530.,2450.,altitude))
	lightning = cell.tick(dt,world,eye,state==6 and not airless and values.y>.49,sheltered)
	column.tick(dt,world,eye)
	var light := lerpf(.081,1.,world.lighting.day)+lightning
	precipitation.advect(dt,world.camera.position,eye,wind,state,0. if sheltered else rainfall,light)

func fog_density(altitude: float,airless: bool) -> float:
	if airless: return 0.0
	return values.z*.087*(1.0-smoothstep(1600.0,2600.0,altitude))+cloud_immersion*0.0085
