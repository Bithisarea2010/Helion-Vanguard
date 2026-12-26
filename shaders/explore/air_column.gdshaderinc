// Spectral attenuation shared by the sky and the discs of the other worlds.
uniform vec3 sun_direction = vec3(-0.4,0.65,-0.5);
uniform vec3 up_direction = vec3(0,1,0);
uniform float altitude = 14000.0;
uniform float planet_radius = 60000.0;
uniform float atmosphere_height = 9000.0;
uniform float overcast = 0.0;
uniform float arid = 0.0;
uniform vec3 sunlight_color = vec3(1.,0.88,0.72);
uniform sampler3D cloud_noise : filter_linear, repeat_enable;
uniform float cloud_time = 0.;
uniform bool fine_ice = false;

// Wind-sheared ice crystals (mineral dust on Vesper) above the cumulus.
// Intersect a planet-fixed shell so the tufts track the cloud deck in
// flight, including across silhouettes composited by the aerial pass.
float high_veil(vec3 p) {
	vec2 jet = vec2(dot(p.xz,vec2(.914,.406)),dot(p.xz,vec2(-.406,.914)));
	jet.x += cloud_time*15.3;
	vec3 chart = vec3(jet.x,p.y,jet.y)*vec3(.000046,.000081,.000122);
	vec4 curl = textureLod(cloud_noise,chart,0.);
	float plume = smoothstep(.47,.75,curl.r*.67+curl.g*.33);
	float filament = curl.a;
	if (fine_ice) {
		vec3 rake = chart*vec3(3.1,4.7,7.3) + vec3(curl.a,curl.g,curl.r)*vec3(.096,.028,.058);
		vec4 threads = textureLod(cloud_noise,rake,0.);
		filament = threads.a*.56+threads.g*.24+filament*.20;
	}
	return plume*(.24+.76*smoothstep(.33,.69,filament));
}

vec4 air_column(vec3 ray) {
	vec3 up = normalize(up_direction);
	vec3 sun = normalize(sun_direction);
	float mu = dot(ray,sun);
	float height = dot(ray,up);
	float elev = dot(sun,up);
	float air = float(atmosphere_height>0.) * exp(-max(altitude,0.) / max(1.,atmosphere_height*.226));
	float day = smoothstep(-.16,.19,elev);
	float dusk = exp2(-abs(elev)*7.0);
	float horizon = 1.0-smoothstep(-.04,.59,height);
	if (air > .001) {
		// Chapman-like grazing path length, bounded by the spherical horizon.
		float r = planet_radius+max(0.,altitude);
		float scale_height = max(1.,atmosphere_height*.17);
		float path = 1.0 / (max(height,0.) + sqrt(height*height + 1.84*scale_height/r));
		float m = 2.0 * path * air;
		vec3 coeff = mix(vec3(.105,.227,.490),vec3(.355,.179,.106),arid);
		vec3 extinction = exp(-m*(coeff+vec3(.046,.051,.056)));
		vec3 rayleigh = (1.0-extinction) * (.63+.53*mu*mu);
		float g = .79;
		float mie = (1.-g*g) / pow(max(.001,1.+g*g-2.*g*mu),1.5);
		float direct = max(0.0,mu);
		vec3 haze = mix(vec3(.53,.69,.88),vec3(.91,.48,.27),arid);
		haze = mix(haze,vec3(1.0,.325,.125),dusk*.82);
		vec3 scat = rayleigh * mix(vec3(.26,.65,1.36),vec3(1.3,.52,.33),arid);
		// A cool anti-solar shadow under the rose-coloured twilight arch.
		float opposite = smoothstep(.0,.89,-mu)*dusk;
		float planet_shadow = 1.-smoothstep(-.032,.128,height+elev*.55);
		float blush = smoothstep(.02,.114,height+elev*.55)*(1.-smoothstep(.114,.27,height+elev*.55));
		haze = mix(haze,vec3(.142,.217,.43),opposite*planet_shadow*.84);
		haze += vec3(.38,.095,.17)*opposite*blush;
		scat = mix(scat,haze,horizon*(.41+.34*air));
		scat *= mix(vec3(.025,.034,.068),vec3(.82,.93,1.),day);
		scat += (1.0-exp(-m*.41))*sunlight_color * (mie*.084 + pow(direct,9.)*.33);
		scat += vec3(1.0,.29,.085)*dusk*horizon*(.14+pow(direct,8.0)*1.1);
		scat = mix(scat,vec3(.22,.28,.37)*(.07+day*.93)*(1.-height*.4),overcast*.86);
		scat = mix(scat,vec3(.046,.056,.073)*(.11+day),smoothstep(.08,.58,-height));
		float opacity = 1.0-exp(-m*(3.25*day+.24));
		float veil = smoothstep(.016,.22,height)*(1.-smoothstep(1350.,3380.,altitude));
		veil *= (1.-overcast)*smoothstep(-.26,.04,elev);
		if (veil > .001) {
			float shell = planet_radius+atmosphere_height*.603;
			float b = height*r;
			float hit = sqrt(max(0.,b*b+(shell-r)*(shell+r)))-b;
			float thin = high_veil(up*r+ray*hit)*veil;
			vec3 silver = mix(vec3(.91,.957,1.),vec3(.93,.63,.39),arid);
			silver = mix(silver,vec3(1.,.492,.241),dusk*.82);
			silver *= (.14+day*.94+direct*direct*.34);
			float depth = thin*(.42+.14*horizon);
			scat = mix(scat,silver,depth);
			opacity += (1.-opacity)*depth;
		}
		return vec4(scat*min(1.0,air*2.7),opacity);
	}
	return vec4(0.);
}
