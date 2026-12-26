class_name CombatCrew
extends RefCounted
## Crew and the hangar camera use the same local datum on every fighter.
## Mount after painting and measuring the shell, so the insert keeps its own
## materials, does not distort the chase framing and hides with the exterior.
const FLIGHT_SEAT := preload("res://assets/models/combat/combat_pilot.glb")
const VISORS := {
	"wasp": Vector3(0,.872,-1.91), "vanguard": Vector3(0,1.048,-3.11),
	"hammer":Vector3(0,1.305,-4.91), "raptor":Vector3(0,.888,-2.81),
	"specter":Vector3(0,.805,-2.31), "paladin":Vector3(0,1.255,-3.11),
	"peregrine":Vector3(0,1.168,-3.11), "aegis":Vector3(0,1.168,-3.11)
}

static func seat(airframe: Node, id: String) -> Node3D:
	if not airframe.find_child("CombatMk2*",true,false): return null
	var pod: Node3D = FLIGHT_SEAT.instantiate()
	pod.name = "PressureSeat"
	pod.position = VISORS[id]
	HullMaterial.restore_crew_colors(pod)
	for part: MeshInstance3D in pod.find_children("*","MeshInstance3D",true,false):
		part.layers = 4
		part.lod_bias = 2.4
		part.visibility_range_end = 70.
	airframe.add_child(pod)
	# Cool instrument bounce affects only the seat, gloves and helmet.
	var light := OmniLight3D.new()
	light.position = Vector3(.247,.02,-.59)
	light.light_cull_mask = 4
	light.light_color = Color(.58,.794,1.)
	light.light_energy = .66
	light.light_specular = .45
	light.omni_range = 1.65
	light.distance_fade_enabled = true
	light.distance_fade_begin = 38.
	light.distance_fade_length = 9.
	pod.add_child(light)
	return pod
