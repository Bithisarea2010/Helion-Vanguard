class_name AtmosphericFlightModel
extends RefCounted
## Compact-world aerodynamics in SI units. All callers (including guidance) integrate
## these forces. Heating is a scaled convective heat flux, not a flight safety model.
const AREA := 26.0
const SKIN_AMBIENT := 288.0
const CAUTION_K := 880.0
const CRITICAL_K := 1330.0
var hull_temperature := SKIN_AMBIENT
var dynamic_pressure := 0.0
var mach := 0.0
var heating := 0.0
var structural_stress := 0.0
var density := 0.0
var airspeed := 0.0
var air_velocity := Vector3.ZERO
var drag := Vector3.ZERO
var lift := Vector3.ZERO
var angle_of_attack := 0.0
var thermal_limit := 0.0
var shock := 0.0

func step(dt: float, planet: PlanetDefinition, altitude: float, velocity: Vector3,
		wind: Vector3, up: Vector3, ship_basis: Basis, mass_kg := 14000.0,
		gear_fraction := 0.0, braking := false) -> Vector3:
	density = planet.density_at(altitude)
	air_velocity = velocity - wind if density > 0.0 else velocity
	airspeed = air_velocity.length()
	var direction := air_velocity / airspeed if airspeed > 0.01 else Vector3.ZERO
	var alignment := clampf(-ship_basis.z.dot(direction), -1.0, 1.0)
	var incidence := clampf(-ship_basis.y.dot(direction), -1.0, 1.0)
	angle_of_attack = asin(incidence) if density > 0.0 else 0.0
	dynamic_pressure = 0.5 * density * airspeed * airspeed
	mach = airspeed / maxf(295.0, 340.0 - maxf(altitude, 0.0) * 0.006) if density > 0.0 else 0.0
	shock = (1.0 - smoothstep(0.0, 0.23, absf(mach - 1.02))) * smoothstep(0.01, 0.22, density)
	var load_per_kg := dynamic_pressure * AREA / maxf(mass_kg, 1.0)
	# Flow separates past stall. Project onto the plane normal to the relative
	# wind so that even a rolled wing cannot inject kinetic energy via lift.
	var stall := 1.0 - smoothstep(0.23, 0.69, absf(incidence))
	var cl := clampf(incidence * 2.45 + 0.055, -0.85, 0.9) * stall * maxf(0.0, alignment)
	var cd := 0.155 + (1.0 - alignment * alignment) * 0.68 + cl * cl * 0.19
	cd += gear_fraction * 0.28 + shock * 0.145 + (0.44 if braking else 0.0)
	lift = Vector3.ZERO
	if not direction.is_zero_approx() and cl != 0.0:
		lift = ship_basis.y.slide(direction).normalized() * clampf(load_per_kg * cl, -55.0, 55.0)
	# Rational integration of quadratic drag. No velocity reversal on a long tick.
	var resistance := load_per_kg * cd
	drag = -direction * resistance / (1.0 + resistance * dt / maxf(airspeed, 0.01))
	heating = minf(4.0, sqrt(density) * pow(airspeed / 985.0, 3.0) * (1.14 - alignment * alignment * 0.18))
	# Hot surfaces radiate more efficiently. Exponential response keeps the
	# skin temperature continuous through the boundary into vacuum.
	var cooling := 0.105 + 0.115 * minf(density, 1.0) + 0.18 * pow(hull_temperature / 1600.0, 3.0)
	var equilibrium := SKIN_AMBIENT + 805.0 * heating / cooling
	hull_temperature = clampf(lerpf(hull_temperature, equilibrium, 1.0 - exp(-cooling * dt)), 180.0, 2700.0)
	thermal_limit = smoothstep(CAUTION_K, CRITICAL_K, hull_temperature)
	structural_stress = smoothstep(20000.0, 160000.0 - gear_fraction * 56000.0, dynamic_pressure)
	return drag + lift - up * planet.gravity_at(altitude)
