shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Four separate impact surfaces share one indexed sphere. All offsets are
// in the asteroid's own frame, including the roots of the mineral clusters.
uniform sampler2D aggregate : filter_linear_mipmap, repeat_enable;
uniform sampler2D slopes : filter_linear_mipmap, repeat_enable;
uniform int quality = 1;
uniform int level = 0;
uniform float gate = 0.;
uniform float magnification = 570.;

varying vec3 body;
varying flat mat3 frame;
varying vec3 stone_normal;
varying flat vec4 rolls;
varying flat vec3 local_eye;
varying flat float radius;
varying vec4 province;

vec3 unpack_normal(vec2 uv) {
	vec2 f = uv*2.-1.;
	vec3 n = vec3(f,1.-abs(f.x)-abs(f.y));
	if (n.z<0.) {
		n.xy = (1.-abs(n.yx))*(step(vec2(0.),f)*2.-1.);
	}
	return normalize(n);
}

vec3 history_normal(int index, vec4 a, vec4 b) {
	vec4 pair = index<2 ? a : b;
	return unpack_normal((index & 1)==0 ? pair.xy : pair.zw);
}

vec4 inherited_surface(float sample_value) {
	float bits = floor(sample_value*16777216.);
	vec2 uv = vec2(mod(bits,256.),mod(floor(bits/256.),256.));
	return vec4(unpack_normal(uv/255.),floor(bits/65536.)/255.);
}

void vertex() {
	float encoded = INSTANCE_CUSTOM.r*4.;
	rolls = vec4(fract(encoded),INSTANCE_CUSTOM.gba);
	int first = min(3,int(floor(encoded)));
	int other = (first+1+int(floor(rolls.y*2.999))) & 3;
	float weight = .024+.384*rolls.z*rolls.z;
	float shell = mix(CUSTOM0[first],CUSTOM0[other],weight);
	vec3 na = history_normal(first,CUSTOM1,CUSTOM2);
	vec3 nb = history_normal(other,CUSTOM1,CUSTOM2);
	vec3 normal = normalize(mix(na,nb,weight));
	float cavity = mix(COLOR[first],COLOR[other],weight);

	radius = length(MODEL_MATRIX[0].xyz);
	// Shadow passes must see the same surface as the player's camera.
	float distance_to_eye = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz,MODEL_MATRIX[3].xyz);
	float pixels = magnification*radius/max(.01,distance_to_eye);
	float clast = step(1.,UV2.y);
	float detail = 1.;
	if (level>0) {
		// New vertices start on the straight edge of their parent and
		// separate only as they resolve. The CPU keeps a hysteresis band.
		detail = smoothstep(gate,gate*1.47,pixels);
		float delta = mix(CUSTOM3[first],CUSTOM3[other],weight);
		shell += ((delta*255.-128.)/768.)*(1.-detail);
		if (detail<.999 && clast<.5) {
			vec4 before = vec4(UV,UV2);
			vec4 prev = mix(inherited_surface(before[first]),inherited_surface(before[other]),weight);
			normal = normalize(mix(prev.xyz,normal,detail));
			cavity = mix(prev.w,cavity,detail);
		}
	}
	vec3 offset = clast*vec3(UV,UV2.x);
	vec3 point = (VERTEX-offset)*shell;
	float crystal = step(20.,UV2.y);
	if (clast>.5) {
		float born = floor(mod(UV2.y,10.))-2.;
		float grow = born>float(level)-.5 ? detail : 1.;
		float joint = fract(UV2.y+rolls.z*.781);
		float strength = mix(.66,1.,joint);
		if (crystal>.5) {
			strength *= mix(.37,1.,smoothstep(.66,.79,rolls.w));
		}
		point += offset*(grow*strength);
		normal = NORMAL;
		cavity = .58+.38*(joint-.5);
	}
	vec3 stretch = vec3(.981)+.038*rolls.zyx;
	point *= stretch;
	stone_normal = normalize(normal/stretch);
	province = vec4(cavity,clast,crystal,dot(offset,VERTEX-offset)*58.);
	NORMAL = stone_normal;
	VERTEX = point;
	body = point*radius;
	frame = mat3(MODELVIEW_MATRIX)/radius;
	local_eye = -MODELVIEW_MATRIX[3].xyz*mat3(MODELVIEW_MATRIX)/max(.001,radius);
}

