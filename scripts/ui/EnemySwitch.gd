extends Button
## Single persisted preference. The pause menu and planner own independent views.
const HOT := Color("ffbf76")
const COOL := Color("90e4f3")

func _ready() -> void:
	name = "Enemies"
	toggle_mode = true
	custom_minimum_size = Vector2(225,53)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	accessibility_name = "Enemies"
	tooltip_text = "Switch patrols on or off. Your ship and flight plan stay in place."
	for state in ["normal","hover","focus","pressed","hover_pressed","hover_pressed_mirrored"]:
		var eye: bool = state in ["hover","focus","hover_pressed"]
		add_theme_stylebox_override(state,Styles.panel(Color("122734" if eye else "091925"),4,COOL if eye else Color("305267")))
	pressed.connect(func():
		Game.set_enemies(button_pressed)
		AudioMgr.play_ui("ui_click",-9))
	Game.enemies_changed.connect(_refresh)
	_refresh(Game.settings.enemies)

func _refresh(enabled: bool) -> void:
	set_pressed_no_signal(enabled)
	accessibility_description = "Threats active" if enabled else "Peaceful flight"
	queue_redraw()

func _draw() -> void:
	var y := size.y*.5
	var ink := HOT if button_pressed else COOL
	draw_string(Styles.body_font(),Vector2(16,y+8),"Enemies",HORIZONTAL_ALIGNMENT_LEFT,-1.,23,Color("eff6ff"))
	draw_string(Styles.body_font(),Vector2(size.x-119,y+7),"ON" if button_pressed else "OFF",HORIZONTAL_ALIGNMENT_RIGHT,48,19,ink)
	var a := Vector2(size.x-48,y)
	var b := Vector2(size.x-26,y)
	draw_line(a,b,Color(ink,.3),22.,true)
	draw_circle(a,11.,Color(ink,.3),true,-1.,true)
	draw_circle(b,11.,Color(ink,.3),true,-1.,true)
	draw_circle(b if button_pressed else a,8.5,ink,true,-1.,true)
