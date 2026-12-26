shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler3D dust_field : filter_linear, repeat_enable;
uniform vec3 sand = vec3(.48,.33,.198);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX*mat4(vec4(INV_VIEW_MATRIX[0].xyz*length(MODEL_MATRIX[0].xyz),0.),
		vec4(INV_VIEW_MATRIX[1].xyz*length(MODEL_MATRIX[1].xyz),0.),
		vec4(INV_VIEW_MATRIX[2].xyz*length(MODEL_MATRIX[2].xyz),0.), MODEL_MATRIX[3]);
}
void fragment() {
	vec2 st = 2.*UV-1.;
	float fade = 1.-smoothstep(.05,.96,dot(st,st));
	vec4 haze = texture(dust_field,vec3(st*.124, TIME*.105+COLOR.r));
	ALBEDO = sand * (.70+.57*haze.a);
	ALPHA = COLOR.a * fade * smoothstep(.16,.88,haze.r+.14*haze.g);
}