// Each sample combines fractured rock height, distance to a fault, matrix
// colour and grain size. Filter in metres on the surface, even on a giant.
vec4 triplanar(vec3 p, vec3 w, float lod) {
	vec4 data = vec4(0.);
	if (w.x>.002) {data += w.x*textureLod(aggregate,p.yz,lod);}
	if (w.y>.002) {data += w.y*textureLod(aggregate,p.zx,lod);}
	if (w.z>.002) {data += w.z*textureLod(aggregate,p.xy,lod);}
	return data;
}

// Intersect the ray with a small relief slab at close range. Coordinates
// are continuous over the three projections, including at a cube diagonal.
vec3 relief(vec3 p, vec3 w, vec3 n, float lod, float resolve) {
	vec3 v = normalize(local_eye-body);
	float facing = max(0.,dot(n,v));
	vec3 delta = (v-n*facing)*(.013*resolve/max(.28,facing));
	int steps = quality>=4 ? 12 : (quality>=3 ? 8 : 5);
	float before = 1.;
	float start = .95;
	for (int i=1;i<=12;i++) {
		if (i>steps) {break;}
		float depth = .95-.92*float(i)/float(steps);
		float gap = depth-triplanar(p+delta*(depth-.51),w,lod).r;
		if (gap<=0.) {
			float at = mix(start,depth,before/max(.001,before-gap));
			return p + delta*(at-.51);
		}
		before = gap;
		start = depth;
	}
	return p-delta*.48;
}

// Signed surface gradients share the triplanar projections. They are
// prefiltered over progressively larger footprints during the bake.
vec2 rate(vec2 uv, float lod) {
	return textureLod(slopes,uv,lod).rg*255.-128.;
}

vec3 slope(vec3 p, vec3 w, float lod) {
	vec3 g = vec3(0.);
	if (w.x>.002) {g.yz += w.x*rate(p.yz,lod);}
	if (w.y>.002) {g.zx += w.y*rate(p.zx,lod);}
	if (w.z>.002) {g.xy += w.z*rate(p.xy,lod);}
	return g;
}

