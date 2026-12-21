shader_type canvas_item;

uniform sampler2D state_tex : filter_nearest;
uniform sampler2D kind_tex : filter_nearest;
uniform int my_kind = 0;

void vertex() {
	ivec2 at = ivec2(INSTANCE_ID % 256, INSTANCE_ID / 256);
	vec4 s = texelFetch(state_tex, at, 0);
	vec2 f = dot(s.zw, s.zw) > 1.0 ? normalize(s.zw) : vec2(1.0, 0.0);
	VERTEX = vec2(-f.y * VERTEX.x - f.x * VERTEX.y, f.x * VERTEX.x - f.y * VERTEX.y) + s.xy;
	if (int(texelFetch(kind_tex, at, 0).r * 255.0 + 0.5) != my_kind) VERTEX = vec2(-1000000.0);
}
