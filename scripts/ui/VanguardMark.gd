class_name VanguardMark
extends Control
## Shipyard insignia and title lettering, drawn at the output resolution.
## Glyph modules use a shared 68 × 64 plate and ten-unit terminal cuts.
const V := [[0,0,15,0,34,48,53,0,68,0,41,64,27,64]]
const A := [[0,64,28,0,41,0,68,64,53,64,34,16,15,64],
	[24,44,55,44,58,55,19,55]]
const N := [[0,64,0,0,14,0,51,43,51,0,64,0,64,64,50,64,13,21,13,64]]
const G := [[64,13,18,13,13,18,13,46,18,51,51,51,51,39,33,39,38,27,64,27,64,64,12,64,0,52,0,12,12,0,64,0]]
const U := [[0,0,13,0,13,46,18,51,46,51,51,46,51,0,64,0,64,52,52,64,12,64,0,52]]
const R := [[0,64,0,0,54,0,64,10,64,32,55,41,46,41,67,64,49,64,29,41,18,41,23,29,48,29,51,26,51,16,48,13,13,13,13,64]]
const D := [[0,64,0,0,51,0,64,13,64,51,51,64,18,64,23,51,46,51,51,46,51,18,46,13,13,13,13,64]]
const WORD := [V,A,N,G,U,A,R,D]
const START := [0,56,131,204,277,348,423,497]
const SNOW := Color("fbffff")
const SILVER := Color("afd0dd")
const HONEY := Color("ffc47a")

func _init() -> void:
	custom_minimum_size = Vector2(618,217)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	accessibility_name = "Helion Vanguard   /   Planetfall"

func _shape(points: Array, inset: Vector2, width: float, ink: Color, lower: Color) -> void:
	var vertices := PackedVector2Array()
	var colors := PackedColorArray()
	for i in range(0,points.size(),2):
		var y := float(points[i+1])
		vertices.append(inset+Vector2(float(points[i])+.107*(64.-y),y)*width)
		colors.append(ink.lerp(lower,maxf(0.,(y-12.)/52.)))
	draw_polygon(vertices,colors)
	vertices.append(vertices[0])
	draw_polyline(vertices,Color(ink,.55),.91,true)

func _tracked(text: String, origin: Vector2, height: int, step: float, ink: Color) -> void:
	var font := Styles.title_font()
	var x := origin.x
	for ch in text:
		draw_string(font,Vector2(x,origin.y),ch,HORIZONTAL_ALIGNMENT_CENTER,step,height,ink)
		x += step

func _draw() -> void:
	# Two swept wings with the narrow keystone used on the tail fins.
	var origin := Vector2(2,0)
	_shape([0,47,24,0,24,18,17,33],origin,.95,HONEY,Color("d98b46"))
	_shape([49,47,26,0,26,18,33,33],origin,.95,SNOW,SILVER)
	_shape([21,31,25,24,29,31,25,48],origin,.95,Color("96e9fe"),SILVER)
	_tracked("HELION",Vector2(70,38),36,44.,SNOW)
	for i in WORD.size():
		var at := Vector2(START[i]*1.066,70.)
		for path in WORD[i]: _shape(path,at,1.066,SNOW,SILVER)
	_tracked("PLANETFALL",Vector2(-1,197),22,27.,HONEY)
	var x := 291
	draw_line(Vector2(x,188),Vector2(x+83,188),Color(HONEY,.66),2.)
	draw_line(Vector2(x+83,188),Vector2(598,188),Color(SILVER,.27),1.2)
