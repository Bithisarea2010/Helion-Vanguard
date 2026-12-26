class_name HangarStats
extends Control
## Compare the six ship ratings to the actual high point of each fleet column.
const METRICS := ["speed","hull","turn","shield","energy","missile_cap"]
const LABELS := ["Speed","Hull","Turn rate","Shields","Energy","Missiles"]
const UNITS := ["%d m/s","%d","%.2f rad/s","%d","%d","%d"]
var data: Dictionary
var high := PackedFloat32Array()

func setup(spec: Dictionary) -> void:
	custom_minimum_size.y = 119.
	data = spec
	high.resize(METRICS.size())
	for airframe in ShipDB.SHIPS.values():
		for i in METRICS.size():
			high[i] = maxf(high[i],airframe[METRICS[i]])
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var labels := PackedStringArray()
	for i in METRICS.size(): labels.append(LABELS[i]+" "+UNITS[i]%data[METRICS[i]])
	accessibility_name = ", ".join(labels)

func _draw() -> void:
	var w := size.x*.5-24.
	for i in METRICS.size():
		var a := Vector2((w+48.)*(i%2),38.*floorf(i*.5)+25.)
		var value: float = data[METRICS[i]]
		var fill := value/maxf(.001,high[i])
		var label: String = UNITS[i]%value
		draw_string(Styles.body_font(),a,LABELS[i],HORIZONTAL_ALIGNMENT_LEFT,w,22,Color("bdd4e0"))
		draw_string(Styles.body_font(),a,label,HORIZONTAL_ALIGNMENT_RIGHT,w,22,Color("f0f7ff"))
		var p := a+Vector2(0,7)
		draw_rect(Rect2(p,Vector2(w,4.)),Color("243848"))
		draw_rect(Rect2(p,Vector2(w*fill,4.)),Color("92d6e8") if fill<.999 else Color("ffc477"))
