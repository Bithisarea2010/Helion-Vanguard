shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, blend_mix, fog_disabled;

// Local suspended water and mineral dust. The same integral ends at the
// cockpit seal, the first solid surface or the top of the local air mass.
// It runs after weather/cloud shells, which are absent from the depth buffer.
uniform sampler2D camera_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler3D field : filter_linear, repeat_enable;
uniform vec3 origin;
uniform vec3 up;
uniform vec3 sun;
uniform vec3 haze;
uniform vec3 drift;
uniform vec3 sunlight;
uniform float scattering;
uniform float mineral;
uniform float water_height;
uniform float overcast;
uniform float immersed;
uniform float illumination;
uniform int steps;

void vertex() {
	POSITION = vec4(VERTEX.xy,1.,1.);
}

void fragment() {
	float raw = textureLod(camera_depth,SCREEN_UV,0.).r;
	vec4 p_view = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	float dist = length(p_view.xyz)/max(p_view.w,1.e-7);
	if (dist<1.6) {discard;}
	vec3 d = normalize(mat3(INV_VIEW_MATRIX)*p_view.xyz);
	float altitude = dot(d,up);
	// The sea is transparent. Intersect its local tangent plane so the mist
	// stops at the water's surface rather than the ocean floor.
	if (altitude<-.001 && water_height>0.) {
		dist = min(dist,water_height/max(.001,-altitude));
	}
	float forward = max(0.,dot(d,sun));
	float daylight = max(.0,dot(up,sun));
	float phase = .075+pow(forward,6.)*.55+pow(forward,30.)*1.14;
	float limit = mix(4200.,260.,immersed);
	float height_falloff = mix(1./670.,1./215.,mineral);
	float step_len = min(dist,limit)/float(steps);
	float trans = 1.;
	vec3 radiance = vec3(0.);
	vec3 beam = phase*sunlight*illumination*(.12+daylight*.64);
	vec3 scatter = haze*(1.+.22*altitude-.12*overcast)+beam;
	float advance = 0.;
	for (int i=0; i<16; i++) {
		if (i>=steps || trans<.018) { break; }
		// Quadratic spacing reserves the first samples for the near field.
		float k = float(i);
		float delta = step_len*(1.+2.*k)/float(steps);
		float t = advance+.5*delta;
		advance += delta;
		vec3 location = d*t;
		float y = altitude*t;
		vec3 q = (origin+location-drift)*.00146;
		q += up * (dot(q,up)*.83);
		vec4 coarse = textureLod(field,q,0.);
		vec4 fine = textureLod(field,q*3.23 + coarse.a*.13,0.);
		float billow = coarse.a*.36+coarse.r*.32+fine.g*.22+fine.r*.10;
		float load = smoothstep(.16,.83,billow);
		float rho = scattering*mix(.24,1.66,load);
		rho *= exp(-max(0.,y)*height_falloff*(1.-immersed));
		float opacity = 1.-exp(-delta*rho);
		vec3 tint = scatter*(.73+.52*load);
		tint = mix(tint,tint*vec3(1.11,.88,.66),mineral*load);
		radiance += trans*opacity*tint;
		trans *= 1.-opacity;
	}
	if (trans>.9998) {discard;}
	ALBEDO = radiance/max(.0001,1.-trans);
	ALPHA = 1.-trans;
}
