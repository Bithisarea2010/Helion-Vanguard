extends SceneTree
## Original repeating caustics and foam. Bake offline with
## godot --headless --path . --script res://tools/OceanFoamBake.gd -- --defaults
const SIDE := 512
const PATH := "res://assets/textures/explore/breakers.res"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game := root.get_node("Game")
	game.set("_hermetic",true)
	await process_frame
	var field := PackedByteArray()
	field.resize(SIDE*SIDE*4)
	var rng := RandomNumberGenerator.new()
	rng.seed = 187403
	for channel in 2:
		_focus(field,channel,rng)
	_cells(field,2,27,rng)
	_cells(field,3,83,rng)
	var image := Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_RGBA8,field)
	image.generate_mipmaps()
	var status := ResourceSaver.save(image,PATH,ResourceSaver.FLAG_COMPRESS)
	print("[FOAM] ",image.get_size()," ",error_string(status))
	game.call("prepare_shutdown")
	await create_timer(.4).timeout
	quit(0 if status==OK else 1)

# Splat four parallel rays per texel through a periodic superposition of
# travelling waves. Their refracted horizontal displacement is proportional
# to the slope in the small-angle limit. Convergent rays form bright folds.
func _focus(field: PackedByteArray, channel: int, rng: RandomNumberGenerator) -> void:
	const RAYS := SIDE*2
	var energy := PackedFloat32Array()
	energy.resize(SIDE*SIDE)
	var displacements := PackedVector2Array()
	displacements.resize(RAYS*RAYS)
	for i in 25:
		var k := Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(3.,25.)
		k = k.round()
		var turn := rng.randf()*TAU
		var strength := k.normalized() * rng.randf_range(13.,29.)/k.length()
		var cycles := PackedVector2Array()
		cycles.resize(RAYS)
		for p in RAYS:
			cycles[p] = strength*sin(p*TAU/RAYS+turn)
		var dy := int(k.y)
		var dx := int(k.x)
		for y in RAYS:
			var tick := y*dy
			var start := y*RAYS
			for x in RAYS:
				displacements[start+x] += cycles[tick&(RAYS-1)]
				tick += dx
	for y in RAYS:
		for x in RAYS:
			var p := Vector2(x,y)*.5 + displacements[y*RAYS+x]
			var a := p.floor()
			var f := p-a
			var i := int(a.x)&(SIDE-1)
			var j := int(a.y)&(SIDE-1)
			var r := (i+1)&(SIDE-1)
			var b := (j+1)&(SIDE-1)
			energy[j*SIDE+i] += (1.-f.x)*(1.-f.y)
			energy[j*SIDE+r] += f.x*(1.-f.y)
			energy[b*SIDE+i] += (1.-f.x)*f.y
			energy[b*SIDE+r] += f.x*f.y
	for i in energy.size():
		field[4*i+channel] = clampi(roundi(255.*sqrt(energy[i]/24.)),0,255)

# Periodic bubble boundaries at two physical scales. All cells wrap to their
# corresponding neighbours, including across the corners of the tile.
func _cells(field: PackedByteArray, channel: int, cells: int, rng: RandomNumberGenerator) -> void:
	var points := PackedVector2Array()
	points.resize(cells*cells)
	for i in points.size():
		points[i] = Vector2(rng.randf(),rng.randf())
	for y in SIDE:
		for x in SIDE:
			var p := Vector2(x,y)*(float(cells)/SIDE)
			var cell := Vector2i(p.floor())
			var near := 100.
			var second := 100.
			for j in range(cell.y-1,cell.y+2):
				for i in range(cell.x-1,cell.x+2):
					var seed_point := points[posmod(j,cells)*cells+posmod(i,cells)] + Vector2(i,j)
					var d := p.distance_squared_to(seed_point)
					if d<near:
						second = near
						near = d
					else: second = minf(second,d)
			var wall := 1.-smoothstep(.0,.32,sqrt(second)-sqrt(near))
			field[4*(y*SIDE+x)+channel] = clampi(roundi(255.*wall),0,255)
