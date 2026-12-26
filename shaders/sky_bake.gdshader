shader_type canvas_item;
// =============================================================================
// Helion Vanguard — deep-space backdrop, baked to an equirect panorama ONCE per
// mission. After the bake the sky costs a single texture fetch per pixel, so
// this shader can be as expensive as it likes: everything below is paid for in
// one frame at load and never again.
//
// Layers:
//   * domain-warped nebula in three emission colours, with a dense galactic
//     band and dark absorption lanes cutting through it
//   * a separate dust layer that OCCLUDES stars behind it (the old version
//     added nebula and stars independently, so bright stars sat on top of thick
//     cloud and the volume read flat)
//   * seven star scales with colour temperature, plus rare bright stars that get
//     a small diffraction cross
//   * unresolved light between the separate deep-sky galaxies
//   * the local sun: disc, corona, wide glare and six-spoke diffraction rays
// =============================================================================

uniform vec3 nebula_a : source_color = vec3(0.16, 0.05, 0.28);
uniform vec3 nebula_b : source_color = vec3(0.02, 0.16, 0.30);
uniform vec3 nebula_c : source_color = vec3(0.30, 0.10, 0.05);
uniform float nebula_intensity : hint_range(0.0, 3.0) = 1.0;
uniform float star_brightness : hint_range(0.0, 4.0) = 1.6;
uniform float band_tilt = 0.2;
uniform vec3 sun_dir = vec3(0.45, 0.25, 0.6);
uniform vec3 sun_tint : source_color = vec3(1.0, 0.85, 0.55);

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
		p = p * 2.03 + vec3(1.7);
		a *= 0.5;
	}
	return r;
}

// ridged noise gives the filament structure real emission nebulae have
float ridged(vec3 p, int oct) {
	float a = 0.5;
	float r = 0.0;
	for (int i = 0; i < oct; i++) {
		float n = 1.0 - abs(vnoise(p) * 2.0 - 1.0);
		r += a * n * n;
		p = p * 2.17 + vec3(3.3);
		a *= 0.5;
	}
	return r;
}

// swirl the sample point by a lower-frequency noise field: turns smooth blobs
// into the wispy, curdled structure that reads as gas
vec3 warp(vec3 p, float amount) {
	vec3 o = vec3(fbm(p * 1.3 + vec3(0.0), 3), fbm(p * 1.3 + vec3(17.0), 3),
		fbm(p * 1.3 + vec3(43.0), 3)) - vec3(0.5);
	return p + o * amount;
}

// Resolve the same three octaves into both starlight and the thin
// scattering ridges which trace the edges of the interstellar dust.
vec2 stellar_cloud(vec3 p) {
	vec2 cloud = vec2(0.);
	float weight = .5;
	for (int i=0;i<3;i++) {
		float dust = vnoise(p);
		float edge = 1.-abs(2.*dust-1.);
		cloud += vec2(dust,edge*edge)*weight;
		p = p*2.03+vec3(1.7);
		weight *= .5;
	}
	return cloud;
}

float star_layer(vec3 d, float scale, float thresh, out float tint) {
	vec3 sp = d * scale;
	vec3 cell = floor(sp);
	float h = hash13(cell);
	tint = hash13(cell + 13.37);
	if (h > thresh) {
		vec3 jit = vec3(hash13(cell+5.1),hash13(cell+9.7),hash13(cell+2.3))-.5;
		vec3 c = fract(sp)-(.5+jit*(scale<90. ? .34 : .47));
		float r2 = dot(c,c);
		float bright = (h-thresh)/(1.-thresh);
		float radiance = exp2(-r2*78.)+.047*exp2(-r2*18.);
		if (scale<90.) {
			// Project into a local tangent plane. The cross and airy core
			// now coincide even around the panorama seam and at the poles.
			vec3 east = normalize(vec3(-d.z,0.,d.x)+vec3(.000001,0.,.000001));
			vec2 uv = vec2(dot(c,east),dot(c,cross(east,d)));
			vec2 rays = exp2(-uv*uv*837.);
			radiance += .169*(rays.x+rays.y)*exp2(-r2*13.)*bright;
		}
		return radiance*(1.-smoothstep(.038,scale<90. ? .108 : .069,r2))*bright;
	}
	return 0.0;
}

