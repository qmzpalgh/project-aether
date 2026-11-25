shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// P-01 geomorph toward the parent surface, P-02 baked relief normals, P-03 regional material variety.
instance uniform float morph : hint_range(0.0, 1.0) = 0.0;
instance uniform float has_relief = 0.0;
uniform sampler2D relief : filter_linear_mipmap, repeat_disable;


void vertex() {
	VERTEX += CUSTOM0.xyz * morph;
	NORMAL = normalize(mix(NORMAL, CUSTOM1.xyz, morph));
}

void fragment() {
	// Vertex colors are authored in sRGB.
	ALBEDO = pow(COLOR.rgb, vec3(2.2)) * 0.8;
	ROUGHNESS = 0.94;
	SPECULAR = 0.15;
	if (has_relief > 0.5) {
		vec2 sz = vec2(textureSize(relief, 0));
		vec2 ruv = (UV * (sz - 1.0) + 0.5) / sz;
		vec3 n = texture(relief, ruv).xyz * 2.0 - 1.0;
		NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz);
	}
}
