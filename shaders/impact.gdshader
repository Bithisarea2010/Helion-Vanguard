shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// A small deposit of liquefied hull alloy or fractured rock. All marks in a
// class share one material. Only temperature and the fault pattern vary.
uniform float stone : hint_range(0.,1.) = 0.0;
instance uniform float heat : hint_range(0.,1.) = 1.0;
instance uniform float pattern = 0.0;

float hash21(vec2 p) {
	vec3 v = fract(vec3(p.xyx)*vec3(.1031, .11369, .13787));
	v += dot(v, v.yzx + 19.19);
	return fract((v.x+v.y)*v.z);
}
float noise2(vec2 p) {
	vec2 i=floor(p);
	vec2 u=fract(p);
	u=u*u*(3.0-2.0*u);
	return mix(mix(hash21(i), hash21(i+vec2(1.,0.)),u.x),
		mix(hash21(i+vec2(0.,1.)),hash21(i+1.),u.x),u.y);
}
void fragment() {
	vec2 p = (UV-.5)*2.;
	float rad = length(p);
	vec2 v = p / max(.002,rad);
	float fault = noise2(v*12.+pattern);
	float grit = noise2(p*27.+pattern);
	float r = rad*(.975+.22*fault)+.12*noise2(p*6.+pattern)+.044*grit;
	float aa = max(.013, fwidth(r));
	float rim = 1.-smoothstep(.015,.052+aa,abs(r-.4));
	float pits = smoothstep(.55,.95,grit);
	float fissure = (1.-smoothstep(.008,.025+aa,abs(noise2(v*6.+.75*grit+pattern)-.5)))*
		(1.-smoothstep(.41,.72,r));
	float slag = clamp(.18+.82*grit+.29*pits,0.,1.);
	float cracks = (.18 + .82*slag)*rim + .60*fissure;
	vec3 carbon = mix(vec3(.006,.006,.007),vec3(.037,.022,.013),stone);
	vec3 soot = carbon * (.65 + grit) + mix(vec3(.115,.087,.063),vec3(.07,.054,.041),stone)*cracks;
	vec3 core = mix(vec3(1.,.049,.002),vec3(1.,.49,.117),heat*heat);
	float molten = (1.-smoothstep(.08,.51,r))*(.31+pits)+cracks*1.3;
	ALBEDO = soot + core*molten*heat*mix(3.8,1.3,stone);
	ALPHA = (1.-smoothstep(.47,.99,r)) * (1.-smoothstep(.88,.996,rad)) * .97;
}
