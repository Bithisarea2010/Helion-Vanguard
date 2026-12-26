class_name SurveyCamera
extends RefCounted
## A second framing tool for fieldwork. The vehicle, its pilot and the
## wildlife remain in the physical world. Focus follows the measured
## subject distance, including when a new local origin is chosen.
enum Subject { OFF, SHIP, PILOT, GLIDER, MOONVEIL, SUNFIN }
const SPECIES := ["","Airframe","Pathfinder","Coastal glider","Moonveil ray","Sunfin"]
const MINIMUM := [0.,14.1,1.65,1.28,1.49,.32]
enum Framing { FULL, PORTRAIT, VISOR }
var framing := Framing.FULL
var subject := Subject.OFF
var lens := 42.
var azimuth := 0.
var rise := .3
var range_m := 5.
var blur := true
var _target := -1
var _attributes := CameraAttributesPractical.new()
var _drag := false
var _old_mode := Input.MOUSE_MODE_VISIBLE
var _attitude := Basis.IDENTITY
var _snap := false
var _mirror: SubViewport
var _head: MeshInstance3D
var _surface := -1
var _original: Material
var _anchor: Transform3D
var local_glass := false

func _release_mirror() -> void:
	if is_instance_valid(_head) and _surface>=0:
		_head.set_surface_override_material(_surface,_original)
	_head = null
	_surface = -1
	_original = null
	if is_instance_valid(_mirror): _mirror.queue_free()
	_mirror = null
	local_glass = false

func _reflect_site(world: ExploreWorld, avatar: PathfinderMotion) -> void:
	var quality := int(Game.settings.preset)
	if quality<2 or DisplayServer.get_name()=="headless": return
	# A stationary site needs one capture. Head movement changes the
	# reflected ray, while the surrounding hillside stays in the same frame.
	var head := avatar.joints[&"Neck"] as MeshInstance3D
	var site := head.to_global(Vector3(0.,.157,-.091))
	if is_instance_valid(_head):
		if _head==head and _anchor.origin.distance_squared_to(site)<3.: return
		_release_mirror()
	for i in head.mesh.get_surface_count():
		if head.mesh.surface_get_material(i).resource_name.ends_with("solar coating"):
			_surface = i
			break
	if _surface<0: return
	_original = head.get_surface_override_material(_surface)
	_head = head
	_anchor = Transform3D(head.global_basis.orthonormalized(),site)
	_mirror = SubViewport.new()
	_mirror.name = "VisorPanorama"
	_mirror.size = Vector2i.ONE*[0,0,192,320,512][quality]
	_mirror.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_mirror.handle_input_locally = false
	_mirror.gui_disable_input = true
	_mirror.positional_shadow_atlas_size = 0
	_mirror.mesh_lod_threshold = 2.4
	world.add_child(_mirror)
	_expose(_mirror)

func _expose(port: SubViewport) -> void:
	# Spread six faces across six frames. Only one off-screen target lives
	# during capture. Once assembled the local cube needs no ongoing render.
	var optic := Camera3D.new()
	optic.fov = 90.
	optic.far = 220000.
	optic.near = .295
	optic.cull_mask = 1 | 2 | 4
	port.add_child(optic)
	optic.current = true
	var faces: Array[Image] = []
	for axis: Vector3 in [Vector3.RIGHT,Vector3.LEFT,Vector3.UP,Vector3.DOWN,Vector3.BACK,Vector3.FORWARD]:
		var up := -axis.y*Vector3.BACK if absf(axis.y)>.9 else Vector3.UP
		optic.global_transform = _anchor*Transform3D(Basis.looking_at(axis,up),Vector3.ZERO)
		port.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if not is_instance_valid(port) or _mirror!=port or not is_instance_valid(_head): return
		var face := port.get_texture().get_image()
		if face==null or face.is_empty(): _release_mirror(); return
		# The sampler's S axis is opposite a camera's local right.
		face.flip_x()
		face.generate_mipmaps()
		faces.append(face)
	var panorama := Cubemap.new()
	if panorama.create_from_images(faces)!=OK:
		_release_mirror()
		return
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://shaders/explore/visor.gdshader")
	glass.set_shader_parameter("horizon",panorama)
	glass.set_shader_parameter("laminate",HullMaterial.FINISH)
	glass.set_shader_parameter("to_optical",_anchor.basis.transposed())
	_head.set_surface_override_material(_surface,glass)
	local_glass = true
	port.queue_free()
	_mirror = null

func active() -> bool:
	return subject != Subject.OFF

