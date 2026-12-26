shader_type spatial;
render_mode cull_disabled, diffuse_burley;
#include "res://shaders/explore/plant_motion.gdshaderinc"

// UV2.x follows FloraMeshes. All twig, ground, root and canopy geometry
// shares one opaque, alpha-tested shader. Sprays carry light, tissue type,
// warmth and silhouette in RGBA, baked from the same shapes as their stems.
uniform sampler2D meadow_sprays : filter_linear_mipmap, repeat_disable;
uniform sampler2D sprays : filter_linear_mipmap, repeat_disable;
uniform sampler2D bark_relief : filter_linear_mipmap, repeat_enable;
uniform sampler2D foliage_noise : filter_linear_mipmap, repeat_enable;
uniform float wind_strength = 0.4;
uniform float wetness = 0.0;
uniform vec3 planet_center = vec3(0.0);
uniform vec3 sun_direction = vec3(-0.55,0.32,-0.77);
uniform float planet_radius = 60000.0;
uniform float cover_range = 38.0;
uniform float forest_range = 640.0;
uniform float grove_range = 2680.0;
varying vec3 crown_normal;
varying flat vec3 up_view;
varying flat float kind;
varying flat vec4 aerial;
varying flat vec3 sky;
varying float height;

void vertex() {
	kind = UV2.x;
	vec3 root = MODEL_MATRIX[3].xyz - planet_center;
	vec3 up = normalize(root);
	up_view = mat3(VIEW_MATRIX) * up;
	vec3 eye_line = MODELVIEW_MATRIX[3].xyz;
	float metres = max(0.01,length(eye_line));
	float flex = COLOR.a;
	bool bark = abs(kind - 1.0) < 0.25 || kind > 9.5;
	bool horizon = abs(kind - 3.0) < 0.25;
	bool grove = abs(kind - 5.0) < 0.25;
	bool ground = INSTANCE_CUSTOM.a < 0.5;
	vec3 tone = INSTANCE_CUSTOM.rgb;
	float variant = fract(dot(tone,vec3(3.263,7.23,1.441)));
	float sunlight = dot(up,sun_direction);
	float day = smoothstep(-0.15,0.27,sunlight);
	float facing = max(0.0,dot(eye_line/metres,mat3(VIEW_MATRIX)*sun_direction));
	sky = vec3(day,facing,INSTANCE_CUSTOM.a > 1.5 ? 1.0 : 0.0);
	aerial = vec4(0.0);

	// Match the atmosphere on the terrain. Evaluating once per distant vertex
	// avoids an expensive fog calculation on each translucent leaf fragment.
	if (metres > 54.0) {
		float dawn = 1.0 - smoothstep(0.03,0.57,sunlight);
		float air = exp(-max(length(root)-planet_radius,0.0)*0.0014);
		float scatter = 1.0-exp(-(metres-54.0)*0.000146*air);
		vec3 haze = mix(vec3(0.27,0.42,0.61),vec3(1.0,0.53,0.26),dawn*0.60);
		haze += vec3(.79,.589,.34)*pow(facing,12.)*(.29+.84*dawn);
		aerial = vec4(mix(vec3(0.018,0.027,0.055),haze,day)*scatter,scatter);
	}

	if (bark || ((kind < 0.5 || abs(kind - 8.) < .25) && INSTANCE_CUSTOM.a < 0.0)) {
		tone = vec3(1.0);
	}
	if (!bark) {
		tone *= ground ? vec3(.79,.776,.752) : vec3(.81,.784,.813);
	}
	height = VERTEX.y;
	if (horizon || grove) {
		if (sky.z > 0.5) {
			// Aspen follows spruce across the atlas row break.
			UV += vec2(-0.75,0.5);
			VERTEX.x *= 1.051;
			height *= 0.798;
			tone *= vec3(2.03,1.52,0.90);
		}
		// Cylindrical billboards keep a single curved lighting volume. A gentle
		// rake towards the eye preserves canopy area during vertical descent.
		vec3 toward = normalize(transpose(mat3(MODELVIEW_MATRIX)) * (-eye_line));
		vec3 lateral = normalize(vec3(toward.z + 0.0001,0.,-toward.x + 0.0001));
		vec3 upright = vec3(0.,1.,0.);
		vec3 front = cross(lateral,upright);
		float tilt = smoothstep(0.48,1.0,toward.y);
		float centre = mix(6.7,5.6,sky.z);
		vec3 vertical = mix(upright,cross(toward,lateral)*0.51,tilt);
		VERTEX = centre*upright + lateral*VERTEX.x + vertical*(height-centre);
		NORMAL = normalize(front*0.36+lateral*NORMAL.x*0.42+upright*(0.78+NORMAL.y*0.38));
		float edge = metres / forest_range;
		if (grove) {
			float reach = metres / grove_range;
			float fade = smoothstep(0.41+variant*0.28,0.84,edge)
				* (1.0-smoothstep(0.68+0.20*variant,1.0,reach));
			VERTEX.y -= (1.0-fade)*17.0;
			if (fade < 0.001) VERTEX = vec3(0.0);
		} else {
			VERTEX.y -= smoothstep(0.63+0.23*variant,1.0,edge)*18.0;
			if (edge >= 1.0) VERTEX = vec3(0.0);
		}
	} else {
		if (ground) {
			// A light's shadow view must use the same roots as the camera.
			float eye_distance = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz,MODEL_MATRIX[3].xyz);
			float reach = INSTANCE_CUSTOM.a < -1.5 ? min(cover_range,20.) : cover_range;
			float fade = smoothstep(reach*(.579+.149*variant),reach,eye_distance);
			VERTEX.y = mix(VERTEX.y,-0.22,fade);
			if (!bark && (kind < 0.5 || kind > 3.5)) NORMAL = normalize(NORMAL+vec3(0.,kind > 5.5 ? 0.18 : 0.38,0.));
		}
		plant_motion(VERTEX,NORMAL,flex,ground,bark,variant,root,up,
			mat3(MODEL_MATRIX),wind_strength,TIME);
	}
	COLOR.rgb *= tone;
	crown_normal = MODELVIEW_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 albedo = COLOR.rgb;
	// Bent normals orient both faces towards the upper hemisphere. Split crowns
	// carry the same normal field and avoid black facets at grazing angles.
	vec3 n = normalize(crown_normal);
	float leaf = 1.0;
	float root = 0.0;
	float silk = 0.0;
	float veins = 0.0;
	float cuticle = 0.0;
	float metres = length(VERTEX);
	float distant = smoothstep(90.0,290.0,metres);
	if (abs(kind-1.0) < 0.25) {
		float silver = sky.z;
		vec2 uv = UV*vec2(1.0,0.36);
		float knot = texture(foliage_noise,uv*vec2(1.,.61)).r;
		float grain = texture(foliage_noise,uv*vec2(4.,3.2)).r;
		vec2 corrugation = uv + (vec2(knot,grain)-.5)*vec2(.013,.005);
		vec3 relief = texture(bark_relief,corrugation,-.74).rgb;
		vec2 along = texture(bark_relief,corrugation+vec2(.0018,0.),-.74).rg;
		vec2 above = texture(bark_relief,corrugation+vec2(0.,.0028),-.74).rg;
		vec2 plate = vec2(1.-silver,silver);
		float ridge = dot(relief.rg,plate);
		vec2 gradient = vec2(ridge-dot(along,plate),ridge-dot(above,plate));
		// Silver bark peels in horizontal strips. Pine holds thicker plates.
		float scaly = mix(.23,1.64,smoothstep(.15,.83,ridge));
		albedo *= scaly * mix(.79,1.21,grain);
		albedo *= 1. - smoothstep(.69,.88,knot) * silver * .31;
		// A pale growing margin follows each lichen plate. Moisture
		// catches inside the darker fissures between plates of bark.
		float crust = relief.b*.77+knot*.17+grain*.06;
		float lichen = smoothstep(.48,.71,crust);
		float lip = 4.*lichen*(1.-lichen);
		albedo *= 1.+lip*.23*(1.-distant);
		cuticle = (1.-ridge)*wetness*.68;
		albedo = mix(albedo,vec3(.241,.271,.131)*(.47+ridge),lichen*.577);
		root = 1.-smoothstep(.043,.63,height+.53*(knot-.5));
		float damp = smoothstep(.21,.56,relief.b*.51+grain*.49);
		albedo = mix(albedo,vec3(.068,.135,.029)*(.37+ridge),root*damp*.67);
		n = normalize(n+(cross(up_view,n)*gradient.x+up_view*gradient.y)*(1.57-.54*silver));
		leaf = 0.;
	} else if (kind > 10.5) {
		leaf = 0.;
	} else if (kind > 9.5) {
		// Sections of fallen trunks use cylindrical growth rings and a few
		// shrinkage checks following the radius of the fracture.
		float warp = texture(foliage_noise,UV*.37).r;
		float radius = length(UV+vec2(.039,.071))+.07*warp;
		float ring = sin(radius*132.+sin(radius*19.)*1.73);
		float width = fwidth(radius);
		float check = abs(dot(UV,vec2(.34,.94))+.063*(warp-.5));
		float cracks = 1.-smoothstep(.007,.028+width,check);
		albedo *= (.84+.42*warp)-.29*ring*(1.-smoothstep(.011,.059,width));
		albedo *= 1.-.72*cracks*smoothstep(.29,.83,radius);
		leaf = 0.;
	} else if (kind > 8.5) {
		silk = smoothstep(.336,.82,albedo.r)*.61;
	} else if (kind > 7.5) {
		// Grass has long parallel bundles on either side of the keel.
		// The separate broad leaves have a branching herringbone pattern.
		float grass = step(1.5,UV.x);
		float u = (UV.x-2.*grass)*2.-1.;
		float x = abs(u);
		float close = 1.-smoothstep(.068,.39,fwidth(UV.x));
		float rib = 1.-smoothstep(.021,.141,x);
		float edge = smoothstep(.79,.99,x)*close;
		float phase = mix(57.*UV.y-9.1*x,24.*u+UV.y*1.7,grass);
		float fiber = cos(phase)*(1.-smoothstep(1.2,3.8,fwidth(phase)));
		veins = rib*close;
		albedo *= 1.+veins*.336 + fiber*.137*close;
		albedo *= mix(vec3(1.),vec3(1.41,1.116,.74),edge*UV.y);
		n = normalize(n+up_view*((rib-.26)*.23+fiber*.072)*close);
		silk = smoothstep(.65,.97,UV.y)*.243+edge*.21;
		cuticle = close*(.15+.61*veins+.19*edge);
	} else if (kind > 6.5) {
		vec4 spray = texture(meadow_sprays,UV,-.78);
		float cut = mix(.463,.304,smoothstep(3.,25.,metres));
		if (spray.a < cut) discard;
		float tile = floor(UV.x*4.)+4.*floor(UV.y*2.);
		float pale = spray.b;
		leaf = smoothstep(.22,.69,spray.g);
		vec3 hue = vec3(.73+pale*.71,.96+pale*.09,1.14-pale*.483);
		if (tile < 1.5) {
			float dry = smoothstep(.387,.968,pale);
			hue *= vec3(1.+.66*dry,1.-.071*dry,1.-.33*dry);
			silk = smoothstep(.53,.87,spray.r)*(.136+dry*.49);
		} else if (tile == 6.) {
			silk = smoothstep(.48,.827,pale)*.712;
			hue = vec3(1.04,.93+pale*.179,1.11);
		} else if (tile == 4.) {
			hue *= mix(vec3(1.),vec3(1.77,.67,.714),smoothstep(.73,.97,pale));
		} else {
			float mottling = texture(foliage_noise,UV*vec2(4.1,2.1)).r;
			hue *= .83+.347*mottling;
			veins = smoothstep(.547,.82,spray.r)*leaf;
			silk = veins*.108;
		}
		albedo = mix(vec3(.096,.057,.029),albedo*hue,leaf) * (.297 + 1.43*spray.r);
		n = normalize(n+up_view*((spray.r-.45)*.43+.139));
	} else if (kind > 5.5) {
		// Thin margins catch the sun on the fluted succulent blades. The lighter
		// waxy bloom runs lengthwise between darker parallel vascular bundles.
		float x = abs(UV.x*2.-1.);
		float fleck = texture(foliage_noise,UV*vec2(.51,1.67)).r;
		float rib = texture(foliage_noise,UV*vec2(.89,.15)).r;
		float texture_rib = texture(foliage_noise,UV*vec2(1.71,.19)).r;
		float grain = smoothstep(.49,.69,texture_rib*.46+fleck*.54);
		albedo *= .41+.46*fleck+.44*rib+.24*grain;
		albedo += vec3(.011,.026,.031)*smoothstep(.14,.81,UV.y);
		albedo = mix(albedo,albedo*vec3(1.31,1.17,.82),smoothstep(.62,.95,rib));
		// Roll off the bright margin below a pixel in width.
		float edge = smoothstep(.87,.999,x+.06*fleck);
		edge *= 1.-.85*smoothstep(.048,.36,fwidth(UV.x));
		edge *= 1.-.66*smoothstep(5.,18.,metres);
		float barb = .42+.5*sin(UV.y*152.)*(1.-smoothstep(.07,.6,fwidth(UV.y)*4.));
		albedo = mix(albedo,vec3(.69,.49,.21),edge*(.49+.32*barb));
		albedo = mix(albedo,vec3(.38,.09,.028),smoothstep(.86,1.,UV.y+fleck*.048));
		leaf = .67;
	} else if (abs(kind-4.)<.25) {
		// Three UV islands address meadow rays, pollinator guides and
		// the folded tepals of a desert raceme. Preserve fine pale edges.
		vec2 local = vec2(UV.x-2.*floor(UV.x*.5),UV.y);
		float grain = texture(foliage_noise,local*vec2(.367,.529)).r;
		float x = abs(local.x*2.-1.);
		float close = (1.-smoothstep(.056,.274,fwidth(local.x))) * (1.-smoothstep(3.,7.,metres));
		float stripe = local.x*4.+.469*sin(local.y*3.1+x*.78)+grain*.297;
		if (UV.x>1.5 && UV.x<3.5) {
			float guide = 1.-smoothstep(.09,.28,length(vec2(x*.59,local.y-.21)));
			albedo = mix(albedo,vec3(.69,.492,.201),guide*.57*close);
			stripe *= 2.;
		} else if (UV.x>3.5) {
			albedo *= mix(vec3(.91,.67,.57),vec3(1.,.964,.891),local.y);
		}
		float rib = abs(fract(stripe)-.5);
		veins = (1.-smoothstep(.014,.093,rib))*close;
		float margin = smoothstep(.77,1.,x)*local.y*close;
		float tissue = .731+.37*grain-.242*veins+.162*margin;
		albedo *= mix(1.,tissue,close);
		float crease = (.68-x)*(.77-local.y*.29)-.14*veins+.14*(grain-.5);
		n = normalize(n+(n-up_view*.61)*crease*close);
		silk = margin*.44;
	} else if (abs(kind-2.0) < 0.25 || abs(kind-3.0) < 0.25 || abs(kind-5.0) < 0.25) {
		bool silhouette = kind > 2.5;
		vec4 spray = texture(sprays,UV,silhouette ? -1.01 : -.86);
		float cut = mix(0.49,0.365,smoothstep(5.0,51.0,metres));
		if (silhouette) cut = mix(0.45,0.269,smoothstep(520.,1620.,metres));
		if (spray.a < cut) discard;
		float tip = spray.b;
		leaf = smoothstep(.21,.67,spray.g);
		vec3 pale = vec3(.72+tip*.61,.86+tip*.29,1.07-tip*.31);
		albedo = mix(vec3(.104,.062,.032),albedo*pale,leaf) * (.46 + 1.31*spray.r);
		if (silhouette) {
			float crown = 1.0-fract(UV.y*2.);
			albedo *= mix(.224,.787,smoothstep(.11,.97,crown));
			albedo = mix(albedo,albedo.g*vec3(.66,.79,.64),.33);
		} else {
			// Sunlit new growth at the ends of the woody sprays.
			float tips = smoothstep(.47,.9,tip)*leaf;
			silk = tips*.132;
			cuticle = tips*.34;
			n = normalize(n+up_view*((spray.r-.45)*.46+.12));
		}
	}
	float wet = wetness * (1.-distant);
	albedo *= (1.0 - wet*.23)*(1.0-root*.17);
	float gray = dot(albedo,vec3(.30,.5,.20));
	ALBEDO = mix(albedo,vec3(gray),kind > 6.5 ? .204 : .157)*(1.-aerial.a);
	NORMAL = n;
	// Broad backlit edges and green bounce under the canopy. Both track local
	// daylight and lose energy after sunset.
	float open_sky = clamp(dot(n,up_view)*.41+.6,.27,1.);
	// The sun may be behind one branch and beside the next when the
	// eye is inside a crown. Use the actual view ray at short range.
	float incident = max(0.,dot(-VIEW,mat3(VIEW_MATRIX)*sun_direction));
	float transmission = pow(mix(incident,sky.y,distant),5.);
	float scatter = mix(.041+.043*root,.045+.101*open_sky+.081*transmission,leaf);
	vec3 fringe = silk*vec3(.89,.67,.32)*(.053+.288*transmission);
	EMISSION = aerial.rgb + (albedo*(.013+sky.x*(scatter+.034))+fringe*sky.x)*(1.-aerial.a);
	BACKLIGHT = vec3(.40,.37,.242)*leaf*(.71-.58*distant+.17*veins+.42*silk);
	ROUGHNESS = clamp(.94-.15*leaf-wet*.32-cuticle*.26,.272,.98);
	SPECULAR = .093 + wet*.21 + .144*cuticle;
}
