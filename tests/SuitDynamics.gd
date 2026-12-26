extends Node
## Measure surface flotation, neutral trim, maximum descent and reserve ascent.
var passed := 0
var failed := 0

func check(ok: bool, label: String) -> void:
	if ok: passed += 1
	else:
		failed += 1
		push_error("[SUIT] "+label)

func _ready() -> void:
	Game._hermetic = true
	var v := 0.
	for i in 200:
		var next := SuitBuoyancy.displaced(.01*i)
		check(next>=v and next<=1.,"monotone displaced volume at %d cm"%i)
		v=next
	check(v==1. and SuitBuoyancy.displaced(-.1)==0.,"volume bounded")
	for rate in [30,60,120]:
		for saline in [false,true]:
			trial(rate,saline)
	print("[SUIT] pass=%d fail=%d"%[passed,failed])
	await Game.finish_benchmark()
	get_tree().quit(0 if failed==0 else 1)

func trial(hz: int, saline: bool) -> void:
	var dt := 1./hz
	var g := 7.41 if saline else 9.81
	var up := Vector3(.43,.64,.22).normalized()
	var basis := PlanetDefinition.tangent_frame(up)
	var b := SuitBuoyancy.new()
	var z := -1.13
	var vel := -up*1.24
	var bed := -13.
	var afloat := 0.
	var descent := 0.
	var idle := 0.
	var shallow := 0.
	var max_pressure := 0.
	var min_bottom := 999.
	var reserve := false
	var peak := 0.
	for step in 33*hz:
		var t := float(step)/hz
		b.sample(dt,0.,z,bed,1.58,g,saline,6. if t>=19. else 85.)
		if not b.swimming: break
		var vertical := -1. if (t>=4. and t<6.) or (t>=12. and t<28.) else 0.
		vel = b.integrate(dt,vel,basis,Vector2(0,-1.) if t<4. else Vector2.ZERO,0.,vertical,false,g)
		peak = maxf(peak,vel.length())
		z += vel.dot(up)*dt
		min_bottom = minf(min_bottom,z-bed)
		if step==4*hz-1: afloat = -z
		if step==8*hz: descent = -z
		if step==12*hz-1: idle = -z
		if step==18*hz: shallow = -z
		if step>=19*hz: reserve = b.emergency
		max_pressure = maxf(max_pressure,b.pressure)
	var id := "Hz=%d saline=%s"%[hz,saline]
	print("[SUIT] "+id+" afloat=%.4f dive=%.3f hold=%.3f bed=%.3f final=%.3f max_kPa=%.2f"%[afloat,descent,idle,min_bottom,-z,max_pressure])
	check(afloat>1.17 and afloat<1.46,id+" floats with visor clear")
	check(descent>4.5 and descent<8.,id+" controlled dive")
	check(absf(idle-descent)<.02,id+" holds trim")
	check(shallow>12.5 and min_bottom>-.001,id+" does not pierce bed")
	check(max_pressure>80. and max_pressure<118.,id+" hydrostatic pressure")
	check(peak<3.82,id+" finite water speed")
	check(reserve and absf(afloat+z)<.05,id+" reserve surfaces against command")
	b.sample(dt,0.,-.75,-.75,1.58,g,saline,81.)
	check(b.in_water and not b.swimming,id+" boots reengage")
	b.sample(dt,-INF,0.,-.7,1.58,g,saline,81.)
	check(not b.in_water and b.pressure==0.,id+" dry pressure clear")
