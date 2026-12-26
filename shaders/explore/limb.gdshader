shader_type spatial;
render_mode cull_front, unshaded, blend_mix, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;
// Integrate scattering through the curved shell up to the nearest opaque surface.
// This gives real limb thickness in vacuum, including the thin sunset terminator.
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 sun_direction = vec3(-.5,.4,-.7);
uniform float radius = 60000.;
uniform float top = 9000.;
uniform float arid = 0.;
uniform vec3 eye;
uniform float foreground = 0.;
void fragment() {
	vec3 ray = normalize((INV_VIEW_MATRIX * vec4(-VIEW,0.)).xyz);
	float b = dot(eye,ray);
	float r = length(eye);
	float discriminant = b*b - (r*r-(radius+top)*(radius+top));
	if (discriminant<=0.) {discard;}
	float chord = sqrt(discriminant);
	float t0 = max(0.,-b-chord);
	float raw = texture(scene_depth, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.-1.,raw,1.);
	float t1 = min(-b+chord,length(vp.xyz) / max(vp.w,1.e-7));
	if (t1 <= t0 + 1.) {discard;}
	float span = t1-t0;
	float delta = span/8.;
	vec3 p = eye+ray*(t0+delta*.5);
	float absorption = 0.;
	float scatter = 0.;
	float twilight = 0.;
	float aerosols = 0.;
	float curvature = sqrt(2.*top/radius);
	for(int i=0;i<8;i++){
		float distance_to_center = length(p);
		float h = max(0.,(distance_to_center-radius)/top);
		float air = exp2(-h*9.5);
		float den = air*delta/top;
		// At altitude the sun still reaches the stratosphere when the
		// ground is in shadow. Warm transmission follows that curved edge.
		float elevation = dot(p,sun_direction)/distance_to_center;
		float grazing = elevation+sqrt(h)*curvature*.69;
		float sunlit = smoothstep(-.137,.184,grazing);
		absorption += den;
		scatter += den*sunlit;
		aerosols += den*air;
		twilight += den*exp2(-abs(grazing-.041)*21.);
		p += ray * delta;
	}
	float forward = max(0.,dot(ray,sun_direction));
	float glow = 1.-exp(-scatter*2.18);
	float weight = 1./max(.0001,absorption);
	float low_air = smoothstep(.053,.62,aerosols*weight);
	float opacity = 1.-exp(-absorption*(1.19+.57*glow));
	// Short-scale aerosols bleach the lower edge. At greater tangent
	// altitudes the thinner molecular atmosphere stays deeply coloured.
	vec3 high = mix(vec3(.016,.099,.60),vec3(.83,.145,.041),arid);
	vec3 pearl = mix(vec3(.369,.727,1.04),vec3(1.,.61,.303),arid);
	vec3 col = mix(high,pearl,glow*(.43+.57*low_air));
	col *= .029 + 1.04*scatter*weight;
	float copper = twilight*weight;
	col *= 1.-copper*.49;
	col += vec3(1.0,.273,.058)*copper*(.61+2.67*pow(forward,7.));
	col += vec3(1.,.80,.55)*pow(forward,68.)*(.29+.55*low_air);
	float fade = smoothstep(980.,5400.,r-radius);
	ALBEDO = col;
	ALPHA = clamp(opacity*fade*.91,0.,.94)*(1.-foreground);
}
