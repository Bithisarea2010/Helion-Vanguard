extends RefCounted
## Low-altitude pad selection. Use the same height field, wheel locations and
## datum as the contact solver. Store a direction so a rebase cannot move it.
const CEILING := 225.
var pad := Vector3.ZERO
var elapsed := 0.
var status := ""
var refresh := 0.
var _scan_time := 0.

func _blocked(world: ExploreWorld, direction: Vector3, level: Basis, altitude: float) -> bool:
	# The wheel samples cannot see a tree under a wing. Sweep the actual
	# collision shell along the path down, including the final level pose.
	var ship := world.ship
	var rest := direction*(world.planet.radius+altitude+ship.STRUT_HEIGHT/direction.dot(level.y))
	var descent := rest-(ship.position-world.active_body.position)
	if descent.dot(direction)>=-.03: return false
	return ship.test_move(Transform3D(level,ship.global_position),descent,null,.045,true)


func active() -> bool:
	return not pad.is_zero_approx()

func available(world: ExploreWorld) -> bool:
	var ship := world.ship
	return not ship.landed and ship.piloted and ship.gear_down and world.clearance<CEILING and ship.autopilot==ExploreShip.Mode.MANUAL and not ship.berthed

func overhead(world: ExploreWorld) -> bool:
	return world.camera_mode==2 and world.astronaut==null and not world.ship.berthed and (available(world) or active() or world.ship.landed)

func inspect(world: ExploreWorld) -> String:
	var ship := world.ship
	var sampler := world.sampler
	var planet := world.planet
	var direction := (ship.position-world.active_body.position).normalized()
	var altitude := sampler.height(direction)
	if not planet.is_moon and altitude<planet.ocean_level: return "Water below"
	if ship.velocity.length()>18.: return "Brake to 18 m/s"
	if ship.basis.y.dot(direction)<.91: return "Level the ship"
	var normal := sampler.surface_normal(direction,2.1)
	if normal.dot(direction)<.972: return "Slope too steep"
	# Check the predicted wheel clearances in the local support plane.
	var level := Basis.looking_at(-ship.basis.z.slide(normal).normalized(),normal)
	var contact := direction*(planet.radius+altitude)
	var low := INF
	var high := -INF
	for wheel in ship.gear_parts:
		var ray := (contact+level*Vector3(wheel.position.x,0.,wheel.position.z)).normalized()
		var height := sampler.height(ray)
		if not planet.is_moon and height<=planet.ocean_level: return "Shoreline"
		var dz := (ray*(planet.radius+height)-contact).dot(normal)
		low = minf(low,dz)
		high = maxf(high,dz)
	if high-low>.205: return "Uneven ground"
	if _blocked(world,direction,level,altitude): return "Obstructed"
	return ""

func engage(world: ExploreWorld) -> void:
	status = inspect(world)
	if not status.is_empty():
		world.notify(status+"   /   Check the landing area",1.25)
		return
	pad = (world.ship.position-world.active_body.position).normalized()
	elapsed = 0.
	_scan_time = 0.
	world.ship.set_guidance(ExploreShip.Mode.DESCEND)
	world.notify("Local landing   /   "+Game.action_hint("exp_brake")+" to cancel",1.2)

func track(world: ExploreWorld, dt: float) -> Vector3:
	var ship := world.ship
	if not active():
		refresh -= dt
		if available(world) and refresh<=0.:
			status = inspect(world)
			refresh = .12
		return world.survey_direction
	if ship.landed or ship.autopilot!=ExploreShip.Mode.DESCEND:
		pad = Vector3.ZERO
		refresh = 0.
		return world.survey_direction
	elapsed += dt
	# Objects may stream into collision range after a high approach starts.
	_scan_time -= dt
	if _scan_time<=0. and world.clearance<52.:
		_scan_time = .10
		var normal := world.sampler.surface_normal(pad,2.1)
		var level := Basis.looking_at(-ship.basis.z.slide(normal).normalized(),normal)
		if _blocked(world,pad,level,world.sampler.height(pad)):
			pad = Vector3.ZERO
			ship.arrest()
			world.notify("Approach obstructed   /   Move to a clearing")
			return world.survey_direction
	if elapsed>19. or (ship.contact_time>0. and ship.last_impact>.25):
		pad = Vector3.ZERO
		ship.arrest()
		world.notify("Local landing interrupted   /   Check the terrain")
		return world.survey_direction
	return pad
