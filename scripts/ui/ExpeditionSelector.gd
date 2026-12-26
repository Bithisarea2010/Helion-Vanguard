class_name ExpeditionSelector
extends VBoxContainer
## Build an actual journey request. All options have a simulation effect.
signal preview(id: String)
signal orders_selected
var orders: Button
var switch: Button
const ENTRIES := [
	["Elysian","Temperate fjords","Find the lost relay among the conifers."],
	["Vesper","Iron desert","Explore the salt flats below the iron mesas."],
	["Selene","Lunar highlands","Land at a crater rim in the silence of vacuum."]]
const MOMENTS := [.035,.145,.25,.41,.476,.74]
const PREVIEWS := "res://assets/ui/destinations/"
var options := {"ship":"vanguard","destination":0,"cinematics":0,"weather":1,"time_of_day":.035,"autodescent":false}
var choices: Array[Button] = []
var weather: OptionButton
var ship_choice: OptionButton
var light: OptionButton
var cinematics: OptionButton
var study: OptionButton
var title: Label
var conditions: Label
var status: Label
var launch: Button
var descent: Button
var _journal: ExplorationJournal
var _tint := Color("ffbf76")
var _idle := Color("29495b")

func _ready() -> void:
	_journal = ExplorationJournal.new(not Game._hermetic)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation",12)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation",16)
	add_child(heading)
	title = Styles.label("Flight plan",41,Color.WHITE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	switch = preload("res://scripts/ui/EnemySwitch.gd").new()
	heading.add_child(switch)
	orders = Styles.button("Operations",21,Color("ffbf76"))
	orders.name = "Operations"
	orders.pressed.connect(func(): orders_selected.emit())
	heading.add_child(orders)
	Game.enemies_changed.connect(_rules)
	_rules(Game.settings.enemies)
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation",12)
	add_child(strip)
	var select := ButtonGroup.new()
	for i in ENTRIES.size():
		var b := Button.new()
		b.name = ENTRIES[i][0]
		b.toggle_mode = true
		b.button_group = select
		b.custom_minimum_size = Vector2(214,165)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.tooltip_text = ENTRIES[i][2]
		b.accessibility_name = ENTRIES[i][0]
		for mode in ["normal","hover","focus","pressed","hover_pressed"]:
			var skin := Styles.panel(Color("091724"),3,_idle if mode=="normal" else (Styles.CYAN if mode=="focus" else _tint))
			skin.set_border_width_all(3 if mode!="normal" else 1)
			b.add_theme_stylebox_override(mode,skin)
		b.pressed.connect(choose.bind(i))
		strip.add_child(b)
		var filename := PREVIEWS+ExploreWorld.WORLDS[i].id+".jpg"
		if ResourceLoader.exists(filename):
			var image := TextureRect.new()
			b.add_child(image)
			image.set_anchors_preset(Control.PRESET_FULL_RECT)
			image.offset_left = 6.
			image.offset_top = 6.
			image.offset_right = -6.
			image.offset_bottom = -53.
			image.texture = load(filename)
			image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var text := Styles.label(ENTRIES[i][0].to_upper(),21,Color.WHITE,true)
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(text)
		text.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		text.offset_left = 4.
		text.offset_right = -4.
		text.offset_top = -53.
		text.offset_bottom = -4.
		choices.append(b)
	conditions = Styles.label("",22,Styles.CYAN)
	status = Styles.label("",23,Color("d0dae2"))
	add_child(conditions)
	add_child(status)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",24)
	grid.add_theme_constant_override("v_separation",15)
	add_child(grid)
	var ids := ShipDB.SHIPS.keys()
	options.ship = Game.save.selected_ship
	var fleet := []
	for id in ids:
		fleet.append(ShipDB.SHIPS[id].label+"    /    "+ShipDB.SHIPS[id].role)
	ship_choice = _picker(grid,"Spacecraft",fleet,ids.find(options.ship))
	ship_choice.item_selected.connect(func(i: int):
		options.ship = ids[i]
		preview.emit(options.ship))
	study = _picker(grid,"Field study",["Survey relay","Linnet Cove    /    Dive"],0)
	study.item_selected.connect(func(i: int):
		options.cove = i==1
		_description())
	light = _picker(grid,"Local time",["Sunrise","Morning","Midday","Afternoon","Sunset","Night"],0)
	light.item_selected.connect(func(i: int): options.time_of_day = MOMENTS[i])
	weather = _picker(grid,"Weather",WeatherSystem.NAMES,1)
	weather.item_selected.connect(func(i: int): options.weather = i)
	cinematics = _picker(grid,"Camera",["Full cinematics","Short introductions","Gameplay only"],0)
	cinematics.item_selected.connect(func(i: int): options.cinematics = i)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(spacer)
	var hint := Styles.label("Fly freely, take a combat assignment or follow the survey to the surface.",21,Color("adc4d4"))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",16)
	add_child(row)
	launch = Styles.button("ENTER ORBIT",22,Styles.CYAN)
	launch.pressed.connect(_fly.bind(false))
	descent = Styles.button("BEGIN DESCENT",22,_tint)
	descent.pressed.connect(_fly.bind(true))
	for b in [launch,descent]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 63
		row.add_child(b)
	var primary := Styles.panel(Color("ffc383"),3,Color("ffd19d"))
	descent.add_theme_stylebox_override("normal",primary)
	descent.add_theme_color_override("font_color",Color("10202e"))
	choose(0)
	choices[0].grab_focus.call_deferred()

func _picker(grid: GridContainer,caption: String,items: Array,selected: int) -> OptionButton:
	var label := Styles.label(caption,23,Color("bfd2e3"))
	label.custom_minimum_size.x = 244
	grid.add_child(label)
	var menu := OptionButton.new()
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.custom_minimum_size.y = 52
	menu.accessibility_name = caption
	menu.add_theme_font_override("font",Styles.body_font())
	menu.add_theme_font_size_override("font_size",24)
	menu.get_popup().add_theme_font_override("font",Styles.body_font())
	menu.get_popup().add_theme_font_size_override("font_size",23)
	menu.add_theme_stylebox_override("normal",Styles.panel(Color("112532"),2,Color("294854")))
	menu.add_theme_stylebox_override("hover",Styles.panel(Color("1d3d52"),2,Color("5eb3d1")))
	for item in items: menu.add_item(item)
	menu.selected = selected
	grid.add_child(menu)
	return menu

func choose(i: int) -> void:
	choices[i].button_pressed = true
	options.destination = i
	var body := ExploreWorld.WORLDS[i]
	var summary := "Vacuum" if body.is_moon else ("%.1f km atmosphere" % (body.atmosphere_height*.001))
	conditions.text = "%s     /     %.2f m/s²     /     %s" % [ENTRIES[i][1],body.surface_gravity,summary]
	study.disabled = i!=0
	if i!=0: study.select(0)
	options.cove = i==0 and study.selected==1
	_description()
	weather.disabled = body.is_moon
	weather.text = "Airless" if body.is_moon else WeatherSystem.NAMES[options.weather]

func _description() -> void:
	var current: int = options.destination
	if options.cove:
		status.text = "Recover Echo-7 at 12 m and photograph the animals."
		if _journal.data.missions.has("elysian/linnet"): status.text = "Cove study complete   /   Revisit the reef."
	else:
		status.text = ENTRIES[current][2]
		if _journal.data.missions.has(ExploreWorld.WORLDS[current].id+"_survey"): status.text = "Survey complete   /   Return for free flight and photography."

func _rules(active: bool) -> void:
	orders.disabled = not active
	orders.tooltip_text = "Choose one of ten combat operations" if active else "Enable enemies for combat operations"
	orders.modulate = Color.WHITE if active else Color(.6,.68,.77,.76)

func restore(plan: Dictionary) -> void:
	if plan.is_empty(): return
	options.merge(plan,true)
	ship_choice.select(ShipDB.SHIPS.keys().find(options.ship))
	cinematics.select(options.cinematics)
	light.select(MOMENTS.find(options.time_of_day))
	weather.select(options.weather)
	study.select(1 if options.get("cove",false) else 0)
	choose(options.destination)
	choices[options.destination].grab_focus.call_deferred()
	preview.emit(options.ship)

func _fly(auto: bool) -> void:
	if SceneFlow._busy: return
	options.autodescent = auto
	launch.disabled = true
	descent.disabled = true
	Game.start_explore(options.duplicate(true))
