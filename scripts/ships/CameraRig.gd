class_name CameraRig
extends Node3D
## Chase / cockpit / orbit / cinematic / photo cameras.

enum Mode { CHASE, COCKPIT, ORBIT, CINEMATIC, PHOTO }

var ship: PlayerShip
var cam: Camera3D
var mode: int = Mode.CHASE
var _shake := 0.0
var _shake_t := 0.0
var _orbit_ang := 0.0
var _cine_pos := Vector3.ZERO
var _cine_timer := 0.0
var _photo_prev_mode := 0
var _saved_pose := Transform3D.IDENTITY
var _saved_fov := 72.
var _saved_hud := false
var _photo_help: CanvasLayer
var _hint: Label
var _hint_time := 0.
var _saving := false
var last_photo := ""

var cockpit_model: FlightDeck
var base_fov := 72.0
var head_look := Vector2.ZERO       # free-look: x yaw rad, y pitch rad
# chase framing, derived from the hull's own bounds in _frame_from_hull()
var _last_center := Vector3.ZERO
var _chasing := false
var _chase_shake := Vector3.ZERO
var _tail_z := 10.8                 # aft-most point of the hull, ship-local
var _standoff := 9.5                # gap between that point and the lens
var _rise := 3.6                    # how far above the centreline the lens sits

func setup(s: PlayerShip) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # must hear input while photo-paused
	ship = s
	ship.cam_rig = self
	_frame_from_hull()
	cam = Camera3D.new()
	cam.fov = base_fov
	cam.near = 0.10
	cam.far = 60000.0
	add_child(cam)
	cam.current = true
	cockpit_model = FlightDeck.new()
	cockpit_model.fighter = ship
	cockpit_model.visible = false
	cam.add_child(cockpit_model)
	top_level = true

## Work the chase standoff out from the hull the player actually flies.
##
## The old rig was a fixed +10.4 m on Z. Every player hull is 15-19 m long with
## its tail at roughly +10.8, so the lens sat INSIDE the engine block: the near
## plane clipped through the hull and only the wingtips ever reached the frame.
## Measuring from the tail instead makes "the whole ship is visible" true for
## every ship in the roster rather than for none of them.
func _frame_from_hull() -> void:
	var ab: AABB = ship.model_aabb
	_tail_z = ab.position.z + ab.size.z
	# About one third of the width in still flight. Long tails and swept
	# wingtips stay beyond the near plane at the shortest zoom setting.
	var half_span := maxf(ab.size.x, ab.size.y) * 0.5
	var mult: float = clampf(Game.settings.get("cam_distance", 1.0), 0.6, 2.0)
	_standoff = clampf(half_span / tan(deg_to_rad(base_fov * .5) * .79), 5.2, 28.) * mult
	_rise = clampf(maxf(ab.size.y*1.05,(_tail_z+_standoff)*.255), 3., 7.6) * lerpf(1.,mult,.47)

func refresh_camera_settings() -> void:
	if is_instance_valid(ship):
		_frame_from_hull()

func cycle() -> void:
	if mode == Mode.PHOTO:
		return
	mode = (mode + 1) % 4
	if cockpit_model:
		cockpit_model.visible = (mode == Mode.COCKPIT)
	# first-person: hide the exterior hull so we don't sit inside it
	if ship and is_instance_valid(ship) and ship.model_root:
		ship.model_root.visible = (mode != Mode.COCKPIT) and ship.alive
	AudioMgr.play_ui("ui_click")

