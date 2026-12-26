class_name HullMaterial
## Converts the flat Principled-BSDF materials baked into the ship GLBs into
## procedural hard-surface `hull.gdshader` materials.
##
## Authoring exports supply metre-scaled UVs and vertex occlusion. Preserve
## the livery, lamp and glass slots, then put a directional milled finish on
## alloys, stipple the ceramics and leave the lights and optics polished.
## Older meshes without UVs still get object-space plating.
##
## Materials are cached and shared by signature so a fleet of identical fighters
## still batches — creating one material per surface per ship would trade the
## GPU win for a CPU state-change loss, which this CPU-bound game cannot afford.

static var _cache := {}

const FINISH := preload("res://assets/textures/hull_finish.png")
const GLASS_SHADER := "res://shaders/canopy.gdshader"
const HULL_SHADER := "res://shaders/hull.gdshader"

static func clear_cache() -> void:
	_cache.clear()

## Some imported glTF primitives have a COLOR buffer but the material on
## the first surface has its vertex tint switched off. Opt in only on authored
## crew assets. Wildlife deliberately stores skinning data in the same buffer.
static func restore_crew_colors(root: Node) -> void:
	var restored := {}
	for part: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
		for i in part.mesh.get_surface_count():
			var src := part.get_active_material(i) as BaseMaterial3D
			if not src or src.vertex_color_use_as_albedo: continue
			if not (part.mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR): continue
			if not restored.has(src):
				var painted := src.duplicate() as BaseMaterial3D
				painted.vertex_color_use_as_albedo = true
				restored[src] = painted
			part.set_surface_override_material(i,restored[src])

## opts:
##   paint      Color  — override for materials named "*_hull"
##   glow       Color  — override for materials named "*_engine" / emissive
##   stripe     Color  — accent band colour (0 amount disables)
##   stripe_amount float
##   wear, grime, plate_scale  floats
##   rim        Color
static func apply(root: Node, opts := {}) -> AABB:
	var aabb := AABB()
	var first := true
	# Runtime kits are independent scene roots. Their child meshes remain
	# unowned by the outer assembly, and each mesh can be several transforms
	# away from the ship coordinate system.
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var placement := mi.transform
		var cursor := mi.get_parent()
		while cursor and cursor!=root:
			if cursor is Node3D: placement = cursor.transform * placement
			cursor = cursor.get_parent()
		var ab: AABB = placement * mi.get_aabb()
		aabb = ab if first else aabb.merge(ab)
		first = false
		var injector: BaseMaterial3D
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			if src is BaseMaterial3D:
				mi.set_surface_override_material(s, _material_for(src as BaseMaterial3D, opts))
				if src.resource_name.ends_with("_engine") or src.resource_name.ends_with("_engine_core"):
					injector = src
		if injector:
			_bind_drives(mi, injector, opts)
	return aabb

## The fighter and survey exports bake the entire propulsion kit into one
## local mesh. Supply its measured apertures once, without cloning shared
## materials or searching the scene each frame. A port mirrors across X.
static func _bind_drives(part: MeshInstance3D, injector: BaseMaterial3D, opts: Dictionary) -> void:
	var key := injector.resource_name.get_slice("_engine", 0)
	var survey := key.begins_with("expedition")
	if survey:
		key = "vanguard" if key == "expedition" else key.trim_prefix("expedition_")
	if not ShipDB.SHIPS.has(key):
		return # capital ships and raiders have separate propulsion layouts
	var ports: Array = []
	if survey:
		ports = ExploreShip.DRIVE_PORTS[key]
	else:
		var spec: Dictionary = ShipDB.SHIPS[key]
		# Combat plume origins are 40 cm inside the rolled exit lip.
		for at: Vector3 in spec.thrusters:
			if at.x >= 0.0:
				ports.append(Vector4(at.x, at.y, spec.nozzle.x + 0.4, spec.nozzle.y))
	var glow: Color = opts.get("glow", injector.emission)
	var linear := glow.srgb_to_linear()
	# Both Specters use a wide, shielded slot in place of a circular iris.
	var aspect := (2.6 if survey else 1.86) if key == "specter" else 1.0
	part.set_instance_shader_parameter("drive_a", ports[0])
	part.set_instance_shader_parameter("drive_b", ports[1] if ports.size() > 1 else Vector4.ZERO)
	part.set_instance_shader_parameter("drive_light", Vector4(linear.r, linear.g, linear.b, aspect))

