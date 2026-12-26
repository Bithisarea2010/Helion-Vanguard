shader_type spatial;
render_mode cull_back, shadows_disabled, unshaded;
// =============================================================================
// Helion Vanguard — planet.
//
// Fully self-lit against an explicit sun direction rather than relying on the
// scene's DirectionalLight3D: planets sit 8-30 km out, far outside the shadow
// and light-culling ranges tuned for dogfight scale, and driving the terminator
// from a uniform makes it exact and art-directable.
//
// Adds over the original banded-sphere shader: a real day/night terminator with
// warm scattering at the edge, weather-layer clouds with their own shadow, polar
// caps, night-side city lights on the rocky variant, specular sun glint on
// water, and a physically-shaped atmospheric limb that brightens toward the sun.
// One sphere per planet, 2-3 of them per mission: pure per-pixel cost.
// =============================================================================

uniform vec3 col_a : source_color = vec3(0.85, 0.55, 0.3);
uniform vec3 col_b : source_color = vec3(0.5, 0.25, 0.12);
uniform vec3 col_c : source_color = vec3(0.95, 0.85, 0.7);
uniform vec3 atmo : source_color = vec3(0.5, 0.7, 1.0);
uniform float band_freq = 9.0;
uniform float turbulence = 1.4;
uniform float atmo_power = 3.0;
uniform float atmo_strength = 1.2;
uniform float rocky : hint_range(0.0, 1.0) = 0.0;

uniform vec3 sun_dir = vec3(0.45, 0.25, 0.6);       // direction TOWARD the sun
uniform vec3 sun_color : source_color = vec3(1.0, 0.93, 0.82);
uniform float exposure = 1.6;
uniform float cloud_amount : hint_range(0.0, 1.0) = 0.55;
uniform float city_lights : hint_range(0.0, 1.0) = 0.0;
uniform float ice_caps : hint_range(0.0, 1.0) = 0.0;
uniform float water_level : hint_range(0.0, 1.0) = 0.0;
uniform float spin = 0.004;                          // radians/second

// Single-channel, linear column density from the periodic wind simulation.
// The high cloud deck is advected separately from the deeper pressure field.
uniform sampler2D giant_weather : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float prime_meridian = 0.;
uniform int weather_detail = 2;

#include "res://shaders/ring_density.gdshaderinc"

uniform vec2 ring_radii = vec2(0.);
uniform vec3 ring_sun = vec3(0.,1.,0.);
varying vec3 v_obj;
varying vec3 v_world_n;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
		mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
		mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p, int oct) {
	float a = 0.5;
	float r = 0.0;
	for (int i = 0; i < oct; i++) {
		r += a * vnoise(p);
		p = p * 2.1 + vec3(3.7);
		a *= 0.5;
	}
	return r;
}

vec3 rot_y(vec3 p, float a) {
	float s = sin(a);
	float c = cos(a);
	return vec3(p.x * c - p.z * s, p.y, p.x * s + p.z * c);
}

// Derivatives are wrapped in longitude to avoid a blur along the seam.
// Latitude is clamped so the poles sample only their own polar cap.
vec2 wind_uv(vec3 p) {
	return vec2(.5+prime_meridian+atan(p.x,p.z+.00000001)/TAU,clamp(.5+asin(clamp(p.y,-1.,1.))/PI,.001,.999));
}
float pressure_at(vec2 uv, vec2 dx, vec2 dy) {
	return textureGrad(giant_weather,uv,dx,dy).r;
}

float jet_offset(float latitude) {
	float jet = sin(band_freq*latitude+cos(19.*latitude)) + .33*sin(52.*latitude-.7);
	// A bounded shear keeps the ovals intact in long missions.
	return (.0018+.0022*sin(TIME*.036))*jet*turbulence;
}

// Elliptical distance to the largest anticyclones in the shear atlas.
// The tilt and bend are the same coefficients as tools/giant_weather.cpp.
// Longitude repeats, including when a storm passes the texture seam.
float vortex(vec2 uv, vec2 eye, vec2 axes, vec2 bend) {
	vec2 delta = uv-eye;
	delta.x -= round(delta.x);
	vec2 q = delta/axes;
	q.y += q.x*(bend.x+bend.y*q.x);
	return dot(q,q);
}

