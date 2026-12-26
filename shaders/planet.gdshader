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
	return vec2(.5+prime_meridian+atan(p.x,p.z)/TAU,clamp(.5+asin(clamp(p.y,-1.,1.))/PI,.001,.999));
}
float pressure_at(vec2 uv, vec2 dx, vec2 dy) {
	return textureGrad(giant_weather,uv,dx,dy).r;
}

vec3 cloud_decks(vec3 p, float mu, out float high) {
	vec3 gas = rot_y(p,TIME*spin);
	vec2 uv = wind_uv(gas);
	vec2 gradx = dFdx(uv);
	vec2 grady = dFdy(uv);
	gradx.x -= round(gradx.x);
	grady.x -= round(grady.x);
	float jet = sin(band_freq*gas.y+cos(19.*gas.y)) + .33*sin(52.*gas.y-.7);
	// The phase oscillates so an oval can stretch without being wound up
	// indefinitely at the back of a long mission.
	uv.x += (.0018+.0022*sin(TIME*.036))*jet*turbulence;
	float cloud = pressure_at(uv,gradx,grady);
	float power = .0;
	float dark = .0;
	float weight = 1.-smoothstep(.2,.48,abs(uv.y-.5));
	if (weather_detail>=1) {
		vec2 trail = vec2(uv.x*2.+.075*TIME*spin+.0021*jet,.24+.52*uv.y);
		float plume = pressure_at(trail,gradx*vec2(2.,.52),grady*vec2(2.,.52));
		cloud += .204*(plume-.5)*weight;
		power = smoothstep(.49,.81,cloud*.71+plume*.29);
	}
	if (weather_detail>=2) {
		// Finite separation between decks. Shadow displacement grows at
		// glancing angles and follows the actual direction to the key light.
		float sep = .0064/max(.21,mu+.09);
		vec2 sun = wind_uv(rot_y(normalize(p+ring_sun*sep),TIME*spin));
		float raised = pressure_at(sun,gradx,grady);
		dark = weight*smoothstep(.03,.31,raised-cloud);
		if (weather_detail>=3) {
			vec2 grain_uv = vec2(uv.x*4.+.191*TIME*spin, .42+(uv.y-.38)*1.46);
			float fine = pressure_at(grain_uv,gradx*vec2(4.,1.46),grady*vec2(4.,1.46));
			cloud += (fine-.5)*.11*weight;
			power += .14*weight*smoothstep(.39,.76,fine);
		}
	}
	float sediment = smoothstep(.18,.65,cloud);
	float crystals = smoothstep(.46,.81,cloud+.056*jet);
	vec3 deep = mix(.56*col_b,1.21*col_a,sediment);
	vec3 veil = mix(col_a*1.12,col_c,.31+.55*crystals);
	vec3 body = mix(deep,veil,crystals);
	high = clamp(power*.42+crystals*.54,.0,1.)*cloud_amount;
	return body * (.84+.33*cloud+.19*power) * (1.-.33*dark);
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
	if (rocky < 0.5) {
		base = cloud_decks(p,dot(n,L),cl);
	} else {
		// continents, seas and mountain speckle instead of bands
		land_h = fbm(p * 3.4 + vec3(11.0), 4);
		float sea = 1.-smoothstep(water_level - 0.02, water_level + 0.02, land_h);
		base = mix(col_b, col_a, smoothstep(0.35, 0.65, land_h * 1.2));
		base = mix(base, col_c, pow(fbm(p * 14.0, 2), 3.0));
		if (water_level > 0.001) {
			vec3 ocean = mix(col_a * 0.25, col_a * 0.55, smoothstep(0.0, 0.35, land_h));
			base = mix(base, ocean, sea);
			shininess = sea;
		}
		if (ice_caps > 0.001) {
			cap = smoothstep(0.62, 0.86, abs(p.y) + land_h * 0.12) * ice_caps;
			base = mix(base, vec3(0.90, 0.94, 0.98), cap);
			shininess *= 1.0 - cap;
		}
	}

	// ---------------------------------------------------------------- clouds
	if (rocky >= .5 && cloud_amount > 0.001) {
		vec3 cp = rot_y(p, TIME * spin) * 4.2;
		cl = smoothstep(0.50, 0.78, fbm(cp + vec3(fbm(cp * 0.6, 2) * 1.4), 4)) * cloud_amount;
	}

	// ---------------------------------------------------------- day and night
	float ndl = dot(n, L);
	// wide soft terminator; real planets do not have a knife edge because the
	// atmosphere scatters light past the geometric limb
	float day = smoothstep(-0.09, 0.19, ndl) * (.28+.72*sqrt(max(0.,ndl)));
	// warm forward-scattered band right at the terminator
	float twilight = exp(-pow(abs(ndl+.012)*13.,2.)) * .145;

	vec3 lit = base * sun_color * day;
	// clouds sit above the surface: they light up and cast a soft shadow down
	lit = mix(lit, vec3(0.92, 0.94, 0.98) * sun_color * day, cl * 0.85);
	lit *= 1.0 - cl * 0.25;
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
	if (city_lights > 0.001) {
		float pop = smoothstep(0.55, 0.80, land_h) * (1.0 - shininess) * (1.0 - cap);
		float grid = smoothstep(0.60, 0.95, fbm(p * 26.0 + vec3(7.0), 2));
		lit += vec3(1.0, 0.80, 0.45) * pop * grid * night * city_lights * 1.4 * (1.0 - cl * 0.8);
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
