// Bind once per liquid planet with OceanDynamics. Wavelengths divide a
// 256 metre period, keeping camera-relative sampling precise across rebases.
uniform bool liquid_dynamics = false;
uniform float ocean_gravity = 9.81;
uniform float camera_level = 0.;
uniform sampler2D breaker_data : filter_linear_mipmap, repeat_enable;
uniform int pulse_count = 0;
uniform vec4 pulses[8];
uniform vec2 pulse_profiles[8];
uniform int jet_count = 0;
uniform vec4 jets[4];
uniform float jet_power = 0.;

vec4 swell_term(vec3 p, vec3 cycles, float amplitude, float phi, float seconds) {
	vec3 k = cycles*(TAU/256.);
	float a = dot(k,p) - seconds*sqrt(ocean_gravity*length(k)) + phi;
	return amplitude*vec4(k*cos(a),sin(a));
}

vec4 bulk_motion(vec3 p, float seconds) {
	vec4 h = swell_term(p,vec3(7.,2.,3.),.084,.72,seconds);
	h += swell_term(p,vec3(14.,-3.,-4.),.057,-1.61,seconds);
	h += swell_term(p,vec3(21.,7.,16.),.034,2.74,seconds);
	h += swell_term(p,vec3(38.,-4.,9.),.021,-.11,seconds);
	return h;
}

float shoal_chart(vec3 up, out vec2 uv) {
	vec3 frame = basin_frame * up;
	uv = vec2(0.);
	if (!has_basin || frame.y<.996) {return 0.;}
	vec2 q = vec2(frame.x,-frame.z)*(basin_scale.x/frame.y) - vec2(0.,basin_scale.y);
	uv = q+.5;
	return 1.-smoothstep(.425,.497,max(abs(q.x),abs(q.y)));
}

// Wave trains bend toward shallower contours. d(sqrt(depth))/d(depth)
// rises toward shore, compressing the wavelengths as celerity falls.
vec4 ocean_profile(vec3 p, vec3 normal, float seconds, float wind, bool fine,
		out float spilling) {
	vec4 field = bulk_motion(p,seconds);
	vec2 uv;
	float shore = shoal_chart(normal,uv);
	spilling = 0.;
	if (shore>0.) {
		float bed = -textureLod(basin_depth,uv,0.).r;
		shore *= (1.-smoothstep(2.4,6.6,bed))*smoothstep(-.37,.11,bed);
		if (shore>.001) {
			float d = sqrt(max(.12,.49+bed));
			float theta = 8.6*d + seconds*2.35;
			theta += .68*sin(dot(p,vec3(7.,2.,3.))*(TAU/256.)-seconds*.47);
			float front = sin(theta) - .21*cos(theta*2.);
			field *= 1.-.33*shore;
			field.w += .083*shore*front;
			spilling = shore*smoothstep(.15,1.08,front);
			if (fine) {
				vec2 dx = vec2(1./1024.,0.);
				float ex = textureLod(basin_depth,uv-dx,0.).r-textureLod(basin_depth,uv+dx,0.).r;
				float ey = textureLod(basin_depth,uv-dx.yx,0.).r-textureLod(basin_depth,uv+dx.yx,0.).r;
				vec3 slope = transpose(basin_frame)*vec3(ex,0.,-ey)*.25;
				float tilt = .083*shore*(cos(theta)+.42*sin(theta*2.))*4.3/d;
				field.xyz += slope*tilt / max(1.,length(slope)*1.8);
			}
		}
	}
	return field*wind;
}

// Stable radial height without subtracting two distances of about 60 km.
float above_datum(float h, float b, float t) {
	float r = radius+h;
	float d = t*(2.*b+t);
	return h + d/(sqrt(max(0.,r*r+d))+r);
}

// Only the narrow band of rays at a swimmer's eye level needs a search
// for a closer crest. Preserve the first crossing of a rolling surface
// even if the ray would overfly the undisplaced water sphere entirely.
float first_crest(vec3 ray, float sea_eye, float h, float b, float time_s,
		float wind, float limit, float gap, float start) {
	float prev = gap;
	float side = start<0. ? -1. : 1.;
	float before = max(abs(start),.0015);
	float next_t = gap+.082;
	for (int i=0;i<10;i++) {
		float t = min(next_t,limit);
		vec3 up = normalize(eye+ray*t);
		float level = above_datum(h,b,t);
		vec3 p = mod(eye,vec3(256.)) + ray*t - up*level;
		float foam;
		float motion = ocean_profile(p,up,time_s,wind,false,foam).w;
		motion = mix(sea_eye,motion,smoothstep(.015,.39,t));
		float after = side*(level-motion);
		if (after<0.) {return mix(prev,t,before/(before-after));}
		if (t>=limit) {break;}
		prev = t;
		before = after;
		next_t *= 2.03;
	}
	return -1.;
}