vec3 cloud_decks(vec3 p, float mu, out float high) {
	vec3 gas = rot_y(p,TIME*spin);
	vec2 uv = wind_uv(gas);
	uv.x += jet_offset(gas.y);
	vec2 gradx = dFdx(uv);
	vec2 grady = dFdy(uv);
	gradx.x -= round(gradx.x);
	grady.x -= round(grady.x);
	float resolve = 1.-smoothstep(.004,.023,length(gradx)+length(grady));
	float pressure = pressure_at(uv,gradx,grady);
	float cloud = pressure;
	float power = .0;
	float dark = .0;
	float relief = .0;
	float weight = 1.-smoothstep(.2,.48,abs(uv.y-.5));
	if (weather_detail>=1) {
		// Rising columns bow in the jet. The plume is stretched eastward
		// but keeps the local storm field's north/south meanders.
		vec2 trail = vec2(uv.x*2.+.075*TIME*spin, .24+.52*uv.y+.022*(pressure-.5));
		float plume = pressure_at(trail,gradx*vec2(2.,.52),grady*vec2(2.,.52));
		cloud += .192*(plume-.5)*weight;
		power = smoothstep(.49,.81,cloud*.71+plume*.29);
	}
	if (weather_detail>=2) {
		// Sample the sunward face in the same moving coordinates. The
		// two pressure samples reveal both occlusion and lit shoulders.
		float sep = .0064/max(.21,mu+.09);
		vec3 upper = rot_y(normalize(p+ring_sun*sep),TIME*spin);
		vec2 sun = wind_uv(upper);
		sun.x += jet_offset(upper.y);
		float raised = pressure_at(sun,gradx,grady);
		dark = weight*smoothstep(.017,.218,raised-pressure);
		relief = weight*smoothstep(.022,.195,pressure-raised);
		if (weather_detail>=3) {
			vec2 grain_uv = vec2(uv.x*4.+.191*TIME*spin, .42+(uv.y-.38)*1.46);
			float fine = pressure_at(grain_uv,gradx*vec2(4.,1.46),grady*vec2(4.,1.46));
			cloud += (fine-.5)*.11*weight;
			power += .14*weight*smoothstep(.39,.76,fine);
			if (weather_detail>=4) {
				vec2 fiber = vec2(uv.x*7.+.237*TIME*spin+.021*cloud,.37+uv.y*1.93+.014*fine);
				float cirrus = pressure_at(fiber,gradx*vec2(7.,1.93),grady*vec2(7.,1.93));
				cloud += .073*(cirrus-.5)*weight*resolve;
			}
		}
	}
	float sediment = smoothstep(.18,.65,cloud);
	float crystals = smoothstep(.475,.824,cloud+.041*sin(band_freq*gas.y+cos(19.*gas.y)));
	vec3 deep = mix(.54*col_b,1.19*col_a,sediment);
	vec3 veil = mix(col_a*1.11,col_c,.27+.58*crystals);
	vec3 body = mix(deep,veil,crystals);
	float oval = vortex(uv,vec2(.412,.626),vec2(.058,.044),vec2(-.20238,.03837));
	oval = min(oval,vortex(uv,vec2(.889,.403),vec2(.0335,.028),vec2(.01591,-.06288)));
	oval = min(oval,vortex(uv,vec2(.210,.292),vec2(.0305,.038),vec2(.03026,-.06310)));
	// Warm giants show rust-coloured upwellings. The cold giants carry
	// blue-green storms under reflective ice walls.
	float heart = (1.-smoothstep(.103,.97,oval+(pressure-.5)*.57))*resolve;
	float wall = smoothstep(.12,.47,oval)*(1.-smoothstep(.59,1.4,oval));
	float cold = smoothstep(-.17,.106,col_a.b-col_a.r);
	vec3 pigment = mix(vec3(1.09,.529,.411),vec3(.44,.938,1.18),cold);
	body *= mix(vec3(1.),pigment,heart*.83);
	body += col_c*wall*resolve*(.038+.117*power);
	body *= mix(vec3(1.),vec3(.534,.582,.664),dark);
	high = clamp(power*.38+crystals*.49+.21*relief,.0,1.)*cloud_amount;
	return body * (.79+.33*cloud+.204*power+.233*relief);
}

// A spherical slice through scattered impact bowls. Keeping the radius
// inside its jittered cell avoids cuts at cell edges and at the poles.
vec2 impact(vec3 p) {
	vec3 cell = floor(p);
	float seed = hash13(cell);
	vec3 center = vec3(seed,hash13(cell+6.21),hash13(cell.yzx+3.01))*.197+.4015;
	vec3 q = fract(p)-center;
	float radius = .152+.127*seed;
	float dist = dot(q,q)/(radius*radius);
	float floor_depth = 1.-smoothstep(.13,.96,dist);
	float rim = smoothstep(.59,.978,dist)*(1.-smoothstep(.978,1.69,dist));
	return vec2(floor_depth,rim);
}

