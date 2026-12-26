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
	float mu = dot(normal,sunlight);
	float above = max(h,0.);
	// At the terminator the high layer is still lit beyond the
	// horizon. Separate the cold molecular rim from the amber haze.
	float grazing = mu+sqrt(2.*above)*.57;
	float day = smoothstep(-.19,.28,grazing);
	float scatter = pow(clamp(dot(sunlight,-v),0.,1.),6.);
	float column = exp(-above*189.);
	float extent = (1.-smoothstep(.017,.033,h))*smoothstep(-.009,feather,h);
	float glow = column*column*column;
	float dusk = 1.-smoothstep(.02,.274,abs(grazing));
	vec3 rim = mix(density_color,vec3(1.,.72,.46),scatter*.49);
	vec3 stratosphere = mix(rim*vec3(.41,.718,1.29),rim,column);
	vec3 aerosol = mix(rim,vec3(1.,.416,.171),.62*dusk);
	ALBEDO = (stratosphere*column*.79+aerosol*glow*.69+vec3(.097,.263,.408)*column*column)*power;
	ALPHA = clamp(extent*(.024+.57*day+.84*scatter*(day+.06)),0.,1.);
}
