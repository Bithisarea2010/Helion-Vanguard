class_name PlanetSampler
extends RefCounted
## Analytic planet surface in metres. Ship, EVA, scatter and each terrain worker use
## the same fields. All fields are sampled on the unit sphere, never in cube-face UV.
# Increment for changes to analytic heights or the relief atlas projection.
const RELIEF_REVISION := 2
const IMPACT_REVISION := 2
const COVE_REVISION := 1
const SURVEY_WIDTH := 2048.0
const SURVEY_OFFSET := 768.0

var definition: PlanetDefinition
var terrain := FastNoiseLite.new()
var detail := FastNoiseLite.new()
var climate := FastNoiseLite.new()
var ridges := FastNoiseLite.new()
var impact: ImpactField
var clearing_height := 0.0
var arid := false
var _site: Vector3
var _along: Vector3
var _across: Vector3
var _apron: float

## A small immutable grid shared by this moon's terrain workers. Real spherical
## distances to impact centres give closed crater rims even at cube corners.
class ImpactField extends RefCounted:
	const BINS := 19.0
	var bins: Dictionary[Vector3i, Array] = {}
	var young: Array[Vector4] = []

	func _init(seed_value: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		for i in 3400:
			var radius := rng.randf_range(0.008, 0.026)
			if i < 47:
				radius = rng.randf_range(0.085, 0.195)
			elif i < 340:
				radius = rng.randf_range(0.023, 0.068)
			elif i >= 1450:
				radius = rng.randf_range(0.003, 0.008)
			var center := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			var bounds := Vector3.ONE * (radius * 1.36)
			var first := Vector3i(((center - bounds) * BINS).floor())
			var last := Vector3i(((center + bounds) * BINS).floor()) + Vector3i.ONE
			var crater := Vector4(center.x, center.y, center.z, radius)
			if i < 47 and fmod(radius * 347.0, 1.) > .82:
				young.append(crater)
			for x in range(first.x, last.x):
				for y in range(first.y, last.y):
					for z in range(first.z, last.z):
						var key := Vector3i(x, y, z)
						if not bins.has(key): bins[key] = []
						bins[key].append(crater)

	# Large impacts have slumping inner benches and a rebounding central
	# massif. The ejecta blanket is broad outside the narrow rim crest.
	static func bowl(r: float, complex_weight: float, freshness: float) -> float:
		var wall := smoothstep(.32,.97,r)
		if complex_weight > .01:
			var band := wall * 3.
			var shelf := floorf(band) + smoothstep(.19,.74,band - floorf(band))
			wall = lerpf(wall,shelf/3.,complex_weight*.64)
		var rim := smoothstep(.78,.97,r) * (1.-smoothstep(.97,1.18,r))
		var ejecta := smoothstep(.92,1.0,r) * (1.-smoothstep(.99,1.35,r))
		var peak := (1.-smoothstep(.03,.25,r))*complex_weight
		return ((wall-1.)*.194 + rim*.063 + ejecta*.024 + peak*.104) * (.66+.43*freshness)

	func displacement(d: Vector3, fracture: float, rubble: float) -> float:
		var key := Vector3i((d * BINS).floor())
		if not bins.has(key): return 0.0
		var h := 0.0
		for crater: Vector4 in bins[key]:
			var r := d.distance_to(Vector3(crater.x,crater.y,crater.z)) / crater.w
			if r >= 1.36: continue
			# Cap lateral roughness in metres. A boulder-sized perturbation
			# must not scale into a kilometre of displacement on large rims.
			var split := fracture * minf(.106,.0046/crater.w) + rubble * minf(.061,.00086/crater.w)
			r += split * (1.-smoothstep(1.,1.35,r))
			var complexity := smoothstep(.028,.091,crater.w)
			var freshness := fmod(crater.w*347.,1.)
			h += crater.w * bowl(r,complexity,freshness)
		return h

func _init(planet: PlanetDefinition, impacts: ImpactField = null) -> void:
	definition = planet
	arid = planet.id == "vesper"
	_site = planet.survey_direction.normalized()
	var forward := Vector3.FORWARD.slide(_site).normalized()
	if forward.length_squared() < 0.1:
		forward = Vector3.RIGHT.slide(_site).normalized()
	_along = forward.rotated(_site, 0.58)
	_across = _along.cross(_site)
	_apron = maxf(16.0, planet.survey_clearing_radius * 0.5)
	clearing_height = planet.ocean_level + (104.0 if planet.is_moon else 42.0)
	terrain.seed = planet.terrain_seed
	terrain.frequency = 1.0
	terrain.fractal_octaves = 5
	detail.seed = planet.biome_seed
	detail.frequency = 1.0
	detail.fractal_octaves = 3
	climate.seed = planet.climate_seed
	climate.frequency = 1.0
	climate.fractal_octaves = 3
	ridges.seed = planet.terrain_seed + 177
	ridges.frequency = 1.0
	ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridges.fractal_octaves = 6
	ridges.fractal_gain = 0.49
	ridges.fractal_weighted_strength = 0.62
	if planet.is_moon:
		impact = impacts if impacts != null else ImpactField.new(planet.terrain_seed + 29)

# A modified body definition always falls back to live geometry. Rebuild the
# low-resolution height cache with tools/TerrainReliefBake.gd after changing
# the analytic elevation functions or one of these parameters.
func relief_signature() -> Array:
	var signature := [RELIEF_REVISION, definition.id, definition.radius, definition.terrain_seed,
		definition.climate_seed, definition.biome_seed, definition.terrain_amplitude,
		definition.survey_direction, definition.survey_clearing_radius, definition.ocean_level]
	if definition.is_moon:
		signature.append(IMPACT_REVISION)
	elif definition.id == "elysian":
		signature.append(COVE_REVISION)
	return signature

func survey_frame() -> Basis:
	return Basis(_across, _site, -_along)

func height(direction: Vector3) -> float:
	var offset := (direction - _site) * definition.radius
	var distance := offset.length()
	if distance < _apron:
		return clearing_height
	if definition.is_moon:
		return _lunar_height(direction, offset, distance)
	var mountains := ridges.get_noise_3dv(direction * 17.0)
	var rock := detail.get_noise_3dv(direction * (definition.radius / 78.0))
	var h := 0.0
	if distance > 3350.0:
		h = _continental(direction, mountains, rock)
	if arid and distance < 7550.0:
		var playa := _playa(direction, offset, distance, mountains, rock)
		if distance < 165.0:
			var pad := _valley(direction, offset, distance, mountains, rock)
			playa = lerpf(pad,playa,smoothstep(98.0,165.0,distance))
		h = lerpf(playa, h, smoothstep(3900.,7550.,distance))
	elif not arid and distance < 5600.0:
		var valley := _valley(direction, offset, distance, mountains, rock)
		h = lerpf(valley, h, smoothstep(3350.0, 5600.0, distance))
	if arid:
		# Resistant bands of lava produce benches and escarpments.
		var band := h / 46.0
		var step_height := (floorf(band) + smoothstep(0.30, 0.62, band - floorf(band))) * 46.0
		h = lerpf(h, step_height, 0.68 * smoothstep(75.0, 210.0, h))
	return definition.ocean_level + h

func _continental(d: Vector3, mountains: float, rock: float) -> float:
	# A broken continental shelf. The high ridges of the outer fold belt
	# emerge as skerries, with progressively shorter, finer drowned spurs.
	var plate := terrain.get_noise_3dv(d * 3.8) + (0.16 if arid else -0.045)
	var shelf := 1.0 - smoothstep(0.06, 0.39, absf(plate))
	var divide := climate.get_noise_3dv(d * 8.0)
	var warp := Vector3(divide, mountains, plate)
	var spur := climate.get_noise_3dv(d * 33.0 + warp * 1.25)
	var shoals := detail.get_noise_3dv(d * 113.0 + warp * 2.45)
	var beds := spur * 0.139 + shoals * 0.053
	var coastal := plate + shelf * (beds + (mountains - 0.40) * 0.153)
	# Cut deep, winding ravines through the interior. Shallower tidal creeks
	# splay across the alluvium where they meet the sea.
	var channel := absf(divide + spur * 0.118 + shoals * 0.041)
	var gorge := 1.0 - smoothstep(0.006, 0.122, channel)
	var tidal := 1.0 - smoothstep(0.003, 0.032, channel)
	coastal -= (gorge * 0.035 + tidal * 0.026) * shelf
	var land := smoothstep(-0.02, 0.40, coastal)
	# Uplift concentrates along the divides. Long river plains and forested
	# plateaux drain between the belts of exposed, snow-bearing summits.
	var belt := smoothstep(0.055, 0.415, absf(divide) + mountains * 0.085)
	var foot := coastal * (0.36 + belt * 0.54)
	foot = lerpf(foot, coastal, 1.0 - smoothstep(-0.22,0.0,coastal))
	var ranges := (mountains * 0.41 + 0.148 + beds - gorge * 0.097) * land
	ranges *= 0.12 + 0.84 * belt
	return (foot + ranges) * definition.terrain_amplitude + rock * 8.0

func _playa(d: Vector3, offset: Vector3, distance: float, mountains: float, rock: float) -> float:
	# Vesper's terminal basin. The exposed salt pan slopes almost imperceptibly
	# toward a much deeper, eccentric pool on the downthrown side of the fault.
	var x := offset.dot(_across)
	var z := offset.dot(_along)
	var warp := terrain.get_noise_3dv(d * (definition.radius / 810.0))
	var spur := detail.get_noise_3dv(d * (definition.radius / 217.0))
	var salt := climate.get_noise_3dv(d * (definition.radius / 1690.0))
	var edge := Vector2((x+120.)*.71,z-875.).length() + warp*154. + spur*45. + rock*7.5
	var lake := 1. - smoothstep(490.,802.,edge)
	var shore := 3.2 + salt*9.5 + warp*5.6 + spur*2.7 + rock*.81
	var h := shore - lake*(37.+spur*18.+warp*19.)
	var terrace := 42. * (1.-smoothstep(41.,158.,z-absf(x)*.19))
	h += terrace*(1.-smoothstep(260.,670.,distance))
	# Short, steep caprock walls and broader debris slopes. Offset the
	# scarps rather than surrounding the basin with an unbroken rim.
	var u := x + z*.32 + warp*83. + spur*36. + rock*8.
	var v := z - x*.19 + warp*67. + spur*32.
	var west := maxf(absf(u+1060.)*.83,absf(v-1470.)*.55)
	var east := maxf(absf(u-1340.)*.84,absf(v-875.)*.49)
	var tower := maxf(absf(u-845.),absf(v-1370.)*.61)
	var shelf := _mesa(west,178.)*342. + _mesa(east,247.)*513. + _mesa(tower,70.)*225.
	var fault := smoothstep(720.,2210.,maxf(absf(x+z*.24)*.87,-z)+warp*420.)
	var highlands := fault*(365.+mountains*561.+salt*270.+spur*56.+rock*19.)
	return h + shelf*(.96 + .09*warp + .047*mountains) + highlands

func _mesa(distance: float, cap: float) -> float:
	var wall := 1.-smoothstep(cap*.8,cap*1.35,distance)
	var apron := 1.-smoothstep(cap,cap*2.55,distance)
	return wall*.76+apron*.24

func _valley(d: Vector3, offset: Vector3, distance: float, mountains: float, rock: float) -> float:
	# A glacial inlet bends between two spurs. Use distances in the tangent
	# plane only inside this catchment. Its apron and slopes are physical terrain.
	var along := offset.dot(_along)
	var across := offset.dot(_across)
	var warp := terrain.get_noise_3dv(d * (definition.radius / 860.0))
	var apron_blend := smoothstep(_apron, 115.0, distance)
	var spur := detail.get_noise_3dv(d * (definition.radius / 260.0))
	var meander := (warp * 255.0 + rock * 23.0 + spur * 110.0) * apron_blend
	var bend := sin(along * 0.0031) * 112.0
	var bank := absf(across + meander + bend)
	var reach := smoothstep(25.0, 1500.0, along)
	var channel := along - maxf(0.0, bank - reach * 470.0) * 0.68
	var basin := smoothstep(_apron, 220.0, channel) * 112.0
	var terrace := 42.0 + (rock * 7.0 + warp * 20.0) * apron_blend - basin
	# Lower, wooded moraine ridges fan out across the outer banks, breaking up
	# the waterline in front of the taller, more distant rock walls.
	var foothills := smoothstep(95.0, 420.0, bank - 125.0 * reach)
	foothills = maxf(foothills, smoothstep(650.0, 1580.0, along + meander))
	var shelf := foothills * (62.0 + warp*104.0 + spur*29.0 + rock*8.0)
	var spit := Vector2(along - 615.0, (across + 375.0)*0.43).length()
	shelf += (1.0 - smoothstep(20.0,180.0,spit+rock*26.0+spur*42.0))*86.0
	var shoulder := smoothstep(275.0, 1990.0, bank - reach * 415.0)
	var end_wall := maxf(smoothstep(1375.0, 2930.0, along), smoothstep(270.0, 2200.0, -along))
	var wall := maxf(shoulder, end_wall)
	var crag := 0.32 + mountains * 0.50 + warp * 0.17 + spur * 0.069
	var fold := climate.get_noise_3dv(d * (definition.radius / 1450.0))
	var rise := definition.terrain_amplitude * (crag + fold * 0.33) * wall
	var pass_center := absf(across - 110.0 + warp * 180.0)
	var notch := (1.0 - smoothstep(50.0,840.0,pass_center)) * smoothstep(1400.0,2600.0,along)
	rise *= 1.0 - 0.53 * notch
	var h := terrace + (rise + shelf) * smoothstep(110.0, 460.0, distance)
	if definition.id == "elysian" and distance<355.:
		h = _cove(d,across,along,h)
	if distance > 490.0 and distance < 1900.0 and absf(h) < 126.0:
		# Submerged moraine ridges emerge as narrow, offset islands. Keep
		# the glacial channel open and the near shore clear for the colony.
		var shoal := smoothstep(490.0, 625.0, distance) * (1.-smoothstep(1530.,1900.,distance))
		shoal *= 1.0 - smoothstep(67.0, 126.0, absf(h))
		var reef := detail.get_noise_3dv(d * (definition.radius / 37.0))
		var gravel := rock*9.2 + reef*5.2 + spur*16.5
		var cross_bank := across - (along - 890.0) * 0.39 + warp * 55.0
		var bank_a := Vector2(cross_bank + 302.0, (along - 890.0)*0.45).length()
		var bank_b := Vector2(cross_bank - 121.0, (along - 1090.0)*0.38).length()
		var crest := maxf(31.0 - bank_a*0.59, 17.0 - bank_b*0.52) + gravel
		var island := maxf(h,crest) + pow(maxf(15.0-absf(h-crest),0.0),2.0)/60.0
		var shore := island + gravel * (1.0 - smoothstep(6.0,62.0,absf(island)))
		shore *= 0.61 + 0.39*smoothstep(0.,32.,absf(shore))
		h = lerpf(h,shore,shoal)
	return h

# Integral of a linear ramp. Both ends of every change in gradient have
# matching derivatives so the astronaut never encounters a step.
static func _graded(z: float, width: float) -> float:
	var t := clampf(z/width,0.,1.)
	return t*(z-.5*width*t)

# Across and along use the survey tangent frame. The opening is cut gently
# into the moraine, leaving the level apron and the relay spur untouched.
static func cove_path(along: float) -> float:
	var bend := smoothstep(24.,49.,along)*(1.-smoothstep(82.,125.,along))
	return -14.*smoothstep(24.,104.,along) + 6.*sin((along-26.)*.073)*bend

func _cove(d: Vector3, x: float, z: float, original: float) -> float:
	if z<=24. or z>=309. or absf(x)>120.: return original
	var lateral := x-cove_path(z)
	var shoals := smoothstep(87.,153.,z)
	var fringe := 2.8*sin(z*.13+.43)+1.9*sin(z*.23)
	var shoulder := 9.+26.*shoals+fringe
	var apron := 1.-smoothstep(shoulder,shoulder+21.+21.*shoals,absf(lateral))
	apron *= smoothstep(24.,35.,z)*(1.-smoothstep(231.,309.,z))
	if apron<=0.: return original
	var coast := smoothstep(82.,119.,z)
	var bank := smoothstep(4.,19.,absf(lateral))
	var p := d*definition.radius
	var ledge := detail.get_noise_3dv(p/16.)
	var grit := detail.get_noise_3dv(p/4.2)
	var indent := .009*lateral*lateral/(1.+.009*absf(lateral))
	indent += 2.47*sin(lateral*.117) + (ledge*3.1+grit*.64)*bank
	var s := z - indent*coast
	var h := 42.-.51*_graded(s-24.,14.)+.34*_graded(s-95.,18.)
	h -= .095*_graded(s-133.,15.)-.127*_graded(s-168.,18.)
	h += (ledge*.17 + grit*.041)*smoothstep(24.,53.,z)
	h += (ledge*.83+grit*.29)*bank
	if z>135. and z<247.:
		# Two resistant stacks flank a protected central channel. Secondary
		# slabs break the surface of the seabed at different diving depths.
		var fracture := .152*ledge + .077*grit
		var reef := Vector2(x+36.+(z-166.)*.28,z-166.)/Vector2(7.5,12.7)
		var bar := Vector2(x-10.-(z-182.)*.36,z-182.)/Vector2(8.7,16.3)
		var stack := Vector2(x+28.-(z-208.)*.42,z-208.)/Vector2(5.5,10.)
		var fin := Vector2(x-.5+(z-218.)*.3,z-218.)/Vector2(5.3,9.3)
		var rim := _outcrop(reef,fracture)*9.83 + _outcrop(bar,-fracture)*9.44
		rim += _outcrop(stack,fracture*.86)*7.42 + _outcrop(fin,-fracture)*4.8
		var crag := ridges.get_noise_3dv(p/6.)-.36
		h += rim*(.98+.155*crag)
		h += (.34*ledge+.097*grit)*smoothstep(135.,157.,z)*(1.-smoothstep(224.,247.,z))
	return lerpf(original,h,apron)

static func _outcrop(p: Vector2, fracture: float) -> float:
	var r := maxf(p.length()*.78,absf(p.x)*.89+absf(p.y)*.45)
	r = maxf(r,absf(p.y-p.x*.28)*.83)+fracture
	var core := 1.-smoothstep(.15,.83,r)
	var talus := 1.-smoothstep(.42,1.27,r)
	var band := 1.-smoothstep(.45,.56,r)
	return core*.53+band*.18+talus*.29

func _lunar_height(d: Vector3, offset: Vector3, distance: float) -> float:
	# The landing and relay footprint predates the new impact field.
	var pad := clearing_height
	if distance < 175.:
		var basin := (offset - _along*545. - _across*140.).length()
		var floor_h := 97. + 106.*_impact_profile(basin/415.)
		floor_h += ridges.get_noise_3dv(d*35.)*17. + detail.get_noise_3dv(d*270.)*7.
		pad = lerpf(clearing_height,floor_h,smoothstep(_apron,145.,distance))
		if distance <= 96.: return pad
	var crust := terrain.get_noise_3dv(d*3.5)
	var ridge := ridges.get_noise_3dv(d*18.) - .36
	var block := ridges.get_noise_3dv(d*83.) - .36
	var dust := detail.get_noise_3dv(d*280.)
	var fracture := climate.get_noise_3dv(d*36.) + block*.33
	var upland := smoothstep(-.32,.08,crust)
	var relief := crust*.154 + (ridge*.039 + block*.010 + dust*.0043) * (.26 + upland*.78)
	var h := 93. + relief*definition.terrain_amplitude
	h += impact.displacement(d,fracture,dust)*definition.radius
	if distance < 1830.:
		# Two partially overlapping impacts flanked by broken ridges.
		var p := Vector2(offset.dot(_across),offset.dot(_along))
		var broken := fracture*33. + block*12. + dust*5.
		var main := ((p-Vector2(128.,626.))*Vector2(.94,1.)).length()
		var side := (p-Vector2(576.,71.)).length()
		# Slumped material and melt soften the floor. The fractured walls
		# and the two short central ridges retain considerably more relief.
		var floor_melt := 1. - smoothstep(.19,.62,minf(main/447.,side/306.))
		var scarp := 1. - smoothstep(.12,.48,minf(absf(main/447.-1.),absf(side/306.-1.)))
		var shoulder := (p-Vector2(184.,676.)).length() + block*34.
		var uplift := 1.-smoothstep(15.,87.,shoulder)
		var talus := .56 + scarp*.49 - floor_melt*.37 + uplift*.62
		var local := 105. + (ridge*33. + block*10.4 + dust*3.7)*talus
		local += uplift*34.
		local += 447.*ImpactField.bowl((main+broken)/447.,.96,.97)
		local += 306.*ImpactField.bowl((side+broken*.64)/306.,.46,.75)
		local += 81.*ImpactField.bowl(((p-Vector2(-173.,207.)).length()+dust*6.)/81.,0.,.9)
		local += 51.*ImpactField.bowl(((p-Vector2(157.,-38.)).length()+dust*4.)/51.,0.,.61)
		h = lerpf(local,h,smoothstep(970.,1830.,distance))
	return lerpf(pad,h,smoothstep(96.,175.,distance))

func _impact_profile(r: float) -> float:
	var bowl := smoothstep(0.25, 0.98, r) - 1.0
	var rim := 1.0 - smoothstep(0.0, 0.32, absf(r - 1.0))
	return bowl + rim * 0.26

func surface_normal(direction: Vector3, step_metres := 2.0) -> Vector3:
	var t := direction.cross(Vector3.UP if absf(direction.y) < 0.95 else Vector3.RIGHT).normalized()
	var b := direction.cross(t)
	var eps := step_metres / definition.radius
	var dx := height((direction + t * eps).normalized()) - height((direction - t * eps).normalized())
	var dy := height((direction + b * eps).normalized()) - height((direction - b * eps).normalized())
	return (direction * (2.0 * step_metres) - t * dx - b * dy).normalized()

func climate_at(direction: Vector3, elevation: float) -> Vector2:
	var above_sea := maxf(elevation - definition.ocean_level, 0.0)
	var temp := 26.0 - pow(absf(direction.z), 1.65) * 54.0 - above_sea * 0.026
	var humidity := clampf(0.5 + climate.get_noise_3dv(direction * 4.0) * 1.65, 0.0, 1.0)
	if arid:
		return Vector2(temp * 0.46 + 27.0, humidity * 0.19)
	var distance := direction.distance_to(_site) * definition.radius
	var regional := 1.0 - smoothstep(1450.0, 4150.0, distance)
	return Vector2(temp, lerpf(humidity, 0.76, regional))

func biome(direction: Vector3, elevation: float) -> String:
	if definition.is_moon: return "Lunar highlands"
	var above_sea := elevation - definition.ocean_level
	if above_sea < -3.0: return "Ocean"
	if above_sea < 14.0: return "Coast"
	var c := climate_at(direction, elevation)
	if arid: return "Mountains" if above_sea > 650.0 else "Desert"
	if c.x < -20.0: return "Polar ice"
	if c.x < -5.0: return "Alpine snow" if above_sea > 600 else "Tundra"
	if above_sea > 650.0: return "Mountains"
	if c.y < 0.30 and c.x > 12.0: return "Desert"
	return "Temperate forest"

func surface_color(direction: Vector3, elevation: float, climate_sample := Vector2.INF) -> Color:
	var h := elevation - definition.ocean_level
	if definition.is_moon:
		return Color(0.038, 0.045, 0.054).lerp(Color(0.15, 0.15, 0.154), smoothstep(-180.0, 320.0, h))
	var c := climate_at(direction, elevation) if climate_sample == Vector2.INF else climate_sample
	var forest := Color(0.031, 0.079, 0.042).lerp(Color(0.20, 0.21, 0.073), 1.0 - c.y)
	var desert := (1.0 - smoothstep(0.21, 0.41, c.y)) * smoothstep(4.0, 17.0, c.x)
	var land := forest.lerp(Color(0.43, 0.22, 0.085), desert)
	if arid:
		land = Color(0.48, 0.22, 0.09).lerp(Color(0.23, 0.086, 0.044), smoothstep(85.0, 750.0, h))
	else:
		land = land.lerp(Color(0.20, 0.185, 0.16), smoothstep(360.0, 740.0, h))
		land = land.lerp(Color(0.70, 0.78, 0.84), 1.0 - smoothstep(-9.0, 1.0, c.x))
	land = Color(0.24, 0.18, 0.115).lerp(land, smoothstep(1.0, 9.0, h))
	return Color(0.026, 0.089, 0.074).lerp(land, smoothstep(-15.0, 0.0, h))

static func cube_direction(face: int, u: float, v: float) -> Vector3:
	match face:
		0: return Vector3(1, v, -u).normalized()
		1: return Vector3(-1, v, u).normalized()
		2: return Vector3(u, 1, -v).normalized()
		3: return Vector3(u, -1, v).normalized()
		4: return Vector3(u, v, 1).normalized()
		_: return Vector3(-u, v, -1).normalized()
