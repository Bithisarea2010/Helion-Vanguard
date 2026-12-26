shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// The airless body's two elevation fields are baked from PlanetSampler.
// Its regolith normal, cavity and albedo maps use the same seeded impacts.
instance uniform vec3 tile_center = vec3(0.);
instance uniform vec4 stitches = vec4(0.);
uniform float planet_radius = 12000.;
uniform int quality = 1;
uniform vec3 sun_direction = vec3(.45,.82,.35);
uniform sampler3D cloud_noise : filter_linear, repeat_enable;
uniform sampler2D micro_texture : filter_linear_mipmap, repeat_enable;
uniform sampler2D cliff_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D regolith : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D chips : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ejecta : filter_linear_mipmap, repeat_enable;
uniform bool has_basin = false;
uniform mat3 basin_frame;
uniform vec2 basin_scale;
uniform sampler2D basin_depth : filter_linear, repeat_disable;

#include "res://shaders/explore/terrain_relief.gdshaderinc"

varying vec3 planet_pos;
varying vec3 local_pos;

void vertex() {
	if (CUSTOM0.w>.5) {
		VERTEX += CUSTOM0.xyz * stitches[int(CUSTOM0.w)-1];
	}
	planet_pos = VERTEX + tile_center;
	local_pos = VERTEX + mod(tile_center,vec3(256.));
}

vec3 weights(vec3 n) {
	vec3 w = n*n;
	w *= w;
	return w / max(w.x+w.y+w.z,.0001);
}

float variation(vec3 p, vec3 w) {
	return texture(micro_texture,p.zy).r*w.x
		+ texture(micro_texture,p.xz).r*w.y
		+ texture(micro_texture,p.xy).r*w.z;
}

// A signed surface gradient in each planar projection. The texture's B
// channel carries fresh ejecta and softer dust, A is local visibility.
vec2 powder(sampler2D field, vec3 p, vec3 w, out vec3 slope) {
	vec4 x = texture(field,p.zy);
	vec4 y = texture(field,p.xz);
	vec4 z = texture(field,p.xy);
	slope = ((x.ggr-.5)*vec3(0.,w.x,w.x) + (y.rgg-.5)*vec3(w.y,0.,w.y)
		+ (z.rgg-.5)*vec3(w.z,w.z,0.))*1.91;
	return x.ba*w.x+y.ba*w.y+z.ba*w.z;
}

float basalt(vec3 p, vec3 w, out vec3 slope) {
	vec2 x = (texture(cliff_normal,p.zy).rg-.5)*vec2(2.,-2.);
	vec2 y = (texture(cliff_normal,p.xz).rg-.5)*vec2(2.,-2.);
	vec2 z = (texture(cliff_normal,p.xy).rg-.5)*vec2(2.,-2.);
	slope = w.x*vec3(0.,x.yx)+w.y*vec3(y.x,0.,y.y)+w.z*vec3(z,0.);
	return texture(cliff_albedo,p.zy).g*w.x + texture(cliff_albedo,p.xz).g*w.y
		+ texture(cliff_albedo,p.xy).g*w.z;
}

// A short sunward height trace beyond the near cascade. Include curvature in
// the ray elevation. Near the station use the 2 m tangent-plane grid. The
// distant field uses latitude-scaled longitudinal samples in metres.
float rim_shadow(vec2 uv, vec2 sun_step, float height, float sun,
		float unit, bool local) {
	if (sun<-.07 || sun>.93) {return 1.;}
	float obstruction = 0.;
	float run = unit;
	for (int i=0; i<7; i++) {
		if (i>=4+quality || obstruction>1.14) {break;}
		vec2 chart = uv+sun_step*run;
		if (abs(chart.y-.5)>.499 || (local && abs(chart.x-.5)>.499)) {break;}
		float lip = local ? textureLod(basin_depth,chart,0.).r : elevation_at(chart);
		float beam = height + sun*run + (.5*run*run/planet_radius)*(1.-sun*sun);
		float clearance = (lip-beam) / (unit*.114 + .053*run);
		obstruction = max(obstruction,clearance);
		run *= 2.19;
	}
	return 1. - .72*smoothstep(.22,1.14,obstruction);
}

