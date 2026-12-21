#[compute]
#version 450
layout(local_size_x = 64) in;

layout(set = 0, binding = 0, std430) buffer State { vec4 state[]; };
layout(set = 0, binding = 1, std430) buffer Pred { vec2 pred[]; };
layout(set = 0, binding = 2, std430) buffer Fixed { vec2 fixed_pos[]; };
layout(set = 0, binding = 3, std430) buffer Head { int head[]; };
layout(set = 0, binding = 4, std430) buffer Link { int link[]; };
layout(set = 0, binding = 5) uniform sampler2D field;
layout(set = 0, binding = 6, rgba32f) uniform writeonly image2D out_state;

layout(push_constant) uniform Push {
	uint count; uint stage; uint grid_w; uint grid_h;
	vec2 map_size; float dt; float speed;
	vec2 gate; float gate_half; uint event_count;
	vec2 banner; float banner_radius; float pad_a;
	vec2 boss; float boss_radius; float pad_b;
} pc;

// mode 0: find nearest, 1: damage nearest, 2: damage everything in the circle
struct Event { vec2 pos; float radius; float damage; uint mode; float cos_half; vec2 dir; };
// flags: 1 ignores banner/warboss, 2 hold, 4 seek aim, 8 sapper, 16 armored; bits 8+ unit type
struct Unit { vec2 aim; float speed; uint flags; float gate_damage; float p0; float p1; float p2; };
layout(set = 0, binding = 12, std430) readonly buffer Units_ { Unit unit[]; };
layout(set = 0, binding = 7, std430) buffer Health { float health[]; };
layout(set = 0, binding = 8, std430) readonly buffer Events { Event ev[]; };
layout(set = 0, binding = 9, std430) buffer Best { uint best[]; };
layout(set = 0, binding = 10, std430) buffer Results { vec4 result[]; };
layout(set = 0, binding = 11, std430) buffer Stats { uint kills; uint gate_count; uint gate_damage_sum; uint by_type[8]; };

const float CELL = 11.0;
const float FIELD_CELL = 4.0;

vec4 sample_field(vec2 p) {
	return textureLod(field, p / (vec2(textureSize(field, 0)) * FIELD_CELL), 0.0);
}

bool walkable(vec2 p) {
	return sample_field(p).z > 0.5;
}

ivec2 cell_of(vec2 p) {
	return clamp(ivec2(p / CELL), ivec2(0), ivec2(pc.grid_w, pc.grid_h) - 1);
}