func toggle_photo(show_help := false) -> void:
	if _saving: return
	var hud := ship.battle.hud as HUD if is_instance_valid(ship) and ship.battle else null
	if mode == Mode.PHOTO:
		mode = _photo_prev_mode
		global_transform = _saved_pose
		cam.fov = _saved_fov
		if hud: hud.visible = _saved_hud
		if _photo_help: _photo_help.visible = false
		if cockpit_model: cockpit_model.visible = mode==Mode.COCKPIT
		get_tree().paused = false
	else:
		_photo_prev_mode = mode
		_saved_pose = global_transform
		_saved_fov = cam.fov
		_saved_hud = hud!=null and hud.visible
		# An already paused HUD can retain its previous draw commands.
		if hud: hud.visible = false
		if cockpit_model: cockpit_model.visible = false
		if mode==Mode.COCKPIT:
			var radius := _tail_z+_standoff*.77
			var point := ship.global_position+ship.global_basis*Vector3(.66,.27,-.82)*radius
			look_at_from_position(point,ship.global_position,ship.global_basis.y)
			cam.fov = 49.
		mode = Mode.PHOTO
		get_tree().paused = true
		if show_help: _caption(_controls(),4.3)
	if is_instance_valid(ship) and is_instance_valid(ship.model_root):
		ship.model_root.visible = (mode != Mode.COCKPIT) and ship.alive
	process_mode = Node.PROCESS_MODE_ALWAYS

func _controls() -> String:
	if Game.pad_active: return "LS   Fly      RS   Look      Triggers   Lift      A   Save      B   Close"
	return "WASD   Fly      Mouse   Look      Wheel   Zoom      Enter   Save      F2   Guide      Esc   Close"

func _caption(text: String, life := 2.) -> void:
	if not _photo_help:
		_photo_help = CanvasLayer.new()
		_photo_help.layer = 26
		add_child(_photo_help)
		_hint = Styles.label("",25,FlightTitle.PAPER)
		_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_hint.add_theme_stylebox_override("normal",Styles.panel(Color("020911c9"),2,Color.TRANSPARENT))
		_photo_help.add_child(_hint)
		_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		_hint.offset_top = -96.
		_hint.offset_bottom = -27.
		_hint.offset_left = 176.
		_hint.offset_right = -176.
	_photo_help.visible = true
	_hint.text = text
	_hint_time = life

func take_picture() -> void:
	if _saving or mode!=Mode.PHOTO: return
	_saving = true
	if _photo_help: _photo_help.visible = false
	await RenderingServer.frame_post_draw
	if not is_inside_tree(): return
	var folder := "/tmp/helion-v2-evidence/photographs" if Game._hermetic else "user://expedition_photos"
	DirAccess.make_dir_recursive_absolute(folder)
	var path := "%s/sortie_%d_%d.png"%[folder,int(Time.get_unix_time_from_system()),Time.get_ticks_msec()]
	var error := get_viewport().get_texture().get_image().save_png(path)
	_saving = false
	if error==OK:
		last_photo = path
		var archive := ExplorationJournal.new(not Game._hermetic)
		archive.photograph(path,"Combat",ship.display_name)
		_caption("Saved to photographs    /    "+ship.display_name)
		AudioMgr.play_ui("objective",-14.)
	else: _caption("Capture failed    /    "+error_string(error))

func add_shake(v: float) -> void:
	_shake = minf(_shake + v * (0. if Game.settings.reduced_motion else Game.settings.camera_shake), 1.2)

func aim_ray(screen_pos: Vector2) -> Array:
	return [cam.project_ray_origin(screen_pos), cam.project_ray_normal(screen_pos)]

func _process(delta: float) -> void:
	if ship == null or not is_instance_valid(ship):
		return
	if get_tree().paused and mode != Mode.PHOTO:
		return
	_shake = maxf(0.0, _shake - delta * 2.2)
	_shake_t += delta * 34.0
	if mode!=Mode.CHASE: _chasing = false
	match mode:
		Mode.CHASE: _chase(delta)
		Mode.COCKPIT: _cockpit(delta)
		Mode.ORBIT: _orbit(delta)
		Mode.CINEMATIC: _cinematic(delta)
		Mode.PHOTO: _photo(delta)

func _shake_off() -> Vector3:
	if _shake <= 0.001:
		return Vector3.ZERO
	var n := Vector3(
		sin(_shake_t * 1.1) + sin(_shake_t * 2.3) * 0.5,
		cos(_shake_t * 1.7) + sin(_shake_t * 3.1) * 0.5,
		sin(_shake_t * 1.3) * 0.3)
	return n * _shake * 0.25

