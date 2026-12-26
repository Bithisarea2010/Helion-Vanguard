extends "res://tests/ExploreProbe.gd"
## Walk the title screen, verify focus, then launch Selene through the planner.
func start() -> void:
	reparent(Game)
	get_tree().create_timer(175.,true,false,true).timeout.connect(func(): check(false,"menu watchdog"); finish())
	Game.goto_menu()
	if not await wait_until(func():return is_instance_valid(get_tree().current_scene) and get_tree().current_scene.has_method("_show_explore") and not get_tree().current_scene._initializing,105.,"flight selection ready"):
		finish()
		return
	var menu: Variant = get_tree().current_scene
	await show_page("title")
	if "--audit" in OS.get_cmdline_user_args():
		await audit(menu)
	check(menu.title.buttons[0].has_focus(),"Fly is the initial focus")
	var rules := menu.title.buttons[FlightTitle.Page.ENEMIES] as Button
	check(Game.settings.enemies and rules.button_pressed,"armed flight by default")
	rules.pressed.emit()
	check(not Game.settings.enemies and not rules.button_pressed,"title can disable enemies")
	if "--title-only" in OS.get_cmdline_user_args(): finish(); return
	menu.title.buttons[FlightTitle.Page.LOG].pressed.emit()
	await show_page("log")
	var ledger: FlightLog = menu.flight_log
	var frame := get_viewport().get_visible_rect().grow(1.)
	check(ledger and ledger.back.has_focus() and frame.encloses(ledger.get_global_rect()) and frame.encloses(ledger.index.get_global_rect()),"empty flight log fits")
	check(not ledger.album and ledger.journal.data.photographs.is_empty(),"offline archive does not read pilot files")
	await key(KEY_ESCAPE)
	await _layout()
	check(not menu.flight_log and menu.title.buttons[FlightTitle.Page.LOG].has_focus(),"flight log returns to the selected button")
	menu.title.buttons[0].pressed.emit()
	await show_page("journey")
	check(menu._section=="explore" and menu.planner.choices[0].has_focus(),"first planet focused")
	var planner: ExpeditionSelector = menu.planner
	check(not planner.switch.button_pressed and planner.orders.disabled,"no hostile orders when peaceful")
	planner.switch.button_pressed = true
	planner.switch.pressed.emit()
	check(Game.settings.enemies and rules.button_pressed and not planner.orders.disabled,"one switch in both views")
	var bounds := get_viewport().get_visible_rect()
	check(bounds.encloses(menu.content.get_global_rect()) and bounds.encloses(planner.descent.get_global_rect()),"planner controls fit viewport")
	planner.study.select(1)
	planner.study.item_selected.emit(1)
	check(planner.options.cove and "Echo-7" in planner.status.text,"choose underwater fieldwork")
	planner.choices[2].pressed.emit()
	check(not planner.options.cove and planner.study.disabled,"Selene hides Elysian navigation")
	check(planner.weather.disabled and planner.options.destination==2,"no lunar precipitation")
	planner.choices[1].pressed.emit()
	check(not planner.weather.disabled and planner.options.destination==1,"weather restored on Vesper")
	planner.ship_choice.select(2)
	planner.ship_choice.item_selected.emit(2)
	check(menu._active_model==planner.options.ship and menu._survey_display and menu.display_ship.get_child(0).model.get_child_count()==2,"live alternate spacecraft preview")
	await show_page("vesper")
	await key(KEY_ESCAPE)
	check(not menu.content.visible and menu.title.buttons[0].has_focus(),"exit selector restores focus")
	menu.title.buttons[0].pressed.emit()
	planner = menu.planner
	await _layout()
	planner.choices[1].pressed.emit()
	planner.orders.pressed.emit()
	await show_page("operations")
	check(menu._section=="missions" and bounds.encloses(menu.content.get_global_rect()),"operations within the flight plan")
	menu._show_briefing(MissionDefs.ORDER[0])
	await show_page("briefing")
	await key(KEY_ESCAPE)
	check(menu._section=="missions","briefing returns to mission list")
	await key(KEY_ESCAPE)
	await _layout()
	check(menu._section=="explore" and menu.planner.options.destination==1,"back restores flight selection")
	check(menu.planner.choices[1].has_focus(),"keyboard returns to planned world")
	await key(KEY_ESCAPE)
	for section in ["hangar","settings","credits"]:
		var i := ["","missions","hangar","log","settings","credits"].find(section)
		menu.title.buttons[i].pressed.emit()
		await show_page(section)
		if section=="settings":
			check(is_instance_valid(menu._settings),"settings active")
		else:
			check(menu._section==section and menu.content.visible,section+" active")
			check(bounds.encloses(menu.content.get_global_rect()),section+" fits viewport")
		await key(KEY_ESCAPE)
		await get_tree().process_frame
		check(not menu.content.visible and not is_instance_valid(menu._settings),"exit "+section)
	menu.title.buttons[0].pressed.emit()
	await get_tree().process_frame
	planner = menu.planner
	planner.choices[2].pressed.emit()
	planner.light.select(2)
	planner.light.item_selected.emit(2)
	planner.cinematics.select(2)
	planner.cinematics.item_selected.emit(2)
	await show_page("selene")
	planner.descent.pressed.emit()
	if await wait_until(func():return get_tree().current_scene is ExploreWorld and get_tree().current_scene.initialized and get_tree().current_scene.ship.autopilot==ExploreShip.Mode.DESCEND,90.,"begin descent from menu"):
		world=get_tree().current_scene
		check(world.planet.id=="selene","chosen planet reached")
		await show_page("arrival")
	finish()

