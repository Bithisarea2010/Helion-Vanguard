shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Seamless planet-local projection. Neither a change of cube face nor a
// floating-origin rebase changes the material's tangent frame.
instance uniform vec3 tile_center = vec3(0.0);
instance uniform vec4 stitches = vec4(0.0);
uniform float planet_radius = 60000.0;
uniform bool lunar = false;
uniform bool arid = false;
uniform int quality = 1;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sun_direction = vec3(0.45,0.82,0.35);
uniform float coverage : hint_range(0.0, 1.0) = 0.0;
uniform float cloud_time = 0.;
uniform sampler3D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 haze_color = vec3(0.27,0.42,0.61);
uniform float haze_strength = 1.0;
uniform sampler2D micro_texture : filter_linear_mipmap, repeat_enable;
uniform sampler2D ground_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D meadow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D meadow_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

#include "res://shaders/explore/terrain_relief.gdshaderinc"

varying float humidity;
varying vec3 planet_pos;
varying vec3 local_pos;

void vertex() {
	humidity = fract(CUSTOM0.w) * 4.0;
	if (CUSTOM0.w > 0.5) {
		VERTEX += CUSTOM0.xyz * stitches[int(CUSTOM0.w)-1];
	}
	planet_pos = VERTEX + tile_center;
	// Keep centimetre texels precise on a planet tens of km across. All near
	// frequencies complete an integer number of cycles in a 256 m block.
	local_pos = VERTEX + mod(tile_center, vec3(256.0));
}

vec3 weights(vec3 n) {
	vec3 w = n*n;
	w *= w;
	return w / max(w.x + w.y + w.z, 0.0001);
}

float weathering(vec3 p, vec3 w) {
	return texture(micro_texture, p.zy).r * w.x
		+ texture(micro_texture, p.xz).r * w.y
		+ texture(micro_texture, p.xy).r * w.z;
}

vec3 triplanar(sampler2D tex, vec3 p, vec3 w) {
	return texture(tex, p.zy).rgb * w.x
		+ texture(tex, p.xz).rgb * w.y
		+ texture(tex, p.xy).rgb * w.z;
}

// Transform GL normal-map slopes from the three projections into one 3D
// surface gradient. A cliff and the valley floor need different tangent bases.
vec3 slopes(sampler2D tex, vec3 p, vec3 w) {
	vec2 x = (texture(tex, p.zy).rg - 0.5) * vec2(2.0,-2.0);
	vec2 y = (texture(tex, p.xz).rg - 0.5) * vec2(2.0,-2.0);
	vec2 z = (texture(tex, p.xy).rg - 0.5) * vec2(2.0,-2.0);
	return w.x * vec3(0.0,x.yx) + w.y * vec3(y.x,0.0,y.y) + w.z * vec3(z,0.0);
}

float ground_shadow(vec3 up, float h, float cosine) {
	if (lunar || coverage < 0.001 || h > 2200.0 || cosine <= 0.0) {
		return 1.0;
	}
	// Project along the sun ray onto the same spherical layer as the clouds.
	float r = planet_radius + h;
	float shell = planet_radius + 2200.0;
	float t = sqrt(max(0.0,shell*shell-r*r*(1.0-cosine*cosine))) - r*cosine;
	vec3 ray = normalize(up*r + sun_direction*t);
	vec3 p = ray*3.4 + vec3(cloud_time*0.00052,0.0,cloud_time*0.00023);
	vec4 field = textureLod(cloud_noise,p,0.);
	// Same erosion channels as the cloud volume. A wide penumbra
	// represents the fine structure averaged through the column.
	float shape = field.r+(field.g-.48)*.122+(field.a-.5)*.084;
	float shadow = smoothstep(-.037,.161,shape-(.729-coverage*.333));
	return 1.0 - 0.52 * shadow * smoothstep(0.0,0.17,cosine);
}

