shader_type spatial;
render_mode cull_front, unshaded, blend_mix, depth_draw_always, shadows_disabled, fog_disabled;

// The mesh bounds the draw. The visible surface, depth and horizon are
// ray/sphere intersections in planet space, independent of mesh tessellation.
uniform vec3 eye;
uniform float radius = 60000.0;
uniform vec3 sun_direction = vec3(-0.55,0.34,-0.81);
uniform vec3 sunlight_color = vec3(1.,0.87,0.71);
uniform float coverage = 0.35;
uniform float wind_strength = 0.65;
uniform int quality = 1;
uniform float arid = 0.0;
uniform bool has_basin = false;
uniform mat3 basin_frame;
uniform vec2 basin_scale;
uniform sampler2D basin_depth : filter_linear, repeat_disable;
uniform float mist_density = 0.;
uniform vec3 mist_radiance;
uniform float cloud_time = 0.;
uniform sampler3D cloud_noise : filter_linear, repeat_enable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D scene_color : hint_screen_texture, filter_linear, repeat_disable;

#include "res://shaders/explore/terrain_relief.gdshaderinc"
#include "res://shaders/explore/ocean_motion.gdshaderinc"

void vertex() {
	// Bound the curved limb even between the vertices of a 160-sided sphere.
	VERTEX *= 1.00055;
}

float schlick(float cosine) {
	float one_minus = 1.0 - clamp(cosine,0.,1.);
	float sq = one_minus * one_minus;
	return 0.0204 + 0.9796 * sq * sq * one_minus;
}

// Dispersive wind waves. Integer cycles in a 256 m cell let the phase remain
// continuous through floating-origin updates without losing fine ripples.
vec3 slope(vec3 point, vec3 cycles, float phase, float strength, float footprint) {
	vec3 k = cycles * (6.283185307 / 256.0);
	float frequency = length(k);
	float phase_speed = sqrt(ocean_gravity * frequency);
	float crest = dot(k,point) - (liquid_dynamics ? cloud_time : TIME) * phase_speed + phase;
	float fade = 1.0 - smoothstep(0.9,3.8,footprint * frequency);
	return k * (strength/frequency) * cos(crest + 0.18*sin(crest)) * fade;
}

vec3 waves(vec3 p, vec3 n, float footprint, vec4 sea, float wind, vec3 swell_gradient, float seconds) {
	// Ground swells lose directional coherence over long sightlines. Fade
	// toward the filtered wind field before the crests become subpixel.
	vec3 gradient = vec3(0.);
	if (footprint < 2.4) {
		// Subordinate waves have different directions and move at different
		// speeds. Break up the crests with a stationary 3-D capillary field.
		vec4 ripples = textureLod(cloud_noise, p/32.0-vec3(.022,.002,.013)*seconds,0.);
		gradient += slope(p,vec3(75.,21.,-40.),ripples.a*5.,0.023,footprint);
		gradient += slope(p,vec3(124.,-14.,107.),ripples.g*6.,0.025,footprint);
		if (quality > 0) {
			gradient += slope(p,vec3(269.,-50.,22.),ripples.r*7.,0.019,footprint);
			gradient += slope(p,vec3(347.,42.,-264.),ripples.b*7.,0.017,footprint);
		}
		if (quality > 1 && footprint < .24) {
			gradient += slope(p,vec3(691.,34.,375.),ripples.a*14.,0.012,footprint);
			gradient += slope(p,vec3(1485.,-286.,110.),ripples.b*21.,0.010,footprint);
		}
		if (quality > 0 && footprint < .33) {
			vec4 capillary = textureLod(cloud_noise, p/4.-seconds*vec3(.056,.013,-.009),0.);
			gradient += (capillary.gab-.5)*.134*(1.-smoothstep(.04,.33,footprint));
			vec4 micro = textureLod(cloud_noise, p*2.-seconds*vec3(.183,-.005,.027),0.);
			gradient += (micro.gab-.5)*.085*(1.-smoothstep(.006,.026,footprint));
			gradient += slope(p,vec3(1436.,385.,602.),capillary.b*14.+ripples.g*9.,.009,footprint);
			if (quality>=4 && footprint<.043) {
				// Short capillary trains are visible through a field lens.
				gradient += slope(p,vec3(3411.,-41.,970.),micro.g*9.,.008,footprint);
				gradient += slope(p,vec3(2824.,237.,-4035.),micro.r*6.,.006,footprint);
				gradient += slope(p,vec3(6770.,-308.,2746.),micro.b*11.,.005,footprint);
			}
		}
		gradient += (ripples.rgb-0.5)*.13*(1.0-smoothstep(.15,1.35,footprint));
	}
	float far_field = smoothstep(.56,2.4,footprint);
	vec3 winds = vec3(sea.r,sea.a,sea.g*.46+sea.b*.54);
	gradient = mix(gradient,(winds-.5)*.067,far_field*.76);
	gradient *= wind * (0.61 + sea.r * .92) * (1.-smoothstep(3.,16.,footprint));
	gradient += swell_gradient * (1.-smoothstep(.75,5.6,footprint));
	return normalize(n - gradient + n*dot(gradient,n));
}