void main() {
	int i = int(gl_GlobalInvocationID.x);
	if (pc.stage == 0u) {           // empty the grid
		if (i < int(pc.grid_w * pc.grid_h)) head[i] = -1;
		if (i < 128) best[i] = 0xFFFFFFFFu;
		return;
	}
	if (pc.stage == 5u) {           // answer target requests
		if (i >= int(pc.event_count)) return;
		uint b = best[i];
		result[i] = (ev[i].mode == 0u && b != 0xFFFFFFFFu) ? vec4(state[b & 0xFFFFu].xy, 1.0, 0.0) : vec4(0.0);
		return;
	}
	if (i >= int(pc.count)) return;
	if (health[i] <= 0.0) {
		if (pc.stage == 4u) {
			state[i] = vec4(-100000.0, -100000.0, 0.0, 0.0);
			imageStore(out_state, ivec2(i % 256, i / 256), state[i]);
		}
		return;
	}

	if (pc.stage == 1u) {           // steer, predict, insert into grid
		vec2 p = state[i].xy;
		Unit u = unit[i];
		vec2 heading = sample_field(p).xy;
		if ((u.flags & 1u) == 0u) {
			float bd = distance(p, pc.banner);
			if (pc.banner_radius > 0.0 && bd < pc.banner_radius) {
				float a = texelFetch(field, clamp(ivec2(p / FIELD_CELL), ivec2(0), textureSize(field, 0) - 1), 0).w;
				if (bd < 40.0) heading = vec2(0.0);
				else heading = a > -9.0 ? vec2(cos(a), sin(a)) : normalize(pc.banner - p);
			} else if (pc.boss_radius > 0.0) {
				vec2 to = pc.boss - p;
				float d = length(to);
				if (d < pc.boss_radius && d > 0.1) {
					vec2 r = to / d;
					heading = normalize(heading * 0.35 + vec2(-r.y, r.x) * 0.85 + r * clamp((d - 50.0) / 50.0, -1.0, 1.0) * 0.65);
				}
			}
		}
		if ((u.flags & 4u) != 0u && distance(p, u.aim) > 1.0) heading = normalize(u.aim - p);
		if ((u.flags & 2u) != 0u) heading = vec2(0.0);
		vec2 want = heading * pc.speed * u.speed;
		vec2 v = mix(state[i].zw, want, 1.0 - exp(-5.5 * pc.dt));
		pred[i] = p + v * pc.dt;
		ivec2 c = cell_of(pred[i]);
		link[i] = atomicExchange(head[c.y * int(pc.grid_w) + c.x], i);
	} else if (pc.stage == 2u) {    // separate from neighbours
		vec2 p = pred[i];
		ivec2 c = cell_of(p);
		vec2 push = vec2(0.0);
		int touching = 0;
		for (int y = max(c.y - 1, 0); y <= min(c.y + 1, int(pc.grid_h) - 1); y++) {
			for (int x = max(c.x - 1, 0); x <= min(c.x + 1, int(pc.grid_w) - 1); x++) {
				int j = head[y * int(pc.grid_w) + x];
				for (int n = 0; j >= 0 && n < 24; n++, j = link[j]) {
					if (j == i) continue;
					vec2 d = p - pred[j];
					float len = length(d);
					if (len >= CELL) continue;
					vec2 dir = len > 0.001 ? d / len : vec2(i < j ? 1.0 : -1.0, 0.0);
					push += dir * (CELL - len) * 0.5;
					touching++;
				}
			}
		}
		// averaging keeps dense crowds from jittering
		fixed_pos[i] = p + push * (1.5 / float(max(touching, 1)));
	} else if (pc.stage == 3u) {    // nearest unit for each request
		for (int e = 0; e < int(pc.event_count); e++) {
			if (ev[e].mode == 2u) continue;
			float d = distance(fixed_pos[i], ev[e].pos);
			if (d > ev[e].radius) continue;
			atomicMin(best[e], (uint(d / ev[e].radius * 65534.0) << 16) | uint(i));
		}
	} else {                        // damage, gate, walls, velocity, output
		vec2 old = state[i].xy;
		vec2 p = clamp(fixed_pos[i], vec2(0.0), pc.map_size - 0.1);
		if (!walkable(p)) {         // slide along one axis
			if (walkable(vec2(p.x, old.y))) p.y = old.y;
			else if (walkable(vec2(old.x, p.y))) p.x = old.x;
			else p = old;
		}
		vec2 v = (p - old) / max(pc.dt, 0.0001);
		float s = length(v);
		if (s > pc.speed * 1.5) v *= pc.speed * 1.5 / s;
		state[i] = vec4(p, v);

		for (int e = 0; e < int(pc.event_count); e++) {
			bool single = ev[e].mode == 1u && best[e] != 0xFFFFFFFFu && int(best[e] & 0xFFFFu) == i;
			vec2 off = p - ev[e].pos;
			float od = length(off);
			bool area = ev[e].mode >= 2u && od <= ev[e].radius;
			if (ev[e].mode == 3u && (unit[i].flags & 8u) != 0u) area = false;
			if (ev[e].mode == 4u && od > 1.0 && dot(off / od, ev[e].dir) < ev[e].cos_half) area = false;
			if (single || area) {
				float dmg = ev[e].damage;  // negative means one-shot, which armor ignores
				if (dmg < 0.0) dmg = (unit[i].flags & 16u) != 0u ? -dmg : 1000000.0;
				health[i] -= dmg;
			}
		}
		bool at_gate = p.x >= pc.gate.x - 17.0 && abs(p.y - pc.gate.y) <= pc.gate_half;
		if (at_gate) {
			health[i] = 0.0;
			atomicAdd(gate_count, 1u);
			atomicAdd(gate_damage_sum, uint(unit[i].gate_damage * 100.0));
		} else if (health[i] <= 0.0) {
			atomicAdd(kills, 1u);
			atomicAdd(by_type[min(unit[i].flags >> 8u, 7u)], 1u);
		}
		if (health[i] <= 0.0) state[i] = vec4(-100000.0, -100000.0, 0.0, 0.0);
		imageStore(out_state, ivec2(i % 256, i / 256), state[i]);
	}
}