void fragment() {
	vec3 axis = normalize(body);
	vec3 rock_n = normalize(stone_normal);
	vec3 w = abs(mix(axis,rock_n,.81));
	w = w*w*w;
	w /= max(.0001,w.x+w.y+w.z);
	float pixel = max(length(dFdx(body)),length(dFdy(body)));
	float footprint = max(.0001,pixel*512.);
	float size = max(.01,radius);
	float scale = clamp(.34*size,1.3,12.);
	vec3 seed = vec3(rolls.x*7.7,rolls.y*6.8,rolls.z*9.1);
	vec4 mass = triplanar(body/(size*2.35)+seed,w,max(1.7,log2(footprint/(size*2.35))));
	vec4 slab = vec4(.53,.71,.475,.5);
	vec4 gravel = slab;
	vec4 fines = slab;
	float proximity = 1.-smoothstep(.24,1.1,pixel);
	float grain = 1.-smoothstep(.011,.097,pixel);
	vec3 gradient = vec3(0.);
	if (proximity>.001) {
		float lod = max(0.,log2(footprint/scale));
		vec3 rock = body/scale + seed.zxy + (mass.bgr-.5)*.014;
		if (quality>=2 && pixel<.014 && level>=3) {
			float resolve = 1.-smoothstep(.002,.014,pixel);
			rock = relief(rock,w,rock_n,lod,resolve);
		}
		// Reduce each material octave to its average before dropping it
		// at the projected-size threshold on a fast pass.
		slab = mix(slab,triplanar(rock,w,lod),proximity);
		gradient = .012*slope(rock,w,lod);
		if (quality>0 && pixel<.24) {
			vec3 p = body.yzx/.713+seed.yzx+(slab.bgr-.5)*.009;
			float gravel_lod = max(0.,log2(footprint/.713));
			float resolve = 1.-smoothstep(.132,.24,pixel);
			gravel = mix(gravel,triplanar(p,w.yzx,gravel_lod),resolve);
			gradient += .017*slope(p,w.yzx,gravel_lod).zxy*resolve;
		}
		if (quality>1 && grain>.001) {
			vec3 p = body.zxy/.117+seed;
			float fines_lod = max(0.,log2(footprint/.117));
			fines = mix(fines,triplanar(p,w.zxy,fines_lod),grain);
			gradient += .014*slope(p,w.zxy,fines_lod).yzx*grain;
		}
	}

	float color_roll = rolls.x;
	float brightness = rolls.y;
	float ore = smoothstep(.49,.81,color_roll);
	float fire = smoothstep(.50,.557,rolls.w)*(1.-smoothstep(.627,.695,rolls.w));
	float quartz = smoothstep(.645,.736,rolls.w)*(1.-smoothstep(.797,.883,rolls.w));
	float ice_roll = smoothstep(.816,.93,rolls.w);
	float cavity = clamp(province.x*.68 + mass.b*.32,0.,1.);
	float fracture = min(mass.g,.94*slab.g+.06*mass.g);
	// An inclined intrusion follows one long fault through the mass.
	// Short subsidiary cracks split off along local block boundaries.
	float width = max(pixel/size,.0018);
	float fissure = 0.;
	float lamina = 0.;
	if (quality>0 && width<.043 && proximity>.001) {
		vec3 bedding = normalize(fract(rolls.xyz*vec3(3.76,5.91,2.38)+rolls.wzy*.7)*2.-.999);
		vec4 fold = triplanar(body/(size*4.6)+seed.zyx,w,4.);
		float across = dot(body/size,bedding)-.71*(rolls.x-.5);
		across += .92*(fold.b-.47)+.53*(fold.r-.59);
		across += .216*(mass.b-.45)+.125*(mass.r-.53)+.029*(slab.b-.48);
		// Follow the inclination of the parent fault through alternating
		// compact and friable beds. Keep the relief on the coarse rock.
		float phase = across*53.+fold.g*2.7+mass.g*1.42;
		float strength = (1.-smoothstep(.011,.032,width))*(1.-province.y);
		lamina = (.57*sin(phase)+.28*sin(phase*1.83+slab.a))*strength;
		gradient += bedding*(cos(phase)*.077*strength);
		float split = abs(across+.14*(fold.g-.53)+.088*(mass.b-.47)-.019*slab.b);
		fissure = 1.-smoothstep(.0019,.0095+width,abs(across));
		float branch = 1.-smoothstep(.0012,.0045+width,split);
		fissure = max(fissure,branch*smoothstep(.30,.64,slab.b));
		fissure *= 1.-smoothstep(.011,.043,width);
		fissure *= .12+.88*smoothstep(.31,.54,.42*fold.b+.58*mass.b);
	}
	float fault = max(fissure,1.-smoothstep(.134,.363,fracture))*proximity;
	float deep = max(fissure,1.-smoothstep(.067,.232,fracture))*proximity;
	float dust = smoothstep(.28,.65,.52*mass.b+.29*mass.r+.19*slab.b);
	float frost = ice_roll*(.17+.83*smoothstep(.35,.64,mass.b*.59+mass.r*.29+slab.b*.12));
	float seam = max(.86*fissure,(.35+.65*dust)*fault)*(1.-fire);
	float ferrite = seam*ore*(1.-quartz)*(1.-ice_roll);
	float silica = quartz*seam;
	float glint = smoothstep(.68,.89,fines.a+.047*gravel.a)*grain;

	// Breccia, impact ejecta and iron oxides. Fracture fills share the
	// physical seam profile with the diffuse, specular and height fields.
	vec3 silicate = mix(vec3(.092,.105,.126),vec3(.178,.16,.135),brightness);
	vec3 iron = mix(vec3(.112,.071,.055),vec3(.238,.129,.072),brightness);
	vec3 stone = mix(silicate,iron,ore*.87);
	stone = mix(stone,vec3(.052,.048,.052),fire*.89);
	stone *= .66+.57*dust;
	stone *= 1.+lamina*vec3(.269,.202,.143);
	float oxidized = ore*smoothstep(.35,.68,cavity)*smoothstep(.49,.79,mass.a+.163*lamina);
	stone *= mix(vec3(1.),vec3(1.31,.863,.72),oxidized);
	stone *= .74+.49*brightness;
	stone *= clamp(.28+1.24*cavity,.42,1.38);
	stone *= .65+.78*slab.b;
	stone *= .45+1.16*gravel.b;
	stone *= .49+.96*fines.a;
	stone *= mix(1.,.51+1.05*fines.b,grain);
	stone *= 1.-.54*fault;
	stone += vec3(.047,.046,.039)*smoothstep(.63,.91,cavity);
	stone = mix(stone,vec3(.49,.295,.131),ferrite*.87);
	stone = mix(stone,vec3(.63,.54,.49),silica*.89);
	vec3 ice = mix(vec3(.061,.164,.206),vec3(.32,.469,.558),dust);
	ice *= .7+.47*slab.b+.19*gravel.a;
	// Freshly split ice has a dark blue center and a pale, crushed lip.
	float rime = max(0.,fault-deep)*(.51+.49*gravel.a);
	ice = mix(ice,vec3(.041,.187,.296),fault*.79);
	ice += vec3(.258,.356,.41)*rime;
	ice *= 1.+lamina*.169;
	stone = mix(stone,ice,frost);
	float heat = fire*deep*max(.64*fissure,smoothstep(.36,.64,.37*slab.b+.63*mass.b));
	float crystal = province.z;
	float salt = crystal*clamp(quartz+ice_roll,0.,1.);
	vec3 habit = mix(vec3(.326,.249,.373),vec3(.129,.312,.437),ice_roll);
	float facing = clamp(dot(normalize(NORMAL),VIEW),0.,1.);
	float tip = smoothstep(-.48,1.08,province.w);
	habit *= .39+.49*slab.r+.28*gravel.a;
	habit *= .43+.76*tip+.24*(1.-facing);
	habit += (.023+.19*tip)*vec3(.86,.95,1.)*smoothstep(.47,.71,gravel.b);
	float inclusion = smoothstep(.47,.83,gravel.a*.57+slab.a*.43);
	habit *= mix(vec3(.719,.821,1.08),vec3(1.26,1.19,1.12),inclusion);
	stone = mix(stone,habit,salt*.94);
	stone *= mix(1.,.51+.65*tip,province.y);
	stone += vec3(.09,.086,.073)*glint*(.48+ferrite+quartz+frost);

	// Geometric crater bowls take care of the silhouette. This relief is
	// much shallower, from centimetre fissures down to millimetre grains.
	vec3 n = normalize(NORMAL);
	// Offset the lighting sample along the macroscopic stone normal,
	// enough to clear the stair steps on a grazing shadow receiver.
	LIGHT_VERTEX = VERTEX+n*min(.24,.018*size);
	float bump = (.92-.31*province.y-.43*salt)*proximity;
	vec3 g = frame*(gradient-dot(gradient,rock_n)*rock_n);
	n = normalize(n-g*bump*inversesqrt(1.+.69*dot(g,g)));
	NORMAL = n;
	float micro = mix(.73,.942,gravel.a);
	micro -= .39*ferrite + .24*silica + .38*frost + .17*glint;
	float polished = crystal*(.68+.32*salt);
	micro += lamina*.087+rime*frost*.19;
	ROUGHNESS = clamp(mix(micro,.159+.23*gravel.a,polished),.12,.96);
	METALLIC = clamp(.022+.084*ore+.73*ferrite+.23*glint*(1.-salt),0.,.86);
	SPECULAR = clamp(.31+.24*salt+.21*frost,.28,.66);
	AO = clamp(.49+.52*cavity+.21*mass.r-.34*deep,.26,1.);
	AO_LIGHT_AFFECT = .48;
	ALBEDO = max(stone*.85,vec3(.004));
	// A cooling skin interrupts the hotter core. Reflected amber light
	// reaches the fractured edges without lifting the whole asteroid.
	float ember = smoothstep(.34,.72,.56*slab.a+.44*gravel.b);
	vec3 lava = mix(vec3(.674,.041,.002),vec3(3.87,.869,.092),heat*(.71+.29*ember));
	vec3 reflected = vec3(.113,.019,.004)*fire*max(0.,fault-deep)*ember;
	float fresnel = pow(1.-clamp(dot(n,VIEW),0.,1.),4.);
	vec3 rim = mix(vec3(.036,.054,.087),vec3(.069,.145,.198),frost+salt*.43);
	EMISSION = stone*(.065+.052*cavity) + rim*fresnel*(.32+.46*cavity);
	EMISSION += heat*lava+reflected+salt*habit*(.043+.24*fresnel+.073*tip+.083*inclusion);
}
