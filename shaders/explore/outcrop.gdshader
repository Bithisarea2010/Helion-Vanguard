shader_type spatial;
render_mode cull_back, diffuse_burley;

// Keep the strata in stone-local metres, independent of planet rotation and
// world rebasing. Index 0 is weathered granite, 1 sandstone and 2 lunar rock.
uniform int geology = 0;
uniform int quality = 1;
uniform float rock_range = 139.;
uniform float wetness = 0.;
uniform sampler2D stone_grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D cliff_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D cliff_normal : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec3 surface;
varying vec3 slope_normal;
varying float relative_height;
varying flat vec3 stone_x;
varying flat vec3 stone_y;
varying flat vec4 tint;

void vertex() {
	vec3 extent = vec3(length(MODELVIEW_MATRIX[0].xyz),length(MODELVIEW_MATRIX[1].xyz),length(MODELVIEW_MATRIX[2].xyz));
	stone_x = MODELVIEW_MATRIX[0].xyz/extent.x;
	stone_y = MODELVIEW_MATRIX[1].xyz/extent.y;
	tint = INSTANCE_CUSTOM;
	// Each detached block has its own cut through the parent bedding plane.
	// Shear the slope normal by the inverse transpose of that same cut.
	vec2 skew = fract(tint.rb*vec2(54.1,93.6))-.5;
	skew *= geology == 1 ? .21 : .41;
	VERTEX.y += dot(skew,VERTEX.xz);
	NORMAL.xz -= skew*NORMAL.y;
	slope_normal = normalize(NORMAL/extent);
	relative_height = VERTEX.y;
	surface = VERTEX*extent;

	// Slip small stones below the ground before the distant batch retires.
	// Opaque stone and shadow passes use the same silhouette without stipple.
	float size = max(extent.x,extent.z);
	float metres = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz,MODEL_MATRIX[3].xyz);
	float reach = mix(22.,rock_range*.49,smoothstep(.085,.56,size));
	reach += smoothstep(.44,1.66,size)*rock_range*.51;
	if (COLOR.a < .5) reach = min(reach,rock_range*.5);
	float fall = smoothstep(reach*.71,reach,metres);
	VERTEX.y -= fall*1.58;
	if (fall >= 1.) VERTEX = vec3(0.);
}

vec3 stone(vec3 p, vec3 w) {
	return texture(cliff_albedo,p.zy,-.73).rgb*w.x
		+ texture(cliff_albedo,p.xz,-.73).rgb*w.y
		+ texture(cliff_albedo,p.xy,-.73).rgb*w.z;
}

float weathering(vec3 p, vec3 w) {
	return texture(stone_grain,p.zy).r*w.x
		+ texture(stone_grain,p.xz).r*w.y
		+ texture(stone_grain,p.xy).r*w.z;
}

vec3 relief(vec3 p, vec3 w) {
	vec2 x = (texture(cliff_normal,p.zy,-.63).rg-.5)*vec2(2.,-2.);
	vec2 y = (texture(cliff_normal,p.xz,-.63).rg-.5)*vec2(2.,-2.);
	vec2 z = (texture(cliff_normal,p.xy,-.63).rg-.5)*vec2(2.,-2.);
	return w.x*vec3(0.,x.yx) + w.y*vec3(y.x,0.,y.y) + w.z*vec3(z,0.);
}

void fragment() {
	vec3 n = normalize(slope_normal);
	vec3 w = n*n;
	w *= w*w;
	w /= w.x+w.y+w.z;
	float metres = length(VERTEX);
	float variant = fract(dot(tint.rgb,vec3(19.2,23.2,33.7)));
	vec3 sample_p = surface*(.345+variant*.216)+vec3(variant*.92,variant*6.28,variant*2.7);
	float broad = weathering(sample_p*.196,w);
	sample_p.y += (broad-.5)*.008;
	if (geology == 1) sample_p.y *= 1.53;
	vec3 raw = stone(sample_p,w);
	vec3 bump = relief(sample_p,w);
	float grain = .5;
	// Smaller inclusions keep their own scale and direction. Fade them before
	// a texel drops below a pixel so the contour stays stable at grazing angles.
	if (metres < 23. && quality > 0) {
		float detail = 1.-smoothstep(6.,23.,metres);
		vec3 fine = sample_p.zxy*4.06;
		float chips = dot(stone(fine,w.zxy),vec3(.39,.46,.15));
		grain = mix(.5,clamp(chips*2.91,0.,1.),detail);
		raw *= 1. + (grain-.5)*.46;
		bump += relief(fine,w.zxy).yzx*(.58*detail);
	}
	float cavity = COLOR.r*(.81+.19*COLOR.b);
	float exposure = max(0.,relative_height);
	float dust = smoothstep(.49,.86,n.y+(broad-.5)*1.51);
	vec3 clast = raw*vec3(3.26,7.72,17.12);
	float value = dot(clast,vec3(.39,.52,.09));
	vec3 rock = tint.rgb*mix(vec3(value),clast,geology == 1 ? .57 : .025);
	rock *= (.82+.32*COLOR.g)*(.75+.48*grain)*(.79+.42*broad);
	float moss = 0.;
	if (geology == 1) {
		// Rusty laminae in sheltered cavities, yellow grit on flat shelves.
		float seam = surface.y*16. + surface.z*.79 + 2.71*broad + variant*8.;
		float band = sin(seam)*.63+sin(seam*2.31)*.27;
		float bed = band*(1.-smoothstep(.31,2.1,fwidth(seam)));
		rock *= mix(vec3(.86,.64,.50),vec3(1.01,1.,1.),cavity) * (1.+bed*.117);
		rock = mix(rock,tint.rgb*vec3(1.02,1.23,1.27),dust*.21);
	} else if (geology == 2) {
		// Fine pale ejecta lying in the low ledges of darker basalt.
		rock = mix(rock,vec3(.121,.122,.128)*(.58+.73*grain),dust*.32);
	} else {
		moss = smoothstep(.29,.79,n.y+(broad-.51)*2.8)*tint.a;
		vec3 lichen = mix(vec3(.038,.061,.014),vec3(.162,.181,.041),grain);
		rock = mix(rock,lichen*(.65+broad*.69),moss);
	}
	float foot = 1.-smoothstep(.038,.37,exposure+.172*(broad-.5));
	float contact = (1.-.42*foot)*(.58+.42*cavity);
	float damp = wetness*clamp(1.14-dust*.33,0.,1.);
	ALBEDO = rock*contact*(1.-.29*damp);
	AO = clamp(contact*(.75+value*.26),.11,1.);
	AO_LIGHT_AFFECT = .11;
	ROUGHNESS = clamp(.837+grain*.12-value*.079+dust*.07+moss*.07-damp*.56,.22,.985);
	SPECULAR = .199+.19*damp;
	// Project both normal maps onto the local face, then rotate into view
	// space. This handles broad slabs and narrow spires at non-uniform scale.
	bump *= (.96+.12*grain)*(1.-.29*dust);
	n = normalize(n+bump-n*dot(n,bump));
	NORMAL = normalize(stone_x*n.x + stone_y*n.y + cross(stone_x,stone_y)*n.z);
}
