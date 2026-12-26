extends Node3D
## Cinematic main menu: 3D hangar backdrop + mission select / hangar / settings / credits.

var env: SpaceEnv
var display_ship: Node3D = null
var cam: Camera3D
var ui: CanvasLayer
var content: Control          # right-side swap area
var _t := 0.0
var _sel_mission := "instant_action"
var _initializing := true
var title: FlightTitle
var planner: ExpeditionSelector
var _plan := {}
var _active_model := ""
var _survey_display := false
var _survey_hangar := false
var _dragging := false
var _yaw := 0.
var _angle := .0
var _section := ""
var _settings: SettingsPanel
var bay: BerthShowroom
var inspector: HangarInspector
var flight_log: FlightLog
var _studio_lamps: Array[OmniLight3D] = []

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SceneFlow.report(0.08, "FLIGHT-DECK HANDSHAKE", "Authenticating Helion command channel")
	await get_tree().process_frame
	# A static menu gains nothing above 60 fps. Capping only this scene cuts GPU
	# and CPU power on 120/144/165 Hz displays; Battle restores the user's cap.
	var user_cap := int(Game.settings.fps_limit)
	Engine.max_fps = mini(user_cap if user_cap > 0 else 60, 60)
	SceneFlow.report(0.20, "STELLAR CARTOGRAPHY", "Reconstructing the Helion flight corridor")
	env = SpaceEnv.new()
	add_child(env)
	env.build({
		"neb_a": Color(.06,.126,.21),"neb_b": Color(.018,.087,.12),"neb_c": Color(.29,.089,.025),
		"neb_i":.56,"ambient":Color(.38,.47,.59),
		"sun_dir":Vector3(-.76,-.77,-.32),"sun_color":Color(1.,.876,.704),
		"planets":[{"pos":Vector3(6650,-13000,-19200),"radius":12450.,
			"col_a":Color(.179,.329,.464),"col_b":Color(.038,.097,.18),
			"col_c":Color(.59,.78,.85),"atmo":Color(.353,.719,1.),
			"tilt":-25.,"rings":true,"ring_color":Color(.81,.758,.633),
			"ring_inner":1.21,"ring_outer":1.89,"band_freq":8.6,"meridian":.047,"spin":.00089,
			"clouds":.43,"atmo_strength":.68,"exposure":.87}],
		"deep_sky":[{"dir":Vector3(.32,.08,-.95),"angular_deg":9.,"res":1024,
			"inclination":68.,"position_angle":20.,"winding":2.4,"brightness":.44,"gain":.65}]
	})
	await _present()
	SceneFlow.report(0.38, "DEEP-SPACE ARRAY", "Resolving high-energy navigation beacons")
	var field := AsteroidField.new()
	add_child(field)
	await get_tree().process_frame
	SceneFlow.report(0.52, "ASTEROID GRID", "Plotting safe flight-deck approach vectors")
	field.populate_cluster(Vector3(-240,88,-1000),124.,32,77)
	field.populate_belt(Vector3(0,-516,-1800),920.,420.,198,78)
	field.commit()
	await get_tree().process_frame
	SceneFlow.report(0.66, "OPTICAL LINK", "Calibrating cinematic tracking array")
	cam = Camera3D.new()
	cam.fov = 46.
	cam.far = 60000.0
	add_child(cam)
	cam.position = Vector3(0,7.8,28.5)
	cam.look_at(Vector3.ZERO)
	# hangar key light so the display ship reads clearly
	var key := OmniLight3D.new()
	key.light_energy = 4.1
	key.light_specular = .45
	key.omni_range = 60.0
	key.light_color = Color(1.0, 0.92, 0.8)
	add_child(key)
	key.position = Vector3(4.5,10,14)
	var rim := OmniLight3D.new()
	rim.light_energy = 4.85
	rim.light_specular = .55
	rim.omni_range = 50.0
	rim.light_color = Color(0.45, 0.7, 1.0)
	add_child(rim)
	rim.position = Vector3(-6,8,-9)
	_studio_lamps.assign([key,rim])
	SceneFlow.report(0.78, "VANGUARD FRAME", "Loading selected hull and hangar materials")
	_show_ship(Game.save.selected_ship,true)
	await get_tree().process_frame
	ui = CanvasLayer.new()
	add_child(ui)
	SceneFlow.report(0.88, "TACTICAL INTERFACE", "Bringing flight-deck controls online")
	_build_ui()
	Game.settings_changed.connect(_on_settings_changed)
	AudioMgr.ensure_background_music(1.5,"menu")
	# SpaceEnv's sky and named-galaxy bakes are frame-driven. Keep the corridor
	# visible while those first render passes settle instead of revealing a sky
	# that visibly pops into existence behind the menu.
	for i in 4:
		await _present()
		SceneFlow.report(0.91 + float(i) * 0.02, "DEEP-SPACE ARRAY",
			"Stabilising navigation layer %d / 4" % (i + 1))
	await SceneFlow.finish()
	_initializing = false

