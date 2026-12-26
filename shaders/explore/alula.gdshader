shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// UV2.x belongs to CoastalGliderMesh. INSTANCE_CUSTOM is the individual
// bird's beat angle, muscle effort, bank in radians and wing tuck.
varying flat float part;
varying flat float quill;
varying vec3 view_normal;
varying vec3 dorsal;
varying vec3 rest_position;

vec2 turn(vec2 p, float angle) {
	float s = sin(angle);
	float c = cos(angle);
	return vec2(c*p.x-s*p.y,s*p.x+c*p.y);
}

vec3 span_axis(float flap, float sweep) {
	float reach = cos(flap);
	return vec3(reach*cos(sweep),sin(flap),reach*sin(sweep));
}

void vertex() {
	rest_position = VERTEX;
	part = UV2.x;
	quill = UV2.y;
	float phase = INSTANCE_CUSTOM.x;
	float drive = INSTANCE_CUSTOM.y;
	float bank = INSTANCE_CUSTOM.z;
	float rest = INSTANCE_CUSTOM.w;
	vec3 up = vec3(0.,1.,0.);

	if (part>8.5) {
		if (part<9.5) {
			float side = sign(VERTEX.x);
			float wingbeat = .39 + .87*sin(phase-.31*UV.x+.22*UV.y);
			VERTEX.xy = turn(VERTEX.xy,side*wingbeat);
			NORMAL.xy = turn(NORMAL.xy,side*wingbeat);
			quill = bank;
		}
	} else if ((part > .5 && part < 3.5) || part > 7.5) {
		float side = sign(VERTEX.x);
		float span = abs(VERTEX.x);
		float recovery = max(0.,cos(phase));
		float trim = side*bank;
		// The elbow follows the humerus. On the recovery stroke the wrist
		// draws back and the outboard feathers unload and lag behind it.
		vec4 pitch = vec4(.116,-.081,.027,.123);
		pitch += vec4(.047,-.033,-.108,-.19)*trim;
		pitch += drive*vec4(.71*sin(phase),.83*sin(phase-.31),
			.90*sin(phase-.59)-.26*recovery, .98*sin(phase-.85)-.33*recovery);
		pitch = mix(pitch,vec4(.08,-.09,.064,.03),rest);
		vec4 sweep = vec4(.003,-.014,.06,.12)*drive;
		sweep += vec4(.0,-.28,.47,.44)*drive*recovery;
		sweep = mix(sweep,vec4(1.37,-1.48,1.52,1.5),rest);
		vec3 arm = span_axis(pitch.x,sweep.x);
		vec3 forearm = span_axis(pitch.y,sweep.y);
		vec3 hand = span_axis(pitch.z,sweep.z);
		vec3 finger = span_axis(pitch.w,sweep.w);

		// Integrate each bone's direction over its span. This preserves bone
		// length at extreme angles, including when folded against the back.
		vec4 bone = max(vec4(0.),span-vec4(.063,.435,.813,1.178));
		vec3 axis = arm*(bone.x-bone.y)+forearm*(bone.y-bone.z)
			+ hand*(bone.z-bone.w)+finger*bone.w;
		vec3 tangent = mix(arm,forearm,smoothstep(.35,.52,span));
		tangent = mix(tangent,hand,smoothstep(.73,.89,span));
		tangent = normalize(mix(tangent,finger,smoothstep(1.03,1.29,span)));
		float torque = smoothstep(.08,1.54,span)*(.035+drive*.51*cos(phase-.42)-.11*trim);
		vec2 yz = turn(vec2(VERTEX.y-.062,VERTEX.z),torque);
		axis += vec3(.063,yz.x+.062,yz.y*(1.-rest*.56));
		if (part > 1.5 && part < 2.5) {
			float flex = sin(quill*1.14+phase*2.-UV.y*1.93);
			axis.y += UV.y*UV.y*(.009+.028*drive)*flex*(1.-rest);
		}
		vec2 nyz = turn(NORMAL.yz,torque);
		up = normalize(up-tangent*tangent.y);
		NORMAL = tangent*(NORMAL.x*side)+up*nyz.x+cross(tangent,up)*nyz.y;
		axis.x *= side;
		NORMAL.x *= side;
		up.x *= side;
		VERTEX = axis;
	} else if (part > 3.5 && part < 4.5) {
		// Fan the tail for turns and work it as a small pitch stabilizer.
		float rudder = .04+.08*drive*sin(phase-.8)-.09*abs(bank);
		float spread = 1.+(.68*abs(bank)+drive*.19-rest*.37)*UV.y;
		VERTEX.x *= spread;
		VERTEX.yz = turn(VERTEX.yz-vec2(.02,.24),rudder)+vec2(.02,.24);
		VERTEX.xy = turn(VERTEX.xy,-.42*bank*UV.y);
		NORMAL.yz = turn(NORMAL.yz,rudder);
		NORMAL.xy = turn(NORMAL.xy,-.42*bank*UV.y);
	} else {
		// Keep the gaze nearer the horizon than the banking breast.
		if (part>5.5 && part<6.5) {
			float blink = 1.-smoothstep(.10,.59,abs(phase-39.2));
			VERTEX.y = mix(VERTEX.y,.125,.92*blink);
		}
		float lock = -.68*bank*(1.-smoothstep(-.30,-.13,VERTEX.z));
		VERTEX.xy = turn(VERTEX.xy-vec2(0.,.115),lock)+vec2(0.,.115);
		NORMAL.xy = turn(NORMAL.xy,lock);
	}
	dorsal = MODELVIEW_NORMAL_MATRIX*up;
	view_normal = MODELVIEW_NORMAL_MATRIX*NORMAL;
}

