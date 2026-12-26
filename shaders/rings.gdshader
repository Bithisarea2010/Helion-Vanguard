shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, depth_draw_opaque, shadows_disabled;
// Helion Vanguard — planetary ring plane. A single quad; the annulus, its gaps
// and its density are all radial functions, so there is no ring geometry and no
// texture. Drawn unshaded because the parent planet is too far out for the
// scene's directional light budget.

uniform vec3 ring_color : source_color = vec3(0.78, 0.70, 0.56);
uniform float inner_frac : hint_range(0.0, 1.0) = 0.55;
uniform float outer_radius = 1.0;     // model-space radius of the ring edge
uniform float density : hint_range(0.0, 2.0) = 0.9;

uniform vec3 sun_local = vec3(.45,.7,.56);
uniform float planet_fraction = .41;
varying vec2 v_plane;

#include "res://shaders/ring_density.gdshaderinc"

void vertex() {
	v_plane = VERTEX.xz;
}

void fragment() {
	// PlaneMesh spans -size/2..+size/2 in model space, so outer_radius is size/2
	float r = length(v_plane) / max(outer_radius, 0.001);
	float t = (r - inner_frac) / max(1.0 - inner_frac, 0.001);
	float width = max(.0001,fwidth(t));
	if (t < .0 || t > 1.) discard;
	float shape = ring_depth(t,width);
	float mu = abs(dot(normalize(NORMAL),normalize(VIEW)));
	float alpha = clamp(1.-exp(-shape*density*.76/max(.24,mu)),.0,.969);
	// Analytic eclipse by the parent sphere. Only the half of the
	// annulus facing away from the star can fall inside its shadow.
	vec3 pt = vec3(v_plane.x,0.,v_plane.y)/outer_radius;
	float d = max(-dot(pt,sun_local),0.);
	float edge = length(pt+d*sun_local)-planet_fraction;
	float penumbra = max(.0018,.0062*d+.54*width*(1.-inner_frac));
	float light = smoothstep(-penumbra,penumbra,edge);
	vec3 world_view = mat3(INV_VIEW_MATRIX)*VIEW;
	vec3 sun_world = normalize(mat3(MODEL_MATRIX)*sun_local);
	float phase = clamp(dot(world_view,sun_world),-1.,1.);
	float glint = pow(max(-phase,0.),12.)*.72+pow(max(-phase,0.),42.)*.91;
	float opposition = pow(max(phase,0.),24.);
	float face = dot(world_view,normalize(MODEL_MATRIX[1].xyz))*sun_local.y;
	float reflected = smoothstep(-.054,.054,face);

	// The thick middle ring holds clean ice. Exposed inner grains
	// accumulate darker red dust. In transmission, sparse lanes shine
	// through between the dense, self-shadowed bands.
	float frost = smoothstep(.33,.51,t)*(1.-smoothstep(.67,.827,t));
	float frost_line = smoothstep(.76,1.134,shape);
	float regolith = (1.-smoothstep(.18,.48,t))*.81+.29*smoothstep(.78,.93,t);
	vec3 dust = ring_color*vec3(1.034,.857,.703);
	vec3 ice = mix(ring_color,vec3(.735,.844,.942),.38*frost+.28*frost_line);
	vec3 grains = mix(ice,dust,regolith);
	float bounce = (.34+.568*shape)*(1.+opposition*.17);
	float through = .683*exp(-shape*.94)+.12;
	vec3 scatter = grains*mix(through,bounce,reflected);
	scatter += mix(vec3(1.,.839,.639),vec3(.816,.93,1.),t)*(.068+glint)*(.5+.5*t);
	// Refracted light at the edge of the planet's shadow.
	float dawn = 1.-smoothstep(.0,.014+penumbra,abs(edge));
	scatter += vec3(.104,.043,.017)*dawn;
	ALBEDO = scatter*mix(.047,.34+.88*abs(sun_local.y),light);
	ALPHA = alpha;
}
