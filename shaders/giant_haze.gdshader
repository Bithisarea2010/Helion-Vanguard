shader_type spatial;
render_mode cull_back, blend_add, depth_draw_never, shadows_disabled, unshaded;
// Slant optical depth above the opaque disc. This proxy shell never writes
// depth. Close ships, ring particles and terrain can all obscure its limb.
uniform vec3 sunlight = vec3(.32,.43,.84);
uniform vec3 density_color : source_color = vec3(.42,.68,1.);
uniform float power = 1.;
uniform float radius_ratio = 1.034;
varying vec3 radial;
void vertex() {
	radial = normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment() {
	vec3 v = normalize((INV_VIEW_MATRIX*vec4(VIEW,0.)).xyz);
	vec3 r = normalize(radial);
	vec3 tangent = (r-v*dot(v,r))*radius_ratio;
	float h = length(tangent)-1.;
	float feather = clamp(fwidth(h),.0005,.006);
	if(h < -.012) discard;
	vec3 normal = normalize(tangent);
	float day = smoothstep(-.19,.28,dot(normal,sunlight));
	float scatter = pow(clamp(dot(sunlight,-v),0.,1.),6.);
	float column = exp(-max(h,0.)*205.);
	float extent = (1.-smoothstep(.017,.033,h))*smoothstep(-.009,feather,h);
	float glow = exp(-max(h,0.)*590.);
	vec3 rim = mix(density_color,vec3(1.,.72,.46),scatter*.55);
	ALBEDO = (rim*(column*.87+glow*.58)+vec3(.11,.29,.49)*column*column)*power;
	ALPHA = clamp(extent*(.024+.57*day+.84*scatter*(day+.06)),0.,1.);
}