// Differentiate the metre-scale elevation field along east and north. The
// quadtree can now select geometry for the silhouette without also blurring
// all the valleys, spurs and drainage on the visible faces of a mountain.
vec3 range_normal(vec3 up, float metres, float sun, out float h, out float ao, out float shade) {
	vec2 uv = relief_uv(up);
	h = elevation_at(uv);
	vec2 pixel = 1.0 / vec2(textureSize(relief_atlas,0));
	float latitude = max(length(up.xy),0.012);
	vec2 step_uv = pixel * vec2(min(6.,1./latitude),1.) * (0.72+smoothstep(43000.,176000.,metres));
	vec2 span = planet_radius * step_uv * vec2(TAU * latitude,PI);
	vec2 dx = vec2(step_uv.x,0.);
	vec2 dy = vec2(0.,step_uv.y);
	dy.y = min(dy.y,max(0.,min(uv.y,1.-uv.y)-0.5*pixel.y));
	float e = elevation_at(uv+dx);
	float w = elevation_at(uv-dx);
	float n = elevation_at(uv+dy);
	float s = elevation_at(uv-dy);
	vec2 grade = vec2(e-w,n-s) / (span*2.);
	vec3 east = vec3(up.y,-up.x,0.) / latitude;
	vec3 north = cross(east,up);
	float valley = (n+s+e+w-4.*h) / (span.x + span.y);
	ao = clamp(0.96 - valley*0.51,0.49,1.);
	shade = 1.;
	if (quality > 0 && sun > 0.0 && sun < 0.9 && h > -30. && abs(up.z) < .99) {
		// A short, soft horizon test. Static relief remains legible beyond
		// the sun's near-field shadow cascades as the solar angle changes.
		vec2 sun_step = vec2(dot(sun_direction,east),dot(sun_direction,north)) * step_uv / span;
		float horizon = 0.;
		for(int i=0; i<3; i++){
			float run = i==0 ? 190. : (i==1 ? 555. : 1470.);
			float crest = elevation_at(uv+sun_step*run);
			float ray = h + sun*run + run*run*(.5/planet_radius);
			horizon = max(horizon,(crest-ray)/(26.+.074*run));
		}
		shade = 1.-smoothstep(.0,1.15,horizon)*.56*smoothstep(0.,.12,sun);
	}
	return normalize(up-(east*grade.x+north*grade.y)*.96);
}

vec3 continental_tint(float h, vec3 up, float silt, float fold) {
	// Moisture is interpolated independently of rock and snow. Resolving
	// those boundaries here prevents a single deep-water vertex from
	// turning into a triangular blue swath across the shore at low LOD.
	float disturbance = (silt-.5)*.51 + (fold-.5)*.29;
	float moist = clamp(humidity + disturbance,0.,1.);
	float temp = 26.-pow(abs(up.z),1.65)*54. - max(0.,h)*.026;
	float scree = smoothstep(495.,900.,h+disturbance*490.);
	vec3 stone = mix(vec3(.12,.111,.097),vec3(.26,.205,.135),fold);
	vec3 strand = vec3(.156,.141,.079);
	vec3 land;
	if (arid) {
		// Variations in iron and low, pale evaporite terraces on Vesper.
		land = mix(vec3(.169,.047,.022),vec3(.53,.235,.073),smoothstep(.22,.74,fold));
		land = mix(land,vec3(.112,.060,.041),scree*.81);
		float silica = 1.-smoothstep(23.,148.,h+disturbance*130.);
		land = mix(land,vec3(.49,.296,.147),silica*.74);
		float evaporite = 1.-smoothstep(3.,39.,h+disturbance*69.);
		land = mix(land,vec3(.617,.467,.302),evaporite*.83);
		strand = vec3(.61,.49,.30);
	} else {
		vec3 woodland = mix(vec3(.009,.038,.019),vec3(.054,.163,.046),smoothstep(.19,.75,silt));
		vec3 fells = mix(vec3(.039,.098,.029),vec3(.16,.19,.061),fold);
		vec3 dune = mix(vec3(.144,.102,.044),vec3(.354,.241,.104),smoothstep(.08,.84,silt));
		float dry = (1.-smoothstep(.05,.29,moist))*smoothstep(10.,23.,temp);
		land = mix(fells,woodland,smoothstep(.18,.58,moist));
		land = mix(land,dune,dry);
		// Damp inland basins keep a darker canopy. The broken gold
		// margin is narrow at the coast, broad on low river deltas.
		float delta = 1.-smoothstep(6.,81.,h+disturbance*144.);
		vec3 lowland = mix(vec3(.189,.146,.043),vec3(.012,.065,.044),moist);
		land = mix(land,lowland,delta*(1.-dry)*.71);
		land = mix(land,stone,scree);
	}
	return mix(strand,land,smoothstep(0.,arid ? 19. : 8.,h + disturbance*22.));
}

