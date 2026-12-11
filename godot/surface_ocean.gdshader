shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

#include "res://surface_view.gdshaderinc"
uniform vec3 sun_direction;
uniform vec4 hull_contact;
uniform float contact_strength;
uniform vec3 horizon = vec3(0.65, 0.79, 0.83);
uniform float haze_distance = 148.0;
uniform float daylight = 1.0;
uniform float surface_shine = 0.35;
uniform sampler2D ripple_normals : hint_normal, repeat_enable, filter_linear_mipmap;
varying vec3 world_position;

// Use the main game's wave and ripple functions with the prototype's
// physics clock so the rendered water follows the hull's buoyancy.
#define OSC_REPLAY_CLOCK
float visual_time() { return sea_time; }
#include "res://water_waves.gdshaderinc"

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float lift = wave_sample(world.xz, swell_settings).x;
	if (surface_camera.w > 1.5 && uses_surface_camera(CAMERA_POSITION_WORLD)) {
		// Keep mesh crests from slicing through the floating cockpit view.
		// Cover the eye's whole grid cell, then blend back to the real swell.
		float near_eye = 1.0 - smoothstep(1.65, 2.75, distance(world.xz, surface_camera.xz));
		float ceiling = surface_camera.y - world.y - 0.035;
		lift = mix(lift, min(lift, ceiling), near_eye);
	}
	VERTEX.y += lift;
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (!is_above_water(CAMERA_POSITION_WORLD)) { discard; }
	float distance_to_eye = length(world_position - CAMERA_POSITION_WORLD);
	vec2 slope = wave_sample(world_position.xz, swell_settings).yz;
	// Keep the stock ripple scale over the larger flotation swells.
	vec2 detail = ripple_detail(ripple_normals, world_position.xz, distance_to_eye, vec4(0.04, 4.0, swell_settings.zw));
	vec3 normal = water_normal(slope, detail);
	vec3 surface_normal = normalize(mix(normal, vec3(0.0, 1.0, 0.0), smoothstep(26.0, 145.0, distance_to_eye)));
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_position);
	vec3 ray = reflect(-view, surface_normal);
	float cosine = clamp(dot(view, surface_normal), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - cosine, 5.0);
	vec3 reflection = mix(horizon, vec3(0.14, 0.38, 0.63), sqrt(clamp(ray.y, 0.0, 1.0)));
	float glare = max(dot(ray, sun_direction), 0.0);
	float ripple_light = clamp(0.5 + detail.x * 0.9 + detail.y * 0.6, 0.0, 1.0);
	vec3 sea = mix(vec3(0.012, 0.092, 0.132) * mix(0.84, 1.14, ripple_light), reflection, fresnel * 0.88);
	sea += vec3(1.55, 1.26, 0.85) * (0.23 * pow(glare, 15.0) + pow(glare, 145.0))
		* smoothstep(0.0, 0.12, cosine) * smoothstep(0.0, 0.18, sun_direction.y) * (surface_shine / 0.35);
	// A broken ring of white water anchors the floating hull to the wave.
	if (contact_strength > 0.01 && distance(world_position.xz, hull_contact.xy) < 1.8) {
		vec2 relative = world_position.xz - hull_contact.xy;
		vec2 forward = normalize(hull_contact.zw);
		vec2 across = vec2(forward.y, -forward.x);
		vec2 hull = vec2(dot(relative, across), dot(relative, forward));
		float radius = length(hull / vec2(0.38, 0.59));
		float grain = texture(ripple_normals, world_position.xz * 8.2 + vec2(0.039, -0.024) * sea_time).y;
		float rim = 1.0 - smoothstep(0.05, 0.20, abs(radius - 1.0 + (grain - 0.5) * 0.24));
		float ripple = exp(-5.0 * abs(radius - 1.14))
			* pow(0.5 + 0.5 * sin((radius - 1.2) * 17.0 - sea_time * 6.0 + hull.y * 9.0), 3.0);
		float contact = (rim * smoothstep(0.41, 0.85, grain) * 0.42 + ripple * 0.045) * contact_strength;
		sea = mix(sea, vec3(0.74, 0.90, 0.91), contact);
	}
	vec3 horizon_light = horizon + daylight * vec3(0.22, 0.16, 0.095) * pow(max(dot(-view, sun_direction), 0.0), 8.0);
	ALBEDO = mix(sea * mix(vec3(0.14, 0.20, 0.33), vec3(1.0), daylight), horizon_light,
		smoothstep(0.12, 1.0, distance_to_eye / haze_distance));
}
