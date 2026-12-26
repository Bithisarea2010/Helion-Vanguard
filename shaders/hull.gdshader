shader_type spatial;
render_mode cull_back, specular_schlick_ggx;
// =============================================================================
// Helion Vanguard — procedural hard-surface hull.
//
// A single linear three-channel relief tile is shared by the authored
// hard surfaces. Broad geometry, join shadows and abrasion also survive on
// unwrapped legacy meshes via the object-space layers below.
//
//
// COST DISCIPLINE. A first version used a 3x3x3 Worley lattice sampled four
// times per fragment for the bump gradient; it looked right and cost 20 fps.
// This version keeps the look and is roughly an order of magnitude cheaper:
//   * plating is an O(1) rectangular lattice (ships are panelled, not cellular)
//   * the seam height is evaluated ONCE and the normal comes from screen-space
//     derivatives via Mikkelsen surface gradients, not from extra field taps
//   * hashes are multiply-shift, never trigonometric
//   * every noise layer is gated behind a distance LOD
//
// Layers: plating -> seams -> bolts -> edge wear -> grime -> accent stripe ->
//         fresnel rim -> battle damage.
// =============================================================================

uniform vec3 base_color : source_color = vec3(0.55, 0.56, 0.60);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_albedo_tex = false;
uniform float metallic_amt : hint_range(0.0, 1.0) = 0.85;
uniform float roughness_amt : hint_range(0.0, 1.0) = 0.42;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;

uniform float plate_scale = 2.6;          // panel cells per object-space unit
uniform float panel_detail : hint_range(0.0, 1.0) = 1.0;
uniform float seam_depth : hint_range(0.0, 2.0) = 0.55;
uniform float plate_variation : hint_range(0.0, 1.0) = 0.35;
uniform float wear : hint_range(0.0, 1.0) = 0.45;
uniform float grime : hint_range(0.0, 1.0) = 0.40;
uniform float bolts : hint_range(0.0, 1.0) = 0.6;

uniform vec3 stripe_color : source_color = vec3(0.95, 0.55, 0.10);
uniform float stripe_amount : hint_range(0.0, 1.0) = 0.0;

uniform vec3 rim_color : source_color = vec3(0.32, 0.46, 0.80);
uniform float rim_strength : hint_range(0.0, 4.0) = 1.0;

// Shared between opaque and transparent draw passes. Index 0 is reserved
// for the thermal wind vector even on meshes with laminated glass.
instance uniform float service_lights : instance_index(1) = 0.0;
uniform sampler2D finish_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float finish = 0.;
instance uniform vec4 entry_glow : instance_index(0) = vec4(0.0); // hull-space wind direction and normalised flux
uniform float damage : hint_range(0.0, 1.0) = 0.0;   // 0 pristine, 1 wreck
uniform float detail_fade_start = 90.0;
uniform float detail_fade_end = 320.0;
uniform float ao_amount : hint_range(0.0, 1.0) = 1.0;

varying vec3 v_obj;
// COLOR_0 carries the ambient occlusion baked by blender_src/detail_pass.py.
// Meshes without the attribute get white from Godot, so this degrades cleanly.
varying float v_ao;

// ------------------------------------------------------------------ noise kit
// multiply-shift hash: no sin(), which is what made the first draft expensive
float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
		mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
		mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// distance from the point to the nearest wall of its lattice cell (0 at the
// seam, 0.5 at the plate centre) plus a stable per-plate random id
vec2 lattice(vec3 q) {
	vec3 d = vec3(0.5) - abs(fract(q) - 0.5);
	return vec2(min(min(d.x, d.y), d.z), hash13(floor(q)));
}

void vertex() {
	v_obj = VERTEX;
	v_ao = mix(1.0, COLOR.r, ao_amount);
}

