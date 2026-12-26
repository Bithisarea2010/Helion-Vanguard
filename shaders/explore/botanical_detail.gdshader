shader_type spatial;
render_mode cull_disabled, diffuse_burley;
#include "res://shaders/explore/plant_motion.gdshaderinc"

// The additional plant tier has real folded surfaces. No alpha tests,
// transparent sorting, or discard noise during close camera movement.
uniform sampler2D foliage_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_relief : filter_linear_mipmap, repeat_enable;
uniform float wind_strength = .4;
uniform float wetness = .0;
uniform vec3 planet_center = vec3(.0);
uniform vec3 sun_direction = vec3(-.55,.32,-.77);

varying flat vec3 up_view;
varying flat vec2 leaf_light;
varying flat float kind;
varying vec3 surface_normal;

void vertex() {
	kind = UV2.x;
	vec3 root = MODEL_MATRIX[3].xyz-planet_center;
	vec3 up = normalize(root);
	up_view = mat3(VIEW_MATRIX)*up;
	float sunlight = smoothstep(-.15,.27,dot(up,sun_direction));
	leaf_light = vec2(sunlight,float(INSTANCE_CUSTOM.a>1.5));
	vec3 tint = INSTANCE_CUSTOM.rgb;
	float variant = fract(dot(tint,vec3(3.263,7.23,1.441)));
	bool timber = abs(kind-1.)<.25 || abs(kind-11.)<.25 || abs(kind-15.)<.25;
	bool ground = INSTANCE_CUSTOM.a < .5;
	// Use the main eye in every pass. A complete organ and its shadow
	// disappear inside their exact common attachment at the same time.
	float metres = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz,MODEL_MATRIX[3].xyz);
	float fade = 1.-smoothstep(UV2.y*(.623+.11*variant),UV2.y,metres);
	VERTEX = mix(CUSTOM0.xyz,VERTEX,fade);
	float flex = mix(CUSTOM0.w,COLOR.a,fade);
	if (kind >= 11.5 && kind < 14.5 && flex > .0 && wind_strength > .0) {
		// A second, faster movement at the tip leaves each petiole rooted.
		float phase = dot(root,vec3(.13,-.08,.32))+dot(CUSTOM0.xyz,vec3(6.,4.,5.));
		float arc = sin(TIME*6.37+phase)+.43*sin(TIME*10.61-phase*.65);
		float tip = UV.y*UV.y*arc*min(wind_strength,1.45)*fade;
		VERTEX += NORMAL*tip*min(.0056,length(VERTEX-CUSTOM0.xyz)*.045);
		NORMAL = normalize(NORMAL+(VERTEX-CUSTOM0.xyz)*tip*.314);
	}
	plant_motion(VERTEX,NORMAL,flex,ground,timber,variant,root,up,
		mat3(MODEL_MATRIX),wind_strength,TIME);
	if (timber || (INSTANCE_CUSTOM.a<.0 && abs(kind-13.)>.25)) tint = vec3(1.);
	COLOR.rgb *= tint*(timber ? vec3(.947) : vec3(.82,.804,.794));
	surface_normal = MODELVIEW_NORMAL_MATRIX*NORMAL;
}

