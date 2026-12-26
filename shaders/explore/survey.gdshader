shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, blend_add, fog_disabled;

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 center;
uniform vec3 vertical;
uniform float time;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float depth = textureLod(scene_depth, SCREEN_UV, 0.).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.-1.,depth,1.);
	vec3 p = (INV_VIEW_MATRIX * vec4(v.xyz/max(v.w,1e-6),1.)).xyz - center;
	float distance = length(p);
	float altitude = dot(p,vertical);
	float pulse = (time-.09)*8.55-distance;
	float edge = max(.032, fwidth(distance)*1.1);
	float arc = (1.-smoothstep(edge,edge*2.,abs(pulse)))*.76;
	float contour = abs(fract(altitude*3.+.5)-.5);
	float trail = exp(-max(0.,pulse)*.65)*smoothstep(-.05,.10,pulse);
	float topo = 1.-smoothstep(.007,.027+fwidth(altitude)*2.,contour);
	float signal = (arc + (.085 + .31*topo)*trail)*smoothstep(.2,.72,-v.z/max(v.w,1e-6));
	signal *= (1.-smoothstep(12.,13.4,distance))*(1.-smoothstep(1.48,1.94,time));
	ALBEDO = vec3(.115,1.65,2.38)*signal;
	ALPHA = depth > 0.00001 ? 1.0 : 0.;
}
