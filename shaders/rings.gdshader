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
	float light = smoothstep(planet_fraction-.007,planet_fraction+.013,length(pt+d*sun_local));
	// Finely crushed ice at the outer edge catches more forward light.
	vec3 world_view = mat3(INV_VIEW_MATRIX)*VIEW;
	vec3 sun_world = normalize(mat3(MODEL_MATRIX)*sun_local);
	float theta = clamp(-dot(world_view,sun_world),.0,1.);
	float glint = pow(theta,12.)*.72+pow(theta,42.)*.91;
	vec3 cold = mix(ring_color,ring_color.bgr,.39*smoothstep(.53,.94,t));
	vec3 scatter = cold*(.38+.538*shape)+vec3(1.,.948,.868)*(.09+glint)*(.5+.5*t);
	ALBEDO = scatter*mix(.04,.34+.88*abs(sun_local.y),light);
	ALPHA = alpha;
}
