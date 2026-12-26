extends "res://tests/MenuProbe.gd"
## Walk through the actual menu and use all five inspector lenses for each kit.
func start() -> void:
	reparent(Game)
	Game.goto_menu()
	if not await wait_until(func():return is_instance_valid(get_tree().current_scene) and get_tree().current_scene.has_method("_show_explore") and not get_tree().current_scene._initializing,105.,"menu live"):
		finish()
		return
	var menu: Variant = get_tree().current_scene
	var rect := get_viewport().get_visible_rect().grow(1.)
	var arg := OS.get_cmdline_user_args()
	menu.title.buttons[2].pressed.emit()
	var start_id: String = Game.save.selected_ship
	for id: String in ShipDB.SHIPS:
		if "--one" in arg and id!=start_id: continue
		for survey in [false,true]:
			var label := id+("-survey" if survey else "-fighter")
			menu._survey_hangar = survey
			menu._equip(id)
			await _layout()
			var bay: BerthShowroom = menu.bay
			var ui: HangarInspector = menu.inspector
			check(bay.turntable and bay._winch and ui._expand.visible and rect.encloses(ui._expand.get_global_rect()),"mounted "+label)
			check(menu.cam.is_position_in_frustum(Vector3.ZERO) and menu.cam.unproject_position(Vector3.ZERO).x<rect.size.x*.37,"loadout framing "+label)
			if id==start_id: await show_page(label+"-setup")
			await key(KEY_V)
			await _layout()
			check(ui.expanded and not menu.content.visible and rect.encloses(ui._toolbar.get_global_rect()),"inspection "+label)
			if not ui.expanded: finish(); return
			var guide := ui._details.find_child("OrbitGuide",true,false) as Label
			check(guide!=null and not guide.get_global_rect().intersects(ui._toolbar.get_global_rect()) and absf(ui._toolbar.get_global_rect().get_center().x-rect.get_center().x)<1.6,"centered and separated inspector controls "+label)
			for i in 5:
				await key(KEY_1+i)
				if survey and i==4:
					await wait_until(func():return bay._hatch.aperture>=.99 and bay._hatch.deployment>=.99,4.,"deployed boarding ramp "+label)
				var aim := bay._article.to_global(bay._focus)
				check(bay._view==i and menu.cam.is_position_in_frustum(aim) and menu.cam.unproject_position(aim).distance_to(rect.get_center())<1.6,"focus "+label+" "+str(i))
				if DisplayServer.get_name()!="headless" and (id==start_id or "--all" in arg or i==0):
					await _layout()
					await capture(label+"-"+str(i))
			await key(KEY_MINUS)
			check(bay._zoom>1.,"lens control "+label)
			await key(KEY_ESCAPE)
			check(not ui.expanded and menu.content.visible and bay._view==0,"return to loadout "+label)
	await key(KEY_ESCAPE)
	await _layout()
	check(not menu.content.visible and menu.bay==null and not is_instance_valid(menu.inspector) and menu.title.visible,"back to operations")
	if DisplayServer.get_name()!="headless": await show_page("return")
	finish()
