// The same radial field drives both the coastline and the ground. Z is the
// climate axis. Repeat longitude and clamp latitude to the last texel centre.
uniform bool has_relief = false;
uniform sampler2D relief_atlas : filter_linear, repeat_enable;

vec2 relief_uv(vec3 d) {
	float pole = 0.5 / float(textureSize(relief_atlas,0).y);
	float latitude = asin(clamp(d.z,-1.,1.)) / PI + 0.5;
	return vec2(atan(d.x + 1.e-9,d.y) / TAU + 0.5,clamp(latitude,pole,1.-pole));
}

float elevation_at(vec2 uv) {
	return textureLod(relief_atlas,uv,0.0).r;
}

// Break up the final half-texel of shoreline where there is still enough
// resolution to see tidal gullies. No temporal drift or cube-face UV seams.
float tidal_cut(vec3 d, float metres) {
	vec4 banks = textureLod(cloud_noise,d*23.17,0.);
	vec4 inlets = textureLod(cloud_noise,d*47.6,0.);
	float scatter = dot(banks.ga-0.5,vec2(12.,9.)) + (inlets.b-0.5)*7.0;
	return scatter * (1.-smoothstep(22000.,85000.,metres));
}
