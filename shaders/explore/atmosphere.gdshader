shader_type sky;
// Scene-linear radiance. Working in scale heights keeps the atmosphere legible
// on a 60 km world and gives the second planet a different aerosol profile.
#include "res://shaders/explore/air_column.gdshaderinc"
uniform float solar_visibility = 1.0;

float hash_star(vec3 p) {
	p = fract(p * vec3(0.1031,0.1030,0.0973));
	p += dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}
vec3 stars(vec3 d, float k, float probability) {
	vec3 pos = d*k;
	vec3 cell = floor(pos);
	float h = hash_star(cell);
	vec3 result = vec3(0.);
	if (h > probability) {
		float power = (h-probability)/(1.-probability);
		vec3 seed = vec3(hash_star(cell+1.53),hash_star(cell.yzx+7.61),hash_star(cell.zxy+17.1));
		vec3 delta=fract(pos)-mix(vec3(0.18),vec3(.82),seed);
		float r2 = dot(delta,delta);
		float radial = exp2(-r2*65.) + exp2(-r2*19.)*.065;
		result = mix(vec3(.50,.73,1.0),vec3(1.,.72,.44),seed.x*seed.x)*radial*(.34+2.9*power*power);
	}
	return result;
}

vec3 cosmos(vec3 d) {
	vec3 space = vec3(.00075,.00125,.0037);
	float band = dot(d,normalize(vec3(.48,.83,-.25)));
	vec3 uvw = d*.38 + vec3(.31,.28,.62);
	vec4 mist = texture(cloud_noise,uvw);
	vec4 knot = texture(cloud_noise,d*1.94+mist.r*.18);
	vec4 dust = texture(cloud_noise,d*5.25+knot.r*.12);
	float b = abs(band+(mist.a-.5)*.24);
	float plane = exp2(-b*8.);
	float knots = clamp(.4*mist.r+.35*knot.a+.25*dust.g,0.,1.);
	float vein = pow(smoothstep(.15,.83,knots),2.);
	vec3 neb = mix(vec3(.024,.043,.095),vec3(.096,.040,.048),smoothstep(.20,.78,knot.r));
	space += (neb*vein+vec3(.020,.025,.048)*mist.a)*(plane+.18);
	float cloud = smoothstep(.49,.74,knot.r*.69+mist.r*.31);
	// Thread narrow extinction lanes and scattered warm knots through the
	// broad galactic plane. Reuse the noise samples at all three scales.
	float lane = abs(band+(mist.a-.47)*.16+(knot.b-.5)*.084+(dust.g-.5)*.029);
	float soot = (1.-smoothstep(.002,.047,lane))*smoothstep(.28,.65,knot.g);
	float cluster = smoothstep(.51,.81,dust.a*.39+knot.a*.31+mist.g*.30);
	space += (vec3(.14,.132,.157)*pow(dust.a,1.6)+vec3(.139,.086,.051)*cluster)*plane*plane*(1.-cloud);
	space *= 1.-soot*.68;
	if (!AT_CUBEMAP_PASS) {
		vec3 hot = stars(d,88.,.996)*2.8 + stars(d,203.,.993)*1.3;
		vec3 grains = stars(d,345.,.990)*.43 + stars(d,538.,.990)*.25;
		space += (hot + grains*(.52+plane*1.8))*(1.-cloud*.7)*(1.-.56*soot);
	}
	return space;
}

void sky() {
	vec3 ray = normalize(EYEDIR);
	vec3 up = normalize(up_direction);
	vec3 sun = normalize(sun_direction);
	float mu = dot(ray,sun);
	float height = dot(ray,up);
	float elev = dot(sun,up);
	float air = float(atmosphere_height>0.) * exp(-max(altitude,0.) / max(1.,atmosphere_height*.226));
	float day = smoothstep(-.16,.19,elev);
	vec3 space = vec3(0.);
	if (air * day < .89 || elev < .13) { space = cosmos(ray); }
	vec4 column = air_column(ray);
	vec3 rgb = space*(1.-column.a) + column.rgb;
	// The hard solar disc and wide circumsolar aureole feed the camera bloom.
	float angle = sqrt(max(0.,2.-2.*mu));
	float vis = solar_visibility * (1.-overcast*.98);
	float disc = 1.0 - smoothstep(.0090,.0108,angle);
	float glare = .008 / (.002+angle*angle*3.0);
	float glint = exp(-angle*25.) * .62;
	if (AT_CUBEMAP_PASS) {
		COLOR = min(rgb + vis*sunlight_color*glare,vec3(3.0));
	} else {
		COLOR = max(vec3(0.),rgb + vis*sunlight_color*(disc*14.+glare+glint));
	}
}
