extends RefCounted
## Powered VTOL control law. Outputs thrust acceleration in m/s², never a
## displacement. With assist disengaged the pilot controls body-axis jets.
const YAW_RATE := 1.57
const PITCH_RATE := 1.44
const ROLL_RATE := 2.4
const MOUSE_RAD := .00255
const MAX_BUFFER := .094
var _stick := Vector3.ZERO
var _impulse := Vector2.ZERO
var cruise := 182.
var brake_inhibit := false
var approach := 0.
var braking_distance := 0.
var stopping := false
var slide := 0.
var boost := false
var throttle := 0.
var climb := 0.

func reset() -> void:
	_stick = Vector3.ZERO
	_impulse = Vector2.ZERO
	brake_inhibit = false
	stopping = false
	boost = false
	approach = 0.
	slide = 0.
	climb = 0.
	throttle = 0.

func add_motion(delta: Vector2, gain: float) -> void:
	# Accumulate angular travel, not a cursor velocity. A trackpad should
	# give the same turn whether the OS groups one gesture into 4 or 20 events.
	_impulse += Vector2(delta.x,-delta.y)*MOUSE_RAD*gain
	_impulse = _impulse.limit_length(MAX_BUFFER*YAW_RATE)

func cancel_motion() -> void:
	_impulse = Vector2.ZERO

func _axis(value: float) -> float:
	var a := clampf(value,-1.,1.)
	return a*(.53+.47*a*a)

func _filtered(control: Vector3, dt: float, smoothing: float) -> Vector3:
	# Integrate the exact area under a first-order response. Reversals
	# and quick taps retain the requested angle even on a slow frame.
	if smoothing<=.001:
		_stick = control
		return control
	var tau := smoothing*.084
	var area := (1.-exp(-dt/tau))*tau
	var average := control+(_stick-control)*(area/maxf(.00001,dt))
	_stick = _stick.lerp(control,1.-exp(-dt/tau))
	return average

func _measure(ship: ExploreShip, ref: Basis) -> void:
	var local := ref.transposed()*ship.basis
	var f := -local.z
	if f.x*f.x+f.z*f.z>.000001: ship.heading = atan2(-f.x,-f.z)
	ship.pitch = atan2(f.y,Vector2(f.x,f.z).length())
	var level := Basis(Vector3.UP,ship.heading)*Basis(Vector3.RIGHT,ship.pitch)
	var offset := level.transposed()*local
	ship.bank = atan2(offset.x.y,offset.x.x)

func attitude(ship: ExploreShip, up: Vector3, clearance: float, dt: float) -> void:
	var ref := PlanetDefinition.tangent_frame(up)
	_measure(ship,ref)
	var speed := ship.velocity.length()
	var approach_weight := ship.gear_extension*(1.-smoothstep(10.,110.,clearance))
	var authority := ship.turn_rate*lerpf(1.,.80,approach_weight)
	authority *= 1.-.25*smoothstep(300.,1150.,speed)
	var rates := Vector3(YAW_RATE,PITCH_RATE,ROLL_RATE)*authority
	var joy := Game.pad_active
	var yaw := Input.get_axis("yaw_left","yaw_right")
	if not joy: yaw += Input.get_axis("strafe_left","strafe_right")
	var pitch := Input.get_axis("pitch_down","pitch_up")
	pitch += float(Input.is_physical_key_pressed(KEY_UP))-float(Input.is_physical_key_pressed(KEY_DOWN))
	var roll := Input.get_axis("roll_left","roll_right")
	var angle := _impulse.limit_length(dt*minf(rates.x,rates.y))
	_impulse -= angle
	var stick := Vector3(_axis(yaw)+angle.x/(rates.x*dt),_axis(pitch)+angle.y/(rates.y*dt),_axis(roll))
	if Game.settings.invert_y: stick.y *= -1.
	var pursuing := not ship.pursuit.is_zero_approx()
	if pursuing:
		cancel_motion()
		# A target directly above the ship still has a well-defined pitch.
		var bearing := ref.transposed()*ship.pursuit
		var elev := atan2(bearing.y,Vector2(bearing.x,bearing.z).length())
		var az := atan2(-bearing.x,-bearing.z)
		if not ship.assist:
			bearing = ship.basis.transposed()*ship.pursuit
			elev = atan2(bearing.y,Vector2(bearing.x,bearing.z).length())
			az = atan2(-bearing.x,-bearing.z)
			stick.x = -az*7./rates.x
			stick.y = elev*7./rates.y
		else:
			stick.x = -angle_difference(ship.heading,az)*7./rates.x
			stick.y = (elev-ship.pitch)*7./rates.y
	var command := _filtered(stick.clamp(Vector3.ONE*-1.,Vector3.ONE),dt,Game.settings.control_smoothing)
	ship.input_yaw = command.x
	ship.input_pitch = command.y
	ship.input_roll = command.z
	var step := command*rates*dt
	if not ship.assist:
		# Unrestricted body-axis rotation in inertial flight. No pitch clamp,
		# horizon lock or reorientation when crossing a cartographic pole.
		var omega := Vector3(step.y,-step.x,-step.z)
		if omega.length_squared()>1.e-14:
			ship.basis = (ship.basis*Basis(omega.normalized(),omega.length())).orthonormalized()
		_measure(ship,ref)
		return
	ship.heading = wrapf(ship.heading-step.x,-PI,PI)
	# If inertial flight handed us a vertical attitude, ease out of the pole.
	var limit := maxf(1.535,absf(ship.pitch)-dt*.8)
	ship.pitch = clampf(ship.pitch+step.y,-limit,limit)
	var bank_angle := (.095+.56*smoothstep(6.,135.,speed))*(1.-.68*approach_weight)
	var want := -command.x*bank_angle-command.z*1.24
	ship.bank = lerp_angle(ship.bank,want,1.-exp(-dt*6.6))
	ship.basis = (ref*Basis(Vector3.UP,ship.heading)*Basis(Vector3.RIGHT,ship.pitch)*Basis(Vector3.BACK,ship.bank)).orthonormalized()