void fragment() {
	vec3 albedo = base_color;
	if (use_albedo_tex) {
		albedo *= texture(albedo_tex, UV).rgb;
	}
	float rough = roughness_amt;
	float metal = metallic_amt;
	vec3 emit = emission_color * emission_energy;

	// the fresnel rim must come from the GEOMETRIC normal: taking it after the
	// seam bump lights up every panel gap and the hull turns into a glowing
	// wireframe grid
	vec3 geo_n = normalize(NORMAL);

	float dist = length(VERTEX);
	float lod = 1.0 - smoothstep(detail_fade_start, detail_fade_end, dist);

	if (lod > 0.004 && panel_detail > 0.0) {
		// --- plating ---------------------------------------------------------
		// two lattices at different scales and orientations, warped by a single
		// low-frequency noise, so plates read as irregular hull sections rather
		// than graph paper
		float w = vnoise(v_obj * 0.55) - 0.5;
		vec3 q = v_obj * plate_scale + vec3(w * 0.14);

		// Procedural mip. `px` is roughly how many lattice cells one pixel spans;
		// once a cell is smaller than a pixel the pattern must dissolve into its
		// average or it aliases into glitter (which is exactly what the first
		// tuning pass did to the wings).
		float px = length(fwidth(q));
		float sharp = lod * (1.0 - smoothstep(0.10, 0.55, px)) * panel_detail;

		vec2 a = lattice(q);
		// second lattice: coarser, rotated 30 deg in XZ, offset
		vec3 q2 = vec3(q.x * 0.866 - q.z * 0.5, q.y, q.x * 0.5 + q.z * 0.866) * 0.47
			+ vec3(3.7, 1.9, 8.1);
		vec2 b = lattice(q2);
		float border = min(a.x, b.x);
		float plate_rand = fract(a.y + b.y * 0.61);

		// seam width tracks the pixel footprint, so gaps stay one crisp line
		// close up and blur away smoothly instead of shimmering
		float sw = 0.017;
		float aa = max(px * 0.5, 0.002);
		float seam = (1.0 - smoothstep(sw - aa, sw + aa, border)) * sharp;

		// per-plate tonal and roughness jitter — the thing that makes a hull
		// look assembled from parts instead of moulded in one piece
		albedo *= 1.0 + (plate_rand - 0.5) * plate_variation * sharp;
		rough = clamp(rough + (plate_rand - 0.5) * 0.22 * sharp, 0.05, 1.0);

		// --- bolts ------------------------------------------------------------
		float bolt_field = 0.0;
		if (bolts > 0.001 && sharp > 0.35) {
			vec3 bq = q * 2.0;
			vec3 bcell = floor(bq);
			if (hash13(bcell + 5.31) > 1.0 - bolts * 0.16) {
				float br = length(fract(bq) - 0.5);
				bolt_field = (1.-smoothstep(0.11, 0.22, br)) * (1.-smoothstep(0.02, 0.09, border)) * sharp;
			}
		}

		// --- seam + bolt height, ONE evaluation ------------------------------
		float height = -seam + bolt_field * 0.7;

		// Mikkelsen surface-gradient bump: derive the normal tilt from the
		// screen-space derivatives of the height we already computed, instead of
		// re-sampling the field three more times
		vec3 dpdx = dFdx(VERTEX);
		vec3 dpdy = dFdy(VERTEX);
		vec3 r1 = cross(dpdy, geo_n);
		vec3 r2 = cross(geo_n, dpdx);
		float det = dot(dpdx, r1);
		vec3 sgrad = sign(det) * (dFdx(height) * r1 + dFdy(height) * r2);
		NORMAL = normalize(abs(det) * geo_n - (seam_depth * 0.05) * sgrad);

		albedo *= 1.0 - seam * 0.28;
		rough = clamp(rough + seam * 0.26, 0.05, 1.0);
		albedo = mix(albedo, albedo * 1.5, bolt_field * 0.45);
		rough = clamp(rough - bolt_field * 0.18, 0.05, 1.0);

		// --- edge wear + grime, sharing one noise lookup ----------------------
		float dirt = vnoise(v_obj * 1.1 + vec3(41.0));
		float wear_mask = wear * (1.-smoothstep(0.02, 0.16, border)) * smoothstep(0.45, 0.75, dirt) * sharp;
		albedo = mix(albedo, vec3(0.66, 0.67, 0.70), wear_mask * 0.32);
		metal = mix(metal, 1.0, wear_mask * 0.55);
		rough = clamp(rough - wear_mask * 0.18, 0.05, 1.0);

		// grime is low frequency, so it survives the whole LOD range
		float soot = smoothstep(0.58, 0.88, dirt) * grime * lod * panel_detail;
		albedo *= 1.0 - soot * 0.40;
		rough = clamp(rough + soot * 0.30, 0.05, 1.0);
		metal *= 1.0 - soot * 0.45;
	}

	// One tile covers 1.72 m of skin. Values are linear data. Filter both
	// samples in UV space so a moving wing cannot scintillate on the horizon.
	float proximity = 1.-smoothstep(8.,39.,dist);
	if (finish>.01 && proximity>.001) {
		vec2 m = UV/1.72;
		vec3 grain = texture(finish_map,m).rgb - vec3(.5);
		vec3 film = texture(finish_map,vec2(-m.y,m.x)*.391+vec2(.195,.831)).rgb - vec3(.5);
		float material = smoothstep(.72,.99,finish);
		float tool = mix(grain.g,grain.r,material);
		float scale = proximity*min(1.,finish*1.6);
		float scored = max(.0,-grain.b*2.0);
		float pit = smoothstep(.11,.79,scored)*min(1.,wear*2.8+.20)*scale;
		float shine = smoothstep(.043,.31,grain.b)*scale;
		float rind = tool*.36+film.g*.50+.18*film.r;
		float stain = smoothstep(.056,.29,film.g)*scale;
		albedo *= 1.+(.16*rind-.23*stain*grime)*scale;
		albedo = mix(albedo,vec3(.24,.278,.309),pit*.43);
		albedo += vec3(.075,.078,.081)*shine;
		metal = mix(metal,.82,pit*.68);
		rough = clamp(rough+scale*(rind*.40+.048*stain+.109*pit-.158*shine),.13,.91);
		// 2x2 broken twill below the clear resin of the carbon composite.
		float weave = 0.;
		if (finish>1.21) {
			vec2 cells = vec2(UV.x-UV.y,UV.x+UV.y)*81.;
			float band = mod(floor(cells.x)+floor(cells.y),4.);
			float x = mix(cells.x,cells.y,step(2.,band));
			weave = cos(TAU*x)*(1.-smoothstep(.2,.66,length(fwidth(cells))));
			albedo *= 1.-.096*weave;
		}
		float depth = (tool*.00069+film.g*.00113+grain.b*.0024+.00014*weave)*scale;
		vec3 a = dFdx(VERTEX);
		vec3 b = dFdy(VERTEX);
		vec3 dx = cross(b,geo_n);
		vec3 dy = cross(geo_n,a);
		float det = dot(a,dx);
		vec3 tilt = (dFdx(depth)*dx+dFdy(depth)*dy)*sign(det)/max(1.e-10,abs(det));
		NORMAL = normalize(NORMAL-tilt*inversesqrt(1.+6.*dot(tilt,tilt)));
	}
	if (service_lights>.0 && finish>.01) {
		// Convolve the same finite ceiling fixtures seen in the canopy
		// with a roughness-dependent lobe. Keep the warm and cool banks
		// fixed to their actual world coordinates as the article rotates.
		vec3 ray = mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
		vec3 pt = (INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz;
		float t = (12.9-pt.y)/max(ray.y,.001);
		vec2 box = pt.xz+ray.xz*t;
		float spread = 1.+rough*rough*.83*t;
		float x = (abs(box.x)-8.8)/spread;
		float fall = exp(-x*x*1.98)*smoothstep(.08,.38,ray.y);
		float footprint = 1.-smoothstep(17.,22.+spread,abs(box.y));
		vec3 dye = mix(vec3(1.,.79,.61),vec3(.59,.78,1.),step(.0,box.x));
		float F = .048+.48*metal+.47*pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),4.);
		emit += dye*footprint*fall*F*1.15/max(1.,spread)*(.45+.55*v_ao);
	}

	// --- faction accent stripes ----------------------------------------------
	if (stripe_amount > 0.001) {
		float band = abs(fract(v_obj.z * 0.09 + 0.5) - 0.5) * 2.0;
		float s = smoothstep(0.88, 0.97, band) * step(0.15, abs(v_obj.x));
		albedo = mix(albedo, stripe_color, s * stripe_amount);
		metal = mix(metal, 0.35, s * stripe_amount);
	}

	// --- battle damage --------------------------------------------------------
	if (damage > 0.004) {
		float burn = vnoise(v_obj * 2.2 + vec3(77.0));
		float scorch = smoothstep(0.95 - damage * 0.75, 1.02 - damage * 0.75, burn);
		albedo = mix(albedo, vec3(0.045, 0.035, 0.030), scorch * 0.85);
		rough = clamp(rough + scorch * 0.4, 0.05, 1.0);
		metal *= 1.0 - scorch * 0.7;
		emit += vec3(1.0, 0.30, 0.06) * smoothstep(0.90, 1.0, burn) * damage * 2.6;
	}

	// baked contact occlusion: darkens the crevices between greebles and hull,
	// the one cue the procedural layers above cannot invent
	// Baked contact occlusion darkens the crevices between greebles and hull —
	// the one cue the procedural layers cannot invent. Applied ONCE and gently:
	// stacking it into albedo, specular and AO together crushed the hulls black.
	ALBEDO = albedo * (0.72 + 0.28 * v_ao);
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = 0.5;
	AO = v_ao;
	AO_LIGHT_AFFECT = 0.30;

	float fres = pow(1.0 - clamp(dot(geo_n, VIEW), 0.0, 1.0), 4.0);
	if (entry_glow.w > 0.001) {
		vec3 body_n = normalize(transpose(mat3(VIEW_MATRIX*MODEL_MATRIX)) * geo_n);
		float facing = max(0.0,dot(body_n,entry_glow.xyz));
		float conduction = pow(facing,1.65)*1.12 + fres*0.68;
		emit += vec3(1.0,.111,.018)*conduction*entry_glow.w*1.64;
	}
	EMISSION = emit + rim_color * fres * rim_strength * 0.35;
}
