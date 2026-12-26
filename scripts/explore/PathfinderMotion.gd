class_name PathfinderMotion
extends Node3D
## Distance-driven walk with two-link leg IK. All rig nodes are rigid glTF
## pivots. A foot's target is adjusted to the actual collision surface.
const SUIT := preload("res://assets/models/explore/pathfinder_suit.glb")
const HELMET_LAYER := 64
const UPPER := .412
const LOWER := .385
var joints: Dictionary[StringName,Node3D] = {}
var gait := 0.
var breath := 0.
var travel := Vector3.ZERO
var activity := 0.
var run := 0.
var squat := 0.
var free := 0.
var swim := 0.
var kick := 0.
var scan := 0.
var airborne := 0.
var third := false
var _indoor := false
var _feet := [0.,0.]
var _sole_angles := [0.,0.]
var _query := PhysicsRayQueryParameters3D.new()

func _ready() -> void:
	var model := SUIT.instantiate()
	HullMaterial.restore_crew_colors(model)
	add_child(model)
	for part: Node3D in model.find_children("*","MeshInstance3D",true,false):
		joints[part.name] = part
		(part as MeshInstance3D).lod_bias = 3.0
	(joints[&"Neck"] as MeshInstance3D).layers = HELMET_LAYER
	set_external(false)
	_query.collision_mask = 2 | 16