// atan(z, xy) remains well-conditioned on steep approaches to a pole.
vec2 impact_chart(vec3 d) {
	float pole = .5 / float(textureSize(relief_atlas,0).y);
	float latitude = atan(d.z,.0000001+length(d.xy))/PI + .5;
	return vec2(atan(d.x+.0000001,d.y)/TAU+.5,clamp(latitude,pole,1.-pole));
}

vec3 impact_relief(vec3 up, float metres, float sun, out float value, out float shade, out float occlusion) {
	vec2 uv = impact_chart(up);
	vec2 pixel = 1. / vec2(textureSize(relief_atlas,0));
	float latitude = max(length(up.xy),.007);
	vec3 east = vec3(up.y,-up.x,0.)/latitude;
	vec3 north = cross(east,up);
	vec2 step_uv = pixel*vec2(1./latitude,1.)*(.81+smoothstep(22000.,80000.,metres));
	vec2 span = planet_radius*step_uv*vec2(TAU*latitude,PI);
	vec2 dx = vec2(step_uv.x,0.);
	vec2 dy = vec2(0.,step_uv.y);
	float h = elevation_at(uv);
	float e;
	float w;
	float n;
	float s;
	if (latitude<.06) {
		// In the final few degrees, measure along a fixed tangent basis.
		// Sampling through the pole preserves the slope across the cap.
		east = normalize(vec3(up.z,0.,-up.x));
		north = cross(east,up);
		vec3 u = east*(span.x/planet_radius);
		vec3 v = north*(span.y/planet_radius);
		e = elevation_at(impact_chart(up+u));
		w = elevation_at(impact_chart(up-u));
		n = elevation_at(impact_chart(up+v));
		s = elevation_at(impact_chart(up-v));
	} else {
		e = elevation_at(uv+dx);
		w = elevation_at(uv-dx);
		n = elevation_at(uv+dy);
		s = elevation_at(uv-dy);
	}
	vec2 grad = vec2(e-w,n-s)/(2.*span);
	occlusion = clamp(.955 - (n+s+e+w-4.*h)*.32/(span.x+span.y),.52,1.);
	vec2 solar = vec2(dot(east,sun_direction),dot(north,sun_direction))*step_uv/span;
	shade = 1.;
	if (latitude>.06 && metres>114.) {
		float shadow = rim_shadow(uv,solar,h,sun,41.,false);
		shade = mix(1.,shadow,smoothstep(.06,.14,latitude));
	}
	// Longitude wraps without a derivative discontinuity in the ray map.
	float lod = max(0.,log2(max(.02,metres/18500.)));
	value = textureLod(ejecta,uv,lod).r;
	return normalize(up-east*grad.x-north*grad.y);
}

float local_relief(vec3 up, float metres, float sun, out vec3 n, out float shade, out float ao) {
	n = up;
	shade = 1.;
	ao = 1.;
	vec3 frame = basin_frame * up;
	if (!has_basin || frame.y<.975 || metres<48. || metres>3550.) {return 0.;}
	vec2 chart = vec2(frame.x,-frame.z)*(basin_scale.x/frame.y) - vec2(0.,basin_scale.y);
	float edge = max(abs(chart.x),abs(chart.y));
	float blend = (1.-smoothstep(.415,.49,edge))*smoothstep(48.,185.,metres);
	blend *= 1.-smoothstep(1450.,3550.,metres);
	if (blend<=0.) {return 0.;}
	vec2 uv = chart+.5;
	float scale = basin_scale.x/planet_radius;
	float unit = 1.72 + smoothstep(450.,2400.,metres)*3.2;
	vec2 dx = vec2(unit*scale,0.);
	vec2 dy = dx.yx;
	float h = textureLod(basin_depth,uv,0.).r;
	float e = textureLod(basin_depth,uv+dx,0.).r;
	float w = textureLod(basin_depth,uv-dx,0.).r;
	float a = textureLod(basin_depth,uv+dy,0.).r;
	float b = textureLod(basin_depth,uv-dy,0.).r;
	ao = clamp(.95-(a+b+e+w-4.*h)*.18/unit,.46,1.);
	n = normalize(up-transpose(basin_frame)*vec3(e-w,0.,b-a)/(.001+2.*unit));
	vec3 light = basin_frame*sun_direction;
	shade = rim_shadow(uv,vec2(light.x,-light.z)*scale,h,sun,6.6,true);
	return blend;
}

