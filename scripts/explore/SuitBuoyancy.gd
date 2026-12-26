class_name SuitBuoyancy
extends RefCounted
## Boots and torso displace different volumes. The flexible trim cell expels
## gas on descent and holds depth when the diver releases the controls.
const DRY_MASS := 153.0 # astronaut, shell, backpack and consumables in kg
const VOLUME := .193 # m³ at the surface with the flotation collar inflated
const RESERVE := 12.
const HEIGHT := 1.75
var immersion := -INF # signed depth of boots below this wave
var eye_depth := 0.
var bottom := 0.
var swimming := false
var trim := 0. # 0 = float, 1 = neutral
var pressure := 0. # kPa above local atmospheric pressure
var density := 1008.
var elapsed := 0.
var strokes := 0.
var emergency := false
var in_water := false

# Piecewise integral of the horizontal cross-section of the occupied suit.
# Legs are narrow, chest harness and tank have their maximum volume at 1.3 m.
static func displaced(h: float) -> float:
	if h<=0.: return 0.
	if h<.62: return h*(.226/.62)
	if h<1.09: return .226+(h-.62)*(.329/.47)
	if h<1.39: return .555+(h-1.09)*(.294/.30)
	return .849+.151*clampf((h-1.39)/(HEIGHT-1.39),0.,1.)

func sample(dt: float, surface: float, altitude: float, terrain: float, eye: float,
		gravity: float, arid: bool, oxygen: float) -> void:
	elapsed += dt
	immersion = surface-altitude
	eye_depth = maxf(0.,immersion-eye)
	density = 1113. if arid else 1008.
	pressure = density*gravity*eye_depth*.001
	bottom = maxf(0.,altitude-terrain)
	emergency = oxygen<RESERVE
	in_water = immersion>0.
	# Different thresholds keep a small wave from flipping repeatedly
	# between walking and swimming on consecutive physics ticks.
	var deep_enough := surface-terrain>(1.02 if swimming else 1.245)
	swimming = deep_enough and immersion>(.82 if swimming else 1.038)
	if not swimming:
		trim = 0.
		strokes = 0.

func integrate(dt: float, vel: Vector3, basis: Basis, wish: Vector2, pitch: float,
		lift: float, boost: bool, gravity: float) -> Vector3:
	var up := basis.y
	var seek := basis*Vector3(wish.x,0.,wish.y)
	var dive := sin(pitch)*maxf(0.,-wish.y)
	# A level forward stroke leaves the face above water. Tip the visor
	# down or engage the descent control to purge the collar.
	if absf(dive)<.19: dive = 0.
	if absf(lift)>.01: dive = lift
	if emergency: dive = maxf(.79,dive)
	var submerge := dive<-.02 or (immersion>1.675 and dive<.18)
	trim = move_toward(trim,float(submerge and not emergency),dt*(2.45 if submerge else 3.95))
	var level := clampf(DRY_MASS/(VOLUME*density),.01,1.)
	var float_ratio := displaced(immersion)/level
	var buoyancy := lerpf(float_ratio,minf(1.,displaced(immersion)*1.28),trim)
	var squeeze := minf(1.,smoothstep(.88,1.67,immersion))
	var current := (basis.x*sin(elapsed*.69)+basis.z*.48*sin(elapsed*1.41))*.093*squeeze
	var swim_speed := 4.12 if boost else 2.48
	var throttle := minf(1.,Vector2(seek.length(),dive).length())
	strokes = lerpf(strokes,throttle,1.-exp(-4.2*dt))
	var target := (seek+up*dive).limit_length(1.)*swim_speed
	# Quadratic drag opposes velocity relative to the water. Use a
	# semi-implicit denominator to dissipate energy even on hard water entry.
	var horizontal := vel.slide(up)-current
	var propeller := target.slide(up)
	var force := propeller*(1.68+.54*propeller.length())
	horizontal = (horizontal+force*dt)/(1.+dt*(1.68+.54*horizontal.length()))
	var vertical := vel.dot(up)
	var intent := target.dot(up)
	var thrust := intent*(2.54+.49*absf(intent))
	var restored := gravity*(buoyancy-1.)
	if emergency and immersion>1.57: restored += .45*gravity
	if dive>0.:
		thrust *= smoothstep(1.40,2.38,immersion)
	# Prevent the boots from tunnelling through the bed when moving across
	# a seam in the streamed collision tiles. Still allow ascent on slopes.
	var drag := 2.54+.49*absf(vertical)
	vertical = (vertical+(thrust+restored)*dt)/(1.+dt*drag)
	if vertical>0. and immersion<2.8:
		vertical = minf(vertical,maxf(0.,(immersion-1.11)*1.32))
	if vertical<0. and bottom<.34: vertical *= smoothstep(.01,.34,bottom)
	return horizontal+current+up*vertical
