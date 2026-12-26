shader_type spatial;
render_mode cull_back, specular_schlick_ggx;
// A colour-calibrated coating on the curved pressure dome. The pilot's
// outward camera supplies actual local scenery without reflecting the helmet.
uniform samplerCube horizon : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D laminate : filter_linear_mipmap, repeat_enable;
uniform mat3 to_optical;
varying vec3 local_point;

void vertex() {
	local_point = VERTEX;
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec3 normal = normalize(NORMAL);
	float incidence = clamp(dot(normal,VIEW),0.,1.);
	float grazing = pow(1.-incidence,4.);
	vec3 ray = to_optical*mat3(INV_VIEW_MATRIX)*reflect(-VIEW,normal);
	vec2 uv = vec2(atan(local_point.x,-local_point.z),local_point.y*6.6)*.208;
	vec3 chip = texture(laminate,uv).rgb-vec3(.5);
	float score = smoothstep(.16,.47,abs(chip.b));
	vec3 scene = textureLod(horizon,ray,.51+1.93*grazing).rgb;
	vec3 glass = mix(vec3(1.,.559,.221),vec3(.42,.64,.87),clamp(.055+grazing*1.1,.0,1.));
	float contrast = clamp(1.05+chip.g*.09-.25*score,.72,1.25);
	ALBEDO = base*.44+score*.038;
	METALLIC = .756;
	ROUGHNESS = clamp(.13+chip.r*.037+score*.12,.087,.285);
	SPECULAR = .54;
	EMISSION = glass*scene*(.48+1.06*sqrt(base.r))*contrast + vec3(.003,.002,.001);
}