// Screen derivatives give the local height gradient on the actual curved
// surface without additional noise evaluations at offset coordinates.
vec3 relief_normal(vec3 p, float height) {
	vec3 dx = dFdx(p);
	vec3 dy = dFdy(p);
	vec3 east = cross(dy,p);
	vec3 north = cross(p,dx);
	float area = dot(dx,east);
	vec3 slope = (east*dFdx(height)+north*dFdy(height))*sign(area)/max(abs(area),1.e-9);
	return normalize(p-slope*inversesqrt(1.+.69*dot(slope,slope)));
}

void vertex() {
	v_obj = normalize(VERTEX);
	v_world_n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 p = normalize(v_obj);
	vec3 n = normalize(v_world_n);
	vec3 L = normalize(sun_dir);

	// ---------------------------------------------------------------- surface
	// `rocky` is a per-planet uniform, so these branches are uniform across the
	// draw and cost nothing to skip. Evaluating BOTH the gas-giant and the
	// terrestrial paths for every pixel (as the first version did) doubled the
	// noise bill on the largest objects on screen.
	vec3 base;
	float cap = 0.0;
	float shininess = 0.0;
	float land_h = 0.0;
	float cl = 0.0;
	float relief_light = 1.;
	// A configured ocean requires a surface even when the mission omits
	// the optional rocky flag. Gas giants keep the single atlas path.
	bool solid = rocky>=.5 || water_level>.001;
	if (!solid) {
		base = cloud_decks(p,dot(n,L),cl);
	} else {
		float pixel = max(length(dFdx(p)),length(dFdy(p)));
		land_h = fbm(p*3.4+vec3(11.),weather_detail==0 ? 3 : 4);
		float folds = fbm(p*14.,2);
		land_h += .092*(folds-.375);
		float height = land_h*.036 + folds*.007;
		base = mix(col_b,col_a,smoothstep(.25,.65,land_h));
		if (water_level>.001) {
			float coast = land_h-water_level;
			float water = 1.-smoothstep(-.009,.008,coast);
			float shallows = smoothstep(-.096,.0,coast);
			vec3 trench = col_a*vec3(.081,.194,.287);
			vec3 reef = mix(col_a,vec3(.035,.232,.199),.66);
			vec3 shore = mix(vec3(.073,.139,.047),vec3(.307,.205,.088),folds);
			vec3 granite = mix(col_b,col_c,.37);
			base = mix(shore,granite,smoothstep(.071,.274,coast+folds*.057));
			base = mix(base,mix(trench,reef,shallows),water);
			shininess = water;
		} else {
			vec2 bowls = impact(p*2.37+3.78);
			vec2 pits = impact(p.yzx*7.61+11.5);
			height += dot(bowls,vec2(-.034,.015))+dot(pits,vec2(-.009,.004));
			bowls *= 1.-smoothstep(.054,.22,pixel*2.37);
			pits *= 1.-smoothstep(.054,.22,pixel*7.61);
			float hollow = bowls.x+pits.x*.59;
			float lip = bowls.y+pits.y*.57;
			base = mix(base,col_c,pow(folds,3.)*.92);
			base *= max(.36,.837+folds*.44-.38*hollow+.44*lip);
		}
		vec3 exposed = relief_normal(p,height);
		float grade = dot(exposed-p,ring_sun)*(1.-smoothstep(.012,.067,pixel));
		relief_light = mix(clamp(1.+grade*1.31,.27,1.56),1.,shininess);
		if (ice_caps>.001) {
			cap = smoothstep(.62,.86,abs(p.y)+land_h*.12+.22*(folds-.38))*ice_caps;
			base = mix(base,vec3(.84,.923,.98),cap);
			shininess *= 1.-cap;
		}
		if (cloud_amount>.001) {
			vec3 cp = rot_y(p,TIME*spin);
			float cloud;
			if (rocky<.5) {
				// Ocean worlds that carry the atmosphere atlas reuse its
				// wind filaments over independent, broad fronts.
				float front = fbm(cp*4.74,weather_detail>1 ? 3 : 2);
				vec2 chart = wind_uv(cp)+vec2(.107,.129)*(front-.43);
				vec2 dx = dFdx(chart);
				vec2 dy = dFdy(chart);
				dx.x -= round(dx.x);
				dy.x -= round(dy.x);
				cloud = front*.638 + pressure_at(chart,dx,dy)*.51-.063;
			} else {
				cloud = fbm(cp*4.2+vec3(fbm(cp*2.52,2)*1.4),weather_detail==0 ? 2 : 4);
			}
			cl = smoothstep(.465,.738,cloud)*cloud_amount;
		}
	}

	// ---------------------------------------------------------- day and night
	float ndl = dot(n, L);
	// wide soft terminator; real planets do not have a knife edge because the
	// atmosphere scatters light past the geometric limb
	float day = smoothstep(-0.09, 0.19, ndl) * (.28+.72*sqrt(max(0.,ndl)));
	// warm forward-scattered band right at the terminator
	float twilight = exp(-pow(abs(ndl+.012)*13.,2.)) * .145;

	vec3 lit = base*sun_color*day*relief_light;
	// The high deck catches the last sunlight past the terminator.
	float high_day = smoothstep(-.133,.182,ndl)*(.32+.68*sqrt(max(0.,ndl)));
	vec3 tops = mix(vec3(.825,.885,.99),vec3(.995,.742,.518),1.-smoothstep(-.065,.16,ndl));
	lit = mix(lit,tops*sun_color*high_day,cl*(solid ? .79 : .57));
	lit *= 1.-cl*.173;
	lit += vec3(1.0, 0.55, 0.28) * twilight * (0.35 + cl * 0.5);

	// sun glint off water
	if (shininess > 0.001) {
		vec3 V = normalize(-VERTEX);
		vec3 Lv = normalize((VIEW_MATRIX * vec4(L, 0.0)).xyz);
		vec3 Nv = normalize(NORMAL);
		float spec = pow(max(dot(reflect(-Lv, Nv), V), 0.0), 90.0);
		lit += sun_color * spec * shininess * (1.0 - cl) * 1.6 * day;
	}

	// night side: starlight/nebula fill so a backlit world still reads as a
	// sphere instead of the flat black hole punched in the sky it used to be
	float night = 1.0 - day;
	lit += base * (.064+.082*smoothstep(-.84,.01,ndl)) * night;
	if (solid && city_lights > 0.001) {
		// Harbours and settlement clusters follow the lowland side of
		// the coast. At distance trade individual lights for district glow.
		float shore = max(0.,land_h-water_level);
		float pop = (1.-smoothstep(.052,.227,shore))*(1.-shininess)*(1.-cap);
		float activity = fbm(p*26.+vec3(7.),2);
		float grid = smoothstep(.42,.662,activity);
		float blocks = hash13(floor(p*134.));
		float focus = 1.-smoothstep(.002,.011,length(fwidth(p)));
		float windows = mix(.39,.19+1.23*smoothstep(.66,.93,blocks),focus);
		vec3 sodium = mix(vec3(1.,.51,.163),vec3(.682,.801,1.),smoothstep(.60,.71,activity));
		lit += sodium*pop*grid*night*city_lights*windows*(1.-cl*.8);
	}

	// ------------------------------------------------------------- atmosphere
	// limb glow: strongest where the line of sight grazes the surface AND the
	// atmosphere is lit, so the crescent wraps the day side
	vec3 Vw = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(n, Vw), 0.0, 1.0), atmo_power);
	float atmo_lit = smoothstep(-0.35, 0.45, ndl);
	vec3 air = atmo * fres * atmo_strength * (0.22 + atmo_lit * 1.25);
	air += vec3(1.0, 0.62, 0.36) * fres * twilight * atmo_strength * 0.9;

	// Forward scattering. When the planet sits between the camera and the sun it
	// is not a black disc — the atmosphere lights up into a brilliant ring,
	// brightest on the limb nearest the star. This is the single thing that
	// makes a backlit world read as a world.
	// -Vw is the camera's view direction; when it points at the sun the planet
	// is eclipsing the star and the atmosphere should blaze
	float back = clamp(dot(-Vw, L), 0.0, 1.0);
	float limb = pow(1.0 - clamp(dot(n, Vw), 0.0, 1.0), 7.0);
	float ring_side = smoothstep(-0.55, 0.35, ndl);
	air += mix(atmo, vec3(1.0, 0.85, 0.66), 0.45) * limb
		* (0.35 + ring_side * 2.4) * back * back * atmo_strength * 2.6;

	// `unshaded` discards EMISSION entirely — the final colour has to go to
	// ALBEDO, which still carries above 1.0 into the HDR buffer for the bloom.
	// Project the equatorial ring shadow onto the sphere, including
	// its broadest divisions. Ring geometry is too far for shadow maps.
	if (ring_radii.y > 0. && abs(ring_sun.y) > .001) {
		float hit = -p.y/ring_sun.y;
		float u = (length(p+hit*ring_sun)-ring_radii.x)/(ring_radii.y-ring_radii.x);
		// Finite illumination washes out sub-pixel gaps in the penumbra.
		float penumbra = max(.0016,abs(hit)*.0042);
		float column = ring_depth(u,max(fwidth(u),penumbra));
		float transmission = exp(-column*.71/max(abs(ring_sun.y),.194));
		float eclipse = step(0.,hit)*(1.-transmission);
		lit *= 1.-.84*eclipse;
		air *= 1.-.32*eclipse;
	}
	ALBEDO = (lit + air) * exposure;
}
