uniform bool surfacing_view_enabled = false;
uniform float sea_time;
uniform vec4 swell_settings;
uniform vec4 surface_camera;

bool uses_surface_camera(vec3 camera) {
	return abs(surface_camera.w) > 0.5 && distance(camera, surface_camera.xyz) < 0.01;
}

bool is_above_water(vec3 camera) {
	if (!surfacing_view_enabled) { return false; }
	return uses_surface_camera(camera) && surface_camera.w > 0.0;
}
