shader_type spatial;
render_mode cull_disabled;

uniform sampler2D cliff_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D beach_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_cliff_texture;
uniform bool has_beach_texture;

varying vec3 world_point;
varying vec3 world_normal;

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 weight = pow(abs(normalize(world_normal)), vec3(4.0));
	weight /= max(weight.x + weight.y + weight.z, 0.001);
	vec3 rock = vec3(0.23, 0.30, 0.28);
	if (has_cliff_texture) {
		vec3 p = world_point * vec3(0.28, 0.23, 0.28);
		rock = texture(cliff_texture, p.zy).rgb * weight.x
			+ texture(cliff_texture, p.xz).rgb * weight.y
			+ texture(cliff_texture, p.xy).rgb * weight.z;
	}
	vec3 sand = vec3(0.56, 0.45, 0.31);
	if (has_beach_texture) {
		sand = mix(texture(beach_texture, world_point.xz * 0.31).rgb, sand, 0.28);
	}
	ALBEDO = mix(rock, sand, COLOR.r);
	ROUGHNESS = 1.0;
	SPECULAR = 0.14;
}