func toggle(world: ExploreWorld, wildlife := false) -> void:
	var point := world.astronaut.global_position if world.astronaut else world.ship.position
	var reef := world.active_body.reef
	var submerged := wildlife and reef!=null and world.astronaut!=null and world.astronaut.swimming and reef.followable(point)
	var aim := Subject.PILOT if world.astronaut else Subject.SHIP
	if wildlife: aim = Subject.GLIDER
	if submerged: aim = Subject.SUNFIN if subject==Subject.MOONVEIL else Subject.MOONVEIL
	if active() and (subject==aim or (subject==Subject.SUNFIN and submerged)):
		stop(world)
		return
	if is_instance_valid(world.astronaut) and world.astronaut.inside:
		world.notify("Step outside to launch the survey camera")
		return
	if submerged:
		_target = -1 if aim==Subject.MOONVEIL else reef.nearest_sunfin(point)
	elif wildlife:
		var colony := world.active_body.colony
		if colony == null or not colony.visible:
			world.notify("No nearby wildlife in view")
			return
		_target = colony.nearest_bird(point)
		if _target == -1:
			world.notify("No nearby wildlife in view")
			return
	if not active(): _old_mode = Input.mouse_mode
	_release_mirror()
	subject = aim
	framing = Framing.FULL
	range_m = [0.,29.,3.55,4.92,3.54,.73][subject]
	lens = [0.,44.,38.,49.,37.,32.][subject]
	azimuth = [-.02,-.82,-2.33,-2.55,-2.56,-2.04][subject]
	rise = [.0,.38,.16,.265,.42,.055][subject]
	world.director.skip()
	_snap = true
	_drag = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_audio_cue()

func _audio_cue() -> void:
	AudioMgr.play_ui("ui_click",-14.,.84)

func stop(world: ExploreWorld) -> void:
	if not active(): return
	_release_mirror()
	subject = Subject.OFF
	world.camera.attributes = null
	_drag = false
	Input.mouse_mode = _old_mode
	_audio_cue()

func frame_suit(index: int) -> void:
	framing = posmod(index,3)
	range_m = [3.55,2.18,1.08][framing]
	lens = [38.,24.,21.][framing]
	rise = [.16,.07,.009][framing]
	azimuth = [-2.33,-2.61,-2.9][framing]
	_snap = true
	_audio_cue()

func _limit() -> float:
	if subject==Subject.PILOT and framing!=Framing.FULL:
		return .68 if framing==Framing.VISOR else 1.12
	return MINIMUM[subject]

func input(event: InputEvent, world: ExploreWorld) -> bool:
	if not active(): return false
	if subject==Subject.PILOT:
		if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_1,KEY_2,KEY_3]:
			frame_suit(event.physical_keycode-KEY_1)
			return true
		if event is InputEventJoypadButton and event.pressed and event.button_index==JOY_BUTTON_RIGHT_SHOULDER:
			frame_suit(framing+1)
			return true
	if world._pressed(event,"exp_capture"):
		world.mission.take_photo()
		return true
	if world._pressed(event,"exp_focus"):
		blur = not blur
		return true
	if world._pressed(event,"camera_cycle") or (event is InputEventJoypadButton and event.pressed and event.button_index==JOY_BUTTON_B):
		stop(world)
		return true
	if event is InputEventJoypadButton or event is InputEventJoypadMotion: return true
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			_drag = event.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _drag else Input.MOUSE_MODE_VISIBLE
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var amount := clampf(event.factor,.08,4.)*(-1. if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.)
			lens = clampf(lens+amount*3.,14.,85.)
		return true
	if event is InputEventMouseMotion:
		if _drag:
			azimuth = wrapf(azimuth-event.relative.x*.006,-PI,PI)
			rise = clampf(rise+event.relative.y*.005,-1.27,1.36)
		return true
	if event is InputEventKey and event.pressed:
		match event.physical_keycode:
			KEY_EQUAL, KEY_MINUS:
				lens = clampf(lens+(3. if event.physical_keycode==KEY_MINUS else -3.),14.,85.)
				return true
			KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
				var inward := _limit()
				range_m = clampf(range_m*(.88 if event.physical_keycode==KEY_BRACKETLEFT else 1.14),inward,inward*7.)
				return true
			_:
				if event.is_action("exp_weather"): return false
				if not event.echo: stop(world)
	return false

