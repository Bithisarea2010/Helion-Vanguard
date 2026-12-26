shader_type spatial;
render_mode cull_disabled, unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler3D field : filter_linear, repeat_enable;
uniform vec3 sun;
uniform float seconds;
uniform bool dry;
uniform float visibility;
varying float phase;
varying float strength;
varying vec3 unit_radius;

void vertex() {
	float theta = UV.x*TAU;
	float belt = COLOR.r;
	float hemi = COLOR.g;
	float t = seconds*.054;
	float warp = sin(theta*17.+t+belt*1.7)+.75*sin(theta*29.-t*1.35+hemi);
	float wave = sin(theta*53.+warp+2.*t)*.44;
	unit_radius = normalize(VERTEX);
	VERTEX += NORMAL*(warp*413.+wave*286.)*(1.-UV.y*.38);
	phase = belt*.73+hemi*.14;
	strength = (1.-smoothstep(-.26,.07,dot(unit_radius,sun)))*(1.-.47*belt);
}

void fragment() {
	if (strength*visibility<.002) {discard;}
	float altitude = UV.y;
	float t = seconds*.019;
	// Wrap at the meridian and keep the fine rays nearly field-aligned.
	vec3 uvw = vec3(unit_radius.xz*1.86,unit_radius.y*1.37+t+phase);
	vec4 mist = textureLod(field,uvw,0.);
	float bend = (mist.a-.5)*.032;
	vec2 cycle = vec2(cos(UV.x*TAU),sin(UV.x*TAU));
	vec4 ray = textureLod(field,vec3(cycle*5.49+vec2(bend),t*.70+phase+altitude*.017),0.);
	vec4 streak = textureLod(field,vec3(cycle*15.3+vec2(.042*ray.g),phase*1.4-t*.36+altitude*.036),0.);
	float line = smoothstep(.19,.85,ray.g*.48+streak.r*.52);
	float sector = smoothstep(.14,.83,mist.r*.61+mist.a*.39);
	float base = .048+.10*mist.r+.069*mist.b;
	float h = altitude-base;
	float edge = smoothstep(-.045,.028,h);
	float glow = exp(-max(h,0.)*(3.52+1.57*ray.a));
	float ribbon = edge*glow*(1.-smoothstep(.59,.98,altitude));
	float oxygen = edge*exp(-abs(h-.04)*14.);
	vec3 low = dry ? vec3(1.,.112,.054) : vec3(.022,1.,.46);
	vec3 high = dry ? vec3(.52,.11,.73) : vec3(.20,.33,1.);
	vec3 color = mix(low,high,smoothstep(.10,.51,altitude));
	color = mix(color,vec3(.75,.11,.58),smoothstep(.48,.91,altitude));
	color = color*ribbon+low*oxygen*.27;
	ALBEDO = color*(.085+.75*sector)*(.19+.8*line)*.84;
	ALPHA = strength*visibility;
}