// Pulse centres are historical world positions. Values are analytic surface
// gradients and heights, in the same units as the background gravity waves.
// Aeration is separate because a standing pilot stirs clear water without
// leaving the dense blanket of bubbles produced by a hovering lift fan.
vec4 disturbance(vec3 relative, vec3 p, float seconds, out vec2 aeration) {
	vec4 field = vec4(0.);
	aeration = vec2(0.);
	for (int i=0;i<8;i++) {
		if (i>=pulse_count) {break;}
		vec4 event = pulses[i];
		vec3 delta = relative-(event.xyz-eye);
		float scale = pulse_profiles[i].y;
		float age = event.w;
		float reach = (.76+age*1.94)*scale;
		if (dot(delta,delta)>reach*reach) {continue;}
		float dist = max(.001,length(delta));
		float r = dist/scale;
		float x = r-(.085+age*1.52);
		float width = .175+age*.115;
		float u = x/width;
		if (abs(u)>3.6) {continue;}
		float phase = x*12.-age*1.5;
		float strength = pulse_profiles[i].x;
		float envelope = smoothstep(0.,.085,age)*(1.-smoothstep(.38,2.85,age));
		float shape = exp(-.5*u*u);
		float amplitude = .024*strength*envelope*shape/(1.+.29*r);
		float height = amplitude*sin(phase);
		float slope = amplitude*12.*cos(phase)-height*(u/width+.29/(1.+.29*r));
		field += vec4((delta/dist)*slope,height*scale);
		aeration.x = max(aeration.x,smoothstep(.38,1.38,strength)*shape*(1.-smoothstep(.11,.87,age)));
	}
	for (int j=0;j<4;j++) {
		if (j>=jet_count) {break;}
		vec4 jet = jets[j];
		vec3 delta = relative-(jet.xyz-eye);
		if (dot(delta,delta)>12.25*jet.w*jet.w) {continue;}
		float dist = max(.001,length(delta));
		vec3 radial = delta/dist;
		float r = dist/jet.w;
		float cavity = -.137*exp(-2.87*r*r);
		float rim = .073*exp(-10.*(r-1.)*(r-1.));
		float slope = (-5.74*r*cavity-20.*(r-1.)*rim)/jet.w;
		field += vec4(radial*slope,cavity+rim)*jet_power;
		// Expanding pulses, turbulent shear and air entrainment around
		// the rim of the pressure depression. Use the actual nozzle axis.
		float cycle = 7.24*r - seconds*8.6 + float(j)*1.36;
		vec4 eddy = textureLod(cloud_noise,delta/13.-radial*.06*sin(cycle)+vec3(0.,seconds*.17,0.),0.);
		float froth = smoothstep(.015,.73,r)*(1.-smoothstep(1.13,2.78,r));
		float current = jet_power*(1.-smoothstep(.8,3.47,r));
		field.xyz += current*((eddy.gab-.5)*.51 + radial*(.115*cos(cycle+eddy.b*5.)));
		aeration.y = max(aeration.y,current*clamp(.19+froth*(.54+.77*eddy.a+.14*cos(cycle)),0.,1.24));
	}
	return field;
}

// Each projection has the same world-scale period, including the tangent
// frame crossings. The RG channels contain refracted ray density, BA contain
// periodic bubble walls at two resolutions.
vec4 breaker_sample(vec3 uvw, vec3 up, float lod) {
	vec3 w = up*up;
	w *= w;
	w /= w.x+w.y+w.z;
	vec4 result = vec4(0.);
	if (w.x>.002) {result += w.x*textureLod(breaker_data,uvw.zy,lod);}
	if (w.y>.002) {result += w.y*textureLod(breaker_data,uvw.xz,lod);}
	if (w.z>.002) {result += w.z*textureLod(breaker_data,uvw.xy,lod);}
	return result;
}

float focused_light(vec3 p, vec3 up, float depth, float footprint, float seconds) {
	if (!liquid_dynamics || quality==0 || depth>23. || footprint>.19) {return 0.;}
	float elevation = max(0.,dot(up,sun_direction));
	// Project each visible point on the bed into the refracted solar path.
	float cos_t = sqrt(1.-.5625*(1.-elevation*elevation));
	vec3 through = sun_direction*.75 + up*(cos_t-.75*elevation);
	vec3 at = p+through*(depth/cos_t);
	vec4 swirl = textureLod(cloud_noise,at/64.+vec3(.013,.009,-.017)*seconds,0.);
	float lod = max(0.,log2(max(.01,footprint*32.)));
	vec4 a = breaker_sample(at/16.+.039*swirl.agr+seconds*vec3(.014,.007,.021),up,lod);
	vec4 b = breaker_sample(at.zxy/8.+.052*swirl.brg-seconds*vec3(.013,.009,-.018),up.zxy,lod+1.);
	float lenses = a.r*a.r*3.5 + b.g*b.g*2.5;
	float visible = smoothstep(.02,.85,depth)*(1.-smoothstep(6.,23.,depth));
	return clamp(lenses-.82,-.63,3.3)*visible*(1.-smoothstep(.085,.19,footprint));
}

// Integrate a bundle of narrow light shafts along the view ray. All samples
// project back along the same refracted solar path as the seabed caustics.
float sun_shafts(vec3 p, vec3 up, vec3 ray, float height, float path, float seconds) {
	if (quality==0 || path<.2 || height>44.) {return 0.;}
	float elevation = max(0.,dot(up,sun_direction));
	float cos_t = sqrt(1.-.5625*(1.-elevation*elevation));
	vec3 light = up+(.75/cos_t)*(sun_direction-up*elevation);
	vec3 origin = p+light*height;
	vec3 across = ray-light*dot(ray,up);
	float scatter = max(0.,dot(ray,normalize(light)));
	float span = min(23.,path);
	float strength = 0.;
	int count = quality==1 ? 4 : (quality>=4 ? 12 : 7);
	for (int i=0;i<12;i++) {
		if (i>=count) {break;}
		float u = (float(i)+.5)/float(count);
		vec3 sample_p = origin + across*(span*u);
		vec4 flux = textureLod(cloud_noise,sample_p/32.+vec3(.006,.003,-.009)*seconds,0.);
		float bundles = flux.r*.58+flux.g*.29+flux.b*.13;
		strength += smoothstep(.446,.673,bundles);
	}
	float altitude = (1.-smoothstep(20.,44.,height))*exp(-height*.035);
	return (strength/float(count))*(.34+1.57*pow(scatter,3.))*(1.-exp(-.14*span))*altitude;
}
