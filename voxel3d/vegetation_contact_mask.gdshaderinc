// Opt-in only. Requires a UNIQUE terrain ShaderMaterial for each vegetation page.
uniform bool contact_mask_enabled = false;
uniform sampler2D contact_mask_tex : filter_nearest, repeat_disable;
uniform vec3 contact_mask_origin = vec3(0.0);
float contact_footprint(float encoded, float r) {
	float d = fract(encoded);
	return d > 0.0 ? 0.16 * (1.0 - smoothstep(0.05, 1.0, r / d)) : 0.0;
}
float contact_coverage(vec3 p, float top) {
	if (!contact_mask_enabled || top < 0.99) return 0.0;
	vec3 local = p - contact_mask_origin;
	vec2 q = local.xz / 0.2;
	ivec2 cell = ivec2(floor(q)) + ivec2(160);
	if (any(lessThan(cell, ivec2(0))) || any(greaterThanEqual(cell, ivec2(320)))) return 0.0;
	vec4 packed = texelFetch(contact_mask_tex, cell, 0);
	if (packed.r <= 0.0 || abs(local.y - floor(packed.r) * 0.2) > 0.001) return 0.0;
	float r = length(fract(q) - vec2(0.5)) * 0.4;
	float remain = 1.0 - contact_footprint(packed.r, r);
	if (packed.g > 0.0) remain *= 1.0 - contact_footprint(packed.g, r);
	if (packed.b > 0.0) remain *= 1.0 - contact_footprint(packed.b, r);
	if (packed.a > 0.0) remain *= 1.0 - contact_footprint(packed.a, r);
	return 1.0 - remain;
}
