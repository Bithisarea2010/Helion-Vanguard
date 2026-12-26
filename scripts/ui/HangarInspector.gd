class_name HangarInspector
extends Control
## Keyboard, pointer, stick and shoulder buttons operate the same turntable.
signal inspecting(enabled: bool)
const VIEW_NAMES := ["Airframe","Canopy","Drive","Hardpoints","Stern"]
const SURVEY_NAMES := ["Airframe","Canopy","Drive","Landing gear","Airlock"]
var bay: BerthShowroom
var _panel: Control
var _name: Label
var _serial: Label
var _summary: Label
var _toolbar: HBoxContainer
var _buttons: Array[Button] = []
var _back: Button
var _details: Control
var _expand: Button
var _selected := 0
var _survey := false
var _id := ""
var _dragging := false
var _pad := -1
var _focus_owner: WeakRef
var expanded := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var foot := PanelContainer.new()
	add_child(foot)
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_top = -155.
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_theme_stylebox_override("panel",Styles.panel(Color("020911d7"),0,Color.TRANSPARENT))
	_details = foot
	var column := VBoxContainer.new()
	column.name = "CameraSelector"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation",14)
	foot.add_child(column)
	_toolbar = HBoxContainer.new()
	_toolbar.alignment = BoxContainer.ALIGNMENT_CENTER
	_toolbar.add_theme_constant_override("separation",10)
	_toolbar.size_flags_vertical = Control.SIZE_SHRINK_END
	for i in 5:
		var b := Styles.button("",20,FlightTitle.ICE)
		b.custom_minimum_size = Vector2(225,62)
		b.pressed.connect(go.bind(i))
		b.focus_entered.connect(_focus.bind(i))
		_toolbar.add_child(b)
		_buttons.append(b)
	var guide := Styles.label("Drag or right stick to orbit       Wheel or  −  /  +  to zoom       1 – 5 or shoulder buttons to switch cameras",23,FlightTitle.MUTED)
	guide.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	guide.name = "OrbitGuide"
	column.add_child(guide)
	column.add_child(_toolbar)
	_panel = VBoxContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_panel.anchor_left = .043
	_panel.anchor_top = .062
	_panel.add_theme_constant_override("separation",6)
	_serial = Styles.label("M E R I D I A N     /     1 4",20,FlightTitle.ACCENT,true)
	_panel.add_child(_serial)
	_name = Styles.label("",36,FlightTitle.PAPER,true)
	_panel.add_child(_name)
	_summary = Styles.label("",24,FlightTitle.PAPER)
	_panel.add_child(_summary)
	for label in [_serial,_name,_summary]:
		label.add_theme_constant_override("outline_size",6)
		label.add_theme_color_override("font_outline_color",Color("03111bc8"))
	_back = Styles.button("‹   LOADOUT",21)
	_back.name = "ReturnToLoadout"
	_back.pressed.connect(close)
	add_child(_back)
	_back.anchor_left = .957
	_back.anchor_right = .957
	_back.anchor_top = .062
	_back.anchor_bottom = .062
	_back.offset_left = -281
	_back.offset_bottom = 62
	_expand = Styles.button("INSPECT   /   V",22,FlightTitle.ACCENT)
	_expand.name = "Inspect"
	_expand.pressed.connect(open)
	add_child(_expand)
	_expand.anchor_left = .043
	_expand.anchor_top = .864
	_expand.anchor_bottom = .864
	_expand.anchor_right = .043
	_expand.offset_bottom = 67
	_expand.offset_right = 302

func bind(subject: BerthShowroom, id: String, survey: bool) -> void:
	bay = subject
	_id = id
	_survey = survey
	for i in _buttons.size():
		_buttons[i].text = "%d   %s"%[i+1,(SURVEY_NAMES if survey else VIEW_NAMES)[i]]
	_name.text = ShipDB.SHIPS[id].label
	_summary.text = "Planetary survey   /   Pressurized" if survey else ShipDB.SHIPS[id].role
	close()

func _mode(enabled: bool) -> void:
	expanded = enabled
	_dragging = false
	_details.visible = enabled
	_back.visible = enabled
	_expand.visible = not enabled
	_summary.visible = not enabled
	inspecting.emit(enabled)

func open() -> void:
	if expanded: return
	_focus_owner = weakref(get_viewport().gui_get_focus_owner())
	_mode(true)
	go(0)

func close() -> void:
	var was_expanded := expanded
	_mode(false)
	bay.select(BerthShowroom.View.SILHOUETTE,false)
	if was_expanded:
		var prev := _focus_owner.get_ref() as Control if _focus_owner else null
		if is_instance_valid(prev) and prev.is_visible_in_tree(): prev.grab_focus()
		else: _expand.grab_focus()

func go(index: int) -> void:
	_selected = posmod(index,5)
	bay.select(_selected,true)
	for j in _buttons.size():
		var b := _buttons[j]
		for state in ["normal","focus","hover"]:
			var theme := Styles.panel(Color("18222e"),2,FlightTitle.ACCENT if _selected==j else Color("344859"))
			theme.set_border_width_all(2 if _selected==j else 1)
			if state!="normal": theme.bg_color = Color("263c45")
			b.add_theme_stylebox_override(state,theme)
		b.add_theme_color_override("font_color",FlightTitle.ACCENT if _selected==j else FlightTitle.PAPER)
	_buttons[_selected].grab_focus()

func _focus(index: int) -> void:
	if expanded and _selected!=index: go(index)

func handle(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion: _pad = event.device
	if expanded and (event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel")):
		close()
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		var code: Key = event.keycode if event.keycode!=0 else event.physical_keycode
		if code==KEY_V:
			if expanded: close()
			else: open()
			return true
		if expanded and code>=KEY_1 and code<=KEY_5:
			go(code-KEY_1)
			return true
		if code in [KEY_EQUAL,KEY_PLUS,KEY_MINUS,KEY_KP_ADD,KEY_KP_SUBTRACT]:
			bay.orbit(Vector2.ZERO,.13 if code in [KEY_MINUS,KEY_KP_SUBTRACT] else -.13)
			return true
	if event is InputEventJoypadButton and event.pressed:
		_pad = event.device
		match event.button_index:
			JOY_BUTTON_Y:
				if expanded: close()
				else: open()
				return true
			JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER:
				if expanded:
					go(_selected+(1 if event.button_index==JOY_BUTTON_RIGHT_SHOULDER else -1))
					return true
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
			return true
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			bay.orbit(Vector2.ZERO,(-.104 if event.button_index==MOUSE_BUTTON_WHEEL_UP else .104)*event.factor)
			return true
	if event is InputEventMouseMotion and _dragging:
		_dragging = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		if _dragging: bay.orbit(event.relative*Vector2(.007,.005))
		return _dragging
	return false

func _process(dt: float) -> void:
	if not is_instance_valid(bay): return
	var axes := Vector2.ZERO
	if _pad>=0 and Input.get_connected_joypads().has(_pad):
		axes = Vector2(Input.get_joy_axis(_pad,JOY_AXIS_RIGHT_X),Input.get_joy_axis(_pad,JOY_AXIS_RIGHT_Y))
		if axes.length()<.22: axes = Vector2.ZERO
	if expanded:
		axes.x += float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A))
		axes.y += float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W))
	if axes!=Vector2.ZERO: bay.orbit(axes*Vector2(1.59,1.08)*dt)
