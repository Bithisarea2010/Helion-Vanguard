// Radial optical depth shared by the planet and the visible ring.
// Fade each ripple at the pixel scale and conserve the mean column density.
float ring_wave(float u, float w, float omega, float phase) {
	return sin(omega*u+phase)*(1.-smoothstep(1.3,4.7,omega*w));
}
float ring_gap(float u, float w, float center, float edge) {
	float half_width = edge*.31+w*.53;
	float clear = smoothstep(edge-half_width,edge+half_width,abs(u-center));
	// A gap narrower than the pixel only removes its own area.
	return mix(1.,clear,min(1.,2.*edge/max(w,.00001)));
}
float ring_depth(float u, float w) {
	if (u<=0. || u>=1.) {return 0.;}
	float radius = u;
	float wide = .44+.17*ring_wave(radius,w,22.,.74)+.106*ring_wave(radius,w,39.,3.151);
	float narrow = .163*ring_wave(radius,w,91.,1.7)+.154*ring_wave(radius,w,240.,.0);
	float debris = ring_wave(radius+.004*sin(46.*radius),w,722.,1.94)*.097;
	debris += .052*ring_wave(radius,w,1691.,3.24)+.041*ring_wave(radius,w,2683.,.64);
	float annulus = smoothstep(.0,.053,radius)*(1.-smoothstep(.921,1.,radius));
	annulus *= ring_gap(radius,w,.622,.032)*ring_gap(radius,w,.796,.015);
	annulus *= ring_gap(radius,w,.45,.008)*ring_gap(radius,w,.264,.006);
	annulus *= ring_gap(radius,w,.881,.005);
	// A trailing density wave tightens away from the main division. The
	// same wavelength filter is used on the disc's projected shadow.
	float gap = abs(radius-.622);
	float phase_span = (231.+4020.*gap)*w;
	float wake = sin(gap*(231.+2010.*gap)+.91);
	wake *= (1.-smoothstep(1.3,4.7,phase_span))*(1.-smoothstep(.046,.235,gap));
	float ice = .25*smoothstep(.35,.38,radius)*(1.-smoothstep(.565,.62,radius));
	float crest = .36*exp(-abs(.675-radius)*149.)+.26*exp(-abs(.578-radius)*183.);
	return annulus*clamp(wide+narrow+debris+ice+crest+.127*wake,.01,1.32);
}