static func _material_for(src: BaseMaterial3D, opts: Dictionary) -> Material:
	var name := src.resource_name.to_lower()
	var albedo := src.albedo_color
	var metal := src.metallic
	var rough := src.roughness
	var albedo_tex: Texture2D = src.albedo_texture
	var emit_col := src.emission if src.emission_enabled else Color(0, 0, 0)
	var emit_e := src.emission_energy_multiplier if src.emission_enabled else 0.0

	# transparent surfaces are canopies — they get their own shader
	var transparent: bool = src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
		or albedo.a < 0.99
	if transparent:
		return _glass_material(src, opts)

	# named-slot overrides keep the existing loadout paint/glow behaviour
	var lacquer := 0.0
	if name.ends_with("_hull") and not name.ends_with("2_hull"):
		albedo = opts.get("paint", albedo)
		# The Blender palette gave painted hull metallic 0.75. Paint is not bare
		# metal: at that value the diffuse term nearly vanishes, the surface just
		# mirrors the blue nebula, and the ship's livery colour disappears.
		metal = 0.30
		rough = 0.39
		lacquer = 0.56
	elif name in ["ceramic", "anv_ceramic", "vex_ceramic", "expedition_porcelain", "expedition_ice", "flight_marks"]:
		lacquer = 0.25
	elif name.ends_with("carbon"):
		lacquer = 0.37
	var is_injector := name.contains("_engine")
	if is_injector or name.contains("nav_light") or emit_e > 0.5:
		if is_injector:
			emit_col = opts.get("glow", emit_col)
			# The diffuse glass underneath the discharge follows a repaint too.
			albedo = emit_col * 0.48
			albedo.a = 1.0
		# Blender exported emission strength 30, which blooms into a featureless
		# white blob; 3.5 still reads as hot without eating the nozzle geometry
		var trim_e: float = clampf(emit_e, 2.0, 3.5)
		return _hull_material(albedo, metal, rough, emit_col, trim_e, albedo_tex, opts, true, 0., 0., is_injector)
	var finish := 0.
	var fleet := name.begins_with("anv_") or name.begins_with("vex_") or name in ["carbon","titanium","machined_alloy","flight_marks"]
	if (bool(opts.get("authored",false)) or fleet) and rough>.17 and not name.ends_with("_optics"):
		finish = 1. if metal>.56 else .68
		if name.ends_with("carbon"): finish = 1.35
		elif name.ends_with("gasket"): finish = .21
	return _hull_material(albedo, metal, rough, emit_col, emit_e, albedo_tex, opts, false, finish, lacquer)

