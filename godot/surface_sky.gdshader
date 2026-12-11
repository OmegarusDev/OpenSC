shader_type sky;

uniform vec3 sun_direction = vec3(-0.47, 0.40, -0.78);
uniform vec3 horizon = vec3(0.65, 0.79, 0.83);
uniform float daylight = 1.0;

void sky() {
	float height = max(EYEDIR.y, 0.0);
	float alignment = max(dot(EYEDIR, sun_direction), 0.0);
	vec3 crown = mix(vec3(0.004, 0.009, 0.025), vec3(0.14, 0.38, 0.63), daylight);
	vec3 colour = mix(horizon, crown, smoothstep(0.0, 0.94, pow(height, 0.72)));
	float sun_visible = smoothstep(-0.04, 0.05, sun_direction.y);
	colour += vec3(0.52, 0.39, 0.24) * pow(alignment, 6.0) * sun_visible;
	colour += vec3(1.18, 0.91, 0.62) * pow(alignment, 42.0) * sun_visible;
	colour += vec3(8.0, 6.6, 4.6) * smoothstep(0.9995, 0.99975, alignment) * sun_visible;
	COLOR = colour;
}
