shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx, diffuse_burley;
// Helion Vanguard — cockpit canopy glass. Thin, dark and slightly iridescent,
// with a bright grazing-angle sheen so the bubble reads as glass instead of the
// opaque black hole a plain transparent StandardMaterial3D produces in space.

uniform vec3 tint : source_color = vec3(0.10, 0.16, 0.22);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_albedo_tex = false;
uniform vec3 sheen_color : source_color = vec3(0.55, 0.78, 1.0);
uniform float base_alpha : hint_range(0.0, 1.0) = 0.37;
uniform float sheen_strength : hint_range(0.0, 4.0) = 1.4;
uniform float smudge : hint_range(0.0, 1.0) = 0.35;

instance uniform float service_lights : instance_index(1) = 0.0;
varying vec3 v_obj;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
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

void vertex() {
	v_obj = VERTEX;
}

// Project the reflected ray onto the actual service-bay ceiling. Two
// segmented strips and their falloff soften across the laminated screen.
// Computing these finite lights keeps the highlight stable as the turntable
// rotates without a second viewport or a per-frame environment capture.
vec3 bay_strips(vec3 pos, vec3 r) {
	float t = (12.9-pos.y)/max(r.y,.001);
	vec2 at = pos.xz + r.xz*t;
	float strip = abs(abs(at.x)-8.8);
	float cut = abs(fract((at.y+.8)/4.2)-.5);
	float frame = 1.-smoothstep(.405,.445,cut);
	float visible = smoothstep(.10,.24,r.y)*(1.-smoothstep(19.,22.,abs(at.y)));
	float light = (1.-smoothstep(.52,.96,strip)) * frame;
	float spill = exp(-strip*1.6);
	return mix(vec3(1.,.75,.53),vec3(.48,.73,1.),step(0.,at.x)) * visible * (light+.42*spill);
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float cos_v = clamp(dot(n,VIEW),0.,1.);
	float fres = pow(1.-cos_v,3.2);
	// The solar coating darkens at shallow angles. A second reflection off
	// the inner lamination has a weak amber/indigo shift at grazing angles.
	float nanoscale = vnoise(v_obj*3.1);
	float dirt = vnoise(v_obj * 14.0) * 0.5 + vnoise(v_obj * 41.0) * 0.5;
	vec3 tex_color = vec3(1.0);
	if (use_albedo_tex) tex_color = texture(albedo_tex, UV).rgb;
	vec3 wave = vec3(.5) + .5*cos(vec3(1.,1.24,1.51)*(8.4*cos_v+.6*nanoscale)+.3);
	vec3 sheen = mix(sheen_color,vec3(.63,.42,.18),fres*.7);
	vec3 film = mix(vec3(.44,.67,.91),wave,.27);
	vec3 refl = reflect(-VIEW,n);
	vec3 wr = (INV_VIEW_MATRIX * vec4(refl,0.)).xyz;
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX,1.)).xyz;
	ALBEDO = tint * tex_color * (.26+.44*dirt);
	METALLIC = .095;
	SPECULAR = .155;
	ROUGHNESS = .196 + smudge*(dirt-.5)*.11;
	vec3 outshine = (.028 + .039*max(.0,wr.y))*film;
	outshine += sheen*fres*sheen_strength*.36;
	if (service_lights>.0) outshine += bay_strips(world,wr)*(.42+.68*fres)*film;
	EMISSION = outshine;
	ALPHA = clamp(base_alpha + fres * .46 + (dirt-.5)*smudge*.13, .0, .93);
}
