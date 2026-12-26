shader_type spatial;
render_mode cull_front, unshaded, blend_mix, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;
// Intersect a finite cloud shell, then integrate extinction and sunlight along
// camera rays. Low cover has clear breaks. Cloud bases flatten below the anvils.
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float cloud_time = 0.;
uniform sampler3D cloud_noise : filter_linear, repeat_enable;
uniform float coverage = 0.52;
uniform float radius = 60000.0;
uniform vec3 eye;
uniform vec3 sun_direction = vec3(-.55,.34,-.81);
uniform vec3 sunlight_color = vec3(1.0,.87,.71);
uniform int samples = 12;
uniform float arid = 0.0;
uniform float flash = 0.;
uniform float foreground = 0.;
const float LOW = 1520.;
const float HIGH = 2970.;

vec2 interval(vec3 ro, vec3 rd, float r) {
	float k=dot(ro,rd);
	float disc=k*k-dot(ro,ro)+r*r;
	if (disc<0.0) {return vec2(1.e7,-1.e7);}
	return -k+vec2(-1.,1.)*sqrt(disc);
}
float density(vec3 p,float h,vec3 drift,float detail) {
	if (h<=0. || h>=1. || coverage<=0.) {return 0.;}
	vec3 sample_p = normalize(p)*3.40+drift;
	vec4 base = textureLod(cloud_noise,sample_p,0.);
	float edge = .729 - coverage*.333;
	float shape = base.r + (base.g-.48)*.122 + (base.a-.5)*.084;
	float profile = smoothstep(0.,.115,h)*(1.-smoothstep(.54,1.,h));
	float condensate = shape-edge-.17*(1.-profile);
	float veil = .38*smoothstep(.86,1.,coverage)*(1.-smoothstep(.46,.79,h));
	if (condensate <= -.09) { return veil*profile; }
	vec4 wisps = textureLod(cloud_noise,p*.000385+drift*4.+vec3(base.a*.11,h*.073,0),0.);
	float band = (wisps.r-.5)*.168+(wisps.b-.5)*.112;
	if (detail>.09) {
		vec4 tufts = textureLod(cloud_noise,p*.00112+drift*11.+wisps.a*.09,0.);
		band += ((tufts.g-.5)*.08 + (tufts.a-.5)*.052) * detail;
	}
	return max(veil,smoothstep(-.063,.207,condensate+band))*profile;
}

void fragment() {
	vec3 rd = normalize((INV_VIEW_MATRIX * vec4(-VIEW,0.)).xyz);
	float eye_height = length(eye) - radius;
	vec2 outer = interval(eye,rd,radius+HIGH);
	vec2 inner = interval(eye,rd,radius+LOW);
	float entry = max(0.,outer.x);
	float exit_t = outer.y;
	if (eye_height < LOW) {entry=max(0.,inner.y);}
	else if (inner.x > entry) {exit_t=min(exit_t,inner.x);}
	float raw = texture(scene_depth,SCREEN_UV).r;
	vec4 vp=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	exit_t = min(exit_t, length(vp.xyz)/max(vp.w,1.e-7));
	if (entry >= exit_t || exit_t<0.0) {discard;}
	float distance_scale = smoothstep(13000.,80000.,entry);
	int count = max(5,int(mix(float(samples),6.,distance_scale)));
	float step_len = (exit_t-entry)/float(count);
	float jitter = fract(52.982 * fract(dot(FRAGCOORD.xy,vec2(.06711056,.00583715))));
	float t = entry + step_len * (.5+.13*(jitter-.5));
	vec3 drift = vec3(.00052,0.,.00023)*cloud_time;
	float direct = max(0.,dot(rd,sun_direction));
	float forward = pow(direct,38.)*.69 + pow(direct,6.)*.20;
	float aureole = pow(direct,136.)*1.83 + forward*.73;
	float probe_weight = 1.-smoothstep(.64,.94,distance_scale);
	float horizon = sqrt(2.*LOW/radius)*.38;
	float trans = 1.;
	vec3 radiance = vec3(0.);
	vec3 tint = mix(vec3(.88,.93,1.0),vec3(1.0,.76,.53),arid);
	for(int i=0; i<36; i++) {
		if (i>=count || trans<.018) {break;}
		vec3 p = eye + rd*t;
		float h = (length(p)-radius-LOW)/(HIGH-LOW);
		float rho = density(p,h,drift,1.-distance_scale);
		if (rho>.005) {
			float solar = dot(normalize(p),sun_direction);
			float day = smoothstep(-.18,.19,solar+horizon);
			// A smooth top-lit approximation meets the full dual sun trace
			// over the last few kilometres of the orbital view.
			float near_rho = rho*(1.-h);
			float shade = near_rho*.92;
			if (probe_weight > 0.) {
				vec3 q = p+sun_direction*354.;
				float qh = (length(q)-radius-LOW)/(HIGH-LOW);
				float first = density(q,qh,drift,0.);
				q += sun_direction*759.;
				qh = (length(q)-radius-LOW)/(HIGH-LOW);
				float second = density(q,qh,drift,0.);
				shade = mix(shade,first*.82+second*.46,probe_weight);
				near_rho = mix(near_rho,first,probe_weight);
			}
			// A fall in density towards the sun reveals raised folds.
			// A softer second bounce reaches the shaded cloud interior.
			float rim = smoothstep(-.08,.72,rho-near_rho);
			float vapor = 1.-smoothstep(.06,.48,rho);
			float visibility = exp(-shade*2.83);
			float incident = .26+.74*smoothstep(-.076,.47,solar);
			float diffuse = visibility*(.74+.48*rim)+.121*sqrt(visibility);
			diffuse *= incident*(1.-vapor*.26);
			vec3 ambient = mix(vec3(.051,.092,.159),vec3(.236,.312,.437),h)*(.32+.68*day);
			vec3 light = ambient*tint + sunlight_color*diffuse*(.97+forward)*(.58+h*.62);
			float fringe = (vapor*.67+rim*.36)*visibility*smoothstep(.02,.38,h);
			light += sunlight_color*(aureole+.18)*(fringe+forward*visibility*.31);
			light *= .025+.975*day;
			light += flash*.75;
			float a = 1.-exp(-rho*step_len*.0027);
			radiance += light*trans*a;
			trans *= 1.-a;
		}
		t+=step_len;
	}
	float opacity = 1.-trans;
	if (opacity < .003) {discard;}
	float haze = (1.-exp(-entry*.000077)) * (1.-smoothstep(2300.,9400.,eye_height));
	vec3 haze_color = mix(vec3(.45,.62,.86),vec3(.88,.43,.22),arid);
	haze_color *= .07+.93*smoothstep(-.18,.25,dot(normalize(eye),sun_direction));
	float front = smoothstep(.67,.995,coverage)*(1.-smoothstep(1340.,4220.,eye_height));
	vec3 body = mix(radiance/max(.001,opacity),haze_color,haze*.64);
	body *= mix(vec3(1.),vec3(.27,.34,.45),front);
	body += flash*.23;
	ALBEDO = body;
	ALPHA = opacity*(1.-foreground);

}