func _brake_power(ship: ExploreShip) -> float:
	# Retain the transfer drive's braking thrust until back below cruise boost.
	return lerpf(265.*sqrt(ship.thrust_scale),1510.,smoothstep(1100.,2800.,ship.velocity.length()))

func thrust(ship: ExploreShip, up: Vector3, clearance: float, dt: float, air: Vector3) -> Vector3:
	var pilot := ship.piloted and not ship.camera_control
	var velocity := ship.velocity
	var speed := velocity.length()
	var power := _brake_power(ship)
	braking_distance = speed*speed/(2.*power)
	throttle = _axis(Input.get_axis("thrust_back","thrust_forward")) if pilot else 0.
	climb = _axis(Input.get_axis("move_down","move_up")) if pilot else 0.
	slide = 0.
	if pilot:
		slide = _axis(Input.get_axis("exp_slide_left","exp_slide_right"))
		if Game.pad_active: slide = _axis(Input.get_axis("strafe_left","strafe_right"))
	var demand := Vector3(slide,climb,throttle).length()
	var held := pilot and Input.is_action_pressed("exp_brake")
	# The brake wins over keys that were already down. After a tap it
	# continues to arrest the ship until a fresh translation command.
	if held: brake_inhibit = demand>.01
	if demand<=.01: brake_inhibit = false
	if ship.braking and not held and not brake_inhibit and demand>.01: ship.braking = false
	if held or brake_inhibit or ship.braking:
		throttle = 0.
		climb = 0.
		slide = 0.
		demand = 0.
	approach = ship.gear_extension*(1.-smoothstep(6.,118.,clearance))
	boost = pilot and demand>.01 and Input.is_action_pressed("boost") and not ship.thermal_trip
	var gain := float(boost)*(1.-ship.flight.thermal_limit)
	var engine := ship.thrust_scale
	stopping = held or ship.braking or brake_inhibit
	ship.input_thrust = minf(1.,maxf(absf(throttle),absf(climb)*.7))
	ship.lift_thrust = maxf(0.,climb)
	if stopping:
		# Subtract only the impulse needed for the last step, including
		# residual wind at hover. Drag remains effective at high speed.
		return (-velocity/dt-air).limit_length(power) if speed<power*dt+1. else -velocity.normalized()*power
	var nose := -ship.basis.z
	if not ship.assist and ship.piloted:
		var jets := Vector3(slide*.78,climb*.86,-throttle*(1. if throttle>0. else .66)).limit_length(1.)
		return ship.basis*jets*engine*lerpf(88.,231.,gain)
	var max_speed := cruise*lerpf(1.,5.6,gain)
	var forward := lerpf(max_speed,12.+13.*gain,approach)
	if throttle<0.: forward *= .54
	if ship.pursuit_speed>=0. and gain==0. and throttle>0.:
		forward = minf(forward,ship.pursuit_speed)
	var side := nose.cross(up).normalized()
	var goal := nose*(throttle*forward)+side*(slide*lerpf(cruise*.60,8.,approach))
	goal += up*(climb*lerpf(cruise*(.58+gain*1.35),12.,approach))
	goal = goal.limit_length(max_speed)
	# Cushion the last metres of a manual VTOL descent. Acceleration remains
	# limited, so deploying landing gear late cannot erase an impact.
	if ship.gear_extension>.65 and clearance<145. and goal.dot(up)<0.:
		var sink := sqrt(2.1*2.1+2.*11.*maxf(0.,clearance-ship.STRUT_HEIGHT))
		goal += up*maxf(0.,-sink-goal.dot(up))
	# On final approach let an existing sink rate load the struts. Returning
	# to neutral above the wheels must not start a self-sustaining hover.
	# Releasing the controls at rest, climbing and braking remain independent.
	var sink_speed := -velocity.dot(up)
	if ship.gear_extension>.94 and clearance<ship.STRUT_HEIGHT+2. and demand<.01 and sink_speed>.18 and ship.basis.y.dot(up)>.92:
		goal = -up*minf(1.8,sink_speed)
	# Short, smooth capture at the commanded velocity, bounded by the drive
	# and the lateral jets. Keep the finite slip that makes a hard bank readable.
	var response := lerpf(6.6,4.4,Game.settings.control_smoothing)
	var force := (goal-velocity)*((1.-exp(-dt*response))/dt)
	# Blend out the lateral stabilizers near wheel contact for a short
	# tyre-braked rollout. A fresh command still has full authority.
	if approach>.98 and demand<.01:
		var wheel_load := 1.-smoothstep(ship.STRUT_HEIGHT+.03,ship.STRUT_HEIGHT+.25,clearance)
		force -= force.slide(up)*wheel_load*.72
	var longitudinal := force.dot(nose)
	var axial := (96.+gain*158.)*engine
	if absf(throttle)<.005 or longitudinal*throttle<0. or velocity.dot(nose)*throttle<0.:
		axial = 142.*sqrt(engine)
	var tangent := force-nose*longitudinal
	var cross_power := (132.+minf(speed,225.)*.57+gain*48.)*sqrt(engine)
	var lateral := tangent.limit_length(cross_power)
	var main := nose*clampf(longitudinal,-axial,axial)
	# Drive authority is shared by the attitude jets and main engines.
	var output := (main+lateral).limit_length(maxf(axial,cross_power))
	var compensation := 1.-smoothstep(3.,68.,speed)
	return output-(air*compensation).limit_length(24.*engine)
