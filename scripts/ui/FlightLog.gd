class_name FlightLog
extends PanelContainer
## One resident frame. Navigation never modifies the original photographs.
signal closed
var journal: ExplorationJournal
var album: FieldGallery
var index: VBoxContainer
var title: Label
var back: Button
var enlarge: Button
var folder: Button
var _show_log := true
var _separator: VSeparator
var _margin: StyleBoxFlat
var _header: HBoxContainer

func setup(library: ExplorationJournal) -> void:
	journal = library
	name = "FlightLog"
	_margin = Styles.panel(Color("020913f5"),0,Color.TRANSPARENT)
	_margin.set_content_margin_all(58)
	add_theme_stylebox_override("panel",_margin)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation",33)
	add_child(layout)
	_header = HBoxContainer.new()
	_header.add_theme_constant_override("separation",24)
	layout.add_child(_header)
	back = Styles.button("‹   FLIGHT DECK",21)
	back.pressed.connect(func():closed.emit())
	_header.add_child(back)
	title = Styles.label("Flight log",40)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_header.add_child(title)
	var frames: Array = journal.data.photographs
	if not frames.is_empty():
		folder = Styles.button("OPEN FOLDER",19)
		folder.pressed.connect(_open_folder)
		_header.add_child(folder)
		enlarge = Styles.button("ENLARGE",19)
		enlarge.pressed.connect(_expand)
		_header.add_child(enlarge)
	var spread := HBoxContainer.new()
	layout.add_child(spread)
	spread.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spread.add_theme_constant_override("separation",42)
	index = VBoxContainer.new()
	index.name = "Expeditions"
	index.add_theme_constant_override("separation",19)
	index.custom_minimum_size.x = 455
	spread.add_child(index)
	_separator = VSeparator.new()
	spread.add_child(_separator)
	_ledger()
	if frames.is_empty():
		_prompt(spread)
	else:
		album = FieldGallery.new()
		album.name = "Photographs"
		spread.add_child(album)
		album.setup(frames)
		album.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		album.custom_minimum_size.x = 740.
		title.text = "Flight log    /    Photographs"
	back.grab_focus.call_deferred()

func _ledger() -> void:
	var data := journal.data
	index.add_child(Styles.label("SURFACE SURVEYS",21,FlightTitle.ACCENT,true))
	for planet in ExploreWorld.WORLDS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation",25)
		index.add_child(row)
		var art := TextureRect.new()
		art.texture = load(ExpeditionSelector.PREVIEWS+planet.id+".jpg")
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.custom_minimum_size = Vector2(157,93)
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		row.add_child(art)
		var lines := VBoxContainer.new()
		lines.alignment = BoxContainer.ALIGNMENT_CENTER
		lines.add_theme_constant_override("separation",8)
		lines.add_child(Styles.label(planet.display_name,29))
		var done: bool = data.missions.has(planet.id+"_survey")
		var text := "Survey complete" if done else ("Landed" if data.planets.has(planet.id) else "Unexplored")
		lines.add_child(Styles.label(text,23,FlightTitle.ICE if done else FlightTitle.MUTED))
		row.add_child(lines)
	index.add_child(HSeparator.new())
	index.add_child(Styles.label("FIELD RECORDS",21,FlightTitle.ACCENT,true))
	var lines := [
		["Wildlife",data.wildlife.size()], ["Mineral samples",data.geology.size()],
		["Recovered signals",data.signals.size()], ["Linked stations",data.stations.size()]]
	for row in lines:
		var pair := HBoxContainer.new()
		var label := Styles.label(row[0],23,FlightTitle.MUTED)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pair.add_child(label)
		pair.add_child(Styles.label(str(row[1]),23))
		index.add_child(pair)
	index.add_child(HSeparator.new())
	index.add_child(Styles.label("COMBAT RECORD",21,FlightTitle.ACCENT,true))
	var score := 0
	var complete := 0
	for stats: Dictionary in Game.save.missions_done.values():
		score += Game._as_int(stats.get("score",0),0)
		if stats.get("victory",false): complete += 1
	index.add_child(Styles.label("%d missions won    /    %d points"%[complete,score],23))

func _prompt(spread: HBoxContainer) -> void:
	var cover := VBoxContainer.new()
	cover.alignment = BoxContainer.ALIGNMENT_CENTER
	cover.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cover.add_theme_constant_override("separation",14)
	spread.add_child(cover)
	var art := TextureRect.new()
	art.texture = load(ExpeditionSelector.PREVIEWS+"linnet.jpg")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cover.add_child(art)
	cover.add_child(Styles.label("YOUR FIRST PHOTOGRAPH",22,FlightTitle.ACCENT,true))
	cover.add_child(Styles.label("Look for the Moonveil ray in Linnet Cove",34))
	var field := Game.action_hint("exp_capture")
	var combat := Game.action_hint("photo_mode")
	var shutter := "A" if Game.pad_active else "Enter"
	var help := Styles.label("On an expedition, press %s to save a photo. During combat, press %s to pause the action, then %s to take the shot."%[field,combat,shutter],25,FlightTitle.MUTED)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cover.add_child(help)

func _expand() -> void:
	_show_log = not _show_log
	enlarge.text = "SHOW LOG" if not _show_log else "ENLARGE"
	index.visible = _show_log
	_separator.visible = _show_log
	_margin.set_content_margin_all(58 if _show_log else 18)
	title.text = "Flight log    /    Photographs" if _show_log else "Photographs"

func _open_folder() -> void:
	var base := "/tmp/helion-v2-evidence/photographs" if Game._hermetic else "user://expedition_photos"
	if not DirAccess.dir_exists_absolute(base) or OS.shell_show_in_file_manager(ProjectSettings.globalize_path(base),true)!=OK:
		title.text = "Photo folder unavailable"

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if not _show_log: _expand()
		else: closed.emit()
	elif album and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_PAGEUP,KEY_PAGEDOWN,KEY_BRACKETLEFT,KEY_BRACKETRIGHT]:
			album.step(-1 if event.keycode in [KEY_PAGEUP,KEY_BRACKETLEFT] else 1)
			get_viewport().set_input_as_handled()
	elif album and event is InputEventJoypadButton and event.pressed:
		if event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			album.step(-1 if event.button_index==JOY_BUTTON_LEFT_SHOULDER else 1)
			get_viewport().set_input_as_handled()
