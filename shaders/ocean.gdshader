shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float wave_height : hint_range(0.1, 1.5) = 0.35;
uniform float choppiness : hint_range(0.0, 1.0) = 0.4;
uniform float wind_direction_deg : hint_range(0.0, 360.0) = 45.0;
uniform float time = 0.0;

uniform vec4 deep_color : source_color = vec4(0.02, 0.18, 0.25, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.08, 0.35, 0.42, 1.0);
uniform vec4 crest_color : source_color = vec4(0.5, 0.75, 0.8, 1.0);

varying float v_height;

const int NUM_WAVES = 5;
const float G = 9.81;

const float WAVELENGTHS[5] = float[](24.0, 15.0, 9.0, 5.0, 2.5);
const float WEIGHTS[5] = float[](0.40, 0.25, 0.18, 0.10, 0.07);
const float ANGLE_OFFSETS[5] = float[](-0.52, 0.26, -0.17, 0.48, -0.35);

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

	VERTEX += disp;
	v_height = disp.y;

	NORMAL = normalize(vec3(d_x, d_y, d_z));
}

void fragment() {
	float crest_factor = clamp((v_height + wave_height * 0.5) / max(wave_height, 0.01), 0.0, 1.0);
	crest_factor = pow(crest_factor, 2.5);

	vec3 water_color = mix(deep_color.rgb, shallow_color.rgb, clamp(v_height * 2.0 + 0.5, 0.0, 1.0));
	water_color = mix(water_color, crest_color.rgb, crest_factor * 0.4);

	ALBEDO = water_color;
	ROUGHNESS = mix(0.1, 0.25, crest_factor);
	METALLIC = 0.05;
	SPECULAR = 0.6;
}
