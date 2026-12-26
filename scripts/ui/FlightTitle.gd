class_name FlightTitle
extends Control
## Keyboard, pointer and controller share the same visible selection.
signal chosen(index: int)
enum Page { FLY, ENEMIES, HANGAR, LOG, SETTINGS, CREDITS, EXIT }
const ENTRIES := ["Fly","Enemies","Hangar","Flight log","Settings","Credits","Quit"]
const DESCRIPTIONS := [
	"Patrol, take orders or land on a planet.",
	"Turn hostile patrols and combat orders on or off.",
	"Inspect the fleet and configure your loadout.",
	"Review your surveys, combat record and photographs.",
	"Adjust graphics, audio and flight controls.",
	"View production and licence information.",
	"Return to the desktop."
]
const ACCENT := Color("ffbf76")
const ICE := Color("91dff6")
const PAPER := Color("f6fafb")
const MUTED := Color("b4c8db")
var buttons: Array[Button] = []
var help: Label
var song: Button
var current := 0
var _stack: VBoxContainer
var _active := true
var _plate: Label
var _standard: StyleBoxFlat
var _focus: StyleBoxFlat
var _focus_top := -1.
var _pointer := 0.


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stack = VBoxContainer.new()
	add_child(_stack)
	_stack.anchor_left = .064
	_stack.anchor_top = .104
	_stack.anchor_right = .396
	_stack.add_theme_constant_override("separation",1)
	_stack.add_child(VanguardMark.new())
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(0,37)
	_stack.add_child(pad)
	_standard = StyleBoxFlat.new()
	_standard.bg_color = Color.TRANSPARENT
	_standard.content_margin_left = 37
	_standard.content_margin_right = 15
	_focus = _standard.duplicate()
	_focus.bg_color = Color.TRANSPARENT
	for i in ENTRIES.size():
		var b := Button.new()
		b.name = ENTRIES[i]
		b.text = ENTRIES[i]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(485,61)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.add_theme_font_override("font",Styles.body_font())
		b.add_theme_font_size_override("font_size",35)
		b.add_theme_color_override("font_color",MUTED)
		for state in ["hover","pressed","focus"]:
			b.add_theme_color_override("font_"+state+"_color",PAPER)
			b.add_theme_stylebox_override(state,_focus)
		b.add_theme_stylebox_override("normal",_standard)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.pressed.connect(_invoke.bind(i))
		b.focus_entered.connect(_select.bind(i))
		b.mouse_entered.connect(_hover.bind(i))
		_stack.add_child(b)
		buttons.append(b)
	var tail := Control.new()
	tail.custom_minimum_size.y = 29
	_stack.add_child(tail)
	help = Styles.label(DESCRIPTIONS[0],25,MUTED)
	_stack.add_child(help)
	song = Button.new()
	song.name = "Soundtrack"
	song.flat = true
	song.add_theme_font_override("font",Styles.body_font())
	song.add_theme_font_size_override("font_size",24)
	song.add_theme_color_override("font_color",MUTED)
	song.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	song.pressed.connect(_soundtrack)
	song.anchor_left = .061
	song.anchor_top = .905
	add_child(song)
	_soundtrack(false)
	_plate = Styles.label("",23,PAPER,true)
	_plate.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_plate.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_plate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_plate.anchor_right = .94
	_plate.anchor_bottom = .931
	_plate.anchor_left = .60
	_plate.anchor_top = .86
	_plate.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	add_child(_plate)
	Game.enemies_changed.connect(_reflect_rules)
	_reflect_rules(Game.settings.enemies)
	resume.call_deferred()

func _reflect_rules(active: bool) -> void:
	var toggle := buttons[Page.ENEMIES]
	toggle.toggle_mode = true
	toggle.set_pressed_no_signal(active)
	toggle.text = "Enemies      " + ("On" if active else "Off")
	toggle.add_theme_color_override("font_pressed_color",ACCENT)
	toggle.add_theme_color_override("font_hover_pressed_color",PAPER)
	toggle.add_theme_stylebox_override("hover_pressed",_focus)
	toggle.add_theme_stylebox_override("pressed",_standard)

func preview_name(value: String) -> void:
	_plate.text = value.to_upper()

