extends Node
## A covered Metal window can be parked by the desktop while the simulation
## keeps advancing. Keep screenshot tests bounded without stealing window focus.
var drawn_at := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("scripted_view")
	if DisplayServer.get_name()=="headless":
		set_process(false)
		return
	RenderingServer.frame_post_draw.connect(_mark_draw)
	_mark_draw()

func _mark_draw() -> void:
	drawn_at = Time.get_ticks_msec()

# The fixtures steer with actions or mouse_look. Host pointer traffic,
# including a cursor warp on capture, must never steer an unattended walk.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and get_tree().current_scene is ExploreWorld:
		get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	if get_tree().current_scene is ExploreWorld and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if Time.get_ticks_msec()-drawn_at>200 or not DisplayServer.window_can_draw():
		RenderingServer.force_draw(false,dt)
