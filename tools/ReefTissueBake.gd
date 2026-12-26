extends SceneTree
## Original repeating brain coral field. Offline only.
## godot --headless --path . --script res://tools/ReefTissueBake.gd -- --defaults
const SIDE := 128
const MASK := SIDE-1
const SCALE := 4
const SIZE := SIDE*SCALE
const PATH := "res://assets/textures/explore/coral_tissue.res"
const FEED := .035
const KILL := .059
const STEPS := 2304

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	var game := root.get_node("Game")
	game.set("_hermetic",true)
	await process_frame
	var start := Time.get_ticks_msec()
	var v := _growth()
	var image := _tissue(v)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview="):
			var test := PackedByteArray()
			test.resize(SIZE*SIZE)
			var pixels := image.get_data()
			for i in test.size():
				test[i] = clampi(roundi(.84*pixels[i*4]+.269*pixels[i*4+1]-.247*pixels[i*4+2]+.16*pixels[i*4+3]),0,255)
			Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_L8,test).save_png(arg.get_slice("=",1))
	image.generate_mipmaps()
	var status := ResourceSaver.save(image,PATH,ResourceSaver.FLAG_COMPRESS)
	print("[REEF] ",image.get_size()," ",error_string(status)," ",Time.get_ticks_msec()-start," ms")
	game.call("prepare_shutdown")
	await create_timer(.4).timeout
	quit(0 if status==OK else 1)

# Periodic Gray-Scott reaction and diffusion. Two species grow into
# meandering ridges on a torus, so UV seams can cross any part of a head.
func _growth() -> PackedFloat32Array:
	const COUNT := SIDE*SIDE
	var rng := RandomNumberGenerator.new()
	rng.seed = 733810
	var u := PackedFloat32Array()
	var v := PackedFloat32Array()
	u.resize(COUNT)
	v.resize(COUNT)
	u.fill(1.)
	for colony in 64:
		var cx := rng.randi_range(0,MASK)
		var cy := rng.randi_range(0,MASK)
		for y in range(-4,5):
			for x in range(-4,5):
				if x*x+y*y > 18: continue
				var p := ((cy+y)&MASK)*SIDE + ((cx+x)&MASK)
				u[p] = rng.randf_range(.375,.52)
				v[p] = rng.randf_range(.236,.326)
	var a := u.duplicate()
	var b := v.duplicate()
	for generation in STEPS:
		for y in SIDE:
			var row := y*SIDE
			var prev := ((y-1)&MASK)*SIDE
			var next := ((y+1)&MASK)*SIDE
			for x in SIDE:
				var p := row+x
				var left := row+((x-1)&MASK)
				var right := row+((x+1)&MASK)
				var x0 := u[p]
				var x1 := v[p]
				var du := u[left]+u[right]+u[prev+x]+u[next+x]-4.*x0
				var dv := v[left]+v[right]+v[prev+x]+v[next+x]-4.*x1
				var reaction := x0*x1*x1
				a[p] = x0+.16*du-reaction+FEED*(1.-x0)
				b[p] = x1+.08*dv+reaction-(FEED+KILL)*x1
		var swap := a
		a = u
		u = swap
		swap = b
		b = v
		v = swap
	return v

func _row(v: PackedFloat32Array,x: int, y: int, t: float, mask: int) -> float:
	var index := (y&mask)*SIDE
	return cubic_interpolate(v[index+(x&mask)],v[index+((x+1)&mask)],
		v[index+((x-1)&mask)],v[index+((x+2)&mask)],t)

func _sample(v: PackedFloat32Array,x: float, y: float, mask := MASK) -> float:
	var i := floori(x)
	var j := floori(y)
	return cubic_interpolate(_row(v,i,j,x-i,mask),_row(v,i,j+1,x-i,mask),
		_row(v,i,j-1,x-i,mask),_row(v,i,j+2,x-i,mask),y-j)

func _grain(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	values.resize(SIDE*SIDE)
	for i in values.size(): values[i] = rng.randf()
	return values

# R is the colony's skeleton. G follows the narrow, radiating septa.
# B masks each polyp's oral disc. A is the common seamless grain of living
# tissue and the finer chalk scattering within the limestone substrate.
func _tissue(v: PackedFloat32Array) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99347
	var noise := _grain(rng)
	var scatter := _grain(rng)
	var field := PackedByteArray()
	field.resize(SIZE*SIZE*4)
	for y in SIZE:
		for x in SIZE:
			var u := float(x)/SCALE
			var w := float(y)/SCALE
			var pigment := _sample(noise,u,w)
			var grain := _sample(scatter,u*.25,w*.25,31)
			var fleck := .299*pigment+.291*grain+.236*_sample(noise,u*.0625,w*.0625,7)+.174*rng.randf()
			var h := _sample(v,u,w)
			var grad := Vector2(_sample(v,u+.31,w)-_sample(v,u-.31,w),
				_sample(v,u,w+.31)-_sample(v,u,w-.31))
			var axis := grad.normalized().abs()
			var lateral := Vector2(-axis.y,axis.x)
			var bend := (pigment-.47)*1.13
			var stripes := Vector2(cos(u*TAU+bend),cos(w*TAU-bend))
			var ribs := .5+.5*stripes.dot(lateral*lateral)
			var rim := .32*smoothstep(.04,.299,h)+.68*smoothstep(.087,.281,h)
			var pleats := pow(maxf(.0,ribs),1.72)*smoothstep(.021,.162,h)
			var cells := Vector2(u,w)*.375+Vector2(.25*(pigment-.5),.26*(grain-.5))
			var centre := cells.floor()
			var r := .5
			for i in 2:
				for j in 2:
					var node := centre+Vector2(i,j)
					var k := posmod(int(node.y),48)*SIDE+posmod(int(node.x),48)
					var jitter := Vector2(noise[k]-.5,scatter[k]-.5)*.371
					r = minf(r,cells.distance_to(node+jitter))
			var mouth := (1.-smoothstep(.071,.23,r))*(1.-smoothstep(.074,.21,h))
			var k := (y*SIZE+x)*4
			field[k] = clampi(roundi(255.*(.051+.848*rim+.042*pleats+.059*grain-.059*mouth)),0,255)
			field[k+1] = roundi(255.*pleats)
			field[k+2] = roundi(255.*mouth)
			field[k+3] = clampi(roundi(255.*fleck),0,255)
	return Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_RGBA8,field)