func _chase(delta: float) -> void:
	var b := ship.global_transform.basis
	var speed := ship.linear_velocity.length()
	var smooth: float = clampf(Game.settings.get("control_smoothing", 0.55), 0.0, 1.0)
	var boost_pull := 1.14 if ship.boost_on and not Game.settings.reduced_motion else 1.
	var want_pos := ship.global_position + b * Vector3(0, _rise, _tail_z + _standoff * boost_pull)
	# Apply the change of reference frame before damping. World-space lerp
	# alone adds speed / damping metres to the chase distance each cruise
	# and lets reverse thrust drive the camera straight into the exhausts.
	var moved := ship.global_position-_last_center
	var cut := not _chasing or moved.length_squared()>6400.
	_last_center = ship.global_position
	_chasing = true
	var response := lerpf(33., 16., smooth)
	if cut:
		global_position = want_pos
	else:
		# Carry the entire translation and remove last frame's impact offset.
		# Smoothing only the boom motion keeps the reticle steady in drift.
		var anchor := global_position - _chase_shake + moved
		var follow := anchor.lerp(want_pos, 1. - exp(-response * delta))
		var local := b.transposed()*(follow-ship.global_position)
		local.z = clampf(local.z,_tail_z+.73*_standoff,_tail_z+_standoff*boost_pull+3.6)
		global_position = ship.global_position + b*local
	var aim := -b.z
	if Game.settings.aim_assist and not Game.settings.reduced_motion and is_instance_valid(ship.target):
		var to_t := ship.target.global_position - ship.global_position
		var range_weight := 1.-smoothstep(1850.,2500.,to_t.length())
		var alignment := smoothstep(.766,.93,aim.dot(to_t.normalized()))
		# Use directions here. A distant target used to drag the ship outside
		# the picture just before crossing the old 40 degree threshold.
		aim = aim.lerp(to_t.normalized(),.055*range_weight*alignment).normalized()
	var look_pt := ship.global_position + aim*(_standoff*6.) + b.y*(_rise*.35)
	var desired := Basis.looking_at(look_pt-global_position,b.y)
	if cut:
		global_basis = desired
	else:
		global_basis = global_basis.orthonormalized().slerp(desired, 1. - exp(-1.5 * response * delta))
	_chase_shake = global_basis * _shake_off()
	global_position += _chase_shake
	var motion: float = .0 if Game.settings.reduced_motion else Game.settings.fov_motion
	var want_fov := base_fov + clampf(speed / ship.sdef.speed, 0.0, 2.2) * 9.0 * motion
	# The FTL drive owns the lens while it is engaged: the spool COMPRESSES the
	# frame and the breach snaps it wide. Blending that through the speed term
	# would cancel it out, because cruise speed is already at the clamp.
	var fov_rate := 4.0
	if ship.ftl and ship.ftl.engaged():
		want_fov = base_fov + ship.ftl.fov_offset() * motion
		fov_rate = 9.0
	cam.fov = lerpf(cam.fov, want_fov, 1.0 - exp(-fov_rate * delta))
	# Keep the lens on the ship side of an obstruction. The follow spring
	# already eases the camera back out after the line of sight clears.
	# Skipped in FTL: the hull is intangible there, so a rock the ship flies
	# straight through must not drag the camera in with it.
	if ship.ftl and ship.ftl.active():
		return
	var space := ship.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(
		ship.global_position + b * Vector3(0, _rise * 0.5, 0), global_position)
	q.exclude = [ship.get_rid()]
	var hit := space.intersect_ray(q)
	if hit:
		var safe: Vector3 = hit.position + (ship.global_position - hit.position).normalized() * 0.6
		global_position = safe
		_chase_shake = Vector3.ZERO