func set_external(external: bool) -> void:
	third = external
	(joints[&"Neck"] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if external else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY

func survey() -> void:
	scan = 1.8

func animate(dt: float, pilot: AstronautController) -> void:
	if pilot.inside != _indoor:
		_indoor = pilot.inside
		# Remove the suit from the spatial index before changing its light
		# mask. On Forward+ the old cabin lights may otherwise retain a
		# stale reference after the mesh crosses the airlock.
		var was_visible := visible
		hide()
		for part: MeshInstance3D in joints.values():
			part.layers = 8 if _indoor else (HELMET_LAYER if part.name==&"Neck" else 1)
		visible = was_visible
	var smoothing := 1.-exp(-12.*dt)
	breath = fposmod(breath+dt*1.65,TAU)
	var movement := pilot.global_basis.inverse()*pilot.velocity
	movement.y = 0.
	var speed := movement.length()
	if speed>.02: travel = travel.lerp(movement.normalized(),smoothing)
	activity = lerpf(activity,smoothstep(.04,1.63,speed),smoothing)
	run = lerpf(run,smoothstep(3.35,6.45,speed),smoothing)
	squat = lerpf(squat,float(pilot.crouching),smoothing)
	free = lerpf(free,float(pilot.zero_gravity or pilot.swimming),smoothing)
	swim = lerpf(swim,float(pilot.swimming),1.-exp(-5.4*dt))
	kick = fposmod(kick+dt*(2.94+pilot.water.strokes*4.52),TAU)
	airborne = lerpf(airborne,float(not pilot.is_on_floor()),smoothing)
	scan = maxf(0.,scan-dt)
	var reach := smoothstep(0.,.39,scan)*(1.-smoothstep(1.48,1.8,scan))
	var stride := lerpf(1.76,2.77,run)-.47*squat
	gait = fposmod(gait+TAU*speed*dt/stride,TAU)
	var sw := cos(gait)*activity
	var drop := sin(gait)*activity
	var bounce := .022*drop*drop
	var chest := sin(breath)*.009
	var pelvis := joints[&"Pelvis"]
	pelvis.position.y = .904-.365*squat-(.087+.052*run)*activity + bounce - airborne*.041
	pelvis.position.x = drop*.026
	pelvis.position.z = .13*squat
	pelvis.rotation = Vector3(-.25*free+.04*sin(breath)*free,sw*.112*travel.z,.044*drop+free*.08)
	joints[&"Torso"].rotation = Vector3(chest-.12*activity-.13*run-.49*squat,-sw*.20*travel.z,-drop*.053-travel.x*activity*.11)
	joints[&"Neck"].rotation = Vector3(clampf(pilot.pitch,-.63,.69)+.08*activity+.21*squat,-sw*.04,-drop*.026)
	# Rotate about the pelvis. A slow vertical scull transitions to a flat
	# kick as the diver gains speed, leaving the helmet aimed along the route.
	var advance := pilot.water.strokes
	var roll := .074*sin(kick*.5)+.058*travel.x
	var streamlined := smoothstep(.1,.8,advance)*smoothstep(.0,.54,pilot.water.eye_depth)
	var lean := -.23-streamlined*.93+pilot.pitch*.48
	if swim>.001:
		var surface := 1.-smoothstep(.02,.81,pilot.water.eye_depth)
		pelvis.position.y = lerpf(pelvis.position.y,.936+.022*sin(kick)+surface*.047,swim)
		pelvis.rotation = pelvis.rotation.lerp(Vector3(lean,roll*.66,roll),swim)
		joints[&"Torso"].rotation = joints[&"Torso"].rotation.lerp(Vector3(.043*sin(kick),-.5*roll,-.8*roll),swim)
		joints[&"Neck"].rotation = joints[&"Neck"].rotation.lerp(Vector3(clampf(-lean+pilot.pitch,-.7,.84),.21*roll,-roll),swim)
	# Extend the flexible diaphragm as the visor tilts away from neutral.
	# This preserves the hard shell clearance in a crouch and while diving.
	var neck := joints[&"Neck"]
	neck.position.y = .457 + .072*smoothstep(.22,.88,absf(neck.rotation.x))
	var offset := 0
	for prefix in ["Left","Right"]:
		var side := -1. if offset==0 else 1.
		var phase := gait+PI*offset
		var forward := -cos(phase)*activity*travel.z*(.32+.079*run-.115*squat) + .13*squat
		var lateral := cos(phase)*activity*travel.x*(.27+.057*run)
		var lift := pow(maxf(0.,-sin(phase)),1.6)*activity*(.16+.145*run)
		# Two short probes bounded to the boot area. Never place a foot
		# on distant scenery or the ceiling when climbing a ramp.
		var elevation := 0.
		var sole := 0.
		if pilot.is_on_floor():
			var base := pilot.to_global(Vector3(side*.116+lateral,0.,-forward+.13*squat))
			_query.from = base+pilot.up_direction*.34
			_query.to = base-pilot.up_direction*.35
			var contact := pilot.get_world_3d().direct_space_state.intersect_ray(_query)
			if not contact.is_empty():
				elevation = clampf((contact.position-base).dot(pilot.up_direction),-.16,.21)
				sole = clampf(asin(clampf(contact.normal.dot(pilot.global_basis.z),-1.,1.)),-.5,.5)
		_feet[offset] = lerpf(_feet[offset],elevation,smoothing)
		_sole_angles[offset] = lerpf(_sole_angles[offset],sole,smoothing)
		var down: float = maxf(.18,pelvis.position.y-.107-lift-_feet[offset])
		var length := clampf(Vector3(forward,down,lateral).length(),.19,UPPER+LOWER)
		var bend := acos(clampf((UPPER*UPPER+length*length-LOWER*LOWER)/(2.*UPPER*length),-1.,1.))
		var thigh := atan2(forward,down)+bend
		var knee := -acos(clampf((length*length-UPPER*UPPER-LOWER*LOWER)/(2.*UPPER*LOWER),-1.,1.))
		var leg_air := .54+side*.24+sin(breath+side)*.12
		thigh = lerpf(thigh,leg_air,airborne)
		knee = lerpf(knee,-.92-side*.24+.18*sin(breath*1.3+side),airborne)
		joints[prefix+"Leg"].rotation = Vector3(thigh,.11*free*side,atan2(lateral,down)+free*.14*side)
		joints[prefix+"Knee"].rotation.x = knee
		joints[prefix+"Ankle"].rotation.x = clampf(-thigh-knee+float(_sole_angles[offset])-.12*airborne,-.67,.66)
		var shoulder := cos(phase)*travel.z*activity*(.42+.18*run) + .055*activity + chest
		var elbow := .105 + .38*activity + .44*run + .14*squat
		var lift_arm := maxf(reach,free*.77)
		shoulder = lerpf(shoulder,.49+sin(breath)*.078,lift_arm)
		elbow = lerpf(elbow,1.15+side*.12,lift_arm)
		var out := side*(.062+.035*activity+.10*reach+.38*free)
		joints[prefix+"Arm"].rotation = Vector3(shoulder,-.13*free*side,out)
		joints[prefix+"Elbow"].rotation.x = elbow
		joints[prefix+"Wrist"].rotation = Vector3(.123*lift_arm,-side*.34*lift_arm,-.115*lift_arm)
		for finger in ["Index","Middle","Ring","Little","Thumb"]:
			var curl := -.15*side*(activity+free*.5-reach*.45)
			joints[prefix+finger].rotation.z = curl*.36 if finger=="Thumb" else curl
		if swim>.001:
			var cycle := kick+PI*offset
			var kick_amount := sin(cycle)*(.19+.23*advance)
			var sweep := kick*.5+PI*offset
			var extension := (.5+.5*cos(sweep))*(1.-reach)
			var stretch := smoothstep(.04,.96,extension)
			var windmill := sin(sweep)
			var spread := (.31+.43*absf(windmill))*(1.-reach)
			var upper_arm := .38+1.91*stretch-.36*windmill
			var forearm := 1.18-.79*stretch-.24*windmill
			_pose(prefix+"Leg",Vector3(.32+kick_amount-.23*streamlined,side*.084,side*.137),swim)
			_pose(prefix+"Knee",Vector3(-.57-.29*cos(cycle-.18)+.24*streamlined,0,0),swim)
			_pose(prefix+"Ankle",Vector3(-.66+.11*sin(cycle-.41),0,side*.052),swim)
			_pose(prefix+"Arm",Vector3(upper_arm,-side*.19,side*(.14+spread)),swim*(1.-reach))
			_pose(prefix+"Elbow",Vector3(forearm,side*.14,side*.16*windmill),swim*(1.-reach))
			_pose(prefix+"Wrist",Vector3(-.23+.36*stretch,-side*.29*windmill,-side*.14),swim*(1.-reach))
		offset += 1

func _pose(key: StringName, angles: Vector3, weight: float) -> void:
	joints[key].rotation = joints[key].rotation.lerp(angles,weight)
