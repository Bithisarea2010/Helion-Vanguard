class_name PortTelemetry
extends Control
## Surface of the arrival gate's pressure-rated downlink display.
const RES := Vector2i(992,448)
const TEXT := Color("e4f6ff")
const BLUE := Color("7edafa")
const CYAN := Color("6cf5d2")
const GOLD := Color("ffbf64")
const LINE := Color("29516a")
var time := 0.
var index := 0
var stations := {}
var names: PackedStringArray = []
var link_time := 0.
var altitude := 0.
var distance := 0.
var vehicle := ""

func _text(at: Vector2, value: String, height: int, color: Color, heading := false) -> void:
	var font := Styles.title_font() if heading else Styles.body_font()
	draw_string(font,at,value,HORIZONTAL_ALIGNMENT_LEFT,-1.,height,color)

func _draw() -> void:
	if names.is_empty(): return
	var online := stations.has(names[index].to_lower())
	var state := CYAN if online else GOLD
	var center := Vector2(214,251)
	draw_rect(Rect2(Vector2.ZERO,RES),Color("04101b"))
	draw_rect(Rect2(0,0,992,64),Color("123047"))
	for i in 3:
		var l := Vector2(28+17*i,46)
		draw_line(l,l+Vector2(12.,-28.),BLUE if i else state,7.,true)
	_text(Vector2(102,44),"MERIDIAN",33,TEXT,true)
	_text(Vector2(600,42),"ORBITAL SCIENCES   /   0"+str(index+1),23,BLUE,true)
	# Three elliptical orbits and their distinct reference oscillations.
	for i in 11:
		var r := 62.+i*12.
		draw_line(Vector2(34.,118.+i*26.),Vector2(391.,118.+i*26.),Color(LINE,.22),1.)
		draw_line(Vector2(78.+i*27.,101.),Vector2(78.+i*27.,389.),Color(LINE,.22),1.)
		draw_arc(center,r,0.,TAU,92,Color(LINE,.12),1.,true)
	draw_circle(center,34.,Color("19394f"),true,-1.,true)
	draw_arc(center,34.,-.61*PI,.44*PI,42,BLUE,4.,true)
	draw_circle(center,4.,TEXT,true,-1.,true)
	for i in 3:
		var r := 63.+i*35.
		var speed := .262/sqrt(1.+i)
		var a := time*speed+2.172*i
		var point := center+Vector2.from_angle(a)*r
		var tint := CYAN if stations.has(names[i].to_lower()) else LINE.lightened(.42)
		if i==index: tint = state
		draw_arc(center,r,0.,TAU,98,LINE,2.,true)
		draw_arc(center,r,a-1.42,a,59,tint,3.,true)
		draw_circle(point,8. if i==index else 5.,tint,true,-1.,true)
		if i==index:
			draw_arc(point,15.+sin(time*2.),0.,TAU,36,tint,2.,true)
			draw_dashed_line(point,center,tint,2.,6.,true,true)
	if link_time>0.:
		var sweep := fposmod(time*.9,1.)
		draw_arc(center,15.+sweep*157.,0.,TAU,90,Color(CYAN,1.-sweep),2.,true)
	draw_line(Vector2(416.,91.),Vector2(416.,420.),LINE,2.)
	_text(Vector2(454,125),names[index],36,TEXT,true)
	_text(Vector2(455,165),"%0.2f KM   /   PAD 14   /   %s"%[altitude*.001,vehicle],25,BLUE)
	_text(Vector2(454,243),"Link established" if online else "Telemetry relay",53,state)
	var hint := "Survey synchronized" if link_time>0. else ("Observatory online" if online else ("Press "+Game.action_hint("exp_scan")+" to link" if distance<=3.9 else "Waiting for crew"))
	_text(Vector2(455,292),hint,31,TEXT)
	for i in 3:
		var linked := stations.has(names[i].to_lower())
		var tint := CYAN if linked else (GOLD if i==index else LINE)
		draw_rect(Rect2(455.+165.*i,344.,145.,6.),tint)
		_text(Vector2(455.+165.*i,391.),names[i],20,tint if linked or i==index else BLUE,true)
