class_name CanopyOptics
extends MeshInstance3D
## Separate water stores for the front glazing and the pilot's visor. Drops
## stay on the glass when looking around with the camera. A survey photograph
## bypasses this layer, as the external imager has its own lens.
var canopy := 0.
var visor := 0.
var _submerged := false
var heat := 0.
var material := ShaderMaterial.new()

func _ready() -> void:
	name = "LaminatedGlass"
	visible = false
	var sheet := QuadMesh.new()
	sheet.size = Vector2(2.,2.)
	mesh = sheet
	material.shader = preload("res://shaders/explore/optics.gdshader")
	material.render_priority = 91
	material_override = material
	extra_cull_margin = 64.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func tick(dt: float, world: ExploreWorld) -> void:
	var pilot := world.astronaut
	var outside := is_instance_valid(pilot) and not pilot.inside
	var seated := not is_instance_valid(pilot) and world.camera_mode==1
	var helmet := outside and not pilot.third_person
	var wet := world.weather.rainfall if world.weather.state in [4,5,6] else 0.
	var speed := world.ship.velocity.length()
	var clearing := .9 * smoothstep(25.,245.,speed)
	canopy = move_toward(canopy,wet*(1.-clearing),dt*(.63 if wet>canopy else .097+clearing))
	visor = move_toward(visor,wet if outside else 0.,dt*(.56 if wet>visor else .18))
	if _submerged and not world.weather.over_water and outside: visor = .87
	_submerged = world.weather.over_water and outside
	if _submerged: visor = 0.
	heat = smoothstep(.024,.158,world.ship.flight.heating) if seated else 0.
	var water := visor if helmet else canopy
	visible = (seated or helmet) and not world.survey_camera.active() and not world.mission._photographing
	visible = visible and not world.hud.instruments_off and (heat>.005 or water>.012)
	if not visible: return
	var aim := Basis.IDENTITY if helmet else world.ship.basis.inverse()*world.camera.basis
	var gravity := aim*world.camera.basis.inverse()*(world.active_body.position-world.camera.position).normalized()
	var relative := aim*world.camera.basis.inverse()*(world.weather.wind-world.ship.velocity if seated else world.weather.wind)
	var wind := Vector2(relative.x,-relative.y)*.019
	var downhill := Vector2(gravity.x,-gravity.y)
	material.set_shader_parameter("aim",aim)
	material.set_shader_parameter("water",water)
	material.set_shader_parameter("heat",heat)
	var entry := world.ship.global_basis.inverse()*world.ship.flight.air_velocity.normalized()
	material.set_shader_parameter("entry_axis",entry)
	material.set_shader_parameter("helmet",helmet)
	material.set_shader_parameter("slip",wind.limit_length(.85)+downhill*.78)
	material.set_shader_parameter("day",world.lighting.day+world.weather.lightning)
	material.set_shader_parameter("airflow",clearing)
	material.set_shader_parameter("seconds",world.weather.clock)
	material.set_shader_parameter("noise_field",world.lighting.cloud_field)
	material.set_shader_parameter("motion",.25 if Game.settings.get("reduced_motion",false) else 1.)
