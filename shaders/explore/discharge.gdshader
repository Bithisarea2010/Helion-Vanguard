shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_add, fog_disabled;
uniform float strength = 1.;
void fragment() {
	float r = abs(UV.x*2.-1.);
	float tongue = exp(-r*4.9);
	vec3 glow = vec3(.24,.52,1.0)*tongue*3.2;
	float core = (1.-smoothstep(.035,.18,r))*12.;
	ALBEDO = (vec3(.85,.91,1.)*core+glow) * strength * (.36+UV.y*.64);
	ALPHA = 1.-smoothstep(.63,1.,r);
}