func _present() -> void:
	if DisplayServer.get_name()=="headless": await get_tree().process_frame
	else: await RenderingServer.frame_post_draw

func _on_settings_changed() -> void:
	if env:
		env.apply_preset()

func _process(delta: float) -> void:
	if _initializing or not cam or not display_ship: return
	if is_instance_valid(bay):
		bay.tick(delta)
		return
	if not bool(Game.settings.get("reduced_motion",false)): _t += delta
	var home := not content.visible
	var aspect := get_viewport().get_visible_rect().size.aspect()
	var offset := 6.63 if home else -12.98
	var distance := 28.5 if home else 37.9
	var easing := 1. if Game.settings.reduced_motion else 1.-exp(-5.*delta)
	cam.position = cam.position.lerp(Vector3(sin(_t*.061)*1.24,7.8,distance),easing)
	cam.look_at(Vector3(0,0,0))
	_angle = lerp_angle(_angle,_yaw,easing)
	var drift := .139*sin(_t*.21) if home else .064*sin(_t*.16)
	display_ship.rotation = Vector3(.055+sin(_t*.21)*.023,_angle+drift,.091+.031*sin(_t*.22))
	display_ship.position = display_ship.position.lerp(Vector3(offset*aspect/1.77778,.45+sin(_t*.52)*.20,0.),easing)

func _show_ship(id: String, survey := false, repaint := false) -> void:
	if not repaint and display_ship and id==_active_model and survey==_survey_display: return
	var old_pos := Vector3(6.63,.45,0.)
	if display_ship:
		old_pos = display_ship.position
		display_ship.queue_free()
	_active_model = id
	_survey_display = survey
	var sdef: Dictionary = ShipDB.SHIPS[id]
	display_ship = Node3D.new()
	add_child(display_ship)
	display_ship.position = old_pos
	_angle = 2.48
	_yaw = _angle
	display_ship.rotation = Vector3(.055,_angle,.091)
	if survey:
		var airframe := ExploreShip.new()
		display_ship.add_child(airframe)
		airframe.setup(id,true)
		airframe.collision_layer = 0
		airframe.collision_mask = 0
		airframe.add_child(BoardingLock.new())
	else:
		var inst := (load(sdef.model) as PackedScene).instantiate()
		display_ship.add_child(inst)
		var lo: Dictionary = Game.loadout_for(id)
		var bounds := HullMaterial.apply(inst,{"authored":bool(sdef.get("authored",false)),
			"paint":lo.paint,"glow":lo.glow,"plate_scale":.78,"panel_detail":.115,"seam_depth":.05,"wear":.30,"grime":.18,
			"bolts":.7,"stripe":lo.glow,"stripe_amount":.55,"rim":Color(.34,.48,.85),"rim_strength":.8})
		CombatCrew.seat(inst,id)
		inst.position = -bounds.get_center()
		var scale_factor := clampf(21./maxf(bounds.size.z,bounds.size.x),.5,2.1)
		display_ship.scale = Vector3.ONE*scale_factor
	if is_instance_valid(bay):
		bay.mount(display_ship,cam,id,survey,repaint)
	if title: title.preview_name(sdef.label+("   /   Planetfall" if survey else ""))