void fragment() {
	float az = (UV.x - 0.5) * TAU;
	float el = (0.5 - UV.y) * PI;
	vec3 d = vec3(sin(az) * cos(el), sin(el), -cos(az) * cos(el));

	// --- galactic band -------------------------------------------------------
	float band = exp(-abs(d.y + band_tilt) * 3.0);
	float band_tight = exp(-abs(d.y + band_tilt) * 8.0);

	// --- nebula --------------------------------------------------------------
	vec3 w1 = warp(d * 2.2 + vec3(9.2), 0.55);
	vec3 w2 = warp(d * 4.4 + vec3(3.1), 0.35);
	float n1 = ridged(w1, 5);
	float n2 = fbm(w2, 5);
	float n3 = ridged(warp(d * 1.15 + vec3(21.0), 0.8), 4);
	vec3 neb = nebula_a * pow(n1, 2.1) * 2.6
		+ nebula_b * pow(n2, 2.6) * 2.2
		+ nebula_c * pow(n3, 2.9) * 3.0 * band;
	neb *= (0.26 + 0.95 * band) * nebula_intensity;

	// The crowded stellar sheet follows the folds of the dust clouds.
	// Keep the distant knots subdued outside this irregular ribbon.
	vec2 matter = stellar_cloud(d*26.+vec3(77.)+vec3(n1,n2,n3)*.84);
	float latitude = d.y+band_tilt+.231*(n1-.31)+.17*(n2-.48)+.096*(matter.r-.43);
	float sheet = exp2(-abs(latitude)*9.1);
	float rift = (1.-smoothstep(.002,.059,abs(latitude+.043)))*smoothstep(.31,.63,n2);
	float lace = smoothstep(.418,.752,matter.g)*sheet;
	float hubs = smoothstep(.43,.738,matter.r)*sheet;
	vec3 gas = mix(nebula_b,nebula_c,smoothstep(.26,.65,n3));
	neb += (gas*.41+vec3(.016,.011,.022))*lace*nebula_intensity;

	// hot cores: the brightest filaments bleach toward white
	float core = smoothstep(0.55, 0.95, n1 * n3);
	neb += mix(nebula_a, vec3(1.0), 0.7) * core * 0.9 * band;

	// --- dark dust lanes -----------------------------------------------------
	// these both eat nebula emission AND occlude the stars behind them, which is
	// what gives the backdrop a sense of depth instead of layered decals
	float dust = smoothstep(0.42, 0.78, fbm(warp(d * 3.1 + vec3(61.0), 0.6), 4));
	float dust_mask = (1.-dust*(.55+.4*band_tight))*(1.-rift*.63);
	neb *= dust_mask;

	// --- stars ---------------------------------------------------------------
	// Seven magnitude layers, not four. The eye reads star DENSITY as depth, and
	// three faint layers below the old floor are what turn a scattering of dots
	// into a sky you cannot count. They cost nothing at runtime: this whole
	// shader is paid for once, in the panorama bake.
	float t1; float t2; float t3; float t4; float t5; float t6; float t7;
	float s0 = star_layer(d, 1500.0, 0.9955, t5);   // unresolved dust of stars
	float s0b = star_layer(d, 1050.0, 0.9962, t6);
	float s0c = star_layer(d, 820.0, 0.9968, t7);
	float s1 = star_layer(d, 620.0, 0.9975, t1);
	float s2 = star_layer(d, 300.0, 0.9968, t2);
	float s3 = star_layer(d, 130.0, 0.9982, t3);
	float s4 = star_layer(d, 58.0, 0.9992, t4);
	// O-B blue through K-M red, weighted the way a real field looks
	vec3 sc1 = mix(vec3(0.70, 0.80, 1.0), vec3(1.0, 0.86, 0.68), t1);
	vec3 sc2 = mix(vec3(0.78, 0.86, 1.0), vec3(1.0, 0.80, 0.60), t2);
	vec3 sc3 = mix(vec3(0.85, 0.92, 1.0), vec3(1.0, 0.72, 0.48), t3);
	vec3 sc4 = mix(vec3(0.90, 0.95, 1.0), vec3(1.0, 0.68, 0.42), t4);
	// the faint field skews red: most stars in any real sky are K and M dwarfs
	vec3 sc5 = mix(vec3(0.80, 0.84, 0.98), vec3(1.0, 0.78, 0.58), t5 * 0.7 + 0.3);
	vec3 sc6 = mix(vec3(0.82, 0.86, 0.98), vec3(1.0, 0.76, 0.56), t6 * 0.7 + 0.3);
	vec3 sc7 = mix(vec3(0.84, 0.88, 1.0), vec3(1.0, 0.74, 0.54), t7 * 0.7 + 0.3);
	// the galactic band is crowded with unresolved stars
	float crowd = .64+1.23*band+1.24*hubs+.48*sheet;
	vec3 stars = (s1 * sc1 * 0.8 + s2 * sc2 * 1.2 + s3 * sc3 * 2.0) * crowd;
	stars += (s0 * sc5 * 0.30 + s0b * sc6 * 0.40 + s0c * sc7 * 0.52) * crowd;
	// and a genuinely unresolvable component: the summed light of everything too
	// faint to be its own point, concentrated hard into the plane of the galaxy
	float milk = pow(matter.r,2.4)*(.27*band_tight+.73*sheet);
	vec3 old_stars = mix(vec3(.76,.843,1.),vec3(1.,.772,.537),hubs);
	stars += old_stars*milk*.127;
	stars += (sc4*s4*3.1+sc3*s3*.47)*(1.+.42*hubs);
	stars *= star_brightness * dust_mask;

	// --- distant galaxy cluster ----------------------------------------------
	// The two hand-placed exponential blobs that used to live here are gone:
	// named galaxies are now real objects with their own high-resolution bakes
	// (see scripts/environment/DeepSky.gd), and painting a second, blurrier copy
	// of the same idea into the panorama only fought them. What remains is the
	// faint, genuinely unresolvable background of everything else out there.
	float far_field = pow(fbm(d * 9.0 + vec3(131.0), 4), 5.0) * (1.0 - band);
	vec3 galaxies = vec3(0.80, 0.84, 1.0) * far_field * 0.30;

	// --- the local sun -------------------------------------------------------
	vec3 sdn = normalize(sun_dir);
	float ang = acos(clamp(dot(d, sdn), -1.0, 1.0));
	// a tight, very bright disc: the bloom pass does the flare, so an oversized
	// soft disc just reads as a fuzzy ball rather than a star
	float disc = 1.-smoothstep(.0042,.0062,ang);
	float limb = smoothstep(.0012,.0062,ang);
	float corona = exp(-ang * 90.0);
	float glare = exp(-ang * 13.0) * 0.4;
	float halo = exp(-ang * 2.2) * 0.05;
	vec3 ref_up = abs(sdn.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 tx = normalize(cross(ref_up, sdn));
	vec3 ty = cross(sdn, tx);
	float phi = atan(dot(d,ty),dot(d,tx)+.000001);
	// six short spokes. exp(-ang * 11) reached ~17 deg and turned the star into
	// a lens-flare starburst that dominated the frame
	float rays = pow(abs(cos(phi * 3.0)), 16.0) * exp(-ang * 42.0) * 0.55;
	vec3 sun_col = mix(sun_tint, vec3(1.0), 0.75) * disc * (57.0 - limb * 12.0)
		+ sun_tint * (corona * 3.0 + glare * 0.5 + rays + halo);

	COLOR = vec4(neb + stars + galaxies + sun_col + vec3(0.004, 0.005, 0.010), 1.0);
}