void fragment() {
	vec3 n = normalize(surface_normal);
	vec3 c = COLOR.rgb;
	float leaf = 1.;
	float wax = .12;
	float glow = .0;
	float x = abs(UV.x*2.-1.);
	if (abs(kind-12.)<.25 || abs(kind-13.)<.25) {
		bool petal = kind>12.5;
		// The midrib curves towards the tip. Lateral veins emerge in pairs
		// and finally branch into a fine network near the cuticle.
		float cell = texture(foliage_noise,UV*vec2(.22,.38)).r;
		float grain = texture(foliage_noise,UV*vec2(1.11,1.81)).r;
		float detail = 1.-smoothstep(.078,.391,fwidth(UV.x));
		float midrib = 1.-smoothstep(.011,.072,x);
		float tilt = UV.y-.23*x-.043*x*x+.016*(cell-.5);
		float phase = petal ? UV.x*7.+.38*sin(2.4*UV.y) : tilt*7.9;
		float ridge = abs(fract(phase)-.5);
		float fan = (1.-smoothstep(.004,.054,ridge))*(1.-x*x);
		fan *= 1.-smoothstep(.09,.42,fwidth(phase));
		float cells = abs(fract(tilt*24.+(x-.5)*8.+cell*.34)-.5);
		float network = 1.-smoothstep(.013,.083,cells);
		network *= 1.-smoothstep(.02,.12,fwidth(tilt));
		float veins = (midrib*.42+fan*.32+network*.131)*detail;
		float margin = smoothstep(.83,1.,x)*detail;
		c *= (.781+.24*cell+.201*grain)*(1.+veins+.18*margin);
		c *= petal ? vec3(1.,.989,.938) : mix(vec3(.871,1.,1.04),vec3(1.33,1.07,.72),UV.y*.56);
		n = normalize(n+up_view*((grain-.32)*.27+veins*.21));
		float film = smoothstep(.53,.71,cell*.59+grain*.41)*detail;
		wax = (petal ? .15 : .41+.17*grain)+film*(.097+.19*wetness);
		glow = veins*.11+margin*.08;
	} else if (abs(kind-14.)<.25 || abs(kind-6.)<.25) {
		float stripe = texture(foliage_noise,vec2(UV.x*.21,UV.y*.036)).r;
		float edge = smoothstep(.77,1.,x);
		c *= .77+.176*edge+.41*stripe;
		c *= mix(vec3(.873,.91,.89),vec3(1.144,1.084,.923),UV.y);
		n = normalize(n+up_view*.184);
		wax = .58;
		glow = .035*edge;
	} else if (abs(kind-1.)<.25) {
		vec2 uv = UV*vec2(1.,.36);
		float grain = texture(foliage_noise,uv*vec2(4.,3.2)).r;
		vec3 bark = texture(bark_relief,uv,-.74).rgb;
		float grain_height = mix(bark.r,bark.g,leaf_light.y);
		float ridge = smoothstep(.16,.79,grain_height);
		c *= (.66+1.23*ridge)*(.91+.386*grain);
		float lichen = smoothstep(.49,.69,bark.b);
		c = mix(c,vec3(.204,.216,.127)*(.57+ridge),lichen*.537);
		c = mix(c,vec3(.076,.124,.048)*(.46+ridge),.391*(1.-smoothstep(.043,.51,UV.y)));
		leaf = .0;
		glow = .047;
	} else if (abs(kind-15.)<.25 || abs(kind-11.)<.25) {
		float scales = texture(foliage_noise,UV*vec2(.46,.22)).r;
		c *= .698+.667*scales;
		leaf = .0;
	} else if (abs(kind-16.)<.25) {
		// Gills lie underneath the cap. A brighter rim catches the light.
		float gills = .5+.5*cos(UV.x*188.496);
		float edge = 1.-smoothstep(.0,.072,abs(UV.y-.41));
		c *= .884+.28*edge+.279*gills*(1.-smoothstep(.24,.45,UV.y));
		leaf = .29;
		wax = .413;
	} else if (abs(kind-17.)<.25) {
		glow = .084;
		wax = .09;
	} else if (abs(kind-18.)<.25) {
		leaf = .48;
		wax = .91;
		n = normalize(n+up_view*.126);
	}
	c *= 1.-wetness*.18;
	float luma = dot(c,vec3(.30,.5,.20));
	ALBEDO = mix(c,vec3(luma),.159);
	NORMAL = n;
	float diffuse = clamp(dot(n,up_view)*.41+.6,.27,1.);
	float through = max(0.,dot(-VIEW,mat3(VIEW_MATRIX)*sun_direction));
	float scatter = mix(.052,.073+.105*diffuse+.083*pow(through,5.),leaf);
	EMISSION = c*(.012+leaf_light.x*(scatter+glow));
	BACKLIGHT = vec3(.31,.294,.206)*leaf*(1.+wax*.16);
	ROUGHNESS = clamp(.919-.414*wax-.257*wetness,.272,.98);
	SPECULAR = .093+.159*wax+.181*wetness;
}