func _build_ui() -> void:
	title = FlightTitle.new()
	ui.add_child(title)
	title.chosen.connect(_choose)
	title.preview_name(ShipDB.SHIPS[_active_model].label+("   /   Planetfall" if _survey_display else ""))
	content = PanelContainer.new()
	content.name = "Dispatch"
	ui.add_child(content)
	content.anchor_left = .477
	content.anchor_right = .955
	content.anchor_top = .06
	content.anchor_bottom = .94
	var surface := Styles.panel(Color(.014,.042,.062,.957),4,Color(.31,.56,.67,.33))
	surface.set_content_margin_all(38.)
	content.add_theme_stylebox_override("panel",surface)
	content.visible = false

func _choose(i: int) -> void:
	match i:
		FlightTitle.Page.FLY: _show_explore()
		FlightTitle.Page.ENEMIES: Game.set_enemies(not Game.settings.enemies)
		FlightTitle.Page.HANGAR: _show_hangar()
		FlightTitle.Page.LOG: _show_log()
		FlightTitle.Page.SETTINGS: _show_settings()
		FlightTitle.Page.CREDITS: _show_credits()
		FlightTitle.Page.EXIT: _quit()

func _show_log(library: ExplorationJournal = null) -> void:
	if is_instance_valid(flight_log): return
	title.fold()
	flight_log = FlightLog.new()
	ui.add_child(flight_log)
	flight_log.setup(library if library else ExplorationJournal.new(not Game._hermetic))
	flight_log.closed.connect(func():
		flight_log.queue_free()
		flight_log = null
		title.resume()
	)

func _hangar_light(active: bool) -> void:
	for lamp in _studio_lamps: lamp.visible = not active
	env.sun_light.visible = not active
	var environment := env.world_env.environment
	environment.ambient_light_sky_contribution = .16 if active else .7
	environment.ambient_light_energy = .84 if active else .75
	environment.glow_intensity = (.079 if active else .62)*float(Game.preset().glow_quality)
	environment.glow_hdr_threshold = 2.85 if active else 1.35

func _leave_bay() -> void:
	if not is_instance_valid(bay): return
	_hangar_light(false)
	bay.queue_free()
	bay = null
	inspector.queue_free()
	inspector = null
	cam.fov = 46.
	cam.near = .05
	cam.position = Vector3(0,7.8,28.5)
	cam.look_at(Vector3.ZERO)
	_active_model = ""

func _home() -> void:
	_leave_bay()
	content.visible = false
	_section = ""
	_dragging = false
	title.resume()
	_show_ship(Game.save.selected_ship,true)
	_yaw = 2.48

func _unhandled_input(event: InputEvent) -> void:
	if _initializing or is_instance_valid(_settings) or is_instance_valid(flight_log) or SceneFlow._busy: return
	if is_instance_valid(inspector) and inspector.handle(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
		if content.visible:
			if _section=="briefing": _show_missions()
			elif _section=="missions": _show_explore()
			else: _home()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
	if event is InputEventMouseMotion and _dragging:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): _yaw += event.relative.x*.006
		else: _dragging = false

func _clear_content(section := "") -> VBoxContainer:
	if section!="hangar": _leave_bay()
	_section = section
	if not title: return null
	title.fold()
	for c in content.get_children():
		content.remove_child(c)
		c.queue_free()
	content.visible = true
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation",10 if section=="hangar" else 13)
	content.add_child(vb)
	var back := Styles.button("‹   OPERATIONS" if section=="briefing" else ("‹   FLIGHT PLAN" if section=="missions" else "‹   FLIGHT DECK"),20)
	back.name = "Back"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(_show_missions if section=="briefing" else (_show_explore if section=="missions" else _home))
	vb.add_child(back)
	back.grab_focus.call_deferred()
	return vb

