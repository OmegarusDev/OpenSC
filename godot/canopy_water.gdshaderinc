uniform float air_exposure;
uniform float drain_time = 30.0;
uniform sampler2D bead_map : filter_nearest, repeat_disable;
uniform vec4 runners[29];
uniform bool runners_active;
uniform vec2 runoff_direction = vec2(0.0, 1.0);

float hash(float n) {
	return fract(sin(n * 127.1 + 31.7) * 43758.5453);
}

// Simulation texels store the surviving bead's cell-local center and radii.
vec4 bead_field(vec2 uv, float scale, int layer) {
	vec2 grid = uv * scale;
	ivec2 dimensions = textureSize(bead_map, 0);
	ivec2 layer_size = ivec2(dimensions.x, dimensions.y / 2);
	ivec2 cell = ivec2(floor(grid)) + layer_size / 2;
	if (any(lessThan(cell, ivec2(0))) || any(greaterThanEqual(cell, layer_size))) {
		return vec4(0.0);
	}
	vec4 data = texelFetch(bead_map, cell + ivec2(0, layer * layer_size.y), 0);
	if (data.z <= 0.0) { return vec4(0.0); }
	vec2 point = (fract(grid) - data.xy) / data.zw;
	float visibility = 1.0 - smoothstep(0.74, 1.0, length(point));
	float sparkle = visibility * smoothstep(0.16, 0.84, -point.y);
	float edge = visibility * smoothstep(0.08, 0.82, point.y);
	return vec4(point * visibility * (0.052 / sqrt(scale)), sparkle * 0.58, edge * 0.34);
}

// Overlapping lobes start across the pane, narrow and slide off the bottom.
// The thickness gradient provides a refractive normal for the moving water.
float runoff_height(vec2 glass, float age) {
	const float lane_spacing = 0.32;
	float lane = floor(glass.x / lane_spacing);
	float height = 0.0;
	for (int offset = -1; offset <= 1; offset++) {
		float index = lane + float(offset);
		float seed = index * 17.0 + 580.0;
		float t = max(0.0, age - 0.13 * hash(seed));
		float front = mix(0.48, 1.83, hash(seed + 2.0))
			+ t * mix(1.85, 3.12, hash(seed + 5.0)) + t * t * 0.55;
		float back = front - mix(2.85, 4.6, hash(seed + 6.0));
		float center = (index + mix(0.26, 0.74, hash(seed + 1.0))) * lane_spacing;
		center += 0.043 * sin(glass.y * 2.3 + seed) + 0.025 * sin(glass.y * 6.8 - seed);
		float width = mix(0.17, 0.245, hash(seed + 3.0)) * mix(1.0, 0.31, smoothstep(0.05, 1.55, t));
		float band = 1.0 - smoothstep(0.09, 1.0, abs(glass.x - center) / width);
		float length_profile = smoothstep(back - 0.21, back + 0.54, glass.y)
			* (1.0 - smoothstep(front - 0.29, front + 0.05, glass.y));
		height += band * length_profile * mix(0.52, 1.0, hash(seed + 4.0));
	}
	return height;
}

vec4 canopy_water(vec3 shell_point, vec3 gravity, float viewport_height) {
	vec3 run_right = normalize(cross(gravity, vec3(0.0, 0.0, 1.0)));
	vec2 glass_uv = vec2(dot(shell_point, run_right), dot(shell_point, gravity));
	vec2 pinned_uv = vec2(shell_point.x, -shell_point.y);
	vec2 distortion = vec2(0.0);
	float glimmer = 0.0;
	float dark_edge = 0.0;
	float runoff = 0.0;
	if (drain_time < 2.5 && air_exposure > 0.01) {
		runoff = runoff_height(glass_uv, drain_time) * air_exposure;
		vec2 slope = vec2(dFdx(runoff), dFdy(runoff)) * (viewport_height / 1080.0);
		distortion += clamp(slope * 0.88, vec2(-0.024), vec2(0.024));
		float rim = dot(slope, vec2(-0.51, -0.86));
		glimmer += clamp(rim * 8.0, 0.0, 0.19);
		dark_edge += clamp(-rim * 4.5, 0.0, 0.15);
	}
	if (air_exposure > 0.01) {
		vec4 beads = bead_field(pinned_uv, 4.6, 0);
		beads += bead_field(pinned_uv + vec2(0.081, 0.033), 9.8, 1);
		float exposed = air_exposure * smoothstep(0.18, 0.8, drain_time) / (1.0 + runoff * 2.5);
		distortion += beads.xy * exposed;
		glimmer += beads.z * exposed;
		dark_edge += beads.w * exposed;
	}
	if (runners_active && air_exposure > 0.01) {
		vec2 crosswise = vec2(runoff_direction.y, -runoff_direction.x);
		for (int i = 0; i < 29; i++) {
			vec4 runner = runners[i];
			float width = runner.z;
			if (width <= 0.0) { continue; }
			vec2 gap = pinned_uv - runner.xy;
			float down = dot(gap, runoff_direction);
			if (down < -runner.w || down > width * 1.85) { continue; }
			float slide = sin(down * 8.0 + float(i)) * min(abs(down) * 0.12, 0.016);
			vec2 drop = vec2((dot(gap, crosswise) - slide) / width, down / (width * 1.85));
			float bead = 1.0 - smoothstep(0.23, 1.0, length(drop));
			float trail_mask = smoothstep(-runner.w, -0.02, down) * (1.0 - smoothstep(0.0, 0.025, down));
			float streak = exp(-drop.x * drop.x * 2.7) * trail_mask;
			distortion += vec2(drop.x * bead, drop.y * bead * 0.7 + streak * 0.45) * 0.023 * air_exposure;
			glimmer += (bead * smoothstep(0.15, 0.9, -drop.y) * 0.58 + streak * 0.11) * air_exposure;
			// A narrow refractive edge stays legible against the bright horizon.
			float trail_edge = (drop.x + 0.51) * 3.7;
			dark_edge += (bead * smoothstep(0.0, 0.65, drop.y) * 0.28
				+ exp(-trail_edge * trail_edge) * trail_mask * 0.17) * air_exposure;
		}
	}
	return vec4(distortion, glimmer, min(dark_edge, 0.26) + min(runoff, 1.0) * 0.04);
}
