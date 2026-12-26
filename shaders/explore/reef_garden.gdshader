shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Keep all surfaces in the opaque depth buffer. The liquid shader sees the
// moving outline of each blade above or below the refracting interface.
uniform sampler2D tissue : filter_linear_mipmap, repeat_enable;
uniform vec3 across;
uniform vec3 along;
uniform vec3 cove_origin;
uniform float daylight = 1.;
uniform float elapsed;

varying flat float role;
varying flat vec4 pigments;
varying vec3 view_normal;
varying vec3 local;
varying float mask;
varying float exposure;

void vertex() {
	role = UV2.x;
	mask = UV2.y;
	pigments = INSTANCE_CUSTOM;
	local = VERTEX;
	vec3 root = MODEL_MATRIX[3].xyz-cove_origin;
	vec3 x = MODEL_MATRIX[0].xyz;
	vec3 y = MODEL_MATRIX[1].xyz;
	vec3 z = MODEL_MATRIX[2].xyz;
	vec3 up = normalize(y);
	vec3 n = NORMAL;
	float flex = COLOR.a;
	if (flex>.0) {
		// Project the current into a yawed, slightly sheared planting
		// frame. Waves travel down the cove with a shorter cross-swell.
		vec3 east = normalize(cross(y,z));
		vec3 back = normalize(cross(x,y));
		float phase = elapsed*.883-dot(root,along)*.41+.135*dot(root,across);
		phase += pigments.g*.93-1.785*local.y;
		float tide = .241+.54*sin(phase)+.202*sin(phase*1.713+.718);
		float eddy = .262*cos(phase*.746-1.77)+.156*sin(phase*2.749);
		vec3 flow = across*tide+along*eddy;
		vec2 drift = vec2(dot(east,flow),dot(back,flow));
		drift /= max(1.,length(drift));
		bool grass = role>8.5;
		bool polyp = role>4.5 && role<7.5;
		float gain = polyp ? .121 : (grass ? .238 : .289);
		float ripples = .0;
		if (abs(role-2.)<.25 || abs(role-6.)<.25 || grass) {
			float sway = sin(phase*2.436+mask-UV.y*5.7);
			float flutter = sin(elapsed*3.1+UV.y*8.46+mask*2.7);
			ripples = (.0161*sway+.0091*flutter)*smoothstep(.0,.73,UV.y);
		}
		vec2 bent = flex*(drift*gain+n.xz*ripples);
		VERTEX.xz += bent;
		VERTEX.y -= dot(bent,bent)*.121;
		n = normalize(n-vec3(.0,dot(n.xz,bent)*.79,.0));
	}
	float range_m = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz,MODEL_MATRIX[3].xyz);
	float fade = smoothstep(41.+pigments.g*5.,62.,range_m);
	VERTEX.y = mix(VERTEX.y,-.32,fade);
	if (fade>=1.) VERTEX = vec3(.0);
	// Inverse transpose of the actual MultiMesh transform. The local
	// Y axis stays vertical while X/Z track the tilt of the seabed.
	vec3 world_n = normalize(cross(y,z)*n.x+cross(z,x)*n.y+cross(x,y)*n.z);
	exposure = clamp(dot(world_n,up)*.547+.551,.14,1.);
	view_normal = mat3(VIEW_MATRIX)*world_n;
}

// Screen-space height derivatives give the skeleton's relief continuous
// highlights across lobes, including around the apex of a domed colony.
vec3 relief_normal(vec3 v, vec3 n, float h) {
	vec3 dx = dFdx(v);
	vec3 dy = dFdy(v);
	vec3 a = cross(dy,n);
	vec3 b = cross(n,dx);
	float det = dot(dx,a);
	vec3 gradient = (a*dFdx(h)+b*dFdy(h))*sign(det)/max(1.e-8,abs(det));
	return normalize(n-gradient/max(1.,length(gradient)*.934));
}