func show_page(label: String) -> void:
	await get_tree().create_timer(.81).timeout
	if DisplayServer.get_name()!="headless": await capture(label)

func _layout() -> void:
	for i in 4: await get_tree().process_frame

func audit(menu: Node) -> void:
	var area := get_viewport().get_visible_rect().grow(1.)
	for mid in MissionDefs.ORDER:
		menu._show_briefing(mid)
		await _layout()
		var launch := get_viewport().gui_get_focus_owner()
		check(launch!=null and launch.name!="Back" and area.encloses(launch.get_global_rect()),"launch in frame "+mid)
		check(area.encloses(menu.content.get_global_rect()),"briefing area "+mid)
		if mid=="main": await show_page("sunfall")
	var start: String = Game.save.selected_ship
	for id in ShipDB.SHIPS:
		menu._equip(id)
		await _layout()
		check(area.encloses(menu.content.get_global_rect()),"loadout in frame "+id)
		check(menu._active_model==id and Game.save.selected_ship==id,"selected airframe "+id)
		var paint := menu.content.find_child("Paint",true,false) as HBoxContainer
		var prev: Node = menu.display_ship
		var swatch := paint.get_child(3) as Button
		swatch.pressed.emit()
		await _layout()
		var shade := swatch.get_theme_stylebox("normal") as StyleBoxFlat
		check(Game.loadout_for(id).paint.is_equal_approx(shade.bg_color) and not is_instance_valid(prev),"live paint preview "+id)
		menu._survey_hangar = true
		menu._show_hangar()
		await _layout()
		var kit := menu.display_ship.get_child(0) as ExploreShip
		check(kit and kit.ship_id==id and kit.hull_bounds.size.x>12.,"survey kit "+id)
		check(area.encloses(menu.content.get_global_rect()),"survey kit in frame "+id)
		if id=="aegis": await show_page("aegis")
		menu._survey_hangar = false
	menu._equip(start)
	await _layout()
	menu._home()
	await _layout()
	menu._show_settings()
	await _layout()
	var tabs := menu._settings.find_children("*","TabContainer",true,false)[0] as TabContainer
	var panel := tabs.get_parent().get_parent() as PanelContainer
	check(area.encloses(panel.get_global_rect()),"configuration area")
	for i in tabs.get_tab_count():
		tabs.current_tab = i
		await _layout()
		var sc := tabs.get_current_tab_control() as ScrollContainer
		var content := sc.get_child(0) as VBoxContainer
		var label := str(sc.name)
		check(content.get_combined_minimum_size().x < sc.size.x,"settings fit "+label)
		if i in [2,3,4]: await show_page("settings"+str(i))
	var host := menu._settings as SettingsPanel
	var current: int = Game.settings.preset
	var quality := host.find_child("Quality",true,false) as OptionButton
	check(quality.item_count==Game.CINEMA+1,"five graphics choices")
	quality.select(Game.CINEMA)
	quality.item_selected.emit(Game.CINEMA)
	check(Game.settings.preset==Game.CINEMA and "Cinema" in host._quality_readout.text,"cinema profile live")
	quality.item_selected.emit(current)
	host._rebuild_panel()
	await _layout()
	check(host==menu._settings and host.is_inside_tree() and host.find_child("Quality",true,false).selected==current,"configuration rebuild retains host")
	await key(KEY_ESCAPE)
	await _layout()
	check(not is_instance_valid(menu._settings) and menu.title.visible,"rebuilt modal dismisses cleanly")
