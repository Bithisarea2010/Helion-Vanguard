shader_type spatial;
render_mode cull_disabled, unshaded, blend_mix, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;
uniform vec3 phase;
uniform vec3 fall;
uniform float illumination;
uniform float amount;
uniform int kind;
varying float alpha;
varying float seed;

void vertex() {
	seed = INSTANCE_CUSTOM.w;
	vec3 cell = INSTANCE_CUSTOM.xyz*24. + phase;
	float time = TIME*(.85+seed*.4)+seed*62.;
	float sway = kind == 0 ? .08 : (kind == 1 ? .46 : .84);
	cell += vec3(cos(time),sin(time*1.7),sin(time))*sway;
	vec3 p = mod(cell,24.)-12.;
	vec3 centre = (MODELVIEW_MATRIX*vec4(p,1.)).xyz;
	vec3 flow = (MODELVIEW_MATRIX*vec4(fall,0.)).xyz;
	vec3 dir = normalize(-centre+vec3(0.,0.,.0001));
	vec3 projected = flow - dot(dir,flow)*dir;
	vec3 axis = normalize(projected+vec3(.0001,.0001,0.));
	vec3 across = normalize(cross(dir,axis));
	float dist = length(p);
	float width = (kind==0 ? .013 : (kind==1 ? .036 : .031))*(.44+seed*.79);
	float size = width + min(1.43,length(projected)*(kind==0 ? .013 : (kind==1 ? .002 : .0047)));
	float diameter = width + .0007*dist;
	VERTEX = centre+across*diameter*VERTEX.x+axis*size*VERTEX.y;
	alpha = smoothstep(.5,1.9,dist)*(1.-smoothstep(8.9,12.,dist))*smoothstep(seed-.18,seed+.06,amount);
}

void fragment() {
	vec2 p = (UV-.5)*2.;
	float body = max(0.,1.-dot(p,p));
	float a = alpha * body * (kind==0 ? .42 : (kind==1 ? .79 : .19));
	if (a<.002) {discard;}
	vec3 tint = kind==2 ? vec3(.90,.55,.29) : (kind==0 ? vec3(.62,.77,1.) : vec3(.85,.94,1.));
	ALBEDO = tint * illumination * (.77+seed*.76);
	ALPHA = a;
}
