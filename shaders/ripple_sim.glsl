#[compute]
#version 450

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(r32f, set = 0, binding = 0) uniform restrict readonly image2D img_prev;
layout(r32f, set = 0, binding = 1) uniform restrict readonly image2D img_curr;
layout(r32f, set = 0, binding = 2) uniform restrict writeonly image2D img_next;

layout(push_constant, std430) uniform Params {
	ivec2 shift;
	vec2 raft_cell;
	vec2 raft_fwd;
	vec2 raft_right;
	vec2 prev_raft_cell;
	vec2 prev_raft_fwd;
	vec2 prev_raft_right;
	vec2 raft_half_size;
	float submersion;
	float prev_submersion;
	float wake_strength;
	float wave_coeff;
	float smooth_coeff;
	float global_damping;
	float push_gain;
	float max_height;
} params;

const int GRID_SIZE = 256;
const float EDGE_CELLS = 24.0;

float load_prev(ivec2 c) {
	if (c.x < 0 || c.x >= GRID_SIZE || c.y < 0 || c.y >= GRID_SIZE) {
		return 0.0;
	}
	return imageLoad(img_prev, c).r;
}

float load_curr(ivec2 c) {
	if (c.x < 0 || c.x >= GRID_SIZE || c.y < 0 || c.y >= GRID_SIZE) {
		return 0.0;
	}
	return imageLoad(img_curr, c).r;
}

// Soft rounded hull footprint (smooth superellipse bell + gentle outer displacement shoulder).
float hull_footprint(vec2 cell_pos, vec2 center, vec2 fwd, vec2 right, vec2 half_size) {
	vec2 rel = cell_pos - center;
	float rx = dot(rel, right) / (half_size.x * 1.35);
	float ry = dot(rel, fwd) / (half_size.y * 1.25);
	if (abs(rx) > 2.4 || abs(ry) > 2.4) {
		return 0.0;
	}
	float rx2 = rx * rx;
	float ry2 = ry * ry;
	float r2 = sqrt(rx2 * rx2 + ry2 * ry2);
	float core = exp(-r2 * r2 * 1.8);
	float rim_t = (r2 - 1.20) / 0.50;
	float rim = exp(-rim_t * rim_t) * 0.30;
	return -core + rim;
}

// Linear below the knee (55% of limit), then C1-smooth tanh asymptote to +-limit.
float soft_limit(float x, float limit) {
	float knee = limit * 0.55;
	float ax = abs(x);
	if (ax <= knee) {
		return x;
	}
	float rng = max(limit - knee, 0.0001);
	return sign(x) * (knee + rng * tanh((ax - knee) / rng));
}

void main() {
	ivec2 gid = ivec2(gl_GlobalInvocationID.xy);
	if (gid.x >= GRID_SIZE || gid.y >= GRID_SIZE) {
		return;
	}

	ivec2 src = gid + params.shift;

	float h_p = load_prev(src);
	float h_c = load_curr(src);

	float h_l  = load_curr(src + ivec2(-1,  0));
	float h_r  = load_curr(src + ivec2( 1,  0));
	float h_d  = load_curr(src + ivec2( 0, -1));
	float h_u  = load_curr(src + ivec2( 0,  1));
	float h_dl = load_curr(src + ivec2(-1, -1));
	float h_dr = load_curr(src + ivec2( 1, -1));
	float h_ul = load_curr(src + ivec2(-1,  1));
	float h_ur = load_curr(src + ivec2( 1,  1));

	float p_l  = load_prev(src + ivec2(-1,  0));
	float p_r  = load_prev(src + ivec2( 1,  0));
	float p_d  = load_prev(src + ivec2( 0, -1));
	float p_u  = load_prev(src + ivec2( 0,  1));
	float p_dl = load_prev(src + ivec2(-1, -1));
	float p_dr = load_prev(src + ivec2( 1, -1));
	float p_ul = load_prev(src + ivec2(-1,  1));
	float p_ur = load_prev(src + ivec2( 1,  1));

	// Isotropic 9-point neighbor average for round ripples and smooth V-wakes.
	float avg_c = (h_l + h_r + h_d + h_u) * 0.2 + (h_dl + h_dr + h_ul + h_ur) * 0.05;
	float avg_p = (p_l + p_r + p_d + p_u) * 0.2 + (p_dl + p_dr + p_ul + p_ur) * 0.05;

	float lap_c = avg_c - h_c;
	// Viscous damping on the velocity Laplacian removes cell-to-cell spikes without killing smooth wakes.
	float lap_v = lap_c - (avg_p - h_p);
	float h_next = 2.0 * h_c - h_p + lap_c * params.wave_coeff + lap_v * params.smooth_coeff;

	// Absorb ripples smoothly at the edges so nothing reflects back.
	float edge_dist = float(min(min(gid.x, GRID_SIZE - 1 - gid.x), min(gid.y, GRID_SIZE - 1 - gid.y)));
	float edge_t = clamp(edge_dist / EDGE_CELLS, 0.0, 1.0);
	float edge_damp = mix(0.70, 1.0, edge_t * edge_t);
	h_next *= params.global_damping * edge_damp;

	// Push water only by the CHANGE in the door's submerged soft footprint since last step.
	if (params.wake_strength > 0.0 && (params.submersion > 0.0 || params.prev_submersion > 0.0)) {
		vec2 cell_pos = vec2(gid);
		float fp_curr = hull_footprint(cell_pos, params.raft_cell, params.raft_fwd, params.raft_right, params.raft_half_size) * params.submersion;
		float fp_prev = hull_footprint(cell_pos, params.prev_raft_cell, params.prev_raft_fwd, params.prev_raft_right, params.raft_half_size) * params.prev_submersion;
		h_next += (fp_curr - fp_prev) * params.push_gain * params.wake_strength;
	}

	if (isnan(h_next) || isinf(h_next)) {
		h_next = 0.0;
	}

	float limit = params.max_height * max(params.wake_strength, 0.25);
	h_next = soft_limit(h_next, limit);

	imageStore(img_next, gid, vec4(h_next, 0.0, 0.0, 0.0));
}
