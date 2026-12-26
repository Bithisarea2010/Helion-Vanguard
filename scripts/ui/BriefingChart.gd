class_name BriefingChart
extends Control
## Top-down chart in mission coordinates. The illumination, scale, positions
## and body radii all come from the selected combat environment.
var planets: Array = []
var light := Vector3.ZERO
var step := 5000.
var _midpoint := Vector2.ZERO
var _span := Vector2.ZERO
const INK := Color("07131b")
const LINE := Color("183441")
const ANNO := Color("8baebb")
const ICE := Color("acecff")

func setup(mission: Dictionary) -> void:
	custom_minimum_size = Vector2(0,231)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var env: Dictionary = mission.get("env",{})
	planets = env.get("planets",[])
	light = env.get("sun_dir",Vector3(.4,.1,.75))
	light = -light.normalized()
	var bounds := Rect2(-6000.,-6000.,12000.,12000.)
	for planet in planets:
		var r := Vector2.ONE*float(planet.radius)
		var point := Vector2(planet.pos.x,planet.pos.z)
		bounds = bounds.expand(point-r).expand(point+r)
	_midpoint = bounds.get_center()
	_span = bounds.size
	accessibility_name = "Top-down insertion chart with %d celestial bodies" % planets.size()

func _draw() -> void:
	var scale_px := minf((size.y-46.)/_span.y,(size.x-244.)/_span.x)
	var origin := size*.5-_midpoint*scale_px
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	if scale_px < .003: step = 10000.
	else: step = 5000.
	var spacing := scale_px*step
	for i in range(-65,66):
		var x := origin.x+spacing*i
		var y := origin.y+spacing*i
		if x>0 and x<size.x: draw_line(Vector2(x,0),Vector2(x,size.y),Color(LINE,.48),1.)
		if y>0 and y<size.y: draw_line(Vector2(0,y),Vector2(size.x,y),Color(LINE,.48),1.)
	for i in range(1,9):
		draw_arc(origin,i*spacing,0.,TAU,104,Color(LINE,.84),1.,true)
	for body in planets:
		var here := origin+Vector2(body.pos.x,body.pos.z)*scale_px
		var r := maxf(4.,body.radius*scale_px)
		var tone: Color = body.get("col_a",ICE)
		var rim: Color = body.get("atmo",tone)
		draw_line(origin,here,Color(ICE,.38),1.6,true)
		draw_circle(here,r+4.,Color(rim,.12),true,-1.,true)
		draw_circle(here,r+1.,Color(rim,.48),true,-1.,true)
		draw_circle(here,r,Color("07141e"),true,-1.,true)
		# Project a hemisphere with the light vector used by the sortie.
		var dir := Vector2(light.x,light.z).angle()
		var inclination := clampf(light.y,-.89,.89)
		draw_set_transform(here,dir)
		for j in 55:
			var v := 1.-(j+.5)/27.5
			var x := r*sqrt(1.-v*v)
			var tint := tone.lightened(.19).lerp(rim,.46*absf(v))
			draw_line(Vector2(x*inclination,r*v),Vector2(x,r*v),Color(tint,.79),r/27.+.34)
		draw_set_transform(Vector2.ZERO)
		var side := 1. if here.x>size.x*.5 else -1.
		var label := "%.1f km" % (body.pos.length()*.001)
		var ax := here.x+side*(r+15.)
		var ay := clampf(here.y+7.,28.,size.y-19.)
		draw_string(Styles.body_font(),Vector2(ax-(90. if side<0. else 0.),ay),label,
			HORIZONTAL_ALIGNMENT_LEFT if side>0. else HORIZONTAL_ALIGNMENT_RIGHT,90,20,ANNO)
	for k in 4:
		var a := Vector2.from_angle(PI*.5*k)
		draw_line(origin+a*15.,origin+a*23.,Color(ICE,.72),2.,true)
	draw_colored_polygon(PackedVector2Array([origin+Vector2(0,-12),origin+Vector2(9,9),origin+Vector2(0,5),origin+Vector2(-9,9)]),Styles.ORANGE)
	draw_string(Styles.body_font(),Vector2(19.,34.),"Insertion",HORIZONTAL_ALIGNMENT_LEFT,-1.,22,ICE)
	draw_line(Vector2(20,size.y-32.),Vector2(20.+spacing,size.y-32.),ANNO,3.)
	draw_string(Styles.body_font(),Vector2(32.+spacing,size.y-25.),"%d km"%roundi(step*.001),HORIZONTAL_ALIGNMENT_LEFT,-1.,19,ANNO)
	draw_rect(Rect2(Vector2.ZERO,size),Color("284855"),false,2.)
