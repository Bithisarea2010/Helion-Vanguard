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
	for(int i=0;i<8;i++){
		float h = max(0.,(length(p)-radius)/top);
		float den = exp2(-h*9.5)*delta/top;
		float a = dot(normalize(p),sun_direction);
		float sunlit = smoothstep(-.18,.25,a+sqrt(h)*.125);
		absorption += den;
		scatter += den * sunlit;
		twilight += den * exp2(-abs(a+.035)*14.);
		p += ray * delta;
	}
	float forward = max(0.,dot(ray,sun_direction));
	float glow = 1.-exp(-scatter*2.5);
	float opacity = 1.-exp(-absorption*1.68);
	vec3 middle = mix(vec3(.048,.205,.57),vec3(.87,.244,.082),arid);
	vec3 col = mix(middle,mix(vec3(.43,.75,1.),vec3(1.,.62,.31),arid),glow);
	col *= .04 + 1.08*scatter/max(.0001,absorption);
	col += vec3(1.0,.263,.052)*twilight/max(.0001,absorption)*(.65+2.8*pow(forward,7.));
	col += vec3(1.,.80,.55)*pow(forward,68.)*.84;
	float fade = smoothstep(980.,5400.,r-radius);
	ALBEDO = col;
	ALPHA = clamp(opacity*fade*.91,0.,.94)*(1.-foreground);
}