func _cockpit(delta: float) -> void:
	var eye: Vector3 = ship.sdef.get("eye", Vector3(0, .62, -1.6))
	var b := ship.global_basis
	var fixed := ship.global_position + b * eye
	var vib := _shake_off().limit_length(.028)
	vib += Vector3(sin(_shake_t*.31),cos(_shake_t*.41),0) * .0035 * clampf(ship.linear_velocity.length()/80.,.2,1.5) * (0. if Game.settings.reduced_motion else float(Game.settings.camera_shake))
	if not Input.is_action_pressed("look_around"):
		head_look = head_look.lerp(Vector2.ZERO,1.0-exp(-6.0*delta))
	var head := head_look + Vector2(ship.mouse_offset.x, -ship.mouse_offset.y)*.055
	var gaze := b * Basis(Vector3.UP,-head.x) * Basis(Vector3.RIGHT,-head.y)
	global_transform = Transform3D(gaze, fixed + b*vib)
	if cockpit_model: cockpit_model.global_transform = Transform3D(b,fixed)
	var want := 68. + (3. if ship.boost_on else 0.)
	if ship.ftl and ship.ftl.engaged(): want = 68. + ship.ftl.fov_offset()
	cam.fov = lerpf(cam.fov,want,1.0-exp(-6.0*delta))

func _orbit(delta: float) -> void:
	_orbit_ang += delta * 0.25
	var r: float = (_tail_z + _standoff) * 1.25
	var pos := ship.global_position + Vector3(cos(_orbit_ang) * r, r * 0.35, sin(_orbit_ang) * r)
	global_position = global_position.lerp(pos, 1.0 - exp(-6.0 * delta))
	look_at(ship.global_position, Vector3.UP)
	cam.fov = base_fov

func _cinematic(delta: float) -> void:
	_cine_timer -= delta
	if _cine_timer <= 0.0 or _cine_pos.distance_to(ship.global_position) > 700.0:
		_cine_timer = 6.0
		var fwd := -ship.global_transform.basis.z
		_cine_pos = ship.global_position + fwd * randf_range(80, 200) \
			+ Vector3(randf_range(-60, 60), randf_range(-30, 40), randf_range(-60, 60))
	global_position = _cine_pos
	look_at(ship.global_position, Vector3.UP)
	var d := _cine_pos.distance_to(ship.global_position)
	cam.fov = clampf(2000.0 / maxf(d, 10.0), 20.0, 65.0)

func _photo(delta: float) -> void:
	if _photo_help and _photo_help.visible:
		_hint_time -= delta
		if _hint_time<=0.: _photo_help.visible = false
	if _saving: return
	var mv := Vector3.ZERO
	if Game.pad_active:
		var axis := Input.get_vector("yaw_left","yaw_right","pitch_down","pitch_up")
		var look_stick := Input.get_vector("strafe_left","strafe_right","move_up","move_down")
		mv = Vector3(axis.x,Input.get_axis("thrust_back","thrust_forward"),axis.y)
		rotate_object_local(Vector3.UP,-look_stick.x*delta*1.72)
		rotate_object_local(Vector3.RIGHT,-look_stick.y*delta*1.48)
	else:
		mv = Vector3(Input.get_axis("strafe_left","strafe_right"),Input.get_axis("move_down","move_up"),Input.get_axis("thrust_forward","thrust_back"))
	var spd := 48. if Input.is_action_pressed("boost") and not Game.pad_active else 9.5
	if Input.is_physical_key_pressed(KEY_ALT): spd *= .16
	global_position += global_basis*mv.limit_length(1.)*spd*delta

func _unhandled_input(event: InputEvent) -> void:
	if mode!=Mode.PHOTO or _saving: return
	if event.is_action_pressed("photo_mode") or event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
		toggle_photo()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_accept") and not (event is InputEventKey and event.physical_keycode==KEY_SPACE):
		take_picture()
	elif event.is_action_pressed("exp_instruments"):
		if _photo_help and _photo_help.visible: _photo_help.visible = false
		else: _caption(_controls(),30.)
	elif event is InputEventMouseMotion:
		rotate_y(-event.relative.x*.003*cam.fov/72.)
		rotate_object_local(Vector3.RIGHT,-event.relative.y*.003*cam.fov/72.)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		var delta := -1. if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.
		cam.fov = clampf(cam.fov+delta*event.factor*3.,12.,94.)
		_caption("Lens    /    %.0f°"%cam.fov,1.3)
	else: return
	get_viewport().set_input_as_handled()
