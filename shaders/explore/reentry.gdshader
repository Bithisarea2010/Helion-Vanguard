shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler3D turbulence : filter_linear, repeat_enable;
uniform vec3 wake = vec3(0.,0.,1.);
uniform float heat = 0.0;
uniform float span = 15.;
uniform float vapour = 0.;
varying vec3 stream_p;

void vertex() {
	float t = UV.y;
	float along = t * t;
	vec3 radial = NORMAL;
	float wave = sin(TIME*9.4-16.*t+radial.x*8.);
	float flutter = textureLod(turbulence,radial*.27+vec3(t*.23,TIME*-.42,0.),0.).a-.5;
	float spread = (.125*wave+flutter*.92) * t;
	VERTEX += wake * (along*span*(.11+.42*heat) + t*.35*flutter) + radial*spread;
	stream_p = radial;
}

void fragment() {
	float t = UV.y;
	vec3 rd = normalize(stream_p);
	float m = t*t;
	float span_pos = UV.x * 6.2831853;
	vec3 field = vec3(cos(span_pos)*.39,sin(span_pos)*.39,m*.26-TIME*.44);
	vec4 plume = texture(turbulence,field+rd*.016);
	vec4 filament = texture(turbulence,field*vec3(3.9,3.9,1.31) + plume.a*.053);
	float intensity = plume.r*.58+filament.a*.42;
	float ribbon = smoothstep(.40,.81,intensity);
	float heat_band = exp2(-pow(abs(t-.245-.065*(intensity-.5))*15.,2.));
	float edge = smoothstep(.0,.159,t) * (1.-smoothstep(.21,.6,t));
	float flame = smoothstep(.14,.28,t) * (1.-smoothstep(.32,.43+intensity*.78,t));
	float grazing = 1.-abs(dot(normalize(NORMAL),VIEW));
	vec3 ember = mix(vec3(2.2,.105,.017),vec3(3.3,.42,.028),t);
	vec3 ion = mix(ember,vec3(3.9,1.08,.22),clamp(heat_band*.71+.31*heat,0.,1.));
	vec3 core = ion * (edge*(.19+.58*plume.r)+heat_band*.62);
	vec3 tongues = mix(vec3(1.7,.083,.012),vec3(.32,.08,.23),smoothstep(.31,.91,t))*ribbon;
	float sheen = (.26+.47*grazing);
	vec3 radiance = (core+flame*tongues*(1.1+ribbon)) * sheen * heat;
	vec3 mist = vec3(.50,.75,.93)*vapour*edge*(intensity*.75+.10);
	ALBEDO = radiance + mist;
	ALPHA = clamp((.14+.53*intensity)*max(heat,vapour),0.,1.);
}