// A reflected or transmitted ray is a straight line in projected (u, v, reverse Z). March to
// the first depth crossing, then bracket it. Reject foreground silhouettes
// and fade close to the screen edge, where the sky model takes over.
vec4 projected_hit(vec3 start, vec3 end, int steps, int refinements) {
	vec3 span = end - start;
	// Suppress the small, outward part of the wave distortion at the
	// screen edge. Retain the reflected image all the way to the bezel.
	float outward = smoothstep(.34,.50,abs(start.x-.5)) * step(0.,(start.x-.5)*span.x);
	span.x *= 1.-outward;
	float before = 0.;
	float after = 0.;
	for (int i=1;i<=21;i++) {
		if (i > steps) { break; }
		float s = float(i) / float(steps);
		vec3 point = start + span*s;
		if (any(greaterThan(abs(point.xy-.5),vec2(.558)))) { break; }
		float z = textureLod(scene_depth,point.xy,0.).r;
		if (z > point.z * 1.0001) {
			before = float(i-1) / float(steps);
			after = s;
			break;
		}
	}
	if (after <= 0.) {
		// An unobstructed ray can also reflect the sky, including stars.
		// Use a negative alpha to distinguish it from a geometry hit.
		float edge = max(abs(end.x-.5),abs(end.y-.5));
		float valid = (1.-smoothstep(.41,.499,edge))*float(textureLod(scene_depth,end.xy,0.).r==0.);
		return vec4(end,-valid);
	}
	for (int i=0;i<7;i++) {
		if (i >= refinements) { break; }
		float s = (before+after)*.5;
		vec3 p = start + span*s;
		float z = textureLod(scene_depth,p.xy,0.).r;
		if (z > p.z) { after = s; } else { before = s; }
	}
	vec3 hit = start + span*after;
	float depth = textureLod(scene_depth,hit.xy,0.).r;
	float edge = max(abs(hit.x-.5),abs(hit.y-.5));
	float confidence = 1. - smoothstep(.506,.556,edge);
	confidence *= 1. - smoothstep(1.02,1.16,depth/max(start.z,1.e-7));
	confidence *= 1. - smoothstep(1.42,3.2,depth/max(hit.z,1.e-7));
	return vec4(hit.xy,depth,confidence);
}

float deck(vec3 radial, vec3 dir) {
	if (coverage<.01) { return 0.; }
	float b = dot(radial,dir) * radius;
	float t = sqrt(b*b+2200.*(2.*radius+2200.)) - b;
	vec3 q = normalize(radial*radius + dir*t);
	vec3 coord = q*3.4+vec3(cloud_time*.00052,0.,cloud_time*.00023);
	vec4 pattern = textureLod(cloud_noise,coord,0.);
	float shape = pattern.r+(pattern.g-.48)*.122+(pattern.a-.5)*.084;
	return smoothstep(-.072,.152,shape-(.729-coverage*.333));
}

vec3 sky_radiance(vec3 r, vec3 up, float day, float amber) {
	float h = max(0.,dot(r,up));
	float mu = max(0.,dot(r,sun_direction));
	vec3 horizon = mix(vec3(.41,.57,.72),vec3(.69,.31,.16),arid);
	vec3 zenith = mix(vec3(.042,.18,.48),vec3(.49,.18,.085),arid);
	horizon = mix(horizon,vec3(1.,.44,.19),amber*.65);
	vec3 sky = mix(horizon,zenith,smoothstep(.0,.68,h));
	sky += sunlight_color * (.14*pow(mu,7.)+.6*pow(mu,32.)+1.1*pow(mu,190.));
	float cloud = deck(up,r);
	vec3 cumulus = mix(vec3(.39,.46,.54),sunlight_color*(.83+pow(mu,14.)),.41);
	sky = mix(sky,cumulus,cloud*.67);
	sky = mix(sky,vec3(.19,.235,.30),smoothstep(.59,.98,coverage)*.81);
	return mix(vec3(.019,.028,.058),sky,day);
}

