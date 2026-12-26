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
uniform float motion : hint_range(0.,1.) = 1.;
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
	// Throttle controls compression and the width of the shear layer. Keep
	// phase independent of throttle to avoid a jump late in a long flight.
	float time = TIME * 5.7 * motion + seed;
	float cycles = 3.63 + mach * .88;
	float axial_step = step_length * abs(d.y) * cycles;
	// Suppress the individual shock fronts when the view ray covers several
	// cycles. Nine samples still recover the optical thickness down the axis.
	float resolved = 1. - smoothstep(.105,.38,axial_step);
	float pressure = mach * resolved;
	float flutter = sin(time * .57) * .014 * motion;
	vec3 hot = mix(core_color,burn_color,mach);
	vec3 radiance = vec3(0.);
	for (int i=0; i<9; i++) {
		vec3 p = local_point + d*(float(i)+.5)*step_length;
		float t = clamp(p.y+.5,0.,1.);
		float scroll = t*21.-time;
		vec2 knot = vec2(sin(scroll*1.41+p.z*2.7),cos(scroll*.86+p.x*2.6));
		p.xz += knot*t*(.055+.132*t)*(.55+.45*motion);
		float radius = length(p.xz);
		// The initial expansion reflects off the outer flow. Subsequent
		// cells shorten as the pressure relaxes, with a folded conical shock
		// converging at the axis and diverging towards the next shoulder.
		float phase = t*(cycles+.52*t)+flutter*t;
		float ripple = sin(phase*TAU);
		float shock = (1.-t)*pressure;
		float width = .91-.48*t+.146*shock*ripple;
		float normalized_radius = radius/width;
		float envelope = 1.-smoothstep(.76,1.,t);
		float core = exp(-4.2*normalized_radius*normalized_radius);
		float layer = (normalized_radius-.79)*(5.82-1.6*t);
		float rim = exp(-layer*layer);
		float front = abs(fract(phase+.16)-.5)*1.59;
		float cell = max(0.,1.-abs(normalized_radius-front)*4.8);
		cell = cell*cell*shock*(1.-.44*front);
		float density = envelope*exp(-t*mix(3.2,1.92,mach));
		vec3 color = mix(hot,tail_color,smoothstep(.015,.39,t+radius*.29));
		vec3 sheath = mix(color,tail_color,.68);
		radiance += density*(color*core*.92 + sheath*rim*.69 + cell*hot*1.34
				+ tail_color*core*(.37+.19*(mach-pressure)));
	}
	// The axial view looks down the full jet. Keep the annular injector
	// visible behind the plasma, even when the afterburner is engaged.
	float optical_step = step_length*mix(1.,2.05,d.y*d.y);
	float flicker = 1.+.026*motion*sin(time*2.7)*cos(time*1.4);
	ALBEDO = radiance * (optical_step*flicker*intensity*1.16);
	ALPHA = 1.;
}
