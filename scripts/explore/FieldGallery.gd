class_name FieldGallery
extends VBoxContainer
## One photograph is resident at a time, even in a full field journal.
## Only allow the game's own albums, never arbitrary paths in a save file.
var records: Array
var current := -1
var photo: TextureRect
var caption: Label

func setup(photos: Array) -> void:
	records = photos
	custom_minimum_size = Vector2(1024,546)
	add_theme_constant_override("separation",16)
	photo = TextureRect.new()
	photo.size_flags_vertical = Control.SIZE_EXPAND_FILL
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	photo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(photo)
	var row := HBoxContainer.new()
	add_child(row)
	var previous := Styles.button("PREVIOUS",18)
	var next := Styles.button("NEXT",18)
	caption = Styles.label("",22)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(previous)
	row.add_child(caption)
	row.add_child(next)
	previous.disabled = records.size()<2
	next.disabled = previous.disabled
	previous.pressed.connect(step.bind(-1))
	next.pressed.connect(step.bind(1))
	step(0)

func step(offset: int) -> void:
	photo.texture = null
	caption.text = "Photograph unavailable"
	if records.is_empty(): return
	current = posmod(current+offset,records.size())
	var record: Variant = records[current]
	if not record is Dictionary: return
	var path := str(record.get("path",""))
	var base := "/tmp/helion-v2-evidence/photographs" if Game._hermetic else "user://expedition_photos"
	if path.get_base_dir()!=base or path.get_extension()!="png" or not FileAccess.file_exists(path): return
	var pixels := Image.load_from_file(path)
	if not pixels or pixels.is_empty(): return
	pixels.generate_mipmaps()
	photo.texture = ImageTexture.create_from_image(pixels)
	caption.text = "%s    /    %s    ·    %d of %d" % [record.get("planet",""),record.get("biome",""),current+1,records.size()]