void fragment() {
	vec3 eye_ray = mat3(INV_VIEW_MATRIX) * VERTEX;
	float metres = length(eye_ray);
	vec3 up = normalize(planet_pos);
	vec3 n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	float h = UV.x;
	float sunlight = dot(up,sun_direction);
	float distant = has_relief ? smoothstep(1950.,6650.,metres) : 0.;
	float ambient = COLOR.a;
	float exposure = 1.;
	if (distant > 0.) {
		float elevation;
		float valley;
		float shade;
		// Near the waterline the sphere hit can be hundreds of metres away
		// from an oblique triangle hit. Put the sediment and rock at the
		// same shoreline as the water pass, fading out toward steep relief.
		vec3 ray = eye_ray / metres;
		float facing = max(.14,-dot(up,ray));
		float coast = (1.-smoothstep(70.,310.,abs(h))) * smoothstep(.14,.37,facing);
		vec3 chart = normalize(planet_pos + ray * (h/facing*coast*distant));
		vec3 ridge = range_normal(chart,metres,sunlight,elevation,valley,shade);
		n = normalize(mix(n,ridge,distant));
		ambient = mix(ambient,valley,distant);
		exposure = mix(1.,shade,distant);
		h = mix(h,elevation,distant);
	}
	vec3 w = weights(n);
	float tilt = max(0.0, 1.0 - dot(up,n));
	float detail = 1.0 - smoothstep(32.0,quality == 0 ? 70.0 : 155.0,metres);
	float close = 1.0 - smoothstep(6.0,quality == 0 ? 14.0 : 45.0,metres);

	// Interleave valley-scale weathering, outcrops and small lichen patches.
	// Sample away from each projection's pole to avoid stretched strata.
	float swale = weathering(planet_pos / 4730.0, w);
	float grit = distant < 1. ? weathering(local_pos / 256.0, w) : .5;
	float region = swale;
	if (distant > 0.) {
		vec4 basin = textureLod(cloud_noise,up*7.38,0.);
		vec4 rock = textureLod(cloud_noise,up*20.17+(basin.gba-.5)*.16,0.);
		vec4 woods = textureLod(cloud_noise,up*57.64+rock.gab*.11,0.);
		region = basin.r*.62 + basin.a*.38;
		swale = mix(swale,region*.39+swale*.38+woods.a*.23,distant);
		grit = mix(grit,rock.a*.47+rock.b*.2+woods.b*.33,distant);
	}
	float fleck = 0.5;
	if (detail > 0.0) {
		fleck = weathering(local_pos / 16.0, w);
	}
	float rough = (swale-0.5)*0.82 + (grit-0.5)*0.55 + (fleck-0.5)*0.20;
	float band = h * 0.42 + swale*16.0 + grit*3.0;
	float band_fade = 1.0 - smoothstep(0.5, 3.5, fwidth(band));
	float strata = band_fade * (sin(band)*0.044 + sin(band*0.49)*0.072);
	// Vesper's lava caps follow the same 46 m spacing as the survey
	// relief. Warp the seams with local erosion. On Elysian this is a
	// weaker signal on the exposed walls under the alpine snow line.
	float bed_phase = h*(TAU/46.) + (swale-.5)*2.78 + (grit-.5)*.71;
	float bed_fade = 1.-smoothstep(.37,2.77,fwidth(bed_phase));
	float cliff = smoothstep(0.073, 0.30, tilt + 0.30*rough);
	if (lunar) {
		cliff = 0.0;
		rough *= 0.42;
	}
	float snow = 0.0;
	float meadow = 0.0;
	if (!lunar && !arid) {
		float frost = h + pow(abs(up.z),1.85)*1660.0 + rough*565.0;
		snow = smoothstep(780.0,1050.0,frost) * (1.0 - smoothstep(0.16,0.54,tilt + (grit-swale)*0.50));
		meadow = smoothstep(0.004,0.064,COLOR.g - COLOR.r) * (1.0 - smoothstep(300.0,650.0,h));
	}
	float sand = lunar ? 0.0 : 1.0-smoothstep(1.0,7.0,h+rough*11.0);
	vec3 bump = vec3(0.);
	vec3 base = COLOR.rgb;
	if (!arid && !lunar) {
		// Snow cover is resolved per pixel. The underlying vertex colour also
		// supplies the terrain tint on the very coarsest orbital patches.
		base = mix(base,vec3(0.18,0.17,0.15),smoothstep(0.29,0.68,base.b));
		vec3 forest = mix(vec3(0.009,0.026,0.014), vec3(0.087,0.106,0.039), smoothstep(0.29,0.74,swale));
		forest *= 0.30+grit*0.72;
		base = mix(base,forest,meadow*0.94);
		float slope_cover = smoothstep(74.,235.,metres)*(1.-distant)*smoothstep(2.,31.,h);
		if (slope_cover > .0) {
			vec4 crowns = textureLod(cloud_noise,planet_pos/557.+vec3(swale,grit,swale)*.19,0.);
			float wash = crowns.r*.52+crowns.a*.34+crowns.b*.31-.07;
			float timber = smoothstep(.24,.57,humidity+rough*.43);
			timber *= 1.-smoothstep(360.,768.,h+107.*(wash-.5)+rough*490.);
			vec3 moss = mix(vec3(.010,.033,.017),vec3(.082,.154,.038),smoothstep(.19,.79,wash));
			moss *= .55 + .83*grit + .37*rough;
			if (quality>0 && metres<2850.) {
				vec4 needles = textureLod(cloud_noise,planet_pos/86.+crowns.rga*.13,0.);
				float trees = smoothstep(.19,.8,needles.b*.77+needles.a*.42-.08);
				float mask = (1.-smoothstep(1650.,2850.,metres))*timber*slope_cover;
				moss *= 1.+(trees-.5)*.89*mask;
				bump += (needles.gba-.5)*(.31*mask);
			}
			base = mix(base,moss,timber*slope_cover*.92);
		}
	}
	if (distant > 0.) {
		base = mix(base,continental_tint(h,up,swale,region*.48+grit*.52),distant);
	}
	if (lunar) {
		// Dark basalt plains cut by impacts and lighter fragments along rims.
		float ejecta = smoothstep(0.017,0.12,tilt) * smoothstep(-30.0,240.0,h);
		base *= 0.76 + 0.46 * ejecta;
	}
	base *= max(0.42, 0.98 + rough*1.22);

	// Bare rock uses larger bedding in the distance and broken, finer layers
	// at the boot scale. Gently displace the strata by the erosion field.
	if (cliff > 0.001 && distant < 1.) {
		vec3 broad = planet_pos / vec3(121.0,157.0,101.0) + up*swale*0.22;
		vec4 fault = textureLod(cloud_noise,planet_pos/2360.,0.);
		broad += (fault.rag-.5)*vec3(.84,.19,.63);
		if (arid) {
			broad += vec3(grit,swale,rough)*vec3(.09,.17,.12);
		}
		vec3 stone = triplanar(cliff_albedo,broad,w);
		vec3 relief = slopes(cliff_normal,broad,w);
		if (quality > 0) {
			// A second, oblique projection cuts through the horizontal beds.
			// Rotate its gradients back into the original planet frame too.
			mat3 rotation = mat3(vec3(.8,0.,.6),vec3(.3,.866025,-.4),vec3(-.519615,.5,.69282));
			vec3 cracks = rotation * (planet_pos / 68.) + fault.gra*.79;
			vec3 joint_w = weights(rotation*n);
			vec3 veins = triplanar(cliff_albedo,cracks,joint_w);
			vec3 fracture = transpose(rotation) * slopes(cliff_normal,cracks,joint_w);
			float joint = smoothstep(.18,.84,fault.a*.64 + swale*.36)*(arid ? .41 : .82);
			stone = mix(stone*(.56+veins.g*2.7),veins*(.60+stone.g*2.4),joint);
			relief = mix(relief+.55*fracture,fracture+.36*relief,joint);
		}
		if (detail > 0.0) {
			vec3 fine = local_pos / 4.0;
			stone = mix(stone,triplanar(cliff_albedo,fine,w),detail*0.80);
			relief = mix(relief,slopes(cliff_normal,fine,w),detail);
		}
		vec3 rock = vec3(dot(stone,vec3(0.35,0.54,0.11)));
		rock *= mix(vec3(0.54,0.60,0.67),vec3(1.07,0.94,0.80),swale);
		if (arid) {
			vec3 rust = mix(vec3(.095,.037,.021),vec3(.401,.141,.049),swale);
			rock = mix(stone*vec3(1.15,1.08,.94),rust,.41);
		}
		float level = sin(bed_phase);
		float bedding = smoothstep(.16,.91,level+.28*(fault.g-.5));
		float seam = smoothstep(.23,.94,-level+.24*(fault.a-.5));
		float exposed = bed_fade*mix(.56,1.,fault.b);
		if (arid) {
			vec3 iron = vec3(.34,.077,.028)*(.55+stone.g*2.7);
			vec3 silica = vec3(.47,.278,.133)*(.46+stone.g*3.1);
			rock = mix(rock,iron,seam*exposed*.81);
			rock = mix(rock,silica,bedding*exposed*.72);
		} else {
			rock *= mix(vec3(1.),vec3(.73,.782,.824),seam*exposed);
			rock *= 1.+bedding*exposed*.17;
		}
		// Across a hard lip the rock normal faces upwards, rolling
		// underneath on the other side. The final gradient is tangent.
		relief += up*((arid ? .29 : .093)*cos(bed_phase)*exposed);
		base = mix(base,rock * (1.0 + strata + 0.47*rough),cliff*(1.-distant));
		bump += relief * cliff * 0.92 * (1.-distant);
	}
	if (distant > 0.) {
		float bedding = h*.034 + 11.*swale + 5.*region;
		float bands = .082*sin(bedding) + .133*sin(bedding*.27);
		vec3 granite = mix(vec3(.056,.061,.071),vec3(.19,.168,.143),swale);
		if (arid) { granite = mix(vec3(.080,.045,.033),vec3(.38,.132,.048),swale); }
		base = mix(base,granite*(1.+bands+rough*.94),distant*smoothstep(.052,.28,tilt+rough*.36));
	}

	// Dry regolith collects in long shallow drifts. Two wavenumbers
	// complete whole cycles over the 256 m rebase interval. Suppress
	// individual crests as their period approaches a screen pixel.
	float footprint = length(fwidth(local_pos));
	float loose = arid ? smoothstep(6.,21.,h) : sand*smoothstep(-1.,1.,h);
	loose *= 1.-smoothstep(.031,.16,tilt);
	float dune = 0.;
	if (loose > .001 && metres < 1460.) {
		vec3 axis = vec3(13.,2.,6.);
		float wave = dot(local_pos,axis)*(TAU/256.)+swale*11.+grit*1.74;
		float amplitude = loose*(1.-smoothstep(3.,7.,footprint))*(1.-smoothstep(530.,1460.,metres));
		dune = amplitude*sin(wave);
		bump += normalize(axis)*(.104*amplitude*cos(wave));
		base *= 1.+dune*.16;
	}

	float soil_ao = 1.0;
	float pores = .5;
	float film = 0.;
	if (detail > 0.0 && cliff < 0.998) {
		vec3 soil_uv = local_pos * (83.0 / 256.0);
		vec3 soil = triplanar(ground_albedo,soil_uv,w);
		vec3 soil_bump = vec3(0.0);
		if (close > 0.0) {
			soil_bump = slopes(ground_normal,soil_uv,w);
		}
		if (quality>0 && close>.0) {
			vec4 grains = textureLod(cloud_noise,local_pos*.125,0.);
			float fade = close*(1.-smoothstep(.025,.121,footprint));
			pores = mix(.5,grains.g*.62+grains.a*.38,fade);
			soil_bump += (grains.rab-.5)*(.31*fade);
		}
		if (lunar) {
			soil = vec3(dot(soil,vec3(0.23,0.48,0.24))) * vec3(0.94,0.96,1.0);
		} else if (arid) {
			// Iron-rich dust fills the gaps between paler quartz grains.
			float quartz = smoothstep(.41,.82,grit*.35+fleck*.36+pores*.29);
			float grain = dot(soil,vec3(.45,.43,.12));
			vec3 oxide = mix(vec3(.295,.087,.033),vec3(.59,.319,.127),quartz);
			soil = mix(soil*vec3(1.71,1.05,.78),oxide*(.48+grain*3.7),.53);
			soil *= 1.+.22*dune;
		} else if (meadow > 0.001) {
			float turf = smoothstep(0.23,0.59,grit*0.72+fleck*0.41+swale*0.25-0.19) * meadow;
			vec3 moss_uv = local_pos * (121.0 / 256.0);
			vec3 moss = triplanar(meadow_albedo,moss_uv,w);
			float greenery = smoothstep(.31,.67,pores*.49+fleck*.28+grit*.23);
			vec3 fibre = mix(vec3(.172,.389,.181),vec3(.49,.646,.197),greenery);
			float shoots = smoothstep(.39,.73,moss.g*1.9+pores*.61);
			turf = clamp(turf+(shoots-.47)*.34*meadow,0.,1.);
			soil = mix(soil,moss*fibre,turf);
			if (close > 0.0 && quality > 0) {
				soil_bump = mix(soil_bump,slopes(meadow_normal,moss_uv,w),turf);
			}
		}
		if (sand > .001) {
			// Mineral shingle replaces the dark, leafy forest floor at the
			// wrack line. The submerged fraction remains visible in refraction.
			vec3 gravel_uv = local_pos * .5;
			vec3 gravel = triplanar(cliff_albedo,gravel_uv,w);
			float sorted = smoothstep(.32,.68,fleck*.74+grit*.39-.08);
			vec3 sediment = arid ? vec3(.51,.371,.211) : vec3(.23,.175,.113);
			sediment *= .74 + .34*grit + .26*fleck;
			vec3 shingle = mix(sediment,gravel*(arid ? 1.35 : .94),.29+.59*sorted);
			soil = mix(soil,shingle,sand*.91);
			if (quality>0 && close>.0) {
				vec3 gravel_n = slopes(cliff_normal,gravel_uv,w);
				soil_bump = mix(soil_bump,gravel_n,sand*.83);
			}
		}
		if (loose > .001 && footprint < .17) {
			vec3 wind = vec3(838.,72.,393.);
			float phase = dot(local_pos,wind)*(TAU/256.)+grit*11.+fleck*3.;
			float ripples = loose*(1.-smoothstep(.026,.17,footprint));
			ripples *= smoothstep(.19,.62,grit*.41+fleck*.59);
			float pitch = cos(phase);
			float ridge = sin(phase);
			// A second harmonic breaks the symmetry of windward and
			// sheltered slopes. Dust collects on the gentler faces.
			float shape = ridge+.21*(1.-2.*pitch*pitch);
			soil *= 1.+ripples*(shape*.23+(pores-.5)*.48);
			soil_bump = mix(soil_bump,soil_bump*.29+normalize(wind)*(.29*pitch*(1.+.84*ridge)),ripples);
		}
		if (wetness>.0 && !lunar) {
			// Wet pores join into reflective films on flat sheltered soil.
			float basin = .90-grit*.60-fleck*.29-pores*.33;
			film = smoothstep(.63,.94,basin+wetness*.48)*(1.-smoothstep(.001,.036,tilt));
			film *= (1.-cliff)*detail*wetness*(1.-snow);
			soil_bump *= 1.-film*.88;
		}
		soil *= max(0.08,0.75 + rough*0.92 + (fleck-0.5)*0.75 + (pores-.5)*.44);
		base = mix(base, soil, (1.0-cliff)*detail*0.93);
		bump += soil_bump * (1.0-cliff)*close*0.79;
		soil_ao = mix(1.0,clamp(0.65+soil.g*2.7,0.55,1.0),detail);
	}

	if (arid && h < 64.) {
		// Efflorescence concentrates in pale, sinuous rings following old
		// water levels. Leave the steeper iron-rich banks exposed.
		float line = h + rough*8. + (grit-.5)*3.;
		float salt = (1.-smoothstep(6.,19.,line))*(1.-smoothstep(.025,.16,tilt));
		float layers = sin(line*2.7 + swale*6.);
		float crust = smoothstep(-1.6,.88,h);
		vec3 halite = mix(vec3(.29,.173,.087),vec3(.59,.51,.356),crust);
		halite *= 1.+rough*.54+layers*.08;
		base = mix(base,halite,salt*.92);
		bump *= 1.-.56*salt;
	}
	vec3 ice = vec3(0.53,0.62,0.72) * (0.93 + rough*0.58);
	base = mix(base, ice, snow);
	bump *= 1.0-snow*0.75;
	n = normalize(n + bump - dot(n,bump)*n);
	NORMAL = normalize(mat3(VIEW_MATRIX)*n);
	float wet = lunar ? 0.0 : max(wetness, 1.0-smoothstep(0.3,2.1,h+rough));
	float absorption = wet * clamp(0.64+rough,0.25,1.0);
	absorption = max(absorption,film);
	float grain_roughness = clamp(.95-cliff*.20+rough*.16-absorption*.71,.17,1.);
	ROUGHNESS = mix(grain_roughness,.114,film);
	float bank_ao = lunar ? 1. : .84+.16*smoothstep(0.,5.,abs(h)+rough);
	AO = ambient * soil_ao * bank_ao;
	AO_LIGHT_AFFECT = 0.47;
	ALBEDO = base * exposure * ground_shadow(up,h,sunlight) * (1.0-absorption*0.46);

	if (!lunar && haze_strength > 0.0) {
		float height = max(0.0,length(planet_pos - eye_ray)-planet_radius);
		float air = (1.0-smoothstep(900.0,8800.0,height)) * exp(-max(h,0.0)*0.0014);
		float distance_factor = 1.0-exp(-max(metres-54.0,0.0)*0.00019*air*haze_strength);
		float forward = max(0.0,dot(normalize(eye_ray),sun_direction));
		float day = smoothstep(-0.15,0.27,sunlight);
		float dawn = 1.0 - smoothstep(0.03,0.57,sunlight);
		vec3 radiance = mix(haze_color,vec3(1.0,0.53,0.26),dawn*0.60);
		radiance += vec3(.79,.589,.34)*pow(forward,12.)*(.29+.84*dawn);
		radiance = mix(vec3(0.018,0.027,0.055),radiance,day);
		ALBEDO *= 1.0-distance_factor;
		EMISSION = radiance * distance_factor;
	}
}
