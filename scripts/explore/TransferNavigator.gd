class_name TransferNavigator
extends RefCounted
## Plan a powered flight in the existing scene. All waypoints remain in a
## planetary frame, so neither local rebasing nor sphere-of-influence changes
## can move a destination. The ship still has to accelerate and brake.
var target := -1
var active := false
var waypoints: Array[Vector3] = []
var remaining := 0.0
var _anchor: ExpeditionBody

func plot(bodies: Array[ExpeditionBody], ship: ExploreShip, id: int) -> bool:
	if id < 0 or id >= bodies.size() or ship.landed or not ship.piloted: return false
	var body := bodies[id]
	_anchor = bodies[0]
	var origin := _anchor.position
	var goal := body.position-origin+body.definition.arrival_direction()*(body.definition.radius+body.definition.orbit_height())
	var points: Array[Vector3] = [ship.position-origin,goal]
	# Subdivide paths which would clip a planet or its atmosphere. Select a
	# deterministic meridian for the exactly-antipodal case.
	var index := 0
	while index < points.size()-1:
		if points.size() > 19: return false
		var solved := true
		var start := points[index]
		var finish := points[index+1]
		for obstacle in bodies:
			var center := obstacle.position-origin
			var safe := obstacle.definition.radius + maxf(obstacle.definition.atmosphere_height+2200.,4200.)
			var closest := Geometry3D.get_closest_point_to_segment(center,start,finish)
			if closest.distance_to(center)>=safe: continue
			if minf(start.distance_to(center),finish.distance_to(center)) < safe: return false
			var direction := closest-center
			if direction.length_squared() < 1.0:
				direction = Vector3.UP.slide((finish-start).normalized())
				if direction.length_squared() < .0001: direction = Vector3.RIGHT
			points.insert(index+1,center+direction.normalized()*(safe+13200.0))
			solved = false
			break
		if solved: index+=1
	points.pop_front()
	waypoints = points
	active = true
	target = id
	ship.set_guidance(ExploreShip.Mode.TRANSFER)
	ship.gear_down = false
	return true

func steer(ship: ExploreShip) -> bool:
	if not active: return false
	if ship.autopilot != ExploreShip.Mode.TRANSFER:
		active = false
		return false
	var delta := waypoints[0] + _anchor.position - ship.position
	var distance := delta.length()
	remaining = distance
	for i in range(1,waypoints.size()): remaining += waypoints[i].distance_to(waypoints[i-1])
	if distance < 8.0 and ship.velocity.length() < 22.0:
		waypoints.pop_front()
		if waypoints.is_empty():
			active = false
			remaining = 0.0
			ship.heading = 0.0
			ship.pitch = -.48
			ship.arrest()
			return true
		delta = waypoints[0] + _anchor.position - ship.position
		distance = delta.length()
	ship.transfer_target = delta
	var speed := minf(11200.0, minf(sqrt(2200.0 * distance), distance * 1.52))
	ship.transfer_velocity = delta.normalized()*speed
	return false