void fragment() {
	vec3 ray = mat3(INV_VIEW_MATRIX)*VERTEX;
	float metres = length(ray);
	vec3 up = normalize(planet_pos);
	vec3 n = normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	float sun = dot(up,sun_direction);
	float ambient = COLOR.a;
	float shade = 1.;
	float minerals = .52;
	if (has_relief) {
		float globe_mix = smoothstep(435.,1510.,metres);
		float long_shadow;
		float cavity;
		vec3 macro_n = impact_relief(up,metres,sun,minerals,long_shadow,cavity);
		n = normalize(mix(n,macro_n,globe_mix));
		ambient = mix(ambient,cavity,globe_mix);
		shade = mix(1.,long_shadow,smoothstep(114.,715.,metres));
		vec3 local_n;
		float short_shadow;
		float trench;
		float site = local_relief(up,metres,sun,local_n,short_shadow,trench);
		n = normalize(mix(n,local_n,site));
		ambient = mix(ambient,trench,site);
		shade = mix(shade,min(shade,short_shadow),site);
	}
	vec3 w = weights(n);
	float tilt = max(0.,1.-dot(up,n));
	// Offset successive texture scales over kilometres, avoiding repeated
	// patches while keeping impact shapes round on the smooth plains.
	vec3 drift = textureLod(cloud_noise,up*.176,0.).rga-.5;
	float mottling = variation(planet_pos/1435. + drift*.68,w);
	float deposit = variation(planet_pos/385. + drift.gbr*.81,w);
	float scar = smoothstep(.032,.21,tilt + .087*(deposit-.5));
	float dust = .46;
	float cavity = 1.;
	vec3 gradient = vec3(0.);
	if (has_relief) {
		if (metres>66.) {
			// A smooth offset changes the spacing between secondary impacts.
			vec3 fracture;
			vec2 trace = powder(regolith,planet_pos/2310. + drift*.19,w,fracture);
			float amount = smoothstep(66.,830.,metres);
			dust += (trace.x-.46)*amount;
			gradient += fracture*.68*amount;
			cavity = mix(1.,trace.y,amount);
		}
		if (metres>14. && metres<3800.) {
			// A second oblique scale for impact fragments and small pits.
			mat3 turn = mat3(vec3(.8,0.,.6),vec3(.3,.866025,-.4),vec3(-.519615,.5,.69282));
			vec3 grain;
			vec2 veil = powder(regolith,turn*planet_pos/206. + drift.gbr*.83,weights(turn*n),grain);
			float amount = (1.-smoothstep(1550.,3800.,metres))*smoothstep(14.,106.,metres);
			dust += (veil.x-.46)*amount*.67;
			cavity *= mix(1.,veil.y,amount*.79);
			gradient += transpose(turn)*grain*amount*.83;
		}
		if (metres<560.) {
			vec3 chip;
			vec2 rim = powder(chips,local_pos/32.,w,chip);
			float amount = 1.-smoothstep(108.,560.,metres);
			cavity *= mix(1.,rim.y,amount*.74);
			dust += (rim.x-.46)*amount*.81;
			gradient += chip*amount*.74;
		}
		if (metres<86.) {
			vec3 sand;
			vec2 fleck = powder(chips,local_pos/4. + vec3(.51,.25,.79),w,sand);
			float amount = 1.-smoothstep(12.,86.,metres);
			cavity *= mix(1.,fleck.y,amount*.87);
			dust += (fleck.x-.46)*amount*.96;
			gradient += sand*amount;
		}
		if (quality>1 && metres<19.) {
			// Last metre of powder, rolled onto a different face so small
			// glassy beads don't stack over the same larger fragments.
			vec3 grit;
			vec2 fines = powder(chips,local_pos.zxy+vec3(.23,.59,.78),w.zxy,grit);
			float amount = 1.-smoothstep(4.,19.,metres);
			cavity *= mix(1.,fines.y,.53*amount);
			dust += (fines.x-.46)*.51*amount;
			gradient += grit.yzx*(.69*amount);
		}
	}

	// Low-albedo mare basalts, lighter highland regolith and fresh ejected
	// material around the young craters. No blue atmospheric fog on Selene.
	vec3 mare = vec3(.026,.029,.036);
	vec3 highland = vec3(.139,.145,.158);
	vec3 albedo = mix(mare,highland,smoothstep(.22,.62,minerals));
	albedo = mix(albedo,vec3(.256,.275,.293),smoothstep(.58,.93,minerals));
	// Dark iron-rich fines pool in the maria. Fresh glass and fragments
	// are paler and slightly warmer on broken rims and excavated rays.
	float excavated = smoothstep(.37,.79,minerals*.68+dust*.32+(deposit-.5)*.14);
	vec3 ore = mix(vec3(.865,.94,1.09),vec3(1.047,1.,.945),excavated);
	albedo *= ore*clamp(.907+(mottling-.5)*.61+(deposit-.5)*.39+(dust-.46)*1.24,.39,1.68);
	if (scar>.001 && metres<6200.) {
		vec3 rock_n;
		float bright = basalt(planet_pos/vec3(66.,92.,74.) + up*mottling*.24,w,rock_n);
		float force = (1.-smoothstep(1850.,6200.,metres))*scar;
		vec3 stone = vec3(.085,.088,.096)*clamp(.43+bright*4.,.46,1.58);
		albedo = mix(albedo,stone,force*.82);
		gradient += rock_n*force*.74;
	}
	n = normalize(n+gradient-dot(gradient,n)*n);
	float dark = 1.-smoothstep(-.19,.18,dot(n,sun_direction));
	// Powder brightens close to opposition as grains hide each other's
	// shadows. Keep this directional lobe off unlit crater walls.
	float phase = max(dot(-normalize(ray),sun_direction),0.);
	float phase2 = phase*phase;
	float backscatter = phase2*phase2*phase2;
	float opposition = smoothstep(.974,1.,phase);
	float filling = (1.-dark)*(.106*backscatter+.237*opposition)*(1.-scar*.49);
	// A sun-facing wall behind the limb can only receive the cool fill.
	// Keep the last strip of sunlight on elevated summits a little longer.
	float skyline = sqrt(max(0.,2.*(length(planet_pos)-planet_radius)/planet_radius));
	float daylight = smoothstep(-.102,.031,sun+.31*skyline);
	float night_fill = mix(.41,.036,smoothstep(.02,.36,dot(n,sun_direction)));
	float nightside = mix(night_fill,1.,daylight);
	ALBEDO = albedo * shade * nightside * (.996 + filling + .38*dark);
	NORMAL = normalize(mat3(VIEW_MATRIX)*n);
	AO = clamp(ambient*cavity,.34,1.);
	AO_LIGHT_AFFECT = .59;
	ROUGHNESS = clamp(.94+(dust-.46)*.12-scar*.16,.73,.996);
	SPECULAR = .117;
}
