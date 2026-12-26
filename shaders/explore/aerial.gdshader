shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, blend_mix, fog_disabled;
#include "res://shaders/explore/air_column.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;

// Cull the window to distant opaque objects. Separated orbits guarantee
// that the nearest foreign surface is farther than the local horizon.
void vertex() {
	POSITION = vec4(VERTEX.xy,1.,1.);
}

void fragment() {
	float depth = textureLod(scene_depth,SCREEN_UV,0.).r;
	if (depth<=0.) {discard;}
	vec4 v = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
	if (length(v.xyz)<41000.*v.w) {discard;}
	vec3 ray = normalize(mat3(INV_VIEW_MATRIX)*v.xyz);
	vec4 column = air_column(ray);
	float a = min(.993,column.a*(.78+.22*overcast));
	ALBEDO = column.rgb/max(.001,column.a);
	ALPHA = a;
}
