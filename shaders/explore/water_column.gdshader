shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform vec4 breathe[3];
uniform vec3 phase;
uniform float water;
uniform float light;
uniform float elapsed;
uniform bool flash;
varying float seed;
varying float intensity;
varying float visibility;
varying flat int gas;

void vertex() {
	seed = INSTANCE_CUSTOM.w;
	vec3 cell = INSTANCE_CUSTOM.xyz;
	float t = elapsed*(.43+.64*seed)+seed*62.;
	float size;
	vec3 p;
	gas = int(INSTANCE_ID<132);
	if (gas==1) {
		vec4 source = breathe[INSTANCE_ID/44];
		float age = max(0.,source.w-cell.x*.58);
		float rate = .36+seed*.78;
		vec3 release = (cell-.5)*vec3(.11,.06,.09);
		float swirl = seed*27.+age*(4.+cell.z*3.1);
		release.xz += vec2(cos(swirl),sin(swirl))*(.114+.13*cell.z)*min(age,.62);
		release.y += rate*age+.13*(1.-exp(-age*4.));
		p = source.xyz+release + vec3(cell.y-.5,0.,cell.z-.5)*.51*age;
		size = (.009+seed*seed*.045)*(1.+age*.055);
		visibility = smoothstep(.001,.08,age)*(1.-smoothstep(4.5,6.42,age));
	} else {
		vec3 sway = vec3(cos(t),sin(t*1.7),sin(t))*(.084+seed*.25);
		p = mod(cell*14.+phase+sway,14.)-7.;
		size = (.0026+.0136*pow(seed,4.))+.00041*length(p);
		visibility = .047+seed*seed*.191;
	}
	vec3 centre = (MODELVIEW_MATRIX*vec4(p,1.)).xyz;
	vec2 axis = VERTEX.xy;
	if (gas==1) {
		axis.y *= .87+.117*sin(elapsed*19.+seed*18.);
		axis.x += axis.y*.167*cos(t);
	}
	VERTEX = centre+vec3(axis*size,0.);
	float distance_to_eye = length(p);
	float sun = light*exp(-.086*max(.0,water-p.y));
	float cone = smoothstep(.799,.99,-normalize(centre).z);
	float beam = flash ? cone*(1.-smoothstep(.0,6.,distance_to_eye)) : 0.;
	intensity = .048+sun+beam*1.24;
	visibility *= smoothstep(.14,.41,distance_to_eye)*(1.-smoothstep(4.7,7.,distance_to_eye));
	visibility *= smoothstep(.01,.13,water-p.y);
}

void fragment() {
	vec2 disk = (UV-.5)*2.;
	float q = dot(disk,disk);
	if (q>=1. || visibility<.002) discard;
	if (gas==1) {
		float rim = smoothstep(.43,.88,q);
		float highlight = pow(max(0.,1.-length(disk-vec2(-.37,-.43))),8.);
		float lens = pow(max(0.,1.-length(disk-vec2(.18,.62))),5.);
		ALBEDO = vec3(.38,.724,.78)*intensity*(.087+rim*.88+lens*1.2)+vec3(3.9)*highlight;
		ALPHA = (.21+.43*rim+highlight*.46+lens*.22)*visibility;
	} else {
		vec3 plankton = mix(vec3(.39,.91,.89),vec3(.93,.88,.59),seed);
		ALBEDO = plankton*intensity;
		ALPHA = visibility*(1.-q);
	}
}