# ------------------------------------------------------------------ missions
func _show_missions() -> void:
	var vb := _clear_content("missions")
	_show_ship(_plan.get("ship",Game.save.selected_ship))
	var header := HBoxContainer.new()
	vb.add_child(header)
	var label := Styles.label("Operations",40)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)
	var logbook := Styles.label("%d / %d flown"%[Game.save.missions_done.size(),MissionDefs.ORDER.size()],23,FlightTitle.ICE)
	logbook.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(logbook)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.follow_focus = true
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",7)
	sc.add_child(list)
	for i in MissionDefs.ORDER.size():
		var id: String = MissionDefs.ORDER[i]
		var m: Dictionary = MissionDefs.get_mission(id)
		var b := Styles.button("",20,FlightTitle.ICE)
		b.name = id
		b.custom_minimum_size.y = 61.
		b.tooltip_text = m.desc
		b.accessibility_name = "%s. %s. %s"%[m.title,m.mode,m.desc]
		b.pressed.connect(_show_briefing.bind(id))
		list.add_child(b)
		var hb := HBoxContainer.new()
		hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hb.offset_left = 22.
		hb.offset_right = -22.
		hb.add_theme_constant_override("separation",21)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(hb)
		var index := Styles.label("%02d"%(i+1),19,FlightTitle.ACCENT,true)
		index.custom_minimum_size.x = 45
		hb.add_child(index)
		var nameplate := Styles.label(m.title,22,FlightTitle.PAPER,true)
		nameplate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(nameplate)
		var done: bool = Game.save.missions_done.has(id)
		var subtitle: String = "%s   /   %d pts"%[m.mode,Game.save.missions_done[id].score] if done else m.mode
		hb.add_child(Styles.label(subtitle,22,Color("96f7d8") if done else FlightTitle.MUTED))
		for element: Label in hb.get_children():
			element.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			element.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if id == _sel_mission: b.grab_focus.call_deferred()

func _show_explore() -> void:
	var vb := _clear_content("explore")
	_show_ship(Game.save.selected_ship,true)
	planner = ExpeditionSelector.new()
	planner.preview.connect(func(id: String): _show_ship(id,true))
	planner.orders_selected.connect(func():
		_plan = planner.options.duplicate(true)
		_show_missions())
	vb.add_child(planner)
	planner.restore(_plan)
	_plan.clear()

func _show_briefing(id: String) -> void:
	_sel_mission = id
	var m: Dictionary = MissionDefs.get_mission(id)
	var vb := _clear_content("briefing")
	vb.add_child(Styles.label(m.title,35,FlightTitle.PAPER,true))
	vb.add_child(Styles.label(m.mode.to_upper()+"    /    MISSION BRIEF",19,FlightTitle.ACCENT,true))
	var chart := BriefingChart.new()
	chart.setup(m)
	vb.add_child(chart)
	var desc := Styles.label(m.desc,28,Color.WHITE)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)
	for line in m.briefing:
		var l := Styles.label(line,24,Color("b8ccda"))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(l)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sp)
	vb.add_child(HSeparator.new())
	var selected: String = _plan.get("ship",Game.save.selected_ship)
	var craft: Dictionary = ShipDB.SHIPS[selected]
	var lo: Dictionary = Game.loadout_for(selected)
	var ship_line := Styles.label("%s    /    %s difficulty"%[craft.label,["Easy","Normal","Hard"][Game.settings.difficulty]],24,FlightTitle.ICE)
	vb.add_child(ship_line)
	var ordnance := Styles.label("%s    ·    %s    ·    %s"%[ShipDB.WEAPONS[lo.primary].label,
		ShipDB.WEAPONS[lo.primary2].label,ShipDB.MISSILES[lo.missile].label],21,FlightTitle.MUTED)
	ordnance.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(ordnance)
	var launch := Styles.button("LAUNCH",25,FlightTitle.ACCENT)
	launch.custom_minimum_size.y = 60
	launch.pressed.connect(func(): Game.dispatch(id,_plan))
	vb.add_child(launch)
	launch.grab_focus.call_deferred()