func _soundtrack(change := true) -> void:
	if change: AudioMgr.set_music_enabled(not AudioMgr.music_enabled())
	song.text = "Music   "+("On" if AudioMgr.music_enabled() else "Off")

func _select(i: int) -> void:
	current = i
	_pointer = .0
	queue_redraw()
	if help: help.text = DESCRIPTIONS[i]

func _hover(i: int) -> void:
	if not _active or get_tree().get_first_node_in_group("settings_panel"): return
	if current!=i: AudioMgr.play_ui("ui_hover",-17)
	buttons[i].grab_focus()

func _invoke(i: int) -> void:
	if not _active: return
	current = i
	AudioMgr.play_ui("ui_click",-6)
	chosen.emit(i)

func resume() -> void:
	_active = true
	_stack.visible = true
	song.visible = true
	_plate.visible = true
	_soundtrack(false)
	buttons[current].grab_focus.call_deferred()
	queue_redraw()

func fold() -> void:
	_active = false
	_stack.visible = false
	song.visible = false
	_plate.visible = false
	queue_redraw()

func _process(dt: float) -> void:
	if not _active or buttons.is_empty(): return
	var button := buttons[current]
	var aim := button.global_position.y-global_position.y
	var old := _focus_top
	var ease := 1. if Game.settings.reduced_motion or _focus_top<0. else 1.-exp(-dt*26.)
	_focus_top = lerpf(_focus_top,aim,ease)
	if _pointer<1. or absf(old-_focus_top)>.02:
		_pointer = minf(1.,_pointer+5.1*dt)
		queue_redraw()

func _highlight() -> void:
	if _focus_top<=.5 or buttons.is_empty(): return
	var h := buttons[current].size.y
	var at := Vector2(size.x*.064,_focus_top)
	var w := 466.
	var hot := Color("24415ee9")
	var end := Color("102b3400")
	draw_polygon(PackedVector2Array([at,at+Vector2(w,0),at+Vector2(w,h),at+Vector2(0,h)]),
		PackedColorArray([hot,end,end,Color("132d42ee")]))
	var center := at+Vector2(0,h*.5)
	var extension := (h-.5)*.5*lerpf(.72,1.,_pointer)
	draw_line(center-Vector2(0,extension),center+Vector2(0,extension),ACCENT,4.,true)
	var tip := center+Vector2(15.,0)
	draw_colored_polygon(PackedVector2Array([tip+Vector2(-2,-6),tip+Vector2(5,0),tip+Vector2(-2,6)]),ACCENT)
	for dy in [0.,h]:
		draw_line(at+Vector2(4,dy),at+Vector2(w*.59,dy),Color(ICE,.15),1.,true)

func _draw() -> void:
	var w := size.x
	var h := size.y
	var shadow := Color("020913")
	var x := 0.
	for point in [[.26,.94,.71],[.53,.71,.18],[.8,.18,0.]]:
		var end: float = point[0]*w
		var a := Color(shadow,point[1] if _active else point[1]*.23)
		var b := Color(shadow,point[2] if _active else point[2]*.23)
		draw_polygon(PackedVector2Array([Vector2(x,0),Vector2(end,0),Vector2(end,h),Vector2(x,h)]),PackedColorArray([a,b,b,a]))
		x = end
	var dark := Color(shadow,.91)
	var clear := Color(shadow,0.)
	draw_polygon(PackedVector2Array([Vector2(0,.64*h),Vector2(w,.64*h),Vector2(w,h),Vector2(0,h)]),
		PackedColorArray([clear,clear,dark,dark]))
	if not _active: return
	_highlight()
	draw_line(Vector2(w*.064,h*.883),Vector2(w*.275,h*.883),Color(ICE,.27),1.5)
	draw_line(Vector2(w*.064,h*.883),Vector2(w*.094,h*.883),ACCENT,2.)
	draw_string(Styles.body_font(),Vector2(w*.159,h*.934),"v"+Game.VERSION, HORIZONTAL_ALIGNMENT_LEFT,-1.,21,MUTED)
	draw_string(Styles.title_font(),Vector2(w*.60,h*.881),"DRAG TO ROTATE",HORIZONTAL_ALIGNMENT_RIGHT,w*.34,18,ICE)