static func _hull_material(albedo: Color, metal: float, rough: float,
		emit_col: Color, emit_e: float, albedo_tex: Texture2D,
		opts: Dictionary, is_trim: bool, finish := 0., lacquer := 0.,
		is_injector := false) -> ShaderMaterial:
	var plate: float = opts.get("plate_scale", 2.6)
	var wear: float = opts.get("wear", 0.45)
	var grime: float = opts.get("grime", 0.40)
	var stripe: Color = opts.get("stripe", Color(0.95, 0.55, 0.10))
	var stripe_amt: float = 0.0 if is_trim or bool(opts.get("authored", false)) else float(opts.get("stripe_amount", 0.0))
	var rim: Color = opts.get("rim", Color(0.32, 0.46, 0.80))
	var rim_s: float = 0.12 if bool(opts.get("authored", false)) else float(opts.get("rim_strength", 1.0))
	var fade_a: float = opts.get("detail_fade_start", 90.0)
	var fade_b: float = opts.get("detail_fade_end", 320.0)
	var tex_key := "none" if albedo_tex == null else (
		albedo_tex.resource_path if albedo_tex.resource_path != "" else str(albedo_tex.get_instance_id()))
	var panel_detail := float(opts.get("panel_detail", 0.0 if bool(opts.get("authored",false)) else 1.0))
	var seam_depth := float(opts.get("seam_depth", .55))
	var bolts := float(opts.get("bolts", .6))
	var key := "%s|%.2f|%.2f|%s|%.1f|%s|%.2f|%.2f|%.2f|%s|%.2f|%s|%.2f|%.0f|%.0f|%d" % [
		albedo.to_html(), metal, rough, emit_col.to_html(), emit_e,
		tex_key, plate, wear, grime, stripe.to_html(), stripe_amt, rim.to_html(), rim_s,
		fade_a, fade_b, 1 if is_trim else 0]
	key += "|authored=%s|%.2f|%.2f|%.2f" % [bool(opts.get("authored",false)),panel_detail,seam_depth,bolts]
	key += "|finish=%s|lacquer=%s|injector=%s" % [finish, lacquer, is_injector]
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = load(HULL_SHADER)
	m.set_shader_parameter("finish_map",FINISH)
	m.set_shader_parameter("finish",finish)
	m.set_shader_parameter("lacquer", lacquer)
	m.set_shader_parameter("injector", is_injector)
	m.set_shader_parameter("base_color", albedo)
	m.set_shader_parameter("use_albedo_tex", albedo_tex != null)
	if albedo_tex:
		m.set_shader_parameter("albedo_tex", albedo_tex)
	m.set_shader_parameter("metallic_amt", metal)
	m.set_shader_parameter("roughness_amt", rough)
	m.set_shader_parameter("emission_color", emit_col)
	m.set_shader_parameter("emission_energy", emit_e)
	m.set_shader_parameter("plate_scale", plate * (0.4 if is_trim else 1.0))
	m.set_shader_parameter("panel_detail", 0.0 if is_trim else panel_detail)
	m.set_shader_parameter("seam_depth", 0.15 if is_trim else seam_depth)
	m.set_shader_parameter("plate_variation", 0.10 if is_trim else 0.35)
	m.set_shader_parameter("wear", 0.0 if is_trim else wear)
	m.set_shader_parameter("grime", 0.0 if is_trim else grime)
	m.set_shader_parameter("bolts", 0.0 if is_trim else bolts)
	m.set_shader_parameter("stripe_color", stripe)
	m.set_shader_parameter("stripe_amount", stripe_amt)
	m.set_shader_parameter("rim_color", rim)
	m.set_shader_parameter("rim_strength", rim_s)
	m.set_shader_parameter("detail_fade_start", fade_a)
	m.set_shader_parameter("detail_fade_end", fade_b)
	m.set_shader_parameter("damage", 0.0)
	_cache[key] = m
	return m

static func _glass_material(src: BaseMaterial3D, opts: Dictionary) -> ShaderMaterial:
	var tint: Color = opts.get("glass_tint", Color(0.10, 0.16, 0.22))
	var tex: Texture2D = src.albedo_texture
	var tex_key := "none" if tex == null else (
		tex.resource_path if tex.resource_path != "" else str(tex.get_instance_id()))
	var key := "glass|%s|%s" % [tint.to_html(), tex_key]
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = load(GLASS_SHADER)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("use_albedo_tex", tex != null)
	if tex:
		m.set_shader_parameter("albedo_tex", tex)
	m.render_priority = 1
	_cache[key] = m
	return m

## Push a 0..1 battle-damage value onto every hull surface of a ship. Shader
## materials are shared, so this duplicates lazily the first time a given ship
## actually takes damage — pristine fleets keep sharing one material each.
static func set_damage(root: Node, amount: float) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		for s in mi.get_surface_override_material_count():
			var m := mi.get_surface_override_material(s)
			if m is ShaderMaterial and (m as ShaderMaterial).shader \
					and (m as ShaderMaterial).shader.resource_path == HULL_SHADER:
				var sm := m as ShaderMaterial
				if not sm.has_meta("owned"):
					sm = sm.duplicate() as ShaderMaterial
					sm.set_meta("owned", true)
					mi.set_surface_override_material(s, sm)
				sm.set_shader_parameter("damage", amount)