func tick(dt: float, world: ExploreWorld) -> void:
	if not active(): return
	if Game.pad_active:
		var frame := Input.get_vector("strafe_left","strafe_right","move_up","move_down")
		azimuth = wrapf(azimuth-frame.x*dt*2.,-PI,PI)
		rise = clampf(rise+frame.y*dt*1.6,-1.27,1.36)
		lens = clampf(lens+Input.get_axis("thrust_forward","thrust_back")*dt*37.,14.,85.)
		var inward := _limit()
		range_m = clampf(range_m*exp(Input.get_axis("pitch_down","pitch_up")*dt*1.24),inward,inward*7.)
	var camera := world.camera
	var up := (world.ship.position-world.active_body.position).normalized()
	var pose := world.ship.transform
	if subject in [Subject.MOONVEIL,Subject.SUNFIN]:
		var reef := world.active_body.reef
		pose = reef.subject_pose(_target) if reef!=null else Transform3D.IDENTITY
		if pose==Transform3D.IDENTITY:
			stop(world)
			return
		up = (pose.origin-world.active_body.position).normalized()
		var heading := -pose.basis.z.slide(up).normalized()
		if heading.length_squared()>.95: pose.basis = Basis.looking_at(heading,up)
	elif subject == Subject.GLIDER:
		var colony := world.active_body.colony
		if not colony:
			stop(world)
			return
		pose = colony.bird_pose(_target)
		if pose == Transform3D.IDENTITY:
			stop(world)
			return
		up = (pose.origin-world.active_body.position).normalized()
		var travel := -pose.basis.z.slide(up).normalized()
		if travel.length_squared()>.95: pose.basis = Basis.looking_at(travel,up)
	elif subject == Subject.PILOT:
		if not is_instance_valid(world.astronaut) or world.astronaut.inside:
			stop(world)
			return
		pose = world.astronaut.global_transform
		var avatar := world.astronaut.avatar
		_reflect_site(world,avatar)
		match framing:
			Framing.PORTRAIT:
				pose.origin = avatar.joints[&"Neck"].to_global(Vector3(0.,-.032,-.053))
			Framing.VISOR:
				pose.origin = avatar.joints[&"Neck"].to_global(Vector3(0.,.157,-.059))
			_:
				pose.origin += pose.basis.y*(1.07-.31*avatar.squat)
		world.astronaut.avatar.set_external(true)
	else:
		world.interior.visible = world.interior.open
		world.ship.model.visible = true
	_attitude = pose.basis if _snap else _attitude.slerp(pose.basis,1.-exp(-dt*5.8)).orthonormalized()
	_snap = false
	var offset := Vector3(sin(azimuth)*cos(rise),sin(rise),cos(azimuth)*cos(rise))
	var eye := pose.origin+_attitude*offset*range_m
	var relative := eye-world.active_body.position
	var fish := subject in [Subject.MOONVEIL,Subject.SUNFIN]
	var dive := fish or (subject==Subject.PILOT and world.astronaut.swimming)
	var elevation := world.sampler.height(relative.normalized()) if dive else world.planet.ground_at(world.sampler,relative.normalized())
	var bound := maxf(elevation+.31,relative.length()-world.planet.radius)
	if fish: bound = minf(bound,maxf(elevation+.31,world.planet.ocean_level-.46))
	eye = world.active_body.position+relative.normalized()*(world.planet.radius+bound)
	var target := pose.origin
	if subject==Subject.PILOT:
		# Do not leave the camera inside a parked wing or a tree trunk.
		var query := PhysicsRayQueryParameters3D.create(target,eye,world.astronaut.collision_mask)
		var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var standoff := maxf(.42,target.distance_to(hit.position)-.16)
			eye = target+(eye-target).normalized()*minf(standoff,eye.distance_to(target))
	var delta := target-eye
	if delta.length_squared()<.065: return
	if absf(delta.normalized().dot(up))>.994: up = pose.basis.x
	camera.look_at_from_position(eye,target,up)
	camera.near = .087
	camera.fov = lens
	if blur and Game.settings.preset>0:
		_attributes.dof_blur_far_enabled = true
		_attributes.dof_blur_far_distance = delta.length() + (11. if subject==Subject.SHIP else .92)
		_attributes.dof_blur_far_transition = 37. if subject==Subject.SHIP else 10.
		_attributes.dof_blur_amount = .038 if subject==Subject.SHIP else .126
		if subject==Subject.PILOT and framing!=Framing.FULL:
			_attributes.dof_blur_far_transition = 3.3 if framing==Framing.PORTRAIT else 1.94
			_attributes.dof_blur_far_distance = delta.length()+.23
		if subject==Subject.SUNFIN:
			_attributes.dof_blur_far_transition = 4.1
			_attributes.dof_blur_far_distance = delta.length()+.14
		if camera.attributes != _attributes: camera.attributes = _attributes
	else:
		camera.attributes = null
