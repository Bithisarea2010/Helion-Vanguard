// The canopy and its close-up branches must bend about the same point in
// every shadow cascade. Root is relative to the planet, never the moving eye.
void plant_motion(inout vec3 point, inout vec3 normal, float flexibility,
		bool ground, bool timber, float variant, vec3 root, vec3 up,
		mat3 basis, float strength, float seconds) {
	if (!ground) {
		// The foot of a tree stays aligned with its collision cylinder.
		float crown = clamp(point.y*.082,0.,1.15);
		float sweep = (.25+variant*.98)*crown*crown;
		point.xz += vec2(.63-variant,.88*variant-.65)*sweep;
		flexibility = flexibility*(.35+min(.94,crown))+crown*crown*.49;
	}
	if (flexibility > 0. && strength > 0.) {
		vec3 wind = vec3(.76,.10,.33);
		wind -= up*dot(up,wind);
		vec3 scale_sq = vec3(dot(basis[0],basis[0]),dot(basis[1],basis[1]),dot(basis[2],basis[2]));
		vec3 local = transpose(basis)*wind/max(scale_sq,vec3(.12));
		float phase = dot(root,vec3(.28,-.09,.15));
		float gust = .35+.48*sin(phase-seconds*1.74)+.26*sin(.41*phase+seconds*3.1);
		float flutter = sin(dot(point,vec3(2.4,3.8,1.7))+seconds*5.2);
		float bend = (gust+flutter*(ground ? .18 : .08))*flexibility*min(2.4,strength);
		point += local*bend*(ground ? .37 : .31);
		if (!timber) normal = normalize(normal+local*bend*.26);
	}
}
