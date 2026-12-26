class_name CinematicDirector
extends RefCounted
## Local-space camera paths. No world-space history survives a floating-origin
## shift. Each shot resolves to the current gameplay camera, even in a turn.
var mode := 1
var seen: Dictionary = {}
var active := ""
var clock := 0.0
var duration := 3.2
var strength := 0.0

func trigger(event: String) -> bool:
	if seen.has(event) or Game.settings.reduced_motion: return false
	seen[event] = true
	if mode == 2 or (mode == 1 and event not in ["Planet reveal","Landing","Discovery"]): return false
	active = event
	clock = 0.0
	duration = (5.8 if mode == 0 else 3.65) if event == "Planet reveal" else (3.4 if mode == 0 else 2.45)
	if event == "Cloud penetration": duration = 1.75
	if event == "Surface reveal": duration = 2.4
	return true

func skip() -> void:
	active = ""
	strength = 0.0

func apply(dt: float, world: ExploreWorld) -> void:
	if active.is_empty(): return
	clock += dt
	if clock >= duration:
		skip()
		return
	var camera := world.camera
	var t := clock/duration
	var eased := smoothstep(0.,1.,t)
	var release := smoothstep(.47,1.,t)
	var blend := (1.-release) * (1. if active == "Planet reveal" else smoothstep(0.,.20,t))
	var base := camera.transform
	var focus := world.ship.position
	var up := (focus-world.active_body.position).normalized()
	var ref := PlanetDefinition.tangent_frame(up) * Basis(Vector3.UP,world.ship.heading)
	var offset := Vector3.ZERO
	var aim := Vector3.ZERO
	var lens := 51.
	match active:
		"Planet reveal":
			offset = Vector3(-15.,21.,17.).lerp(Vector3(-5.,17.,23.),eased)
			aim = Vector3(-3.4,.8,-2.0)
			lens = lerpf(56.,50.,eased)
		"Atmosphere entry":
			offset = Vector3(23.,-2.,-17.).lerp(Vector3(29.,5.,4.),eased)
			aim = Vector3(0.,1.4,-1.7)
			lens = 47.
		"Cloud penetration":
			offset = Vector3(-18.,21.,9.)
			aim = Vector3(0.,-2.,-2.)
		"Surface reveal":
			offset = Vector3(12.,9.,22.).lerp(Vector3(7.,10.,25.),eased)
			aim = Vector3(-5.,-2.,0.)
		"Landing":
			offset = Vector3(18.,2.8,19.).lerp(Vector3(7.,3.,25.),eased)
			aim = Vector3(-2.,1.85,-1.)
			lens = 46.
		"First step","Discovery":
			if not is_instance_valid(world.astronaut) or world.astronaut.inside:
				skip()
				return
			focus = world.astronaut.global_position
			world.astronaut.avatar.set_external(true)
			ref = world.astronaut.global_basis
			offset = Vector3(-2.2,1.7,3.8).lerp(Vector3(-.7,1.94,3.55),eased)
			aim = Vector3(0.,1.33,-.77)
			if not world.astronaut.third_person and blend < .16:
				world.astronaut.avatar.set_external(false)
	var position := focus + ref * offset
	var relative := position - world.active_body.position
	var floor := world.planet.radius + world.planet.ground_at(world.sampler,relative.normalized())
	position += relative.normalized() * maxf(0.,floor+1.1-relative.length())
	var target := focus + ref * aim
	var composed := Transform3D(Basis.looking_at(target-position,up),position)
	camera.transform = base.interpolate_with(composed,blend)
	camera.fov = lerpf(camera.fov,lens,blend)
	strength = blend
