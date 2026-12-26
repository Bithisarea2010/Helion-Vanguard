shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, blend_mix, fog_disabled;
uniform sampler2D opaque_scene : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler3D noise_field : filter_linear, repeat_enable;
uniform mat3 aim;
uniform bool helmet;
uniform float water;
uniform float heat;
uniform vec3 entry_axis;
uniform float day;
uniform float airflow;
uniform float seconds;
uniform float motion;
uniform vec2 slip;

void vertex() {
	POSITION = vec4(VERTEX.xy,1.,1.);
}

vec3 hash3(vec2 p) {
	vec3 v = fract(p.xyx*vec3(.1031,.11369,.13787));
	v += dot(v,v.yzx+19.19);
	return fract((v.xxy+v.yzz)*v.zyx);
}

// Spherical cap normals, with a thin receding film left behind a sliding drop.
vec3 beading(vec2 uv, float count, float rolling, float when) {
	vec2 p = uv*count;
	vec2 id = floor(p);
	vec3 random = hash3(id);
	float age = fract(when*(.33+.36*random.x)+random.z*5.);
	float life = smoothstep(.0,.09,age)*(1.-smoothstep(.72,1.,age));
	vec2 q = fract(p)-.5-(random.xy-.5)*(.66-.48*rolling);
	vec2 path = mix(slip,normalize(uv+vec2(.0001)),airflow);
	float drop = smoothstep(.1,.94,age);
	vec2 offset = path*(drop-.5)*.51*rolling;
	offset.x += sin(age*8.+random.z*16.)*.038*rolling;
	q -= offset;
	float size = mix(.027,.135,random.y*random.y)*(.71+.46*rolling);
	vec2 normal = q/vec2(size,size*(1.+rolling*.58));
	float r = length(normal);
	float body = (1.-smoothstep(.82,1.,r));
	float trail = 0.;
	if (rolling>.01) {
		vec2 along = normalize(path+vec2(.0001));
		float d = -dot(q,along);
		float w = abs(dot(q,vec2(-along.y,along.x)));
		trail = (1.-smoothstep(.014,.032,w))*smoothstep(.05,.13,d)*(1.-smoothstep(.12,.4*drop+.13,d));
	}
	float chance = smoothstep(random.z-.15,random.z+.03,water);
	return vec3(normal*body,(body+.28*trail)*life*chance);
}

void fragment() {
	float depth = textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 v = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
	float dist = length(v.xyz)/max(v.w,.0000001);
	// The panel, canopy seal and all three flight instruments are inside the glass.
	if (!helmet && dist<2.1) {discard;}
	vec3 ray = normalize(aim*v.xyz);
	vec2 xy = ray.xy/vec2(.97,-.97);
	float t = seconds*motion;
	vec3 rgb = vec3(0.);
	float alpha = 0.;
	if (water>.012) {
		float scale = helmet ? .82 : 1.;
		vec3 beads = beading(xy*scale,48.,0.,t*.38);
		vec3 drops = beading(xy*scale+.085,19.,1.,t*(.86+airflow*1.6));
		vec3 mixed = drops.z>beads.z ? drops : beads;
		if (mixed.z>.001) {
			vec2 n = mixed.xy;
			vec3 background = min(textureLod(opaque_scene,SCREEN_UV-n*.008,0.).rgb,vec3(1.7));
			float highlight = exp(-dot(n-vec2(-.3,-.48),n-vec2(-.3,-.48))*19.);
			float rim = smoothstep(.48,.91,length(n));
			vec3 reflection = vec3(.51,.68,.92)*(.08+day)*(.36+.6*rim+highlight*2.9+.36*n.y);
			rgb = background*.69+reflection;
			alpha = (.53+.18*rim)*mixed.z*min(1.,water*3.);
		}
	}
	if (heat>.005) {
		// Coordinates in the windward half of the vehicle. Keep the hottest
		// flow pinned to the lip of the canopy as the pilot looks around.
		vec3 axis = normalize(mix(vec3(0.,0.,-1.),entry_axis,.29));
		vec3 across = normalize(cross(axis,vec3(0.,1.,0.)));
		vec3 up = cross(across,axis);
		vec2 q = vec2(dot(ray,across),dot(ray,up))*vec2(1.11,1.56);
		float radial = length(q);
		float side = 1.-smoothstep(-.35,.49,ray.z);
		if (radial>.27 && side>.001) {
			vec2 n = q/max(radial,.001);
			vec2 tangent = vec2(-n.y,n.x);
			// Advected co-moving eddies around the bow shock. Curl the
			// particle paths before sampling the narrow, hotter shear band.
			float f = radial-t*.73;
			vec4 billow = textureLod(noise_field,vec3(n*.18+q*.17,f*.62),0.);
			float distortion = (billow.a-.5)*.24+(billow.r-.5)*.16;
			float sweep = radial+distortion+.058*n.y;
			vec2 coordinates = n*(.37+.08*radial)+tangent*distortion*.56;
			vec3 uvw = vec3(coordinates,(f+distortion*.23)*.75);
			vec4 vapor = textureLod(noise_field,uvw,0.);
			vec3 wisp = vec3(coordinates*2.85,(f+distortion*.21)*1.3)+vapor.bra*.082;
			vec4 stream = textureLod(noise_field,wisp,0.);
			vec4 thread = textureLod(noise_field,wisp*vec3(2.37,2.37,1.6)+stream.gbr*.082,0.);
			float tongue = .37*billow.a+.22*vapor.r+.21*stream.g+.20*thread.a;
			float margin = smoothstep(.44,.94,sweep+(.5-tongue)*.21);
			float density = smoothstep(.24,.76,tongue+.14*margin)*margin;
			float edge = (sweep-(.741+(vapor.g-.5)*.135))/.044;
			float cell = exp(-edge*edge)*smoothstep(.31,.67,stream.a);
			float blue = exp(-pow(abs((sweep-.604)*10.),2.))*smoothstep(.34,.67,vapor.a);
			vec3 gas = mix(vec3(1.55,.032,.011),vec3(4.5,1.12,.22),density);
			gas = mix(gas,vec3(5.14,3.04,1.68),cell*.79);
			gas += vec3(.18,.32,1.76)*blue;
			float a = heat*side*(density*.79+cell*.27+blue*.14);
			rgb = mix(rgb,gas,min(1.,a*12.));
			alpha = max(alpha,min(.82,a));
		}
	}
	if (alpha<.003) {discard;}
	ALBEDO = rgb;
	ALPHA = alpha;
}
