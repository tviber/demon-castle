shader_type canvas_item;
uniform float target_hue;

// Only replace the original blue costume/hair/wing palette, not skin or gold.
vec3 hsv(vec3 c) {
	vec4 k = vec4(0., -1./3., 2./3., -1.);
	vec4 p = mix(vec4(c.bg, k.wz), vec4(c.gb, k.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6. * d + 1e-8)), d / (q.x + 1e-8), q.x);
}

vec3 rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1., 2./3., 1./3.)) * 6. - 3.);
	return c.z * mix(vec3(1.), clamp(p - 1., 0., 1.), c.y);
}

void fragment() {
	vec3 source = hsv(COLOR.rgb);
	float blue = smoothstep(.43, .50, source.x) * (1. - smoothstep(.72, .82, source.x));
	blue *= smoothstep(.09, .24, source.y);
	float hue = fract(target_hue + (source.x - .60) * .45);
	COLOR.rgb = mix(COLOR.rgb, rgb(vec3(hue, source.yz)), blue);
}