void fragment() {
	vec3 n = normalize(view_normal);
	vec3 base = COLOR.rgb;
	vec3 glow = vec3(.0);
	float hue = pigments.r;
	float moon = 1.-daylight;
	float grain = texture(tissue,UV*vec2(.237,.313)+pigments.gb).a;
	float rough = .574;
	float transmission = .0;
	float gloss = .277;
	float cavity = 1.;
	float margin = abs(UV.x*2.-1.);
	float fresnel = pow(1.-clamp(abs(dot(n,VIEW)),.0,1.),3.);
	if (role<.5) {
		vec2 bed = .373*local.xz+local.y*vec2(.31,.28)+pigments.bg;
		vec4 geode = texture(tissue,bed);
		float flakes = texture(tissue,bed*3.67).a;
		float chalk = smoothstep(.44,.67,geode.a+.077*geode.r);
		float coat = smoothstep(.147,.76,mask);
		float pit = geode.b;
		base *= (.286+.635*geode.a+.221*flakes-.236*pit);
		base = mix(base,vec3(.037,.077,.032),coat*(1.-chalk)*.426);
		base = mix(base,vec3(.243,.187,.119),chalk*flakes*.291*coat);
		n = relief_normal(VERTEX,n,.019*geode.a+.009*flakes-.003*pit);
		rough = .893;
		cavity = .47+.523*coat;
	} else if (abs(role-4.)<.25) {
		vec4 skeleton = texture(tissue,UV);
		float ridge = skeleton.r;
		float septa = skeleton.g;
		float mouth = skeleton.b;
		float peak = smoothstep(.34,.917,ridge);
		vec3 star = vec3(.126,.344,.229);
		vec3 rim = mix(vec3(.413,.247,.067),vec3(.648,.118,.043),hue);
		rim = mix(star,rim,smoothstep(.15,.43,hue));
		vec3 valley = mix(vec3(.021,.081,.069),vec3(.164,.066,.029),hue);
		vec3 tone = mix(valley,rim,.091+.909*pow(ridge,1.14));
		tone *= .412+.712*skeleton.a+.429*septa+.131*peak;
		tone *= 1.-.84*mouth;
		base *= tone;
		float h = .024*ridge+.0031*septa-.0035*mouth+.0041*skeleton.a;
		n = relief_normal(VERTEX,n,h);
		cavity = .43+.57*peak;
		float eye = smoothstep(.05,.4,mouth)*(1.-smoothstep(.43,.88,mouth));
		float pulse = .66+.34*sin(elapsed*.681+hue*12.566+UV.x*21.);
		glow = vec3(.047,.391,.322)*eye*(.182+.683*moon)*pulse;
		glow += rim*(.037+.237*moon)*peak*(.211+.624*septa);
		rough = .424+.116*grain-.079*septa;
		gloss = .41;
	} else if (abs(role-2.)<.25 || abs(role-9.)<.25) {
		bool grass = role>8.5;
		// Thin blades can roll clear over on a swell. Face the lit normal
		// toward the viewer so BACKLIGHT handles illumination from behind.
		if (dot(n,VIEW)<.0) n = -n;
		float grain2 = texture(tissue,vec2(UV.x*.38,UV.y*.074)+pigments.gb).a;
		float rib = 1.-smoothstep(.019,.084,margin);
		float edge = smoothstep(.78,.993,margin);
		float phase = 59.*UV.x+2.42*UV.y+.81*grain2;
		float guide = .5+.5*cos(phase+.349*cos(23.*UV.y));
		float resolved = 1.-smoothstep(.063,.29,fwidth(UV.x));
		float veins = (.313*rib+edge*.298+.163*guide)*resolved;
		vec3 green = mix(vec3(.48,1.,1.24),vec3(1.41,.921,.541),hue);
		base *= green*(.473+.343*grain2+.434*grain+veins);
		base = mix(base,base*vec3(1.61,1.195,.701),UV.y*UV.y*.43);
		n = relief_normal(VERTEX,n,(grain2*.00181+.00142*veins)*(grass ? .31 : 1.));
		cavity = .421+.568*smoothstep(-.19,.67,local.y);
		transmission = grass ? .52 : .641;
		gloss = .39;
		rough = .347+.148*grain;
		glow = base*daylight*(.033+.18*fresnel+.156*edge);
		// Near nightfall, small holdfast colonies fluoresce in the shade.
		// Pigment and growth stage limit the blue flicker to a few tips.
		float luminous = smoothstep(.57,.919,pigments.g)*(grass ? .12 : .481);
		glow += vec3(.034,.32,.373)*luminous*moon*UV.y*UV.y*(.127+.58*edge+.41*veins);
	} else if (abs(role-5.)<.25 || abs(role-6.)<.25 || abs(role-7.)<.25) {
		vec3 violet = vec3(.432,.083,.526);
		vec3 coral = vec3(.841,.161,.046);
		vec3 jade = vec3(.051,.471,.384);
		vec3 tint = mix(mix(jade,violet,smoothstep(.12,.477,hue)),coral,smoothstep(.575,.729,hue));
		vec3 neon = mix(vec3(.171,.881,.913),vec3(1.,.51,.116),smoothstep(.41,.761,hue));
		float gleam = .69+.31*sin(.96*elapsed+.8*mask+hue*6.28);
		if (abs(role-6.)<.25) {
			float tip = smoothstep(.774,.954,UV.y+.039*(grain-.5));
			float ring = sin(53.*UV.y+mask*7.31);
			float pores = smoothstep(.61,.811,grain)*(1.-tip);
			base = mix(base*vec3(.492,.419,.379),tint*(.337+.557*UV.y),.824);
			base *= .592+.471*grain+.066*ring-.291*pores;
			base = mix(base,mix(neon,vec3(.819,.691,.456),.382),tip*.688);
			glow = neon*gleam*(tip*(.081+.636*moon)+.063*fresnel);
		} else if (abs(role-7.)<.25) {
			vec2 disc = UV-.5;
			float folds = .5+.5*cos(33.*atan(disc.y,disc.x+.00001));
			base = mix(base,tint*(.289+.421*mask),.717);
			base *= (.664+.261*grain+.23*folds)*smoothstep(.037,.323,mask);
			glow = neon*gleam*moon*folds*.169*smoothstep(.089,.233,mask);
		} else {
			float ribs = .5+.5*cos(UV.x*100.531);
			base = mix(base,tint,.43)*(.361+.423*grain+.219*ribs);
		}
		glow += tint*moon*(.029+.061*fresnel+.015*gleam);
		rough = .293+.174*grain;
		transmission = .182;
		gloss = .46;
	} else if (abs(role-8.)<.25) {
		float pores = texture(tissue,UV*.437+pigments.gb).b;
		base *= mix(vec3(.819,.76,1.051),vec3(1.26,1.158,.694),hue);
		base *= (.694+.566*grain)*(1.-.72*pores);
		cavity = 1.-smoothstep(.857,1.,mask)*.63;
		n = relief_normal(VERTEX,n,-.0031*pores+.0028*grain);
		glow += base*vec3(.17,.18,.263)*moon*smoothstep(.71,.95,UV.y);
		rough = .648;
	} else {
		float bladder = 1.-step(.25,abs(role-3.));
		base *= .65+.563*grain+.149*cos(UV.x*31.416);
		rough = .683-.391*bladder;
		gloss = .27+.34*bladder;
		glow += vec3(.081,.496,.473)*moon*bladder*(.059+.264*pigments.g);
		transmission = .081+.281*bladder;
	}
	ALBEDO = base;
	NORMAL = n;
	ROUGHNESS = rough;
	SPECULAR = gloss;
	AO = cavity;
	EMISSION = glow+base*vec3(.043,.112,.127)*(.119+daylight*(.532+.428*exposure))*cavity;
	BACKLIGHT = vec3(.751,.881,.716)*transmission;
}