func _show_hangar() -> void:
	var vb := _clear_content("hangar")
	var first := not is_instance_valid(bay)
	if first:
		bay = BerthShowroom.new()
		add_child(bay)
		inspector = HangarInspector.new()
		ui.add_child(inspector)
		inspector.inspecting.connect(func(enabled: bool): content.visible = not enabled)
		_hangar_light(true)
		_active_model = ""
	_show_ship(Game.save.selected_ship,_survey_hangar)
	inspector.bind(bay,Game.save.selected_ship,_survey_hangar)
	var header := HBoxContainer.new()
	vb.add_child(header)
	var label := Styles.label("Hangar",40)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)
	var alternate := Styles.button("VIEW FIGHTER" if _survey_hangar else "VIEW SURVEY SHIP",18,FlightTitle.ICE)
	alternate.name = "Variant"
	alternate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	alternate.pressed.connect(func():
		_survey_hangar = not _survey_hangar
		_show_hangar.call_deferred())
	header.add_child(alternate)
	var choices := GridContainer.new()
	choices.columns = 4
	choices.add_theme_constant_override("h_separation",8)
	choices.add_theme_constant_override("v_separation",8)
	vb.add_child(choices)
	for id in ShipDB.SHIPS:
		var spec: Dictionary = ShipDB.SHIPS[id]
		var chosen: bool = id==Game.save.selected_ship
		var b := Styles.button(id.capitalize(),21,FlightTitle.ICE)
		b.name = id
		b.tooltip_text = spec.label+"   /   "+spec.role
		b.accessibility_name = spec.label
		b.custom_minimum_size.y = 50.
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = not id in Game.save.unlocked_ships
		if chosen:
			b.add_theme_color_override("font_color",FlightTitle.ACCENT)
			b.add_theme_color_override("font_focus_color",FlightTitle.ACCENT)
			b.add_theme_stylebox_override("normal",Styles.panel(Color("2f2c24"),4,FlightTitle.ACCENT))
			b.grab_focus.call_deferred()
		b.pressed.connect(_equip.bind(id))
		choices.add_child(b)
	var sdef: Dictionary = ShipDB.SHIPS[Game.save.selected_ship]
	var lo: Dictionary = Game.loadout_for(Game.save.selected_ship)
	vb.add_child(Styles.label(sdef.label+("   /   Survey" if _survey_hangar else "   /   "+sdef.role),25,FlightTitle.ACCENT,true))
	var copy := Styles.label("Pressurized cabin and surface gear. Paint and engine color carry over from the fighter." if _survey_hangar else sdef.desc,23,Color("bdd0de"))
	copy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(copy)
	var stats := HangarStats.new()
	stats.setup(sdef)
	vb.add_child(stats)
	vb.add_child(HSeparator.new())
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",24)
	grid.add_theme_constant_override("v_separation",11)
	vb.add_child(grid)
	var types := ["Primary group A","Primary group B","Missiles","Hull paint","Engine color"]
	var controls: Array[Control] = [
		_weapon_select("primary",lo.primary),_weapon_select("primary2",lo.primary2),_missile_select(lo.missile),
		_swatch_row("paint",[Color(.85,.36,.045),Color(.8,.15,.1),Color(.2,.5,.55),Color(.55,.6,.65),
			Color(.15,.25,.5),Color(.75,.65,.2),Color(.25,.25,.28),Color(.55,.2,.5)]),
		_swatch_row("glow",[Color(.25,.65,1.),Color(.55,.35,1.),Color(1.,.45,.15),Color(.3,1.,.6),Color(1.,.25,.3)])]
	for i in types.size():
		var text := Styles.label(types[i],23,Color("c4d6e4"))
		text.custom_minimum_size.x = 222.
		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		grid.add_child(text)
		var control := controls[i]
		control.accessibility_name = types[i]
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if control is OptionButton: _style_picker(control)
		grid.add_child(control)
	var note := Styles.label("Drag to orbit.   V or Y to inspect.   Changes save automatically.",21,FlightTitle.MUTED)
	vb.add_child(note)

func _equip(id: String) -> void:
	Game.save.selected_ship = id
	Game.mark_save_dirty()
	Game.save_game()
	_show_hangar.call_deferred()

func _style_picker(control: OptionButton) -> void:
	control.custom_minimum_size.y = 50.
	control.add_theme_font_override("font",Styles.body_font())
	control.add_theme_font_size_override("font_size",23)
	control.get_popup().add_theme_font_override("font",Styles.body_font())
	control.get_popup().add_theme_font_size_override("font_size",22)
	var style := Styles.panel(Color("112532"),3,Color("294854"))
	style.content_margin_top = 6.
	style.content_margin_bottom = 6.
	control.add_theme_stylebox_override("normal",style)
	var focus := style.duplicate() as StyleBoxFlat
	focus.bg_color = Color("1d3d52")
	focus.border_color = Color("65b9d8")
	control.add_theme_stylebox_override("hover",focus)
	control.add_theme_stylebox_override("focus",focus)