void fragment() {
	vec3 ray = normalize(mat3(INV_VIEW_MATRIX) * -VIEW);
	float seconds = liquid_dynamics ? cloud_time : TIME;
	float wind = clamp(.31 + wind_strength*.64,.38,1.96);
	float eye_height = length(eye) - radius;
	float eye_wave = camera_level*(1.-smoothstep(.76,2.39,abs(eye_height)));
	float freeboard = eye_height-eye_wave;
	// A visor extends in front of the eye. Test the crossing at each
	// point on that curved glass, allowing an unbroken split-level view.
	float gap = 0.;
	float visor = freeboard;
	float droplets = 0.;
	if (abs(freeboard)<.225) {
		gap = .156*(1.-smoothstep(.124,.225,abs(freeboard)));
		vec3 eye_up = normalize(eye);
		vec3 lens = mod(eye,vec3(256.))-eye_up*eye_height;
		vec3 tangent = ray-eye_up*dot(ray,eye_up);
		vec3 tilt = bulk_motion(lens,seconds).xyz*wind;
		vec4 film = textureLod(cloud_noise,(lens+tangent*gap)/2.+seconds*vec3(.039,.011,-.014),0.);
		vec4 mist = textureLod(cloud_noise,(lens+tangent*gap)*2.+seconds*vec3(.113,.018,-.047),0.);
		visor += gap*(dot(ray,eye_up)-dot(tangent,tilt)+.104*(film.a-.5)+.063*(film.g-.5)+.032*(mist.b-.5));
		droplets = smoothstep(.405,.689,film.a*.44+mist.r*.39+mist.g*.17);
	}
	bool submerged = visor<0.;
	float c = freeboard*(2.*radius+eye_height+eye_wave);
	float b = dot(eye,ray);
	float discriminant = b*b-c;
	bool hit = discriminant>=0. && (submerged || b<0.);
	bool skim = abs(freeboard)<.73 && abs(b)<radius*.214;
	if (!hit && !skim) {discard;}
	float root = sqrt(max(0.,discriminant));
	// On either side of the waterline select the form of the quadratic
	// that does not subtract two nearly equal distances.
	float t = submerged ? (b>0. ? -c/max(.0001,root+b) : root-b) : c/max(.0001,root-b);
	float z = textureLod(scene_depth,SCREEN_UV,0.).r;
	float depth_span = fwidth(z);
	vec4 floor_view = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
	float bottom = length(floor_view.xyz) / max(floor_view.w,1.e-8);
	bool crossing = false;
	if (skim) {
		float crest = first_crest(ray,eye_wave,eye_height,b,seconds,wind,min(bottom+.08,49.),gap,visor);
		if (crest>=0.) {t=crest; crossing=true;}
		else if (!hit) {discard;}
	}
	if (gap>0. && t<gap) {
		if (!submerged) {discard;}
		t = max(195.,root-b);
	}
	t = max(.006,t);
	vec3 up = normalize(eye+ray*t);
	float no_v = abs(dot(up,ray));
	float reach = has_relief && !submerged ? clamp(t*.057,.45,1640.) : .45;
	if (!submerged && bottom<t-max(reach,.62/max(.061,no_v))) {discard;}

	vec3 base = mod(eye,vec3(256.));
	vec3 local = base+ray*t;
	float footprint = 2.*t/max(.1,VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1][1])*sqrt(max(.006,no_v)));
	float swell = 0.;
	vec3 surge = vec3(0.);
	vec2 aeration = vec2(0.);
	float spilling = 0.;
	if (t<420. && (!submerged || bottom>t-4.)) {
		float level = above_datum(eye_height,b,t);
		vec3 relative = ray*t-up*level;
		vec4 motion = ocean_profile(base+relative,up,seconds,wind,true,spilling);
		float fade = 1.-smoothstep(134.,420.,t);
		if (t<257. && (pulse_count+jet_count)>0) {
			motion += disturbance(relative,base+relative,seconds,aeration)*(1.-smoothstep(190.,257.,t));
		}
		swell = motion.w*fade;
		surge = motion.xyz;
		if (!crossing) {
			// A derivative of the moving interface refines the nearest hit.
			// Clamp near a grazing ray so facets can't invert at the horizon.
			float side = submerged ? 1. : -1.;
			float derivative = max(.071,no_v-side*dot(ray,surge-up*dot(up,surge)));
			float shift = side*(swell-level)/derivative;
			float bound = min(t*.77,1.76/max(.08,no_v));
			t = max(.006,t+clamp(shift,-bound,bound));
			up = normalize(eye+ray*t);
			local = base+ray*t;
			no_v = abs(dot(up,ray));
		}
	} else if (footprint<16.) {
		surge = bulk_motion(local,seconds).xyz*wind;
	}
	vec4 sea = textureLod(cloud_noise,local/256.-vec3(.003,.0001,.0013)*seconds,0.);
	sea = mix(sea,vec4(.5),smoothstep(8.,32.,footprint));
	float bed_depth = (bottom - t) * max(no_v,.034);
	float shelf = 0.;
	vec4 sandbar = vec4(.5);
	if (has_relief && !submerged && t>75. && abs(bed_depth)<1320.) {
		// In the distance the mesh may represent several hundred metres
		// per vertex. Intersect the actual *sea sphere* with the height
		// field here. Fade to the exact scene contact on landing and at
		// grazing angles, where a nearer cliff could hide another inlet.
		float view = smoothstep(.05,.26,no_v);
		float limit = 1.-smoothstep(.48,1.,abs(bottom-t)/reach);
		shelf = limit*view*smoothstep(2060.,6520.,t)*smoothstep(530.,2080.,eye_height);
		if (shelf>0.) {
			float h = elevation_at(relief_uv(up));
			sandbar = textureLod(cloud_noise,up*13.4,0.);
			if (abs(h)<52.) {h += tidal_cut(up,t);}
			bed_depth = mix(bed_depth,-h,shelf);
		}
		float scours = sea.a*.47 + sea.b*.53 - .5;
		bed_depth += scours * min(t*.0028,5.6) * smoothstep(75.,215.,t) * limit * view;
	}
	// A grazing ray may hit a distant bluff instead of the floor directly
	// below the viewer. Resolve the real two-metre bathymetry in the survey
	// area, leaving nearby rocks, fauna and feet in the depth buffer.
	float basin = 0.;
	float basin_level = 0.;
	if (has_basin && !submerged && t>.85) {
		vec3 frame = basin_frame*up;
		if (frame.y>.996) {
			vec2 chart = vec2(frame.x,-frame.z)*(basin_scale.x/frame.y) - vec2(0.,basin_scale.y);
			basin = (1.-smoothstep(.425,.497,max(abs(chart.x),abs(chart.y))))*smoothstep(.85,5.,t);
			if (basin>0.) {
				basin_level = swell-textureLod(basin_depth,chart+.5,0.).r;
				float coast = basin*smoothstep(.14,.37,no_v)*smoothstep(125.,530.,t);
				coast *= 1.-smoothstep(.55,1.,abs(bottom-t)/reach);
				bed_depth = mix(bed_depth,basin_level,coast);
			}
		}
	}
	if (!submerged && abs(bed_depth)<.23 && t<55.) {
		// Capillary wash around small grains leaves an irregular film
		// along the receding edge. Fade it before individual ripples alias.
		vec4 film = textureLod(cloud_noise,local/16.+seconds*vec3(.013,.005,-.021),0.);
		vec4 sheet = textureLod(cloud_noise,local/4.+seconds*vec3(.046,.012,-.034),0.);
		float shift = (film.r-.5)*.084 + (film.b-.5)*.053 + (sheet.g-.5)*.034;
		bed_depth += shift*(1.-smoothstep(.072,.23,abs(bed_depth)))*(1.-smoothstep(21.,55.,t));
	}
	if (!submerged && bed_depth < 0.) { discard; }
	vec4 surface = PROJECTION_MATRIX*vec4(-VIEW*t,1.);
	// Reverse Z. Only corrected shoals need to pass a slightly higher
	// interpolated mesh surface, never the objects rejected above.
	DEPTH = clamp(max(surface.z / max(.0001,surface.w),z*1.000002),0.,1.);

	vec3 n = footprint<16. ? waves(local,up,footprint,sea,wind,surge,seconds) : up;
	// A submerged ray facing down can exit the sphere a hemisphere
	// away. Sample illumination in the swimmer's local column.
	vec3 weather_up = submerged ? normalize(eye) : up;
	float daylight = dot(weather_up,sun_direction);
	float day = smoothstep(-.14,.20,daylight);
	float amber = 1.-smoothstep(.1,.60,daylight);
	float overcast = smoothstep(.52,.98,coverage);
	float cloud = daylight>-.025 ? deck(weather_up,sun_direction) : 0.;
	float sun = smoothstep(-.025,.105,daylight) * (1.-.91*cloud) * (1.-.94*overcast);
	vec3 light = sunlight_color * sun * mix(vec3(1.),vec3(1.,.72,.44),amber);
	vec3 col = vec3(0.);

	if (submerged) {
		// The underside fills every view ray, including those ending on
		// seafloor or body geometry before they can leave the water.
		float bath = max(0.,-freeboard);
		float distance_in_water = min(bottom,t);
		vec3 below = mix(vec3(.006,.078,.115),vec3(.004,.174,.126),arid);
		float forward = max(0.,dot(ray,sun_direction));
		vec3 volume = below*(.13+.83*day)*(.68+.41*sun)*exp(-bath*.037);
		volume *= .97 + .57*dot(ray,normalize(eye));
		volume += light*vec3(.019,.098,.112)*pow(forward,4.)*exp(-bath*.061);
		if (bottom<=t) {
			vec3 bed = textureLod(scene_color,SCREEN_UV,0.).rgb;
			vec3 p = base+ray*min(bottom,110.);
			float level = above_datum(eye_height,b,min(bottom,110.));
			float region = max(.0,-level);
			float pitch = 2.*bottom/max(.01,VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1][1]));
			float focus = focused_light(p,normalize(eye),region,pitch,seconds);
			vec3 scatter = exp(-distance_in_water*vec3(.113,.041,.032));
			scatter *= 1.-smoothstep(24.,72.,distance_in_water);
			bed *= mix(vec3(.71,.91,.98),vec3(.71,1.,.79),arid);
			bed *= 1.+sun*focus*.63;
			col = mix(volume,bed,scatter);
			// A resolved MSAA depth sample is farther than the closest
			// subsample on oblique surfaces. Bias their water column forward.
			float nearest = z;
			if (quality>1) {
				vec2 pixel = vec2(1./VIEWPORT_SIZE.x,0.);
				vec2 rise = vec2(0.,1./VIEWPORT_SIZE.y);
				nearest = max(nearest,textureLod(scene_depth,SCREEN_UV+pixel,0.).r);
				nearest = max(nearest,textureLod(scene_depth,SCREEN_UV-pixel,0.).r);
				nearest = max(nearest,textureLod(scene_depth,SCREEN_UV+rise,0.).r);
				nearest = max(nearest,textureLod(scene_depth,SCREEN_UV-rise,0.).r);
			}
			DEPTH = clamp(nearest*1.011+min(z*.2,depth_span*2.),0.,1.);
		} else {
			// Snell's window and total internal reflection beneath swells.
			vec3 through = refract(ray,-n,1.333);
			float opening = smoothstep(0.,.19,dot(through,up));
			vec3 mirror = reflect(ray,n);
			float tilt = max(0.,-dot(mirror,up));
			float caustic = pow(max(0.,dot(mirror,sun_direction)),6.);
			vec3 water_light = below*(.64 + .71*no_v + sea.a*.24 + .42*caustic);
			// Continue the reflected seabed outside the screen using the
			// actual bank depth and the same pattern of focused sunlight.
			float reach_below = 8.;
			vec2 chart;
			float mapped = shoal_chart(up,chart);
			if (mapped>0.) {
				reach_below = mix(reach_below,clamp(-textureLod(basin_depth,chart,0.).r,.72,22.),mapped);
			}
			float span = min(54.,reach_below/max(.1,tilt));
			vec3 bed = local + mirror*span;
			vec4 shale = textureLod(cloud_noise,bed/32.,0.);
			float banks = .65*shale.r+.35*shale.a;
			float caustics = focused_light(bed,up,reach_below,footprint+span*.002,seconds);
			vec3 stones = mix(vec3(.037,.135,.137),vec3(.19,.28,.21),banks);
			stones *= (.37+banks*1.03+.49*caustics)*(.67+.68*sun);
			float support = exp(-.098*span)*smoothstep(.0,.32,tilt);
			below = mix(water_light,stones,support);
			below += sunlight_color * (.028*day*caustic);
			vec3 window = sky_radiance(through,up,day,amber);
			window += light*pow(max(0.,dot(through,sun_direction)),265.)*6.;
			if (quality>0 && opening>.02 && t<55.) {
				vec3 view = mat3(VIEW_MATRIX)*through;
				vec4 q = PROJECTION_MATRIX*vec4(-VIEW*t+view*91.,1.);
				vec2 uv = q.xy/max(.001,q.w)*.5+.5;
				if (all(lessThan(abs(uv-.5),vec2(.5)))) {
					float target = textureLod(scene_depth,uv,0.).r;
					float edge = 1.-smoothstep(.365,.495,max(abs(uv.x-.5),abs(uv.y-.5)));
					if (target>0. && target<DEPTH*.99) {
						vec3 shore = textureLod(scene_color,uv,0.).rgb;
						window = mix(window,shore,edge*.87);
					}
				}
			}
			if (quality>0 && opening<.995 && t<37.) {
				// Outside Snell's window the underside mirrors the submerged
				// rock faces. Keep the water volume as a fallback off-screen.
				vec3 bounce = mat3(VIEW_MATRIX)*reflect(ray,n);
				vec4 q = PROJECTION_MATRIX*vec4(-VIEW*t+bounce*52.,1.);
				if (q.w>.02 && bounce.z<-.01) {
					vec3 end = q.xyz/q.w;
					vec4 hit = projected_hit(vec3(SCREEN_UV,DEPTH),vec3(end.xy*.5+.5,end.z),
						quality==1 ? 6 : (quality>=4 ? 15 : 10),quality==1 ? 3 : (quality>=4 ? 6 : 4));
					if (hit.w>0.) {
						vec4 sample_bed = INV_PROJECTION_MATRIX*vec4(hit.xy*2.-1.,hit.z,1.);
						float run = length(sample_bed.xyz/max(.001,sample_bed.w)+VIEW*t);
						vec3 rock = textureLod(scene_color,hit.xy,0.).rgb;
						float edge = 1.-smoothstep(.39,.5,max(abs(hit.x-.5),abs(hit.y-.5)));
						below = mix(below,rock*vec3(.57,.84,.91),hit.w*exp(-.073*run)*edge);
					}
				}
			}
			float glass = schlick(max(0.,dot(through,n)));
			col = mix(below*(.12+day),window,opening*(1.-glass));
			float bubbles = max(aeration.x,aeration.y);
			col = mix(col,vec3(.38,.57,.60)*(.07+.81*day),bubbles*.51);
			col = mix(col,volume,1.-exp(-.072*t));
		}
		if (sun>.015) {
			float beam = sun_shafts(base,normalize(eye),ray,bath,distance_in_water,seconds);
			col += light*vec3(.078,.262,.248)*beam;
		}
	} else {
		float local_air = 1.-smoothstep(1300.,8800.,eye_height);
		float water_column = max(0.,bottom - t);
		float depth = bed_depth;
		float near = 1. - smoothstep(600.,2800.,t);
		float facing = max(0.,dot(n,-ray));
		float F = schlick(facing);
		vec3 reflected = reflect(ray,n);
		vec3 sky = sky_radiance(reflected,up,day,amber);
		vec3 V = mat3(VIEW_MATRIX)*reflected;
		float reflection = 0.;
		if (quality>0 && local_air>.1 && V.z<-.06 && t<4400. && facing<.84) {
			vec4 end = PROJECTION_MATRIX*vec4(-VIEW*t+V*4900.,1.);
			vec3 end_ndc = end.xyz/end.w;
			vec4 hit = projected_hit(vec3(SCREEN_UV,DEPTH),vec3(end_ndc.xy*.5+.5,end_ndc.z),
				quality==1 ? 6 : (quality==2 ? 9 : (quality==3 ? 13 : 21)),
				quality==1 ? 3 : (quality==2 ? 4 : (quality==3 ? 5 : 7)));
			vec3 radiance = textureLod(scene_color,hit.xy,0.).rgb;
			float weight = (1.-smoothstep(.65,.84,facing)) * (1.-smoothstep(2500.,4400.,t));
			float atmosphere = max(0.,-hit.a) * weight * (.93-day*.67) * (1.-overcast*.87);
			sky = mix(sky,min(radiance,vec3(3.5)),atmosphere);
			reflection = max(hit.a,0.) * weight;
			sky = mix(sky,radiance,reflection);
		}

		// Wavelength-dependent attenuation reveals the real bottom, including
		// rocks and feet. Refraction fades at contact and at depth discontinuities.
		vec3 deep = mix(vec3(.004,.023,.042),vec3(.003,.101,.063),arid);
		vec3 shallow = mix(vec3(.016,.175,.172),vec3(.085,.463,.289),arid);
		vec2 uv = SCREEN_UV;
		float path = water_column;
		vec3 bed_point = base + ray*bottom;
		if (t<165. && quality>0) {
			// A distorted depth sample breaks the silhouette of submerged
			// cliffs. Reject samples that would pull dry land across the edge.
			vec2 bend = (mat3(VIEW_MATRIX)*(n-up)).xy;
			float attenuation = smoothstep(.06,1.52,depth)*(1.-smoothstep(66.,165.,t));
			uv += bend * (.195*attenuation);
			if (quality>=4 && depth>.04 && path<46. && t<100. && no_v>.28) {
				// Snell refraction through the actual water normal. Intersect
				// the projected ray with the scene, especially over a shelf
				// where one depth below the surface would miss ledges and kelp.
				vec3 through = mat3(VIEW_MATRIX)*refract(ray,n,.7502);
				vec4 q = PROJECTION_MATRIX*vec4(-VIEW*t+through*65.,1.);
				if (q.w>.02 && through.z<-.01) {
					vec3 end = q.xyz/q.w;
					vec4 hit = projected_hit(vec3(SCREEN_UV,DEPTH),vec3(end.xy*.5+.5,end.z),15,6);
					float edge = 1.-smoothstep(.404,.495,max(abs(hit.x-.5),abs(hit.y-.5)));
					float support = (1.-smoothstep(50.,100.,t))*smoothstep(.04,.31,depth);
					// At grazing angles a long ray can leave the viewport
					// before meeting the bed. The mineral lakes lose contrast
					// earlier due to their much higher concentration of salts.
					support *= smoothstep(.28,.61,no_v)*(1.-smoothstep(13.,46.,path));
					support *= 1.-.77*arid;
					// A foreground contour can occlude the true bed in the
					// depth buffer. Only accept points lying on the transmitted
					// ray, keeping dry suits out of the refraction behind them.
					if (hit.w>0. && hit.z<DEPTH*.995 && edge>0.) {
						vec4 q_bed = INV_PROJECTION_MATRIX*vec4(hit.xy*2.-1.,hit.z,1.);
						vec3 leg = q_bed.xyz/max(q_bed.w,1.e-7)+VIEW*t;
						float run = max(.0,dot(leg,through));
						float miss = length(leg-through*run);
						float valid = 1.-smoothstep(.006+.004*run,.022+.014*run,miss);
						uv = mix(uv,hit.xy,hit.w*edge*support*valid);
					}
				}
			}
			float behind = textureLod(scene_depth,uv,0.).r;
			if (behind < DEPTH*.995 && all(lessThan(abs(uv-.5),vec2(.5)))) {
				vec4 q = INV_PROJECTION_MATRIX*vec4(uv*2.-1.,behind,1.);
				vec3 bed = q.xyz/max(q.w,1.e-8);
				vec3 relative = mat3(INV_VIEW_MATRIX)*bed - ray*t;
				float refracted_depth = -dot(relative,up);
				if (refracted_depth>0.) {
					float thickness = length(relative);
					// Retain the integrated silt along long sightlines.
					path = quality>=4 ? max(thickness,water_column*mix(.36,.79,arid)) : thickness;
					depth = refracted_depth;
					bed_point = base+relative+ray*t;
				} else { uv = SCREEN_UV; }
			} else { uv = SCREEN_UV; }
		}
		// Pale deposits and suspended glacial silt intensify over the banks.
		// At orbital scale the whole shelf contributes to a pixel's colour.
		if (basin>0.) {
			float contact = smoothstep(.075,.83,depth);
			depth = mix(depth,max(0.,basin_level),basin*contact);
		}
		float slope_depth = depth * (1.11-.22*sea.g);
		float littoral = exp(-slope_depth*.117);
		float sediment = exp(-slope_depth*mix(.039,.012,shelf));
		float sediment_var = (sandbar.r-.5)*.57 + (sandbar.a-.5)*.34;
		vec3 coast = mix(vec3(.012,.115,.129),vec3(.021,.281,.154),arid);
		coast *= 1.+sediment_var;
		vec3 body = mix(deep,coast,sediment);
		if (arid < .5) {
			shallow *= mix(vec3(.74,1.07,.75),vec3(1.05,.95,1.),sea.r);
		}
		body = mix(body,shallow,littoral);
		if (shelf>0.) {
			float bank = 1.-smoothstep(1.,max(4.,27.+sediment_var*60.),depth);
			vec3 chalk = mix(vec3(.108,.34,.264),vec3(.262,.547,.313),arid);
			body = mix(body,chalk,bank*shelf*.76);
			// Offshore, dissolved minerals follow the flooded contours.
			// A second colour front marks the outer shelf even when the
			// shallowest banks are smaller than a pixel during approach.
			float alluvium = smoothstep(.31,.76,sandbar.g*.58+sandbar.a*.42);
			float front = depth+sediment_var*104.;
			float plume = smoothstep(4.,32.,front)*(1.-smoothstep(38.,143.,front));
			vec3 silt = mix(vec3(.013,.161,.184),vec3(.071,.354,.237),arid);
			body = mix(body,silt,plume*shelf*(.126+.45*alluvium));
			body *= 1.+sediment_var*shelf*.61;
		}
		body *= (.065+.935*day) * (.58+.69*sun) * (.78+sea.r*.42);
		if (path<72. && near>0.) {
			vec3 bed = textureLod(scene_color,uv,0.).rgb;
			float rippled = focused_light(bed_point,up,depth,footprint,seconds);
			bed *= 1.+rippled*sun*.58;
			vec3 filter_color = exp(-path*vec3(.215,.12,.089));
			body = mix(body,bed,filter_color*near);
		}
		// Dense suspended salts tint even low-angle reflections in Vesper's
		// brine pools. Preserve the solar path and the grazing mirror.
		if (arid > .5) {
			float minerals = (1.-smoothstep(21.,132.,depth))*smoothstep(.012,.19,facing);
			vec3 brine = vec3(.022,.243,.118)*(.068+.93*day)*(.68+.46*sun);
			body = mix(body,brine,minerals*.23);
			sky *= mix(vec3(1.),vec3(.73,1.,.79),minerals*.59);
			F *= 1.-minerals*.34;
		}
		float bank_ao = exp(-depth*mix(.56,.067,shelf));
		body *= 1.-bank_ao*(.19+.23*sea.a);
		float breakers = (1.-smoothstep(0.,4.,depth)) * near;
		col = mix(body,sky,F*(.82+.16*local_air)*(1.-.33*breakers));
		// The solar reflection broadens vertically at low angles. Resolve
		// individual glitter paths nearby and integrate the unresolved ripples.
		vec3 halfway = normalize(sun_direction - ray);
		float nh = max(.0,dot(n,halfway));
		float chop = sea.a*.47+sea.r*.53;
		float velocity = clamp(length(surge)*4.,0.,1.);
		float variance = .000095 + wind*wind*(.00018+.00031*chop) + smoothstep(.05,3.,footprint)*.0013;
		variance += .00036*velocity + .0013*aeration.y;
		float spread = max(0.,1.-nh*nh);
		float core = exp(-spread/variance)*(.0038/variance);
		if (quality>=4 && spread<variance*27.) {
			// Wind stretches the unresolved slope distribution in the main
			// wave direction. Integrate across the finite solar disc to retain
			// bright streaks without isolated subpixel fireflies.
			vec3 axis = vec3(7.,2.,3.);
			axis -= n*dot(axis,n);
			axis *= inversesqrt(max(.0001,dot(axis,axis)));
			float stretch = 1.04 + .36*min(1.,wind);
			float x = dot(halfway,axis);
			float y = dot(halfway,cross(n,axis));
			spread = x*x/stretch + y*y*stretch;
			float disc = .00376*inversesqrt(max(.08,2.-2.*dot(sun_direction,ray)));
			vec4 dx = x+vec4(disc,-disc,0.,0.);
			vec4 dy = y+vec4(0.,0.,disc,-disc);
			vec4 taps = exp(-(dx*dx/stretch + dy*dy*stretch)/variance);
			core = (.28*exp(-spread/variance)+dot(taps,vec4(.18)))*(.0038/variance);
		}
		float aureole = exp(-spread/(variance*8.))*.28;
		float masking = .17 + .83*smoothstep(.015,.16,facing);
		float glint = masking*(core+aureole)*(1.-reflection*.93);
		col += light * glint * (.51+F*3.6);
		// Fragmented foam trails on the leeward side of storm swells.
		if (wind>1.0 && t<940.) {
			float gale = smoothstep(1.0,1.9,wind);
			vec4 flecks = textureLod(cloud_noise,local/16.-vec3(.09,.004,.03)*seconds,0.);
			float broken = smoothstep(.60,.82,sea.g*.32+sea.r*.25+flecks.a*.49+max(0.,swell)*.29);
			float spray = smoothstep(.48,.75,flecks.g*.7+flecks.b*.34)*broken;
			col = mix(col,vec3(.48,.54,.56)*(.07+day*.60),spray*gale*(1.-smoothstep(370.,940.,t)));
		}

		float wash = max(aeration.x,aeration.y);
		if ((depth<3.6 || wash>.002) && near>.0) {
			// A travelling front spills into interlocked bubbles. Air left
			// behind the moving front disperses into smaller foam islands.
			vec4 surge_noise = textureLod(cloud_noise,local/8. + seconds*vec3(.039,.015,-.017),0.);
			float phase = bed_depth*8.46+seconds*2.35+sea.r*5.4+surge_noise.a*3.1;
			float crest = smoothstep(.41,.96,sin(phase));
			float band = (1.-smoothstep(.0,.81*wind+.21,bed_depth))*near;
			float breaker = max(spilling,crest*.69)*(1.-smoothstep(.16,2.1,bed_depth));
			float water_edge = 1.-smoothstep(.012,.097,bed_depth);
			float cover = clamp(max(band*(.22+.56*breaker)+breaker*.19+water_edge*.37,wash),.0,1.);
			vec4 filaments = textureLod(cloud_noise,local/2.+seconds*vec3(-.052,.008,-.034),0.);
			float cluster = surge_noise.g*.38 + surge_noise.a*.24 + filaments.a*.26 + filaments.r*.12;
			float film = smoothstep(.52-cover*.18,.71-cover*.14,cluster);
			float lace = filaments.b;
			float bubbles = filaments.g;
			if (liquid_dynamics && footprint<.21) {
				vec3 flow = (surge_noise.rga-.5)*.172 + (filaments.bag-.5)*.038;
				vec3 st = local/2. + flow + seconds*vec3(.047,.004,-.029);
				vec4 cells = breaker_sample(st,up,max(0.,log2(max(.01,footprint*256.))));
				lace = cells.b;
				bubbles = cells.a;
			}
			float texture_foam = clamp(.08+.60*lace+.44*bubbles+cover*.13,.0,1.);
			float foam = film*texture_foam*(cover*1.16+.027)+cover*cover*.059;
			foam = clamp(foam+water_edge*film*.16,.0,.87)*(.96-.28*arid);
			vec3 spume = vec3(.67,.77,.79)*(.063+day*.28) + light*(.28+.32*bubbles);
			col = mix(col,spume,foam);
		}
		col += vec3(.005,.007,.012)*(1.-day);
		float haze = (1.-exp(-t*.00014)) * local_air;
		vec3 mist = mix(vec3(.28,.43,.60),vec3(.66,.36,.19),amber*.78+arid*.22);
		col = mix(col,mist*(.057+day*.91),haze*.68);
		col = mix(col,mist_radiance,1.-exp(-t*mist_density));
	}
	if (abs(visor)<.006) {
		// Darken the meniscus and catch a narrow reflection along its lip.
		float rim = 1.-smoothstep(.0004,.0042,abs(visor));
		float edge = 1.-smoothstep(.0,.00081,abs(visor+.00082+.00075*droplets));
		col = col*(1.-.42*rim) + light*edge*(.007+.131*droplets);
	}
	ALBEDO = max(col,vec3(0.));
	ALPHA = 1.;
}
