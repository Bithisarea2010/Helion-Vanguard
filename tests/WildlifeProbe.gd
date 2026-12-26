extends Node
## Verify real imported weights, shader inputs, route bed separation,
## camera tracking and translation invariance without requiring Metal.
var passed := 0
var failed := 0

func check(ok: bool, label: String) -> void:
	if ok: passed+=1
	else:
		failed+=1
		push_error("[REEF] "+label)

func _ready() -> void:
	Game._hermetic = true
	_run.call_deferred()

func _run() -> void:
	var planet: PlanetDefinition = load("res://data/explore/elysian.tres")
	var sampler := PlanetSampler.new(planet)
	var body := Node3D.new()
	add_child(body)
	Game.settings.preset = Game.CINEMA
	var colony := ReefEncounter.new()
	body.add_child(colony)
	colony.setup(planet,sampler)
	colony.tick(.2,Vector3.ZERO,Vector3.ZERO,1.)
	check(not colony.visible and colony.ray==null,"inactive at a distance")
	var origin := colony.position
	colony.tick(.2,origin,Vector3.ZERO,1.)
	check(colony.visible and colony.creatures==48,"two schools live")
	check(colony.receiver and colony.transducer and colony.link_signal,"Echo-7 online")
	var level := colony.to_local(colony.signal_position()).y
	check(level< -10.1 and level> -10.8,"sensor on bed")
	for mesh: Mesh in [colony.ray.mesh,colony.shoal.multimesh.mesh]:
		var data := mesh.surface_get_arrays(0)
		var skin := mesh.surface_get_material(0) as BaseMaterial3D
		var pigments: PackedColorArray = data[Mesh.ARRAY_COLOR]
		var flex: PackedVector2Array = data[Mesh.ARRAY_TEX_UV2]
		var hi := Vector2.ZERO
		for v in flex: hi = hi.max(v)
		check(skin.albedo_texture and skin.normal_texture and skin.roughness_texture,"material channels")
		check(pigments.size()>1000 and flex.size()==pigments.size(),"pigment and weight count")
		check(hi.x>.81 and hi.y>.81,"flexion across the full span")
		print("[REEF] "+skin.resource_name+" vertices ",pigments.size()," max flex ",hi)
	var seabed := INF
	var freeboard := INF
	var first := colony.nearest_sunfin(origin)
	check(first>=0 and first<colony.creatures,"nearest swimmer")
	var direction := Vector3.ZERO
	var drift := 0.
	var roll := 0.
	var speeds := Vector2(INF,0.)
	var min_pair := INF
	var counter := 0
	var intervals := [1./30.,1./60.,1./90.,1./45.]
	for i in 3200:
		var step: float = intervals[i%4]
		var location := colony.ray.position
		var diver := colony.position+colony.basis*Vector3(1.,-3.85,10.) if i<1550 else Vector3.ZERO
		colony.tick(step,origin,diver,.84)
		var speed := colony.ray.position.distance_to(location)/step
		speeds.x = minf(speeds.x,speed)
		speeds.y = maxf(speeds.y,speed)
		var v := -colony.ray.basis.z
		if i>1: roll = maxf(roll,direction.angle_to(v))
		direction = v
		if i%6!=0: continue
		var q := colony.position+colony.basis*colony.ray.position
		var depth := planet.radius-q.length()
		seabed = minf(seabed,-depth-sampler.height(q.normalized())-.45)
		freeboard = minf(freeboard,depth-.45)
		for j in colony.creatures:
			var p := colony.position+colony.basis*colony._positions[j]
			depth = planet.radius-p.length()
			seabed = minf(seabed,-depth-sampler.height(p.normalized())-.105)
			freeboard = minf(freeboard,depth-.105)
			for k in range(j): min_pair = minf(min_pair,colony._positions[j].distance_to(colony._positions[k]))
			drift = maxf(drift,absf(colony._attitudes[j].determinant()-1.))
			counter+=1
	print("[REEF] samples=",counter," min bed=",seabed," surface=",freeboard," speed=",speeds," closest pair=",min_pair," max angular change=",roll," orthogonal error=",drift)
	check(seabed>.2 and freeboard>.31,"animals clear ground and waves")
	check(drift<.001 and roll<.4,"bounded motion and no inversion")
	check(speeds.x>.3 and speeds.y<5.,"animal swimming speed")
	check(min_pair>.10,"shoal body separation")
	var before := colony.subject_pose(first)
	body.position = Vector3(15117,-22341,10766)
	var change := colony.subject_pose(first).origin-before.origin
	check(change.distance_to(body.position)<.02,"origin-frame translation")
	colony.tick(.1,Vector3.ZERO,Vector3.ZERO,.6)
	check(not colony.visible and colony.subject_pose(-1)==Transform3D.IDENTITY,"lost tracking on departure")
	body.queue_free()
	print("[REEF] pass=%d fail=%d"%[passed,failed])
	await Game.finish_benchmark()
	get_tree().quit(0 if failed==0 else 1)