float fluff(vec2 uv) {
	vec2 cell = floor(uv);
	vec2 blend = fract(uv);
	blend = blend*blend*(3.-2.*blend);
	vec4 value = vec4(.0,19.41,74.59,94.)+dot(cell,vec2(19.41,74.59));
	value = fract(sin(value)*3381.39)-.5;
	return mix(mix(value.x,value.y,blend.x),mix(value.z,value.w,blend.x),blend.y);
}

void fragment() {
	vec3 n = normalize(view_normal);
	NORMAL = dot(n,VIEW)>0. ? n : -n;
	vec3 coat = COLOR.rgb;
	bool wing = (part>.5 && part<4.5) || (part>7.5 && part<8.5);
	bool vane = (part>1.5 && part<4.5) || (part>7.5 && part<8.5);
	bool eye = part>5.5 && part<6.5;
	float close = 1.-smoothstep(8.,36.,length(VERTEX));
	float light_side = 1.-smoothstep(-.12,.10,dot(normalize(dorsal),VIEW));
	vec3 pale = vec3(.76,.725,.617);
	if (part>8.5 && part<9.5) {
		// Dark rays and a chain of cream spots mark the forewings.
		vec2 q = UV-vec2(.02,.54);
		float angle = atan(q.y,q.x);
		float radius = length(q);
		float rim = smoothstep(.57,.84,radius);
		float veins = smoothstep(.91,1.,cos(angle*23.+radius*1.6));
		vec3 tint = mix(vec3(.94,.35,.04),vec3(.057,.42,.71),step(.5,quill));
		coat = mix(tint,vec3(.019,.016,.028),max(rim,veins*.85));
		float spots = smoothstep(.88,.97,cos(angle*19.))*(1.-smoothstep(.022,.042,abs(radius-.812)));
		coat = mix(coat,vec3(.90,.77,.50),spots);
	} else if (wing) {
		// Pale inner linings and dark outer fingers stay legible in silhouette.
		float lining = part<1.5 ? 1.-smoothstep(.76,1.2,UV.x) : .45;
		if (part>1.5 && part<2.5) { lining = .36*(1.-smoothstep(.08,.51,UV.y)); }
		if (part>3.5 && part<4.5) { lining = .22; }
		coat = mix(coat,pale,light_side*lining*.87);
		if (part<1.5) {
			// Small overlapping wing coverts. Follow the airfoil chord.
			vec2 cells = UV*vec2(18.,4.7);
			float row = floor(cells.y);
			float shaft = abs(fract(cells.x+.43*row)-.5);
			float course = fract(cells.y+.81*shaft*shaft);
			float fade = 1.-smoothstep(.17,.55,fwidth(cells.x));
			float edges = smoothstep(.69,.94,course)-.44;
			float striation = sin(cells.y*52.-shaft*23.);
			float scallop = .13*edges-.14*shaft+.031*striation + .23*fluff(cells*vec2(4.5,2.1));
			coat *= 1.+fade*scallop*close;
		}
		if (vane) {
			float cross_section = abs(UV.x-.5)*2.;
			float v = UV.y+.032*cross_section+.011*sin(quill*2.7);
			float band = smoothstep(.615,.74,v)*(1.-smoothstep(.81,.89,v));
			if (part>2.5 && part<4.5) { coat = mix(coat,pale,band*.53); }
			if (part>1.5 && part<2.5) {
				float tip = smoothstep(.89,.97,v)*(1.-smoothstep(3.,7.,quill));
				coat = mix(coat,pale,tip*.85);
			}
			if (part>7.5) {
				coat = mix(coat,vec3(.31,.38,.38),smoothstep(.79,.99,v)*.74);
			}
			coat *= .87+.15*UV.x+.10*sin(quill*5.7);
			float shaft = 1.-smoothstep(.0,.072,cross_section);
			float barbs = sin((v-cross_section*.18)*185.);
			float fade = 1.-smoothstep(.012,.036,fwidth(v));
			float grain = fluff(vec2(v*91.-cross_section*18.,UV.x*5.+quill*.9));
			coat *= 1.+close*fade*(barbs*.043+shaft*.25+grain*.19);
		}
	} else if (part<.5) {
		// Closely layered contour feathers along the breast.
		vec2 p = UV*vec2(32.,28.);
		float grain = fluff(p*vec2(9.2,2.46));
		float undercoat = fluff(p*vec2(1.7,.83));
		float course = p.y+.22*sin(p.x*6.28+.67*sin(p.y*4.3))+.29*undercoat;
		// Dark pigment hugs the face instead of a separate raised ring.
		float z = rest_position.z;
		float y = rest_position.y;
		float w = smoothstep(-.51,-.42,z)*(1.-smoothstep(-.37,-.237,z));
		float stripe = abs(y-.126-(z+.414)*.164);
		float edge = .020*w+.0032*grain+.0030*undercoat;
		float cheek = (1.-smoothstep(edge,edge+.008,stripe))*w;
		coat = mix(coat,vec3(.009,.013,.021),cheek);
		float brow = abs(y-.154-(z+.414)*.105);
		coat = mix(coat,pale,w*.53*(1.-smoothstep(.003,.011,brow)));
		float visible_grain = close*(1.-smoothstep(.075,.35,fwidth(course)));
		coat *= 1.+(.039*cos(course*6.283)+grain*.29+undercoat*.185)*visible_grain;
	}
	ALBEDO = coat;
	ROUGHNESS = eye ? .24 : .75;
	SPECULAR = eye ? .62 : .18;
	BACKLIGHT = coat*(vane ? .28 : .088);
	RIM = wing ? .16 : .09;
	RIM_TINT = .49;
}
