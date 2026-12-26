shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Both animals have a hand-fitted UV atlas. COLOR holds baked local occlusion
// and pigment, UV2 the two independent flex weights for this species.
uniform sampler2D skin : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D grain : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D scales : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool moonveil;
uniform float time;
uniform float muscle;
uniform float lunar;
varying float side;
varying float dye;
varying float ventral;
varying vec3 local;

void vertex() {
	float a = UV2.x;
	float b = UV2.y;
	float z = VERTEX.z;
	float x = VERTEX.x;
	float phase = muscle;
	dye = 0.0;
	if (moonveil) {
		float psi = phase-1.11*a-1.53*z;
		float w = sin(psi);
		VERTEX.y += .358*a*w;
		VERTEX.x += .056*b*sin(.86*phase-4.12*b)-sign(x)*.061*a*w*w;
		// Inverse-transpose of the vertical wing shear, using the
		// spanwise gradient of the fin's weight near the joint.
		float bending = .358*(w-1.11*a*cos(psi))*smoothstep(.0,.30,a)*sign(x);
		float sweep = -.548*a*cos(psi);
		NORMAL = normalize(NORMAL-vec3(bending,0.,sweep)*NORMAL.y);
		TANGENT.y += bending*TANGENT.x+sweep*TANGENT.z;
		BINORMAL.y += bending*BINORMAL.x+sweep*BINORMAL.z;
	} else {
		phase = INSTANCE_CUSTOM.x+time*(13.5+INSTANCE_CUSTOM.y);
		dye = INSTANCE_CUSTOM.z-.5;
		float psi = phase-12.5*z;
		float w = sin(psi);
		VERTEX.x += .024*a*w;
		VERTEX.z -= .0031*a*w*w;
		VERTEX.y += .0035*b*sin(.847*phase+31.*z+11.*x);
		float sweep = -.30*a*cos(psi);
		NORMAL = normalize(NORMAL-vec3(0.,0.,sweep)*NORMAL.x);
		TANGENT.x += sweep*TANGENT.z;
		BINORMAL.x += sweep*BINORMAL.z;
	}
	TANGENT = normalize(TANGENT-NORMAL*dot(TANGENT,NORMAL));
	BINORMAL = normalize(BINORMAL-NORMAL*dot(BINORMAL,NORMAL));
	local = VERTEX;
	side = abs(NORMAL.x);
	ventral = max(0.,-NORMAL.y);
}

void fragment() {
	vec3 base = texture(skin,UV).rgb * COLOR.rgb;
	vec3 orm = texture(scales,UV).rgb;
	vec3 pigment = base * vec3(1.+dye*.39,1.-dye*.10,1.-dye*.29);
	vec3 ambient = vec3(.039,.145,.182) + vec3(.011,.096,.112)*ventral;
	float rim = pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),3.);
	vec3 iridescence = mix(vec3(.24,.73,.75),vec3(.11,.23,.68),
		.5+.5*cos(31.*dot(NORMAL,VIEW)+local.z*8.));
	vec3 cold = vec3(.18,.91,1.);
	float gleam = smoothstep(.16,.71,base.b);
	if (moonveil) {
		float pulse = .76+.24*cos(time*.84-local.z*3.1);
		EMISSION = pigment*ambient*.44+cold*gleam*(.086+lunar*.97)*pulse;
		ALBEDO = pigment+iridescence*rim*.031;
		SSS_STRENGTH = .055;
	} else {
		EMISSION = pigment*ambient*.76+cold*rim*side*.021;
		ALBEDO = pigment+iridescence*side*rim*.21;
		SSS_STRENGTH = .072;
	}
	METALLIC = clamp(orm.b,0.,.75);
	ROUGHNESS = clamp(orm.g,.135,.89);
	SPECULAR = .54;
	NORMAL_MAP = texture(grain,UV).rgb;
	NORMAL_MAP_DEPTH = .84;
}