func _weapon_select(slot: String, current: String) -> OptionButton:
	var ob := OptionButton.new()
	var ids := ShipDB.primary_ids()
	for i in ids.size():
		var w: Dictionary = ShipDB.WEAPONS[ids[i]]
		ob.add_item(w.label, i)
		ob.set_item_tooltip(i, w.desc)
		if ids[i] == current:
			ob.selected = i
	ob.item_selected.connect(func(i):
		var lo := Game.loadout_for(Game.save.selected_ship)
		lo[slot] = ids[i]
		Game.set_loadout(Game.save.selected_ship, lo))
	return ob

func _missile_select(current: String) -> OptionButton:
	var ob := OptionButton.new()
	var ids := ShipDB.missile_ids()
	for i in ids.size():
		var m: Dictionary = ShipDB.MISSILES[ids[i]]
		ob.add_item(m.label, i)
		ob.set_item_tooltip(i, m.desc)
		if ids[i] == current:
			ob.selected = i
	ob.item_selected.connect(func(i):
		var lo := Game.loadout_for(Game.save.selected_ship)
		lo.missile = ids[i]
		Game.set_loadout(Game.save.selected_ship, lo))
	return ob

func _swatch_row(slot: String, colors: Array) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.name = slot.capitalize()
	hb.add_theme_constant_override("separation",11)
	var selected: Color = Game.loadout_for(Game.save.selected_ship)[slot]
	var factory: Color = ShipDB.SHIPS[Game.save.selected_ship][slot]
	if not factory in colors: colors.push_front(factory)
	var group := ButtonGroup.new()
	for c: Color in colors:
		var b := Button.new()
		b.custom_minimum_size = Vector2(49,39)
		b.toggle_mode = true
		b.button_group = group
		b.tooltip_text = "Factory" if c==factory else "#"+c.to_html(false).to_upper()
		b.accessibility_name = slot.capitalize()+"   "+b.tooltip_text
		b.button_pressed = selected.is_equal_approx(c)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for style in ["normal","hover","pressed","hover_pressed","focus"]:
			var theme := StyleBoxFlat.new()
			theme.bg_color = Color(0,0,0,0) if style=="focus" else c
			theme.set_corner_radius_all(4)
			theme.set_border_width_all(3 if "pressed" in style else (2 if style!="normal" else 1))
			theme.border_color = Color.WHITE if "pressed" in style else (Color(1,1,1,.28) if style=="normal" else FlightTitle.ICE)
			b.add_theme_stylebox_override(style,theme)
		b.pressed.connect(func():
			var lo := Game.loadout_for(Game.save.selected_ship)
			lo[slot] = c
			Game.set_loadout(Game.save.selected_ship,lo)
			var yaw := _yaw
			var angle := _angle
			_show_ship(Game.save.selected_ship,_survey_hangar,true)
			_yaw = yaw
			_angle = angle
			AudioMgr.play_ui("ui_click"))
		hb.add_child(b)
	return hb

# ------------------------------------------------------------------ settings & credits
func _show_settings() -> void:
	if is_instance_valid(_settings): return
	_settings = SettingsPanel.new()
	ui.add_child(_settings)
	_settings.closed.connect(func():
		_settings.queue_free()
		title.resume())

func _show_credits() -> void:
	var vb := _clear_content("credits")
	vb.add_child(Styles.label("Credits and licences",40,Color.WHITE))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sc)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(tv)
	var credits := """HELION VANGUARD  v%s
An original spaceflight and planetary exploration game.

— PRODUCTION —
Helion Vanguard   /   Original Games\nGame design, programming, art and synthesized sound

— TECHNOLOGY —
Godot Engine 4 — MIT licence (godotengine.org)
Ships, stations & cockpit modelled procedurally in Blender

— THIRD-PARTY ASSETS —
Poly Haven   /   CC0 materials\nAerial Rocks 02, Metal Plate 02, Cliff Side, Leafy Grass, Forest Ground 04
Orbitron typeface — Matt McInerney — SIL Open Font Licence 1.1
Exo 2 typeface — Natanael Gama — SIL Open Font Licence 1.1

The expedition soundscape and the two flight themes were\ncreated for Helion Vanguard.\n\nFull credits and licences are in LICENSES.md.
""" % Game.VERSION
	var l := Styles.label(credits, 22)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tv.add_child(l)

func _quit() -> void:
	Game.save_settings()
	Game.save_game()
	Game.prepare_shutdown()
	get_tree().quit()
