extends Node3D
## Godot --headless --path . tests/AsteroidProbe.tscn -- --defaults
## In a window add --shotdir=/absolute/path for live views. Add
## --asteroid-bench --uncapped to time each of the three viewpoints.
const FIELD := preload("res://scripts/environment/AsteroidField.gd")
var passed := 0
var failed := 0

func _ready() -> void:
	add_child(preload("res://tests/RenderChecks.gd").new())
	Game._hermetic = true
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[ASTEROID_TEST] "+label)

func _run() -> void:
	var preset: int = Game.settings.preset
	_check_geometry()
	for quality in Game.CINEMA+1:
		Game.settings.preset = quality
		_test_profile(quality)
		await get_tree().process_frame
	Game.settings.preset = preset
	await _test_collision()
	if DisplayServer.get_name()!="headless":
		var path := ""
		var bench := "--asteroid-bench" in OS.get_cmdline_user_args()
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--shotdir="): path = arg.get_slice("=",1)
		if bench or not path.is_empty(): await _capture(path,bench)
	print("[ASTEROID_TEST] pass=%d fail=%d" % [passed,failed])
	await Game.finish_benchmark()
	get_tree().quit(0 if failed==0 else 1)

func _check_geometry() -> void:
	var uniforms := FIELD.ROCK.get_shader_uniform_list().map(func(d: Dictionary):return d.name)
	_check("aggregate" in uniforms and "slopes" in uniforms and "magnification" in uniforms,
			"linked mineral shader")
	var tile := FIELD.RELIEF.get_meta("aggregate") as Image
	_check(tile.has_mipmaps() and tile.get_size()==Vector2i(512,512),"mipmapped aggregate")
	var slopes := FIELD.RELIEF.get_meta("gradient") as Image
	_check(slopes.has_mipmaps() and slopes.get_size()==tile.get_size(),"signed gradient chain")
	var strata: Array = FIELD.RELIEF.get_meta("levels")
	_check(strata.size()==5,"five detail levels")
	var previous := PackedFloat32Array()
	var coarse := []
	for level in strata.size():
		var mesh := strata[level] as ArrayMesh
		var data := mesh.surface_get_arrays(0)
		var unit := data[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var radii := data[Mesh.ARRAY_CUSTOM0] as PackedFloat32Array
		var uv := data[Mesh.ARRAY_TEX_UV] as PackedVector2Array
		var uv2 := data[Mesh.ARRAY_TEX_UV2] as PackedVector2Array
		var core := int(10*pow(4.,level+2)+2)
		_check(radii.size()==unit.size()*4,"four radii per vertex at %d" % level)
		_check(radii.slice(0,previous.size())==previous,"parent vertices retained at %d" % level)
		if level>0:
			_check(_inherited(coarse,data,previous.size()/4),"lighting at detail boundary %d" % level)
		coarse = data
		previous = radii.slice(0,core*4)
		var largest := .0
		var valid := true
		var minerals := 0
		for i in unit.size():
			var off := Vector3(uv[i].x,uv[i].y,uv2[i].x) if uv2[i].y>=1. else Vector3.ZERO
			var direction := unit[i]-off
			if uv2[i].y>20.: minerals += 1
			for j in 4:
				var p := direction*radii[i*4+j]+off
				valid = valid and p.is_finite() and p.length()>.7
				largest = maxf(largest,p.length())
		_check(valid and largest*1.019<FIELD.BOUND,"geometry respects reserved lanes at %d" % level)
		_check((level>=2)==(minerals>0),"mineral growths at %d" % level)

# Check that a transition starts with each retained vertex in precisely
# its previous position and with its previous normal and cavity value.
func _inherited(coarse: Array, fine: Array, count: int) -> bool:
	var a := coarse[Mesh.ARRAY_CUSTOM1] as PackedByteArray
	var b := coarse[Mesh.ARRAY_CUSTOM2] as PackedByteArray
	var cavities := coarse[Mesh.ARRAY_COLOR] as PackedColorArray
	var corrections := fine[Mesh.ARRAY_CUSTOM3] as PackedByteArray
	var x := fine[Mesh.ARRAY_TEX_UV] as PackedVector2Array
	var y := fine[Mesh.ARRAY_TEX_UV2] as PackedVector2Array
	for i in count:
		for h in 4:
			var lane: float = x[i][h] if h<2 else y[i][h-2]
			var code := int(lane*16777216.)
			var offset := i*4+2*(h%2)
			var n := a if h<2 else b
			if corrections[i*4+h]!=128 or (code&255)!=n[offset] or ((code>>8)&255)!=n[offset+1]:
				return false
			if absf((code>>16)/255.-cavities[i][h])>.005: return false
	return true

func _test_profile(q: int) -> void:
	var field := AsteroidField.new()
	add_child(field)
	field.populate_belt(Vector3(0,0,-1500),2600.,650.,1400,7)
	field.populate_cluster(Vector3(1800,300,-3400),1200.,300,8)
	var relay := Vector3(-220,-15,-780)
	field.reserve_sphere(relay,230.)
	field.reserve_sphere(Vector3.ZERO,100.)
	var signature := hash(field._rocks)
	field.commit()
	var clear := true
	for rock in field._rocks:
		clear = clear and (rock.pos as Vector3).distance_to(relay)>230.+rock.scale*FIELD.BOUND
		clear = clear and (rock.pos as Vector3).length()>100.+rock.scale*FIELD.BOUND
	_check(clear and field._rocks.size()>700,"retained approach lanes")
	_check(field._phys.size()==26 and field._mm_nodes.size()<42,"bounded bodies and sectors")
	var consistent := _valid(field)
	var times: Array[int] = []
	var peak := 0
	for i in 180:
		var t := float(i)*TAU/180.
		var eye := Vector3(cos(t)*2600.,235.*sin(t*3.),sin(t)*2600.-1500.)
		var mark := Time.get_ticks_usec()
		field._select(eye,535.+389.*sin(t)*sin(t))
		times.append(Time.get_ticks_usec()-mark)
		peak = maxi(peak,field._selected.size())
		if i%12==0: consistent = consistent and _valid(field)
	_check(consistent and peak>0,"sector to detail transfers")
	var first: Dictionary = field._rocks[0]
	field._select(first.pos+Vector3.BACK*(first.scale+.9),1040.)
	_check(field._selected.get(0)==(3 if q==0 else 4),"close surface promoted")
	field._select(Vector3(0,50000,0),590.)
	_check(field._selected.is_empty() and _valid(field),"all slots returned after departure")
	_check(hash(field._rocks)==signature,"deterministic positions and rotations")
	field.commit()
	_check(_valid(field),"repeat commit")
	times.sort()
	print("[ASTEROID_PROFILE] q=%d hash=%d count=%d batches=%d active_peak=%d select_us p50=%d p95=%d max=%d"
		% [q,signature,field._rocks.size(),field._mm_nodes.size(),peak,times[90],times[171],times[-1]])
	field.queue_free()

func _valid(field: AsteroidField) -> bool:
	var seen := PackedByteArray()
	seen.resize(field._rocks.size())
	var count := 0
	for i in field._sectors.size():
		var batch := field._sectors[i]
		var n := batch.mesh.visible_instance_count
		if batch.node.visible!=(n>0): return false
		for slot in n:
			var id := batch.ids[slot]
			if seen[id]!=0 or field._sector_id[id]!=i or field._slot[id]!=slot: return false
			seen[id] = 1
			count += 1
	for tier in field._detail.size():
		var batch := field._detail[tier]
		var n := batch.mesh.visible_instance_count
		if n>FIELD.CAPACITY[field._quality][tier] or batch.ids.size()!=n: return false
		for id in batch.ids:
			if seen[id]!=0 or field._slot[id]!=-1 or field._selected[id]!=tier+1: return false
			seen[id] = 1
			count += 1
	return count==seen.size()

func _test_collision() -> void:
	var field := AsteroidField.new()
	add_child(field)
	var player := Node3D.new()
	add_child(player)
	field.player = player
	var p := Vector3(7,11,-39)
	field._rocks.append({"pos":p,"scale":12.,"variant":2,"rot":Basis.IDENTITY,"cd":Color(.1,.6,.4,.7)})
	field.commit()
	field._physics_process(.51)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var query := PhysicsRayQueryParameters3D.create(p+Vector3.BACK*29.,p,2)
	var space := get_world_3d().direct_space_state
	var first := space.intersect_ray(query)
	var body := field._phys[0]
	_check(first.get("collider")==body and body.rock_index==0,"pooled proxy receives a ray")
	_check(absf((first.get("position",Vector3.ZERO) as Vector3).distance_to(p)-12.*.92)<.02,
			"existing collision radius")
	field._select(p+Vector3.BACK*13.,830.)
	var next := space.intersect_ray(query)
	_check(next.get("position")==first.get("position") and field._selected.has(0),
			"detail changes leave the collider stationary")
	player.position = Vector3(0,0,1800)
	field._physics_process(.51)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(body.rock_index==-1 and space.intersect_ray(query).is_empty(),"release distant colliders")
	field.queue_free()
	player.queue_free()
	await get_tree().process_frame

func _measure(index: int) -> void:
	var samples: Array[int] = []
	var mark := Time.get_ticks_usec()
	for i in 120:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		samples.append(now-mark)
		mark = now
	samples.sort()
	print("[ASTEROID_FRAME] view=%d q=%d size=%s scale=%.2f wall_ms p50=%.3f p95=%.3f draws=%d primitives=%d"
		% [index,Game.settings.preset,get_viewport().size,get_viewport().scaling_3d_scale,
		samples[60]*.001,samples[114]*.001,Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])

func _capture(path: String, bench: bool) -> void:
	var env := SpaceEnv.new()
	add_child(env)
	env.build(MissionDefs.get_mission("instant_action").env)
	var cam := Camera3D.new()
	cam.fov = 49.
	cam.far = 60000.
	add_child(cam)
	cam.make_current()
	var field := AsteroidField.new()
	add_child(field)
	field.populate_cluster(Vector3(0,0,-290),89.,134,63)
	for i in 4:
		var cd := Color([.34,.9,.42,.65][i],.65,.21,[.95,.28,.59,.78][i])
		field._rocks.append({"pos":Vector3((i-1.5)*22.,0.,-73.),"scale":10.,"variant":i,
				"rot":Basis(Vector3.UP,i*.71),"cd":cd})
	field.commit()
	if not path.is_empty(): DirAccess.make_dir_recursive_absolute(path)
	for index in 3:
		if index==2:
			field._rocks.clear()
			field.populate_belt(Vector3(0,0,-1500),2600.,650.,1400,7)
			field.populate_cluster(Vector3(1800,300,-3400),1200.,300,8)
			field.commit()
		cam.position = Vector3(-33.,1.,-61.9) if index==1 else Vector3.ZERO
		cam.look_at(Vector3(-34.2,1.3,-73.) if index==1 else Vector3(0.,0.,-73.))
		field._refresh = .0
		field._process(.1)
		for frame in 24: await get_tree().process_frame
		if bench: await _measure(index)
		if path.is_empty(): continue
		await RenderingServer.frame_post_draw
		var shot := get_viewport().get_texture().get_image()
		var result := shot.save_png(path.path_join("asteroid-%d.png" % index))
		_check(result==OK,"save runtime view")
	field.queue_free()
	cam.queue_free()
	env.queue_free()
	await get_tree().process_frame
