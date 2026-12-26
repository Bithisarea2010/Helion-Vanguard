shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;

// A finite luminous jet, in nozzle radii across and nozzle lengths aft.
// Rasterize the entrance face once. Find the exit analytically so the
// sample positions and optical thickness agree from every viewing angle.
uniform vec3 core_color : source_color = vec3(.85,.95,1.);
uniform vec3 tail_color : source_color = vec3(.2,.55,1.);
uniform vec3 burn_color : source_color = vec3(.65,.84,1.);
uniform float intensity : hint_range(0.,4.) = 1.;
uniform float mach : hint_range(0.,1.) = 0.;
uniform float seed = 0.;
varying vec3 local_point;
varying flat vec3 local_eye;

void vertex() {
	local_point = VERTEX;
	local_eye = inverse(MODELVIEW_MATRIX)[3].xyz;
}

void fragment() {
	vec3 d = normalize(local_point-local_eye);
	float a = max(dot(d.xz,d.xz),1.e-7);
	float b = dot(d.xz,local_point.xz);
	float c = dot(local_point.xz,local_point.xz)-2.7225;
	float wall = (sqrt(max(b*b-a*c,0.))-b)/a;
	float cap = (.5-sign(d.y)*local_point.y)/max(abs(d.y),1.e-6);
	float span = max(0.,min(cap,wall));
	float step_length = span/9.;
	float time = TIME*(4.5+2.6*mach)+seed;
	vec3 hot = mix(core_color,burn_color,mach);
	vec3 radiance = vec3(0.);
	for (int i=0; i<9; i++) {
		vec3 p = local_point + d*(float(i)+.5)*step_length;
		float t = clamp(p.y+.5,0.,1.);
		float scroll = t*21.-time;
		vec2 knot = vec2(sin(scroll*1.41+p.z*2.7),cos(scroll*.86+p.x*2.6));
		p.xz += knot*t*(.065+.08*t);
		float radius = length(p.xz);
		float ripple = sin(t*(35.+mach*11.)-.09*sin(time)+.19*radius);
		float shock = (1.-t)*mach;
		float width = .91-.48*t+.16*shock*ripple;
		float normalized_radius = radius/width;
		float envelope = 1.-smoothstep(.76,1.,t);
		float core = exp(-4.2*normalized_radius*normalized_radius);
		float layer = (normalized_radius-.78)*5.1;
		float rim = exp(-layer*layer);
		float cell = max(0.,-ripple-abs(normalized_radius)*.84);
		cell = cell*cell*shock;
		float density = envelope*exp(-t*mix(3.2,1.92,mach));
		vec3 color = mix(hot,tail_color,smoothstep(.02,.42,t+radius*.26));
		radiance += density*(color*(core*.86+rim*.59)+cell*hot*1.85+tail_color*core*.44);
	}
	// The axial view looks down the full jet. Keep the annular injector
	// visible behind the plasma, even when the afterburner is engaged.
	float optical_step = step_length*mix(1.,2.05,d.y*d.y);
	float flicker = 1.+.037*sin(time*4.4)*cos(time*3.1);
	ALBEDO = radiance * (optical_step*flicker*intensity*1.16);
	ALPHA = 1.;
}
