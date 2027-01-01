shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float wave_height : hint_range(0.1, 1.5) = 0.35;
uniform float choppiness : hint_range(0.0, 1.0) = 0.4;
uniform float wind_direction_deg : hint_range(0.0, 360.0) = 45.0;
uniform float time = 0.0;

uniform vec4 deep_color : source_color = vec4(0.02, 0.18, 0.25, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.08, 0.35, 0.42, 1.0);
uniform vec4 crest_color : source_color = vec4(0.5, 0.75, 0.8, 1.0);

uniform bool live_water_enabled = false;
uniform sampler2D ripple_tex : filter_nearest, repeat_disable;
uniform vec2 ripple_origin = vec2(0.0);
uniform float ripple_world_size = 30.0;
uniform float ripple_grid_size = 256.0;
uniform vec2 raft_xz = vec2(0.0);
uniform vec2 raft_fwd = vec2(0.0, -1.0);
uniform vec2 raft_right = vec2(1.0, 0.0);
uniform vec2 raft_half_size = vec2(0.55, 1.1);

varying float v_height;
varying vec2 v_world_xz;

const int NUM_WAVES = 5;
const float G = 9.81;

const float WAVELENGTHS[5] = float[](24.0, 15.0, 9.0, 5.0, 2.5);
const float WEIGHTS[5] = float[](0.40, 0.25, 0.18, 0.10, 0.07);
const float ANGLE_OFFSETS[5] = float[](-0.52, 0.26, -0.17, 0.48, -0.35);

float sample_ripple_bilinear(vec2 world_xz) {
	vec2 uv = (world_xz - ripple_origin) / ripple_world_size;
	if (uv.x <= 0.0 || uv.x >= 1.0 || uv.y <= 0.0 || uv.y >= 1.0) {
		return 0.0;
	}
	vec2 f = uv * ripple_grid_size - 0.5;
	vec2 f_floor = floor(f);
	vec2 frac = f - f_floor;
	ivec2 max_idx = ivec2(int(ripple_grid_size) - 1);
	ivec2 i00 = clamp(ivec2(f_floor), ivec2(0), max_idx);
	ivec2 i10 = clamp(i00 + ivec2(1, 0), ivec2(0), max_idx);
	ivec2 i01 = clamp(i00 + ivec2(0, 1), ivec2(0), max_idx);
	ivec2 i11 = clamp(i00 + ivec2(1, 1), ivec2(0), max_idx);

	float h00 = texelFetch(ripple_tex, i00, 0).r;
	float h10 = texelFetch(ripple_tex, i10, 0).r;
	float h01 = texelFetch(ripple_tex, i01, 0).r;
	float h11 = texelFetch(ripple_tex, i11, 0).r;

	return mix(mix(h00, h10, frac.x), mix(h01, h11, frac.x), frac.y);
}

float raft_signed_dist(vec2 world_xz) {
	vec2 rel = world_xz - raft_xz;
	vec2 local = vec2(dot(rel, raft_right), dot(rel, raft_fwd));
	vec2 q = abs(local) - raft_half_size;
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0);
}

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float base_x = world_pos.x;
	float base_z = world_pos.z;

	float wind_rad = radians(wind_direction_deg);
	float total_amp = wave_height * 0.5;

	vec3 disp = vec3(0.0);

	float d_x = 0.0;
	float d_z = 0.0;
	float d_y = 1.0;

	for (int i = 0; i < NUM_WAVES; i++) {
		float wl = WAVELENGTHS[i];
		float k = 2.0 * 3.14159265359 / wl;
		float w = sqrt(G * k);
		float amp = total_amp * WEIGHTS[i];

		float angle = wind_rad + ANGLE_OFFSETS[i];
		vec2 dir = vec2(cos(angle), sin(angle));

		float max_q = 1.0 / max(k * amp * float(NUM_WAVES), 0.0001);
		float q = choppiness * min(1.0, max_q);

		float phi = k * dot(dir, vec2(base_x, base_z)) - w * time;
		float c = cos(phi);
		float s = sin(phi);

		disp.x += q * amp * dir.x * c;
		disp.z += q * amp * dir.y * c;
		disp.y += amp * s;

		d_x -= k * amp * dir.x * c;
		d_z -= k * amp * dir.y * c;
		d_y -= q * k * amp * s;
	}

	v_world_xz = world_pos.xz + disp.xz;

	if (live_water_enabled) {
		float hull_mask = smoothstep(0.08, 0.38, raft_signed_dist(v_world_xz));
		float r_h = sample_ripple_bilinear(v_world_xz) * hull_mask;
		disp.y += r_h;
	}

	VERTEX += disp;
	v_height = disp.y;

	NORMAL = normalize(vec3(d_x, d_y, d_z));
}

void fragment() {
	if (live_water_enabled) {
		vec2 uv = (v_world_xz - ripple_origin) / ripple_world_size;
		if (uv.x > 0.01 && uv.x < 0.99 && uv.y > 0.01 && uv.y < 0.99) {
			float cell = ripple_world_size / ripple_grid_size;
			float h_l = sample_ripple_bilinear(v_world_xz - vec2(cell, 0.0));
			float h_r = sample_ripple_bilinear(v_world_xz + vec2(cell, 0.0));
			float h_d = sample_ripple_bilinear(v_world_xz - vec2(0.0, cell));
			float h_u = sample_ripple_bilinear(v_world_xz + vec2(0.0, cell));
			float dh_dx = (h_r - h_l) / (2.0 * cell);
			float dh_dz = (h_u - h_d) / (2.0 * cell);

			float edge_x = min(uv.x, 1.0 - uv.x);
			float edge_z = min(uv.y, 1.0 - uv.y);
			float edge_fade = smoothstep(0.01, 0.08, min(edge_x, edge_z));
			float hull_mask = smoothstep(0.0, 0.22, raft_signed_dist(v_world_xz));

			vec3 ripple_n_world = vec3(-dh_dx, 0.0, -dh_dz) * (1.8 * edge_fade * hull_mask);
			vec3 ripple_n_view = (VIEW_MATRIX * vec4(ripple_n_world, 0.0)).xyz;
			NORMAL = normalize(NORMAL + ripple_n_view);
		}
	}

	float crest_factor = clamp((v_height + wave_height * 0.5) / max(wave_height, 0.01), 0.0, 1.0);
	crest_factor = pow(crest_factor, 2.5);

	vec3 water_color = mix(deep_color.rgb, shallow_color.rgb, clamp(v_height * 2.0 + 0.5, 0.0, 1.0));
	water_color = mix(water_color, crest_color.rgb, crest_factor * 0.4);

	ALBEDO = water_color;
	ROUGHNESS = mix(0.1, 0.25, crest_factor);
	METALLIC = 0.05;
	SPECULAR = 0.6;
}
